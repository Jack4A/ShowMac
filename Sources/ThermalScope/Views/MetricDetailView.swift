import SwiftUI
import ThermalCore

struct MetricDetailView:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    @State private var confirmingCache=false
    let kind:MetricKind
    init(model:AppModel,kind:MetricKind) {self.model=model;self.readings=model.readings;self.history=model.metricHistory;self.kind=kind}
    var current:Double? {readings.value(kind)}
    private var reading:LiveMetricReading {
        let level=MetricWarningBands.current(current,points:kind == .cpuUsage ? history.menuCPU:[],at:history.end,kind:kind,enabled:model.menuCPUWarnings)
        let date=kind.usesSystemTelemetry ? readings.telemetry?.date:readings.snapshot?.date
        return LiveMetricReading(kind:kind,value:current,date:date,level:level)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:layout.short ? 10:14) {
            let hasHistory=kind.sensor != nil && current == nil &&
                (history.points(kind,minutes:30).firstReadingDate != nil ||
                 history.points(kind,minutes:TrendRange.month.minutes).firstReadingDate != nil)
            if kind.sensor != nil,current == nil,!hasHistory {
                SensorUnavailableNotice().subtlePanel()
            } else {
                if kind.sensor != nil {
                    if current == nil {MissingCurrentReading()}
                    TemperaturePanel(timeline:model.timeline,detail:reading).equatable()
                } else {
                    MetricTrendChart(history:history,electricity:model.electricity,reading:reading,warningsEnabled:model.menuCPUWarnings) {
                        NetworkReadings(readings:readings,kind:kind,onSelect:model.navigation.showMetric)
                    }
                }
                if kind == .battery || kind == .dischargingPower,let runtime=readings.batteryRuntime {
                    BatteryRuntimeView(model:model,runtime:runtime).subtlePanel(padding:18)
                }
                if hasFacts {facts}
                if kind == .cpuUsage || kind == .memory {
                    MetricProcesses(observer:model.processes,memory:kind == .memory,inspect:{model.navigation.applicationID=$0}) {
                        if kind == .memory {model.follow(.memoryProcesses)}
                        else {model.processes.sort = .cpu;model.navigation.go(.processes)}
                    }
                }
            }
        }.onAppear {if let sensor=kind.sensor {model.timeline.sensor=sensor}}
    }
    private var fans:[FanReading] {readings.snapshot?.fans.filter{$0.rpm != nil} ?? []}
    private var hasFacts:Bool {
        switch kind {
        case .cpuUsage,.download,.upload,.power,.chargingPower,.dischargingPower,.gpuClock,.gpuMemory:return false
        case .memory:return memoryText != nil || readings.snapshot?.memoryPressure != nil
        case .battery:return readings.snapshot?.acPower != nil || readings.snapshot?.temperature(.battery) != nil || readings.telemetry?.cycles != nil
        case .fan:return !fans.isEmpty
        case .cpuTemperature,.gpuTemperature,.storageTemperature:
            guard let sample=readings.snapshot,let sensor=kind.sensor else{return false}
            return !fans.isEmpty || sample.temperature(sensor) != nil || sample.thermalTitle != "未知"
        }
    }
    private var facts:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:6) {
                Text(L("指标详情")).font(AppTypography.section)
                Spacer()
                if kind.sensor != nil {
                    Button(L("查看传感器")){model.navigation.metric=nil;model.navigation.page = .sensors}.buttonStyle(AppNativeButtonStyle())
                } else if kind == .memory && AppDistribution.hardwareControlAvailable {
                    Button(L("清理文件缓存…")){confirmingCache=true}.buttonStyle(AppChoiceButtonStyle())
                        .disabled(model.busy)
                        .alert(isPresented:$confirmingCache) {
                            Alert(title:Text(L("清理系统文件缓存？")),
                                  message:Text(L("只清理磁盘读写缓存，不删除文件，也不会释放应用正在使用的内存。后续读取可能变慢，系统可能要求授权。")),
                                  primaryButton:.default(Text(L("清理缓存"))){model.clearFileCache()},
                                  secondaryButton:.cancel(Text(L("取消"))))
                        }
                } else if kind == .fan {
                    Button(L("前往温度控制")){model.navigation.metric=nil;model.navigation.page = .thermal}.buttonStyle(AppNativeButtonStyle())
                }
            }
            if let sensor=kind.sensor {
                if let sample=readings.snapshot,sample.thermalTitle != "未知" {fact("热压力",L(sample.thermalTitle))}
                if !fans.isEmpty {fact("运行模式",L(model.coolingStatus))}
                let sensors=(readings.snapshot?.sensors ?? []).filter{$0.category==sensor}.sorted{$0.key<$1.key}
                if !sensors.isEmpty {
                    AppDisclosureGroup(L("传感器读数")) {
                        ForEach(sensors) {reading in
                            fact(reading.label+" · "+reading.key,String(format:"%.1f°C",reading.celsius),translate:false)
                                .padding(.vertical,3)
                        }
                    }
                    note("汇总温度取该类可读传感器的最高值。")
                }
            } else if kind == .memory {
                HStack(spacing:14) {
                    if let memoryText {memoryFact("已用 / 总计",memoryText)}
                    if let pressure=readings.snapshot?.memoryPressure {memoryFact("内存压力",L(pressure.title))}
                    if let value=readings.telemetry?.compressedMemory {
                        memoryFact("已压缩",ByteCountFormatter.string(fromByteCount:Int64(clamping:UInt64(value)),countStyle:.memory))
                    }
                    if let value=readings.telemetry?.swapUsed {
                        memoryFact("已用交换空间",ByteCountFormatter.string(fromByteCount:Int64(clamping:UInt64(value)),countStyle:.memory))
                    }
                }
            } else if kind == .fan {
                fact("运行模式",L(model.coolingStatus))
                ForEach(fans) {fan in
                    HStack {
                        VStack(alignment:.leading,spacing:4) {
                            Text(L("风扇")+" \(fan.id+1)")
                            if let low=fan.minimum,let high=fan.maximum {
                                Text(valueText(low)+"–"+valueText(high)+" RPM").foregroundColor(Palette.secondaryText)
                            }
                        }
                        Spacer()
                        Text(sensorValueText(fan.rpm,kind:.fan)+(fan.manual.map{" · "+L($0 ? "手动":"自动")} ?? ""))
                    }.font(AppTypography.caption).appMonospacedDigit()
                }
                note("图表显示可读风扇的最高转速。")
            } else if kind == .battery {
                if let ac=readings.snapshot?.acPower {fact("当前供电",L(ac ? "插电":"电池供电"))}
                if let temperature=readings.snapshot?.temperature(.battery) {fact("电池温度",sensorValueText(temperature,kind:.temperature))}
                if let cycles=readings.telemetry?.cycles {fact("充电循环",String(cycles))}
            }
        }.subtlePanel(padding:18)
    }
    private func memoryFact(_ title:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(L(title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            Text(value).font(AppTypography.number(15,weight:.medium)).appMonospacedDigit()
        }.lineLimit(1).minimumScaleFactor(0.84).frame(maxWidth:.infinity,alignment:.leading)
    }
    private var memoryText:String? {
        guard let telemetry=readings.telemetry,let used=telemetry.memoryUsed,telemetry.memoryTotal>0 else{return nil}
        return String(format:"%.1f / %.0f GB",used/1_073_741_824,telemetry.memoryTotal/1_073_741_824)
    }
    private func note(_ key:String)->some View {
        Text(L(key)).font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
    }
    private func fact(_ title:String,_ value:String,translate:Bool=true)->some View {
        HStack {Text(translate ? L(title):title).foregroundColor(Palette.secondaryText);Spacer();Text(value).appMonospacedDigit()}.font(.system(size:12))
    }
}

