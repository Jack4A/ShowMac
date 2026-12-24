import SwiftUI
import ThermalCore

struct MonitorOverview:View {
    let model:AppModel
    @ObservedObject var navigation:DiagnosticNavigation
    let onOpen:(MetricKind)->Void
    @Environment(\.consoleLayout) private var layout

    var body:some View {
        VStack(spacing:layout.gap) {
            TokenOverviewCard(model:model)
            MonitorFocus(model:model,readings:model.readings,history:model.metricHistory,onOpen:onOpen)
            if navigation.showTemperatureTrend {
                TemperaturePanel(timeline:model.timeline,initialArea:true).equatable()
                    .id(ConsoleSection.temperature)
                    .onAppear {
                        if model.readings.snapshot?.temperature(model.timeline.sensor)==nil,
                           let first=model.readings.thermalMetrics.compactMap(\.sensor).first {
                            model.timeline.sensor=first
                        }
                    }
            }
            OverviewTrends(model:model,expanded:navigation.showTemperatureTrend,onOpen:onOpen)
            MetricsDashboard(model:model,onOpen:onOpen)
            NetworkOverview(readings:model.readings,history:model.metricHistory,onOpen:onOpen)
            OverviewRecommendations(store:model.diagnostics,readings:model.readings,onAction:model.follow,onReview:{navigation.go(.findings)})
            LiveThermalDetails(readings:model.readings)
        }
        // Give spare viewport height to the plots when some optional rows are absent.
        .frame(minHeight:max(0,layout.size.height-88),alignment:.top)
    }
}

/// The three readings keep their positions, including during the initial CPU
/// sampling interval and a missing sensor reading. Never substitute GPU for CPU.
private struct MonitorFocus:View {
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    let onOpen:(MetricKind)->Void
    @Environment(\.consoleLayout) private var layout

    private var memoryLevel:CPULoadLevel {
        switch readings.snapshot?.memoryPressure {
        case .warning:return .elevated
        case .critical:return .critical
        default:return .normal
        }
    }

    var body:some View {
        HStack(spacing:layout.gap) {
            let cpu=readings.value(.cpuUsage)
            let cpuPoints=history.points(.cpuUsage,minutes:2)
            let level=MetricWarningBands.current(cpu,points:cpuPoints,at:history.end,kind:.cpuUsage,enabled:model.menuCPUWarnings)
            let caption=level > .normal ? MetricWarningBands.title(level,kind:.cpuUsage):(model.menuCPUWarnings ? "正常负载":"最近 2 分钟")
            ResourceTile(kind:.cpuUsage,value:valueText(cpu),unit:cpu == nil ? "":"%",reading:cpu,
                         caption:cpu == nil ? "采样中":caption,level:level,points:cpuPoints,end:history.end,action:{onOpen(.cpuUsage)})
                .help(L("100% 表示全部核心")+" · "+L("最近 2 分钟"))

            let temperature=readings.value(.cpuTemperature)
            let temperaturePoints=history.points(.cpuTemperature,minutes:2)
            let heat=MetricWarningBands.current(temperature,points:temperaturePoints,at:history.end,kind:.cpuTemperature,enabled:model.menuCPUWarnings)
            let heatCaption=heat > .normal ? MetricWarningBands.title(heat,kind:.cpuTemperature):"最近 2 分钟"
            ResourceTile(kind:.cpuTemperature,value:valueText(temperature),unit:temperature == nil ? "":"°C",reading:temperature,
                         caption:temperature == nil ? "暂无读数":heatCaption,level:heat,points:temperaturePoints,end:history.end) {
                if temperature == nil {model.navigation.page = .sensors}
                else {onOpen(.cpuTemperature)}
            }.help(temperature == nil ? L("未读取到 CPU 温度传感器")+" · "+L("查看传感器"):L("传感器最高温度")+" · "+L("最近 2 分钟"))

            if let memory=readings.value(.memory),let source=readings.telemetry,let used=source.memoryUsed,source.memoryTotal>0 {
                ResourceTile(kind:.memory,value:valueText(used/1_073_741_824,"%.1f"),
                             unit:"/ "+valueText(source.memoryTotal/1_073_741_824)+" GB",reading:memory,
                             caption:readings.snapshot?.memoryPressure?.title ?? "最近 2 分钟",level:memoryLevel,
                             points:history.points(.memory,minutes:2),end:history.end,action:{onOpen(.memory)})
                    .help(L("内存压力")+" · "+L("最近 2 分钟"))
            } else {
                ResourceTile(kind:.memory,value:"—",unit:"",reading:nil,caption:readings.telemetry == nil ? "采样中":"暂无读数",
                             level:.unknown,points:[],end:history.end,action:{onOpen(.memory)})
            }
            // Small charging tile: only present while actually charging so we do
            // not steal vertical room on a desktop or a device on battery.
            if let watts=readings.value(.chargingPower) {
                ResourceTile(kind:.chargingPower,value:valueText(watts),unit:" W",reading:watts,
                             caption:"正在充电",level:.normal,
                             points:history.points(.chargingPower,minutes:2),end:history.end,
                             action:{onOpen(.chargingPower)})
                    .help(L("电池充电功率")+" · "+L("最近 2 分钟"))
            }
        }
    }
}

