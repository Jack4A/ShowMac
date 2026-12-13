import Foundation
import ThermalCore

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
        let language=language ?? AppLocalization.shared.resolvedLanguage
        let threshold:Int64=language.hasPrefix("zh") ? 10000:1000
        let formatter=NumberFormatter();formatter.locale=Locale(identifier:language);formatter.numberStyle = .decimal;formatter.usesGroupingSeparator=value<threshold;formatter.maximumFractionDigits=2
        guard value>=threshold else{return (formatter.string(from:NSNumber(value:value)) ?? String(value),"")}
        let divisor:Double,unit:String
        if language.hasPrefix("zh") {
            let traditional=language.hasPrefix("zh-Hant") || language.hasPrefix("zh-TW") || language.hasPrefix("zh-HK") || language.hasPrefix("zh-MO")
            let units:[(Int64,String)]=[(1_000_000_000_000,traditional ? "萬億":"万亿"),(100_000_000,traditional ? "億":"亿"),(10_000_000,traditional ? "千萬":"千万"),(1_000_000,traditional ? "百萬":"百万"),(10_000,traditional ? "萬":"万")]
            let scale=units.first{value >= $0.0}!
            divisor=Double(scale.0);unit=scale.1
        } else {
            divisor=value>=1_000_000_000 ? 1_000_000_000:(value>=1_000_000 ? 1_000_000:1000)
            unit=divisor==1_000_000_000 ? "B":(divisor==1_000_000 ? "M":"K")
        }
        return (formatter.string(from:NSNumber(value:Double(value)/divisor)) ?? "—",unit)
    }
}
