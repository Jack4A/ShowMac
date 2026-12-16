import SwiftUI

/// Both disk entry points present the same quantities, color roles and units.
struct DiskSummary<Actions:View>:View {
    let title:String
    let total:Int64
    let free:Int64
    var removable=false
    var health:String?=nil
    @ViewBuilder let actions:()->Actions
    private var fraction:CGFloat {max(0,min(1,CGFloat(total-free)/CGFloat(max(1,total))))}
    var body:some View {
        HStack(spacing:26) {
            ZStack {
                Circle().stroke(Palette.inset,lineWidth:11)
                if fraction>0 {
                    Circle().trim(from:0,to:fraction)
                        .stroke(Palette.violet,
                                style:StrokeStyle(lineWidth:11,lineCap:fraction>0.96 ? .butt:.round))
                        .rotationEffect(.degrees(-90))
                }
                VStack(spacing:3) {
                    Text(String(format:"%.0f%%",Double(fraction)*100)).font(AppTypography.number(23,weight:.semibold))
                    Text(L("已用空间")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }.frame(width:85)
            }.frame(width:102,height:102).padding(7).accessibilityElement(children:.combine)
            VStack(alignment:.leading,spacing:17) {
                HStack(spacing:8) {
                    Image(systemName:removable ? "externaldrive.fill":"internaldrive.fill").foregroundColor(Palette.secondaryText)
                    Text(title).font(.system(size:16,weight:.semibold)).lineLimit(1).truncationMode(.middle).help(title)
                    if let health {Text("S.M.A.R.T. · "+health).font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(1)}
                    Spacer(minLength:1)
                    actions().layoutPriority(1)
                }
                Divider().opacity(0.65)
                HStack(spacing:15) {
                    number("可用空间",free)
                    number("已用空间",total-free)
                    number("总容量",total)
                }
            }
        }.padding(20).modifier(NeutralPanelSurface())
    }
    private func number(_ name:String,_ value:Int64)->some View {
        let parts=careBytes(value).split(separator:" ",maxSplits:1)
        return VStack(alignment:.leading,spacing:5) {
            Text(L(name)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            MetricValue(value:parts.first.map(String.init) ?? "0",unit:parts.count>1 ? String(parts[1]):"",
                        size:23,unitSize:13,weight:.semibold)
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
}
