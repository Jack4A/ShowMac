import Compression
import Foundation

/// Keep the cache metadata-only. Encode bounded groups of validated events so a
/// new request doesn't require a second, full-size JSON tree for the old ones.
struct AgentUsageCache {
    let fingerprint:String
    let snapshot:TokenScanSnapshot
    private var blocks:[Data]=[]
    private static let blockSize=1024
    private static let maxBytes=64*1024*1024
    private static let maxEvents=500_000
    private struct Archive:Codable {
        let version:Int
        let fingerprint:String
        var snapshot:TokenScanSnapshot
        var eventCount:Int?
        var blocks:[Data]?
    }

    init(fingerprint:String,snapshot:TokenScanSnapshot) {
        self.fingerprint=fingerprint
        self.snapshot=snapshot
    }

    init?(url:URL) {
        guard let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<Self.maxBytes,
              let data=try? Data(contentsOf:url,options:.mappedIfSafe),data.count<Self.maxBytes,
              let archive=try? JSONDecoder().decode(Archive.self,from:data) else{return nil}
        var snapshot=archive.snapshot
        switch archive.version {
        case 1:break
        case 2:
            guard snapshot.events.isEmpty,let blocks=archive.blocks,let count=archive.eventCount,
                  (0...Self.maxEvents).contains(count),blocks.count==(count+Self.blockSize-1)/Self.blockSize else{return nil}
            snapshot.events.reserveCapacity(count)
            let decoder=JSONDecoder()
            var decodedBytes=0
            for (index,block) in blocks.enumerated() {
                guard let bytes=Self.decompress(block) else{return nil}
                decodedBytes+=bytes.count
                guard decodedBytes<=Self.maxBytes*2,
                      let events=try? decoder.decode([TokenUsageEvent].self,from:bytes),
                      !events.isEmpty,events.count<=Self.blockSize,
                      events.count==Self.blockSize || index==blocks.count-1 else{return nil}
                snapshot.events.append(contentsOf:events)
            }
            guard snapshot.events.count==count else{return nil}
            self.blocks=blocks
        default:return nil
        }
        guard snapshot.events.count<=Self.maxEvents,
              snapshot.events.allSatisfy({$0.counts.valid && $0.date.timeIntervalSince1970.isFinite}) else{return nil}
        self.fingerprint=archive.fingerprint
        self.snapshot=snapshot
    }

    mutating func save(to url:URL,reusing previous:Self?)throws {
        let encoder=JSONEncoder()
        let events=snapshot.events
        var archive=Archive(version:2,fingerprint:fingerprint,snapshot:snapshot)
        archive.snapshot.events=[]
        archive.eventCount=events.count
        var parts=[Data]()
        for start in stride(from:0,to:events.count,by:Self.blockSize) {
            let range=start..<min(events.count,start+Self.blockSize)
            let index=parts.count
            if let previous,index<previous.blocks.count,
               min(previous.snapshot.events.count,start+Self.blockSize)==range.upperBound,
               events[range].elementsEqual(previous.snapshot.events[range]) {
                parts.append(previous.blocks[index])
            } else {
                let bytes=try encoder.encode(Array(events[range]))
                guard let block=Self.compress(bytes) else{throw CocoaError(.fileWriteUnknown)}
                parts.append(block)
            }
        }
        archive.blocks=parts
        let data=try encoder.encode(archive)
        guard data.count<Self.maxBytes else{throw CocoaError(.fileWriteOutOfSpace)}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try data.write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        blocks=parts
    }

    private static func compress(_ data:Data)->Data? {
        var output=Data(count:data.count+1024)
        let count=output.withUnsafeMutableBytes { dest in
            data.withUnsafeBytes { source in
                compression_encode_buffer(dest.bindMemory(to:UInt8.self).baseAddress!,dest.count,
                    source.bindMemory(to:UInt8.self).baseAddress!,source.count,nil,COMPRESSION_LZ4)
            }
        }
        guard count>0 else{return nil}
        // The in-memory cache should not retain the full scratch buffer.
        return output.subdata(in:0..<count)
    }

    private static func decompress(_ data:Data)->Data? {
        guard !data.isEmpty else{return nil}
        // Reject oversized output rather than trusting lengths from a local file.
        var output=Data(count:8*1024*1024)
        let count=output.withUnsafeMutableBytes { dest in
            data.withUnsafeBytes { source in
                compression_decode_buffer(dest.bindMemory(to:UInt8.self).baseAddress!,dest.count,
                    source.bindMemory(to:UInt8.self).baseAddress!,source.count,nil,COMPRESSION_LZ4)
            }
        }
        guard count>0,count<output.count else{return nil}
        output.count=count
        return output
    }
}
