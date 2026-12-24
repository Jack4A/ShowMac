import SwiftUI
import ThermalCore

/// Keep the reading in place as the pointer moves between columns.
struct OverviewButtonStyle:ButtonStyle {
    @State private var hovered=false
    @Environment(\.colorSchemeContrast) private var contrast
    func makeBody(configuration:Configuration)->some View {
        let shape=RoundedRectangle(cornerRadius:10,style:.continuous)
        let active=configuration.isPressed || hovered
        return configuration.label
            .appBackground {
                shape.fill(Palette.violet.opacity(configuration.isPressed ? 0.14:(hovered ? 0.07:0)))
                    .padding(-8)
            }
            .appOverlay {
                if contrast == .increased && active {
                    shape.strokeBorder(Palette.violet,lineWidth:1.5).padding(-8).allowsHitTesting(false)
                }
            }
            .onHover{hovered=$0}
    }
}

struct MetricsDashboard:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var electricity:ElectricityHistoryStore
    let onOpen:(MetricKind)->Void

    init(model:AppModel,onOpen:@escaping (MetricKind)->Void) {
        self.model=model;readings=model.readings;electricity=model.electricity;self.onOpen=onOpen
    }

    var body:some View {
        let now=Date()
        let source=electricity.source
        let watts=electricity.watts[source]
        let today=electricity.history.totals(source:source,in:ElectricityPeriod.day.interval(containing:now))
        let hasPower=watts != nil || today.observedSeconds>0
        HStack(spacing:layout.gap) {
            if hasPower {
                HStack(spacing:12) {
                    ElectricityOverviewCard(store:electricity,watts:watts,today:today,now:now,
                                        onOpen:{model.navigation.page = .electricity},
                                        onOpenMetric:onOpen)
                }.padding(.horizontal,layout.wide ? 20:14)
                    .frame(maxWidth:.infinity,minHeight:layout.short ? 98:116)
                    .modifier(NeutralPanelSurface())
                    .layoutPriority(1.25)
            }
            // Thermal card carries shorter numeric labels, so it takes a
            // slightly smaller share of the row than the electricity card
            // which has to fit device watts + today's kWh + live charge or
            // discharge.
            ThermalOverview(model:model,readings:readings,onOpen:onOpen)
        }
    }
}

struct MonitorStatus:View {
    @ObservedObject var readings:LiveReadings
    let warningsEnabled:Bool
    let onMode:()->Void

    private var highTemperature:Bool {
        warningsEnabled && [MetricKind.cpuTemperature,.gpuTemperature].contains {
            MetricWarningBands.level(readings.value($0),kind:$0) == .critical
        }
    }
    var body:some View {
        HStack(spacing:12) {
            if let sample=readings.snapshot {
                if !ControlAvailability.isAppleSilicon,sample.turbo == .disabledDriverLoaded || sample.turbo == .driverNotLoaded {
                    Text(L("睿频")+" · "+L(sample.turbo == .disabledDriverLoaded ? "已关闭":"允许开启"))
                }
                if SystemCapabilities.lowPowerMode,sample.lowPower {
                    Text(L("低电量模式")+" · "+L("开启"))
                }
                if sample.needsStatusDetails || highTemperature {
                    let warning=sample.limited ? L("系统正在限制性能"):(highTemperature ? L("高温"):L("热压力")+" · "+L(sample.thermalTitle))
                    Button(action:onMode) {
                        Label(warning,systemImage:"exclamationmark.triangle.fill")
                            .foregroundColor(highTemperature || sample.thermalState>=3 ? Palette.criticalReading:Palette.warmReading)
                    }.buttonStyle(.plain).help(L("温度控制"))
                }
                Text(L("采样时间")+" "+DateFormatter.localizedString(from:sample.date,dateStyle:.none,timeStyle:.medium))
                    .appMonospacedDigit()
            }
        }.font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(1)
    }
}

