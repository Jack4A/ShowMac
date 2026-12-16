import Foundation

public struct ChargeHistory:Codable {
    public struct Sample:Codable {
        public let date:Date
        public let percent:Double
    }
    public private(set) var samples:[Sample]=[]
    public init(){}
    @discardableResult public mutating func record(_ value:Double?,at date:Date)->Bool {
        guard let value,(0...100).contains(value),date.timeIntervalSince1970.isFinite else{return false}
        if let last=samples.last {
            let dt=date.timeIntervalSince(last.date)
            if dt<0 {samples.removeAll()}
            else if dt<300 {return false}
        }
        samples.removeAll{date.timeIntervalSince($0.date)>86400}
        samples.append(Sample(date:date,percent:value));return true
    }
}
