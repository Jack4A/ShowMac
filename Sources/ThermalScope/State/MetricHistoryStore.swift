import SwiftUI
import ThermalCore

enum MetricKind:String,Identifiable,CaseIterable,Codable {
    case cpuTemperature,gpuTemperature,storageTemperature,cpuUsage,memory,fan,power,chargingPower,dischargingPower,battery,download,upload,gpuClock,gpuMemory
    var id:String {rawValue}
    // All four values use the slower system telemetry clock (about 25 s).
    var usesSystemTelemetry:Bool {
        switch self {
        case .memory,.battery,.chargingPower,.dischargingPower:return true
        default:return false
        }
    }
    var title:String {
        switch self {
        case .cpuTemperature:return "CPU 温度"
        case .gpuTemperature:return "GPU 温度"
        case .storageTemperature:return "存储温度"
        case .cpuUsage:return "CPU 使用率"
        case .power:return "实时功率"
        case .chargingPower:return "充电功率"
        case .dischargingPower:return "放电功率"
        case .memory:return "内存"
        case .fan:return "风扇转速"
        case .battery:return "电池"
        case .download:return "下载速度"
        case .upload:return "上传速度"
        case .gpuClock:return "GPU 时钟"
        case .gpuMemory:return "GPU 显存"
        }
    }
    var sensor:SensorCategory? {switch self {case .cpuTemperature:return .cpu;case .gpuTemperature:return .gpu;case .storageTemperature:return .storage;default:return nil}}
    var isNetwork:Bool {self == .download || self == .upload}
    var isPower:Bool {self == .power || self == .chargingPower || self == .dischargingPower}
    var allowsHourly:Bool {isPower || hourlyID != nil}
    var hourlyID:String? {
        switch self {
        case .cpuTemperature:return HourlySensors.commonID("cpu")
        case .gpuTemperature:return HourlySensors.commonID("gpu")
        case .storageTemperature:return HourlySensors.commonID("storage")
        case .gpuClock:return "frequency:CG0Q"
        case .gpuMemory:return "memory:CG0V"
        case .fan:return "common:fan"
        default:return nil
        }
    }
    var unit:String {
        if isPower {return " W"}
        if isNetwork {return " B/s"}
        if self == .fan {return " RPM"}
        if self == .gpuClock {return " MHz"}
        if self == .gpuMemory {return " MB"}
        return sensor != nil ? "°C":"%"
    }
    var fixedUpper:Double {
        if isNetwork || isPower {return 1}
        if self == .fan {return 6000}
        if self == .gpuClock {return 10000}
        if self == .gpuMemory {return 1_000_000}
        return sensor != nil ? 130:100
    }
}
@MainActor final class MetricHistoryStore:ObservableObject {
    @Published private(set) var revision=0
    private(set) var end=Date()
    private var histories:[MetricKind:MetricHistory]=[:]
    private var latestRecordDate:Date?
    private var flow=BatteryPowerFlow()
    let sensorHistory:SensorHistoryStore
    init(sensorHistory:SensorHistoryStore?=nil) {
        self.sensorHistory=sensorHistory ?? SensorHistoryStore(persistent:false)
    }

    func record(_ sample:Snapshot,telemetry:SystemTelemetry?,network:NetworkSpeed?=nil,
                menuSensors:[MenuSensorReference]=[],inventory:SensorInventorySnapshot?=nil,publish:Bool=true) {
        guard sample.date.timeIntervalSince1970.isFinite else{return}
        sensorHistory.record(sample,menuSensors:menuSensors,inventory:inventory,publish:publish)
        let telemetryDate=telemetry?.date.timeIntervalSince1970.isFinite == true ? telemetry!.date:sample.date
        end=max(latestRecordDate ?? sample.date,max(sample.date,telemetryDate))
        latestRecordDate=end
        append(.cpuUsage,value:sample.cpuUsage.flatMap{$0<=100 ? $0:nil},date:sample.date)
        append(.download,value:network?.download,date:sample.date)
        append(.upload,value:network?.upload,date:sample.date)
        append(.power,value:sample.systemWatts,date:sample.date)
        append(.fan,value:sample.fans.compactMap(\.rpm).max(),date:sample.date)
        for kind in [MetricKind.cpuTemperature,.gpuTemperature,.storageTemperature] {
            append(kind,value:sample.temperature(kind.sensor!),date:sample.date)
        }
        // GPU clock frequency (MHz) and GPU mapped memory (MB) on
        // Sm8750 / Adreno platforms. Silently nil on hardware that does not
        // report them, which the MetricHistory record ignores for plotting.
        append(.gpuClock, value:sample.additionalSensors?.first{$0.key=="CG0Q" && $0.kind == .frequency}?.value,
               date:sample.date)
        append(.gpuMemory, value:sample.additionalSensors?.first{$0.key=="CG0V" && $0.kind == .memory}?.value,
               date:sample.date)
        if let telemetry {
            append(.memory,value:telemetry.memoryPercent.flatMap{$0<=100 ? $0:nil},date:telemetry.date)
            append(.battery,value:telemetry.batteryPercent.flatMap{$0<=100 ? $0:nil},date:telemetry.date)
        }
        flow.update(sample,telemetry:telemetry)
        if telemetry != nil || histories[.chargingPower] != nil || histories[.dischargingPower] != nil {
            append(.chargingPower,value:flow.charging,date:flow.date)
            append(.dischargingPower,value:flow.discharging,date:flow.date)
        }
        if publish {resumeVisualUpdates()}
    }
    func resumeVisualUpdates(){revision &+= 1}
    private func append(_ kind:MetricKind,value:Double?,date:Date) {
        histories[kind,default:MetricHistory(maximumGap:kind.usesSystemTelemetry ? 35:15)].append(value,at:date)
    }
    func points(_ kind:MetricKind,minutes:Int)->[MetricPoint] {
        if minutes>30,let id=kind.hourlyID {return sensorHistory.hourlyPoints(for:id,minutes:minutes)}
        return histories[kind]?.window(ending:end,seconds:Double(minutes)*60) ?? []
    }
    var menuCPU:[MetricPoint] {histories[.cpuUsage]?.window(ending:end,seconds:120) ?? []}
}
