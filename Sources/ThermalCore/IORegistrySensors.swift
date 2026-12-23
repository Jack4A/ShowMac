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
