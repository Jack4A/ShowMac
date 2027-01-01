import SwiftUI
import ThermalCore

/// Keep the reading in place as the pointer moves between columns.
struct OverviewButtonStyle:ButtonStyle {
    var panel=false
    var outset:CGFloat=8
    @State private var hovered=false
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func makeBody(configuration:Configuration)->some View {
        let shape=RoundedRectangle(cornerRadius:10,style:.continuous)
        let active=configuration.isPressed || hovered
        if panel {
            configuration.label.modifier(NeutralPanelSurface(hovered:active)).onHover{hovered=$0}
        } else {
            configuration.label
                .appBackground {
                    shape.fill(Palette.violet.opacity(configuration.isPressed ? 0.14:(hovered ? 0.07:0)))
                        .padding(-outset)
                }
                .appOverlay {
                    if contrast == .increased && active {
                        shape.strokeBorder(Palette.violet,lineWidth:1.5).padding(-outset).allowsHitTesting(false)
                    }
                }
                .onHover{hovered=$0}
        }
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
        let today=electricity.history.totals(source:electricity.source,in:ElectricityPeriod.day.interval(containing:now))
        let hasPower=electricity.overviewWatts != nil || today.observedSeconds>0
        HStack(spacing:layout.gap) {
            if hasPower {
                HStack(spacing:12) {
                    ElectricityOverviewCard(store:electricity,today:today,now:now,
                                        onOpen:{model.navigation.page = .electricity},
                                        onOpenMetric:onOpen)
                }.padding(.horizontal,layout.wide ? 20:14)
                    .frame(minWidth:0,maxWidth:.infinity,minHeight:layout.short ? 98:116)
                    .modifier(NeutralPanelSurface())
            }
            ThermalOverview(model:model,readings:readings,onOpen:onOpen)
        }
    }
}

struct MonitorStatus:View {
    @ObservedObject var readings:LiveReadings
    let warningsEnabled:Bool
    let onBattery:()->Void
    let onMode:()->Void

    private var highTemperature:Bool {
        warningsEnabled && [MetricKind.cpuTemperature,.gpuTemperature].contains {
            MetricWarningBands.level(readings.value($0),kind:$0) == .critical
        }
    }
    var body:some View {
        HStack(spacing:12) {
            if let sample=readings.snapshot {
                if let runtime=readings.batteryRuntime {
                    BatteryRuntimeButton(runtime:runtime,action:onBattery)
                }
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

/// Use the same live values and units as the detail pages. Each row can
/// accommodate three readings at the minimum window width.
struct ThermalOverview:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    let onOpen:(MetricKind)->Void

    var body:some View {
        let kinds=[MetricKind.fan,.gpuTemperature,.storageTemperature,.gpuClock,.gpuMemory]
            .filter{readings.value($0) != nil}
        if !kinds.isEmpty {
            let split=kinds.count>3 && layout.width<CGFloat(kinds.count)*300
            VStack(spacing:8) {
                if split {
                    row(Array(kinds.prefix(2)),small:true)
                    row(Array(kinds.dropFirst(2)),small:true)
                } else {
                    row(kinds,small:false)
                }
            }.padding(.horizontal,layout.wide ? 20:14)
                .frame(minWidth:0,maxWidth:.infinity,minHeight:layout.short ? 98:116)
                .modifier(NeutralPanelSurface())
        }
    }

    private func row(_ kinds:[MetricKind],small:Bool)->some View {
        HStack(spacing:layout.width<920 ? 9:16) {
            ForEach(kinds) {kind in
                if kind != kinds.first {Divider().frame(height:small ? 30:48).opacity(0.5)}
                reading(kind,small:small)
            }
        }
    }

    private func reading(_ kind:MetricKind,small:Bool)->some View {
        let value=readings.value(kind)
        let level=model.menuCPUWarnings ? MetricWarningBands.level(value,kind:kind):.normal
        let compact=small || !layout.wide
        let title:String
        switch kind {
        case .fan where compact:title="风扇"
        case .storageTemperature where compact:title="磁盘"
        default:title=kind.title
        }
        let detail=kind == .fan ? model.coolingStatus:(kind.sensor == nil ? "指标详情":"传感器最高温度")
        let unit=kind.unit.trimmingCharacters(in:.whitespaces)
        return Button {onOpen(kind)} label:{
            VStack(alignment:.leading,spacing:small ? 2:8) {
                HStack(spacing:5) {
                    AppGlyph(MonitorAppearance.symbol(kind),tint:MonitorAppearance.color(kind),size:small ? 14:18)
                    if kind == .gpuTemperature,compact,#available(macOS 13,*) {
                        ViewThatFits(in:.horizontal) {
                            Text(L(title)).fixedSize()
                            Text("GPU")
                        }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    } else {
                        Text(L(title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength:0)
                    if !compact {OverviewChevron()}
                }
                MetricValue(value:valueText(value),unit:unit,size:small ? 16:(compact ? 21:25),
                            unitSize:compact ? 10:12,minimumScale:0.75,foreground:level.readingColor())
            }.frame(minWidth:0,maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle(outset:small ? 3:8))
            .help(L(kind.title)+" · "+L(detail))
            .accessibilityLabel(L(kind.title)+" · "+valueText(value)+" "+unit+" · "+L(detail))
            .accessibilityIdentifier("liveReading."+kind.rawValue)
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
