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
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    @ObservedObject var electricity:ElectricityHistoryStore
    let onOpen:(MetricKind)->Void

    init(model:AppModel,onOpen:@escaping (MetricKind)->Void) {
        self.model=model;readings=model.readings;history=model.metricHistory;electricity=model.electricity;self.onOpen=onOpen
    }

    var body:some View {
        let usage=readings.value(.cpuUsage)
        let memory=memoryText
        let now=Date()
        let source=electricity.source
        let watts=electricity.watts[source]
        let today=electricity.history.totals(source:source,in:ElectricityPeriod.day.interval(containing:now))
        let hasPower=watts != nil || today.observedSeconds>0
        if usage != nil || memory != nil || hasPower {
            HStack(alignment:.top,spacing:12) {
                if hasPower {
                    ElectricityOverviewCard(store:electricity,watts:watts,today:today,now:now,onOpen:{model.navigation.page = .electricity})
                    if usage != nil || memory != nil {Divider().frame(height:52).opacity(0.5)}
                }
                if let usage {
                    let points=history.points(.cpuUsage,minutes:2)
                    let level=MetricWarningBands.current(usage,points:points,at:history.end,kind:.cpuUsage,enabled:model.menuCPUWarnings)
                    MetricSummaryCard(title:MetricKind.cpuUsage.title,value:valueText(usage),unit:"%",detail:"100% 表示全部核心",
                                      kind:.cpuUsage,trend:points,trendEnd:history.end,
                                      caption:cpuCaption(level),level:level,action:{onOpen(.cpuUsage)})
                }
                if let memory {
                    if usage != nil {Divider().frame(height:52).opacity(0.5)}
                    MetricSummaryCard(title:"内存",value:memory.used,unit:"/ "+memory.total+" GB",detail:"内存压力",kind:.memory,
                                      trend:history.points(.memory,minutes:2),trendEnd:history.end,
                                      caption:readings.snapshot?.memoryPressure?.title,level:memoryLevel,action:{onOpen(.memory)})
                }
            }.padding(.horizontal,16).padding(.vertical,14).modifier(NeutralPanelSurface(radius:16,glassTint:MonitorAppearance.energy))
        }
    }
    private var memoryLevel:CPULoadLevel {
        switch readings.snapshot?.memoryPressure {
        case .warning:return .elevated
        case .critical:return .critical
        default:return .normal
        }
    }
    // Keep capacity with the unit so the used value can scale without truncating the total.
    private var memoryText:(used:String,total:String)? {
        guard let used=readings.telemetry?.memoryUsed,let total=readings.telemetry?.memoryTotal,total>0 else{return nil}
        return (String(format:"%.1f",used/1_073_741_824),String(format:"%.0f",total/1_073_741_824))
    }
    private func cpuCaption(_ level:CPULoadLevel)->String {
        if level > .normal {return MetricWarningBands.title(level,kind:.cpuUsage)}
        return model.menuCPUWarnings ? "正常负载":"最近 2 分钟"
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
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    let onOpen:(MetricKind)->Void

    var body:some View {
        if readings.network != nil {
            HStack(spacing:16) {
                speed(.download)
                Divider().frame(height:22).opacity(0.5)
                speed(.upload)
            }.padding(.horizontal,16).padding(.vertical,9).modifier(NeutralPanelSurface(radius:16,glassTint:Palette.cool))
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
                    .frame(minWidth:34,maxWidth:84).frame(height:24)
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

struct MetricSummaryCard:View {
    let title:String
    let value:String
    let unit:String
    let detail:String
    let kind:MetricKind
    var trend:[MetricPoint]=[]
    var trendEnd:Date?
    var caption:String?
    var level:CPULoadLevel = .normal
    let action:()->Void
    private var displayDetail:String {L(detail)}
    var body:some View {
        let button=Button(action:action) {cardContent}.buttonStyle(OverviewButtonStyle())
        let extra=caption.flatMap{$0 == detail ? nil:" · "+L($0)} ?? ""
        return button.help(displayDetail+" · "+(trendEnd == nil ? L("指标详情"):L("最近 2 分钟")))
            .accessibilityLabel(L(title)+" · "+value+" "+unit+" · "+displayDetail+extra)
    }
    private var cardContent:some View {
        VStack(alignment:.leading,spacing:5) {
            header
            valueRow
            if let caption {
                Text(L(caption)).font(AppTypography.caption).lineLimit(1)
                    .foregroundColor(level.readingColor(normal:Palette.secondaryText))
            }
        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
    }
    private var header:some View {
        HStack {
            Label {
                Text(L(title)).foregroundColor(Palette.secondaryText).lineLimit(1).minimumScaleFactor(0.82)
            } icon:{
                AppGlyph(MonitorAppearance.symbol(kind),tint:MonitorAppearance.color(kind),size:18)
            }.font(.system(size:12))
            Spacer(minLength:4)
            OverviewChevron()
        }
    }
    private var valueRow:some View {
        HStack(alignment:.center,spacing:5) {
            MetricValue(value:value,unit:value=="—" ? "":unit,size:trendEnd==nil ? 20:28,
                        minimumScale:kind == .memory ? 0.62:0.8,
                        foreground:level.readingColor()).layoutPriority(1)
            if value != "—",let trendEnd {
                MetricCardSparkline(points:trend,ending:trendEnd,kind:kind)
                    .frame(minWidth:24,maxWidth:68).frame(height:32)
                    .frame(maxWidth:.infinity,alignment:.trailing)
            } else {
                Spacer(minLength:0)
            }
        }.frame(maxWidth:.infinity,minHeight:trendEnd==nil ? 24:34,alignment:.leading)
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

struct ThermalOverview:View {
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    @Binding var showTrend:Bool
    let onOpen:(MetricKind)->Void
    var body:some View {
        let visible=readings.thermalMetrics
        let hasTemperature=visible.contains{$0.sensor != nil}
        if !visible.isEmpty {
            VStack(spacing:12) {
                HStack(spacing:14) {
                    ForEach(visible) {kind in
                        if kind != visible.first {Divider().frame(height:38).opacity(0.5)}
                        let value=readings.value(kind)
                        let level=model.menuCPUWarnings ? MetricWarningBands.level(value,kind:kind):.normal
                        let detail=kind == .fan ? model.coolingStatus:"传感器最高温度"
                        MetricSummaryCard(title:kind.title,value:valueText(value),unit:kind == .fan ? "RPM":"°C",detail:detail,
                                          kind:kind,level:level,action:{onOpen(kind)})
                    }
                }
                Divider().opacity(0.45)
                HStack(spacing:12) {
                    if hasTemperature {
                        Button {showTrend.toggle()} label:{
                            Label(L("温度趋势"),systemImage:showTrend ? "chevron.down":"chevron.right")
                        }.buttonStyle(.plain).foregroundColor(Palette.violet)
                            .accessibilityValue(L(showTrend ? "已展开":"已收起"))
                            .accessibilityIdentifier("toggleTemperatureTrend")
                    }
                    Spacer(minLength:4)
                    if visible.contains(.fan) {Text(L(model.coolingStatus)).lineLimit(1)}
                    Button {model.navigation.page = .thermal} label:{
                        Label(L("温度控制"),systemImage:AppSymbols.resolve(ConsolePage.thermal.symbol))
                    }.buttonStyle(AppChoiceButtonStyle()).fixedSize()
                }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }.subtlePanel(padding:14)
                .accessibilityElement(children:.contain).accessibilityLabel(L("温度控制"))
            if hasTemperature && showTrend {
                TemperaturePanel(timeline:model.timeline,initialArea:true).equatable()
                    .onAppear {
                        if readings.snapshot?.temperature(model.timeline.sensor)==nil,let first=visible.compactMap(\.sensor).first {
                            model.timeline.sensor=first
                        }
                    }
            }
        }
    }
}
