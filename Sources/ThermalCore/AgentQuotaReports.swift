import Foundation

/// Public, metadata-only interchange. A report is a complete snapshot for one
/// agent. Neither the file's mtime nor the scan time can refresh old measurements.
public enum AgentQuotaReports {
    public static let maxBytes=512*1024
    private struct Envelope:Decodable {
        let provider:String
        let usage:Usage
    }
    private struct Usage:Decodable {
        let updatedAt:Date
        let primary,secondary,tertiary:Window?
        let extraRateWindows:[Extra]?
    }
    private struct Extra:Decodable {
        let id,title:String
        let usageKnown:Bool?
        let window:Window
    }
    private struct Window:Decodable {
        let usedPercent,remainingPercent,remaining,limit:Double?
        let windowMinutes:Int?
        let resetsAt:Date?
        let isSyntheticPlaceholder:Bool?
        let title:String?
        var percentage:Double? {
            guard isSyntheticPlaceholder != true else{return nil}
            if let usedPercent,remainingPercent==nil,remaining==nil,limit==nil {return usedPercent}
            if let remainingPercent,usedPercent==nil,remaining==nil,limit==nil,(0...100).contains(remainingPercent) {return 100-remainingPercent}
            if let remaining,let limit,usedPercent==nil,remainingPercent==nil,limit>0,remaining>=0,remaining<=limit {
                return 100*(1-remaining/limit)
            }
            return nil
        }
    }
    private static func decoder()->JSONDecoder {
        let decoder=JSONDecoder()
        let iso=ISO8601DateFormatter(),fractional=ISO8601DateFormatter()
        fractional.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        decoder.dateDecodingStrategy = .custom { decoder in
            let value=try decoder.singleValueContainer().decode(String.self)
            guard let stamp=iso.date(from:value) ?? fractional.date(from:value) else{
                throw DecodingError.dataCorrupted(.init(codingPath:decoder.codingPath,debugDescription:"Expected an ISO 8601 timestamp"))
            }
            return stamp
        }
        return decoder
    }
    public static func parse(_ data:Data,for expected:TokenProvider?=nil,at now:Date=Date(),shared:Bool=false)->[AgentQuotaWindow] {
        guard !data.isEmpty,data.count<=maxBytes,
              let json=try? JSONSerialization.jsonObject(with:data) else{return []}
        let records:[[String:Any]]
        if let batch=json as? [[String:Any]] {records=batch}
        else if let object=json as? [String:Any] {records=object["entries"] as? [[String:Any]] ?? [object]}
        else {return []}
        guard records.count<=256 else{return []}
        let reader=decoder()
        var result:[TokenProvider:[AgentQuotaWindow]]=[:]
        var latest:[TokenProvider:Date]=[:]
        for record in records {
            guard let id=record["provider"] as? String,let provider=TokenProvider(rawValue:id),
                  expected==nil || expected==provider,
                  let bytes=try? JSONSerialization.data(withJSONObject:record),
                  let envelope=try? reader.decode(Envelope.self,from:bytes) else{continue}
            let usage=envelope.usage
            guard usage.updatedAt.timeIntervalSince(now)<=60,
                  usage.updatedAt>=(latest[provider] ?? .distantPast) else{continue}
            latest[provider]=usage.updatedAt
            var rows:[AgentQuotaWindow]=[]
            func append(_ item:Window?,key:String,pool:String="default",name:String?=nil) {
                guard let item,let used=item.percentage else{return}
                let row=AgentQuotaWindow(provider:provider,pool:pool,poolName:name,window:key,minutes:item.windowMinutes,
                                         usedPercent:used,resetsAt:item.resetsAt,observedAt:usage.updatedAt,
                                         title:item.title,origin:shared ? .codexBar:.report)
                if row.valid,!rows.contains(where:{$0.id==row.id}) {rows.append(row)}
            }
            append(usage.primary,key:"primary")
            append(usage.secondary,key:"secondary")
            append(usage.tertiary,key:"tertiary")
            for extra in (usage.extraRateWindows ?? []).prefix(32) where extra.usageKnown != false {
                guard !extra.id.isEmpty,!extra.id.contains(":"),!extra.title.isEmpty else{continue}
                append(extra.window,key:"primary",pool:"extra-"+extra.id,name:extra.title)
            }
            result[provider]=rows
        }
        return result.values.flatMap{$0}.filter{$0.remaining(at:now) != nil}.sorted{$0.id<$1.id}
    }

    public static func read(_ file:URL,for provider:TokenProvider?=nil,at now:Date=Date(),shared:Bool=false)->[AgentQuotaWindow] {
        guard file.isFileURL,file.pathExtension.lowercased()=="json",
              let fields=try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              fields.isRegularFile==true,fields.isSymbolicLink != true,let size=fields.fileSize,size>0,size<=maxBytes,
              let handle=try? FileHandle(forReadingFrom:file) else{return []}
        defer{try? handle.close()}
        guard let data=try? handle.read(upToCount:maxBytes+1) else{return []}
        return parse(data,for:provider,at:now,shared:shared)
    }

    /// Prefer a configured report, then native readings, then the explicitly
    /// shared cache. Never combine snapshots of different accounts.
    public static func collect(native:[AgentQuotaWindow],folder:URL,paths:[String:String],shared:URL?,at now:Date=Date())->[AgentQuotaWindow] {
        let fm=FileManager.default
        let exports=Set((try? fm.contentsOfDirectory(atPath:folder.path)) ?? [])
        let cached=shared.map{read($0,at:now,shared:true)} ?? []
        let direct=Dictionary(grouping:native.filter{$0.remaining(at:now) != nil},by:\.provider)
        let backups=Dictionary(grouping:cached,by:\.provider)
        var rows:[AgentQuotaWindow]=[]
        for provider in TokenProvider.allCases {
            let name=provider.rawValue+".json"
            if let path=paths[provider.rawValue] {
                rows+=read(URL(fileURLWithPath:path),for:provider,at:now)
                continue
            }
            let report=exports.contains(name) ? read(folder.appendingPathComponent(name),for:provider,at:now):[]
            rows+=report.isEmpty ? (direct[provider] ?? backups[provider] ?? []):report
        }
        return rows
    }
}

public struct AgentTokenBudget:Codable,Equatable,Sendable {
    public let limit:Int64
    public let period:ElectricityPeriod
    public init(limit:Int64,period:ElectricityPeriod){self.limit=limit;self.period=period}
    public func window(for provider:TokenProvider,consumed:Int64,at now:Date,calendar:Calendar = .current)->AgentQuotaWindow? {
        guard limit>0,consumed>=0 else{return nil}
        let interval=period.interval(containing:now,calendar:calendar)
        return AgentQuotaWindow(provider:provider,pool:"local-budget",window:period.rawValue,minutes:nil,
                                usedPercent:min(100,Double(consumed)/Double(limit)*100),resetsAt:interval.end,observedAt:now,origin:.budget)
    }
}
