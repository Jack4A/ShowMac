import SwiftUI
import ThermalCore

@MainActor final class SensorHistoryStore:ObservableObject {
    @Published private(set) var revision=0
    private var history=CommonSensorHistory()
    private var menuHistories:[String:MetricHistory]=[:]
    private var menuEnd:Date?
    private var hourly=HourlySensors()
    private var lastHourlySave:TimeInterval = 0
    private var hourlyURL:URL? = nil
    private var terminateObserver:NSObjectProtocol?

    var readings:[CommonSensorReading] {history.readings}
    var end:Date {history.end ?? Date()}

    init() {
        if let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first {
            let directory=base.appendingPathComponent("ThermalScope",isDirectory:true)
            try? FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            let url=directory.appendingPathComponent("HourlySensors-v1.json")
            hourlyURL=url
            if let data=try? Data(contentsOf:url),
               let archive=try? JSONDecoder().decode(HourlySensors.Archive.self,from:data),
               let restored=try? HourlySensors(archive:archive) {
                hourly=restored
                hourly.prune()
            }
        }
        // Flush on app quit so the last partial bucket is preserved.
        terminateObserver=NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main) { [weak self] _ in
            Task { @MainActor in self?.flushHourly() }
        }
    }
    deinit {
        if let observer=terminateObserver { NotificationCenter.default.removeObserver(observer) }
    }

    private func flushHourly() {
        guard let url=hourlyURL else{return}
        hourly.prune()
        if let data=try? JSONEncoder().encode(hourly.archive) {
            try? data.write(to:url,options:.atomic)
        }
        lastHourlySave=ProcessInfo.processInfo.systemUptime
    }

    func record(_ sample:Snapshot,menuSensors:[MenuSensorReference]=[],publish:Bool=true) {
        history.record(sample,platform:SensorNamingPlatform.current)
        // Always aggregate into the persistent hourly store so long-range charts
        // have data across app relaunches. Hourly buckets are cheap to update.
        hourly.record(sample)
        let now=ProcessInfo.processInfo.systemUptime
        if now-lastHourlySave>=60 { flushHourly() }
        if sample.date.timeIntervalSince1970.isFinite,menuEnd.map({sample.date>$0}) ?? true {
            let selected=Set(menuSensors.filter{!$0.isCommon && $0.isValid})
            let ids=Set(selected.map(\.id))
            menuHistories=menuHistories.filter{ids.contains($0.key)}
            let values=Dictionary(uniqueKeysWithValues:SensorInventory.readings(sample).map{($0.id,$0)})
            for sensor in selected {
                var series=menuHistories[sensor.id] ?? MetricHistory(allowsNegativeValues:sensor.kind == .power || sensor.kind == .current)
                series.append(values[sensor.id]?.value,at:sample.date)
                menuHistories[sensor.id]=series
            }
            menuEnd=sample.date
        }
        if publish {resumeVisualUpdates()}
    }
    func points(for id:String,minutes:Int)->[MetricPoint] {
        // Common sensor charts: long ranges fall back to any hourly series whose
        // individual member key contributed to this aggregate; if none is known
        // we keep the in-memory window (accurate but bounded to 30 minutes).
        if minutes>30 {
            return hourly.points(for:"temperature:"+id,minutes:minutes,ending:hourly.extent(for:"temperature:"+id)?.last)
        }
        return history.points(for:id,minutes:minutes)
    }
    func menuPoints(for sensor:MenuSensorReference)->[MetricPoint] {
        points(for:sensor,minutes:2)
    }
    func points(for sensor:MenuSensorReference,minutes:Int)->[MetricPoint] {
        // Long-range (1h/24h/7d/30d) queries go through the persisted hourly
        // aggregates; short ranges keep the high-resolution in-memory history.
        if minutes>30,let id=sensor.inventoryID {
            let ending=hourly.extent(for:id)?.last
            return hourly.points(for:id,minutes:minutes,ending:ending)
        }
        if sensor.isCommon {return history.points(for:sensor.key,minutes:minutes)}
        return menuHistories[sensor.id]?.window(ending:menuEnd ?? end,seconds:Double(max(1,min(30,minutes)))*60) ?? []
    }
    func resumeVisualUpdates(){revision &+= 1}
}

private extension MenuSensorReference {
    /// The SensorInventory identifier ('kind:key') used by HourlySensors.
    /// Common sensor aggregates do not have a single backing hw reading, so
    /// we only use long-range hourly series for raw hardware sensor rows.
    var inventoryID:String? {
        guard isValid,!isCommon else { return nil }
        return kind.rawValue+":"+key
    }
}
