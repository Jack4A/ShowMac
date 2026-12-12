import SwiftUI
import ThermalCore

/// Use a hover outline to show the hit area without moving neighboring readings.
struct OverviewButtonStyle:ButtonStyle {
    var inset:CGFloat=0
    @State private var hovered=false
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .appOverlay {
                RoundedRectangle(cornerRadius:inset == 0 ? 14:9,style:.continuous)
                    .strokeBorder(Palette.violet.opacity(hovered || configuration.isPressed ? 0.65:0),
                                  lineWidth:contrast == .increased ? 2:1)
                    .padding(-inset).allowsHitTesting(false)
            }
            .opacity(configuration.isPressed ? 0.75:1)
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
        HStack(spacing:12) {
            MetricSummaryCard(title:"CPU 温度",value:valueText(sample?.cpuTemperature),unit:"°C",detail:sample?.cpuTemperature == nil ? "暂无温度读数":"CPU 传感器最高温度",symbol:"thermometer.medium",trendKind:.cpuTemperature,trend:history.points(.cpuTemperature,minutes:2),trendEnd:history.end,action:{onTemperature(.cpu)})
            MetricSummaryCard(title:"风扇转速",value:valueText(sample?.fans.compactMap(\.rpm).max()),unit:"RPM",detail:sample?.fans.compactMap(\.rpm).max() == nil ? "暂无转速读数":"当前最快的风扇",symbol:"fanblades",trendKind:.fan,trend:history.points(.fan,minutes:2),trendEnd:history.end,action:onControl)
            MetricSummaryCard(title:"CPU 使用率",value:valueText(sample?.cpuUsage),unit:"%",detail:"100% 表示全部核心",symbol:"cpu",trendKind:.cpuUsage,trend:history.points(.cpuUsage,minutes:2),trendEnd:history.end,action:onCPU)
        }
    }
}

struct MonitorStatus:View {
    @ObservedObject var readings:LiveReadings
    let mode:String
    let onMode:()->Void

    var body:some View {
        let sample=readings.snapshot
        HStack(spacing:12) {
            if !ControlAvailability.isAppleSilicon {
                Text(L("睿频")+" · "+L(sample.map {$0.turbo == .disabledDriverLoaded ? "已关闭":($0.turbo == .driverNotLoaded ? "允许开启":"未知")} ?? "未知"))
            }
            if SystemCapabilities.lowPowerMode {
                Text(L("低电量模式")+" · "+L(sample.map {$0.lowPower ? "开启":"已关闭"} ?? "未知"))
            }
            Button(action:onMode) {
                Label(L(mode),systemImage:AppSymbols.resolve("slider.horizontal.3"))
            }.buttonStyle(AppChoiceButtonStyle()).help(L("温度控制"))
                .accessibilityLabel(L("运行模式")+" · "+L(mode))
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
            Divider().frame(height:34)
            speed(.upload)
        }.subtlePanel(padding:14)
    }

    private func speed(_ kind:MetricKind)->some View {
        let rate=NetworkRateFormat(readings.value(kind))
        let color=MonitorAppearance.metric(kind)
        return Button {onOpen(kind)} label:{
            HStack(spacing:12) {
                Image(systemName:MonitorAppearance.symbol(kind)+".circle.fill").font(.system(size:23))
                    .foregroundColor(color).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:3) {
                    Text(L(kind.title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    MetricValue(value:rate.value,unit:rate.unit,size:20,unitSize:11)
                }.fixedSize(horizontal:true,vertical:false)
                Spacer(minLength:0)
                MetricCardSparkline(points:history.points(kind,minutes:2),ending:history.end,kind:kind)
                    .frame(minWidth:40,maxWidth:118).frame(height:36)
                Image(systemName:"chevron.right").font(.system(size:10,weight:.medium)).foregroundColor(Palette.secondaryText)
            }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle(inset:8))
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
        }.frame(maxWidth:.infinity,alignment:.leading).subtlePanel(padding:15).contentShape(Rectangle())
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
            Image(systemName:AppSymbols.resolve("chevron.right")).font(.system(size:12,weight:.medium)).foregroundColor(Palette.secondaryText)
        }
    }
    private var valueRow:some View {
        HStack(alignment:.center,spacing:5) {
            if value=="—",trendKind != nil {
                Text(displayDetail).font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(2)
            } else {MetricValue(value:value,unit:unit).layoutPriority(1)}
            Spacer(minLength:0)
            if let trendKind,let trendEnd {
                MetricCardSparkline(points:trend,ending:trendEnd,kind:trendKind)
                    .frame(minWidth:28,maxWidth:68).frame(height:32)
            }
        }.frame(maxWidth:.infinity,minHeight:34,alignment:.leading)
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
            Text(L("其他指标")).font(AppTypography.section)
            HStack(spacing:12) {
                MetricSummaryCard(title:"内存",value:memory,unit:"GB",detail:"内存压力",symbol:"memorychip",pressure:sample?.memoryPressure,action:onMemory)
                ForEach([MetricKind.gpuTemperature,.storageTemperature].filter{!unavailable.contains($0)}) {kind in
                    MetricSummaryCard(title:kind.title,value:valueText(sample?.temperature(kind.sensor!)),unit:"°C",detail:"传感器最高温度",symbol:kind == .gpuTemperature ? "display":"internaldrive",action:{onTemperature(kind)})
                }
            }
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
