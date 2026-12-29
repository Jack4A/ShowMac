import Foundation
import CSMC

public struct ProcessReading:Identifiable {
    public let pid:Int32
    public let parentPID:Int32
    public let uid:UInt32
    public let started:UInt64
    public let name:String
    public let cpu:Double
    public let memory:UInt64
    public let diskReadRate:Double?
    public let diskWriteRate:Double?
    public init(pid:Int32,parentPID:Int32,uid:UInt32,started:UInt64,name:String,cpu:Double,memory:UInt64,diskReadRate:Double?=nil,diskWriteRate:Double?=nil) {
        self.pid=pid;self.parentPID=parentPID;self.uid=uid;self.started=started;self.name=name
        self.cpu=cpu;self.memory=memory;self.diskReadRate=diskReadRate;self.diskWriteRate=diskWriteRate
    }
    public var diskRate:Double? {guard let diskReadRate,let diskWriteRate else{return nil};return diskReadRate+diskWriteRate}
    public var id:Int32 {pid}
}
public enum ProcessCPU {
    public static func rate(previous:UInt64,current:UInt64,elapsed:Double,sameIdentity:Bool)->Double? {
        guard sameIdentity,elapsed>0,elapsed.isFinite,current>=previous else{return nil}
        let value=Double(current-previous)/elapsed
        return value.isFinite ? value:nil
    }
    public static func percent(previous:UInt64,current:UInt64,elapsed:Double,sameIdentity:Bool)->Double? {
        guard sameIdentity,elapsed>0,elapsed.isFinite,current>=previous else{return nil}
        let value=Double(current-previous)/1_000_000_000/elapsed*100
        return value.isFinite ? max(0,value):nil
    }
}
public final class NativeProcessSampler {
    private var previous:[Int32:(UInt64,UInt64,UInt64,UInt64)]=[:]
    private var previousTime:Double?
    public private(set) var inaccessible=0
    public init(){}
    public func sample(now:Double=ProcessInfo.processInfo.systemUptime,includeNew:Bool=false)->[ProcessReading] {
        var count:Int32=0,skipped:Int32=0
        // The C sampler initializes exactly the readable prefix.
        let raw=Array<TSProcessSnapshot>(unsafeUninitializedCapacity:4096) {buffer,initialized in
            count=ts_process_snapshot(buffer.baseAddress,Int32(buffer.count),&skipped)
            initialized=max(0,Int(count))
        }
        inaccessible=Int(skipped)
        guard count>=0 else{return []}
        var next=Dictionary<Int32,(UInt64,UInt64,UInt64,UInt64)>(minimumCapacity:raw.count)
        var readings=[ProcessReading]()
        readings.reserveCapacity(raw.count)
        for item in raw {
            next[item.pid]=(item.started,item.cpu_ns,item.disk_read_bytes,item.disk_write_bytes)
            let old=previous[item.pid] ?? (0,0,0,0)
            let time=previousTime ?? now
            let cpu=ProcessCPU.percent(previous:old.1,current:item.cpu_ns,elapsed:now-time,sameIdentity:old.0==item.started)
            guard includeNew || cpu != nil else{continue}
            let name=withUnsafePointer(to:item.name) {$0.withMemoryRebound(to:CChar.self,capacity:96) {String(cString:$0)}}
            readings.append(ProcessReading(pid:item.pid,parentPID:item.parent_pid,uid:item.uid,started:item.started,name:name,cpu:cpu ?? 0,memory:item.memory_bytes,diskReadRate:ProcessCPU.rate(previous:old.2,current:item.disk_read_bytes,elapsed:now-time,sameIdentity:true),diskWriteRate:ProcessCPU.rate(previous:old.3,current:item.disk_write_bytes,elapsed:now-time,sameIdentity:true)))
        }
        previous=next;previousTime=now
        readings.sort{$0.cpu>$1.cpu}
        return readings
    }
}

/// A running compiler or agent makes its entire application group read-only.
public enum ProcessTaskGuard {
    private static let tasks:Set<String>=["xcodebuild","swift-build","swift-test","swift-frontend","swiftc","clang","clang++","ld","rustc","cargo","make","cmake","ninja","bazel","gradle","npm","pnpm","yarn","codex","claude","gemini","opencode","aider","cursor-agent","copilot","kiro-cli","go","gmake"]
    public static func isTask(_ name:String)->Bool {tasks.contains(name.lowercased())}
    public static func protectedPIDs(_ rows:[ProcessReading])->Set<Int32> {
        let parents=Dictionary(rows.map{($0.pid,$0.parentPID)},uniquingKeysWith:{first,_ in first})
        var result=Set<Int32>()
        for task in rows where isTask(task.name) {
            var pid=task.pid
            while pid>1,result.insert(pid).inserted,let parent=parents[pid] {pid=parent}
        }
        return result
    }
}
