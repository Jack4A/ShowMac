import SwiftUI
import ThermalCore

/// Popover contents are independent of the narrow components in the menu bar.
enum StatusCardSource:Codable,Hashable,Identifiable {
    case metric(MetricKind)
    case sensor(MenuSensorReference)
    var id:String {switch self {case .metric(let kind):return "metric:"+kind.rawValue;case .sensor(let ref):return ref.id}}
    var isValid:Bool {if case .sensor(let ref)=self {return ref.isValid};return true}
    var sensor:MenuSensorReference? {if case .sensor(let ref)=self {return ref};return nil}
    var warningKind:MetricKind? {switch self {case .metric(let kind):return kind;case .sensor(let ref):return MetricWarningBands.kind(sensor:ref)}}
    var symbol:String {
        switch self {
        case .sensor(let ref):return ref.symbol
        case .metric(let kind):return MonitorAppearance.symbol(kind)
        }
    }
    @MainActor func compactTitle(_ model:AppModel)->String {
        if !isNetwork && AppLocalization.shared.resolvedLanguage.hasPrefix("zh") {return title(model)}
        switch self {
        case .metric(.download):return L("下载")
        case .metric(.upload):return L("上传")
        case .metric(.cpuTemperature):return L("CPU 测温")
        case .metric(.gpuTemperature):return L("GPU 测温")
        case .metric(.fan):return L("风扇")
        default:return title(model)
        }
    }
    var unit:String {switch self {case .metric(let kind):return kind.unit.trimmingCharacters(in:.whitespaces);case .sensor(let ref):return ref.kind.unit}}
    var upper:Double {switch self {case .metric(let kind):return kind.fixedUpper;case .sensor(let ref):return ref.upper}}
    @MainActor func title(_ model:AppModel)->String {
        switch self {case .metric(let kind):return L(kind.title);case .sensor(let ref):return MenuComponentSource.sensor(ref).title(in:model)}
    }
    @MainActor func value(_ readings:LiveReadings)->Double? {
        let value:Double?
        switch self {
        case .metric(let kind):value=readings.value(kind)
        case .sensor(let ref):
            if ref.isCommon {
                value=readings.snapshot.flatMap {sample in SensorCatalog.common(SensorInventory.readings(sample),platform:.current).first{$0.id==ref.key}?.value}
            } else {
                value=readings.snapshot.flatMap {SensorInventory.readings($0).first{$0.key==ref.key && $0.kind==ref.kind}?.value}
            }
        }
        return value.flatMap{$0.isFinite ? $0:nil}
    }
    var isNetwork:Bool {
        if case .metric(let kind)=self {return kind.isNetwork}
        return false
    }
    func display(_ value:Double?)->(value:String,unit:String) {
        if isNetwork {
            let rate=NetworkRateFormat(value)
            return (rate.value,rate.unit)
        }
        return (valueText(value),unit)
    }
    func displayText(_ value:Double?)->String {
        let reading=display(value)
        return reading.unit.isEmpty ? reading.value:reading.value+" "+reading.unit
    }
    func valueText(_ value:Double?)->String {
        guard let value else{return "—"}
        if case .metric(let kind)=self,kind.isPower {return String(format:"%.1f",value)}
        if case .sensor(let ref)=self {
            switch ref.kind {
            case .power:return String(format:"%.2f",value)
            case .voltage,.current:return String(format:"%.3f",value)
            default:break
            }
        }
        return String(format:"%.0f",value)
    }
    @MainActor func points(_ model:AppModel,minutes:Int)->[MetricPoint] {
        switch self {case .metric(let kind):return model.metricHistory.points(kind,minutes:minutes);case .sensor(let ref):return model.sensorHistory.points(for:ref,minutes:minutes)}
    }
    var destination:String {switch self {case .metric(let kind):return kind.rawValue;case .sensor:return "sensors"}}
}

struct StatusPanelConfiguration:Codable,Equatable {
    static let limit=8
    var cards:[StatusCardSource]=[.metric(.cpuUsage),.metric(.cpuTemperature),.metric(.memory),.metric(.fan),.metric(.power)]
    var showProcesses=true
    var showTokenSummary:Bool?=nil
    static func decode(_ data:Data?)->Self {
        guard let data,let saved=try? JSONDecoder().decode(Self.self,from:data) else{return Self()}
        var result=saved,seen=Set<String>()
        result.cards=Array(saved.cards.filter{$0.isValid && seen.insert($0.id).inserted}.prefix(limit))
        if result.cards.isEmpty {result.cards=Self().cards}
        return result
    }
}

