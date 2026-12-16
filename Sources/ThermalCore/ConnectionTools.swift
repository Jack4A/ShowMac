import Foundation
import Darwin

public struct DNSChange:Codable,Equatable {
    public let serviceID:String
    public let before:[String]
    public let after:[String]
    public init(serviceID:String,before:[String],after:[String]) {
        self.serviceID=serviceID;self.before=before;self.after=after
    }
    public static func isAddress(_ string:String)->Bool {
        guard !string.isEmpty,string.utf8.count<=45,string.utf8.allSatisfy({(48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) || $0==46 || $0==58}) else{return false}
        var ipv4=in_addr(),ipv6=in6_addr()
        return inet_pton(AF_INET,string,&ipv4)==1 || inet_pton(AF_INET6,string,&ipv6)==1
    }
    public func validate()throws {
        guard UUID(uuidString:serviceID) != nil,before.count<=8,after.count<=8,before != after,
              (before+after).allSatisfy(Self.isAddress),Set(after).count==after.count else{throw ScopeError.message("无效的 DNS 设置")}
    }
    public func verifyConnection(_ source:LocalConnection)throws {
        try validate()
        guard serviceID==source.serviceID,!source.name.isEmpty,!source.name.hasPrefix("-"),!source.tunnel,
              source.manual==before,!source.name.contains("\0") else{throw ScopeError.message("网络服务已变化，请刷新后重试。")}
    }
}

public struct TrafficSample:Identifiable {
    public let id:String
    public let received:Double
    public let sent:Double
    // Ignore the initial lifetime counters even when a process appears twice in one snapshot.
    public static func parse(_ text:String)->[TrafficSample] {
        var results=[String:TrafficSample](),headers=0
        for line in text.split(separator:"\n") {
            if line.hasPrefix(",bytes_in,bytes_out") {headers+=1;results.removeAll();continue}
            let cols=line.split(separator:",",omittingEmptySubsequences:false)
            guard headers>=2,cols.count>=3,!cols[0].isEmpty,let r=Double(cols[1]),let s=Double(cols[2]),
                  r.isFinite,s.isFinite,r>=0,s>=0,r+s>0 else{continue}
            let id=String(cols[0])
            results[id]=TrafficSample(id:id,received:r,sent:s)
        }
        return results.values.sorted{$0.received+$0.sent>$1.received+$1.sent}
    }
}
