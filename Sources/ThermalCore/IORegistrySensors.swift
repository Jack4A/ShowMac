import Foundation
import IOKit

/// Reads temperatures exposed by third-party / community IOService drivers via
/// plain IORegistry properties. Used as a fallback when AppleSMC is unavailable
/// (e.g. a stub driver that refuses IOServiceOpen for non-root clients) or does
/// not publish any temperature keys, which is the case on community macOS ports
/// for Snapdragon-based devices such as the OnePlus Pad 2 Pro (Sm8750).
///
/// The keys we emit use the SMC naming convention so that `SensorCategory` and
/// `SensorCatalog` classify them without further changes:
///   TC* → CPU, TG* → GPU, TB* → battery, others → other.
public struct IORegistrySensorProbe {
    public let property: String   // IORegistry property name on the matching IOService
    public let key: String        // Virtual SMC-style key exposed to the rest of the app
    public let label: String      // Human label shown in the UI
    public let scale: Double      // Multiply the raw number to obtain °C

    public init(property: String, key: String, label: String, scale: Double) {
        self.property = property; self.key = key; self.label = label; self.scale = scale
    }
}

public struct IORegistryThermalBackend {
    public let serviceClass: String                 // IOService class name to match
    public let temperatureProbes: [IORegistrySensorProbe]
    public let speedLimitProperty: String?          // 0…100 integer reported by the firmware
    public let thermalWarningProperty: String?      // Numeric thermal warning level

    public init(serviceClass: String,
                temperatureProbes: [IORegistrySensorProbe],
                speedLimitProperty: String? = nil,
                thermalWarningProperty: String? = nil) {
        self.serviceClass = serviceClass
        self.temperatureProbes = temperatureProbes
        self.speedLimitProperty = speedLimitProperty
        self.thermalWarningProperty = thermalWarningProperty
    }

    public struct Reading {
        public var sensors: [SensorReading] = []
        public var speedLimit: Int?
        public var thermalWarning: Int?
        public init() {}
    }

    /// Backends we know how to read. Probed in order; the first backend whose
    /// IOService is registered and produces at least one valid temperature wins.
    public static let known: [IORegistryThermalBackend] = [
        // OnePlus Pad 2 Pro / Snapdragon 8 Elite (Sm8750) — org.erhai.driver.Sm8750Thermal
        IORegistryThermalBackend(
            serviceClass: "Sm8750Thermal",
            temperatureProbes: [
                .init(property: "hottest-cpu-deci-c",   key: "TCHQ", label: "CPU die (hottest)",   scale: 0.1),
                .init(property: "cpu0-temp-deci-c",     key: "TC0Q", label: "CPU cluster 1",       scale: 0.1),
                .init(property: "cpu1-temp-deci-c",     key: "TC1Q", label: "CPU cluster 2",       scale: 0.1),
                .init(property: "gpu-temp-deci-c",      key: "TG0Q", label: "GPU die",             scale: 0.1),
                .init(property: "battery-connector-mC", key: "TB0Q", label: "Battery connector",   scale: 0.001),
                .init(property: "usb-connector-mC",     key: "TU0Q", label: "USB connector",       scale: 0.001),
                .init(property: "skin-mC",              key: "TS0Q", label: "Skin",                scale: 0.001),
                .init(property: "xo-mC",                key: "TX0Q", label: "Crystal oscillator",  scale: 0.001)
            ],
            speedLimitProperty: "cpu-speed-limit",
            thermalWarningProperty: "thermal-warning-level"
        )
    ]

    private func number(on service: io_service_t, _ key: String) -> Double? {
        guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else { return nil }
        if let n = value as? NSNumber { return n.doubleValue }
        return nil
    }

