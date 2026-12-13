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
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    let onTemperature:(SensorCategory)->Void
    let onControl:()->Void
    let onCPU:()->Void
    var sample:Snapshot? {readings.snapshot}
    var body:some View {
        HStack(spacing:18) {
            MetricSummaryCard(title:"CPU 温度",value:valueText(sample?.cpuTemperature),unit:"°C",detail:sample?.cpuTemperature == nil ? "暂无温度读数":"CPU 传感器最高温度",symbol:"thermometer.medium",trendKind:.cpuTemperature,trend:history.points(.cpuTemperature,minutes:2),trendEnd:history.end,action:{onTemperature(.cpu)})
            Divider().frame(height:44).opacity(0.55)
            MetricSummaryCard(title:"风扇转速",value:valueText(sample?.fans.compactMap(\.rpm).max()),unit:"RPM",detail:sample?.fans.compactMap(\.rpm).max() == nil ? "暂无转速读数":"当前最快的风扇",symbol:"fanblades",trendKind:.fan,trend:history.points(.fan,minutes:2),trendEnd:history.end,action:onControl)
            Divider().frame(height:44).opacity(0.55)
            MetricSummaryCard(title:"CPU 使用率",value:valueText(sample?.cpuUsage),unit:"%",detail:"100% 表示全部核心",symbol:"cpu",trendKind:.cpuUsage,trend:history.points(.cpuUsage,minutes:2),trendEnd:history.end,action:onCPU)
        }.padding(18).modifier(NeutralPanelSurface(accent:Palette.violet))
    }
}

struct MonitorStatus:View {
    @ObservedObject var readings:LiveReadings
    let mode:String
    let onMode:()->Void

    var body:some View {
        let sample=readings.snapshot
        let powerStatus=L("低电量模式")+" · "+L(sample.map {$0.lowPower ? "开启":"已关闭"} ?? "未知")
        let statusHint=L("温度控制")+(SystemCapabilities.lowPowerMode ? "\n"+powerStatus:"")
        HStack(spacing:12) {
            if !ControlAvailability.isAppleSilicon {
                Text(L("睿频")+" · "+L(sample.map {$0.turbo == .disabledDriverLoaded ? "已关闭":($0.turbo == .driverNotLoaded ? "允许开启":"未知")} ?? "未知"))
            }
            if SystemCapabilities.lowPowerMode,sample?.lowPower != false {
                Text(powerStatus)
            }
            Button(action:onMode) {
                Label(L(mode),systemImage:AppSymbols.resolve("slider.horizontal.3"))
            }.buttonStyle(AppChoiceButtonStyle()).help(statusHint)
                .accessibilityLabel(L("运行模式")+" · "+L(mode)).accessibilityHint(statusHint)
        }.font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(1)
    }
}

struct NetworkOverview:View {
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    let onOpen:(MetricKind)->Void

    var body:some View {
        HStack(spacing:16) {
            speed(.download)
            Divider().frame(height:32).opacity(0.5)
            speed(.upload)
        }
    }

