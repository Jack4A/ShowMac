import SwiftUI
import ThermalCore

extension ElectricityHistoryStore {
    /// Charging and discharging are intermittent. Keep the selected energy
    /// report intact while the live plot and its reading switch together.
    var overviewPowerSource:ElectricitySource {
        let selected=source
        if (selected == .charging || selected == .battery),watts[selected] == nil,watts[.system] != nil {
            return .system
        }
        return selected
    }
}

extension ElectricitySource {
    var todayTitle:String {
        switch self {
        case .system:return "今日用电"
        case .dcInput:return "今日输入"
        case .charging:return "今日充电"
        case .battery:return "今日放电"
        }
    }

    var overviewMetric:MetricKind? {
        switch self {
        case .system:return .power
        case .charging:return .chargingPower
        case .battery:return .dischargingPower
        case .dcInput:return nil
        }
    }

    var powerSymbol:String {overviewMetric.map(MonitorAppearance.symbol) ?? "cable.connector"}
}

struct ElectricityOverviewCard:View {
    @Environment(\.consoleLayout) private var layout
    let store:ElectricityHistoryStore
    let watts:Double?
    let today:ElectricityTotals
    let now:Date
    let onOpen:()->Void
    var onOpenMetric:((MetricKind)->Void)? = nil

    /// Use the caption for battery flow so plugging in never changes column widths.
    private var batteryFlow:(ElectricitySource,MetricKind,Double)? {
        for source in [ElectricitySource.charging,.battery] where source != store.overviewPowerSource {
            if let watts=store.watts[source],let metric=source.overviewMetric {return (source,metric,watts)}
        }
        return nil
    }