    /// Returns a reading when the backend matched an IOService and parsed at
    /// least one valid temperature. Returns `nil` otherwise so callers can
    /// fall through to other backends.
    public func read() -> Reading? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMasterPortDefault,
                                           IOServiceMatching(serviceClass),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        let service = IOIteratorNext(iterator)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var reading = Reading()
        var matched = false
        for probe in temperatureProbes {
            guard let raw = number(on: service, probe.property) else { continue }
            let celsius = raw * probe.scale
            // Reuse the existing range validation so garbage firmware values
            // never reach the UI.
            guard HardwareSensorKind.temperature.valid(celsius) != nil else { continue }
            reading.sensors.append(SensorReading(key: probe.key, label: probe.label, celsius: celsius))
            matched = true
        }
        if let key = speedLimitProperty, let n = number(on: service, key) {
            let i = Int(n.rounded()); if (0...100).contains(i) { reading.speedLimit = i }
        }
        if let key = thermalWarningProperty, let n = number(on: service, key) {
            reading.thermalWarning = Int(n)
        }
        return matched ? reading : nil
    }
}

public enum IORegistrySensors {
    /// Probe every known backend and return the first successful reading.
    /// Missing IOService classes short-circuit before any property I/O,
    /// so this is cheap on real Apple Silicon Macs.
    public static func read() -> IORegistryThermalBackend.Reading? {
        for backend in IORegistryThermalBackend.known {
            if let reading = backend.read() { return reading }
        }
        return nil
    }
}

/// Fallback power telemetry sourced from AppleSmartBattery.PowerTelemetryData.
/// Real Macs report PSTR / PDTR / VD0R / ID0R through AppleSMC. Some community
/// macOS ports (e.g. Sm8750) ship an AppleSMC stub but still populate these
/// fields on the smart battery driver, so we can recover whole-system watts,
/// DC-input watts, DC-input volts and DC-input amps without opening SMC.
public struct BatteryPowerFallback {
    public var systemWatts: Double?   // PSTR — SystemLoad (mW), whole-device draw
    public var inputWatts: Double?    // PDTR — SystemPowerIn (mW)
    public var inputVolts: Double?    // VD0R — SystemVoltageIn (mV)
    public var inputAmps: Double?     // ID0R — SystemCurrentIn (mA)

    public init() {}
}

public enum AppleSmartBatteryPower {
    private static func signedNumber(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber else { return nil }
        let cf = number as CFNumber
        var int: Int64 = 0
        if CFNumberGetValue(cf, .sInt64Type, &int) { return Double(int) }
        var d: Double = 0
        if CFNumberGetValue(cf, .float64Type, &d) { return d }
        return nil
    }

    /// Returns `nil` when no AppleSmartBattery is registered or none of the
    /// expected PowerTelemetryData fields is present. Units are converted from
    /// the wire values (mW / mV / mA) into the app's display units (W / V / A).
    public static func read() -> BatteryPowerFallback? {
        let service = IOServiceGetMatchingService(kIOMasterPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let telemetry = IORegistryEntryCreateCFProperty(service, "PowerTelemetryData" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
              !telemetry.isEmpty else { return nil }

        var result = BatteryPowerFallback()
        var matched = false

        if let mW = signedNumber(telemetry["SystemLoad"]), mW.isFinite, mW >= 0, mW <= 10_000_000 {
            result.systemWatts = mW / 1000
            matched = true
        }
        // DC-input fields are flat 0 when the charger is unplugged. Treat 0 as
        // "no data" so we do not show "0 W / 0 V" while the device is on battery.
        if let mW = signedNumber(telemetry["SystemPowerIn"]), mW > 0, mW <= 10_000_000 {
            result.inputWatts = mW / 1000
            matched = true
        }
        if let mV = signedNumber(telemetry["SystemVoltageIn"]), mV > 0, mV <= 1_000_000 {
            result.inputVolts = mV / 1000
            matched = true
        }
        if let mA = signedNumber(telemetry["SystemCurrentIn"]), mA != 0, abs(mA) < 100_000 {
            result.inputAmps = mA / 1000
            matched = true
        }
        return matched ? result : nil
    }
}
