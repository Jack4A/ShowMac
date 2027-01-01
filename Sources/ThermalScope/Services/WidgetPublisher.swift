import Foundation
import WidgetKit
import ThermalCore
import WidgetShared

@MainActor final class WidgetPublisher:ObservableObject {
    @Published private(set) var lastPublished:Date?
    @Published private(set) var error:String?
    @Published private(set) var layouts=WidgetLayouts()
    private let preferences:UserDefaults?
    private static let layoutsKey="widgetLayouts"
    private let queue=DispatchQueue(label:"local.thermalscope.widget-snapshot",qos:.utility)
    // Packaged UI checks carry the normal bundle ID. Their simulated fan scenes
    // must never replace the live WidgetKit snapshot, even during shutdown.
    let enabled = !CommandLine.arguments.contains("--ui-check")
        && ["local.jack.ThermalScope","com.jackjohn.showmac"].contains(Bundle.main.bundleIdentifier ?? "")
    private var schedule=WidgetPublishSchedule()
    private var last:WidgetSnapshot?
    var tokenMetrics:(usage:Bool,quota:Bool) {
        guard enabled else{return (false,false)}
        let metrics=WidgetCardSize.allCases.flatMap{layouts[$0].metrics}
        return (metrics.contains(.tokens),metrics.contains(.tokenQuota))
    }

    init(preferences:UserDefaults?=nil) {
        self.preferences=preferences ?? (enabled ? .standard:nil)
        if let data=self.preferences?.data(forKey:Self.layoutsKey),
           let saved=try? JSONDecoder().decode(WidgetLayouts.self,from:data) {layouts=saved}
    }

    static func snapshot(_ sample:Snapshot,mode:String,language:String,history:MetricHistoryStore?=nil,
                         readings:LiveReadings?=nil,model:AppModel?=nil,layouts:WidgetLayouts=WidgetLayouts())->WidgetSnapshot {
        let selected=Set(WidgetCardSize.allCases.flatMap{layouts[$0].metrics})
        var trends:[String:[WidgetPoint]]=[:]
        if let history {
            for kind in selected {
                guard let source=MetricKind(rawValue:kind.rawValue) else{continue}
                trends[kind.rawValue]=MetricPlot.decimated(history.points(source,minutes:5),budget:48).map{WidgetPoint(date:$0.date,value:$0.value,segment:$0.segment)}
            }
        }
        func extra(_ kind:WidgetMetric)->Double? {
            guard selected.contains(kind),let source=MetricKind(rawValue:kind.rawValue) else{return nil}
            return readings?.value(source)
        }
        // Export only the aggregates explicitly selected for the desktop.
        var usage:WidgetTokenUsage?
        var allowance:WidgetAllowance?
        if let model,model.tokens.enabled {
            let now=Date()
            if selected.contains(.tokens),let report=model.tokens.recordedUsage(at:now) {
                usage=WidgetTokenUsage(total:report.counts.total,hourly:report.buckets.filter{$0.interval.start<=now}.map{$0.counts.total})
            }
            if selected.contains(.tokenQuota) {
                let pinned=model.effectiveMenuComponents.first{$0.metric == .tokenQuota}?.token
                let group=model.tokens.quotaGroups(preferred:pinned,at:now).first{!$0.isBudget}
                let rows=group?.rows ?? []
                let primary=rows.first{$0.id==pinned?.quotaID} ?? rows.max{$0.usedPercent<$1.usedPercent}
                if let row=primary,let remaining=row.remaining(at:now) {
                    let expiry=min(row.resetsAt ?? .distantFuture,row.observedAt.addingTimeInterval(900))
                    let title=AgentProviderArtwork.title(row.provider)+" "+QuotaFormat.window(row,compact:true)
                    // Gallery samples have a fixed clock. Match the remaining lifetime to that clock.
                    let end=model.isFanControlPreview ? sample.date.addingTimeInterval(expiry.timeIntervalSince(now)):expiry
                    allowance=WidgetAllowance(title:title,remaining:remaining,expiresAt:end)
                }
            }
        }
        let turbo=sample.turbo == .disabledDriverLoaded ? "已关闭":(sample.turbo == .driverNotLoaded ? "允许开启":"未知")
        return WidgetSnapshot(date:sample.date,cpuTemperature:sample.temperature(.cpu),gpuTemperature:sample.temperature(.gpu),storageTemperature:sample.temperature(.storage),cpuUsage:sample.cpuUsage,fans:sample.fans.map{WidgetFan(id:$0.id,rpm:$0.rpm,maximum:$0.maximum,manual:$0.manual)},mode:mode,turbo:turbo,language:language,trends:trends,
                              memory:extra(.memory),battery:extra(.battery),
                              batteryRuntime:selected.contains(.batteryRuntime) ? readings?.batteryRuntime?.compactReading:nil,
                              download:extra(.download),upload:extra(.upload),power:selected.contains(.power) ? sample.systemWatts:nil,
                              tokens:usage,allowance:allowance,layouts:layouts)
    }

