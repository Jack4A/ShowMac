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
        ),
        // Battery cell temperature (distinct from the connector probe in the
        // Sm8750 backend above). AppleSmartBattery.Temperature is centi-°C.
        IORegistryThermalBackend(
            serviceClass: "AppleSmartBattery",
            temperatureProbes: [
                .init(property: "Temperature", key: "TB1Q", label: "Battery cell", scale: 0.01)
            ]
        )
    ]

    private func number(on service: io_service_t, _ key: String) -> Double? {
        guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() else { return nil }
        if let n = value as? NSNumber { return n.doubleValue }
        return nil
    }

    package static func speedLimit(_ value: Double) -> Int? {
        guard (0...100).contains(value) else { return nil }
        return Int(exactly: value.rounded())
    }

    package static func warningLevel(_ value: Double) -> Int? {
        guard value >= 0 else { return nil }
        return Int(exactly: value)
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
            reading.speedLimit = Self.speedLimit(n)
        }
        if let key = thermalWarningProperty, let n = number(on: service, key) {
            reading.thermalWarning = Self.warningLevel(n)
        }
        return matched ? reading : nil
    }
}

public enum IORegistrySensors {
    /// Probe every known backend and return the first successful reading.
    /// Missing IOService classes short-circuit before any property I/O,
    /// so this is cheap on real Apple Silicon Macs.
    /// Merge every backend that produces a reading (rather than stopping at
    /// the first one). This lets e.g. Sm8750Thermal (CPU/GPU/skin/USB tin)
    /// and AppleSmartBattery (cell temperature) be reported together.
    public static func read() -> IORegistryThermalBackend.Reading? {
        var combined = IORegistryThermalBackend.Reading()
        var matched = false
        for backend in IORegistryThermalBackend.known {
            guard let r = backend.read() else { continue }
            matched = true
            combined.sensors += r.sensors
            if combined.speedLimit == nil { combined.speedLimit = r.speedLimit }
            if combined.thermalWarning == nil { combined.thermalWarning = r.thermalWarning }
        }
        return matched ? combined : nil
    }

    // MARK: Frequency

