import SwiftUI
import ThermalCore

/// The totals describe the scan, independently of subsequent list filters.
/// In particular, an application's size is not a recommendation to remove it.
struct CareBreakdown:View {
    let module:CareModule
    let rows:[CareEntry]
    private struct Part:Identifiable {
        let id:String
        let amount:Int64
        let color:Color
    }
    private func parts(bytes:Bool)->[Part] {
        if module == .protection {
            let count=rows.filter(\.attention).count
            return [Part(id:"无需复核",amount:Int64(rows.count-count),color:Palette.violet),
                    Part(id:"待复核",amount:Int64(count),color:Palette.warmReading)].filter{$0.amount>0}
        }
        let groups=Dictionary(grouping:rows,by:\.kind)
        let totals=CareKind.allCases.compactMap {kind -> (String,Int64)? in
            guard let group=groups[kind] else{return nil}
            let weight=bytes ? group.reduce(Int64(0)){$0+($1.bytes ?? 0)}:Int64(group.count)
            return weight>0 ? (kind.rawValue,weight):nil
        }.sorted{$0.1>$1.1}
        let colors=[Palette.violet,Palette.violet.opacity(0.76),Palette.violet.opacity(0.54)]
        var result=totals.prefix(3).enumerated().map{Part(id:$1.0,amount:$1.1,color:colors[$0])}
        if totals.count>3 {
            result.append(Part(id:"其他",amount:totals.dropFirst(3).reduce(0){$0+$1.1},color:Palette.secondaryText))
        }
        return result
    }
    var body:some View {
        let total=rows.reduce(Int64(0)){$0+($1.bytes ?? 0)}
        let bytes=total>0
        let value=bytes ? careBytes(total):String(format:L("%d 项"),rows.count)
        let list=parts(bytes:bytes)
        let weight=max(1,list.reduce(Int64(0)){$0+$1.amount})
        HStack(spacing:28) {
            VStack(alignment:.leading,spacing:5) {
                Text(L(bytes ? "磁盘占用":"检查结果")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                Text(value).font(AppTypography.number(28,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                if bytes {
                    Text(String(format:L("已检查 %d 项"),rows.count)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
            }.frame(width:158,alignment:.leading)
            VStack(spacing:8) {
                ForEach(list) {part in
                    HStack(spacing:10) {
                        Text(L(part.id)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            .frame(width:110,alignment:.leading).lineLimit(1).minimumScaleFactor(0.8)
                        LevelTrack(fraction:Double(part.amount)/Double(weight),color:part.color,height:7)
                        Text(bytes ? careBytes(part.amount):String(format:L("%d 项"),Int(part.amount)))
                            .font(AppTypography.number(12)).frame(width:84,alignment:.trailing).lineLimit(1)
                    }.accessibilityElement(children:.combine)
                }
            }
        }.padding(.vertical,2)
    }
}

extension CareKind {
    var toolSymbol:String {
        switch self {
        case .cache:return "externaldrive"
        case .log:return "doc.text"
        case .build:return "hammer"
        case .mail:return "envelope"
        case .trash:return "trash"
        case .preference:return "gearshape"
        case .versions:return "clock"
        case .security,.signature,.threat:return "shield"
        case .login:return "person"
        case .agent:return "bolt"
        case .daemon:return "gearshape.2"
        case .app,.leftover,.update:return "app"
        case .installer:return "shippingbox"
        case .archive:return "archivebox"
        case .screenshot:return "photo"
        case .stale,.large:return "doc"
        }
    }
}
