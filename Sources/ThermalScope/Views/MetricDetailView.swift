import SwiftUI
import ThermalCore

struct MetricDetailView:View {
    @ObservedObject var model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    let kind:MetricKind
    init(model:AppModel,kind:MetricKind) {self.model=model;self.readings=model.readings;self.history=model.metricHistory;self.kind=kind}
    var current:Double? {readings.value(kind)}
    var body:some View {
        VStack(alignment:.leading,spacing:kind.isNetwork ? 12:18) {
            if kind.sensor != nil,current == nil,model.timeline.fullPoints.isEmpty {
                SensorUnavailableNotice().subtlePanel()
            } else {
            if current == nil && !kind.isNetwork {Label(L("当前读数暂时中断，以下为已有历史采样。"),systemImage:AppSymbols.resolve("exclamationmark.circle")).font(.system(size:12)).foregroundColor(.orange)}
            if kind.isNetwork {
                networkSummary
            } else {
                HStack(alignment:.firstTextBaseline) {
                    MetricValue(value:valueText(current),unit:kind.unit,size:34,unitSize:16)
                    Spacer()
                    if let date=kind == .memory || kind == .battery ? readings.telemetry?.date:readings.snapshot?.date {
                        Text(date,style:.time).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    }
                }.padding(18).modifier(NeutralPanelSurface(accent:MonitorAppearance.metric(kind)))
            }
            if kind.sensor != nil {TemperaturePanel(timeline:model.timeline,expanded:true,allowsSensorSelection:false).equatable()}
            else {MetricTrendChart(history:history,kind:kind,warningsEnabled:model.menuCPUWarnings)}
            if !kind.isNetwork {facts}
            if kind == .cpuUsage {MetricCPUProcesses(observer:model.processes,onReview:{model.processes.sort = .cpu;model.navigation.go(.processes)})}
            }
        }.onAppear {if let sensor=kind.sensor {model.timeline.sensor=sensor}}
    }
    private var networkSummary:some View {
        let rate=NetworkRateFormat(current)
        let other:MetricKind=kind == .download ? .upload:.download
        let hint=L("按采样间隔计算 Wi-Fi 和以太网的平均传输速度，包含局域网流量。")
        return HStack(spacing:16) {
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:8) {
                    MetricValue(value:rate.value,unit:rate.unit,size:34,unitSize:15)
                    Image(systemName:"info.circle").foregroundColor(Palette.secondaryText).help(hint).accessibilityLabel(hint)
                }
                if current==nil {
                    Text(L("等待有效的网络采样")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                } else if let date=readings.snapshot?.date {
                    Text(date,style:.time).font(AppTypography.caption).foregroundColor(Palette.secondaryText).appMonospacedDigit()
                }
            }
            Divider().frame(height:42).opacity(0.5)
            Button {model.navigation.showMetric(other)} label:{
                VStack(alignment:.leading,spacing:6) {
                    Label(L(other.title),systemImage:MonitorAppearance.symbol(other)).font(AppTypography.caption)
                        .foregroundColor(MonitorAppearance.metric(other))
                    let otherRate=NetworkRateFormat(readings.value(other))
                    MetricValue(value:otherRate.value,unit:otherRate.unit,size:20,unitSize:11)
                }.contentShape(Rectangle())
            }.buttonStyle(OverviewButtonStyle()).help(L(other.title))
            Spacer(minLength:0)
            networkPin
        }.padding(18).modifier(NeutralPanelSurface(accent:MonitorAppearance.metric(kind)))
    }
    private var networkPin:some View {
        let metric:MenuMetric=kind == .download ? .download:.upload
        let items=model.effectiveMenuComponents
        let combined=items.contains{$0.metric == .network}
        let pinned=items.contains{$0.metric == metric && [.iconValue,.value,.historyValue,.ring].contains($0.style)}
        let full=items.count>=MenuBarComponent.limit
        return HStack(spacing:8) {
            if !combined {
                AppIconButton(title:metric.title+" · "+L(pinned ? "已添加":"显示在状态栏"),symbol:pinned ? "checkmark":"pin") {
                    model.insertMenuComponent(metric:metric,style:.iconValue)
                }.disabled(pinned || full).accessibilityIdentifier("pin."+kind.rawValue)
            }
            Button {model.pinCombinedNetwork()} label:{
                Label(L("上传 + 下载"),systemImage:combined ? "checkmark":"arrow.up.arrow.down")
            }.buttonStyle(AppChoiceButtonStyle())
                .disabled(combined || (full && !items.contains(where:{$0.isSingleNetworkValue})))
                .help(L(combined ? "已添加":"在状态栏合并显示上传和下载速度"))
                .accessibilityLabel(L(combined ? "已添加":"在状态栏合并显示上传和下载速度"))
                .accessibilityIdentifier("pin.network")
        }
    }
    var facts:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:6) {
                Text(L("指标详情")).font(AppTypography.section)
            }
            if let sensor=kind.sensor {
                fact("热压力",L(readings.snapshot?.thermalTitle ?? "未知"))
                fact("运行模式",L(model.coolingStatus))
                AppDisclosureGroup(L("传感器读数")) {
                    ForEach((readings.snapshot?.sensors ?? []).filter{$0.category==sensor}.sorted{$0.key<$1.key}) {reading in
                        HStack {Text(reading.label+" · "+reading.key).lineLimit(1);Spacer();Text(String(format:"%.1f°C",reading.celsius)).appMonospacedDigit()}.font(.system(size:12)).padding(.vertical,3)
                    }
                }
                Button(L("查看传感器")){model.navigation.metric=nil;model.navigation.page = .sensors}.buttonStyle(.borderless)
                Text(L("汇总温度取该类可读传感器的最高值。")).font(.system(size:12)).foregroundColor(Palette.secondaryText)
            } else if kind == .cpuUsage {
                fact("CPU 使用率",valueText(current)+"%")
                Text(L("100% 表示全部核心")).font(.system(size:12)).foregroundColor(Palette.secondaryText)
            } else if kind == .memory {
                fact("内存",readings.telemetry?.memoryUsed.map{ByteCountFormatter.string(fromByteCount:Int64($0),countStyle:.memory)} ?? "—")
                fact("内存压力",L(readings.snapshot?.memoryPressure?.title ?? "未知"))
                Text(L("内存按实际采样时间记录，使用率不等于内存压力。")).font(.system(size:12)).foregroundColor(Palette.secondaryText)
                Button(L("查看内存排行")){model.follow(.memoryProcesses)}.buttonStyle(AppNativeButtonStyle())
            } else if kind == .fan {
                fact("运行模式",L(model.coolingStatus))
                ForEach(readings.snapshot?.fans ?? []) {fan in
                    fact(L("风扇")+" \(fan.id+1)",valueText(fan.rpm)+" RPM · "+L(fan.manual.map{$0 ? "手动":"自动"} ?? "未知"),translate:false)
                    Text(valueText(fan.minimum)+"–"+valueText(fan.maximum)+" RPM").font(.system(size:12)).foregroundColor(Palette.secondaryText)
                }
                Text(L("图表显示可读风扇的最高转速。")).font(.system(size:12)).foregroundColor(Palette.secondaryText)
                Button(L("前往温度控制")){model.navigation.metric=nil;model.navigation.page = .thermal}.buttonStyle(AppNativeButtonStyle())
            } else if kind == .battery {
                fact("当前供电",L(readings.snapshot?.acPower.map{$0 ? "插电":"电池供电"} ?? "未知"))
                fact("电池温度",valueText(readings.snapshot?.temperature(.battery))+"°C")
                fact("充电循环",readings.telemetry?.cycles.map(String.init) ?? "—")
            }
        }.subtlePanel()
    }
    func fact(_ title:String,_ value:String,translate:Bool=true)->some View {
        HStack {Text(translate ? L(title):title).foregroundColor(Palette.secondaryText);Spacer();Text(value).appMonospacedDigit()}.font(.system(size:12))
    }
}

