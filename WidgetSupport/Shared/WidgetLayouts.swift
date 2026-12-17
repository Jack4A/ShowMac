import Foundation

public enum WidgetCardSize:String,CaseIterable,Identifiable,Sendable {
    case small,medium,large

    public var id:String {rawValue}
    public var capacity:Int {self == .large ? 5:3}
    public var defaults:WidgetLayout {
        let primary:[WidgetMetric]=[.cpuTemperature,.cpuUsage,.fan]
        return WidgetLayout(metrics:self == .large ? primary + [.gpuTemperature,.storageTemperature]:primary)
    }
}

public struct WidgetLayout:Equatable,Sendable {
    public var metrics:[WidgetMetric]
    public var showsTrends:Bool
    public var showsStatus:Bool
    public init(metrics:[WidgetMetric],showsTrends:Bool=true,showsStatus:Bool=true) {
        self.metrics=metrics
        self.showsTrends=showsTrends
        self.showsStatus=showsStatus
    }
}

/// Persist stable names so a metric added by a newer app can't invalidate the
/// entire snapshot when a previous WidgetKit extension is still running.
public struct WidgetLayouts:Codable,Equatable,Sendable {
    private struct Card:Codable {
        let metrics:[String]
        let showsTrends:Bool?
        let showsStatus:Bool?
    }
    private var cards:[WidgetCardSize:WidgetLayout]=[:]
    public init() {}
    public subscript(size:WidgetCardSize)->WidgetLayout {
        get {cards[size] ?? size.defaults}
        set {
            var layout=newValue
            var seen=Set<WidgetMetric>()
            layout.metrics=Array(layout.metrics.filter{seen.insert($0).inserted}.prefix(size.capacity))
            if layout.metrics.isEmpty {layout.metrics=size.defaults.metrics}
            cards[size]=layout == size.defaults ? nil:layout
        }
    }
    public init(from decoder:Decoder)throws {
        let container=try decoder.singleValueContainer()
        let saved=try container.decode([String:Card].self)
        for size in WidgetCardSize.allCases {
            guard let card=saved[size.rawValue] else{continue}
            self[size]=WidgetLayout(metrics:card.metrics.compactMap(WidgetMetric.init(rawValue:)),
                                    showsTrends:card.showsTrends ?? true,showsStatus:card.showsStatus ?? true)
        }
    }
    public func encode(to encoder:Encoder)throws {
        var container=encoder.singleValueContainer()
        let saved=Dictionary(uniqueKeysWithValues:cards.map {size,card in
            (size.rawValue,Card(metrics:card.metrics.map(\.rawValue),showsTrends:card.showsTrends,showsStatus:card.showsStatus))
        })
        try container.encode(saved)
    }
}
