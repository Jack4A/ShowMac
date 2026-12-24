import Foundation

/// Hourly, persistent sensor history. The live `MetricHistory` keeps only the
/// last 30 minutes so the menu bar sparkline is cheap. For long-range trend
/// queries (1h / 24h / 7d / 30d) we instead aggregate every temperature,
/// power, voltage, current, clock, ambient-light and memory reading into
/// UTC-hour buckets (mean, min, max, count) and keep 30 days of them. The
/// archive is small (~720 buckets per sensor per month) so disk usage stays
/// bounded even on a device with many sensors.
///
/// Live precision is never affected — short-range charts still use the live
/// per-second samples.
public struct HourlySensors: Sendable {
    public static let retentionSeconds: TimeInterval = 30 * 24 * 3600
    public static let bucketSeconds: TimeInterval = 3600

    public struct Bucket: Codable, Sendable {
        public var hour: Int64       // UTC hour index: floor(epoch / 3600)
        public var mean: Double
        public var min: Double
        public var max: Double
        public var count: Int
    }

    public struct Archive: Codable, Sendable {
        public let version: Int
        public let series: [String: [Bucket]]
        public init(version: Int = 1, series: [String: [Bucket]] = [:]) {
            self.version = version; self.series = series
        }
    }

    public private(set) var series: [String: [Int64: Bucket]] = [:]

    public init() {}

    public init(archive: Archive) throws {
        guard archive.version == 1 else { throw ScopeError.message("小时聚合历史版本不兼容") }
        for (key, buckets) in archive.series {
            var byHour: [Int64: Bucket] = [:]
            for b in buckets {
                guard (-3_000_000...3_000_000).contains(b.hour),
                      b.mean.isFinite, b.min.isFinite, b.max.isFinite,
                      b.min <= b.max, b.count > 0, b.count <= 36000 else { continue }
                byHour[b.hour] = b
            }
            series[key] = byHour
        }
    }

    public var archive: Archive {
        Archive(version: 1, series: series.mapValues { byHour in
            byHour.values.sorted { $0.hour < $1.hour }
        })
    }

    // MARK: Recording

    public static func hour(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 / bucketSeconds).rounded(.down))
    }

    public mutating func record(value: Double?, at date: Date, id: String) {
        guard let value, value.isFinite,
              date.timeIntervalSince1970.isFinite,
              abs(date.timeIntervalSince1970) < 10_000_000_000 else { return }
        let h = Self.hour(date)
        if var b = series[id]?[h] {
            // Online mean update (Welford-lite, numerically stable enough for us).
            let newCount = b.count + 1
            b.mean = b.mean + (value - b.mean) / Double(newCount)
            b.min = Swift.min(b.min, value)
            b.max = Swift.max(b.max, value)
            b.count = newCount
            series[id, default: [:]][h] = b
        } else {
            series[id, default: [:]][h] = Bucket(hour: h, mean: value, min: value, max: value, count: 1)
        }
    }

    public static func commonID(_ id: String) -> String {
        // Fans and power already have physical kind:key identifiers.
        id.contains(":") ? id : "common:temperature:" + id
    }

    public func archive(forHour hour: Int64) -> Archive {
        Archive(series: series.compactMapValues { $0[hour].map { [$0] } })
    }

    /// The checkpoint contains complete buckets, not deltas. A crash after
    /// writing the full file but before removing the checkpoint is harmless.
    public mutating func restoreCheckpoint(_ checkpoint: HourlySensors) {
        for (id, hours) in checkpoint.series {
            for (hour, bucket) in hours where bucket.count > (series[id]?[hour]?.count ?? 0) {
                series[id, default: [:]][hour] = bucket
            }
        }
    }

    public mutating func record(_ snapshot: Snapshot) {
        let readings = SensorInventory.readings(snapshot)
        record(readings, common: SensorCatalog.common(readings, platform: .current), at: snapshot.date)
    }

    public mutating func record(_ readings: [HardwareSensorReading], common: [CommonSensorReading], at date: Date) {
        for row in readings {
            record(value: row.value, at: date, id: row.id)
        }
        // Compute the hottest probe per sample, before averaging over the hour.
        for row in common where row.kind == .temperature {
            record(value: row.value, at: date, id: Self.commonID(row.id))
        }
        let battery = readings.lazy.filter { $0.kind == .temperature && $0.key.hasPrefix("TB") }
        record(value: battery.compactMap(\.value).max(), at: date, id: Self.commonID("battery"))
        let fans = readings.lazy.filter { $0.kind == .fan }
        record(value: fans.compactMap(\.value).max(), at: date, id: "common:fan")
    }

    // MARK: Maintenance

    public mutating func prune(now: Date = Date()) {
        let cutoff = Self.hour(now.addingTimeInterval(-Self.retentionSeconds))
        let latest = Self.hour(now)
        for id in series.keys {
            guard let hours = series[id]?.keys else { continue }
            for hour in hours where hour < cutoff || hour > latest {
                series[id]?[hour] = nil
            }
            if series[id]?.isEmpty == true { series[id] = nil }
        }
    }

    // MARK: Querying

    /// Include both partial UTC hours intersecting the chart window. A gap
    /// creates a new segment and never substitutes a zero reading.
    public func points(for id: String, minutes: Int, ending: Date? = nil) -> [MetricPoint] {
        guard let byHour = series[id],
              let end = ending ?? byHour.keys.max().map({ Date(timeIntervalSince1970: Double($0 + 1) * Self.bucketSeconds) }),
              abs(end.timeIntervalSince1970) < 10_000_000_000 else { return [] }
        let seconds = min(Self.retentionSeconds, Double(max(1, minutes)) * 60)
        let start = end.addingTimeInterval(-seconds)
        var result: [MetricPoint] = []
        var segment = 0
        for hour in Self.hour(start)...Self.hour(end) {
            let date = max(start, Date(timeIntervalSince1970: Double(hour) * Self.bucketSeconds))
            let value = byHour[hour]?.mean
            if value == nil { segment += 1 }
            result.append(MetricPoint(date: date, value: value, segment: segment))
        }
        return result
    }

    /// First and last hour (as Date) for a given sensor id — used by UI layout
    /// to decide if there is enough signal to justify showing the chart.
    public func extent(for id: String) -> (first: Date, last: Date)? {
        guard let byHour = series[id],
              let lo = byHour.keys.min(), let hi = byHour.keys.max() else { return nil }
        return (Date(timeIntervalSince1970: Double(lo) * Self.bucketSeconds),
                Date(timeIntervalSince1970: Double(hi + 1) * Self.bucketSeconds))
    }
}