private struct NetworkReadings:View {
    @ObservedObject var readings:LiveReadings
    let kind:MetricKind
    let onSelect:(MetricKind)->Void
    var body:some View {
        VStack(spacing:8) {
            direction(.download)
            direction(.upload)
        }.accessibilityElement(children:.contain).accessibilityLabel(L("切换网速曲线"))
    }
    private func direction(_ metric:MetricKind)->some View {
        let rate=NetworkRateFormat(readings.value(metric))
        let selected=kind==metric
        let color=MonitorAppearance.color(metric)
        let shape=RoundedRectangle(cornerRadius:11,style:.continuous)
        return Button {
            if !selected {onSelect(metric)}
        } label:{
            VStack(alignment:.leading,spacing:5) {
                HStack {
                    Label {Text(L(metric.title))} icon:{AppGlyph(MonitorAppearance.symbol(metric),tint:MonitorAppearance.color(metric),size:18)}
                    Spacer()
                    if selected {Image(systemName:"checkmark.circle.fill")}
                }.font(AppTypography.caption).foregroundColor(selected ? color:Palette.secondaryText)
                MetricValue(value:rate.value,unit:rate.unit,size:26,unitSize:13)
            }.padding(10)
                .appBackground {shape.fill(selected ? color.opacity(0.09):Palette.canvas)}
                .appOverlay {shape.strokeBorder(selected ? color:Palette.border,lineWidth:selected ? 1.2:0.5)}
                .contentShape(shape)
        }.buttonStyle(.plain).help(L("切换网速曲线")+" · "+L(metric.title))
            .accessibilityLabel(L(metric.title)+" · "+rate.text)
            .accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityIdentifier("network.direction."+metric.rawValue)
    }
}

