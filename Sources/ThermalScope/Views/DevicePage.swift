import SwiftUI
import ThermalCore

struct DeviceTabs:View {
    @ObservedObject var monitor:DeviceMonitor
    private func symbol(_ tab:DeviceTab)->String {
        switch tab {
        case .overview:return "cpu"
        case .storage:return "internaldrive"
        case .connection:return "network"
        case .battery:return "powerplug"
        case .history:return "chart.xyaxis.line"
        }
    }
    var body:some View {
        AppSegmentedPicker(title:L("本机概览"),selection:monitor.tab,
            choices:DeviceTab.allCases.map{AppChoice($0,L($0.rawValue),symbol:symbol($0))},
            expands:true,compact:true,onSelect:{value in
                monitor.tab=value;monitor.notice=nil
                if value != .connection {monitor.stopProbing()}
            })
    }
}

struct DevicePage:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    let scrollToTop:()->Void
    @ObservedObject var monitor:DeviceMonitor
    @ObservedObject var readings:LiveReadings
    @ObservedObject var processes:ProcessObserver
    @ObservedObject var electricity:ElectricityHistoryStore
    @State private var eject:DeviceDisk?
    @State private var minutes=2
    init(model:AppModel,scrollToTop:@escaping()->Void) {
        self.scrollToTop=scrollToTop
        self.model=model;monitor=model.device;readings=model.readings;processes=model.processes;electricity=model.electricity
    }
    private var sample:DeviceMetrics {monitor.sample}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            if let notice=monitor.notice {Text(notice).font(AppTypography.caption).foregroundColor(Palette.secondaryText)}
            switch monitor.tab {
            case .overview:overview
            case .storage:storage
            case .connection:ConnectionPanel(model:model,monitor:monitor,readings:readings)
            case .battery:power
            case .history:history
            }
        }.onChange(of:monitor.tab) {_ in scrollToTop()}
    }
    @ViewBuilder private var overview:some View {
        if sample.system.isEmpty {ProgressView().frame(maxWidth:.infinity)}
        else {
            HStack(spacing:14) {
                MacIllustration(size:layout.wide ? 122:92)
                VStack(alignment:.leading,spacing:5) {
                    Text(sample.chip.isEmpty ? sample.machine:sample.chip).font(.system(size:21,weight:.semibold))
                    Text([sample.chip.isEmpty ? "":sample.machine,sample.system].filter{!$0.isEmpty}.joined(separator:"  ·  "))
                        .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                Spacer(minLength:1)
                if !sample.coreTypes.isEmpty {
                    spec("CPU",sample.coreTypes)
                    Divider().frame(height:34)
                }
                if let total=readings.telemetry?.memoryTotal,total>0 {spec("内存",String(format:"%.0f GB",total/1073741824))}
            }.padding(.horizontal,18).padding(.vertical,14).modifier(NeutralPanelSurface())
            if !sample.cores.isEmpty {
                VStack(alignment:.leading,spacing:14) {
                    HStack {
                        ToolSection(title:"核心负载",symbol:"cpu")
                        Spacer(minLength:4)
                        if sample.load.count==3 {
                            Text(L("平均负载")).foregroundColor(Palette.secondaryText)
                            ForEach([0,1,2],id:\.self){index in
                                Text(String(format:L("%d 分钟"),[1,5,15][index])).foregroundColor(Palette.secondaryText)
                                Text(String(format:"%.2f",sample.load[index])).font(AppTypography.number(12)).padding(.trailing,4)
                            }
                        }
                    }.font(AppTypography.caption).lineLimit(1)
                    DeviceCores(values:sample.cores,height:(sample.cores.count>12 ? 38:60)+layout.extra*0.14)
                }.subtlePanel(padding:16)
            }
            HStack(spacing:12) {
                if let cpu=readings.value(.cpuUsage) {trace(.cpuUsage,value:cpu,minutes:2,height:layout.trendHeight)}
                if let gpu=sample.gpu {
                    DeviceTrace(title:"GPU 使用率",symbol:MonitorAppearance.graphicsSymbol,
                                points:devicePoints(monitor.history,\.gpu),end:sample.date,current:gpu,height:layout.trendHeight)
                }
            }
            if let used=readings.value(.memory) {
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Button {model.navigation.showMetric(.memory)} label:{
                            HStack(spacing:6) {ToolSection(title:"内存",symbol:"memorychip");OverviewChevron()}
                        }.buttonStyle(OverviewButtonStyle())
                        Spacer()
                        Text(String(format:"%.1f%%",used)).font(AppTypography.number(16,weight:.semibold)).foregroundColor(MonitorAppearance.color(.memory))
                    }
                    LevelTrack(fraction:used/100,color:MonitorAppearance.color(.memory),height:8)
                    HStack(spacing:14) {
                        if let t=readings.telemetry,let amount=t.memoryUsed {
                            mini("可用内存",ByteCountFormatter.string(fromByteCount:Int64(max(0,t.memoryTotal-amount)),countStyle:.memory))
                        }
                        if let pressure=readings.snapshot?.memoryPressure {mini("内存压力",L(pressure.title))}
                        if let rate=sample.swapIn {mini("交换读入",NetworkRateFormat(rate).text)}
                        if let rate=sample.swapOut {mini("交换写出",NetworkRateFormat(rate).text)}
                    }
                }.subtlePanel(padding:16)
            }
        }
    }
    private func spec(_ key:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(L(key)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            Text(value).font(AppTypography.number(16,weight:.semibold))
        }.lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal,8)
    }
    private func mini(_ title:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(L(title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            Text(value).font(AppTypography.number(14,weight:.medium))
        }.lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth:.infinity,alignment:.leading)
    }
    @ViewBuilder private var storage:some View {
        ForEach(monitor.disks){disk in
            DiskSummary(title:disk.name,total:disk.total,free:disk.available,removable:disk.removable,
                        health:disk.id=="/" ? sample.smart:nil) {
                Button {model.navigation.page = .space;model.space.scan(disk.url)} label:{
                    Label(L("空间透视"),systemImage:"square.grid.2x2")
                }.buttonStyle(AppChoiceButtonStyle())
                if disk.removable {AppIconButton(title:L("推出磁盘"),symbol:"eject"){eject=disk}}
            }
        }.alert(item:$eject){disk in
            Alert(title:Text(L("推出磁盘？")),message:Text(disk.name),primaryButton:.default(Text(L("推出"))){monitor.eject(disk)},secondaryButton:.cancel(Text(L("取消"))))
        }
        HStack(spacing:14) {
            if let r=sample.read {diskPlot("磁盘读取",value:r,key:\.read)}
            if let w=sample.write {diskPlot("磁盘写入",value:w,key:\.write)}
        }
        let top=processes.allRows.filter{($0.reading.diskRate ?? 0)>0}.sorted{($0.reading.diskRate ?? 0)>($1.reading.diskRate ?? 0)}.prefix(5)
        if !top.isEmpty {
            VStack(alignment:.leading,spacing:10) {
                HStack {ToolSection(title:"磁盘活动",symbol:"waveform.path.ecg");Spacer();Button(L("全部进程")){processes.sort = .disk;model.navigation.go(.processes)}.buttonStyle(AppChoiceButtonStyle())}
                ForEach(top){row in
                    Divider()
                    Button {model.navigation.applicationID=row.groupID} label:{
                        HStack(spacing:14) {
                            Text(row.name).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            LevelTrack(fraction:(row.reading.diskRate ?? 0)/max(1,top.first?.reading.diskRate ?? 1),color:Palette.violet).frame(width:110)
                            Text(NetworkRateFormat(row.reading.diskRate).text).font(AppTypography.number(13)).frame(width:104,alignment:.trailing)
                            OverviewChevron()
                        }.contentShape(Rectangle())
                    }.buttonStyle(OverviewButtonStyle())
                }
            }.subtlePanel(padding:18)
        }
    }
    private func diskPlot(_ label:String,value:Double,key:KeyPath<DeviceMetrics,Double?>)->some View {
        DeviceTrace(title:label,symbol:"internaldrive",points:devicePoints(monitor.history,key),
                    end:sample.date,current:value,rate:true,height:112+layout.extra*0.32)
    }
    @ViewBuilder private var power:some View {
        let source:ElectricitySource=electricity.watts[.system] != nil ? .system:electricity.source
        let watts=electricity.watts[source]
        let end=electricity.sampledAt ?? sample.date
        let records=electricity.powerHistory.recentRecords(source:source,in:DateInterval(start:end.addingTimeInterval(-120),end:end))
        if watts != nil || sample.adapter != nil || readings.snapshot?.acPower != nil {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    ToolSection(title:watts == nil ? "设备功率":source.title,symbol:"bolt.fill")
                    Spacer()
                    Button(L("用电统计")){model.navigation.page = .electricity}.buttonStyle(AppChoiceButtonStyle())
                }
                StatisticsSplit(width:180) {
                    if let watts {
                        MetricValue(value:String(format:"%.1f",watts),unit:"W",size:32,unitSize:16,weight:.semibold,foreground:Palette.primaryText)
                    }
                    if let ac=readings.snapshot?.acPower {StatisticLine("当前供电",L(ac ? "插电":"电池供电"))}
                    if let adapter=sample.adapter {StatisticLine("适配器",String(format:"%.0f W",adapter))}
                } chart:{
                    if !records.isEmpty {
                        let to=end.timeIntervalSince1970
                        MetricPlotView(series:MetricPlotView.metricSeries(MetricWarningBands.runs(records,kind:nil),normal:MonitorAppearance.energy,filled:true),
                                       xRange:(to-120)...to,yRange:MetricPlot.scale(records.compactMap(\.value),automatic:true),
                                       axes:true,xTicks:[to-120,to-60,to],xLabel:{MetricPlotView.clock(Date(timeIntervalSince1970:$0))})
                            .frame(height:layout.trendHeight)
                    }
                }
            }.padding(16).modifier(NeutralPanelSurface())
        }
        if readings.telemetry?.batteryPercent != nil {
            VStack(alignment:.leading,spacing:12) {
                Button {model.navigation.showMetric(.battery)} label:{
                    HStack(spacing:7) {
                        ToolSection(title:"电池",symbol:"battery.75percent");OverviewChevron()
                        Spacer()
                        if let p=readings.telemetry?.batteryPercent {
                            Text(String(format:"%.0f%%",p)).font(AppTypography.number(18,weight:.semibold)).foregroundColor(Palette.primaryText)
                        }
                    }
                }.buttonStyle(OverviewButtonStyle())
                HStack {
                    if let health=sample.health {mini("估计健康度",String(format:"%.0f%%",health))}
                    if let count=readings.telemetry?.cycles {mini("充电循环","\(count)")}
                    if let c=readings.snapshot?.temperature(.battery) {mini("电池温度",String(format:"%.1f°C",c))}
                    if let min=sample.minutes {mini("预计时间",String(format:L("%d 分钟"),min))}
                }
                if monitor.charge.samples.count>=2 {
                    HStack {
                        Text(L("近 24 小时电量"))
                        Spacer()
                        if let first=monitor.charge.samples.first {
                            Text(first.date,style:.date);Text(first.date,style:.time)
                        }
                        Text("–");Text(sample.date,style:.date);Text(sample.date,style:.time)
                    }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    DevicePlot(points:monitor.charge.samples.map{($0.date,$0.percent)},end:sample.date,seconds:86400,color:MonitorAppearance.energy,ceiling:100).frame(height:62+layout.extra*0.32)
                } else {
                    let recent=model.metricHistory.points(.battery,minutes:30)
                    if recent.count>1 {
                        DevicePlot(points:recent.map{($0.date,$0.value)},end:model.metricHistory.end,
                                   seconds:1800,color:MonitorAppearance.energy,ceiling:100).frame(height:56+layout.extra*0.32)
                    }
                }
            }.subtlePanel(padding:18)
        }
        if !sample.accessories.isEmpty {
            VStack(alignment:.leading,spacing:13) {
                ToolSection(title:"外设电量",symbol:"keyboard")
                ForEach(sample.accessories.keys.sorted(),id:\.self){key in
                    let percent=sample.accessories[key] ?? 0
                    HStack {
                        let name=key.lowercased()
                        Image(systemName:AppSymbols.resolve(name.contains("mouse") ? "computermouse":(name.contains("keyboard") ? "keyboard":"battery.75percent")))
                            .foregroundColor(Palette.secondaryText).frame(width:18)
                        Text(key);Spacer()
                        LevelTrack(fraction:Double(percent)/100,color:MonitorAppearance.energy).frame(width:128)
                        Text("\(percent)%").frame(width:44,alignment:.trailing)
                    }
                }
            }.subtlePanel(padding:18)
        }
        VStack(spacing:13) {
            HStack {
                AppGlyph("moon.fill",size:30)
                WakeButton(session:model.wake,observer:processes,embedded:true)
            }
            if model.clamshell.canArmAutomatic {
                Divider()
                HStack {
                    AppGlyph("laptopcomputer",size:30)
                    ClamshellModeSettings(mode:model.clamshell,busy:model.busy,embedded:true)
                }
            }
        }.subtlePanel(padding:16)
    }
    private var history:some View {
        VStack(spacing:14) {
            HStack {
                AppSegmentedPicker(title:L("趋势时间范围"),selection:minutes,choices:[2,5,10,30].map{AppChoice($0,String(format:L("%d 分钟"),$0))},compact:true,onSelect:{minutes=$0})
                Spacer();Button(L("导出采样"),action:model.exportCSV).buttonStyle(AppChoiceButtonStyle())
            }
            let available=[MetricKind.cpuUsage,.memory,.cpuTemperature,.gpuTemperature,.fan,.battery,.download,.upload].filter{readings.value($0) != nil}
            ForEach(Array(stride(from:0,to:available.count,by:2)),id:\.self) {index in
                HStack(spacing:12) {
                    ForEach(Array(available.dropFirst(index).prefix(2))) {kind in
                        if let value=readings.value(kind) {trace(kind,value:value,minutes:minutes,height:94)}
                    }
                }
            }
        }
    }
    private func trace(_ kind:MetricKind,value:Double,minutes:Int,height:CGFloat)->some View {
        DeviceTrace(title:kind.title,symbol:MonitorAppearance.symbol(kind),
                    points:model.metricHistory.points(kind,minutes:minutes),end:model.metricHistory.end,
                    current:value,kind:kind,seconds:Double(minutes*60),height:height,
                    action:{model.navigation.showMetric(kind)})
    }
}

struct DevicePlot:View {
    let points:[(Date,Double?)]
    let end:Date
    let seconds:Double
    let color:Color
    let ceiling:Double?
    var body:some View {
        let usable=points.compactMap{$0.1}
        let start=max(-seconds,points.first?.0.timeIntervalSince(end) ?? -seconds)
        MetricPlotView(series:[.init(id:"active",points:series,color:color,filled:true)],
                       xRange:min(-1,start)...0,yRange:0...(ceiling ?? max(1,(usable.max() ?? 1)*1.1)))
    }
    private var series:[MetricPlotView.Point] {
        var segment=0,last:Date?,output=[MetricPlotView.Point]()
        for (date,value) in points {
            guard let value else{segment+=1;continue}
            if let last,date.timeIntervalSince(last)>(seconds>=86400 ? 620:35) {segment+=1}
            output.append(.init(x:date.timeIntervalSince(end),y:value,segment:segment));last=date
        }
        return output
    }
}
