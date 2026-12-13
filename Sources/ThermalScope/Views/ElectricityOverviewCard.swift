import SwiftUI
import ThermalCore

struct ElectricityOverviewCard:View {
    @ObservedObject var store:ElectricityHistoryStore
    @ObservedObject var tokens:TokenUsageStore
    let onOpen:()->Void
    var onTokens:(()->Void)?=nil
    private var range:DateInterval {ElectricityPeriod.day.interval(containing:Date())}
    private var today:ElectricityTotals {store.history.totals(source:store.source,in:range)}
    private var energy:(value:String,unit:String) {
        let totals=today
        guard totals.observedSeconds>0 else{return ("—","")}
        return (ElectricityFormat.number(totals.kilowattHours,maximum:3),L("度"))
    }
    private var token:(value:String,unit:String) {
        guard tokens.enabled && tokens.hasScanned && !tokens.snapshot.events.isEmpty else{return ("—","")}
        return TokenFormat.compactParts(tokens.report(in:range).counts.total)
    }
    var body:some View {
        let usage=token, power=energy
        HStack(spacing:16) {
            Button(action:onOpen) {
                HStack(spacing:12) {
                    icon("bolt.fill",color:Palette.teal)
                    energySummary(power)
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.medium)).foregroundColor(Palette.secondaryText.opacity(0.65))
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(OverviewButtonStyle()).accessibilityLabel(L("今日用电")+" · "+power.value+" "+power.unit)
            Divider().frame(height:32).opacity(0.5)
            Button(action:onTokens ?? onOpen) {
                HStack(spacing:12) {
                    icon("number",color:Palette.violet)
                    tokenSummary(usage)
                    Spacer(minLength:0)
                    Image(systemName:"chevron.right").font(.system(size:10,weight:.medium)).foregroundColor(Palette.secondaryText.opacity(0.65))
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(OverviewButtonStyle()).accessibilityLabel(L("今日 Token")+" · "+usage.value+usage.unit)
        }.accessibilityElement(children:.contain).accessibilityIdentifier("electricityOverviewCard")
    }
    private func icon(_ name:String,color:Color)->some View {
        Image(systemName:name).font(.system(size:14,weight:.semibold))
            .foregroundColor(color).frame(width:30,height:30)
            .appBackground(color.opacity(0.11),in:Circle()).accessibilityHidden(true)
    }
    private func energySummary(_ amount:(value:String,unit:String))->some View {
        VStack(alignment:.leading,spacing:3) {
            Text(L("今日用电")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            HStack(spacing:8) {
                MetricValue(value:amount.value,unit:amount.unit,size:20,unitSize:11)
                if let cost=today.cost(rate:store.rate) {
                    Text(ElectricityFormat.money(cost,currency:store.currency)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
            }
        }
    }
    private func tokenSummary(_ amount:(value:String,unit:String))->some View {
        VStack(alignment:.leading,spacing:3) {
            Text(L("今日 Token")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            MetricValue(value:amount.value,unit:amount.unit,size:20,unitSize:12)
        }
    }

}

struct ElectricityPowerCurve:View {
    let records:[MetricPoint]
    let range:DateInterval
    var compact=false
    private let groups:[Int:[MetricPoint]]
    private let series:[MetricPlotView.Series]
    @State private var inspected:MetricPoint?
    init(records:[MetricPoint],range:DateInterval,compact:Bool=false) {
        self.records=records;self.range=range;self.compact=compact
        groups=Dictionary(grouping:records,by:\.segment)
        let visible=MetricPlot.decimated(records,budget:compact ? 50:500)
        let grouped=Dictionary(grouping:visible,by:\.segment)
        series=grouped.keys.sorted().map {segment in
            let points=grouped[segment]!
            return MetricPlotView.Series(id:"power:\(segment)",points:points.compactMap{point in point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0,segment:segment)}},color:Palette.teal,filled:true,markers:points.count==1)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            MetricPlotView(series:series,xRange:range.start.timeIntervalSince1970...range.end.timeIntervalSince1970,
                           yRange:MetricPlot.scale(records.compactMap(\.value),automatic:true,upper:100),axes:!compact,
                           xTicks:compact ? nil:(0...4).map{range.start.timeIntervalSince1970+range.duration*Double($0)/4},
                           xLabel:{ElectricityFormat.powerAxis(Date(timeIntervalSince1970:$0),duration:range.duration)},
                           selection:inspected.flatMap{point in point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0)}},selectionColor:Palette.teal,
                           placeholder:compact ? nil:L("尚无实测功率明细"),onInspect:compact ? nil:inspect)
                .accessibilityLabel(L("实测功率曲线"))
                .appOverlay(alignment:(inspected?.date ?? range.end)<range.start.addingTimeInterval(range.duration/2) ? .topTrailing:.topLeading) {
                    if !compact,let inspected,let watts=inspected.value {
                        ChartReadout(date:inspected.date,value:ElectricityFormat.number(watts,maximum:2)+" W",
                                     mode:range.duration>90000 ? ElectricityFormat.date(inspected.date):nil,color:Palette.teal)
                    }
                }
        }
    }
    private func inspect(_ value:Double?) {
        guard let value else{inspected=nil;return}
        inspected=ElectricityPowerHistory.nearest(in:groups,at:Date(timeIntervalSince1970:value),pointTolerance:range.duration/600)
    }
}