    var body:some View {
        if let watts {
            let source=store.overviewPowerSource
            let liveTotals=source == store.source ? today:store.history.totals(source:source,in:ElectricityPeriod.day.interval(containing:now))
            let average=liveTotals.averageWatts.map{L("今日平均")+" "+ElectricityFormat.number($0,maximum:1)+" W"}
            let flow=batteryFlow
            VStack(alignment:.leading,spacing:5) {
                Button {open(source.overviewMetric)} label:{
                    VStack(alignment:.leading,spacing:5) {
                        heading(source.title,symbol:source.powerSymbol)
                        MetricValue(value:ElectricityFormat.number(watts,maximum:1),unit:"W",size:30,
                                    weight:.semibold,minimumScale:0.72).frame(minHeight:34)
                        if flow == nil,let average {caption(average)}
                    }.contentShape(Rectangle())
                }.buttonStyle(OverviewButtonStyle(outset:flow == nil ? 8:3))
                    .help([L(source.detail),average].compactMap{$0}.joined(separator:" · "))
                    .accessibilityIdentifier("powerOverviewCard")
                if let (source,kind,value)=flow {
                    Button {open(kind)} label:{
                        HStack(spacing:4) {
                            if kind == .chargingPower {
                                AppGlyph(MonitorAppearance.symbol(kind),tint:MonitorAppearance.color(kind),size:13)
                            }
                            caption(L(kind.title)+" "+ElectricityFormat.number(value,maximum:1)+" W")
                            OverviewChevron()
                        }.contentShape(Rectangle())
                    }.buttonStyle(OverviewButtonStyle(outset:3))
                        .help(L(kind.title)+" · "+L("指标详情"))
                        .accessibilityIdentifier("powerOverviewCard."+source.rawValue)
                }
            }.frame(minWidth:0,maxWidth:.infinity,alignment:.leading)
        }
        if today.observedSeconds>0 {
            if watts != nil {Divider().frame(height:52).opacity(0.5)}
            let cost=today.cost(rate:store.rate).map{ElectricityFormat.money($0,currency:store.currency)}
            // Early in a recording, six decimals of kWh can hide the significant digits.
            let small=today.wattHours>0 && today.wattHours<10
            let energy=small ? ElectricityFormat.number(today.wattHours,maximum:3):ElectricityFormat.energy(today.kilowattHours)
            Button(action:onOpen) {
                VStack(alignment:.leading,spacing:5) {
                    heading(store.source.todayTitle,symbol:ConsolePage.electricity.symbol)
                    HStack(spacing:5) {
                        MetricValue(value:energy,unit:small ? "Wh":L("度"),size:26,minimumScale:0.72).layoutPriority(1)
                        Spacer(minLength:0)
                        hourlyBars.frame(minWidth:24,maxWidth:layout.wide ? 125:68).frame(height:26)
                    }.frame(minHeight:34)
                    caption(cost ?? ElectricityFormat.duration(today.observedSeconds))
                }.frame(minWidth:0,maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(OverviewButtonStyle())
                .help(ElectricityFormat.energyLabel(today.kilowattHours))
                .accessibilityIdentifier("electricityOverviewCard")
        }
    }

    private func open(_ metric:MetricKind?) {
        if let metric,let onOpenMetric {onOpenMetric(metric)} else {onOpen()}
    }

    private func heading(_ title:String,symbol:String)->some View {
        HStack(spacing:6) {
            AppGlyph(symbol,tint:MonitorAppearance.energy,size:18)
            caption(L(title))
            Spacer(minLength:0)
            OverviewChevron()
        }
    }

    private func caption(_ text:String)->some View {
        Text(text).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            .lineLimit(1).minimumScaleFactor(0.8)
    }

    private var hourlyBars:some View {
        let source=store.source
        let hours=ElectricityPeriod.day.chartIntervals(containing:now).map{store.history.totals(source:source,in:$0)}
        let peak=hours.map(\.wattHours).max() ?? 0
        return GeometryReader {proxy in
            if let start=hours.firstIndex(where:{$0.observedSeconds>0}),let end=hours.lastIndex(where:{$0.observedSeconds>0}) {
                let step=min(layout.wide ? 13:8,proxy.size.width/CGFloat(end-start+1))
                ForEach(start...end,id:\.self) {index in
                    let hour=hours[index]
                    if hour.observedSeconds>0 {
                        let height=peak>0 ? max(1,proxy.size.height*CGFloat(hour.wattHours/peak)):1
                        RoundedRectangle(cornerRadius:1.5,style:.continuous)
                            .fill(MonitorAppearance.energy.opacity(index==end ? 1:0.68))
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
            return MetricPlotView.Series(id:"power:\(segment)",points:points.compactMap{point in point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0,segment:segment)}},color:MonitorAppearance.energy,filled:true,markers:points.count==1)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            MetricPlotView(series:series,xRange:range.start.timeIntervalSince1970...range.end.timeIntervalSince1970,
                           yRange:MetricPlot.scale(records.compactMap(\.value),automatic:true,upper:100),axes:!compact,
                           xTicks:compact ? nil:[0.06,0.5,0.94].map{range.start.timeIntervalSince1970+range.duration*$0},
                           xLabel:range.duration<180 ? MetricPlotView.timeLabel(span:range.duration):{ElectricityFormat.powerAxis(Date(timeIntervalSince1970:$0),duration:range.duration)},
                           selection:inspected.flatMap{point in point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0)}},selectionColor:MonitorAppearance.energy,
                           placeholder:compact ? nil:L("尚无实测功率明细"),onInspect:compact ? nil:inspect)
                .accessibilityLabel(L("实测功率曲线"))
                .appOverlay(alignment:(inspected?.date ?? range.end)<range.start.addingTimeInterval(range.duration/2) ? .topTrailing:.topLeading) {
                    if !compact,let inspected,let watts=inspected.value {
                        ChartReadout(date:inspected.date,value:ElectricityFormat.number(watts,maximum:2)+" W",
                                     mode:range.duration>90000 ? ElectricityFormat.date(inspected.date):nil,color:MonitorAppearance.energy)
                    }
                }
        }
    }
    private func inspect(_ value:Double?) {
        guard let value else{inspected=nil;return}
        inspected=ElectricityPowerHistory.nearest(in:groups,at:Date(timeIntervalSince1970:value),pointTolerance:range.duration/600)
    }
}
