import SwiftUI
import ThermalCore

/// Dashboard rows expand to fit the readings actually available on this Mac.
struct LiveDashboard:View {
    let model:AppModel
    @ObservedObject private var monitor:DeviceMonitor
    @ObservedObject private var readings:LiveReadings
    @ObservedObject private var processes:ProcessObserver
    @ObservedObject private var diagnosis:DiagnosisStore
    @ObservedObject private var electricity:ElectricityHistoryStore
    @ObservedObject private var history:MetricHistoryStore

    init(model:AppModel) {
        self.model=model;monitor=model.device;readings=model.readings;processes=model.processes
        diagnosis=model.diagnostics;electricity=model.electricity;history=model.metricHistory
    }
    private var sample:DeviceMetrics {monitor.sample}
    var body:some View {
        GeometryReader {geometry in
            let compact=geometry.size.height<780
            let gap:CGFloat=compact ? 10:14
            ScrollView(showsIndicators:false) {
                VStack(alignment:.leading,spacing:gap) {
                    header
                    TokenOverviewCard(model:model)
                    let primary=primaryReadings
                    if !primary.isEmpty {
                        HStack(spacing:gap) {
                            ForEach(primary) {item in
                                Button(action:item.action) {
                                    DashboardValue(item:item,large:true,compact:compact)
                                        .padding(.horizontal,16).padding(.vertical,compact ? 12:16)
                                        .frame(minWidth:0,maxWidth:.infinity)
                                        .contentShape(RoundedRectangle(cornerRadius:14))
                                }.buttonStyle(OverviewButtonStyle(panel:true))
                            }
                        }
                    }
                    let secondary=thermalReadings,transfer=transferReadings
                    let available=geometry.size.height-(compact ? 529:585)
                    let height=max(compact ? 162:180,min(available,340))
                    HStack(spacing:gap) {
                        if readings.value(.cpuUsage) != nil || !sample.cores.isEmpty {
                            processor(height)
                        }
                        if !processes.usage.isEmpty {
                            ranking(height,narrow:geometry.size.width<1080)
                        }
                    }
                    band(secondary,compact:compact)
                    band(transfer,compact:compact)
                }.padding(.horizontal,24).padding(.vertical,compact ? 12:16)
            }.environment(\.consoleLayout,ConsoleLayout(size:geometry.size))
        }.appBackground {MonitorCanvas()}.foregroundColor(Palette.primaryText)
            .font(AppTypography.body).preferredColorScheme(model.colorScheme)
            .environment(\.locale,Locale(identifier:AppLocalization.shared.resolvedLanguage))
            .frame(minWidth:900,minHeight:700)
    }
    private var header:some View {
        HStack(spacing:11) {
            AppGlyph(ConsolePage.metrics.symbol,tint:Palette.accent,size:26)
            Text("ShowMac").font(.system(size:20,weight:.semibold))
            if !sample.chip.isEmpty {Text(sample.chip).foregroundColor(Palette.secondaryText)}
            Spacer()
            if diagnosis.report.state == .attention || diagnosis.report.state == .observing {
                Button {model.navigation.go(.findings)} label:{
                    Label(L(diagnosis.report.state.title),systemImage:"exclamationmark.circle").foregroundColor(Palette.warmReading)
                }.buttonStyle(OverviewButtonStyle())
            }
            if let date=readings.snapshot?.date {
                Text(MetricPlotView.clock(date)).font(AppTypography.number(14)).foregroundColor(Palette.secondaryText)
            }
            Button {model.navigation.dashboard=false} label:{
                Label(L("退出大屏"),systemImage:AppSymbols.resolve("arrow.down.right.and.arrow.up.left"))
            }.buttonStyle(AppChoiceButtonStyle()).keyboardShortcut(.cancelAction)
        }
    }
    private func processor(_ height:CGFloat)->some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                ToolSection(title:"核心负载",symbol:"cpu",tint:MonitorAppearance.color(.cpuUsage))
                Spacer()
                if let value=readings.value(.cpuUsage) {
                    Text(String(format:"%.1f%%",value)).font(AppTypography.number(16,weight:.semibold))
                        .foregroundColor(MetricWarningBands.current(value,points:history.menuCPU,at:history.end,
                                                   kind:.cpuUsage,enabled:model.menuCPUWarnings).readingColor(normal:MonitorAppearance.color(.cpuUsage)))
                }
            }
            if !sample.cores.isEmpty {
                let rows=max(1,ceil(CGFloat(sample.cores.count)/12))
                DeviceCores(values:sample.cores,height:max(16,(height-62)/rows-32))
            } else {
                DevicePlot(points:history.menuCPU.map{($0.date,$0.value)},end:history.end,seconds:120,color:MonitorAppearance.color(.cpuUsage),ceiling:100)
            }
            if sample.load.count==3 {
                HStack(spacing:7) {
                    Text(L("平均负载")).foregroundColor(Palette.secondaryText)
                    Spacer(minLength:1)
                    ForEach(0..<3,id:\.self) {i in
                        Text(String(format:L("%d 分钟"),[1,5,15][i])).foregroundColor(Palette.secondaryText)
                        Text(String(format:"%.2f",sample.load[i])).font(AppTypography.number(12))
                    }
                }.font(AppTypography.caption).lineLimit(1).minimumScaleFactor(0.82)
            }
        }.frame(maxWidth:.infinity,minHeight:height,alignment:.center).subtlePanel(padding:16)
    }
    private func ranking(_ height:CGFloat,narrow:Bool)->some View {
        let groups=processes.usage.sorted{$0.cpu>$1.cpu}.prefix(5)
        return VStack(alignment:.leading,spacing:9) {
            HStack {
                Button {processes.sort = .cpu;model.navigation.go(.processes)} label:{
                    HStack(spacing:6) {ToolSection(title:"应用 CPU 占用",symbol:"list.bullet.rectangle");OverviewChevron()}
                }.buttonStyle(OverviewButtonStyle())
                Spacer()
                Text("CPU").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                Text(L("内存")).font(AppTypography.caption).foregroundColor(Palette.secondaryText).frame(width:82,alignment:.trailing)
            }
            ForEach(groups){group in
                Button {
                    model.navigation.dashboard=false
                    model.navigation.applicationID=group.id
                } label:{
                    HStack(spacing:9) {
                        Text(group.name).lineLimit(1).minimumScaleFactor(0.85).truncationMode(.middle)
                            .frame(maxWidth:.infinity,alignment:.leading)
                        LevelTrack(fraction:group.cpu/max(1,groups.first?.cpu ?? 1),color:MonitorAppearance.color(.cpuUsage))
                            .frame(width:narrow ? 44:76)
                        Text(String(format:"%.1f%%",group.cpu)).font(AppTypography.number(13))
                            .frame(width:65,alignment:.trailing)
                        Text(ByteCountFormatter.string(fromByteCount:Int64(clamping:group.memory),countStyle:.memory))
                            .font(AppTypography.number(13)).frame(width:82,alignment:.trailing)
                    }.lineLimit(1).frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                }.buttonStyle(OverviewButtonStyle()).help(group.name)
            }
        }.frame(maxWidth:.infinity).frame(height:height).subtlePanel(padding:16)
    }
    @ViewBuilder private func band(_ items:[Reading],compact:Bool)->some View {
        if !items.isEmpty {
            HStack(spacing:14) {
                ForEach(items) {item in
                    if item.id != items.first?.id {Divider().frame(height:40).opacity(0.55)}
                    Button(action:item.action) {
                        DashboardValue(item:item,large:false,compact:compact)
                    }.buttonStyle(OverviewButtonStyle())
                }
            }.padding(.horizontal,16).padding(.vertical,compact ? 11:15).modifier(NeutralPanelSurface())
        }
    }
    private var primaryReadings:[Reading] {
        let source:ElectricitySource=electricity.watts[.system] != nil ? .system:electricity.source
        var items=[Reading]()
        if let watts=electricity.watts[source] {
            let end=electricity.sampledAt ?? history.end
            let points=electricity.powerHistory.recentRecords(source:source,in:DateInterval(start:end.addingTimeInterval(-120),end:end))
            items.append(Reading(title:source.title,symbol:"bolt.fill",value:String(format:"%.1f",watts),
                                 unit:"W",points:points,end:end,accent:MonitorAppearance.energy){model.navigation.page = .electricity})
        }
        items += [MetricKind.cpuUsage,.memory].compactMap{metric($0)}
        if let gpu=sample.gpu {
            items.append(Reading(title:"GPU 使用率",symbol:MonitorAppearance.graphicsSymbol,
                                 value:String(format:"%.0f",gpu),unit:"%",points:devicePoints(monitor.history,\.gpu),end:sample.date) {
                monitor.tab = .overview;model.navigation.dashboard=false
            })
        }
        return items
    }
    private var thermalReadings:[Reading] {
        [MetricKind.cpuTemperature,.gpuTemperature,.fan,.battery].compactMap{metric($0)}
    }
    private var transferReadings:[Reading] {
        var items=[Reading]()
        if let speed=sample.read {items.append(disk("磁盘读取",speed,\.read))}
        if let speed=sample.write {items.append(disk("磁盘写入",speed,\.write))}
        return items+[MetricKind.download,.upload].compactMap{metric($0)}
    }
    private func disk(_ title:String,_ speed:Double,_ key:KeyPath<DeviceMetrics,Double?>)->Reading {
        let rate=NetworkRateFormat(speed)
        return Reading(title:title,symbol:"internaldrive",value:rate.value,unit:rate.unit,
                       points:devicePoints(monitor.history,key),end:sample.date,rate:true) {
            monitor.tab = .storage;model.navigation.dashboard=false
        }
    }
    private func metric(_ kind:MetricKind)->Reading? {
        guard let value=readings.value(kind) else{return nil}
        let rate=NetworkRateFormat(value)
        let points=history.points(kind,minutes:2)
        return Reading(title:kind.title,symbol:MonitorAppearance.symbol(kind),
                       value:kind.isNetwork ? rate.value:String(format:"%.0f",value),
                       unit:kind.isNetwork ? rate.unit:kind.unit.trimmingCharacters(in:.whitespaces),
                       points:points,end:history.end,kind:kind,rate:kind.isNetwork,
                       level:MetricWarningBands.current(value,points:points,at:history.end,kind:kind,enabled:model.menuCPUWarnings)) {
            model.navigation.showMetric(kind)
        }
    }
}