/// Only the two extrema are represented by the ends of this scale. The
/// marker stays centered for a constant temperature.
private struct TemperatureRange:View {
    let points:[MetricPoint]
    let current:Double
    let tint:Color
    @Environment(\.consoleLayout) private var layout

    private var track:some View {
        let gradient=Gradient(colors:[tint.opacity(0.36),tint])
        return Capsule().fill(LinearGradient(gradient:gradient,startPoint:.leading,endPoint:.trailing))
            .frame(height:6).padding(.top,3)
    }

    private var marker:some View {
        Circle().fill(Palette.primaryText).frame(width:12,height:12)
            .overlay(Circle().strokeBorder(Palette.surface,lineWidth:2))
    }

    private func scale(fraction:CGFloat)->some View {
        GeometryReader {geo in
            let available:CGFloat=max(0,geo.size.width-12)
            track
            marker.position(x:6+available*fraction,y:6)
        }.frame(height:12)
    }

    private func range(low:Double,high:Double)->some View {
        let position:Double=high>low ? max(0,min(1,(current-low)/(high-low))):0.5
        let minimum=valueText(low)+"°"
        let maximum=valueText(high)+"°"
        let label="\(L("最近 2 分钟")) · \(L("最低")) \(minimum)C · \(L("最高")) \(maximum)C"
        return HStack(spacing:8) {
            Text(minimum)
            scale(fraction:CGFloat(position))
            Text(maximum)
        }.font(AppTypography.number(layout.wide ? 14:12)).foregroundColor(Palette.secondaryText)
            .accessibilityElement(children:.ignore).accessibilityLabel(label)
    }

    var body:some View {
        let values=points.compactMap(\.value)
        if values.count>1,let low=values.min(),let high=values.max() {
            range(low:low,high:high)
        }
    }
}

private struct ResourceTile:View {
    let kind:MetricKind
    let value:String
    let unit:String
    let reading:Double?
    let caption:String
    let level:CPULoadLevel
    let points:[MetricPoint]
    let end:Date
    let action:()->Void
    @Environment(\.consoleLayout) private var layout
    @State private var hovered=false

    var body:some View {
        let tint=MonitorAppearance.color(kind)
        let indicator=reading == nil ? Palette.secondaryText:level.readingColor(normal:tint)
        let compact=layout.width<850
        let gauge:CGFloat=compact ? 36:(layout.wide ? 58:46)
        let numberSize:CGFloat=compact ? 27:(layout.wide ? 40:32)
        Button(action:action) {
            VStack(spacing:layout.short ? 8:12) {
                HStack(spacing:6) {
                    Text(L(kind.title)).font(AppTypography.section)
                    Spacer(minLength:1)
                    OverviewChevron()
                }
                HStack(spacing:6) {
                    VStack(alignment:.leading,spacing:3) {
                        MetricValue(value:value,unit:unit,size:numberSize,unitSize:kind == .memory ? (compact ? 11:14):numberSize*0.55,
                                    minimumScale:0.75,foreground:level.readingColor())
                        Text(L(caption)).font(AppTypography.caption).lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundColor(level.readingColor(normal:Palette.secondaryText))
                    }
                    Spacer(minLength:0)
                    if kind == .cpuTemperature || reading == nil {
                        AppGlyph(MonitorAppearance.symbol(kind),tint:indicator,size:gauge*0.69)
                            .frame(width:gauge,height:gauge)
                            .appBackground(indicator.opacity(0.13),in:Circle())
                    } else if let reading {
                        ResourceRing(symbol:MonitorAppearance.symbol(kind),percent:reading,tint:indicator,size:gauge)
                    }
                }
                ZStack {
                    if let reading {
                        if kind == .cpuTemperature {
                            TemperatureRange(points:points,current:reading,tint:indicator)
                        } else {
                            MetricCardSparkline(points:points,ending:end,kind:kind)
                        }
                    } else if kind == .cpuTemperature {
                        HStack(spacing:5) {
                            AppGlyph("waveform.path.ecg",tint:Palette.accent,size:16)
                            Text(L("查看传感器")).font(AppTypography.caption).foregroundColor(Palette.accent)
                            Spacer()
                        }
                    }
                }.frame(maxWidth:.infinity).frame(height:layout.short ? 26:min(62,30+layout.extra*0.08))
            }.padding(.horizontal,compact ? 14:20).padding(.vertical,layout.short ? 12:16)
                .frame(maxWidth:.infinity).modifier(NeutralPanelSurface(hovered:hovered))
                .contentShape(RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain).onHover{hovered=$0}.accessibilityElement(children:.combine)
            .accessibilityIdentifier("liveReading."+kind.rawValue)
    }
}

/// A fraction is always backed by a percentage. Degrees, speed and power
/// have no comparable denominator and use their own unscaled labels.
struct ResourceRing:View {
    let symbol:String
    let percent:Double
    let tint:Color
    let size:CGFloat
    var body:some View {
        let width=max(3,size*0.095)
        ZStack {
            Circle().stroke(tint.opacity(0.17),lineWidth:width)
            Circle().trim(from:0,to:CGFloat(max(0,min(100,percent)))/100)
                .stroke(tint,style:StrokeStyle(lineWidth:width,lineCap:.round)).rotationEffect(.degrees(-90))
            AppGlyph(symbol,tint:tint,size:size*0.57)
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}
