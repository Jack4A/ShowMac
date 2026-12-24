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
        if showPower || showTemperature {
            HStack(spacing:layout.gap) {
                if showPower {
                    LiveTrend(title:"功率趋势",kind:nil,points:power,range:range,hoverOffset:$hoverOffset) {
                        model.navigation.page = .electricity
                    }
                }
                if showTemperature,let sensor {
                    // If a GPU temperature probe is also available, split the CPU
                    // temperature card into two half-width columns inside the SAME
                    // footprint. Home outline stays the same as the original
                    // single-card layout; only the inside is a CPU / GPU pair.
                    let gpu=readings.thermalMetrics.first{$0 == .gpuTemperature}
                    let gpuPoints = gpu.map{history.points($0,minutes:2).filter{$0.value != nil}} ?? []
                    if let gpu,!gpuPoints.isEmpty {
                        LiveTemperatureSplit(cpu:sensor,cpuPoints:temperature,
                                             gpu:gpu,gpuPoints:gpuPoints,
                                             range:range,hoverOffset:$hoverOffset,
                                             onOpen:onOpen)
                    } else {
                        LiveTrend(title:sensor.title,kind:sensor,points:temperature,range:range,hoverOffset:$hoverOffset) {
                            onOpen(sensor)
                        }
                    }
                }
            }
        }
    }
}

/// One card that holds two side-by-side temperature sparklines (CPU on the
/// left, GPU on the right) inside the original single-card footprint. The
/// outer border, padding, and height come from the parent `subtlePanel`, so
/// layout outside this block is identical to the original CPU-only card.
private struct LiveTemperatureSplit:View {
    @Environment(\.consoleLayout) private var layout
    let cpu:MetricKind
    let cpuPoints:[MetricPoint]
    let gpu:MetricKind
    let gpuPoints:[MetricPoint]
    let range:DateInterval
    @Binding var hoverOffset:TimeInterval?
    let onOpen:(MetricKind)->Void
    var body:some View {
        HStack(spacing:layout.width<920 ? 10:16) {
            LiveTrend(title:cpu.title,kind:cpu,points:cpuPoints,range:range,
                      hoverOffset:$hoverOffset,embedded:true) {
                onOpen(cpu)
            }
            Divider()
            LiveTrend(title:gpu.title,kind:gpu,points:gpuPoints,range:range,
                      hoverOffset:$hoverOffset,embedded:true) {
                onOpen(gpu)
            }
        }.subtlePanel(padding:layout.wide ? 18:(layout.short ? 11:14))
    }
}

private struct LiveTrend:View {
    @Environment(\.consoleLayout) private var layout
    let title:String
    let kind:MetricKind?
    let points:[MetricPoint]
    let range:DateInterval
    @Binding var hoverOffset:TimeInterval?
    var embedded:Bool = false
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
                    Text(L(title)).font(embedded ? AppTypography.caption : AppTypography.section)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    OverviewChevron()
                    Spacer(minLength:2)
                    if let sample {
                        Text(MetricPlotView.clock(sample.date)).font(AppTypography.number(11)).foregroundColor(Palette.secondaryText)
                    }
                    if kind == nil,hoverOffset == nil,let powerRange {
                        Text(powerRange).font(AppTypography.number(14,weight:.semibold)).foregroundColor(tone)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    } else if kind != nil,hoverOffset == nil,let average=temperatureAverage {
                        Text(String(format:L(embedded ? "%@" : "平均 %@"),average))
                            .font(AppTypography.number(embedded ? 12 : 14,weight:.semibold))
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
        }.modifier(LiveTrendSurface(embedded:embedded,padding:layout.wide ? 18:(layout.short ? 11:14)))
            .accessibilityIdentifier("overviewTrend."+(kind?.rawValue ?? "power"))
    }
}

/// Wrapper that skips the outer card surface when embedded inside the
/// CPU/GPU split card (which supplies its own border and padding).
private struct LiveTrendSurface:ViewModifier {
    let embedded:Bool
    let padding:CGFloat
    func body(content:Content)->some View {
        if embedded {
            content
        } else {
            content.subtlePanel(padding:padding)
        }
    }
}
