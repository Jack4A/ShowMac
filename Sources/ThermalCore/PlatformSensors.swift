import Foundation
import IOKit

/// Stable virtual keys keep the history and menu configuration independent of language.
struct PlatformSensor {
    let key: String
    let kind: HardwareSensorKind
    let meaning: SensorMeaning

    init(_ key: String, _ kind: HardwareSensorKind, _ component: SensorComponent, _ title: String, _ detail: String) {
        self.key = key
        self.kind = kind
        meaning = SensorMeaning(component: component, title: title, explanation: detail)
    }

    private static let definitions: [PlatformSensor] = [
        .init("TCHQ", .temperature, .cpu, "CPU 最高温度", "处理器温度，由芯片热管理驱动提供。"),
        .init("TC0Q", .temperature, .cpu, "CPU 簇 1 温度", "处理器温度，由芯片热管理驱动提供。"),
        .init("TC1Q", .temperature, .cpu, "CPU 簇 2 温度", "处理器温度，由芯片热管理驱动提供。"),
        .init("TG0Q", .temperature, .gpu, "GPU 芯片温度", "图形处理器芯片温度。"),
        .init("TB0Q", .temperature, .battery, "电池接口温度", "电池连接器处的温度。"),
        .init("TB1Q", .temperature, .battery, "电芯温度", "电池管理系统报告的电芯温度。"),
        .init("TU0Q", .temperature, .power, "USB 接口温度", "USB 接口附近的温度。"),
        .init("TS0Q", .temperature, .environment, "机身表面温度", "机身表面的温度。"),
        .init("TX0Q", .temperature, .environment, "晶振温度", "晶体振荡器附近的温度。"),
        .init("TL0Q", .illuminance, .environment, "环境照度", "环境光传感器测得的照度。"),
        .init("CC0Q", .frequency, .cpu, "CPU 簇 1 当前频率", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC0M", .frequency, .cpu, "CPU 簇 1 最高频率", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC0T", .frequency, .cpu, "CPU 簇 1 目标频率", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC0D", .frequency, .cpu, "CPU 簇 1 需求频率", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC0C", .frequency, .cpu, "CPU 簇 1 频率上限", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC0L", .frequency, .cpu, "CPU 簇 1 温控频率上限", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC1Q", .frequency, .cpu, "CPU 簇 2 当前频率", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC1M", .frequency, .cpu, "CPU 簇 2 最高频率", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC1T", .frequency, .cpu, "CPU 簇 2 目标频率", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC1D", .frequency, .cpu, "CPU 簇 2 需求频率", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC1C", .frequency, .cpu, "CPU 簇 2 频率上限", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("CC1L", .frequency, .cpu, "CPU 簇 2 温控频率上限", "处理器频率由热管理驱动报告，单位为 MHz。"),
        .init("LC0Q", .percentage, .cpu, "CPU 速度上限", "固件允许的处理器速度上限，100% 表示未限速。"),
        .init("CG0Q", .frequency, .gpu, "GPU 当前频率", "图形驱动报告的当前时钟及动态调频范围。"),
        .init("CG0M", .frequency, .gpu, "GPU 最高频率", "图形驱动报告的当前时钟及动态调频范围。"),
        .init("CG0N", .frequency, .gpu, "GPU 最低频率", "图形驱动报告的当前时钟及动态调频范围。"),
        .init("CG0L", .frequency, .gpu, "GPU 温控频率上限", "热管理驱动报告的 GPU 频率限制。"),
        .init("CG0V", .memory, .gpu, "GPU 映射内存", "驱动报告的 GPU 映射内存。"),
        .init("CG0S", .memory, .gpu, "GPU 内存池总量", "图形驱动报告的内存池总量，可能与系统共享。"),
        .init("VB0Q", .voltage, .battery, "电池电压", "电池组端电压。"),
        .init("IB0Q", .current, .battery, "电池净电流", "电流为正时充电，为负时放电。"),
        .init("PB0Q", .power, .battery, "电池净功率", "电池电压乘以净电流。充电为正，放电为负。"),
        .init("QB0Q", .capacity, .battery, "电池剩余容量", "电池管理系统报告的电荷量。"),
        .init("QB0F", .capacity, .battery, "电池满充容量", "电池管理系统报告的电荷量。"),
        .init("SB0Q", .percentage, .battery, "电池剩余电量", "电量计报告的精确剩余百分比。"),
        .init("RB0F", .duration, .battery, "预计充满时间", "按当前负载估算，充放电速度变化会影响结果。"),
        .init("RB0E", .duration, .battery, "预计可用时间", "按当前负载估算，充放电速度变化会影响结果。"),
        .init("IB0L", .current, .battery, "充电电流上限", "固件设置的充电电流上限，实际电流会随温度和电量变化。"),
        .init("VB0F", .voltage, .battery, "浮充目标电压", "充电控制器的浮充目标电压。"),
        .init("VU0Q", .voltage, .power, "USB 协商电压", "由充电器与设备协商确定。实时输入请看直流输入读数。"),
        .init("IU0Q", .current, .power, "USB 协商电流上限", "由充电器与设备协商确定。实时输入请看直流输入读数。"),
        .init("PU0Q", .power, .power, "USB 协商功率上限", "由充电器与设备协商确定。实时输入请看直流输入读数。"),
        .init("IP0Q", .current, .power, "主充电泵输入电流", "仅在充电泵正常供电时显示。"),
        .init("IP1Q", .current, .power, "副充电泵输入电流", "仅在充电泵正常供电时显示。"),
        .init("VP0Q", .voltage, .power, "充电泵总线电压", "仅在充电泵正常供电时显示。"),
        .init("VP1Q", .voltage, .power, "充电泵电池端电压", "仅在充电泵正常供电时显示。"),
        .init("LD0Q", .luminance, .display, "面板亮度", "背光控制器当前设定的屏幕亮度。"),
        .init("RD0Q", .refreshRate, .display, "屏幕刷新率", "面板每秒扫描次数。"),
        .init("FD0Q", .frameRate, .display, "画面更新率", "按显示驱动提交的不同画面数计算，静止画面可为零。"),
        .init("HK0Q", .signal, .accessory, "键盘霍尔信号", "键盘霍尔开关的原始信号，取值为 0 或 1。"),
        .init("VS0Q", .voltage, .accessory, "手写笔发射端电压", "仅在手写笔吸附充电时显示发射端读数。"),
        .init("IS0Q", .current, .accessory, "手写笔发射端电流", "仅在手写笔吸附充电时显示发射端读数。"),
        .init("PS0Q", .power, .accessory, "手写笔发射端功率", "仅在手写笔吸附充电时显示发射端读数。"),
    ]
    static let catalog = Dictionary(uniqueKeysWithValues: definitions.map { ($0.key, $0) })
}

private typealias Properties = [String: Any]

private extension Dictionary where Key == String, Value == Any {
    func group(_ key: String) -> Properties { self[key] as? Properties ?? [:] }
    func flag(_ key: String) -> Bool? { self[key] as? Bool }
    func number(_ key: String, divisor: Double = 1) -> Double? {
        guard let n = self[key] as? NSNumber, CFGetTypeID(n) == CFNumberGetTypeID(),
              n.doubleValue.isFinite else { return nil }
        // Negative net current can arrive as a two's-complement UInt64.
        let raw = String(cString: n.objCType) == "Q" ? Double(n.int64Value) : n.doubleValue
        return raw / divisor
    }
    func positive(_ key: String, divisor: Double = 1) -> Double? {
        number(key, divisor: divisor).flatMap { $0 > 0 ? $0 : nil }
    }
}

/// The display counter belongs to one sampler. Never bridge sleep, a mode change or a driver reset.
package struct PlatformSampler {
    private var previous: (frames: Double, uptime: TimeInterval)?
    package init() {}

    private static func read(_ name: String, keys: [String]) -> Properties {
        guard let service = IORegistrySensors.firstService(name) else { return [:] }
        defer { IOObjectRelease(service) }
        var result: Properties = [:]
        for key in keys {
            result[key] = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        return result
    }

    mutating func sample() -> [HardwareSensorReading] {
        let thermal = Self.read("Sm8750Thermal", keys: ["cpu-speed-limit", "cpu0-cap-khz", "cpu1-cap-khz", "gpu-ceiling-khz"])
        let power = Self.read("ErhaiPower", keys: [
            "TelemetryValid", "PackVoltageUV", "NetChargeCurrentUA", "PackChargeCounterUAH",
            "PackCapacityHundredthPercent", "FirmwareChargeLimitUA", "ChargeModel", "AdapterContractKnown",
            "USBConnected", "ExternalOnline", "ContractMillivolts", "ContractMilliamps"
        ])
        guard !thermal.isEmpty || !power.isEmpty else { previous = nil; return [] }
        return decode([
            "Sm8750Thermal": thermal, "ErhaiPower": power,
            "AppleSmartBattery": Self.read("AppleSmartBattery", keys: [
                "BatteryData", "FullyCharged", "IsCharging", "ExternalConnected", "AvgTimeToFull", "AvgTimeToEmpty"
            ]),
            "ErhaiPump": Self.read("ErhaiPump", keys: ["PumpSession"]),
            "ErhaiPenCharger": Self.read("ErhaiPenCharger", keys: ["PenCharger"]),
            "ErhaiKeyboard": Self.read("ErhaiKeyboard", keys: ["erhai-keyboard-hall"]),
            "ErhaiBacklight": Self.read("ErhaiBacklight", keys: ["IODisplayParameters", "erhai-backlight-applied"]),
            "Sm8750Dpu": Self.read("Sm8750Dpu", keys: ["sm8750-display-scanout", "sm8750-dpu-refresh-mhz"]),
            "NativeGopDisplay": Self.read("NativeGopDisplay", keys: ["frames-shown"])
        ], uptime: ProcessInfo.processInfo.systemUptime)
    }

    package mutating func decode(_ services: [String: [String: Any]], uptime: TimeInterval) -> [HardwareSensorReading] {
        var result: [HardwareSensorReading] = []
        func add(_ key: String, _ raw: Double?) {
            guard let sensor = PlatformSensor.catalog[key], let value = sensor.kind.valid(raw) else { return }
            result.append(.init(key: key, label: sensor.meaning.title, kind: sensor.kind, value: value))
        }
        let thermal = services["Sm8750Thermal"] ?? [:]
        add("LC0Q", thermal.number("cpu-speed-limit"))
        add("CC0L", thermal.positive("cpu0-cap-khz", divisor: 1000))
        add("CC1L", thermal.positive("cpu1-cap-khz", divisor: 1000))
        add("CG0L", thermal.positive("gpu-ceiling-khz", divisor: 1000))

        if let power = services["ErhaiPower"], power.flag("TelemetryValid") == true {
            let volts = power.positive("PackVoltageUV", divisor: 1e6)
            let amps = power.number("NetChargeCurrentUA", divisor: 1e6)
            add("VB0Q", volts)
            add("IB0Q", amps)
            if let volts, let amps {
                add("PB0Q", SystemTelemetry.watts(millivolts: volts * 1000, milliamps: amps * 1000))
            }
            add("QB0Q", power.number("PackChargeCounterUAH", divisor: 1000))
            add("SB0Q", power.number("PackCapacityHundredthPercent", divisor: 100))
            if let battery = services["AppleSmartBattery"] {
                add("QB0F", battery.group("BatteryData").positive("FullChargeCapacity"))
                // 65535 (unknown) is outside the validated duration range.
                if battery.flag("IsCharging") == true, battery.flag("FullyCharged") != true {
                    add("RB0F", battery.positive("AvgTimeToFull"))
                } else if battery.flag("ExternalConnected") == false, battery.flag("IsCharging") == false {
                    add("RB0E", battery.positive("AvgTimeToEmpty"))
                }
            }
            if power.flag("USBConnected") == true, power.number("ExternalOnline") == 1 {
                add("IB0L", power.positive("FirmwareChargeLimitUA", divisor: 1e6))
                add("VB0F", power.group("ChargeModel").positive("FloatMV", divisor: 1000))
                if power.flag("AdapterContractKnown") == true {
                    let v = power.positive("ContractMillivolts", divisor: 1000)
                    let a = power.positive("ContractMilliamps", divisor: 1000)
                    add("VU0Q", v)
                    add("IU0Q", a)
                    if let v, let a { add("PU0Q", v * a) }
                }
            }
        }
        if let pump = services["ErhaiPump"]?.group("PumpSession"), pump.flag("Ready") == true,
           pump.flag("Faulted") == false, pump.flag("Delivering") == true {
            add("IP0Q", pump.number("IbusPrimaryMA", divisor: 1000))
            add("IP1Q", pump.number("IbusSecondaryMA", divisor: 1000))
            add("VP0Q", pump.positive("VbusMV", divisor: 1000))
            add("VP1Q", pump.positive("VbatMV", divisor: 1000))
        }
        if let pen = services["ErhaiPenCharger"]?.group("PenCharger"), pen.flag("Ready") == true,
           pen.flag("Attached") == true, pen.flag("Charging") == true {
            let v = pen.positive("TxVoltageMV", divisor: 1000)
            let a = pen.number("TxCurrentMA", divisor: 1000)
            add("VS0Q", v)
            add("IS0Q", a)
            if let v, let a { add("PS0Q", v * a) }
        }
        add("HK0Q", services["ErhaiKeyboard"]?.number("erhai-keyboard-hall"))
        if let light = services["ErhaiBacklight"], light.flag("erhai-backlight-applied") == true {
            add("LD0Q", light.group("IODisplayParameters").group("BrightnessMilliNits").number("value", divisor: 1000))
        }
        if let dpu = services["Sm8750Dpu"], dpu.flag("sm8750-display-scanout") == true {
            add("RD0Q", dpu.positive("sm8750-dpu-refresh-mhz", divisor: 1000))
            if let frames = services["NativeGopDisplay"]?.number("frames-shown"), frames >= 0, uptime.isFinite {
                if let last = previous, frames >= last.frames, (0.1...15).contains(uptime - last.uptime) {
                    add("FD0Q", (frames - last.frames) / (uptime - last.uptime))
                }
                previous = (frames, uptime)
            } else { previous = nil }
        } else { previous = nil }
        return result
    }
}
