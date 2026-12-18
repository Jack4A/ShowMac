import Foundation
import ThermalCore
import WidgetShared

extension TokenAgentSort {
    var title:String {
        switch self {case .total:return "总 Token";case .input:return "输入";case .output:return "输出";case .cacheHitRate:return "缓存命中率";case .name:return "名称"}
    }
}
enum TokenFormat {
    static func number(_ value:Int64)->String {let f=NumberFormatter();f.locale=ElectricityFormat.locale;f.numberStyle = .decimal;return f.string(from:NSNumber(value:value)) ?? String(value)}
    static func percent(_ fraction:Double?,language:String?=nil)->String {
        guard let fraction,fraction.isFinite,(0...1).contains(fraction) else{return "—"}
        let formatter=NumberFormatter();formatter.locale=Locale(identifier:language ?? AppLocalization.shared.resolvedLanguage);formatter.numberStyle = .percent;formatter.maximumFractionDigits=1
        if fraction>0,fraction<0.001 {return "<"+(formatter.string(from:NSNumber(value:0.001)) ?? "0.1%")}
        return formatter.string(from:NSNumber(value:fraction)) ?? "—"
    }
    static func compact(_ value:Int64,language:String?=nil)->String {
        let parts=compactParts(value,language:language)
        return parts.value+parts.unit
    }
    static func compactParts(_ value:Int64,language:String?=nil)->(value:String,unit:String) {
        TokenMagnitude.parts(value,language:language ?? AppLocalization.shared.resolvedLanguage)
    }
}