struct NetworkPinMenu:View {
    @ObservedObject var model:AppModel
    var body:some View {
        let items=model.effectiveMenuComponents
        let pins=items.filter{$0.metric == .network || $0.isSingleNetworkValue}
        let combined=pins.contains{$0.metric == .network}
        let full=items.count>=MenuBarComponent.limit
        let label=pins.isEmpty ? L("固定到菜单栏"):L("菜单栏")+" · "+(pins.count==1 ? pins[0].metric.title:L("网速"))
        return Menu {
            if !combined {
                ForEach([MenuMetric.download,.upload,.network]) {metric in
                    let pinned=pins.contains{$0.metric==metric}
                    let replacing=metric == .network && !pins.isEmpty
                    Button {
                        if metric == .network {model.pinCombinedNetwork()}
                        else {model.insertMenuComponent(metric:metric,style:.iconValue)}
                    } label:{
                        Label(replacing ? L("合并上传与下载"):metric.title,systemImage:pinned ? "checkmark":metric.symbol)
                    }.disabled(pinned || (full && !replacing))
                }
            }
            if !pins.isEmpty {
                if !combined {Divider()}
                ForEach(pins) {pin in
                    Button(L("取消固定")+" · "+pin.metric.title) {model.removeMenuComponent(id:pin.id)}
                        .disabled(items.count==1)
                }
            }
            Divider()
            Button(L("状态栏组件")+"…") {model.navigation.displayDestination = .menu;model.navigation.preferencesSection = .display;model.tab=1}
        } label:{
            Label(label,systemImage:pins.isEmpty ? "pin":"pin.fill")
        }.menuStyle(BorderlessButtonMenuStyle()).fixedSize().padding(.horizontal,12).frame(height:28)
            .modifier(AppControlSurface()).help(L("固定到菜单栏")).accessibilityIdentifier("pin.network")
    }
}

private struct MissingCurrentReading:View {
    var body:some View {
        Label(L("当前读数暂时中断，以下为已有历史采样。"),systemImage:AppSymbols.resolve("exclamationmark.circle"))
            .font(AppTypography.caption).foregroundColor(Palette.warmReading)
    }
}

