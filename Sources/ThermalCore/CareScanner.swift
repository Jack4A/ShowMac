import Foundation
import Darwin

public enum CareModule:String,CaseIterable,Identifiable {
    case cleanup="垃圾清理",protection="安全检查",startup="启动与后台",applications="应用管理",clutter="文件整理"
    public var id:String {rawValue}
}

public enum CareKind:String,CaseIterable {
    case cache="用户缓存",log="用户日志",build="Xcode 构建缓存",mail="邮件附件",trash="废纸篓",preference="异常偏好设置",versions="文稿版本"
    case security="系统防护",signature="应用签名",threat="扫描提示"
    case login="登录项",agent="启动代理",daemon="后台服务"
    case app="已装应用",leftover="疑似残留",update="可用更新"
    case installer="安装包",archive="压缩包",screenshot="屏幕截图",stale="久未修改",large="大文件"
    public var module:CareModule {
        switch self {
        case .cache,.log,.build,.mail,.trash,.preference,.versions:return .cleanup
        case .security,.signature,.threat:return .protection
        case .login,.agent,.daemon:return .startup
        case .app,.leftover,.update:return .applications
        default:return .clutter
        }
    }
}

public struct CareEntry:Identifiable {
    public var id:String {kind.rawValue+"|"+(url?.path ?? title)}
    public let kind:CareKind
    public let title:String
    public let detail:String
    public let url:URL?
    public let bytes:Int64?
    public let identifier:String?
    public let attention:Bool
    public let disabled:Bool?
    public var selectable:Bool {stamp != nil}
    public var canToggle:Bool {disabled != nil}
    fileprivate var stamp:TreeStamp?
    fileprivate var launchIdentity:TreeStamp?
    public init(_ kind:CareKind,_ title:String,detail:String="",url:URL?=nil,bytes:Int64?=nil,identifier:String?=nil,attention:Bool=false,disabled:Bool?=nil) {
        self.kind=kind;self.title=title;self.detail=detail;self.url=url;self.bytes=bytes;self.identifier=identifier;self.attention=attention;self.disabled=disabled
    }
}

public struct CareReport {
    public var entries:[CareEntry]=[]
    public var finished=Set<CareModule>()
    public var inaccessible=Set<CareModule>()
    public var date=Date()
    public init(){}
    public func rows(_ module:CareModule)->[CareEntry] {entries.filter{$0.kind.module==module}}
}

private struct TreeStamp:Equatable {
    let dev:dev_t,ino:ino_t
    var bytes:Int64=0
    var newest:Int=0
    var fingerprint=0
    var complete=true
    var directory=false
    var owner:uid_t
}

