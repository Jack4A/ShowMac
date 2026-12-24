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
        let sensor=readings.thermalMetrics.first{$0.sensor != nil}
        let temperature=sensor.map{history.points($0,minutes:2).filter{$0.value != nil}} ?? []
        let showPower=electricity.watts[source] != nil && !power.isEmpty
        let showTemperature = !expanded && !temperature.isEmpty
        // GPU temperature has its own card when available, with a distinct
        // color tone (Plum) so it reads separately from CPU temperature.
        let gpuSensor=readings.thermalMetrics.first{$0 == .gpuTemperature}
        let gpuPoints=gpuSensor.map{history.points($0,minutes:2).filter{$0.value != nil}} ?? []
        let showGPU = !expanded && !gpuPoints.isEmpty
        if showPower || showTemperature || showGPU {
            HStack(spacing:layout.gap) {
                if showPower {
                    LiveTrend(title:"功率趋势",kind:.power,points:power,range:range,hoverOffset:$hoverOffset) {
                        onOpen(.power)
                    }
                }
                if showTemperature,let sensor {
                    LiveTrend(title:sensor.title,kind:sensor,points:temperature,range:range,hoverOffset:$hoverOffset) {
                        onOpen(sensor)
                    }
                }
                if showGPU,let gpuSensor {
                    LiveTrend(title:gpuSensor.title,kind:gpuSensor,points:gpuPoints,range:range,hoverOffset:$hoverOffset) {
                        onOpen(gpuSensor)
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
    private var unit:String {
        guard let kind else { return "W" }
        if kind.isPower { return "W" }
        if kind == .gpuClock { return "MHz" }
        if kind == .gpuMemory { return "MB" }
        return "°C"
    }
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
        // The whole tile is a single button, matching ResourceTile /
        // ElectricityOverviewCard / ThermalReading. Hover state comes from
        // OverviewButtonStyle so all Live tiles highlight the same way.
        Button(action:onOpen) {
            VStack(spacing:6) {
                HStack(spacing:6) {
                    AppGlyph(kind.map(MonitorAppearance.symbol) ?? "bolt.fill",tint:tone,size:18)
                    Text(L(title)).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.8)
                    OverviewChevron()
                    Spacer(minLength:2)
                    // Header only carries one right-aligned numeric. The chart
                    // x-axis already labels time; a hover-time label here would
                    // fight the reading for horizontal space on a 3-card row.
                    if (kind == nil || kind?.isPower == true),hoverOffset == nil,let powerRange {
                        Text(powerRange).font(AppTypography.number(14,weight:.semibold)).foregroundColor(tone)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    } else if kind != nil && kind?.isPower == false,hoverOffset == nil,let average=temperatureAverage {
                        Text(average).font(AppTypography.number(14,weight:.semibold))
                            .foregroundColor(tone).lineLimit(1).minimumScaleFactor(0.8)
                    } else if let value=sample?.value {
                        let level=warningsEnabled ? MetricWarningBands.level(value,kind:kind):.normal
                        Text(ElectricityFormat.number(value,maximum:1)+" "+unit)
                            .font(AppTypography.number(16,weight:.semibold)).foregroundColor(level.readingColor(normal:tone))
                    }
                }.frame(maxWidth:.infinity,minHeight:22)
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
            }
            .contentShape(RoundedRectangle(cornerRadius:14))
        }
        .buttonStyle(OverviewButtonStyle())
        .help(L(title)+" · "+L("最近 2 分钟"))
        .subtlePanel(padding:layout.wide ? 18:(layout.short ? 11:14))
        .accessibilityIdentifier("overviewTrend."+(kind?.rawValue ?? "power"))
            // Power-range labels like "18.7–38.7 W" are wider than a
            // temperature average, so give the power card a slightly larger
            // share of the row instead of splitting into three equal columns.
            .layoutPriority(kind == nil ? 1.3:1)
    }
}
