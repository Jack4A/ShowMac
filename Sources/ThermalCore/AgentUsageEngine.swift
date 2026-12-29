import Foundation
import CryptoKit
import Darwin

public struct TokenScanSnapshot:Codable,Sendable {
    public enum EngineFailure:String,Codable,Sendable {case missing,scanFailed}
    public var engineFailure:EngineFailure?
    public var events:[TokenUsageEvent]=[]
    public var fileCount=0
    public var unreadable=0
    public var malformed=0
    public var unresolvedForks=0
    public var bytesRead:UInt64=0
    public var reparsedFiles=0
    public var appendedFiles=0
    public var unchangedFiles=0
    public var scannedAt=Date()
    public var sourceStates:[String:String]=[:]
    public init(){}
}


/// Uses bundled Tokscale parsers, never an executable found through PATH or a downloaded script.
public final class AgentUsageEngine {
    public static let commit="82613d2f5e96654ce3729892afbb0025979f1c75"
    public struct Output:Decodable {
        struct Source:Decodable {let provider:TokenProvider;let state:String;let records:Int}
        struct Event:Decodable {
            let id:String;let provider:TokenProvider;let timestampMs:Int64;let model:String
            let input:Int64;let output:Int64;let cacheRead:Int64;let cacheWrite:Int64;let reasoning:Int64;let unclassified:Int64
        }
        let version:Int;let engine:String;let commit:String;let sources:[Source];let events:[Event]
    }
    private static let environmentKeys:Set<String> = {
        var keys:Set<String>=["HOME","USER","PATH","TMPDIR","LANG","LC_ALL","TZ","XDG_CONFIG_HOME","XDG_DATA_HOME"]
        for provider in TokenProvider.allCases {
            keys.insert(provider.environmentKey)
            if let root=provider.rootEnvironmentKey {keys.insert(root)}
        }
        return keys
    }()
    private let executable:URL
    private let cacheURL:URL?
    private var cached:AgentUsageCache?
    package private(set) var hasSavedSnapshot=false
    public init(executable:URL,cacheURL:URL?=nil) {
        self.executable=executable;self.cacheURL=cacheURL
        if let cacheURL {cached=AgentUsageCache(url:cacheURL);hasSavedSnapshot=cached != nil}
    }
    public static func decode(_ data:Data)throws->TokenScanSnapshot {
        var response=AgentUsageStream()
        try response.receive(data)
        return try response.finish()
    }
    public func scan(custom:[String:String]=[:],environment:[String:String]=ProcessInfo.processInfo.environment)->TokenScanSnapshot {
        var safeEnvironment=environment.filter{Self.environmentKeys.contains($0.key)}
        for provider in TokenProvider.allCases {if let path=custom[provider.rawValue] {safeEnvironment[provider.environmentKey]=path}}
        let paths=Dictionary(uniqueKeysWithValues:TokenProvider.allCases.compactMap {provider -> (String,[String])? in
            guard provider.supportsCustom,let path=safeEnvironment[provider.environmentKey],!path.isEmpty else{return nil}
            return (provider.rawValue,[path])
        })
        if let encoded=try? JSONEncoder().encode(paths){safeEnvironment["SHOWMAC_AGENT_PATHS"]=String(decoding:encoded,as:UTF8.self)}
        let metadata=fingerprint(environment:safeEnvironment)
        if let cached,cached.fingerprint==metadata.hash,(0..<300).contains(Date().timeIntervalSince(cached.snapshot.scannedAt)) {var snapshot=cached.snapshot;snapshot.scannedAt=Date();snapshot.bytesRead=0;snapshot.unchangedFiles=metadata.files;return snapshot}
        do {
            let result=try run(environment:safeEnvironment)
            var snapshot=result.snapshot
            if result.partial {snapshot.malformed+=1}
            snapshot.fileCount=metadata.files
            for provider in TokenProvider.allCases {
                let state=snapshot.sourceStates[provider.rawValue]
                if state=="error" {
                    let exists=provider.roots(environment:safeEnvironment).contains{FileManager.default.fileExists(atPath:$0.path)}
                    if exists {
                        snapshot.unreadable+=1
                        snapshot.events.append(contentsOf:cached?.snapshot.events.filter{$0.provider==provider} ?? [])
                    } else {snapshot.sourceStates[provider.rawValue]="missing"}
                } else if state=="empty" {snapshot.sourceStates[provider.rawValue]="missing"}
            }
            if snapshot.unreadable>0 {snapshot.events.sort{$0.date<$1.date}}
            snapshot.unreadable+=metadata.issues
            var cache=AgentUsageCache(fingerprint:metadata.hash,snapshot:snapshot)
            hasSavedSnapshot=false
            if let cacheURL,snapshot.unreadable==0 {
                // A cache I/O failure should not invalidate a successful parse.
                do {try cache.save(to:cacheURL,reusing:cached);hasSavedSnapshot=true}
                catch {NSLog("ShowMac could not save the agent usage cache.")}
            }
            cached=cache
            return snapshot
        } catch {
            // Keep the last successful scan time when displaying cached events.
            var snapshot=cached?.snapshot ?? TokenScanSnapshot()
            snapshot.unreadable=max(1,snapshot.unreadable)
            snapshot.engineFailure=FileManager.default.isExecutableFile(atPath:executable.path) ? .scanFailed:.missing
            return snapshot
        }
    }
    private func run(environment:[String:String])throws->(snapshot:TokenScanSnapshot,partial:Bool) {
        guard FileManager.default.isExecutableFile(atPath:executable.path) else{throw ScopeError.message("Bundled Tokscale engine is missing")}
        let process=Process(),done=DispatchSemaphore(value:0)
        let output=Pipe(),errors=Pipe()
        process.executableURL=executable;process.environment=environment;process.arguments=["--stream"]
        process.standardOutput=output;process.standardError=errors
        process.terminationHandler={_ in done.signal()}
        try process.run()
        do {
            let deadline=DispatchTime.now()+45
            let result=try AgentUsageStream.read(output:output.fileHandleForReading,errors:errors.fileHandleForReading,until:deadline)
            guard done.wait(timeout:deadline) == .success else{throw ScopeError.message("Agent usage scan timed out")}
            guard process.terminationStatus==0 else{throw ScopeError.message("Agent usage scan failed")}
            return result
        } catch {
            if process.isRunning {
                process.terminate()
                if done.wait(timeout:.now()+2) == .timedOut,process.isRunning {
                    kill(process.processIdentifier,SIGKILL)
                    _=done.wait(timeout:.now()+2)
                }
            }
            throw error
        }
    }
    private func fingerprint(environment:[String:String])->(hash:String,files:Int,issues:Int) {
        var hasher=SHA256(),files=0,issues=0,seen=Set<String>()
        func add(_ text:String){hasher.update(data:Data((text+"\n").utf8))}
        add(Self.commit)
        if let a=try? FileManager.default.attributesOfItem(atPath:executable.path) {add("\(a[.size] ?? 0):\(a[.modificationDate] ?? Date.distantPast)")}
        var visitedRoots=Set<String>()
        for provider in TokenProvider.allCases {
            for root in provider.roots(environment:environment) {
                add(provider.rawValue+":"+root.path)
                guard visitedRoots.insert(root.path).inserted else{continue}
                var rows:[String]=[]
                let errors=AgentSourceFiles.visit(root) { path,info in
                    guard files<100000 else{issues+=1;return false}
                    guard seen.insert(path).inserted else{return true}
                    let time=info.st_mtimespec
                    rows.append("\(path):\(info.st_size):\(info.st_ino):\(time.tv_sec):\(time.tv_nsec)")
                    files+=1
                    return true
                }
                issues+=errors
                for row in rows.sorted(){add(row)}
            }
        }
        return (hasher.finalize().map{String(format:"%02x",$0)}.joined(),files,issues)
    }
}