private struct Reading:Identifiable {
    var id:String {title}
    let title:String
    let symbol:String
    let value:String
    let unit:String
    let points:[MetricPoint]
    let end:Date
    var kind:MetricKind?=nil
    var accent:Color=Palette.graphite
    var color:Color {kind.map(MonitorAppearance.color) ?? accent}
    var rate=false
    var level=CPULoadLevel.normal
    let action:()->Void
}

private struct DashboardValue:View {
    let item:Reading
    let large:Bool
    let compact:Bool
    @AppStorage("menuCPUWarnings") private var warnings=true
    var body:some View {
        HStack(alignment:.bottom,spacing:9) {
            VStack(alignment:.leading,spacing:6) {
                HStack(spacing:7) {
                    AppGlyph(item.symbol,tint:item.color,size:22)
                    Text(L(item.title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }.lineLimit(1).minimumScaleFactor(0.8)
                MetricValue(value:item.value,unit:item.unit,size:large ? (compact ? 27:31):21,
                            unitSize:large ? 16:12,weight:.semibold,
                            foreground:item.level.readingColor())
            }.layoutPriority(1)
            if item.points.count>1 {
                let runs=MetricWarningBands.runs(item.points,kind:item.kind,enabled:warnings,budget:56)
                let range=MetricPlot.scale(item.points.compactMap(\.value),automatic:!item.rate,upper:item.kind?.fixedUpper ?? 1)
                let end=item.end.timeIntervalSince1970
                MetricPlotView(series:MetricPlotView.metricSeries(runs,normal:item.color,filled:true),
                               xRange:(end-120)...end,yRange:range)
                    .frame(minWidth:32,maxWidth:.infinity).frame(height:large ? 45:34).accessibilityHidden(true)
            }
        }.frame(minWidth:0,maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            .accessibilityElement(children:.combine)
    }
}
