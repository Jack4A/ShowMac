import SwiftUI
import ThermalCore

/// Charts share a time window and pointer. A third plot only fits in a wide pane.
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
        let source=electricity.overviewPowerSource
        let power=electricity.powerHistory.recentRecords(source:source,in:range)
        let showPower=electricity.watts[source] != nil && !power.isEmpty
        let sensors=expanded ? []:readings.thermalMetrics.filter{$0.sensor != nil}
        let temperature=sensors.first.map{history.points($0,minutes:2).filter{$0.value != nil}} ?? []
        let showGPU=layout.wide && sensors.first == .cpuTemperature && sensors.contains(.gpuTemperature)
        let gpu=showGPU ? history.points(.gpuTemperature,minutes:2).filter{$0.value != nil}:[]
        if showPower || !temperature.isEmpty || !gpu.isEmpty {
            HStack(spacing:layout.gap) {
                if showPower {
                    LiveTrend(title:"功率趋势",kind:source.overviewMetric,points:power,range:range,hoverOffset:$hoverOffset) {
                        if let metric=source.overviewMetric {onOpen(metric)}
                        else {model.navigation.page = .electricity}
                    }
                }
                if let sensor=sensors.first,!temperature.isEmpty {
                    LiveTrend(title:sensor.title,kind:sensor,points:temperature,range:range,hoverOffset:$hoverOffset) {
                        onOpen(sensor)
                    }
                }
                if !gpu.isEmpty {
                    LiveTrend(title:MetricKind.gpuTemperature.title,kind:.gpuTemperature,points:gpu,range:range,hoverOffset:$hoverOffset) {
                        onOpen(.gpuTemperature)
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
    private var summary:String? {
        let values=points.compactMap(\.value)
        guard !values.isEmpty else{return nil}
        if kind?.sensor != nil {
            let average=ElectricityFormat.number(values.reduce(0,+)/Double(values.count),maximum:1)+" °C"
            return String(format:L("平均 %@"),average)
        }
        guard let low=values.min(),let high=values.max() else{return nil}
        let lo=ElectricityFormat.number(low,maximum:1),hi=ElectricityFormat.number(high,maximum:1)
        return (lo == hi ? lo:lo+"–"+hi)+" W"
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
        Button(action:onOpen) {
            VStack(spacing:6) {
                HStack(spacing:6) {
                    AppGlyph(kind.map(MonitorAppearance.symbol) ?? ElectricitySource.dcInput.powerSymbol,tint:tone,size:18)
                    Text(L(title)).font(AppTypography.section)
                    OverviewChevron()
                    Spacer(minLength:2)
                    if let sample,let value=sample.value {
                        Text(MetricPlotView.clock(sample.date)).font(AppTypography.number(11)).foregroundColor(Palette.secondaryText)
                        let level=warningsEnabled ? MetricWarningBands.level(value,kind:kind):.normal
                        Text(ElectricityFormat.number(value,maximum:1)+(kind?.sensor == nil ? " W":" °C"))
                            .font(AppTypography.number(14,weight:.semibold)).foregroundColor(level.readingColor(normal:tone))
                    } else if let summary {
                        Text(summary).font(AppTypography.number(14,weight:.semibold)).foregroundColor(tone)
                    }
                }.lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth:.infinity,minHeight:22)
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
            }.padding(layout.wide ? 18:(layout.short ? 11:14))
                .frame(minWidth:0,maxWidth:.infinity)
                .contentShape(RoundedRectangle(cornerRadius:14))
        }.buttonStyle(OverviewButtonStyle(panel:true))
            .help(L(title)+" · "+L("最近 2 分钟"))
            .accessibilityIdentifier("overviewTrend."+(kind?.rawValue ?? "power"))
    }
}