    static func firstService(_ className: String) -> io_service_t? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMasterPortDefault,
                                           IOServiceMatching(className),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        let service = IOIteratorNext(iterator)
        return service != 0 ? service : nil
    }

    private static func number(_ service: io_service_t, _ key: String) -> Double? {
        guard let v = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
              let n = v as? NSNumber else { return nil }
        // Signed 64-bit aware, same reason as AppleSmartBatteryPower.read().
        let cf = n as CFNumber
        var int: Int64 = 0
        if CFNumberGetValue(cf, .sInt64Type, &int) { return Double(int) }
        return n.doubleValue
    }

    /// The Adreno kext used by the Sm8750 macOS port does not expose clock
    /// properties as scalars. Instead it embeds an ASCII debug blob
    /// ("GPU RUN 832M b59 g10/b10 s460883 f0 h0 i1 85C" and
    ///  "DCVS 160-1100 t0/0/0/…") inside Adreno830Status. Parse the first
    /// current-clock (MHz) token and the DVFS upper bound (MHz).
    private static func adrenoTelemetry(_ service: io_service_t) -> AdrenoTelemetry {
        guard let value = IORegistryEntryCreateCFProperty(service, "Adreno830Status" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
              let data = value as? Data, !data.isEmpty else { return AdrenoTelemetry() }
        return parseAdreno(data)
    }

    package struct AdrenoTelemetry {
        package var current: Double?
        package var dvfsMin: Double?
        package var dvfsMax: Double?
        package var memoryMB: Double?
        package var poolMB: Double?
    }

    package static func parseAdreno(_ data: Data) -> AdrenoTelemetry {
        // Map non-printable bytes to NUL so each ASCII debug line is its own segment.
        let mapped = data.map { $0 >= 32 && $0 < 127 ? $0 : UInt8(0) }
        let text = String(decoding: mapped, as: UTF8.self)
        var current: Double?
        var minimum: Double?
        var pool: Double?
        var ceiling: Double?
        var memory: Double?
        for segment in text.split(separator: "\u{0}", omittingEmptySubsequences: true) {
            if current == nil, let range = segment.range(of: "GPU RUN ") {
                let digits = segment[range.upperBound...].prefix(while: { $0.isNumber })
                if let mhz = Double(digits), mhz > 0 { current = mhz }
            }
            if ceiling == nil, let range = segment.range(of: "DCVS ") {
                // "DCVS 160-1100 ..." -> upper bound 1100 MHz
                let tail = segment[range.upperBound...]
                if let dash = tail.firstIndex(of: "-") {
                    let digits = tail[tail.index(after: dash)...].prefix(while: { $0.isNumber })
                    if let mhz = Double(digits), mhz > 0 {
                        ceiling = mhz
                        if let low = Double(tail[..<dash]), low > 0, low <= mhz { minimum = low }
                    }
                }
            }
            // Only the explicit "used of total MiB" format has a pool limit.
            // Prefer a VM mapping count when both driver formats are present.
            if segment.hasPrefix("MEM ") {
                let fields = segment.split(separator: " ")
                if let vm = fields.firstIndex(of: "vm"), vm + 1 < fields.count,
                   let used = Double(fields[vm + 1]), used >= 0 {
                    memory = used
                } else if fields.count >= 5, fields[2] == "of", fields[4] == "MiB",
                          let used = Double(fields[1]), let total = Double(fields[3]),
                          used >= 0, total > 0, used <= total {
                    pool = total
                    if memory == nil { memory = used }
                }
            }
        }
        return AdrenoTelemetry(current: current, dvfsMin: minimum, dvfsMax: ceiling, memoryMB: memory, poolMB: pool)
    }

    /// Returns clock-frequency sensors (MHz) for known IOService providers.
    /// Cheap no-op on real Apple Silicon Macs (none of the listed IOService
    /// classes are present there).
    public static func readFrequency() -> [HardwareSensorReading] {
        var out: [HardwareSensorReading] = []

        // CPU clocks via Sm8750Thermal (OnePlus Pad 2 Pro).
        if let service = firstService("Sm8750Thermal") {
            defer { IOObjectRelease(service) }
            let probes: [(String,String,String)] = [
                ("cpu0-current-khz", "CC0Q", "CPU cluster 1 clock"),
                ("cpu1-current-khz", "CC1Q", "CPU cluster 2 clock"),
                ("cpu0-max-khz",     "CC0M", "CPU cluster 1 boost clock"),
                ("cpu1-max-khz",     "CC1M", "CPU cluster 2 boost clock"),
                ("cpu0-target-khz",  "CC0T", "CPU cluster 1 target clock"),
                ("cpu1-target-khz",  "CC1T", "CPU cluster 2 target clock"),
                ("cpu0-demand-khz",  "CC0D", "CPU cluster 1 demand clock"),
                ("cpu1-demand-khz",  "CC1D", "CPU cluster 2 demand clock"),
                ("cpu0-ceiling-khz", "CC0C", "CPU cluster 1 ceiling clock"),
                ("cpu1-ceiling-khz", "CC1C", "CPU cluster 2 ceiling clock")
            ]
            for (property, key, label) in probes {
                guard let khz = number(service, property), khz > 0 else { continue }
                let mhz = khz / 1000
                guard let value = HardwareSensorKind.frequency.valid(mhz) else { continue }
                out.append(HardwareSensorReading(key: key, label: label, kind: .frequency, value: value))
            }
        }

        // GPU clocks and GPU memory via NativeAdrenoGpuPublished.Adreno830Status debug blob.
        if let service = firstService("NativeAdrenoGpuPublished") {
            defer { IOObjectRelease(service) }
            let telemetry = adrenoTelemetry(service)
            if let mhz = telemetry.current, let value = HardwareSensorKind.frequency.valid(mhz) {
                out.append(HardwareSensorReading(key: "CG0Q", label: "GPU clock", kind: .frequency, value: value))
            }
            if let value = HardwareSensorKind.frequency.valid(telemetry.dvfsMin) {
                out.append(HardwareSensorReading(key: "CG0N", label: "GPU minimum clock", kind: .frequency, value: value))
            }
            if let value = HardwareSensorKind.memory.valid(telemetry.poolMB) {
                out.append(HardwareSensorReading(key: "CG0S", label: "GPU memory pool", kind: .memory, value: value))
            }
            if let mhz = telemetry.dvfsMax, let value = HardwareSensorKind.frequency.valid(mhz) {
                out.append(HardwareSensorReading(key: "CG0M", label: "GPU DVFS max clock", kind: .frequency, value: value))
            }
            if let mb = telemetry.memoryMB, let value = HardwareSensorKind.memory.valid(mb) {
                out.append(HardwareSensorReading(key: "CG0V", label: "GPU mapped memory", kind: .memory, value: value))
            }
        }
        return out
    }

    // MARK: Illuminance

    /// Ambient light sensor (lux). Sm8750Sensors exposes a single scalar lux
    /// property; we do not stream accelerometer/gyro because those are not
    /// browsable sensors in this UI.
    public static func readIlluminance() -> [HardwareSensorReading] {
        var out: [HardwareSensorReading] = []
        if let service = firstService("Sm8750Sensors") {
            defer { IOObjectRelease(service) }
            func flag(_ key: String) -> Bool? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
            }
            if flag("sm8750-sensors-light-valid") != false,
               flag("sm8750-sensors-light-sample-valid") != false,
               flag("sm8750-sensors-light-fault") != true,
               let lux = number(service, "sm8750-sensors-lux"),
               let value = HardwareSensorKind.illuminance.valid(lux) {
                out.append(HardwareSensorReading(key: "TL0Q", label: "Ambient light", kind: .illuminance, value: value))
            }
        }
        return out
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
    // Each rail may disappear independently. Keep a valid SMC zero and replace
    // unreadable placeholders in place so lookups still see just one reading.
    static func fillMissingRails(_ readings: inout [HardwareSensorReading]) {
        fillMissingRails(&readings, fallback: read)
    }

    package static func fillMissingRails(_ readings: inout [HardwareSensorReading],
                                         fallback: () -> BatteryPowerFallback?) {
        let rails: [(String, HardwareSensorKind, KeyPath<BatteryPowerFallback, Double?>)] = [
            ("PSTR", .power, \.systemWatts), ("PDTR", .power, \.inputWatts),
            ("VD0R", .voltage, \.inputVolts), ("ID0R", .current, \.inputAmps)
        ]
        var power: BatteryPowerFallback?
        for (key, kind, field) in rails {
            let index = readings.firstIndex { $0.key == key && $0.kind == kind }
            if let index, let value = readings[index].value, kind != .power || value >= 0 { continue }
            if power == nil { power = fallback() }
            guard let power else { return }
            guard let value = kind.valid(power[keyPath: field]) else { continue }
            let reading = HardwareSensorReading(key: key, label: key, kind: kind, value: value)
            if let index { readings[index] = reading } else { readings.append(reading) }
        }
    }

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
