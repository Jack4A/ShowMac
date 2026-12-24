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
public struct HourlySensors {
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
                guard b.mean.isFinite, b.min.isFinite, b.max.isFinite,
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

    private static func hour(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 / bucketSeconds).rounded(.down))
    }

    public mutating func record(value: Double?, at date: Date, id: String) {
        guard let value, value.isFinite,
              date.timeIntervalSince1970.isFinite,
              abs(date.timeIntervalSince1970) < 10_000_000_000 else { return }
        let h = Self.hour(date)
        var byHour = series[id] ?? [:]
        if var b = byHour[h] {
            // Online mean update (Welford-lite, numerically stable enough for us).
            let newCount = b.count + 1
            b.mean = b.mean + (value - b.mean) / Double(newCount)
            b.min = Swift.min(b.min, value)
            b.max = Swift.max(b.max, value)
            b.count = newCount
            byHour[h] = b
        } else {
            byHour[h] = Bucket(hour: h, mean: value, min: value, max: value, count: 1)
        }
        series[id] = byHour
    }

    /// Convenience: record every temperature and additionalSensor of a Snapshot
    /// using the SensorInventory identifier format (kind:key) so lookups are uniform.
    public mutating func record(_ snapshot: Snapshot) {
        let date = snapshot.date
        for t in snapshot.sensors {
            let id = HardwareSensorKind.temperature.rawValue + ":" + t.key
            record(value: t.celsius, at: date, id: id)
        }
        for a in snapshot.additionalSensors ?? [] {
            record(value: a.value, at: date, id: a.id)
        }
    }

    // MARK: Maintenance

    public mutating func prune(now: Date = Date()) {
        let cutoff = Int64(((now.timeIntervalSince1970 - Self.retentionSeconds) / Self.bucketSeconds).rounded(.down))
        for (key, byHour) in series {
            let kept = byHour.filter { $0.key >= cutoff }
            if kept.count == byHour.count { continue }
            series[key] = kept
        }
        // Drop empty keys entirely so the archive does not grow unbounded.
        series = series.filter { !$0.value.isEmpty }
    }

    // MARK: Querying

    /// One point per UTC hour in `(start, end]`. Hours with no sample yield
    /// value=nil so the chart breaks the line — gaps are never drawn as 0.
    public func points(for id: String, minutes: Int, ending: Date? = nil) -> [MetricPoint] {
        guard let end = ending ?? series[id]?.keys.max().map({ Date(timeIntervalSince1970: Double($0 + 1) * Self.bucketSeconds) }) else { return [] }
        let minutes = max(1, minutes)
        let start = end.addingTimeInterval(-Double(minutes) * 60)
        var cursor = start
        var result: [MetricPoint] = []
        // Advance to the start of the next full hour so buckets align with chart ticks.
        let firstHour = Self.hour(cursor)
        let lastHour = Self.hour(end)
        let byHour = series[id] ?? [:]
        var segment = 0
        var previousValue: Double? = nil
        var h = firstHour
        while h <= lastHour {
            let date = Date(timeIntervalSince1970: Double(h) * Self.bucketSeconds)
            if let b = byHour[h] {
                if previousValue == nil { segment += 1 }
                result.append(MetricPoint(date: date, value: b.mean, segment: segment))
                previousValue = b.mean
            } else {
                segment += 1
                result.append(MetricPoint(date: date, value: nil, segment: segment))
                previousValue = nil
            }
            h += 1
        }
        _ = cursor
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