/// Only the original scanner can attach a move capability. Re-read the tree at confirmation.
public struct CareScanner {
    private let home:URL
    private let libraries:[URL]
    private let applications:[URL]
    private let now:Int
    private let excluded:Set<String>
    private let running:Set<String>
    private let system:Bool
    private let hashSeed=Hasher()
    private let fm=FileManager.default
    public init(home:URL=FileManager.default.homeDirectoryForCurrentUser,system:Bool=true,ignored:Set<String>=[],running:Set<String>=[],date:Date=Date()) {
        let base=home.standardizedFileURL.resolvingSymlinksInPath()
        self.home=base;self.system=system;self.running=running;excluded=ignored;now=Int(date.timeIntervalSince1970)
        libraries=[base.appendingPathComponent("Library")]+(system ? [URL(fileURLWithPath:"/Library")]:[])
        applications=[base.appendingPathComponent("Applications")]+(system ? [URL(fileURLWithPath:"/Applications")]:[])
    }
    private func excludedPath(_ path:String)->Bool {
        excluded.contains(where:{path==$0 || path.hasPrefix($0+"/")})
    }
    private func stamp(_ url:URL,cancel:()->Bool)throws->TreeStamp? {
        let path=url.path
        guard !excludedPath(path),path==url.resolvingSymlinksInPath().path else{return nil}
        var st=stat()
        guard lstat(path,&st)==0,st.st_flags & UInt32(SF_DATALESS)==0 else{return nil}
        let folder=st.st_mode & S_IFMT == S_IFDIR
        guard folder || (st.st_mode & S_IFMT == S_IFREG && st.st_nlink==1),let raw=strdup(path) else{return nil}
        defer {free(raw)}
        var paths:[UnsafeMutablePointer<CChar>?]=[raw,nil]
        guard let stream=fts_open(&paths,FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR,nil) else{return nil}
        defer {fts_close(stream)}
        var result=TreeStamp(dev:st.st_dev,ino:st.st_ino,directory:folder,owner:st.st_uid)
        var digest=hashSeed
        while let e=fts_read(stream) {
            if cancel(){throw CancellationError()}
            let entry=e.pointee,kind=Int32(entry.fts_info)
            if kind==FTS_DP {continue}
            if kind==FTS_DNR || kind==FTS_ERR || kind==FTS_NS || kind==FTS_DC {result.complete=false;continue}
            let meta=entry.fts_statp.pointee
            if meta.st_flags & UInt32(SF_DATALESS) != 0 || meta.st_dev != st.st_dev || (!excluded.isEmpty && excludedPath(String(cString:entry.fts_path))) {
                if kind==FTS_D {fts_set(stream,e,FTS_SKIP)}
                result.complete=false;continue
            }
            if kind==FTS_F {result.bytes+=meta.st_blocks*512}
            if kind==FTS_D || kind==FTS_F {
                result.newest=max(result.newest,meta.st_mtimespec.tv_sec)
            }
            digest.combine(meta.st_ino);digest.combine(meta.st_size);digest.combine(meta.st_ctimespec.tv_sec);digest.combine(meta.st_ctimespec.tv_nsec)
        }
        result.fingerprint=digest.finalize()
        return result
    }
    private func plist(_ url:URL)->[String:Any]? {
        var s=stat()
        guard lstat(url.path,&s)==0,s.st_mode & S_IFMT==S_IFREG,s.st_size<=4_194_304,
              s.st_flags & UInt32(SF_DATALESS)==0,let data=try? Data(contentsOf:url) else{return nil}
        return (try? PropertyListSerialization.propertyList(from:data,format:nil)) as? [String:Any]
    }
    private func children(_ url:URL,_ module:CareModule,_ report:inout CareReport)->[URL] {
        guard !excludedPath(url.path),url.path==url.resolvingSymlinksInPath().path else{return []}
        do {return try fm.contentsOfDirectory(at:url,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles]).map{url.appendingPathComponent($0.lastPathComponent)}.filter{!excludedPath($0.path)}}
        catch let error as CocoaError where error.code == .fileReadNoSuchFile {return []}
        catch {report.inaccessible.insert(module);return []}
    }
    private func eligible(_ url:URL,kind:CareKind,identity:TreeStamp,id:String?,active:Set<String>)->Bool {
        guard identity.complete,identity.owner==getuid() || kind == .app else{return false}
        let name=url.lastPathComponent,base=url.deletingLastPathComponent().path
        guard !name.hasPrefix("."),!excludedPath(url.path),!active.contains(id ?? name),!active.contains(url.path) else{return false}
        let library=home.appendingPathComponent("Library").path
        switch kind {
        case .cache,.leftover,.log,.build:
            let expected=kind == .build ? "Developer/Xcode/DerivedData":(kind == .log ? "Logs":"Caches")
            guard base==library+"/"+expected,identity.newest<now-7*86400,
                  !name.lowercased().hasPrefix("com.apple."),!["CloudKit","MobileSync","Keychains"].contains(name) else{return false}
            return kind != .build || !active.contains("com.apple.dt.Xcode")
        case .app:
            guard let id,Self.validID(id),!id.lowercased().hasPrefix("com.apple."),id != "local.jack.ThermalScope",
                  applications.contains(where:{$0.path==base}),identity.directory,url.pathExtension=="app",
                  plist(url.appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String==id else{return false}
            return true
        case .archive,.installer,.screenshot,.large,.stale:
            return !identity.directory && ["Downloads","Desktop"].contains(where:{base==home.path+"/"+$0})
                && !["key","pem","db","jsonl","env","sqlite","p12","swift","rs","ts","go","py","js","sh","plist"].contains(url.pathExtension.lowercased())
                && ![".git","package.json","Cargo.toml","Package.swift","pyproject.toml","go.mod"].contains(where:{fm.fileExists(atPath:base+"/"+$0)})
        default:return false
        }
    }
    public static func validID(_ id:String)->Bool {
        id.range(of:"^[A-Za-z0-9][A-Za-z0-9_-]*(\\.[A-Za-z0-9_-]+)+$",options:.regularExpression) != nil && id.count<=240
    }
    public func scan(modules:Set<CareModule>,cancel:()->Bool={false},progress:(CareModule,Int)->Void={_,_ in})throws->CareReport {
        var report=CareReport(),known=Set<String>(),seen=Set<String>(),i=0
        func check(_ module:CareModule)throws {
            if cancel(){throw CancellationError()}
            i+=1
            if i%40==0 {progress(module,i)}
        }
        func add(_ item:CareEntry,_ proof:TreeStamp?=nil) {
            guard seen.insert(item.id).inserted else{return}
            var item=item
            if let proof,let url=item.url,eligible(url,kind:item.kind,identity:proof,id:item.identifier,active:running) {item.stamp=proof}
            report.entries.append(item)
        }
        if modules.contains(.applications) || modules.contains(.cleanup) {
            for dir in applications {
                for app in children(dir,.applications,&report) where app.pathExtension=="app" {
                    try check(.applications)
                    guard app.resolvingSymlinksInPath().path==app.path,let info=plist(app.appendingPathComponent("Contents/Info.plist")),
                          let id=info["CFBundleIdentifier"] as? String else{continue}
                    known.insert(id)
                    guard modules.contains(.applications) else{continue}
                    progress(.applications,i)
                    guard let size=try stamp(app,cancel:cancel) else{continue}
                    let version=(info["CFBundleShortVersionString"] as? String) ?? ""
                    add(CareEntry(.app,app.deletingPathExtension().lastPathComponent,detail:version,url:app,bytes:size.bytes,identifier:id),size)
                }
            }
        }
        for module in CareModule.allCases where modules.contains(module) {
            progress(module,i);try check(module)
            switch module {
            case .cleanup,.applications:
                let locations:[(String,CareKind)]=module == .cleanup
                    ? [("Library/Caches",.cache),("Library/Logs",.log),("Library/Developer/Xcode/DerivedData",.build),("Library/Containers/com.apple.mail/Data/Library/Mail Downloads",.mail),(".Trash",.trash)]
                    : (modules.contains(.cleanup) ? []:[("Library/Caches",.cache)])
                for (path,kind) in locations {
                    let root=home.appendingPathComponent(path)
                    for url in children(root,module,&report) {
                        try check(module)
                        let name=url.lastPathComponent
                        let orphan=kind == .cache && modules.contains(.applications) && Self.validID(name) && !known.contains(name)
                            && !name.hasPrefix("com.apple.") && !known.contains(where:{name.hasPrefix($0+".")})
                        if module == .applications && !orphan {continue}
                        guard let size=try stamp(url,cancel:cancel),size.bytes>0 else{continue}
                        let actual:CareKind=orphan && size.newest<now-30*86400 ? .leftover:kind
                        if !modules.contains(actual.module) {continue}
                        add(CareEntry(actual,name,url:url,bytes:size.bytes,identifier:kind == .cache ? name:nil),size)
                    }
                }
                if module == .cleanup {
                    let prefs=home.appendingPathComponent("Library/Preferences")
                    for url in children(prefs,module,&report) where url.pathExtension=="plist" {
                        try check(module)
                        var s=stat()
                        guard lstat(url.path,&s)==0,s.st_mode & S_IFMT==S_IFREG,s.st_flags & UInt32(SF_DATALESS)==0,s.st_size<4194304,
                              let data=try? Data(contentsOf:url),(try? PropertyListSerialization.propertyList(from:data,format:nil))==nil else{continue}
                        add(CareEntry(.preference,url.lastPathComponent,url:url,bytes:s.st_blocks*512,attention:true))
                    }
                    let documents=home.appendingPathComponent("Documents")
                    for file in children(documents,module,&report) where ["rtf","txt","pdf","pages","numbers","key"].contains(file.pathExtension.lowercased()) {
                        try check(module)
                        var s=stat()
                        guard lstat(file.path,&s)==0,s.st_mode & S_IFMT==S_IFREG,s.st_flags & UInt32(SF_DATALESS)==0,
                              let count=NSFileVersion.otherVersionsOfItem(at:file)?.count,count>0 else{continue}
                        add(CareEntry(.versions,file.lastPathComponent,detail:"\(count)",url:file))
                    }
                }
            case .clutter:
                for folder in ["Downloads","Desktop"] {
                    for url in children(home.appendingPathComponent(folder),module,&report) {
                        try check(module)
                        var s=stat()
                        guard lstat(url.path,&s)==0,s.st_mode & S_IFMT==S_IFREG,s.st_blocks>0 else{continue}
                        let ext=url.pathExtension.lowercased(),name=url.lastPathComponent
                        let kind:CareKind
                        if ["dmg","pkg","iso"].contains(ext) {kind = .installer}
                        else if ["zip","rar","gz","tar","7z","xz"].contains(ext) {kind = .archive}
                        else if ["png","jpg","jpeg","heic"].contains(ext) && ["screenshot","screen shot","截屏","屏幕快照","截图"].contains(where:{name.lowercased().hasPrefix($0)}) {kind = .screenshot}
                        else if s.st_size>=100_000_000 {kind = .large}
                        else if s.st_mtimespec.tv_sec<now-180*86400 {kind = .stale}
                        else {continue}
                        guard let proof=try stamp(url,cancel:cancel) else{continue}
                        add(CareEntry(kind,name,url:url,bytes:proof.bytes),proof)
                    }
                }
            case .startup:
                let disabled=system ? Self.disabledLabels():nil
                var labels=Set<String>()
                for library in libraries {
                    for sub in ["LaunchAgents","LaunchDaemons"] where library != libraries[0] || sub=="LaunchAgents" {
                        for file in children(library.appendingPathComponent(sub),module,&report) where file.pathExtension=="plist" {
                            try check(module)
                            guard let info=plist(file),let label=info["Label"] as? String,let identity=try stamp(file,cancel:cancel) else{continue}
                            let executable=(info["Program"] as? String) ?? (info["ProgramArguments"] as? [String])?.first ?? ""
                            let canChange=library==libraries[0] && identity.owner==getuid() && !label.hasPrefix("com.apple.") && Self.validID(label)
                            var row=CareEntry(sub=="LaunchAgents" ? .agent:.daemon,label,detail:executable,url:file,identifier:label,
                                attention:executable.hasPrefix("/") && !fm.fileExists(atPath:executable),disabled:canChange ? disabled.map{$0.contains(label)}:nil)
                            row.launchIdentity=identity;labels.insert(label);add(row)
                        }
                    }
                }
                if system,let output=try? ProcessRunner.run("/usr/bin/sfltool",["dumpbtm"],timeout:7,maxBytes:2_000_000),output.status==0 {
                    for item in Self.loginEntries(output.output) where !labels.contains(item.identifier ?? "") {
                        if let path=item.url?.path,excludedPath(path){continue}
                        add(item)
                    }
                }
            case .protection:
                if system {
                    for result in Self.protection(cancel:cancel) {add(result)}
                }
            }
            report.finished.insert(module)
        }
        report.entries.sort{($0.bytes ?? 0)==($1.bytes ?? 0) ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : ($0.bytes ?? 0)>($1.bytes ?? 0)}
        report.date=Date()
        return report
    }
    public func moveToTrash(_ item:CareEntry,running:Set<String>,move:(URL)throws->Void={try FileManager.default.trashItem(at:$0,resultingItemURL:nil)})throws {
        guard let url=item.url,let original=item.stamp,let current=try stamp(url,cancel:{false}),current==original,
              eligible(url,kind:item.kind,identity:current,id:item.identifier,active:running) else{throw CocoaError(.fileWriteNoPermission)}
        try move(url)
    }
    public static func loginEntries(_ output:String)->[CareEntry] {
        var result=[CareEntry]()
        for section in output.components(separatedBy:"UUID:").dropFirst() {
            var values=[String:String]()
            for line in section.split(separator:"\n") {
                let parts=line.split(separator:":",maxSplits:1)
                if parts.count==2 {values[parts[0].trimmingCharacters(in:.whitespaces)]=parts[1].trimmingCharacters(in:.whitespaces)}
            }
            guard let type=values["Type"]?.lowercased(),type.contains("login item") || type.contains("loginitem"),
                  let name=values["Name"],let id=values["Identifier"],!id.hasPrefix("com.apple.") else{continue}
            let url=values["URL"].flatMap{URL(string:$0)}.flatMap{$0.isFileURL ? $0:nil}
            result.append(CareEntry(.login,name,detail:id,url:url,identifier:id))
        }
        return result
    }
    private static func disabledLabels()->Set<String>? {
        guard let command=try? ProcessRunner.run("/bin/launchctl",["print-disabled","gui/\(getuid())"],timeout:4),command.status==0 else{return nil}
        return Set(command.output.split(separator:"\n").compactMap {line in
            guard line.contains("=> disabled") || line.contains("=> true") else{return nil}
            let parts=line.split(separator:"\"")
            return parts.count>1 ? String(parts[1]):nil
        })
    }
    public func toggle(_ item:CareEntry)throws {
        guard system,let label=item.identifier,let disabled=item.disabled,let file=item.url,
              file.deletingLastPathComponent().path==home.appendingPathComponent("Library/LaunchAgents").path,
              Self.validID(label),!label.hasPrefix("com.apple."),let original=item.launchIdentity,
              original.owner==getuid(),original == (try stamp(file,cancel:{false})),Self.disabledLabels()?.contains(label)==disabled,
              plist(file)?["Label"] as? String==label else{throw CocoaError(.fileWriteNoPermission)}
        let response=try ProcessRunner.run("/bin/launchctl",[disabled ? "enable":"disable","gui/\(getuid())/"+label],timeout:6)
        guard response.status==0,Self.disabledLabels()?.contains(label) == !disabled else{throw CocoaError(.fileWriteNoPermission)}
    }
    public static func protection(cancel:()->Bool)->[CareEntry] {
        let checks=[("Gatekeeper","/usr/sbin/spctl",["--status"],"assessments enabled","assessments disabled"),
                    ("SIP","/usr/bin/csrutil",["status"],"status: enabled","status: disabled"),
                    ("FileVault","/usr/bin/fdesetup",["status"],"filevault is on","filevault is off"),
                    ("防火墙","/usr/libexec/ApplicationFirewall/socketfilterfw",["--getglobalstate"],"enabled","disabled")]
        return checks.compactMap {title,path,args,on,off in
            guard !cancel(),let result=try? ProcessRunner.run(path,args,timeout:5),result.status==0 else{return nil}
            let output=result.output.lowercased()
            guard output.contains(on) || output.contains(off) else{return nil}
            return CareEntry(.security,title,detail:output.contains(off) ? "已关闭":"已开启",attention:output.contains(off))
        }
    }
}