extension AppModel {
    var showsStatusTokenSummary:Bool {statusPanel.showTokenSummary ?? true}
    @discardableResult func moveStatusCard(id:String,before target:String)->Bool {
        guard id != target,let index=statusPanel.cards.firstIndex(where:{$0.id==id}),statusPanel.cards.contains(where:{$0.id==target}) else{return false}
        var cards=statusPanel.cards
        let item=cards.remove(at:index)
        let destination=cards.firstIndex(where:{$0.id==target})!
        cards.insert(item,at:destination);statusPanel.cards=cards;return true
    }
    var retainedSensorReferences:[MenuSensorReference] {Array(Set(effectiveMenuComponents.compactMap(\.sensor)+statusPanel.cards.compactMap(\.sensor)))}
    @discardableResult func addStatusCard(_ source:StatusCardSource)->Bool {
        guard source.isValid,statusPanel.cards.count<StatusPanelConfiguration.limit,!statusPanel.cards.contains(source) else{return false}
        if let ref=source.sensor,!menuSensorOptions.contains(where:{$0.reference==ref}) {return false}
        statusPanel.cards.append(source);return true
    }
    func projectedStatusCards(_ id:String,on target:StatusCardSource?)->[StatusCardSource]? {
        var cards=statusPanel.cards
        guard target==nil || cards.contains(where:{$0==target}) else{return nil}
        if let index=cards.firstIndex(where:{$0.id==id}) {
            let destination=target.flatMap{cards.firstIndex(of:$0)} ?? cards.count-1
            guard index != destination else{return nil}
            let item=cards.remove(at:index)
            cards.insert(item,at:destination)
        } else {
            guard cards.count<StatusPanelConfiguration.limit,
                  let kind=MetricKind.allCases.first(where:{StatusCardSource.metric($0).id==id}) else{return nil}
            cards.insert(.metric(kind),at:target.flatMap{cards.firstIndex(of:$0)} ?? cards.count)
        }
        return cards
    }
    @discardableResult func placeStatusCard(_ id:String,on target:StatusCardSource?)->Bool {
        guard let cards=projectedStatusCards(id,on:target) else{return false}
        statusPanel.cards=cards
        return true
    }
    func removeStatusCard(_ source:StatusCardSource) {
        guard statusPanel.cards.count>1 else{return}
        statusPanel.cards.removeAll{$0==source}
    }
    func moveStatusCard(_ source:StatusCardSource,by offset:Int) {
        guard let index=statusPanel.cards.firstIndex(of:source),statusPanel.cards.indices.contains(index+offset) else{return}
        statusPanel.cards.swapAt(index,index+offset)
    }
}

enum StatusCardLayout {
    // Header, toolbar, space between sections and outer insets.
    static let chromeHeight:CGFloat=114
    static let tileHeight:CGFloat=96
    static let wideHeight:CGFloat=58
    static let spacing:CGFloat=8
    static func height(count:Int)->CGFloat {
        let rows=(count+1)/2
        return CGFloat(count/2)*tileHeight+(count.isMultiple(of:2) ? 0:wideHeight)+CGFloat(max(0,rows-1))*spacing
    }
}

