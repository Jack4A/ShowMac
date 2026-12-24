import SwiftUI
import ThermalCore

/// The two charts share a time window and pointer. Their vertical scales and sampling rates differ.
struct OverviewTrends:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    let expanded:Bool
    let onOpen:(MetricKind)->Void
    @ObservedObject private var readings:LiveReadings
    @ObservedObject private var history:MetricHistoryStore
    @ObservedObject private var electricity:ElectricityHistoryStore
    @State private var hoverOffset:TimeInterval?

    init(model:AppModel,expanded:Bool,onOpen:@escaping (MetricKind)->Void) {
        self.model=model;self.expanded=expanded;self.onOpen=onOpen
        readings=model.readings;history=model.metricHistory;electricity=model.electricity
    }

    var body:some View {
        let range=DateInterval(start:history.end.addingTimeInterval(-120),end:history.end)
        let source=electricity.source
        let power=electricity.powerHistory.recentRecords(source:source,in:range)
        // Charging has its own persistent ElectricitySource. Show a dedicated card
        // so it does not hide behind the source dropdown. The card only appears
        // once the device has been seen charging (so it does not eat vertical
        // space on a desktop that is never plugged in), and remains visible for
        // 30 days of history via the hourly power aggregator.
        let chargingPower=electricity.powerHistory.recentRecords(source:.charging,in:range)
        let sensor=readings.thermalMetrics.first{$0.sensor != nil}
        let temperature=sensor.map{history.points($0,minutes:2).filter{$0.value != nil}} ?? []
        let showPower=electricity.watts[source] != nil && !power.isEmpty
        // Always-on entry point once charging has been seen at least once. The
        // 2-minute sparkline becomes empty when unplugged, but the card stays
        // as a clear navigation path into the charging history view.
        let showCharging=electricity.sources.contains(.charging)
        let showTemperature = !expanded && !temperature.isEmpty
        if showPower || showCharging || showTemperature {
            HStack(spacing:layout.gap) {
                if showPower {
                    LiveTrend(title:"功率趋势",kind:nil,points:power,range:range,hoverOffset:$hoverOffset) {
                        model.navigation.page = .electricity
                    }
                }
                if showCharging {
                    LiveTrend(title:"充电功率",kind:nil,points:chargingPower,range:range,hoverOffset:$hoverOffset) {
                        model.electricity.selectSource(.charging)
                        model.navigation.page = .electricity
                    }
                }
                if showTemperature,let sensor {
                    LiveTrend(title:sensor.title,kind:sensor,points:temperature,range:range,hoverOffset:$hoverOffset) {
                        onOpen(sensor)
                    }
                }
            }
        }
    }
}

private struct LiveTrend:View {
    @Environment(\.consoleLayout) private var layout
    let title:String
    let kind:MetricKind?
    let points:[MetricPoint]
    let range:DateInterval
    @Binding var hoverOffset:TimeInterval?
    let onOpen:()->Void
    @AppStorage("menuCPUWarnings") private var warningsEnabled=true

    private var tone:Color {kind.map(MonitorAppearance.color) ?? MonitorAppearance.energy}
    private var unit:String {kind == nil ? "W":"°C"}
    // The summary above stays live. Reserve the chart header for the range or inspected sample.
    private var powerRange:String? {
        let values=points.compactMap(\.value)
        guard let low=values.min(),let high=values.max() else{return nil}
        let lo=ElectricityFormat.number(low,maximum:1),hi=ElectricityFormat.number(high,maximum:1)
        return (lo == hi ? lo:lo+"–"+hi)+" W"
    }
    private var temperatureAverage:String? {
        let values=points.compactMap(\.value)
        guard !values.isEmpty else{return nil}
        return ElectricityFormat.number(values.reduce(0,+)/Double(values.count),maximum:1)+" °C"
    }
    private var selected:MetricPoint? {
        guard let hoverOffset else{return nil}
        let inspected=range.end.addingTimeInterval(hoverOffset)
        return ElectricityPowerHistory.nearest(in:Dictionary(grouping:points,by:\.segment),at:inspected,pointTolerance:1)
    }
    var body:some View {
        let sample=selected
        let runs=MetricWarningBands.runs(points,kind:kind,enabled:warningsEnabled)
        let start=range.start.timeIntervalSince1970
        let end=range.end.timeIntervalSince1970
        VStack(spacing:6) {
            Button(action:onOpen) {
                HStack(spacing:6) {
                    AppGlyph(kind.map(MonitorAppearance.symbol) ?? "bolt.fill",tint:tone,size:18)
                    Text(L(title)).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.8)
                    OverviewChevron()
                    Spacer(minLength:2)
                    if let sample {
                        Text(MetricPlotView.clock(sample.date)).font(AppTypography.number(11)).foregroundColor(Palette.secondaryText)
                    }
                    if kind == nil,hoverOffset == nil,let powerRange {
                        Text(powerRange).font(AppTypography.number(14,weight:.semibold)).foregroundColor(tone)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    } else if kind != nil,hoverOffset == nil,let average=temperatureAverage {
                        Text(String(format:L("平均 %@"),average)).font(AppTypography.number(14,weight:.semibold))
                            .foregroundColor(tone).lineLimit(1).minimumScaleFactor(0.8)
                    } else if let value=sample?.value {
                        let level=warningsEnabled ? MetricWarningBands.level(value,kind:kind):.normal
                        Text(ElectricityFormat.number(value,maximum:1)+" "+unit)
                            .font(AppTypography.number(16,weight:.semibold)).foregroundColor(level.readingColor(normal:tone))
                    }
                }.frame(maxWidth:.infinity,minHeight:22).contentShape(Rectangle())
            }.buttonStyle(.plain).help(L(title)+" · "+L("最近 2 分钟"))
            MetricPlotView(series:MetricPlotView.metricSeries(runs,normal:tone,filled:true),
                           xRange:start...end,yRange:MetricPlot.scale(points.compactMap(\.value),automatic:true),
                           axes:true,xTicks:[start,(start+end)/2,end],
                           xLabel:{MetricPlotView.clock(Date(timeIntervalSince1970:$0))},
                           selection:sample.flatMap{point in point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0)}},
                           selectionColor:tone,onInspect:{hoverOffset=$0.map{$0-end}})
                .frame(minHeight:layout.short ? 75:90,idealHeight:layout.short ? 75:layout.trendHeight,
                       maxHeight:min(400,layout.size.height*0.39)).onDisappear{hoverOffset=nil}
                .accessibilityElement(children:.ignore)
                .accessibilityLabel(L(title)+" · "+L("最近 2 分钟"))
        }.subtlePanel(padding:layout.wide ? 18:(layout.short ? 11:14))
            .accessibilityIdentifier("overviewTrend."+(kind?.rawValue ?? "power"))
    }
}
