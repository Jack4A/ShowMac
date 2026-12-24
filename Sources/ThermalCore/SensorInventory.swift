import Foundation

public enum HardwareSensorKind:String,Codable,CaseIterable,Identifiable {
    case fan,temperature,power,voltage,current,frequency,illuminance,memory
    case percentage,capacity,duration,luminance,refreshRate,frameRate,signal
    public var id:String {rawValue}
    public var title:String {
        switch self {
        case .fan:return "风扇";case .temperature:return "温度";case .power:return "功耗"
        case .voltage:return "电压";case .current:return "电流";case .frequency:return "频率"
        case .illuminance:return "环境光"
        case .memory:return "显存"
        case .percentage:return "百分比"
        case .capacity:return "电荷量"
        case .duration:return "预计时长"
        case .luminance:return "屏幕亮度"
        case .refreshRate:return "刷新率"
        case .frameRate:return "画面更新率"
        case .signal:return "开关信号"
        }
    }
    public var unit:String {
        switch self {
        case .fan:return "RPM";case .temperature:return "°C";case .power:return "W"
        case .voltage:return "V";case .current:return "A";case .frequency:return "MHz"
        case .illuminance:return "lx"
        case .memory:return "MB"
        case .percentage:return "%"
        case .capacity:return "mAh"
        case .duration:return "min"
        case .luminance:return "nit"
        case .refreshRate:return "Hz"
        case .frameRate:return "fps"
        case .signal:return ""
        }
    }
    public static func smcKind(key:String,type:UInt32,size:UInt32)->Self? {
        // Only physical scalar formats; integer flags and firmware parameters are not sensors.
        let bytes=[UInt8((type>>24)&255),UInt8((type>>16)&255),UInt8((type>>8)&255),UInt8(type&255)]
        let fixed=String(bytes:bytes,encoding:.ascii) ?? ""
        let isFixed=size==2 && (fixed.hasPrefix("fp") || fixed.hasPrefix("sp"))
        guard (type==0x666c7420 && size==4) || isFixed else{return nil}
        switch key.first {case "T":return .temperature;case "P":return .power;case "V":return .voltage;case "I":return .current;default:return nil}
    }
    public func valid(_ value:Double?)->Double? {
        guard let value,value.isFinite else{return nil}
        switch self {
        case .temperature:return value>0 && value<130 ? value:nil
        case .fan:return (0...20000).contains(value) ? value:nil
        case .voltage:return (0...1000).contains(value) ? value:nil
        case .current:return abs(value)<=1000 ? value:nil
        case .power:return abs(value)<=10000 ? value:nil
        case .frequency:return value>0 && value<=100_000 ? value:nil
        case .illuminance:return value>=0 && value<1_000_000 ? value:nil
        case .memory:return value>=0 && value<=1_000_000 ? value:nil
        case .percentage:return (0...100).contains(value) ? value:nil
        case .capacity:return (0...100_000).contains(value) ? value:nil
        case .duration:return (0...10080).contains(value) ? value:nil
        case .luminance:return (0...10000).contains(value) ? value:nil
        case .refreshRate:return value>0 && value<=1000 ? value:nil
        case .frameRate:return (0...1000).contains(value) ? value:nil
        case .signal:return value==0 || value==1 ? value:nil
        }
    }
}

public struct HardwareSensorReading:Codable,Identifiable {
    public let key:String
    public let label:String
    public let kind:HardwareSensorKind
    public let value:Double?
    public var id:String {kind.rawValue+":"+key}
    public init(key:String,label:String,kind:HardwareSensorKind,value:Double?) {
        self.key=key;self.label=label;self.kind=kind;self.value=kind.valid(value)
    }
}

public enum SensorInventory {
    /// One row per actual sensor, with no display cap or fabricated physical component names.
    public static func readings(_ snapshot:Snapshot)->[HardwareSensorReading] {
        var result=snapshot.sensors.map {reading in
            HardwareSensorReading(key:reading.key,label:reading.label,kind:.temperature,value:reading.celsius)
        }
        result += snapshot.additionalSensors ?? []
        result += snapshot.fans.map {fan in
            HardwareSensorReading(key:"F\(fan.id)Ac",label:"风扇 \(fan.id+1)",kind:.fan,value:fan.rpm)
        }
        var seen=Set<String>()
        return result.filter{seen.insert($0.id).inserted}.sorted{$0.key.localizedStandardCompare($1.key) == .orderedAscending}
    }
}
