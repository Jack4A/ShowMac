import AppKit
import ThermalCore

enum CareScreen:Hashable {
    case home,module(CareModule),assistant,options
    var module:CareModule? {if case .module(let m)=self {return m};return nil}
    var title:String {
        switch self {
        case .home:return "系统维护"
        case .module(let m):return m.rawValue
        case .assistant:return "维护助手"
        case .options:return "检查选项"
        }
    }
}

struct CareReview:Identifiable {
    let id=UUID()
    let entries:[CareEntry]
    let uninstall:Bool
    fileprivate var valid:Bool {
        !entries.isEmpty && (!uninstall || entries.count==1) &&
            entries.allSatisfy{$0.selectable && ($0.kind == .app)==uninstall}
    }
}

struct CareFileOperations {
    let scan:@Sendable (Set<String>,Set<String>)->CareScanner
    let running:@Sendable ()->Set<String>
    let move:@Sendable (URL)throws->Void
}

@MainActor final class CareStore:ObservableObject {
    @Published var screen=CareScreen.home {didSet{review=nil;selection=[];filter=nil;query=""}}
    @Published private(set) var report=CareReport()
    @Published var selection=Set<String>() {didSet{if selection != oldValue {review=nil}}}
    @Published var query=""
    @Published var filter:CareKind?
    @Published var enabled:Set<CareModule>
    @Published private(set) var ignored:Set<String>
    @Published private(set) var review:CareReview?
    @Published private(set) var working:String?
    @Published private(set) var applying=false
    @Published private(set) var notice:String?
    @Published private(set) var amount=0
    private(set) var scanningModule:CareModule?
    @Published private(set) var completedScans=0
    @Published var scanArchives=true
    @Published var scanMail=true
    private var task:Task<Void,Never>?
    private var generation=0
    private let defaults:UserDefaults?
    private let files:CareFileOperations?
    private var preview:Bool {defaults==nil}
    init(fixture:CareFileOperations?=nil) {
        let defaults:UserDefaults?=CommandLine.arguments.contains("--ui-check") || fixture != nil ? nil:.standard
        self.defaults=defaults
        files=fixture ?? (defaults==nil ? nil:CareFileOperations(
            scan:{CareScanner(ignored:$0,running:$1)},running:{CareStore.running()},
            move:{try FileManager.default.trashItem(at:$0,resultingItemURL:nil)}))
        let saved=defaults?.stringArray(forKey:"care.modules")?.compactMap(CareModule.init(rawValue:)) ?? []
        enabled=Set(saved.isEmpty ? CareModule.allCases:saved)
        ignored=Set(defaults?.stringArray(forKey:"care.ignored") ?? [])
    }
    var busy:Bool {working != nil || applying}
    var chosen:[CareEntry] {
        let rows=candidates.filter{selection.contains($0.id)}
        return rows.count==selection.count ? rows:[]
    }
    var candidates:[CareEntry] {report.entries.filter{$0.selectable && $0.kind != .app}}
    var moduleRows:[CareEntry] {
        guard let module=screen.module else{return []}
        return report.rows(module)
    }
    var visible:[CareEntry] {
        moduleRows.filter{row in
            (filter==nil || row.kind==filter) && (query.isEmpty || row.title.localizedStandardContains(query) ||
                row.detail.localizedStandardContains(query) || row.identifier?.localizedStandardContains(query)==true)
        }
    }
    func open(_ module:CareModule) {
        screen = .module(module)
        if !report.finished.contains(module) && !busy {scan([module])}
    }
    func configure(_ module:CareModule,_ on:Bool) {
        if on {enabled.insert(module)} else if enabled.count>1 {enabled.remove(module)}
        defaults?.set(enabled.map(\.rawValue),forKey:"care.modules")
    }
    func ignore(_ url:URL) {
        guard !busy else{return}
        review=nil
        ignored.insert(url.path)
        defaults?.set(Array(ignored),forKey:"care.ignored")
        let invalidateOwners=engines.values.contains{$0.affectsApplicationInventory(url)}
        report.entries.removeAll {entry in
            if invalidateOwners && (entry.kind == .leftover || (entry.kind == .cache && CareScanner.validID(entry.title))) {return true}
            guard let path=entry.url?.path else{return false}
            return path==url.path || path.hasPrefix(url.path+"/") || url.path.hasPrefix(path+"/")
        }
        selection.formIntersection(report.entries.map(\.id))
    }
    func restore(_ path:String) {
        guard !busy else{return}
        review=nil
        ignored.remove(path)
        defaults?.set(Array(ignored),forKey:"care.ignored")
    }
    func addExclusion() {
        let panel=NSOpenPanel();panel.canChooseFiles=true;panel.canChooseDirectories=true;panel.allowsMultipleSelection=true
        if panel.runModal() == .OK {for url in panel.urls {ignore(url.resolvingSymlinksInPath())}}
    }
    private nonisolated static func running()->Set<String> {
        var result=Set<String>()
        for app in NSWorkspace.shared.runningApplications {
            if let id=app.bundleIdentifier {result.insert(id)}
            if let path=app.bundleURL?.path {result.insert(path)}
            if let path=app.executableURL?.path {result.insert(path)}
        }
        return result
    }
    func cancel() {
        generation+=1;task?.cancel();task=nil;scanningModule=nil;working=nil;amount=0
    }
    func scanEnabled() {scan(enabled,replaceAll:true)}
    func scan(_ requested:Set<CareModule>,notice:String?=nil,replaceAll:Bool=false) {
        guard !applying,!requested.isEmpty,let files else{return}
        // Cache and leftover rows depend on the same app inventory. Refresh
        // both if already displayed, without enabling an unrequested module.
        let related:Set<CareModule>=[.cleanup,.applications]
        var modules=requested
        if !replaceAll,!requested.isDisjoint(with:related) {modules.formUnion(report.finished.intersection(related))}
        let scope=modules
        cancel();selection=[];review=nil;filter=nil;query="";self.notice=notice
        let id=generation
        let engine=files.scan(ignored,files.running())
        working=L("正在检查")
        task=Task.detached(priority:.utility) { [weak self] in
            do {
                let result=try engine.scan(modules:scope,cancel:{Task.isCancelled},progress:{module,count in
                    Task { @MainActor [weak self] in self?.progress(module,count,id:id) }
                })
                await self?.finish(result,engine:engine,id:id,replaceAll:replaceAll)
            } catch {await self?.complete(id,message:"检查未完成")}
        }
    }
    private func progress(_ m:CareModule,_ count:Int,id:Int) {
        guard generation==id else{return}
        scanningModule=m
        if working != L(m.rawValue) {working=L(m.rawValue)}
        if amount != count {amount=count}
    }
    private func finish(_ value:CareReport,engine:CareScanner,id:Int,replaceAll:Bool) {
        guard id==generation else{return}
        cancel()
        completedScans+=1
        // Each scan carries its own fingerprint seed. Retain it for untouched modules too.
        for module in value.finished {engines[module]=engine}
        if replaceAll {report=value;engines=engines.filter{value.finished.contains($0.key)}}
        else {
            report.entries.removeAll{value.finished.contains($0.kind.module)}
            report.entries+=value.entries
            report.date=value.date
            report.finished.formUnion(value.finished)
            report.inaccessible.subtract(value.finished)
            report.inaccessible.formUnion(value.inaccessible.intersection(value.finished))
        }
    }
    private var engines=[CareModule:CareScanner]()
    func toggle(_ entry:CareEntry) {
        guard !preview,!busy,let engine=engines[.startup] else{return}
        applying=true
        Task.detached(priority:.utility){[weak self] in
            do {try engine.toggle(entry);await self?.rescan([.startup],message:L("已更新下次登录时的启动方式"))}
            catch {await self?.rescan([.startup],message:L("未能更改，请在系统设置中检查。"))}
        }
    }
    func requestCleanup() {
        guard !busy,review==nil else{return}
        let pending=CareReview(entries:chosen,uninstall:false)
        guard pending.valid else{return}
        review=pending
    }
    func requestUninstall(_ entry:CareEntry) {
        guard screen == .module(.applications),!busy,review==nil,selection.isEmpty,
              let current=visible.first(where:{$0.id==entry.id}) else{return}
        let pending=CareReview(entries:[current],uninstall:true)
        guard pending.valid else{return}
        review=pending
    }
    func dismissReview(){review=nil}
    func move(_ pending:CareReview) {
        guard let files,!busy,review?.id==pending.id,pending.valid else{return}
        let entries=pending.entries
        let expected=pending.uninstall ? selection.isEmpty && screen == .module(.applications)
            : selection==Set(entries.map(\.id))
        let valid=expected && entries.allSatisfy {item in
            guard let path=item.url?.path else{return false}
            return !ignored.contains{path==$0 || path.hasPrefix($0+"/") || $0.hasPrefix(path+"/")}
        }
        guard valid else{selection=[];review=nil;notice=L("请重新检查");return}
        let engines=engines
        applying=true;review=nil
        Task.detached(priority:.utility) { [weak self] in
            var moved=0
            for row in entries {
                guard let engine=engines[row.kind.module] else{continue}
                do {
                    try engine.moveToTrash(row,running:files.running(),move:files.move)
                    moved+=1
                } catch {continue}
            }
            let message=L("已移入废纸篓")+" \(moved)"+(moved==entries.count ? "":" · "+L("已跳过")+" \(entries.count-moved)")
            await self?.rescan(Set(entries.map{$0.kind.module}),message:message)
        }
    }
    private func rescan(_ modules:Set<CareModule>,message:String) {
        applying=false;selection=[]
        report.entries.removeAll{modules.contains($0.kind.module)}
        report.finished.subtract(modules)
        scan(modules,notice:message)
    }
    private func complete(_ id:Int,message:String,entries:[CareEntry]=[],replace:CareKind?=nil) {
        guard generation==id else{return}
        cancel();notice=L(message)
        if let replace {report.entries.removeAll{$0.kind==replace}}
        report.entries+=entries
        filter=entries.isEmpty ? nil:replace;query=""
    }
    func verifyApplications() {
        guard !busy,!preview else{return}
        cancel();working=L("应用签名");notice=nil
        let id=generation,ignored=ignored
        task=Task.detached(priority:.utility){[weak self] in
            var issues=[CareEntry](),checked=0
            for dir in ["/Applications",FileManager.default.homeDirectoryForCurrentUser.path+"/Applications"] {
                let contents=(try? FileManager.default.contentsOfDirectory(at:URL(fileURLWithPath:dir),includingPropertiesForKeys:nil,options:.skipsHiddenFiles)) ?? []
                for app in contents where app.pathExtension=="app" && app.resolvingSymlinksInPath().path==app.path {
                    if Task.isCancelled {return}
                    guard !ignored.contains(where:{app.path==$0 || app.path.hasPrefix($0+"/")}) else{continue}
                    let result=try? ProcessRunner.run("/usr/bin/codesign",["--verify","--strict",app.path],timeout:15,cancel:{Task.isCancelled})
                    checked+=1
                    if result?.status != 0 {
                        issues.append(CareEntry(.signature,app.lastPathComponent,detail:result==nil ? "未能验证":"签名待复核",url:app,attention:true))
                    }
                    await self?.progress(.protection,checked,id:id)
                }
            }
            await self?.complete(id,message:String(format:L("检查了 %d 个应用签名，%d 个待复核。"),checked,issues.count),entries:issues,replace:.signature)
        }
    }
    var clam:String? {["/opt/homebrew/bin/clamscan","/usr/local/bin/clamscan","/usr/local/clamav/bin/clamscan"].first{FileManager.default.isExecutableFile(atPath:$0)}}
    func checkFolder() {
        guard !preview,!busy,let tool=clam else{return}
        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=true
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let target=url.resolvingSymlinksInPath().path
        guard !ignored.contains(where:{target==$0 || target.hasPrefix($0+"/")}) else{notice=L("此路径已忽略");return}
        cancel();working="ClamAV";notice=nil
        let id=generation
        let exclusions=ignored.map{"--exclude-dir=^"+NSRegularExpression.escapedPattern(for:$0)+"(/|$)"}+ignored.map{"--exclude=^"+NSRegularExpression.escapedPattern(for:$0)+"$"}
        let args=["--recursive","--stdout","--infected","--no-summary","--follow-dir-symlinks=0","--follow-file-symlinks=0",
                  "--scan-archive="+(scanArchives ? "yes":"no"),"--scan-mail="+(scanMail ? "yes":"no")]+exclusions+["--",url.path]
        task=Task.detached(priority:.utility){[weak self] in
            guard let result=try? ProcessRunner.run(tool,args,timeout:1800,maxBytes:2_000_000,cancel:{Task.isCancelled}),result.status<=1 else {
                await self?.complete(id,message:"ClamAV 未完成扫描，请检查病毒库。");return
            }
            let hits=result.output.split(separator:"\n").filter{$0.hasSuffix(" FOUND")}.map{CareEntry(.threat,String($0),attention:true)}
            await self?.complete(id,message:result.status==0 ? "ClamAV 在所选范围内未报告威胁。":"ClamAV 报告了可疑文件，请复核。",entries:hits,replace:.threat)
        }
    }
    func checkUpdate(_ entry:CareEntry) {
        guard let identifier=entry.identifier,CareScanner.validID(identifier),!busy,!preview else{return}
        cancel();working=L("检查更新");notice=nil
        let id=generation
        let region=Locale.current.regionCode ?? "US"
        var parts=URLComponents(string:"https://itunes.apple.com/lookup")!
        parts.queryItems=[URLQueryItem(name:"bundleId",value:identifier),URLQueryItem(name:"country",value:region),URLQueryItem(name:"entity",value:"macSoftware")]
        guard let url=parts.url else{cancel();return}
        task=Task { [weak self] in
            var request=URLRequest(url:url);request.timeoutInterval=12
            let response:Data?=await withCheckedContinuation{continuation in
                URLSession.shared.dataTask(with:request){data,_,_ in continuation.resume(returning:data)}.resume()
            }
            guard let response,let document=try? JSONSerialization.jsonObject(with:response) as? [String:Any],
                  let values=document["results"] as? [[String:Any]],let app=values.first(where:{$0["bundleId"] as? String==identifier}),
                  let version=app["version"] as? String,let appID=app["trackId"] as? Int,appID>0,!entry.detail.isEmpty else {
                self?.complete(id,message:"未能从 App Store 确认版本。");return
            }
            guard self?.generation==id else{return}
            self?.report.entries.removeAll{$0.kind == .update && $0.identifier==identifier}
            if version.compare(entry.detail,options:.numeric) == .orderedDescending {
                let item=CareEntry(.update,entry.title,detail:entry.detail+" → "+version,url:URL(string:"https://apps.apple.com/app/id\(appID)"),identifier:identifier,attention:true)
                self?.complete(id,message:"发现新版本",entries:[item])
                self?.filter = .update
            } else {self?.complete(id,message:"已是商店最新版本")}
        }
    }
    func previewReport(_ fixture:CareReport) {
        guard preview else{return}
        report=fixture
    }
}