struct StatusMetricCard:View {
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var metrics:MetricHistoryStore
    @ObservedObject var sensors:SensorHistoryStore
    let source:StatusCardSource
    let wide:Bool
    let onOpen:(()->Void)?
    @State private var hovered=false
    init(model:AppModel,source:StatusCardSource,wide:Bool=false,onOpen:(()->Void)?) {
        self.model=model;readings=model.readings;metrics=model.metricHistory;sensors=model.sensorHistory;self.source=source;self.wide=wide;self.onOpen=onOpen
    }
    private var accent:Color {
        switch source {
        case .metric(let kind):return MonitorAppearance.color(kind)
        case .sensor(let ref):return MonitorAppearance.sensorColor(ref.kind)
        }
    }
    private var full:[MetricPoint] {source.points(model,minutes:model.statusMinutes)}
    private var end:Date {source.sensor == nil ? metrics.end:sensors.end}
    private var runs:[CPULoadRun] {MetricWarningBands.runs(full,kind:source.warningKind,enabled:model.menuCPUWarnings,budget:80)}
    private var level:CPULoadLevel {MetricWarningBands.current(source.value(readings),points:full,at:end,kind:source.warningKind,enabled:model.menuCPUWarnings)}
    private var scale:ClosedRange<Double> {
        if case .metric(let kind)=source,let sensor=kind.gpuSensorKind {
            return sensorTrendScale(full,kind:sensor)
        }
        if let sensor=source.sensor?.kind,[HardwareSensorKind.frequency,.memory,.illuminance].contains(sensor) {
            return sensorTrendScale(full,kind:sensor)
        }
        let values=full.compactMap(\.value)+[source.value(readings)].compactMap{$0}
        return min(0,values.min() ?? 0)...max(source.upper,values.max() ?? 0)
    }
    private var cardDescription:String {
        let value=source.displayText(source.value(readings))
        let warning=level > .normal ? " · "+L(MetricWarningBands.title(level,kind:source.warningKind)):""
        return source.title(model)+" · "+value+warning+" · "+L(source.sensor == nil ? "指标详情":"查看完整读数")
    }
    var body:some View {
        Button {onOpen?()} label:{
            Group {
                if wide {
                    HStack(spacing:12) {
                        reading
                        graph.frame(minWidth:48,maxWidth:96).frame(height:26)
                        if onOpen != nil {OverviewChevron()}
                    }
                } else {
                    let display=source.display(source.value(readings))
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:5) {
                            AppGlyph(source.symbol,tint:accent,size:16)
                            Text(source.compactTitle(model)).font(AppTypography.caption.weight(.medium))
                                .foregroundColor(Palette.secondaryText).lineLimit(1).minimumScaleFactor(0.85)
                            Spacer(minLength:1)
                            if onOpen != nil {OverviewChevron()}
                        }
                        HStack(spacing:6) {
                            MetricValue(value:display.value,unit:display.unit,size:source.isNetwork ? 21:24,unitSize:11,
                                        foreground:level.readingColor())
                            Spacer(minLength:0)
                            if case .metric(let kind)=source,[MetricKind.cpuUsage,.memory,.battery].contains(kind),
                               let percent=source.value(readings) {
                                ResourceRing(symbol:source.symbol,percent:percent,tint:level.readingColor(normal:accent),size:23)
                                    .padding(.trailing,2)
                            }
                        }
                        graph.frame(height:20)
                    }
                }
            }.padding(.horizontal,12).padding(.vertical,10)
                .frame(minWidth:0,maxWidth:.infinity,alignment:.leading).frame(height:wide ? StatusCardLayout.wideHeight:StatusCardLayout.tileHeight)
                .modifier(NeutralPanelSurface(radius:12,hovered:hovered))
                .contentShape(RoundedRectangle(cornerRadius:12,style:.continuous))
        }.buttonStyle(.plain).onHover{hovered=$0}
            .help(cardDescription)
            .accessibilityElement(children:.ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(cardDescription)
    }
    private var reading:some View {
        let display=source.display(source.value(readings))
        let title=source.compactTitle(model)
        return HStack(alignment:.firstTextBaseline,spacing:5) {
            AppGlyph(source.symbol,tint:accent,size:16).alignmentGuide(.firstTextBaseline){$0.height-4}
            Text(title).font(.system(size:11,weight:.medium)).foregroundColor(Palette.secondaryText).lineLimit(1).minimumScaleFactor(0.9)
            Spacer(minLength:2)
            MetricValue(value:display.value,unit:display.unit,size:source.isNetwork ? 18:21,unitSize:10,foreground:level.readingColor())
                .fixedSize(horizontal:true,vertical:false)
        }
    }
    @ViewBuilder private var graph:some View {
        MetricPlotView(series:MetricPlotView.metricSeries(runs,normal:accent,filled:true),xRange:end.addingTimeInterval(-Double(model.statusMinutes*60)).timeIntervalSince1970...end.timeIntervalSince1970,yRange:scale)
            .allowsHitTesting(false).accessibilityHidden(true)

    }

}