    func save(_ updated:WidgetLayouts,model:AppModel) {
        guard layouts != updated || error != nil else{return}
        layouts=updated
        model.updateTokenDemand()
        do {try preferences?.set(JSONEncoder().encode(updated),forKey:Self.layoutsKey)}
        catch {self.error=error.localizedDescription;return}
        guard enabled else{return}
        // A user edit should request a fresh timeline even within a sample interval.
        // Before the first reading, record() will publish the new layout on startup.
        guard let sample=model.readings.snapshot else{return}
        publish(Self.snapshot(sample,mode:model.coolingStatus,language:AppLocalization.shared.resolvedLanguage,
                              history:model.metricHistory,readings:model.readings,model:model,layouts:updated),reload:true)
    }

    func record(_ sample:Snapshot,mode:String,language:String,history:MetricHistoryStore,readings:LiveReadings,model:AppModel) {
        guard enabled else{return}
        var state=mode+"|"+sample.turbo.rawValue+"|"+language
        if WidgetCardSize.allCases.contains(where:{layouts[$0].metrics.contains(.batteryRuntime)}) {
            // Ask for a reload on power transitions, not on every change in minutes.
            switch readings.batteryRuntime {
            case .sampling:state+="|sampling"
            case .estimate:state+="|estimate"
            case nil:state+="|unavailable"
            }
        }
        let decision=schedule.receive(date:sample.date,state:state)
        guard decision.write else{return}
        publish(Self.snapshot(sample,mode:mode,language:language,history:history,readings:readings,model:model,layouts:layouts),reload:decision.reload)
    }

    func tokensChanged(_ model:AppModel) {
        guard enabled,let sample=model.readings.snapshot,WidgetCardSize.allCases.contains(where:{
            let metrics=layouts[$0].metrics
            return metrics.contains(.tokens) || metrics.contains(.tokenQuota)
        }) else{return}
        let updated=Self.snapshot(sample,mode:model.coolingStatus,language:AppLocalization.shared.resolvedLanguage,
                                  history:model.metricHistory,readings:model.readings,model:model,layouts:layouts)
        guard updated.tokens != last?.tokens || updated.allowance != last?.allowance else{return}
        let availabilityChanged=(last?.tokens==nil) != (updated.tokens==nil) || (last?.allowance==nil) != (updated.allowance==nil)
        publish(updated,reload:availabilityChanged)
    }

    private func publish(_ snapshot:WidgetSnapshot,reload:Bool) {
        last=snapshot
        queue.async {[weak self] in
            do {
                try WidgetStorage.write(snapshot)
                if reload {WidgetCenter.shared.reloadTimelines(ofKind:WidgetStorage.kind)}
                DispatchQueue.main.async {self?.lastPublished=snapshot.date;self?.error=nil}
            } catch {let text=error.localizedDescription;DispatchQueue.main.async {self?.error=text}}
        }
    }
    // Old versions mark their last sample paused during termination, potentially
    // after this process published its first live sample. Give the next reading
    // the same write and timeline reload priority as a fresh launch.
    func previousInstanceExited() {
        schedule=WidgetPublishSchedule()
    }

    func shutdown() {
        guard enabled,var snapshot=last else{return}
        snapshot.running=false
        queue.sync {
            // A replacement process may already own a newer snapshot.
            if let current=WidgetStorage.read(),current.date>snapshot.date {return}
            try? WidgetStorage.write(snapshot)
            WidgetCenter.shared.reloadTimelines(ofKind:WidgetStorage.kind)
        }
    }
}
