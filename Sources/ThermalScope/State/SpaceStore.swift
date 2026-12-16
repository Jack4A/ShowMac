import AppKit
import ThermalCore

enum SpaceFilter:String,CaseIterable {
    case folders="当前目录",large="大文件",older="久未修改",duplicates="重复文件",similar="相似图片",tools="开发与 AI"
}

/// Reuse completed reports only when navigating within a scan. Reads never
/// renew the timestamp and cached reports never replace the pre-trash scan.
struct RecentSpaceReports {
    private var entries=[(report:StorageSurvey,date:Date)]()

    mutating func remember(_ report:StorageSurvey,at date:Date=Date()) {
        entries.removeAll{$0.report.root==report.root || date.timeIntervalSince($0.date)>=60}
        guard report.items.count<=5000 else{return}
        if entries.count==6 {entries.removeFirst()}
        entries.append((report,date))
    }
    func lookup(_ path:String,now:Date=Date())->(report:StorageSurvey,date:Date)? {
        entries.first{$0.report.root==path && (0..<60).contains(now.timeIntervalSince($0.date))}
    }
}

/// A confirmation refers to exactly the entries that were reviewed.
/// Individual actions never expand to include other checked rows.
struct SpaceReview:Identifiable {
    let id=UUID()
    let root:String
    let entries:[StorageEntry]
    let keep:[String:StorageEntry]
    let similar:Bool
    var bytes:Int64 {entries.reduce(0){$0+$1.bytes}}
    var folders:Int {entries.filter(\.directory).count}
}

@MainActor final class SpaceStore:ObservableObject {
    @Published private(set) var report:StorageSurvey?
    @Published private(set) var copies:[[StorageEntry]]?
    @Published private(set) var working=false
    @Published private(set) var moving=false
    private(set) var comparing=false
    @Published private(set) var progress=0
    private(set) var scanTitle=""
    @Published private(set) var completedScans=0
    @Published var filter=SpaceFilter.folders {didSet{if oldValue != filter {selection.removeAll();copies=nil;review=nil}}}
    @Published var selection=Set<String>()
    @Published var message:String?
    @Published var review:SpaceReview?
    private(set) var history=[String]()
    private var recent=RecentSpaceReports()
    @Published private(set) var snapshotDate:Date?
    private var task:Task<Void,Never>?
    private var generation=0
    var canGoBack:Bool {!history.isEmpty}

