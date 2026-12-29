import SwiftUI
import ThermalCore
import Darwin

/// Only the serial queue accesses the files or the pending restore result.
private final class SensorHistoryFile: @unchecked Sendable {
    private let queue = DispatchQueue(label:"local.showmac.hourly-sensors",qos:.utility)
    private let url:URL
    private var checkpoint:URL {url.appendingPathExtension("current")}
    struct Restore {
        var data=HourlySensors()
        var writable=true
        var issue:String?
        mutating func disableSaving() {
            writable=false
            issue="历史记录无法读取，原文件已保留；本次数据暂未保存。"
        }
    }
    private var restored=Restore()
    private var savedHour:Int64?
    private var lastFullSave:Date?
    private struct Revision:Equatable {
        let device:dev_t,inode:ino_t,size:off_t,seconds:Int,nanos:Int
    }
    private struct ChangedArchive:Error {}
    private var mainRevision:Revision?
    private var checkpointRevision:Revision?
    private var stopped=false
    var savingStopped:Bool {queue.sync{stopped}}

    // Only ENOENT means that a new archive may be created. Never adopt a
    // symlink, a directory, or an unrecognised replacement at a known path.
    private func revision(_ file:URL)throws->Revision? {
        var s=stat()
        guard lstat(file.path,&s)==0 else {
            if errno==ENOENT {return nil}
            throw ChangedArchive()
        }
        guard s.st_mode & S_IFMT == S_IFREG,s.st_nlink==1,s.st_uid==getuid(),
              s.st_flags & UInt32(SF_DATALESS)==0 else{throw ChangedArchive()}
        return Revision(device:s.st_dev,inode:s.st_ino,size:s.st_size,
                        seconds:s.st_ctimespec.tv_sec,nanos:s.st_ctimespec.tv_nsec)
    }

    private func checkRevisions()throws {
        guard try revision(url)==mainRevision,try revision(checkpoint)==checkpointRevision else{throw ChangedArchive()}
    }

    init(url:URL) {self.url=url}

    func load(ready:@escaping @MainActor @Sendable ()->Void) {
        queue.async { [self] in
            do {
                mainRevision=try revision(url)
                restored.data=try read(url,expected:mainRevision)
                checkpointRevision=try revision(checkpoint)
                do {
                    restored.data.restoreCheckpoint(try read(checkpoint,expected:checkpointRevision))
                } catch is DecodingError {
                    // Resume saving only after preserving the damaged checkpoint.
                    let backup=checkpoint.appendingPathExtension("damaged-"+UUID().uuidString)
                    try checkRevisions()
                    try FileManager.default.moveItem(at:checkpoint,to:backup)
                    checkpointRevision=nil
                    restored.issue="传感器历史的临时记录已损坏，已保留原文件并从主存档恢复。"
                }
            } catch {
                // Keep any readable main archive, but never replace an unreadable
                // main file, a newer version or a checkpoint we couldn't preserve.
                restored.disableSaving()
            }
            restored.data.prune()
            DispatchQueue.main.async(execute:ready)
        }
    }

    func takeRestoredHistory()->Restore {
        queue.sync {
            defer {restored=Restore()}
            return restored
        }
    }

    private func read(_ file:URL,expected:Revision?)throws->HourlySensors {
        guard let expected else{return HourlySensors()}
        guard expected.size<=128*1024*1024 else{throw ScopeError.message("历史记录文件过大")}
        let bytes=try Data(contentsOf:file)
        guard try revision(file)==expected else{throw ChangedArchive()}
        do {
            let archive=try JSONDecoder().decode(HourlySensors.Archive.self,from:bytes)
            return try HourlySensors(archive:archive)
        } catch let error as DecodingError {
            struct Header:Decodable {let version:Int}
            if let header=try? JSONDecoder().decode(Header.self,from:bytes),header.version != 1 {
                throw ScopeError.message("小时聚合历史版本不兼容")
            }
            throw error
        }
    }

    // Only the open UTC hour changes between minute checkpoints. Commit all
    // buckets at the first save, on rollover and before normal termination.
    func save(_ data:HourlySensors,at date:Date,final:Bool,conflict:@escaping @MainActor @Sendable ()->Void) {
        queue.async { [self] in
            do {
                if stopped || date==lastFullSave {return}
                let hour=HourlySensors.hour(date)
                try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
                let full=savedHour != hour || final
                let bytes=try JSONEncoder().encode(full ? data.archive:data.archive(forHour:hour))
                try checkRevisions()
                if full {
                    try bytes.write(to:url,options:.atomic)
                    mainRevision=try revision(url)
                    savedHour=hour
                    lastFullSave=date
                    if checkpointRevision != nil {
                        try checkRevisions()
                        // Never recursively remove something at this path.
                        guard unlink(checkpoint.path)==0 else{throw ChangedArchive()}
                        checkpointRevision=nil
                    }
                } else {
                    try bytes.write(to:checkpoint,options:.atomic)
                    checkpointRevision=try revision(checkpoint)
                }
            } catch is ChangedArchive {
                stopped=true
                DispatchQueue.main.async(execute:conflict)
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
    @Published private(set) var storageIssue:String?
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
        let restored=file.takeRestoredHistory()
        if !restored.writable {self.file=nil}
        storageIssue=restored.issue
        hourly=restored.data
        for sample in pending {hourly.record(sample)}
        if !hourly.series.isEmpty {
            resumeVisualUpdates()
            onRestore?()
        }
    }

    func shutdown() {
        finishLoading()
        if let date=history.end,let file {
            file.save(hourly,at:date,final:true){[weak self] in self?.stopSaving()}
            if file.savingStopped {stopSaving()}
        }
        file=nil
    }

    private func stopSaving() {
        storageIssue="传感器历史文件已在外部更改，已暂停保存并保留原文件。"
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
            file.save(hourly,at:date,final:false){[weak self] in self?.stopSaving()}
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