struct NetworkOverview:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    let onOpen:(MetricKind)->Void

    var body:some View {
        if readings.network != nil {
            HStack(spacing:layout.wide ? 24:16) {
                speed(.download)
                Divider().frame(height:24).opacity(0.5)
                speed(.upload)
            }.padding(.horizontal,layout.wide ? 20:16).padding(.vertical,layout.short ? 11:14)
                .modifier(NeutralPanelSurface())
        }
    }

    private func speed(_ kind:MetricKind)->some View {
        let rate=NetworkRateFormat(readings.value(kind))
        return Button {onOpen(kind)} label:{
            HStack(spacing:8) {
                AppGlyph(MonitorAppearance.symbol(kind),tint:MonitorAppearance.color(kind),size:18)
                Text(L(kind.title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    .lineLimit(1).minimumScaleFactor(0.8)
                MetricValue(value:rate.value,unit:rate.unit,size:16,unitSize:11).layoutPriority(1)
                Spacer(minLength:0)
                MetricCardSparkline(points:history.points(kind,minutes:2),ending:history.end,kind:kind)
                    .frame(minWidth:34,maxWidth:.infinity).frame(height:layout.wide ? 40:28)
                OverviewChevron()
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle())
            .help(L(kind.title)+" · "+L("最近 2 分钟"))
            .accessibilityLabel(L(kind.title)+" · "+rate.text)
            .accessibilityIdentifier("network."+kind.rawValue)
    }
}

struct OverviewChevron:View {
    var body:some View {
        Image(systemName:"chevron.right").font(.system(size:10,weight:.medium))
            .foregroundColor(Palette.secondaryText.opacity(0.75)).accessibilityHidden(true)
    }
}

private struct ThermalReading:View {
    @Environment(\.consoleLayout) private var layout
    let kind:MetricKind
    let value:Double?
    let detail:String
    let level:CPULoadLevel
    let action:()->Void
    var body:some View {
        let unit=kind == .fan ? "RPM":"°C"
        let compact = !layout.wide
        let title=kind == .fan ? L("风扇"):(kind == .gpuTemperature ? "GPU":L("磁盘"))
        Button(action:action) {
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:5) {
                    AppGlyph(MonitorAppearance.symbol(kind),tint:MonitorAppearance.color(kind),size:18)
                    Text(compact ? title:L(kind.title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength:0)
                    if !compact {OverviewChevron()}
                }
                MetricValue(value:valueText(value),unit:unit,size:compact ? 21:25,unitSize:compact ? 10:12,
                            minimumScale:0.75,foreground:level.readingColor())
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle()).help(L(kind.title)+" · "+L(detail)+" · "+L("指标详情"))
            .accessibilityLabel(L(kind.title)+" · "+valueText(value)+" "+unit+" · "+L(detail))
    }
}

/// Small multiples use real samples and the same metric colors as the status panel.
struct MetricCardSparkline:View {
    @AppStorage("menuCPUWarnings") private var warningsEnabled=true
    let points:[MetricPoint]
    let ending:Date
    let kind:MetricKind
    var starting:Date?
    private var visible:[MetricPoint] {MetricPlot.decimated(points,budget:50)}
    private var scale:ClosedRange<Double> {
        MetricPlot.scale(visible.compactMap(\.value),automatic:!kind.isNetwork,upper:kind.fixedUpper)
    }
    private var tone:Color {MonitorAppearance.color(kind)}
    private var runs:[CPULoadRun] {MetricWarningBands.runs(points,kind:kind,enabled:warningsEnabled,budget:50)}
    @ViewBuilder var body:some View {
        MetricPlotView(series:MetricPlotView.metricSeries(runs,normal:tone,filled:true),xRange:(starting ?? ending.addingTimeInterval(-120)).timeIntervalSince1970...ending.timeIntervalSince1970,yRange:scale,placeholder:kind.isNetwork ? nil:L("采样中")).accessibilityHidden(true)

    }

}

/// The CPU has its own card. Keep the other available sensors beside the
/// energy readings, with a separate target for each sensor's history.
struct ThermalOverview:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    let onOpen:(MetricKind)->Void
    var body:some View {
        let visible=readings.thermalMetrics.filter{$0 != .cpuTemperature}
        let snapshot=readings.snapshot
        let gpuClock=snapshot?.additionalSensors?.first{$0.key=="CG0Q" && $0.kind == .frequency}?.value
        let gpuMemory=snapshot?.additionalSensors?.first{$0.key=="CG0V" && $0.kind == .memory}?.value
        if !visible.isEmpty || gpuClock != nil || gpuMemory != nil {
            HStack(spacing:layout.width<920 ? 9:16) {
                ForEach(visible) {kind in
                    if kind != visible.first {Divider().frame(height:48).opacity(0.5)}
                    let value=readings.value(kind)
                    let level=model.menuCPUWarnings ? MetricWarningBands.level(value,kind:kind):.normal
                    let detail=kind == .fan ? model.coolingStatus:"传感器最高温度"
                    ThermalReading(kind:kind,value:value,detail:detail,level:level,action:{onOpen(kind)})
                }
                // Extra columns for GPU clock (MHz) and GPU mapped memory (MB).
                // Rendered only when the Sm8750 backend reports them; real
                // MacBooks silently skip these.
                if let mhz=gpuClock {
                    if !visible.isEmpty {Divider().frame(height:48).opacity(0.5)}
                    AuxReading(title:"GPU 时钟",symbol:"speedometer",value:mhz,valueFormat:"%.0f",
                               unit:"MHz",color:Palette.accent) {
                        onOpen(.gpuClock)
                    }
                }
                if let mb=gpuMemory {
                    if !visible.isEmpty || gpuClock != nil {Divider().frame(height:48).opacity(0.5)}
                    AuxReading(title:"GPU 显存",symbol:"memorychip",value:mb,valueFormat:"%.0f",
                               unit:"MB",color:Palette.graphite) {
                        onOpen(.gpuMemory)
                    }
                }
            }.padding(.horizontal,layout.wide ? 20:14)
                .frame(maxWidth:.infinity,minHeight:layout.short ? 98:116)
                .modifier(NeutralPanelSurface())
        }
    }
}

/// One numeric tile for a hardware sensor that is not a MetricKind (e.g. GPU
/// clock frequency, GPU mapped memory). Matches the visual style of
/// ThermalReading so the row stays visually consistent.
private struct AuxReading:View {
    @Environment(\.consoleLayout) private var layout
    let title:String
    let symbol:String
    let value:Double
    let valueFormat:String
    let unit:String
    let color:Color
    let action:()->Void
    var body:some View {
        let compact = !layout.wide
        Button(action:action) {
            VStack(alignment:.leading,spacing:8) {
                HStack(spacing:5) {
                    AppGlyph(symbol,tint:color,size:18)
                    Text(L(title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength:0)
                    if !compact {OverviewChevron()}
                }
                MetricValue(value:String(format:valueFormat,value),unit:unit,size:compact ? 21:25,
                            unitSize:compact ? 10:12,minimumScale:0.75,foreground:color)
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle())
            .help(L(title)+" · "+L("传感器详情"))
    }
}

struct MonitorThermalControls:View {
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    @Binding var expanded:Bool
    var body:some View {
        let available=readings.thermalMetrics
        if !available.isEmpty || expanded {
            AppActionGroup {
                if expanded || available.contains(where:{$0.sensor != nil}) {
                    AppIconButton(title:L("温度趋势"),symbol:"chart.xyaxis.line") {
                        if expanded {expanded=false;model.navigation.section=nil}
                        else {model.navigation.go(.temperature)}
                    }.foregroundColor(expanded ? Palette.accent:Palette.primaryText)
                        .accessibilityValue(L(expanded ? "已展开":"已收起"))
                        .accessibilityIdentifier("toggleTemperatureTrend")
                }
                let mode=available.contains(.fan) ? " · "+L(model.coolingStatus):""
                AppIconButton(title:L("温度控制")+mode,symbol:ConsolePage.thermal.symbol) {
                    model.navigation.page = .thermal
                }.accessibilityIdentifier("openThermalControl")
            }.fixedSize()
        }
    }
}
