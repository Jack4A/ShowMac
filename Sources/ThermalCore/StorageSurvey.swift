import Foundation
import Darwin
import CryptoKit

public struct StorageEntry:Identifiable {
    public var id:String {path}
    public let path:String
    public let bytes:Int64
    public let directory:Bool
    public let browsable:Bool
    public var name:String {(path as NSString).lastPathComponent}
    public var selectable:Bool {directory ? tree != nil:identity != nil}
    public let fileCount:Int?
    fileprivate let identity:StorageIdentity?
    fileprivate let tree:StorageTree?
    fileprivate var comparison:UUID?
    fileprivate var isKeeper=false

    public init(path:String,bytes:Int64,directory:Bool=true) {
        self.path=path;self.bytes=bytes;self.directory=directory;browsable=directory
        identity=nil;tree=nil;fileCount=nil
    }
    fileprivate init(_ path:String,_ bytes:Int64,directory:Bool=false,browsable:Bool=false,
                     identity:StorageIdentity?=nil,tree:StorageTree?=nil,fileCount:Int?=nil) {
        self.path=path;self.bytes=bytes;self.directory=directory;self.browsable=browsable
        self.identity=identity;self.tree=tree;self.fileCount=fileCount
    }
}

/// Process-local, order-independent metadata check. A single protected or
/// unaccounted entry invalidates its enclosing folder, but not its siblings.
private struct StorageTree:Equatable {
    let root:StorageIdentity
    private(set) var count=0
    private var fingerprint=0
    init(root:StorageIdentity) { self.root=root }

    mutating func include(_ path:String,_ identity:StorageIdentity,children:StorageTree?=nil) {
        var hash=Hasher()
        hash.combine(path);hash.combine(identity);hash.combine(children?.fingerprint)
        fingerprint &+= hash.finalize()
        count+=1+(children?.count ?? 0)
    }
}

private struct StorageIdentity:Hashable {
    let device:dev_t
    let inode:ino_t
    let length:Int64
    let seconds:Int
    let nanos:Int
    let modified:Int
    let modifiedNanos:Int
    init(_ s:stat) {
        device=s.st_dev;inode=s.st_ino;length=s.st_size
        seconds=s.st_ctimespec.tv_sec;nanos=s.st_ctimespec.tv_nsec
        modified=s.st_mtimespec.tv_sec;modifiedNanos=s.st_mtimespec.tv_nsec
    }
}

public struct StorageSurvey {
    fileprivate var tree:StorageTree?
    public let root:String
    public var rootEntry:StorageEntry {
        StorageEntry(root,bytes,directory:true,browsable:true,tree:tree,fileCount:count)
    }
    public fileprivate(set) var count=0
    public fileprivate(set) var bytes:Int64=0
    public fileprivate(set) var items=[StorageEntry]()
    public fileprivate(set) var largest=[StorageEntry]()
    public fileprivate(set) var older=[StorageEntry]()
    public fileprivate(set) var tools=[StorageEntry]()
    public init(root:String,items:[StorageEntry]=[],largest:[StorageEntry]=[],older:[StorageEntry]=[],tools:[StorageEntry]=[],count:Int=0) {
        self.root=root;self.items=items;self.largest=largest;self.older=older;self.tools=tools;self.count=count
        bytes=items.reduce(0){$0+$1.bytes}
    }
}

// Hold the coordination claim across both verification and the move. Some
// writers do not participate, so always recheck filesystem identities as well.
enum TrashReview {
    static func coordinate(_ url:URL,perform:()throws->Void)throws {
        var error:NSError?
        var result:Result<Void,Error>?
        NSFileCoordinator().coordinate(writingItemAt:url,options:.forMoving,error:&error) {current in
            guard current.path==url.path else{return}
            result=Result{try perform()}
        }
        guard let result else{throw error ?? CocoaError(.fileWriteNoPermission) as NSError}
        try result.get()
    }
}

