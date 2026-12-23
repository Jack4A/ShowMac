import SwiftUI
import ThermalCore

struct TokenActivityCard:View {
    let days:[ActivityDay<Int64>]
    @Binding var selection:UsageSelection
    var body:some View {
        UsageCalendar(days:days,title:L("活跃记录"),count:String(format:L("%d 天活跃"),days.filter{($0.total ?? 0)>0}.count),
                      color:TokenUsageChart.inputColor,magnitude:{Double($0)},formatted:{TokenFormat.number($0)+" tokens"},
                      selection:$selection)
            .accessibilityIdentifier("tokenActivity")
    }
}

struct TokenModelShare:View {
    let distribution:TokenModelDistribution
    @State private var hovered:Int?
    private let colors=[TokenUsageChart.inputColor,Palette.jade,Palette.ochre,Palette.graphite]

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(L("模型分布")).font(AppTypography.section)
            HStack(spacing:18) {
                ZStack {
                    ForEach(distribution.slices) {slice in
                        let gap=distribution.slices.count>1 ? min(0.004,slice.fraction/6):0
                        Circle().trim(from:slice.start+gap,to:slice.end-gap)
                            .stroke(colors[slice.id],style:StrokeStyle(lineWidth:10,lineCap:.butt))
                            .rotationEffect(.degrees(-90)).opacity(hovered==nil || hovered==slice.id ? 1:0.35)
                    }
                    VStack(spacing:1) {
                        Text(String(distribution.modelCount)).font(AppTypography.number(23,weight:.semibold))
                        Text(L("模型")).font(.system(size:11)).foregroundColor(Palette.secondaryText)
                    }
                }.frame(width:84,height:84).padding(6).accessibilityElement(children:.combine)
                VStack(spacing:10) {
                    ForEach(distribution.slices) {slice in
                        HStack(spacing:6) {
                            Circle().fill(colors[slice.id]).frame(width:8,height:8)
                            Text(slice.name).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength:0)
                            Text(TokenFormat.percent(slice.fraction)).appMonospacedDigit().fixedSize()
                                .foregroundColor(Palette.secondaryText)
                        }.font(AppTypography.caption).contentShape(Rectangle())
                            .help(slice.name+" · "+TokenFormat.number(slice.total)+" tokens")
                            .onHover {inside in
                                if inside {hovered=slice.id} else if hovered==slice.id {hovered=nil}
                            }.accessibilityElement(children:.combine)
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }.frame(maxWidth:.infinity,alignment:.leading).frame(height:160).subtlePanel(padding:16)
            .accessibilityElement(children:.contain).accessibilityIdentifier("tokenModels")
    }
}
