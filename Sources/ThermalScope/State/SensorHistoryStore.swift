import SwiftUI
import ThermalCore

/// Only the serial queue accesses the files or the pending restore result.
private final class SensorHistoryFile: @unchecked Sendable {
    private let queue = DispatchQueue(label:"local.showmac.hourly-sensors",qos:.utility)
    private let url:URL
    private var checkpoint:URL {url.appendingPathExtension("current")}
    private var restored:HourlySensors?
    private var savedHour:Int64?
    private var lastFullSave:Date?

    init(url:URL) {self.url=url}

    func load(ready:@escaping @MainActor @Sendable ()->Void) {
        queue.async { [self] in
            do {
                var data=try read(url)
                data.restoreCheckpoint(try read(checkpoint))
                data.prune()
                restored=data
            } catch {
                // A damaged or newer archive must not be overwritten.
                restored=nil
            }
            DispatchQueue.main.async(execute:ready)
        }
    }

    func takeRestoredHistory()->HourlySensors? {
        queue.sync {
            defer {restored=nil}
            return restored
        }
    }

    private func read(_ file:URL)throws->HourlySensors {
        guard FileManager.default.fileExists(atPath:file.path) else{return HourlySensors()}
        let size=try file.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard size<=128*1024*1024 else{throw ScopeError.message("历史记录文件过大")}
        let archive=try JSONDecoder().decode(HourlySensors.Archive.self,from:Data(contentsOf:file))
        return try HourlySensors(archive:archive)
    }

    // Only the open UTC hour changes between minute checkpoints. Commit all
    // buckets at the first save, on rollover and before normal termination.
    func save(_ data:HourlySensors,at date:Date,final:Bool) {
        queue.async { [self] in
            do {
                if date==lastFullSave {return}
                let hour=HourlySensors.hour(date)
                try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
                if savedHour != hour || final {
                    try JSONEncoder().encode(data.archive).write(to:url,options:.atomic)
                    savedHour=hour
                    lastFullSave=date
                    try? FileManager.default.removeItem(at:checkpoint)
                } else {
                    try JSONEncoder().encode(data.archive(forHour:hour)).write(to:checkpoint,options:.atomic)
                }
            } catch {
                savedHour=nil // Retry the full archive on the next save.
                NSLog("ShowMac sensor history save failed: %@",error.localizedDescription)
            }
        }
        if final {queue.sync {}}
    }
}

@MainActor final class SensorHistoryStore:ObservableObject {
    @Published private(set) var revision=0
    private var history=CommonSensorHistory()
    private var menuHistories:[String:MetricHistory]=[:]
    private var hourly=HourlySensors()
    private var file:SensorHistoryFile?
    private var pending:[Snapshot]?
    private var lastHourlySave = -Double.infinity
    private var lastHour:Int64?
    private var terminateObserver:NSObjectProtocol?
    var onRestore:(()->Void)?

    var readings:[CommonSensorReading] {history.readings}
    var end:Date {history.end ?? Date()}
    var isPersistent:Bool {file != nil}

    init(persistent:Bool=true,fileURL:URL?=nil) {
        let checking=CommandLine.arguments.dropFirst().contains{$0.hasSuffix("-check")}
            || ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"]=="1"
        guard persistent, !checking || fileURL != nil,
              let url=fileURL ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?
                .appendingPathComponent("ThermalScope/HourlySensors-v1.json") else{return}
        pending=[]
        file=SensorHistoryFile(url:url)
        file?.load { [weak self] in self?.finishLoading() }
        terminateObserver=NotificationCenter.default.addObserver(forName:NSApplication.willTerminateNotification,object:nil,queue:.main) { [weak self] _ in
            MainActor.assumeIsolated {self?.shutdown()}
        }
    }

    deinit {
        if let observer=terminateObserver { NotificationCenter.default.removeObserver(observer) }
    }

    /// During normal startup this runs after the read completes. Only shutdown
    /// and explicit persistence tests need to wait for an outstanding read.
    func finishLoading() {
        guard let pending,let file else{return}
        self.pending=nil
        guard let restored=file.takeRestoredHistory() else {
            self.file=nil
            NSLog("ShowMac could not read the sensor history. Preserving the original files.")
            return
        }
        hourly=restored
        for sample in pending {hourly.record(sample)}
        if !hourly.series.isEmpty {
            resumeVisualUpdates()
            onRestore?()
        }
    }

    func shutdown() {
        finishLoading()
        if let date=history.end {file?.save(hourly,at:date,final:true)}
        file=nil
    }

    func record(_ sample:Snapshot,menuSensors:[MenuSensorReference]=[],publish:Bool=true) {
        let date=sample.date
        guard abs(date.timeIntervalSince1970)<10_000_000_000,history.end.map({date>$0}) ?? true else{return}
        let rows=SensorInventory.readings(sample)
        let common=SensorCatalog.common(rows,platform:.current)
        history.record(common,at:date)
        pending?.append(sample)
        let hour=HourlySensors.hour(date)
        let rollover=hour != lastHour
        if rollover {hourly.prune(now:date);lastHour=hour}
        hourly.record(rows,common:common,at:date)
        let now=ProcessInfo.processInfo.systemUptime
        if let file,pending==nil,rollover || now-lastHourlySave>=60 {
            file.save(hourly,at:date,final:false)
            lastHourlySave=now
        }
        let selected=Set(menuSensors.filter{!$0.isCommon && $0.isValid})
        let ids=Set(selected.map(\.id))
        menuHistories=menuHistories.filter{ids.contains($0.key)}
        if !selected.isEmpty {
            let values=Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0)})
            for sensor in selected {
                var series=menuHistories[sensor.id] ?? MetricHistory(allowsNegativeValues:sensor.kind == .power || sensor.kind == .current)
                series.append(values[sensor.id]?.value,at:date)
                menuHistories[sensor.id]=series
            }
        }
        if publish {resumeVisualUpdates()}
    }

    func hourlyPoints(for id:String,minutes:Int)->[MetricPoint] {
        hourly.points(for:id,minutes:minutes,ending:end)
    }
    func points(for id:String,minutes:Int)->[MetricPoint] {
        if minutes>30 {return hourlyPoints(for:HourlySensors.commonID(id),minutes:minutes)}
        return history.points(for:id,minutes:minutes)
    }
    func menuPoints(for sensor:MenuSensorReference)->[MetricPoint] {
        points(for:sensor,minutes:2)
    }
    func points(for sensor:MenuSensorReference,minutes:Int)->[MetricPoint] {
        guard sensor.isValid else{return []}
        if sensor.isCommon {return points(for:sensor.key,minutes:minutes)}
        if minutes>30 {return hourlyPoints(for:sensor.id,minutes:minutes)}
        return menuHistories[sensor.id]?.window(ending:end,seconds:Double(max(1,min(30,minutes)))*60) ?? []
    }
    func resumeVisualUpdates(){revision &+= 1}
}