struct MetricTrendChart:View {
    @ObservedObject var history:MetricHistoryStore
    let kind:MetricKind
    var warningsEnabled=true
    @State private var minutes=10
    @State private var hovered:MetricPoint?
    @State private var frozen:[MetricPoint]?
    @State private var frozenEnd:Date?
    @State private var automatic=false
    @State private var filled=true
    var end:Date {frozenEnd ?? history.end}
    var full:[MetricPoint] {frozen ?? history.points(kind,minutes:minutes)}
    var values:[Double] {full.compactMap(\.value)}
    private var axis:(divisor:Double,unit:String) {
        kind.isNetwork ? NetworkRateFormat.scale(for:values.max() ?? 0):(1,kind.unit)
    }
    private func formatted(_ value:Double?)->String {
        if kind.isNetwork {return NetworkRateFormat(value).text}
        return valueText(value,"%.1f")+kind.unit
    }
    var start:Date {end.addingTimeInterval(-Double(minutes*60))}
    var scale:ClosedRange<Double> {MetricPlot.scale(values,automatic:automatic,upper:kind.fixedUpper)}
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Text(L("趋势图")).font(AppTypography.section)
                Text(axis.unit).font(.system(size:11)).foregroundColor(Palette.secondaryText)
                Spacer(minLength:16)
                SensorTrendRangePicker(minutes:$minutes)
                ChartOptions(automatic:$automatic,filled:$filled,paused:frozen != nil,onPause:togglePause,baselineTitle:kind.isNetwork ? "从零开始":"固定刻度")
            }
            if kind == .cpuUsage && warningsEnabled {Text(L("全机 CPU ≥70% 显示橙色；≥90% 连续采样满 10 秒显示红色。缺失或断档重新计时。")).font(.system(size:12)).foregroundColor(Palette.secondaryText)}
            trendChart.help(L("悬停或点击查看读数"))
                .appOverlay(alignment:(hovered?.date ?? end)<start.addingTimeInterval(Double(minutes)*30) ? .topTrailing:.topLeading) {
                    if let hovered {ChartReadout(date:hovered.date,value:formatted(hovered.value),color:MonitorAppearance.metric(kind))}
                }
            Divider().opacity(0.4)
            HStack(spacing:20) {
                stat("最低",values.min())
                Divider().frame(height:36).opacity(0.45)
                stat("采样均值",values.isEmpty ? nil:values.reduce(0,+)/Double(values.count))
                Divider().frame(height:36).opacity(0.45)
                stat("最高",values.max())
            }
        }.subtlePanel(padding:kind.isNetwork ? 16:22).onChange(of:minutes){_ in resume()}.onDisappear{resume()}
    }
    @ViewBuilder var trendChart:some View {
        let divisor=axis.divisor
        let range=scale
        let tone=MonitorAppearance.metric(kind)
        let runs=MetricWarningBands.runs(full,kind:kind,enabled:warningsEnabled,budget:240)
        let series=MetricPlotView.metricSeries(runs,normal:tone,filled:filled,divisor:divisor)
        MetricPlotView(series:series,xRange:start.timeIntervalSince1970...end.timeIntervalSince1970,
                       yRange:(range.lowerBound/divisor)...(range.upperBound/divisor),axes:true,xLabel:MetricPlotView.timeLabel,
                       selection:hovered.flatMap{point in point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0/divisor)}},
                       selectionColor:tone,onInspect:{value in
            hovered=value.flatMap{MetricPlot.nearest(full,to:Date(timeIntervalSince1970:$0),maximumDistance:kind == .memory || kind == .battery ? 30:15)}
        }).frame(height:250).accessibilityLabel(L(kind.title)+" · "+L("趋势图"))

    }

    func togglePause(){if frozen != nil {resume()} else {frozen=full;frozenEnd=history.end;hovered=nil}}
    func resume(){frozen=nil;frozenEnd=nil;hovered=nil}
    func stat(_ title:String,_ value:Double?)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(L(title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            if kind.isNetwork {
                let rate=NetworkRateFormat(value)
                MetricValue(value:rate.value,unit:rate.unit,size:20,unitSize:11)
            } else {
                MetricValue(value:valueText(value,"%.1f"),unit:kind.unit,size:20,unitSize:11)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct MetricCPUProcesses:View {
    @ObservedObject var observer:ProcessObserver
    let onReview:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {Text(L("CPU 占用排行")).font(AppTypography.section);Spacer();Button(L("查看进程排行"),action:onReview).buttonStyle(AppNativeButtonStyle())}
            ForEach(observer.allRows.sorted{$0.reading.cpu>$1.reading.cpu}.prefix(5)) {row in HStack{Text(row.name).lineLimit(1);Spacer();Text(String(format:"%.1f%%",row.reading.cpu)).appMonospacedDigit()}.font(.system(size:12))}
            Text(L("每 5 秒更新；进程 CPU 以单个核心 100% 计，多线程应用可能超过 100%。")).font(.system(size:12)).foregroundColor(Palette.secondaryText)
        }.subtlePanel()
    }
}
