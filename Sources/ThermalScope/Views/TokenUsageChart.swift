import SwiftUI
import ThermalCore

/// Inspecting a bucket should only redraw the chart, not the report and agent list.
struct TokenUsageChart:View {
    @Environment(\.consoleLayout) private var layout
    @Environment(\.usagePlotHeight) private var plotHeight
    private let buckets:[TokenUsageBucket]
    let period:ElectricityPeriod
    @State private var hovered:Date?
    @State private var pinned:Date?
    private var selection:Date? {hovered ?? pinned}
    private let compact:Bool
    private var height:CGFloat {compact ? (layout.wide ? 106:82):plotHeight}
    static let inputColor=Palette.violet
    static let outputColor=Palette.teal
    static let otherColor=Palette.cool

    init(buckets:[TokenUsageBucket],period:ElectricityPeriod,now:Date=Date(),compact:Bool=false) {
        self.compact=compact
        self.period=period
        // Keep the full weekday context, but avoid plotting a long tail of future zeros.
        let last=buckets.lastIndex{$0.interval.start<=now || $0.requests>0}
        self.buckets=period == .week ? buckets:Array(buckets.prefix((last ?? -1)+1))
    }

    var body:some View {
        let maximum=Self.axisMaximum(buckets.map(\.counts.total).max() ?? 0)
        UsageBarGrid(height:height,top:TokenFormat.compact(maximum),middle:TokenFormat.compact(maximum/2)) {
            HStack(alignment:.bottom,spacing:0) {
                ForEach(Array(buckets.enumerated()),id:\.element.id) {index,bucket in
                    column(index,bucket,maximum:maximum)
                }
            }
            if let index=buckets.firstIndex(where:{$0.id==selection}) {
                readout(buckets[index])
                    .frame(maxWidth:.infinity,alignment:index<buckets.count/2 ? .trailing:.leading)
                    .allowsHitTesting(false)
            }
        }.accessibilityElement(children:.contain).accessibilityLabel(L("Token 用量"))
    }

    // Round up in even steps so both the upper and middle ticks are whole tokens.
    static func axisMaximum(_ peak:Int64)->Int64 {
        var magnitude:Int64=1
        while peak/magnitude>=10 {magnitude*=10}
        let step=max(2,magnitude/5)
        let extra=(step-peak%step)%step
        return peak>Int64.max-extra ? Int64.max:max(2,peak+extra)
    }

    private func column(_ index:Int,_ bucket:TokenUsageBucket,maximum:Int64)->some View {
        let counts=bucket.counts
        let selected=selection==bucket.id
        let scale=height/CGFloat(maximum)
        return Button {pinned=pinned==bucket.id ? nil:bucket.id} label:{
            VStack(spacing:6) {
                ZStack(alignment:.bottom) {
                    RoundedRectangle(cornerRadius:4).fill(selected ? Palette.controlHover:Color.clear)
                    if counts.total>0 {
                        VStack(spacing:0) {
                            Self.otherColor.frame(height:CGFloat(counts.unclassified)*scale)
                            Self.outputColor.frame(height:CGFloat(counts.output)*scale)
                            LinearGradient(gradient:Gradient(colors:[Self.inputColor,Self.inputColor.opacity(0.72)]),startPoint:.top,endPoint:.bottom)
                                .frame(height:CGFloat(counts.input)*scale)
                        }.frame(maxWidth:layout.wide ? 36:24).clipShape(RoundedRectangle(cornerRadius:4,style:.continuous))
                            .opacity(selection==nil || selected ? 0.95:0.45)
                            .padding(.horizontal,compact ? 1.5:(period == .month ? 2:3))
                    }
                }.frame(height:height)
                Text(period.axisTick(bucket.id,index:index,count:buckets.count,compact:compact)).font(.system(size:10)).foregroundColor(Palette.secondaryText)
                    .lineLimit(1).fixedSize().frame(width:0,height:13)
            }.frame(maxWidth:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover {inside in
                if inside {hovered=bucket.id} else if hovered==bucket.id {hovered=nil}
            }
            .accessibilityLabel(time(bucket)).accessibilityValue(TokenFormat.number(counts.total)+" tokens, "+details(counts))
            .accessibilityAddTraits(selected ? .isSelected:[])
    }

    private func time(_ bucket:TokenUsageBucket)->String {
        switch period {
        case .day:return ElectricityFormat.hourRange(bucket.interval)
        case .week,.month:return ElectricityFormat.date(bucket.id)
        case .year:return ElectricityFormat.period(bucket.interval,period:.month)
        }
    }
    private func details(_ counts:TokenCounts)->String {
        var parts=[L("输入")+" "+TokenFormat.number(counts.input),L("输出")+" "+TokenFormat.number(counts.output)]
        if counts.unclassified>0 {parts.append(L("未细分 Token")+" "+TokenFormat.number(counts.unclassified))}
        return parts.joined(separator:" · ")
    }
    private func readout(_ bucket:TokenUsageBucket)->some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(time(bucket)).foregroundColor(Palette.secondaryText)
                Text(TokenFormat.number(bucket.counts.total)+" tokens").fontWeight(.semibold)
            }
            Text(details(bucket.counts)).foregroundColor(Palette.secondaryText)
        }.font(.system(size:11)).appMonospacedDigit().padding(10)
            .appBackground {RoundedRectangle(cornerRadius:10).fill(Palette.surface).shadow(color:.black.opacity(0.14),radius:6,y:2)}
    }
}
