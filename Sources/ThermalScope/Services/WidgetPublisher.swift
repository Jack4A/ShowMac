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

    init(preferences:UserDefaults?=nil) {
        self.preferences=preferences ?? (enabled ? .standard:nil)
        if let data=self.preferences?.data(forKey:Self.layoutsKey),
           let saved=try? JSONDecoder().decode(WidgetLayouts.self,from:data) {layouts=saved}
    }

    static func snapshot(_ sample:Snapshot,mode:String,language:String,history:MetricHistoryStore?=nil,
                         readings:LiveReadings?=nil,layouts:WidgetLayouts=WidgetLayouts())->WidgetSnapshot {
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
        let turbo=sample.turbo == .disabledDriverLoaded ? "已关闭":(sample.turbo == .driverNotLoaded ? "允许开启":"未知")
        return WidgetSnapshot(date:sample.date,cpuTemperature:sample.temperature(.cpu),gpuTemperature:sample.temperature(.gpu),storageTemperature:sample.temperature(.storage),cpuUsage:sample.cpuUsage,fans:sample.fans.map{WidgetFan(id:$0.id,rpm:$0.rpm,maximum:$0.maximum,manual:$0.manual)},mode:mode,turbo:turbo,language:language,trends:trends,
                              memory:extra(.memory),battery:extra(.battery),download:extra(.download),upload:extra(.upload),layouts:layouts)
    }

    func save(_ updated:WidgetLayouts,model:AppModel) {
        guard layouts != updated || error != nil else{return}
        layouts=updated
        do {try preferences?.set(JSONEncoder().encode(updated),forKey:Self.layoutsKey)}
        catch {self.error=error.localizedDescription;return}
        guard enabled else{return}
        // A user edit should request a fresh timeline even within a sample interval.
        // Before the first reading, record() will publish the new layout on startup.
        guard let sample=model.readings.snapshot else{return}
        publish(Self.snapshot(sample,mode:model.coolingStatus,language:AppLocalization.shared.resolvedLanguage,
                              history:model.metricHistory,readings:model.readings,layouts:updated),reload:true)
    }

    func record(_ sample:Snapshot,mode:String,language:String,history:MetricHistoryStore,readings:LiveReadings) {
        guard enabled else{return}
        let state=mode+"|"+sample.turbo.rawValue+"|"+language
        let decision=schedule.receive(date:sample.date,state:state)
        guard decision.write else{return}
        publish(Self.snapshot(sample,mode:mode,language:language,history:history,readings:readings,layouts:layouts),reload:decision.reload)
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