    private func speed(_ kind:MetricKind)->some View {
        let rate=NetworkRateFormat(readings.value(kind))
        let color=MonitorAppearance.metric(kind)
        return Button {onOpen(kind)} label:{
            HStack(spacing:12) {
                Image(systemName:MonitorAppearance.symbol(kind)).font(.system(size:14,weight:.semibold))
                    .foregroundColor(color).frame(width:30,height:30)
                    .appBackground(color.opacity(0.11),in:Circle()).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:3) {
                    Text(L(kind.title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    MetricValue(value:rate.value,unit:rate.unit,size:20,unitSize:11)
                }.fixedSize(horizontal:true,vertical:false)
                Spacer(minLength:0)
                MetricCardSparkline(points:history.points(kind,minutes:2),ending:history.end,kind:kind)
                    .frame(minWidth:40,maxWidth:118).frame(height:36)
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle())
            .help(L(kind.title)+" · "+L("最近 2 分钟"))
            .accessibilityLabel(L(kind.title)+" · "+rate.text)
            .accessibilityIdentifier("network."+kind.rawValue)
    }
}

struct MetricSummaryCard:View {
    let title:String
    let value:String
    let unit:String
    let detail:String
    let symbol:String
    var pressure:MemoryPressure?
    var trendKind:MetricKind?
    var trend:[MetricPoint]=[]
    var trendEnd:Date?
    let action:()->Void
    private var displayDetail:String {pressure.map{L(detail)+" · "+L($0.title)} ?? L(detail)}
    private var tone:Color {trendKind.map{MonitorAppearance.metric($0)} ?? .secondary}
    var body:some View {
        let button=Button(action:action) {cardContent}.buttonStyle(OverviewButtonStyle())
        return button.help(displayDetail+" · "+(trendKind == nil ? L("指标详情"):L("最近 2 分钟"))).accessibilityLabel(L(title)+" · "+value+" "+unit+" · "+displayDetail)
    }
    private var cardContent:some View {
        VStack(alignment:.leading,spacing:8) {
            header
            valueRow
        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
    }
    private var header:some View {
        HStack {
            Label {
                Text(L(title)).foregroundColor(Palette.secondaryText)
            } icon:{
                Image(systemName:AppSymbols.resolve(symbol)).foregroundColor(tone)
            }.font(.system(size:12))
            if let pressure {
                Text(L(pressure.title)).font(.system(size:11))
                    .foregroundColor(pressure == .normal ? Palette.secondaryText:(pressure == .warning ? .orange:.red))
            }
            Spacer(minLength:4)
        }
    }
    private var valueRow:some View {
        HStack(alignment:.center,spacing:5) {
            if value=="—",trendKind != nil {
                Text(displayDetail).font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(2)
            } else {MetricValue(value:value,unit:unit,size:trendKind==nil ? 21:28).layoutPriority(1)}
            Spacer(minLength:0)
            if let trendKind,let trendEnd {
                MetricCardSparkline(points:trend,ending:trendEnd,kind:trendKind)
                    .frame(minWidth:24,maxWidth:68).frame(height:32)
            }
        }.frame(maxWidth:.infinity,minHeight:trendKind==nil ? 24:34,alignment:.leading)
    }
}

/// Small multiples use real samples and the same metric colors as the status panel.
private struct MetricCardSparkline:View {
    @AppStorage("menuCPUWarnings") private var warningsEnabled=true
    let points:[MetricPoint]
    let ending:Date
    let kind:MetricKind
    private var visible:[MetricPoint] {MetricPlot.decimated(points,budget:50)}
    private var scale:ClosedRange<Double> {
        MetricPlot.scale(visible.compactMap(\.value),automatic:!kind.isNetwork,upper:kind.fixedUpper)
    }
    private var tone:Color {MonitorAppearance.metric(kind)}
    private var runs:[CPULoadRun] {MetricWarningBands.runs(points,kind:kind,enabled:warningsEnabled,budget:50)}
    @ViewBuilder var body:some View {
        MetricPlotView(series:MetricPlotView.metricSeries(runs,normal:tone,filled:true),xRange:ending.addingTimeInterval(-120).timeIntervalSince1970...ending.timeIntervalSince1970,yRange:scale,placeholder:kind.isNetwork ? nil:L("采样中")).accessibilityHidden(true)

    }

}

struct SupplementaryMetrics:View {
    @ObservedObject var readings:LiveReadings
    let onTemperature:(MetricKind)->Void
    let onMemory:()->Void
    var sample:Snapshot? {readings.snapshot}
    var unavailable:[MetricKind] {[.gpuTemperature,.storageTemperature].filter{sample?.temperature($0.sensor!) == nil}}
    var memory:String {
        guard let used=readings.telemetry?.memoryUsed,let total=readings.telemetry?.memoryTotal,total>0 else{return "—"}
        return String(format:"%.1f / %.0f",used/1_073_741_824,total/1_073_741_824)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:18) {
                MetricSummaryCard(title:"内存",value:memory,unit:"GB",detail:"内存压力",symbol:"memorychip",pressure:sample?.memoryPressure,action:onMemory)
                ForEach([MetricKind.gpuTemperature,.storageTemperature].filter{!unavailable.contains($0)}) {kind in
                    Divider().frame(height:38).opacity(0.5)
                    MetricSummaryCard(title:kind.title,value:valueText(sample?.temperature(kind.sensor!)),unit:"°C",detail:"传感器最高温度",symbol:kind == .gpuTemperature ? "display":"internaldrive",action:{onTemperature(kind)})
                }
            }.subtlePanel(padding:14).accessibilityElement(children:.contain).accessibilityLabel(L("其他指标"))
            if !unavailable.isEmpty {
                HStack(spacing:8) {
                    Image(systemName:AppSymbols.resolve("sensor")).foregroundColor(Palette.secondaryText)
                    Text(L("暂无读数：")).foregroundColor(Palette.secondaryText)
                    ForEach(unavailable) {kind in
                        Button(L(kind.title)){onTemperature(kind)}.buttonStyle(.borderless)
                    }
                }.font(.system(size:12))
            }
        }
    }
}
