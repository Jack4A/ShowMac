import Foundation

/// An estimate for the current uninterrupted period of battery use.
package enum BatteryRuntime: Equatable {
    case sampling
    case estimate(minutes: Int, averageWatts: Double, observedSeconds: TimeInterval)
}

package struct BatteryRuntimeEstimator {
    private struct Sample: Identifiable {
        let id: Date
        let watts: Double
    }

    private var samples: ArraySlice<Sample> = []
    package private(set) var runtime: BatteryRuntime?
    package init() {}

    /// Use the charge counter in mAh. Some drivers scale CurrentCapacity to 0–100.
    package static func wattHours(milliampHours: Double?, volts: Double?) -> Double? {
        guard let charge = HardwareSensorKind.capacity.valid(milliampHours), charge > 0,
              let volts, (1...30).contains(volts) else { return nil }
        return charge * volts / 1000
    }

    package mutating func record(dischargingWatts: Double?, remainingWh: Double?, at date: Date) {
        guard date.timeIntervalSince1970.isFinite,
              let watts = dischargingWatts, (0...900).contains(watts),
              let remainingWh, remainingWh.isFinite, remainingWh > 0 else {
            self = Self()
            return
        }
        if let previous = samples.last {
            let gap = date.timeIntervalSince(previous.id)
            if gap == 0 { return } // Repeated telemetry or a fan-only refresh.
            if gap < 0 || gap > 35 { samples = [] }
        }
        let start = date.addingTimeInterval(-15 * 60)
        // Keep the sample just before the window so the first interval can be clipped.
        while samples.count > 1, samples[samples.startIndex + 1].id <= start { samples.removeFirst() }
        samples.appendRecent(Sample(id: date, watts: watts))
        guard let first = samples.first else { return }
        let duration = date.timeIntervalSince(max(first.id, start))
        guard duration >= 60 else {
            runtime = .sampling
            return
        }

        // Integrate linear segments just as in ElectricityHistory. A change in sampling
        // rate must not give the more frequent readings extra weight.
        var wattSeconds = 0.0
        for (a, b) in zip(samples, samples.dropFirst()) {
            let seconds = b.id.timeIntervalSince(max(a.id, start))
            let initial = b.watts + (a.watts - b.watts) * seconds / b.id.timeIntervalSince(a.id)
            wattSeconds += (initial + b.watts) * 0.5 * seconds
        }
        let average = wattSeconds / duration
        guard average > 0, let minutes = HardwareSensorKind.duration.valid(remainingWh / average * 60) else {
            runtime = nil
            return
        }
        runtime = .estimate(minutes: minutes < 1 ? 0 : Int(minutes.rounded()), averageWatts: average, observedSeconds: duration)
    }
}
