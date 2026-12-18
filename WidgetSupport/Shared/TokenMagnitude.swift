import Foundation

/// Shared abbreviations keep the widget and the app in the same units.
public enum TokenMagnitude {
    public static func parts(_ value:Int64,language:String)->(value:String,unit:String) {
        let threshold:Int64=language.hasPrefix("zh") ? 10000:1000
        let formatter=NumberFormatter();formatter.locale=Locale(identifier:language);formatter.numberStyle = .decimal;formatter.usesGroupingSeparator=value<threshold;formatter.maximumFractionDigits=2
        guard value>=threshold else{return (formatter.string(from:NSNumber(value:value)) ?? String(value),"")}
        let divisor:Double,unit:String
        if language.hasPrefix("zh") {
            let traditional=language.hasPrefix("zh-Hant") || language.hasPrefix("zh-TW") || language.hasPrefix("zh-HK") || language.hasPrefix("zh-MO")
            let units:[(Int64,String)]=[(1_000_000_000_000,traditional ? "萬億":"万亿"),(100_000_000,traditional ? "億":"亿"),(10_000,traditional ? "萬":"万")]
            let scale=units.first{value >= $0.0}!
            divisor=Double(scale.0);unit=scale.1
        } else {
            divisor=value>=1_000_000_000 ? 1_000_000_000:(value>=1_000_000 ? 1_000_000:1000)
            unit=divisor==1_000_000_000 ? "B":(divisor==1_000_000 ? "M":"K")
        }
        return (formatter.string(from:NSNumber(value:Double(value)/divisor)) ?? "—",unit)
    }
}