public enum StorageScanner {
    public static let limit=200
    private static let packages:Set<String>=["app","bundle","framework","pkg","photoslibrary","photolibrary","xcodeproj","xcworkspace","playground","pages","key","numbers","sparsebundle","vmwarevm","pvm","musiclibrary","imovielibrary","rtfd"]
    private static let protectedNames:Set<String>=["Library","Applications","System","node_modules","vendor","Pods","DerivedData","Sessions","Secrets","Backups.backupdb"]
    private static let homeFolders:Set<String>=["desktop","documents","downloads","pictures","movies","music","public","sites"]
    private static let projectMarkers=[".git",".hg",".svn","package.json","Package.swift","Cargo.toml","pyproject.toml","go.mod","pom.xml","build.gradle"]
    private static let toolNames:Set<String>=[".codex",".claude",".gemini",".cursor",".ollama",".lmstudio",".opencode",".npm",".pnpm-store","pnpm",".cargo",".rustup",".gradle",".docker","com.docker.docker","huggingface","DerivedData","CoreSimulator","Cursor","Claude","com.openai.codex","com.openai.chat","node_modules","Homebrew","ollama","opencode","Code","Xcode"]
    private static let markerNames=Set(projectMarkers.map{$0.lowercased()})
    private static let markerLengths=Set(projectMarkers.map{$0.utf8.count})
    private static let nameOffset=MemoryLayout<FTSENT>.offset(of:\.fts_name)!
    static func fileName(_ entry:UnsafeMutablePointer<FTSENT>)->String {
        // fts_name is a variable-length C array, not a single byte as imported by Swift.
        let bytes=UnsafeRawBufferPointer(start:UnsafeRawPointer(entry).advanced(by:nameOffset),count:Int(entry.pointee.fts_namelen))
        return String(decoding:bytes,as:UTF8.self)
    }
    static func protectedName(_ name:String)->Bool {
        name.hasPrefix(".") || protectedNames.contains(name) || toolNames.contains(name)
    }
    // Use a fresh URL on each check. Finder can set either bit without
    // renaming a directory or changing any of its children.
    static func directoryProtection(_ path:String)->(package:Bool,hidden:Bool) {
        let url=URL(fileURLWithPath:path,isDirectory:true)
        let flags=try? url.resourceValues(forKeys:[.isPackageKey,.isHiddenKey])
        return (packages.contains(url.pathExtension.lowercased()) || flags?.isPackage != false,
                flags?.isHidden != false)
    }
    private static func protected(_ path:String)->Bool {
        let name=(path as NSString).lastPathComponent
        let flags=directoryProtection(path)
        return protectedName(name) || flags.package || flags.hidden
            || projectMarkers.contains {marker in
                var info=stat()
                return lstat(path+"/"+marker,&info)==0 || errno != ENOENT
            }
    }
    private static func containsProject(_ tree:UnsafeMutablePointer<FTS>,cancelled:()->Bool)throws->Bool {
        // fts_read reuses the list built here. Classify the directory before
        // processing any of its children, even when a marker is the last entry.
        errno=0
        var next=fts_children(tree,0)
        if next==nil {return errno != 0}
        while let child=next {
            if cancelled(){throw CancellationError()}
            if markerLengths.contains(Int(child.pointee.fts_namelen)),
               markerNames.contains(fileName(child).lowercased()) {return true}
            next=child.pointee.fts_link
        }
        return false
    }
    /// Shared by the storage browser and Desktop/Downloads maintenance, including
    /// the final check for project markers added since the original scan.
    static func permitted(_ path:String,home:String)->Bool {
        guard path==home || path.hasPrefix(home+"/") else{return false}
        var current=path
        while current != home {
            if protected(current) {return false}
            current=(current as NSString).deletingLastPathComponent
        }
        return !protected(home)
    }
    static func local(_ s:stat)->Bool {
        let excluded=UInt32(SF_DATALESS | UF_HIDDEN | UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND)
        return s.st_uid==getuid() && s.st_flags & excluded==0
    }
    private static func regular(_ s:stat)->Bool {
        s.st_mode & S_IFMT == S_IFREG && s.st_nlink==1 && local(s)
    }
    private static let protectedExtensions:Set<String>=["key","pem","p12","keychain","keychain-db","plist","sqlite","db","jsonl","log","env","swift","js","ts","py","rs","go","sh"]
    static func eligible(_ name:String,_ s:stat)->Bool {
        guard regular(s),!name.hasPrefix(".") else{return false}
        return !protectedExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    private struct Folder {
        let path:String
        let readOnly:Bool
        let package:Bool
        let tool:Bool
        let inTool:Bool
        var tree:StorageTree?
        var count=0
        var bytes:Int64=0
    }
    private static func trim(_ entries:inout [StorageEntry]) {
        entries.sort{$0.bytes == $1.bytes ? $0.path<$1.path : $0.bytes>$1.bytes}
        if entries.count>limit {entries.removeLast(entries.count-limit)}
    }
    private static func add(_ item:StorageEntry,to list:inout [StorageEntry]) {
        list.append(item)
        if list.count>=limit*3 {trim(&list)}
    }

    /// Physical blocks on the selected volume. Do not follow links, fetch cloud data or enumerate other mounts.
    public static func scan(_ url:URL,home:URL=FileManager.default.homeDirectoryForCurrentUser,
                            cancelled:()->Bool={false},progress:(Int)->Void={_ in}) throws ->StorageSurvey {
        let root=url.standardizedFileURL.resolvingSymlinksInPath().path
        let base=home.standardizedFileURL.resolvingSymlinksInPath().path
        var info=stat()
        guard lstat(root,&info)==0,info.st_mode & S_IFMT == S_IFDIR,let raw=strdup(root) else{throw CocoaError(.fileReadUnknown)}
        defer {free(raw)}
        var paths:[UnsafeMutablePointer<CChar>?]=[raw,nil]
        guard let tree=fts_open(&paths,FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR,nil) else{throw CocoaError(.fileReadUnknown)}
        defer {fts_close(tree)}
        var report=StorageSurvey(root:root)
        var folders=[Folder](),links=Set<ino_t>()
        let cutoff=Int(Date().timeIntervalSince1970)-180*86400
        var owner=stat()
        let rootReadOnly = !permitted(root,home:base) || lstat(base,&owner) != 0 || info.st_dev != owner.st_dev
        var visited=0
        var largestThreshold:Int64=0,oldThreshold:Int64=0
        while true {
            errno=0
            guard let entry=fts_read(tree) else {
                if errno != 0 {throw CocoaError(.fileReadUnknown)}
                break
            }
            if cancelled(){throw CancellationError()}
            visited+=1
            if visited==512 || visited%8192==0 {progress(report.count)}
            let e=entry.pointee,level=Int(e.fts_level)
            switch Int32(e.fts_info) {
            case FTS_D:
                let name=fileName(entry),path=String(cString:e.fts_path)
                let s=e.fts_statp.pointee
                let skip=name==".Trash" || name==".Trashes" || s.st_dev != info.st_dev || s.st_flags & UInt32(SF_DATALESS) != 0
                if skip {
                    if level==0 {throw CocoaError(.fileReadNoPermission)}
                    fts_set(tree,entry,FTS_SKIP)
                }
                let flags = skip || folders.last?.package==true ? (package:true,hidden:true) : directoryProtection(path)
                let package=flags.package
                let inherited=folders.last?.inTool==true
                let tool=level>0 && !inherited && !package && toolNames.contains(name)
                var readOnly=rootReadOnly || folders.last?.readOnly==true || package || flags.hidden || protectedName(name)
                if !readOnly && !skip {readOnly=try containsProject(tree,cancelled:cancelled)}
                let fixed=path==base || (homeFolders.contains(name.lowercased()) && (path as NSString).deletingLastPathComponent==base)
                let canMove = !skip && !readOnly && !package && !fixed && local(s)
                let proof=canMove ? StorageTree(root:StorageIdentity(s)):nil
                folders.append(Folder(path:path,readOnly:readOnly,package:package,tool:tool,inTool:tool || inherited,tree:proof))
            case FTS_DP:
                guard folders.count==level+1,let folder=folders.popLast() else{throw CocoaError(.fileReadCorruptFile)}
                if level==0 {report.tree=folder.tree;continue}
                folders[level-1].bytes+=folder.bytes
                folders[level-1].count+=folder.count
                if let proof=folder.tree {
                    folders[level-1].tree?.include(folder.path,proof.root,children:proof)
                } else {folders[level-1].tree=nil}
                if level==1 || folder.tool {
                    let item=StorageEntry(folder.path,folder.bytes,directory:true,browsable:!folder.package,
                                          tree:folder.tree,fileCount:folder.count)
                    if level==1 && (folder.bytes>0 || folder.tree != nil) {report.items.append(item)}
                    if folder.tool && folder.bytes>0 {add(item,to:&report.tools)}
                }
            case FTS_DNR,FTS_ERR,FTS_NS,FTS_DC:
                if level==0 {throw CocoaError(.fileReadNoPermission)}
                if folders.count==level+1 {folders.removeLast()}
                guard folders.count==level else{throw CocoaError(.fileReadCorruptFile)}
                folders[level-1].tree=nil
            case FTS_F:
                let s=e.fts_statp.pointee
                guard level>0,folders.count==level else{throw CocoaError(.fileReadCorruptFile)}
                guard s.st_dev==info.st_dev,s.st_flags & UInt32(SF_DATALESS)==0,
                      s.st_nlink==1 || links.insert(s.st_ino).inserted else{
                    folders[level-1].tree=nil;continue
                }
                let bytes=s.st_blocks*512
                report.count+=1;report.bytes+=bytes
                folders[level-1].bytes+=bytes;folders[level-1].count+=1
                guard !folders[level-1].package else{continue}
                let old=s.st_mtimespec.tv_sec<cutoff
                let needed=level==1 || bytes>largestThreshold || (old && bytes>oldThreshold)
                guard needed || folders[level-1].tree != nil else{continue}
                let name=fileName(entry)
                let allowed = !folders[level-1].readOnly && eligible(name,s)
                if folders[level-1].tree != nil {
                    // The parent proof binds this name to its directory. Full paths are
                    // only needed for visible rows, not for every file in the subtree.
                    if allowed || (name==".DS_Store" && regular(s)) {
                        folders[level-1].tree?.include(name,StorageIdentity(s))
                    } else {folders[level-1].tree=nil}
                }
                guard needed else{continue}
                let item=StorageEntry(String(cString:e.fts_path),bytes,identity:allowed ? StorageIdentity(s):nil)
                if level==1 {report.items.append(item)}
                if bytes>largestThreshold {
                    add(item,to:&report.largest)
                    if report.largest.count==limit {trim(&report.largest);largestThreshold=report.largest.last!.bytes}
                }
                if old && bytes>oldThreshold {
                    add(item,to:&report.older)
                    if report.older.count==limit {trim(&report.older);oldThreshold=report.older.last!.bytes}
                }
            default:
                // Symlinks, sockets and other special files never become move targets.
                if !folders.isEmpty {folders[folders.count-1].tree=nil}
            }
        }
        guard folders.isEmpty else{throw CocoaError(.fileReadUnknown)}
        report.items.sort{$0.bytes == $1.bytes ? $0.path<$1.path : $0.bytes>$1.bytes}
        trim(&report.largest);trim(&report.older);trim(&report.tools)
        return report
    }

    private static func matches(_ item:StorageEntry,home:URL)->Bool {
        let url=URL(fileURLWithPath:item.path)
        var s=stat()
        return item.identity != nil && url.resolvingSymlinksInPath().path==item.path &&
            permitted(url.deletingLastPathComponent().path,home:home.resolvingSymlinksInPath().path)
            && lstat(item.path,&s)==0 && eligible(item.name,s) && item.identity==StorageIdentity(s)
    }

    private struct Contents:Hashable {
        let data:SHA256.Digest
        let resource:SHA256.Digest?
    }

    // Use the same open descriptor for both forks. Only ENOATTR proves the
    // resource fork is absent. A short read or unsupported lookup skips the file.
    private static func contents(_ fd:Int32,length:Int64,cancelled:()->Bool)throws->Contents? {
        var hash=SHA256(),buffer=[UInt8](repeating:0,count:262144),total:Int64=0
        while true {
            if cancelled(){throw CancellationError()}
            let n=read(fd,&buffer,buffer.count)
            guard n>=0 else{return nil}
            if n==0 {break}
            total+=Int64(n)
            guard total<=length else{return nil}
            hash.update(data:buffer.prefix(n))
        }
        guard total==length else{return nil}
        let name="com.apple.ResourceFork"
        let size=fgetxattr(fd,name,nil,0,0,0)
        if size<0 {return errno==ENOATTR ? Contents(data:hash.finalize(),resource:nil):nil}
        guard size<=Int(UInt32.max) else{return nil}
        var resource=SHA256(),offset=0
        while offset<size {
            if cancelled(){throw CancellationError()}
            let count=min(size-offset,buffer.count)
            let n=fgetxattr(fd,name,&buffer,count,UInt32(offset),0)
            guard n==count else{return nil}
            resource.update(data:buffer.prefix(n))
            offset+=n
        }
        guard fgetxattr(fd,name,nil,0,0,0)==size else{return nil}
        return Contents(data:hash.finalize(),resource:resource.finalize())
    }

    // Bind the retained entry and its candidates to this particular comparison.
    private static func reviewed(_ files:[StorageEntry])->[StorageEntry] {
        let group=UUID()
        return files.enumerated().map {index,file in
            var row=file
            row.comparison=group;row.isKeeper=index==0
            return row
        }
    }

    /// Only explicitly requested comparisons read file contents. A group always keeps its first copy.
    public static func duplicates(_ items:[StorageEntry],home:URL=FileManager.default.homeDirectoryForCurrentUser,
                                  cancelled:()->Bool={false}) throws ->[[StorageEntry]] {
        var hashes=[Contents:[StorageEntry]]()
        let groups=Dictionary(grouping:items.filter{$0.identity != nil}.prefix(limit)){$0.identity!.length}
        for group in groups.values where group.count>1 {
            for file in group where matches(file,home:home) {
                let fd=open(file.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
                guard fd>=0 else{continue}
                defer {close(fd)}
                var s=stat()
                guard fstat(fd,&s)==0,StorageIdentity(s)==file.identity,regular(s) else{continue}
                guard let digest=try contents(fd,length:s.st_size,cancelled:cancelled),matches(file,home:home) else{continue}
                hashes[digest,default:[]].append(file)
            }
        }
        return hashes.values.filter{$0.count>1}.sorted{$0[0].bytes>$1[0].bytes}.map(reviewed)
    }

    public static func similarImages(_ items:[StorageEntry],home:URL=FileManager.default.homeDirectoryForCurrentUser,
                                     cancelled:()->Bool={false})throws->[[StorageEntry]] {
        var buckets=[(PhotoFingerprint,[StorageEntry])]()
        for file in items.prefix(limit) {
            if cancelled(){throw CancellationError()}
            let url=URL(fileURLWithPath:file.path)
            guard ["jpg","jpeg","png","heic","tiff","webp"].contains(url.pathExtension.lowercased()),
                  matches(file,home:home),let value=autoreleasepool(invoking:{PhotoFingerprint(url)}),matches(file,home:home) else{continue}
            if let index=buckets.firstIndex(where:{$0.0.resembles(value)}) {buckets[index].1.append(file)}
            else {buckets.append((value,[file]))}
        }
        return buckets.compactMap{$0.1.count>1 ? reviewed($0.1):nil}
    }

    public static func trash(_ item:StorageEntry,keeping:StorageEntry?=nil,home:URL=FileManager.default.homeDirectoryForCurrentUser,
                             move:(URL)throws->Void={try FileManager.default.trashItem(at:$0,resultingItemURL:nil)}) throws {
        let url=URL(fileURLWithPath:item.path,isDirectory:item.directory)
        guard item.selectable else{throw CocoaError(.fileWriteNoPermission)}
        try TrashReview.coordinate(url) {
            try verify(item,keeping:keeping,home:home)
            try move(url)
        }
    }
    private static func verify(_ item:StorageEntry,keeping:StorageEntry?,home:URL)throws {
        if item.directory {
            let url=URL(fileURLWithPath:item.path,isDirectory:true)
            var s=stat()
            guard keeping==nil,let proof=item.tree,
                  url.resolvingSymlinksInPath().path==item.path,
                  lstat(item.path,&s)==0,s.st_mode & S_IFMT == S_IFDIR,
                  StorageIdentity(s)==proof.root,
                  let verification=try? scan(url,home:home),verification.tree==proof,
                  verification.bytes==item.bytes,verification.root==item.path,
                  url.resolvingSymlinksInPath().path==item.path,
                  lstat(item.path,&s)==0,StorageIdentity(s)==proof.root
            else{throw CocoaError(.fileWriteNoPermission)}
            return
        }
        if item.comparison != nil || keeping != nil {
            guard let keeping,keeping.isKeeper,!item.isKeeper,keeping.comparison==item.comparison,
                  keeping.path != item.path,matches(keeping,home:home) else{throw CocoaError(.fileWriteNoPermission)}
        }
        guard matches(item,home:home) else{throw CocoaError(.fileWriteNoPermission)}
    }
}
