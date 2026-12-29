import Darwin
import Foundation

/// SM2 is an empty v1 report followed by newline-delimited event batches.
/// Keep the standalone v1 JSON decoder for old engines and diagnostics.
struct AgentUsageStream {
    private typealias Output=AgentUsageEngine.Output
    private static let marker=Data("SM2\n".utf8)
    private let decoder=JSONDecoder()
    private var streaming:Bool?
    private var buffer=Data()
    private var received=0
    private var remaining:Int?
    private var snapshot=TokenScanSnapshot()
    private var seen=Set<String>()
    private var ordered=true
    private static var invalid:ScopeError {.message("Agent usage engine protocol mismatch")}

    // Field order is part of SM2. Keep the v1 named fields on disk and in the
    // standalone command, without decoding ten repeated keys per event here.
    private struct Row:Decodable {
        let event:Output.Event
        init(from decoder:Decoder)throws {
            var row=try decoder.unkeyedContainer()
            guard row.count==10 else{throw AgentUsageStream.invalid}
            event=try Output.Event(id:row.decode(String.self),provider:row.decode(TokenProvider.self),
                timestampMs:row.decode(Int64.self),model:row.decode(String.self),
                input:row.decode(Int64.self),output:row.decode(Int64.self),
                cacheRead:row.decode(Int64.self),cacheWrite:row.decode(Int64.self),
                reasoning:row.decode(Int64.self),unclassified:row.decode(Int64.self))
        }
    }

    mutating func receive(_ bytes:Data)throws {
        received+=bytes.count
        guard received<64*1024*1024 else{throw ScopeError.message("Agent usage output is too large")}
        buffer.append(bytes)
        if streaming==nil,buffer.count>=Self.marker.count {
            streaming=buffer.starts(with:Self.marker)
            if streaming==true {buffer.removeFirst(Self.marker.count)}
        }
        guard streaming==true else{return}
        // Pipe reads can be much smaller than a batch. Inspect only new bytes
        // and use a contiguous scan rather than revisiting the buffered prefix.
        var offset=max(0,buffer.count-bytes.count)
        while let length=nextLine(from:offset) {
            let line=buffer.prefix(length)
            guard length<=8*1024*1024 else{throw Self.invalid}
            if remaining==nil {
                let header=try decoder.decode(Output.self,from:line)
                guard header.events.isEmpty else{throw Self.invalid}
                try begin(header,stream:true)
            } else {
                let rows=try decoder.decode([Row].self,from:line)
                guard !rows.isEmpty,rows.count<=1024 else{throw Self.invalid}
                try append(rows.lazy.map(\.event))
            }
            buffer.removeFirst(length+1)
            offset=0
        }
        guard buffer.count<=8*1024*1024 else{throw Self.invalid}
    }

    private func nextLine(from offset:Int)->Int? {
        buffer.withUnsafeBytes { bytes in
            guard offset<bytes.count,let base=bytes.baseAddress,
                  let end=memchr(base+offset,10,bytes.count-offset) else{return nil}
            return base.distance(to:UnsafeRawPointer(end))
        }
    }

    private mutating func begin(_ report:Output,stream:Bool)throws {
        guard report.version==1,report.engine=="tokscale",report.commit==AgentUsageEngine.commit,
              report.sources.count==TokenProvider.allCases.count,
              Set(report.sources.map(\.provider))==Set(TokenProvider.allCases) else{throw Self.invalid}
        var count=stream ? 0:report.events.count
        for source in report.sources {
            snapshot.sourceStates[source.provider.rawValue]=source.state
            if stream {
                guard (0...500_000).contains(source.records) else{throw Self.invalid}
                count+=source.records
            }
        }
        guard count<=500_000 else{throw Self.invalid}
        remaining=count
        snapshot.events.reserveCapacity(count)
        seen.reserveCapacity(count)
    }

    private mutating func append(_ events:some Collection<Output.Event>)throws {
        guard let available=remaining,events.count<=available else{throw Self.invalid}
        remaining=available-events.count
        for event in events {
            let counts=TokenCounts(input:event.input,output:event.output,cacheRead:event.cacheRead,cacheWrite:event.cacheWrite,reasoning:event.reasoning,unclassified:event.unclassified)
            let date=Date(timeIntervalSince1970:Double(event.timestampMs)/1000)
            guard counts.valid,counts.total>0,event.id.utf8.count<=512,event.model.utf8.count<=256,abs(date.timeIntervalSince1970)<10_000_000_000 else{snapshot.malformed+=1;continue}
            guard seen.insert(event.id).inserted else{continue}
            if let previous=snapshot.events.last,date<previous.date {ordered=false}
            snapshot.events.append(TokenUsageEvent(id:event.id,provider:event.provider,date:date,model:event.model,counts:counts))
        }
    }

    mutating func finish()throws->TokenScanSnapshot {
        if streaming==true {
            guard buffer.isEmpty else{throw Self.invalid}
        } else {
            let report=try decoder.decode(Output.self,from:buffer)
            try begin(report,stream:false)
            try append(report.events)
        }
        guard remaining==0 else{throw Self.invalid}
        if !ordered {snapshot.events.sort{$0.date<$1.date}}
        return snapshot
    }

    /// Drain both pipes on the existing scan queue, including stderr beyond the
    /// diagnostic prefix. A full pipe must never block the helper or its timeout.
    static func read(output:FileHandle,errors:FileHandle,until deadline:DispatchTime)throws->(snapshot:TokenScanSnapshot,partial:Bool) {
        var descriptors=[output,errors].map{pollfd(fd:$0.fileDescriptor,events:Int16(POLLIN),revents:0)}
        var result=Self(),warnings=Data()
        var bytes=[UInt8](repeating:0,count:65536)
        while descriptors.contains(where:{$0.fd>=0}) {
            let now=DispatchTime.now().uptimeNanoseconds
            guard deadline.uptimeNanoseconds>now else{throw ScopeError.message("Agent usage scan timed out")}
            let timeout=Int32((deadline.uptimeNanoseconds-now)/1_000_000)+1
            let ready=descriptors.withUnsafeMutableBufferPointer {poll($0.baseAddress,nfds_t($0.count),timeout)}
            if ready<0 && errno==EINTR {continue}
            guard ready>0 else{throw ScopeError.message(ready==0 ? "Agent usage scan timed out":"Agent usage scan failed")}
            for index in descriptors.indices where descriptors[index].revents != 0 {
                let fd=descriptors[index].fd
                let count=bytes.withUnsafeMutableBytes {Darwin.read(fd,$0.baseAddress,$0.count)}
                if count<0 && errno==EINTR {continue}
                guard count>=0 else{throw ScopeError.message("Agent usage scan failed")}
                if count==0 {descriptors[index].fd = -1;continue}
                if index==0 {try result.receive(Data(bytes.prefix(count)))}
                else {warnings.append(contentsOf:bytes.prefix(min(count,256*1024-warnings.count)))}
            }
        }
        let text=String(decoding:warnings,as:UTF8.self)
        return (try result.finish(),text.contains("Warning:") || text.contains("unreadable source"))
    }
}
