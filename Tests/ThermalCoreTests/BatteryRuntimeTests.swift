import Foundation
import ThermalCore

struct BatteryRuntimeTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testTimeWeighting() {
        let charge = BatteryRuntimeEstimator.wattHours(milliampHours: 6000, volts: 4)
        expectEqual(charge, 24)
        var estimator = BatteryRuntimeEstimator()
        estimator.record(dischargingWatts: 2, remainingWh: charge, at: start)
        for offset in stride(from: 30, through: 55, by: 5) {
            let date = start.addingTimeInterval(Double(offset))
            estimator.record(dischargingWatts: 10, remainingWh: charge, at: date)
            estimator.record(dischargingWatts: 30, remainingWh: charge, at: date)
            expectEqual(estimator.runtime, .sampling)
        }
        // First 30 seconds average 6 W, next 30 seconds average 10 W.
        estimator.record(dischargingWatts: 10, remainingWh: charge, at: start.addingTimeInterval(60))
        expectEqual(estimator.runtime, .estimate(minutes: 180, averageWatts: 8, observedSeconds: 60))
    }

    func testMovingWindow() {
        var estimator = BatteryRuntimeEstimator()
        estimator.record(dischargingWatts: 2, remainingWh: 24, at: start)
        for offset in stride(from: 30, through: 900, by: 30) {
            estimator.record(dischargingWatts: 14, remainingWh: 24, at: start.addingTimeInterval(Double(offset)))
        }
        // At 915 s the window starts halfway through the initial 2 → 14 W ramp.
        estimator.record(dischargingWatts: 14, remainingWh: 13.95, at: start.addingTimeInterval(915))
        expectEqual(estimator.runtime, .estimate(minutes: 60, averageWatts: 13.95, observedSeconds: 900))
        estimator.record(dischargingWatts: 14, remainingWh: 7, at: start.addingTimeInterval(930))
        expectEqual(estimator.runtime, .estimate(minutes: 30, averageWatts: 14, observedSeconds: 900))
        estimator.record(dischargingWatts: 14, remainingWh: 0.2, at: start.addingTimeInterval(945))
        expectEqual(estimator.runtime, .estimate(minutes: 0, averageWatts: 14, observedSeconds: 900))
    }

    func testInvalidAndInterruptedReadings() {
        expectNil(BatteryRuntimeEstimator.wattHours(milliampHours: .nan, volts: 4))
        expectNil(BatteryRuntimeEstimator.wattHours(milliampHours: 5000, volts: 4000))
        expectNil(BatteryRuntimeEstimator.wattHours(milliampHours: 0, volts: 4))
        var estimator = BatteryRuntimeEstimator()
        func record(_ offset: Double, _ watts: Double?, energy: Double? = 20) {
            estimator.record(dischargingWatts: watts, remainingWh: energy, at: start.addingTimeInterval(offset))
        }
        record(0, 0); record(30, 0); record(60, 0)
        expectNil(estimator.runtime)
        record(96, 10)
        expectEqual(estimator.runtime, .sampling)
        record(126, 10); record(156, 10)
        expectEqual(estimator.runtime, .estimate(minutes: 120, averageWatts: 10, observedSeconds: 60))
        record(125, 10)
        expectEqual(estimator.runtime, .sampling)
        for invalid: Double? in [nil, -1, .nan, .infinity] {
            record(140, invalid)
            expectNil(estimator.runtime)
            record(150, 10)
            expectEqual(estimator.runtime, .sampling)
        }
        record(160, 10, energy: nil)
        expectNil(estimator.runtime)
    }
}