private struct MetricTrendChart<Directions:View>:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var history:MetricHistoryStore
    @ObservedObject var electricity:ElectricityHistoryStore
    let reading:LiveMetricReading
    let warningsEnabled:Bool
    @ViewBuilder let directions:()->Directions
    private var kind:MetricKind {reading.kind}
    @State private var otherFrozen:[MetricPoint]?
    @State private var timeRange=TrendRange.automatic
    @State private var hovered:MetricPoint?
    @State private var frozen:[MetricPoint]?
    @State private var frozenPower:ElectricityPowerHistory.Series?
    @State private var frozenEnd:Date?
    @State private var automatic=false
    @State private var filled=true
    var end:Date {frozenEnd ?? history.end}
    private var archivedPower:ElectricityPowerHistory.Series? {
        if let frozenPower {return frozenPower}
        if kind.isPower,timeRange.isHourly {
            let interval = DateInterval(start:end.addingTimeInterval(-Double(timeRange.minutes)*60),end:end)
            // Power metric long ranges reuse the persistent ElectricityPowerHistory
            // envelopes (min+hourly). .power uses systemWatts; .chargingPower /
            // .dischargingPower use the matching battery-side source.
            let source:ElectricitySource = switch kind {
            case .power:.system
            case .chargingPower:.charging
            case .dischargingPower:.battery
            default:.system
            }
            return electricity.powerSeries(in:interval,source:source)
        }
        return nil
    }
    var full:[MetricPoint] {
        frozen ?? archivedPower?.points ?? history.points(kind,minutes:timeRange.minutes)
    }
    var values:[Double] {full.compactMap(\.value)}
    private var axis:(divisor:Double,unit:String) {
        kind.isNetwork ? NetworkRateFormat.scale(for:values.max() ?? 0):(1,kind.unit)
    }
    private func formatted(_ value:Double?)->String {
        kind.isNetwork ? NetworkRateFormat(value).text:reading.format(value)
    }
    var start:Date {timeRange.start(first:full.firstReadingDate,end:end)}
    var scale:ClosedRange<Double> {
        if let sensor=kind.gpuSensorKind {
            let range=sensorTrendScale(full,kind:sensor)
            return automatic ? range:0...range.upperBound
        }
        return MetricPlot.scale(values,automatic:automatic,upper:kind.fixedUpper)
    }
    private var otherDirection:MetricKind {kind == .download ? .upload:.download}
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if values.isEmpty {
                VStack(spacing:4) {
                    HStack {
                        ToolSection(title:"趋势图",symbol:MonitorAppearance.symbol(kind),tint:MonitorAppearance.color(kind))
                        Spacer()
                        SensorTrendRangePicker(range:$timeRange,allowsHourly:kind.allowsHourly)
                    }
                    if let value=reading.value {
                        Text(formatted(value)).font(AppTypography.number(28,weight:.semibold)).frame(minHeight:96)
                    } else {
                        EmptyPanelContent(symbol:MonitorAppearance.symbol(kind),title:emptyTitle,detail:emptyDetail)
                    }
                }.subtlePanel(padding:18)
            } else {
                if reading.value == nil && !kind.isNetwork {MissingCurrentReading()}
                populatedChart
            }
        }.onChange(of:timeRange){_ in resume()}.onChange(of:kind){kind in
            if !kind.allowsHourly && timeRange.isHourly {timeRange = .automatic}
            resume()
        }.onDisappear{resume()}
    }
    private var emptyTitle:String {
        switch kind {
        case .fan:return "未读取到风扇转速"
        case .download,.upload:return "等待有效的网络采样"
        case .chargingPower,.dischargingPower:return "所选时段没有功率记录"
        default:return "未读取到该指标，暂无趋势"
        }
    }
    private var emptyDetail:String? {
        switch kind {
        case .chargingPower:return "电池充电时会记录功率。可切换时间范围查看之前的记录。"
        case .dischargingPower:return "电池放电时会记录功率。可切换时间范围查看之前的记录。"
        case .fan:return "此设备可能没有风扇，或系统没有提供转速读数。"
        default:return nil
        }
    }
    @ViewBuilder private var populatedChart:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                ToolSection(title:kind.isNetwork ? kind.title:"趋势图",symbol:MonitorAppearance.symbol(kind),tint:MonitorAppearance.color(kind))
                Text(axis.unit).font(.system(size:11)).foregroundColor(Palette.secondaryText)
                if timeRange.isHourly && !kind.isPower {
                    Text(L("小时均值")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                Text(timeRange.periodText(first:full.firstReadingDate,last:full.lastReadingDate))
                    .font(AppTypography.caption).foregroundColor(Palette.secondaryText).appMonospacedDigit().lineLimit(1)
                Spacer(minLength:8)
                SensorTrendRangePicker(range:$timeRange,allowsHourly:kind.allowsHourly)
                ChartOptions(automatic:$automatic,filled:$filled,paused:frozen != nil,onPause:togglePause,baselineTitle:kind.isNetwork || kind.gpuSensorKind != nil ? "从零开始":"固定刻度")
            }
            StatisticsSplit {
                if kind.isNetwork,reading.value != nil {directions()}
                else if kind.isNetwork {RangeStatistics(values:values,format:formatted)}
                else {LiveMetricSummary(reading:reading,values:values,archivedPower:archivedPower)}
            } chart:{
                trendChart.help(L("悬停或点击查看读数"))
                    .appOverlay(alignment:(hovered?.date ?? end)<start.addingTimeInterval(end.timeIntervalSince(start)/2) ? .topTrailing:.topLeading) {
                        if let hovered {ChartReadout(date:hovered.date,value:formatted(hovered.value),color:MonitorAppearance.color(kind),showDate:timeRange.isHourly)}
                    }
            }
            if kind == .cpuUsage {
                let warning=L("全机 CPU ≥70% 显示橙色；≥90% 连续采样满 10 秒显示红色。缺失或断档重新计时。")
                Text(L("100% 表示全部核心")+(warningsEnabled ? "  ·  "+warning:""))
                    .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(18).modifier(NeutralPanelSurface())
        if kind.isNetwork {
            let other=otherFrozen ?? history.points(otherDirection,minutes:timeRange.minutes)
            let down=kind == .download ? full:other
            let up=kind == .upload ? full:other
            if down.firstReadingDate != nil || up.firstReadingDate != nil {
                HStack(spacing:14) {
                    if down.firstReadingDate != nil {networkStats(.download,points:down)}
                    if up.firstReadingDate != nil {networkStats(.upload,points:up)}
                }
            }
            HStack {
                Text(L("按采样间隔计算 Wi-Fi 和以太网的平均传输速度，包含局域网流量。"))
                Spacer(minLength:8)
                if reading.value==nil {Text(L("等待有效的网络采样"))}
                else if let date=reading.date {Text(date,style:.time).appMonospacedDigit()}
            }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
        }
    }
    private func networkStats(_ metric:MetricKind,points:[MetricPoint])->some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label {Text(L(metric.title))} icon:{AppGlyph(MonitorAppearance.symbol(metric),tint:MonitorAppearance.color(metric),size:18)}.font(AppTypography.section)
                Spacer()
                Text(timeRange.periodText(first:points.firstReadingDate,last:points.lastReadingDate))
                    .font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(1)
            }
            MetricCardSparkline(points:points,ending:end,kind:metric,starting:timeRange.start(first:points.firstReadingDate,end:end))
                .frame(height:52)
            RangeStatistics(values:points.compactMap(\.value),format:{NetworkRateFormat($0).text})
        }.subtlePanel(padding:16)
    }
    @ViewBuilder var trendChart:some View {
        let divisor=axis.divisor
        let range=scale
        let tone=MonitorAppearance.color(kind)
        let runs=MetricWarningBands.runs(full,kind:kind,enabled:warningsEnabled,budget:240)
        let series=MetricPlotView.metricSeries(runs,normal:tone,filled:filled,divisor:divisor,curved:kind.isPower)
        MetricPlotView(series:series,xRange:start.timeIntervalSince1970...end.timeIntervalSince1970,
                       yRange:(range.lowerBound/divisor)...(range.upperBound/divisor),axes:true,xLabel:MetricPlotView.timeLabel(span:end.timeIntervalSince(start)),
                       selection:hovered.flatMap{point in point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0/divisor)}},
                       selectionColor:tone,onInspect:{value in
            guard let value else{hovered=nil;return}
            let date=Date(timeIntervalSince1970:value)
            if kind.isPower,timeRange.isHourly {
                hovered=ElectricityPowerHistory.nearest(in:Dictionary(grouping:full,by:\.segment),at:date,pointTolerance:30)
            } else {
                hovered=MetricPlot.nearest(full,to:date,maximumDistance:timeRange.inspectionDistance(kind.usesSystemTelemetry ? 30:15))
            }
        }).frame(height:layout.short && kind == .memory ? 152:184+layout.extra*0.5).accessibilityElement(children:.ignore).accessibilityLabel(L(kind.title)+" · "+L("趋势图"))

    }

    private func togglePause() {
        if frozen != nil {resume();return}
        frozenPower=archivedPower;frozen=full;frozenEnd=history.end;hovered=nil
        if kind.isNetwork {otherFrozen=history.points(otherDirection,minutes:timeRange.minutes)}
    }
    private func resume(){frozen=nil;frozenPower=nil;otherFrozen=nil;frozenEnd=nil;hovered=nil}
}

