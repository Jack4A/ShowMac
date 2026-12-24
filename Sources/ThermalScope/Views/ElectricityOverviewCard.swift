import SwiftUI
import ThermalCore

struct ElectricityOverviewCard:View {
    @Environment(\.consoleLayout) private var layout
    let store:ElectricityHistoryStore
    let watts:Double?
    let today:ElectricityTotals
    let now:Date
    let onOpen:()->Void
    // Optional: when provided, every column opens its corresponding
    // MetricDetail page (systemwatts / chargingPower / dischargingPower),
    // matching how CPU / temperature / memory tiles behave on the home page.
    // Falls back to the legacy `onOpen` (Electricity page) otherwise.
    var onOpenMetric:((MetricKind)->Void)? = nil
    var body:some View {
        if let watts {
            let average=today.averageWatts.map{L("今日平均")+" "+ElectricityFormat.number($0,maximum:1)+" W"}
            reading(title:store.source.title,symbol:"bolt.fill",value:ElectricityFormat.number(watts,maximum:1),
                    unit:"W",caption:average,live:true)
                .help(L(store.source.detail))
                .accessibilityIdentifier("powerOverviewCard")
        }
        if today.observedSeconds>0 {
            if watts != nil {Divider().frame(height:52).opacity(0.5)}
            let cost=today.cost(rate:store.rate).map{ElectricityFormat.money($0,currency:store.currency)}
            // Early in a recording, six decimals of kWh can hide the significant digits.
            let small=today.wattHours>0 && today.wattHours<10
            let energy=small ? ElectricityFormat.number(today.wattHours,maximum:3):ElectricityFormat.energy(today.kilowattHours)
            reading(title:"今日用电",symbol:ConsolePage.electricity.symbol,value:energy,
                    unit:small ? "Wh":L("度"),caption:cost ?? ElectricityFormat.duration(today.observedSeconds),live:false)
                .help(ElectricityFormat.energyLabel(today.kilowattHours))
                .accessibilityIdentifier("electricityOverviewCard")
        }
        // Extra columns for charging / discharging. Each becomes visible when the
        // matching source currently has a live watt reading OR has logged any
        // energy today, so the row keeps its width when neither is present
        // (e.g. desktops, devices that have never been on battery).
        auxPowerColumn(source:.charging,symbol:"bolt.fill")
        auxPowerColumn(source:.battery,symbol:"bolt")
    }

    /// One extra column for a single ElectricitySource (charging or discharging).
    /// If neither live watts nor today's energy is present, nothing is rendered.
    private func auxPowerColumn(source:ElectricitySource,symbol:String)->some View {
        let live=store.watts[source]
        let totals=store.history.totals(source:source,in:ElectricityPeriod.day.interval(containing:now))
        // Only show a column while that source is actively reporting live watts.
        // Showing 充电 and 放电 simultaneously just because both have history
        // would crowd the card into four narrow columns; the active state can
        // only be one of them at a time, so at most ONE aux column is visible.
        // If the user has already picked this source in the dropdown, the
        // existing primary column to the left already covers it — skip the
        // duplicate aux column too.
        guard live != nil,source != store.source else { return AnyView(EmptyView()) }
        return AnyView(
            HStack(spacing:12) {
                Divider().frame(height:52).opacity(0.5)
                let value=ElectricityFormat.number(live!,maximum:1)
                let caption=L("今日")+" "+ElectricityFormat.energy(totals.kilowattHours)+L("度")
                reading(title:source.title,symbol:symbol,value:value,
                        unit:" W",caption:caption,live:true,preferredSource:source)
                    .help(L(source.detail))
            }.accessibilityIdentifier("powerOverviewCard."+source.rawValue)
        )
    }

    private func reading(title:String,symbol:String,value:String,unit:String,caption:String?,live:Bool,preferredSource:ElectricitySource? = nil)->some View {
        // Which MetricKind corresponds to this column? Map .system (设备总功耗)
        // to systemWatts and the charging/discharging columns to their
        // dedicated metric kinds. .dcInput falls back to Electricity page.
        let source=preferredSource ?? store.source
        let metric:MetricKind?
        switch source {
        case .system:metric = .power
        case .charging:metric = .chargingPower
        case .battery:metric = .dischargingPower
        case .dcInput:metric = nil
        }
        return Button(action: {
            if let preferredSource { store.selectSource(preferredSource) }
            if let onOpenMetric,let metric {onOpenMetric(metric)} else {onOpen()}
        }) {
            VStack(alignment:.leading,spacing:5) {
                HStack {
                    Label {
                        Text(L(title)).foregroundColor(Palette.secondaryText).lineLimit(1).minimumScaleFactor(0.8)
                    } icon:{
                        AppGlyph(symbol,tint:MonitorAppearance.energy,size:18)
                    }.font(AppTypography.caption)
                    Spacer(minLength:4)
                    OverviewChevron()
                }
                HStack(spacing:5) {
                MetricValue(value:value,unit:unit,size:live ? 30:26,weight:live ? .semibold:.medium,minimumScale:0.72,
                                foreground:Palette.primaryText).layoutPriority(1)
                    Spacer(minLength:0)
                    if !live {hourlyBars.frame(minWidth:24,maxWidth:layout.wide ? 125:68).frame(height:26)}
                }.frame(minHeight:34)
                if let caption {
                    Text(caption).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle())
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
