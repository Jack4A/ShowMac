import AppKit
import SwiftUI
import ThermalCore
import CSMC

struct ObservedProcess:Identifiable {
    let reading:ProcessReading
    let name:String
    let application:NSRunningApplication?
    let canQuit:Bool
    var id:Int32 {reading.pid}
    var groupID:String {
        if let application,application.activationPolicy == .regular {return "app:\(application.processIdentifier):\(application.launchDate?.timeIntervalSince1970 ?? 0)"}
        return "process:\(reading.pid):\(reading.started)"
    }
}
enum ProcessSort:String,CaseIterable,Identifiable {case cpu,memory,disk
    var id:String {rawValue}
    var title:String {switch self {case .cpu:return "CPU";case .memory:return L("内存");case .disk:return L("磁盘活动")}}
}
struct ApplicationUsage:Identifiable {
    let id:String
    let name:String
    let count:Int
    let cpu:Double
    let average:Double?
    let memory:UInt64
    let protected:Bool
}

@MainActor final class ProcessObserver:ObservableObject {
    private var visualUpdatesEnabled=true
    private var sortedRows:[ObservedProcess]?
    private var cachedUsage:[ApplicationUsage]?
    private(set) var unavailable=0
    private(set) var activity:[SustainedActivity]=[]
    private(set) var observedSeconds:Double=0
    private var activityWindow=CPUActivityWindow()
    @Published var sort:ProcessSort = .cpu {didSet{sortedRows=nil}}
    // The native sampler already supplies CPU order. Only sort by other
    // columns when a view actually asks for them.
    var rows:[ObservedProcess] {
        if sort == .cpu {return allRows}
        if let sortedRows {return sortedRows}
        let result=allRows.sorted {a,b in
            if sort == .memory {return a.reading.memory>b.reading.memory}
            return (a.reading.diskRate ?? -1)>(b.reading.diskRate ?? -1)
        }
        sortedRows=result
        return result
    }
    private(set) var allRows:[ObservedProcess]=[]
    private(set) var diagnosticActivity:[DiagnosticSource]=[]
    private(set) var sampledAt:Date?
    @Published var actionMessage=""
    private(set) var protectedPIDs=Set<Int32>()
    private let sampler=NativeProcessSampler()
    private let queue=DispatchQueue(label:"local.thermalscope.processes",qos:.utility)
    private var timer:DispatchSourceTimer?
    init(startSampling:Bool=true) {
        guard startSampling else{return}
        let timer=DispatchSource.makeTimerSource(queue:queue)
        timer.schedule(deadline:.now(),repeating:5,leeway:.seconds(1))
        let sampler=self.sampler
        timer.setEventHandler { [weak self] in
            let now=ProcessInfo.processInfo.systemUptime,date=Date()
            let values=sampler.sample(now:now),skipped=sampler.inaccessible
            DispatchQueue.main.async {self?.receive(values,skipped:skipped,now:now,date:date)}
        }
        self.timer=timer;timer.resume()
    }
    func setVisualUpdatesEnabled(_ enabled:Bool) {
        guard enabled != visualUpdatesEnabled else{return}
        visualUpdatesEnabled=enabled
        if enabled {objectWillChange.send()}
    }
    func receive(_ values:[ProcessReading],skipped:Int,now:Double,date:Date) {
        if visualUpdatesEnabled {objectWillChange.send()}
        sortedRows=nil;cachedUsage=nil;unavailable=skipped
        let protected=["com.apple.finder","com.apple.dock","com.apple.loginwindow","com.apple.systemuiserver","com.apple.WindowManager"]
        protectedPIDs=ProcessTaskGuard.protectedPIDs(values)
        let parents=Dictionary(uniqueKeysWithValues:values.map{($0.pid,$0.parentPID)})
        let applications=Dictionary(uniqueKeysWithValues:NSWorkspace.shared.runningApplications.map{($0.processIdentifier,$0)})
        let observed=values.map { row in
            let direct=applications[row.pid]
            var target=direct,ancestor=row.pid,visited=Set<Int32>()
            for _ in 0..<10 {
                guard visited.insert(ancestor).inserted else {break}
                if let app=applications[ancestor],app.activationPolicy == .regular {target=app;break}
                guard let parent=parents[ancestor],parent>1 else {break};ancestor=parent
            }
            let eligible = !protectedPIDs.contains(target?.processIdentifier ?? row.pid) && row.uid==getuid() && target?.processIdentifier != getpid() && target?.activationPolicy == .regular && !protected.contains(target?.bundleIdentifier ?? "")
            return ObservedProcess(reading:row,name:direct?.localizedName ?? row.name,application:target,canQuit:eligible)
        }
        allRows=observed;sampledAt=values.isEmpty ? nil:date
        // All readable processes participate, including children outside the top 12.
        // Group an application's helpers with its owner before integrating activity.
        let sources=observed.map { row -> ActivitySource in
            if let app=row.application,app.activationPolicy == .regular {
                return ActivitySource(id:row.groupID,name:app.localizedName ?? row.name,cpu:row.reading.cpu,diskRate:row.reading.diskRate)
            }
            return ActivitySource(id:row.groupID,name:row.name,cpu:row.reading.cpu,diskRate:row.reading.diskRate)
        }
        activityWindow.record(sources,at:now)
        activity=Array(activityWindow.rows.prefix(4));observedSeconds=activityWindow.seconds
        let candidates=Array(activityWindow.rows.prefix(4))+Array(activityWindow.rows.sorted{($0.averageDiskRate ?? 0)>($1.averageDiskRate ?? 0)}.prefix(2))
        var seen=Set<String>()
        diagnosticActivity=candidates.filter{seen.insert($0.id).inserted}.map{DiagnosticSource(id:$0.id,name:$0.name,averageCPU:$0.averageCPU,currentCPU:$0.currentCPU,averageDiskRate:$0.averageDiskRate,currentDiskRate:$0.currentDiskRate,diskSeconds:$0.diskSeconds)}
    }
    var usage:[ApplicationUsage] {
        if let cachedUsage {return cachedUsage}
        let averages=Dictionary(uniqueKeysWithValues:activityWindow.rows.map{($0.id,$0.averageCPU)})
        let groups:[ApplicationUsage]=Dictionary(grouping:allRows,by: { $0.groupID }).compactMap {id,group in
            guard let row=group.first else{return nil}
            let app=row.application
            return ApplicationUsage(id:id,name:app?.localizedName ?? row.name,count:group.count,
                cpu:group.reduce(0){$0+$1.reading.cpu},average:averages[id],
                memory:group.reduce(0){$0+$1.reading.memory},
                protected:protectedPIDs.contains(app?.processIdentifier ?? row.id))
        }
        cachedUsage=groups
        return groups
    }
    func setPreviewUsage(_ groups:[ApplicationUsage]) {
        guard CommandLine.arguments.contains("--ui-check") else{return}
        objectWillChange.send();cachedUsage=groups;sortedRows=nil;observedSeconds=60
        allRows=groups.enumerated().map {i,group in
            let sample=ProcessReading(pid:Int32(1200+i),parentPID:1,uid:501,started:1,name:group.name,
                                      cpu:group.cpu,memory:group.memory,diskReadRate:group.cpu*180_000,diskWriteRate:group.cpu*21_000)
            return ObservedProcess(reading:sample,name:group.name,application:nil,canQuit:false)
        }.sorted{$0.reading.cpu>$1.reading.cpu}
    }
    func isProtected(_ row:ObservedProcess)->Bool {
        protectedPIDs.contains(row.application?.processIdentifier ?? row.id)
    }
    func quit(_ row:ObservedProcess) {
        guard row.canQuit,ts_process_identity(row.reading.pid,getuid(),row.reading.started)==1,
              let app=row.application,!app.isTerminated else {actionMessage="进程已变化，请刷新后重试。";return}
        let current=NativeProcessSampler().sample(includeNew:true)
        guard let owner=allRows.first(where:{$0.id==app.processIdentifier && $0.groupID==row.groupID}),
              owner.canQuit,current.contains(where:{$0.pid==owner.id && $0.started==owner.reading.started && $0.uid==getuid()}),
              !ProcessTaskGuard.protectedPIDs(current).contains(owner.id),
              ts_process_identity(owner.id,getuid(),owner.reading.started)==1,!app.isTerminated else {
            actionMessage="应用状态已变化或仍有任务运行，已取消退出。";return
        }
        actionMessage=app.terminate() ? "已请求应用正常退出；有未保存内容时请在应用中处理。":"该应用没有接受退出请求，请在活动监视器中检查。"
    }
    func openActivityMonitor() {
        if let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.ActivityMonitor") {NSWorkspace.shared.open(url)}
    }
    func shutdown(){timer?.cancel()}
}
struct ProcessObserverPanel:View {
    @ObservedObject var observer:ProcessObserver
    var onInspect:((String)->Void)?
    @State private var expanded=false
    @State private var query=""
    @State private var candidate:ObservedProcess?
    var filtered:[ObservedProcess] {
        let search=query.trimmingCharacters(in:.whitespacesAndNewlines)
        return search.isEmpty ? observer.rows:observer.rows.filter {
            $0.name.localizedStandardContains(search) || $0.reading.name.localizedStandardContains(search) || ($0.application?.localizedName?.localizedStandardContains(search) ?? false) || String($0.reading.pid).contains(search)
        }
    }
    var searching:Bool {!query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
    var visible:[ObservedProcess] {expanded || searching ? filtered:Array(filtered.prefix(5))}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                ToolSection(title:"进程详情",symbol:"waveform.path.ecg")
                Spacer()
                AppChoicePicker(title:L("进程排序"),selection:$observer.sort,
                                choices:ProcessSort.allCases.map{AppChoice($0,$0.title)})
                Button(L("活动监视器")) {observer.openActivityMonitor()}.buttonStyle(AppChoiceButtonStyle())
                if !searching,observer.rows.count>5 {Button(expanded ? L("仅显示前 5 项"):String(format:L("显示全部 %d 项"),observer.rows.count)) {expanded.toggle()}.buttonStyle(.borderless).font(.system(size:12))}
            }
            if !observer.rows.isEmpty || searching {
                HStack(spacing:12) {
                    NativeSearchField(title:L("搜索应用、进程或 PID"),text:$query,large:true).frame(height:30)
                    Text(String(format:L("显示 %d / %d 项可读进程"),visible.count,observer.rows.count))
                        .font(AppTypography.caption).foregroundColor(Palette.secondaryText).appMonospacedDigit().fixedSize()
                }
            }
            if observer.rows.isEmpty {
                HStack(spacing:10) {
                    ProgressView().appControlSize(.small)
                    Text(L("正在采样进程，约 5 秒后显示排行…")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }.frame(maxWidth:.infinity,minHeight:96)
            } else if visible.isEmpty {
                EmptyPanelContent(symbol:"magnifyingglass",title:"没有匹配的进程，可尝试应用名称或 PID。")
            } else {
                HStack(spacing:12) {
                    Text(L("应用 / 进程"));Spacer()
                    column(.cpu,"CPU",65)
                    column(.memory,"内存",80)
                    column(.disk,"磁盘读写",98)
                    Color.clear.frame(width:80,height:1)
                }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                LazyVStack(spacing:0) {
                    ForEach(visible) {row in
                        Divider().opacity(0.6)
                        process(row)
                    }
                }
                Text(L("每 5 秒更新；进程 CPU 以单个核心 100% 计，多线程应用可能超过 100%。")).font(.system(size:12)).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
            }
            if observer.unavailable>0 {Text(L("部分系统进程受 macOS 权限限制，不会当作零占用。")).font(.system(size:12)).foregroundColor(Palette.secondaryText)}
            if !observer.actionMessage.isEmpty {Text(L(observer.actionMessage)).font(.system(size:12)).foregroundColor(Palette.secondaryText)}
        }.subtlePanel(padding:18)
        .alert(isPresented:Binding(get:{candidate != nil},set:{if !$0{candidate=nil}})) {
            let row=candidate
            return Alert(title:Text(L("请求应用正常退出？")),message:Text(L("将退出所属应用：")+(row?.application?.localizedName ?? row?.name ?? "")+"\n"+L("有未保存内容时，应用可能要求你先保存。系统进程和其他用户的进程不会在这里结束。")),primaryButton:.destructive(Text(L("退出应用"))){if let row {observer.quit(row)};candidate=nil},secondaryButton:.cancel(Text(L("取消"))){candidate=nil})
        }
    }
    private func column(_ sort:ProcessSort,_ title:String,_ width:CGFloat)->some View {
        Button {observer.sort=sort} label:{
            HStack(spacing:4) {
                Text(L(title))
                if observer.sort==sort {Image(systemName:"chevron.down").font(.system(size:9,weight:.semibold))}
            }.foregroundColor(observer.sort==sort ? Palette.violet:Palette.secondaryText)
                .frame(width:width,alignment:.trailing).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(observer.sort==sort ? .isSelected:[])
    }
    private func process(_ row:ObservedProcess)->some View {
        HStack(spacing:12) {
            Button {onInspect?(row.groupID)} label:{
                HStack(spacing:10) {
                    if let icon=row.application?.icon {Image(nsImage:icon).resizable().frame(width:30,height:30)}
                    else {AppGlyph("app",size:30)}
                    VStack(alignment:.leading,spacing:3) {
                        Text(row.name).font(.system(size:13,weight:.medium)).lineLimit(2)
                            .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                        Text(verbatim:"PID \(row.reading.pid)"+(row.application.flatMap{$0.processIdentifier != row.reading.pid ? $0.localizedName:nil}.map{" · "+$0} ?? ""))
                            .font(.system(size:11)).appMonospacedDigit().foregroundColor(Palette.secondaryText)
                    }.lineLimit(1).truncationMode(.middle)
                    OverviewChevron()
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(OverviewButtonStyle(outset:5)).help(row.name+" · "+L("查看相关应用")).disabled(onInspect==nil)
            Text(String(format:"%.1f%%",row.reading.cpu)).foregroundColor(observer.sort == .cpu ? Palette.violet:Palette.primaryText)
                .frame(width:65,alignment:.trailing)
            Text(ByteCountFormatter.string(fromByteCount:Int64(clamping:row.reading.memory),countStyle:.memory))
                .foregroundColor(observer.sort == .memory ? Palette.violet:Palette.primaryText).frame(width:80,alignment:.trailing)
            Text(diskRateText(row.reading.diskRate)).foregroundColor(observer.sort == .disk ? Palette.violet:Palette.primaryText)
                .frame(width:98,alignment:.trailing)
            HStack {
                if row.canQuit {
                    Button(L("退出应用")) {candidate=row}.buttonStyle(AppChoiceButtonStyle())
                } else if observer.isProtected(row) {
                    Image(systemName:"lock").foregroundColor(Palette.secondaryText).help(L("任务运行中，已保护"))
                }
            }.frame(width:80,alignment:.trailing)
        }.font(AppTypography.number(12)).lineLimit(1).minimumScaleFactor(0.8).padding(.vertical,10)
    }
}
