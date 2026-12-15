import SwiftUI
import ThermalCore

struct ElectricityOverviewCard:View {
    let store:ElectricityHistoryStore
    let today:ElectricityTotals
    let now:Date
    let onOpen:()->Void
    var body:some View {
        let amount=ElectricityFormat.energy(today.kilowattHours)
        let cost=today.cost(rate:store.rate).map{ElectricityFormat.money($0,currency:store.currency)}
        return Button(action:onOpen) {
            VStack(alignment:.leading,spacing:5) {
                HStack {
                    Label {
                        Text(L("今日用电")).foregroundColor(Palette.secondaryText)
                    } icon:{
                        Image(systemName:"bolt.fill").foregroundColor(Palette.teal)
                    }.font(AppTypography.caption)
                    Spacer(minLength:4)
                    OverviewChevron()
                }
                HStack(spacing:5) {
                    MetricValue(value:amount,unit:L("度"),size:28).layoutPriority(1)
                    Spacer(minLength:0)
                    hourlyBars.frame(minWidth:24,maxWidth:68).frame(height:26)
                }.frame(minHeight:34)
                Text(cost ?? ElectricityFormat.duration(today.observedSeconds)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle()).accessibilityIdentifier("electricityOverviewCard")
    }

    private var hourlyBars:some View {
        let source=store.source
        let hours=ElectricityPeriod.day.chartIntervals(containing:now).map{store.history.totals(source:source,in:$0)}
        let peak=hours.map(\.wattHours).max() ?? 0
        return GeometryReader {proxy in
            if let start=hours.firstIndex(where:{$0.observedSeconds>0}),let end=hours.lastIndex(where:{$0.observedSeconds>0}) {
                let step=min(8,proxy.size.width/CGFloat(end-start+1))
                ForEach(start...end,id:\.self) {index in
                    let hour=hours[index]
                    if hour.observedSeconds>0 {
                        let height=peak>0 ? max(1,proxy.size.height*CGFloat(hour.wattHours/peak)):1
                        RoundedRectangle(cornerRadius:1.5,style:.continuous)
                            .fill(Palette.teal.opacity(index==end ? 1:0.68))
                            .frame(width:max(1,step*0.72),height:height)
                            .position(x:proxy.size.width-step*(CGFloat(end-index)+0.5),y:proxy.size.height-height/2)
                    }
                }
            }
        }.accessibilityHidden(true)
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
                           xTicks:compact ? nil:[0.06,0.5,0.94].map{range.start.timeIntervalSince1970+range.duration*$0},
                           xLabel:range.duration<180 ? MetricPlotView.timeLabel(span:range.duration):{ElectricityFormat.powerAxis(Date(timeIntervalSince1970:$0),duration:range.duration)},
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