    var rows:[StorageEntry] {
        guard let report else{return []}
        switch filter {
        case .folders:return report.items
        case .large:return report.largest
        case .older:return report.older
        case .tools:return report.tools
        case .duplicates,.similar:return copies?.flatMap{$0} ?? []
        }
    }
    var chosen:[StorageEntry] {selection.isEmpty ? []:rows.filter{selection.contains($0.path) && canTrash($0)}}
    func canTrash(_ item:StorageEntry)->Bool {
        item.selectable && original(for:item)?.path != item.path
    }
    func original(for entry:StorageEntry)->StorageEntry? {
        copies?.first{$0.contains(where:{$0.path==entry.path})}?.first
    }
    func choose() {_=choose(initial:.folders)}
    func choose(initial:SpaceFilter)->Bool {
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.allowsMultipleSelection=false
        panel.prompt=L("扫描")
        guard panel.runModal() == .OK,let url=panel.url else{return false}
        scan(url,initial:initial);return true
    }
    func open(_ item:StorageEntry) {
        if item.browsable {scan(URL(fileURLWithPath:item.path),nested:true)}
        else {reveal(item)}
    }
    func reveal(_ item:StorageEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:item.path)])
    }
    func back() {
        guard let previous=history.last else{return}
        goBack(to:previous)
    }
    func goBack(to path:String) {
        guard history.contains(path),!working,!moving else{return}
        scan(URL(fileURLWithPath:path),returning:true)
    }
    func cancel() {
        generation+=1;task?.cancel();task=nil;working=false;progress=0;comparing=false
    }
    func reset() {
        recent=RecentSpaceReports();snapshotDate=nil
        cancel();history.removeAll();copies=nil;filter = .folders;message=nil;report=nil;selection=[];review=nil
    }
    func show(_ result:StorageSurvey) {
        cancel();snapshotDate=nil;copies=nil;filter = .folders;message=nil;report=result;selection=[];review=nil
    }
    func scan(_ url:URL,nested:Bool=false,refresh:Bool=false,notice:String?=nil,initial:SpaceFilter = .folders,returning:Bool=false) {
        guard !moving else{return}
        if refresh || notice != nil || !(nested || returning) {
            recent=RecentSpaceReports()
        } else if let hit=recent.lookup(url.path) {
            navigate(to:hit.report,nested:nested,returning:returning,refresh:false)
            snapshotDate=hit.date
            return
        }
        cancel();review=nil;scanTitle=(url.path as NSString).abbreviatingWithTildeInPath
        working=true;message=notice
        let id=generation
        task=Task.detached(priority:.userInitiated) { [weak self] in
            do {
                let result=try StorageScanner.scan(url,cancelled:{Task.isCancelled}) { count in
                    Task { @MainActor [weak self] in
                        if let self,self.generation==id,count>self.progress {self.progress=count}
                    }
                }
                await self?.finish(result,id:id,nested:nested,refresh:refresh,notice:notice,initial:initial,returning:returning)
            } catch {await self?.failed(id)}
        }
    }
    private func finish(_ result:StorageSurvey,id:Int,nested:Bool,refresh:Bool,notice:String?,initial:SpaceFilter,returning:Bool) {
        guard generation==id else{return}
        recent.remember(result)
        let previous=filter
        navigate(to:result,nested:nested,returning:returning,refresh:refresh)
        completedScans+=1;message=notice
        filter=refresh ? previous:initial
    }
    private func navigate(to result:StorageSurvey,nested:Bool,returning:Bool,refresh:Bool) {
        if returning,let index=history.lastIndex(of:result.root) {history.removeSubrange(index...)}
        else if nested,let report {history.append(report.root)}
        else if !refresh {history.removeAll()}
        show(result)
    }
    private func failed(_ id:Int) {
        guard generation==id else{return}
        cancel();message=[message,L("无法读取，请检查文件夹权限。")].compactMap{$0}.joined(separator:" · ")
    }
    func compare() {
        guard let report,!working else{return}
        let similar=filter == .similar
        cancel();comparing=true;working=true;message=nil
        let id=generation
        task=Task.detached(priority:.utility) { [weak self] in
            do {
                let result=try similar ? StorageScanner.similarImages(report.largest,cancelled:{Task.isCancelled})
                    : StorageScanner.duplicates(report.largest,cancelled:{Task.isCancelled})
                await self?.compared(result,id:id)
            } catch {await self?.failed(id)}
        }
    }
    private func compared(_ result:[[StorageEntry]],id:Int) {
        guard generation==id else{return}
        cancel();completedScans+=1;copies=result
    }
    func requestTrash(_ item:StorageEntry?=nil) {
        guard let report,!working,!moving,review==nil else{return}
        let entries:[StorageEntry]
        if let item {
            if item.path==report.root && filter == .folders {entries=[report.rootEntry]}
            else if let displayed=rows.first(where:{$0.path==item.path}) {entries=[displayed]}
            else {return}
        } else {entries=chosen}
        guard !entries.isEmpty,entries.allSatisfy(canTrash) else{return}
        var keep=[String:StorageEntry]()
        for file in entries {keep[file.path]=original(for:file)}
        review=SpaceReview(root:report.root,entries:entries,keep:keep,similar:filter == .similar)
    }
    func confirmTrash(_ pending:SpaceReview) {
        guard !CommandLine.arguments.contains("--ui-check"),pending.id==review?.id,
              report?.root==pending.root,!moving,!working else{return}
        recent=RecentSpaceReports();snapshotDate=nil
        review=nil;moving=true;message=nil
        Task.detached(priority:.utility) { [weak self] in
            var moved=0
            for item in pending.entries {
                do {try StorageScanner.trash(item,keeping:pending.keep[item.path]);moved+=1}
                catch {continue}
            }
            await self?.moved(moved,review:pending)
        }
    }
    private func moved(_ count:Int,review pending:SpaceReview) {
        let skipped=pending.entries.count-count
        let removedRoot=count>0 && pending.entries.first?.path==pending.root
        let notice=[count>0 ? String(format:L("已将 %d 项移入废纸篓"),count):nil,
                    skipped>0 ? String(format:L("%d 项已跳过，请重新检查内容或权限。"),skipped):nil]
            .compactMap{$0}.joined(separator:" · ")
        moving=false;selection=[];copies=nil;report=nil;message=notice
        if removedRoot {
            filter = .folders
            if let parent=history.last {scan(URL(fileURLWithPath:parent),notice:notice,returning:true)}
        } else {
            scan(URL(fileURLWithPath:pending.root),refresh:true,notice:notice)
        }
    }
}