private struct MetricProcesses:View {
    @ObservedObject var observer:ProcessObserver
    let memory:Bool
    let inspect:(String)->Void
    let onReview:()->Void
    private func value(_ group:ApplicationUsage)->Double {
        memory ? Double(group.memory):(group.average ?? group.cpu)
    }
    var body:some View {
        let rows=observer.usage.sorted{value($0)==value($1) ? $0.cpu>$1.cpu:value($0)>value($1)}.prefix(5)
        let maximum=rows.first.map{max(1,value($0))} ?? 1
        if !rows.isEmpty {
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Text(L(memory ? "应用内存占用":"应用 CPU 占用")).font(AppTypography.section)
                    Spacer()
                    Button(L("全部进程"),action:onReview).buttonStyle(AppChoiceButtonStyle())
                }
                HStack {
                    Text(L("应用 / 进程"))
                    Spacer()
                    if !memory && observer.observedSeconds>0 {
                        Text(String(format:L("近 %d 秒均值"),Int(observer.observedSeconds.rounded())))
                    }
                    Text(L("当前")).frame(width:84,alignment:.trailing)
                    Color.clear.frame(width:14,height:1)
                }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                ForEach(rows) {group in
                    Divider().opacity(0.55)
                    Button {inspect(group.id)} label:{
                        HStack(spacing:8) {
                            Text(group.name).lineLimit(2).minimumScaleFactor(0.88).multilineTextAlignment(.leading)
                            if group.count>1 {
                                Text("\(group.count)").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                                    .padding(.horizontal,6).padding(.vertical,1).appBackground(Palette.inset,in:Capsule())
                            }
                            if group.protected {
                                Image(systemName:"lock").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                                    .help(L("任务运行中，已保护"))
                            }
                            Spacer(minLength:4)
                            Capsule().fill(Palette.inset).frame(width:116,height:6)
                                .overlay(Capsule().fill(MonitorAppearance.color(memory ? .memory:.cpuUsage).opacity(0.76)).frame(width:max(2,116*CGFloat(value(group)/maximum))),alignment:.leading)
                            if !memory && observer.observedSeconds>0 {
                                Text(group.average.map{String(format:"%.1f%%",$0)} ?? "—").frame(width:84,alignment:.trailing)
                            }
                            Text(memory ? ByteCountFormatter.string(fromByteCount:Int64(clamping:group.memory),countStyle:.memory)
                                 :String(format:"%.1f%%",group.cpu)).frame(width:84,alignment:.trailing)
                            Image(systemName:"chevron.right").font(AppTypography.caption).foregroundColor(Palette.secondaryText).frame(width:14)
                        }.font(AppTypography.body).appMonospacedDigit().contentShape(Rectangle())
                    }.buttonStyle(.plain).help(L("查看相关应用")+" · "+group.name)
                }
                if !memory {
                    Text(L("每 5 秒更新；进程 CPU 以单个核心 100% 计，多线程应用可能超过 100%。")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
            }.subtlePanel(padding:18)
        }
    }
}
