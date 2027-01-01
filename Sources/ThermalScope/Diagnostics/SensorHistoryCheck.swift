import Foundation
import ThermalCore

/// Exercise the same stores used by the cards, menu and detail charts. Only
/// the explicitly supplied temporary URL may be written in diagnostic mode.
@MainActor enum SensorHistoryCheck {
    static func run(in directory:URL)throws {
        guard !SensorHistoryStore().isPersistent else{throw ScopeError.message("Diagnostics enabled sensor persistence")}
        let file=directory.appendingPathComponent("sensors.json")
        let hour=HourlySensors.hour(Date())-1
        let start=Date(timeIntervalSince1970:Double(hour)*3600+120)
        let prior=start.addingTimeInterval(-7200)
        let writer=SensorHistoryStore(fileURL:file)
        writer.record(sample(prior,40))
        writer.record(sample(start,60))
        writer.shutdown()

        // Simulate a crash after the minute checkpoint, then receive a new
        // sample before asynchronous restoration has finished.
        var checkpoint=HourlySensors()
        checkpoint.record(sample(start,60))
        checkpoint.record(sample(start.addingTimeInterval(5),70))
        let current=file.appendingPathExtension("current")
        try JSONEncoder().encode(checkpoint.archive(forHour:hour)).write(to:current,options:.atomic)
        let next=SensorHistoryStore(fileURL:file)
        let last=sample(start.addingTimeInterval(10),80)
        next.record(last)
        next.record(last)
        next.shutdown()
        guard !FileManager.default.fileExists(atPath:current.path) else{throw ScopeError.message("Stale sensor checkpoint")}

        let store=SensorHistoryStore(fileURL:file)
        store.finishLoading()
        defer {store.shutdown()}
        let metrics=MetricHistoryStore(sensorHistory:store)
        let timeline=TemperatureTimelineStore(history:store)
        let end=sample(start.addingTimeInterval(15),90)
        let cpu=MenuSensorReference(key:"cpu",kind:.temperature,isCommon:true)
        let gpu=MenuSensorReference(key:"CG0Q",kind:.frequency)
        metrics.record(end,telemetry:nil,menuSensors:[gpu],publish:false)
        timeline.append(end,mode:"Test")
        guard store.points(for:cpu,minutes:30).compactMap(\.value)==[90],
              store.points(for:gpu,minutes:30).compactMap(\.value)==[900],
              metrics.points(.gpuClock,minutes:30).compactMap(\.value)==[900],
              !MetricKind.cpuUsage.allowsHourly,!MetricKind.download.allowsHourly,
              !MetricKind.memory.allowsHourly,!MetricKind.battery.allowsHourly else {
            throw ScopeError.message("Live session and hourly ranges were mixed")
        }
        for range in [TrendRange.hour,.day,.week,.month] {
            let minutes=range.minutes
            let expected:[Double]=range == .hour ? [75]:[40,75]
            timeline.range=range
            let points=store.points(for:"cpu",minutes:minutes).filter{$0.value != nil}
            guard points.compactMap(\.value)==expected,
                  range == .hour || points.first?.segment != points.last?.segment,
                  timeline.fullPoints.map(\.temperature)==expected,
                  store.points(for:cpu,minutes:minutes).compactMap(\.value)==expected,
                  store.points(for:"fan:F0Ac",minutes:minutes).compactMap(\.value)==expected.map({_ in 0.0}),
                  store.points(for:"power:PSTR",minutes:minutes).compactMap(\.value)==expected,
                  store.points(for:gpu,minutes:minutes).compactMap(\.value)==expected.map({$0*10}),
                  metrics.points(.fan,minutes:minutes).compactMap(\.value)==expected.map({_ in 0.0}),
                  metrics.points(.gpuMemory,minutes:minutes).compactMap(\.value)==expected.map({$0*2}),
                  metrics.points(.gpuClock,minutes:minutes).compactMap(\.value)==expected.map({$0*10}) else {
                throw ScopeError.message("Sensor history did not survive restart for \(minutes) minutes")
            }
        }
        let spaced=[0,1,3].map {offset in
            MetricPoint(date:start.addingTimeInterval(Double(offset)*3600),value:50,segment:0)
        }
        guard MetricWarningBands.runs(spaced,kind:.cpuTemperature,hourly:true).map({$0.points.count})==[2,1],
              MetricWarningBands.runs(spaced,kind:.cpuTemperature).count==3 else {
            throw ScopeError.message("Temperature warning colors changed chart continuity")
        }
        try checkDamagedHistory(in:directory,at:start)
        try checkChangedHistory(in:directory,at:start)
        try checkBattery(at:start)
        print("PASS: sensor history restart, checkpoint recovery, live and archived charts, power-source transitions and diagnostic isolation.")
    }

    private static func checkDamagedHistory(in directory:URL,at start:Date)throws {
        let file=directory.appendingPathComponent("recovery.json")
        let current=file.appendingPathExtension("current")
        var archive=HourlySensors()
        archive.record(sample(start.addingTimeInterval(-7200),40))
        try JSONEncoder().encode(archive.archive).write(to:file)
        let broken=Data("{".utf8)
        try broken.write(to:current)
        let store=SensorHistoryStore(fileURL:file)
        store.record(sample(start,70))
        store.finishLoading()
        let backups=try FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil)
            .filter{$0.lastPathComponent.hasPrefix(current.lastPathComponent+".damaged-")}
        guard store.isPersistent,store.storageIssue != nil,backups.count==1,
              try Data(contentsOf:backups[0])==broken,store.points(for:"cpu",minutes:1440).compactMap(\.value)==[40,70] else {
            throw ScopeError.message("A damaged checkpoint hid the main archive or pending samples")
        }
        store.shutdown()
        let reopened=SensorHistoryStore(fileURL:file)
        reopened.finishLoading()
        guard reopened.storageIssue==nil,reopened.points(for:"cpu",minutes:1440).compactMap(\.value)==[40,70] else {
            throw ScopeError.message("Failed to persist new samples after recovering the main archive")
        }
        reopened.shutdown()
        let newer=try JSONEncoder().encode(HourlySensors.Archive(version:2))
        try newer.write(to:current)
        let incompatible=SensorHistoryStore(fileURL:file)
        incompatible.finishLoading()
        guard !incompatible.isPersistent,incompatible.storageIssue != nil,
              incompatible.points(for:"cpu",minutes:1440).compactMap(\.value)==[40,70] else {
            throw ScopeError.message("An incompatible checkpoint should leave the main archive readable")
        }
        incompatible.record(sample(start.addingTimeInterval(15),90))
        incompatible.shutdown()
        guard try Data(contentsOf:current)==newer else{throw ScopeError.message("Overwrote a newer checkpoint")}
        try broken.write(to:file)
        let damaged=SensorHistoryStore(fileURL:file)
        damaged.record(sample(start,80))
        damaged.shutdown()
        guard damaged.storageIssue != nil,try Data(contentsOf:file)==broken else{throw ScopeError.message("Overwrote damaged history")}
    }

    private static func checkChangedHistory(in directory:URL,at start:Date)throws {
        let fm=FileManager.default
        let invalid=Data("""
        {"version":1,"series":{"cpu":[{"hour":\(HourlySensors.hour(start)),"mean":72,"min":90,"max":70,"count":2}]}}
        """.utf8)
        for checkpoint in [true,false] {
            let file=directory.appendingPathComponent(checkpoint ? "bad-bucket.json":"bad-main.json")
            let target=checkpoint ? file.appendingPathExtension("current"):file
            try invalid.write(to:target)
            let store=SensorHistoryStore(fileURL:file)
            store.record(sample(start,50));store.shutdown()
            let originals=try fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil).filter {
                $0.lastPathComponent==target.lastPathComponent || $0.lastPathComponent.hasPrefix(target.lastPathComponent+".damaged-")
            }
            guard store.storageIssue != nil,originals.contains(where:{(try? Data(contentsOf:$0))==invalid}) else {
                throw ScopeError.message("Invalid sensor bucket discarded without preserving its archive")
            }
        }
        let newer=try JSONEncoder().encode(HourlySensors.Archive(version:2))
        for name in ["late","replaced","main"] {
            let file=directory.appendingPathComponent(name+".json")
            let target=name=="main" ? file:file.appendingPathExtension("current")
            let prior=try JSONEncoder().encode(HourlySensors.Archive())
            try prior.write(to:file)
            if name=="replaced" {try prior.write(to:target)}
            let store=SensorHistoryStore(fileURL:file)
            store.finishLoading()
            try newer.write(to:target,options:.atomic)
            store.record(sample(start,50));store.shutdown()
            guard store.storageIssue != nil,(try? Data(contentsOf:target))==newer,
                  name=="main" || (try? Data(contentsOf:file))==prior else {
                throw ScopeError.message("Sensor save replaced an externally changed archive: "+name)
            }
        }
    }

    private static func sample(_ date:Date,_ value:Double,ac:Bool=true)->Snapshot {
        Snapshot(date:date,cpuUsage:nil,sensors:[.init(key:"TC0Q",label:"CPU",celsius:value)],
            fans:[.init(id:0,rpm:0,minimum:0,maximum:5000,manual:false,controllable:true)],
            speedLimit:nil,schedulerLimit:nil,availableCPUs:nil,totalCPUs:8,thermalState:0,
            thermalWarning:nil,turbo:.unsupported,acPower:ac,lowPower:false,smcAvailable:true,
            additionalSensors:[.init(key:"PSTR",label:"Power",kind:.power,value:value),
                .init(key:"CG0Q",label:"GPU",kind:.frequency,value:value*10),
                .init(key:"CG0V",label:"Memory",kind:.memory,value:value*2)])
    }

    private static func checkBattery(at start:Date)throws {
        let live=LiveReadings(),metrics=MetricHistoryStore(),electricity=ElectricityHistoryStore(persistent:false)
        func telemetry(_ date:Date,_ watts:Double)throws->SystemTelemetry {
            let data=try JSONSerialization.data(withJSONObject:["date":date.timeIntervalSinceReferenceDate,
                "batteryWatts":watts,"batteryWattHours":24,"charging":watts>0,"memoryTotal":16] as [String:Any])
            return try JSONDecoder().decode(SystemTelemetry.self,from:data)
        }
        func record(_ seconds:Double,_ ac:Bool,_ data:SystemTelemetry) {
            let snapshot=sample(start.addingTimeInterval(seconds),40,ac:ac)
            live.update(data,publish:false)
            live.update(snapshot,publish:false)
            metrics.record(snapshot,telemetry:data,publish:false)
            electricity.record(snapshot,telemetry:data,publish:false)
        }
        let positive=try telemetry(start,12)
        record(0,true,positive)
        for seconds in [5.0,10.0] {
            record(seconds,seconds==10,positive)
            guard live.value(.chargingPower)==nil,live.batteryRuntime==nil,electricity.watts[.charging]==nil,
                  metrics.points(.chargingPower,minutes:5).last?.value==nil else {
                throw ScopeError.message("Cached charging power survived a power-source change")
            }
        }
        let negative=try telemetry(start.addingTimeInterval(15),-6)
        record(15,true,negative)
        let interval=DateInterval(start:start,duration:60)
        guard live.value(.dischargingPower)==6,live.batteryRuntime==nil,electricity.watts[.battery]==6,
              metrics.points(.dischargingPower,minutes:5).compactMap(\.value)==[6],
              electricity.powerHistory.records(source:.battery,in:interval).compactMap(\.value)==[6] else {
            throw ScopeError.message("Battery discharge while attached disagrees between charts")
        }
        record(55,true,negative)
        guard live.value(.dischargingPower)==nil,electricity.watts[.battery]==nil,
              metrics.points(.dischargingPower,minutes:5).last?.value==nil else {
            throw ScopeError.message("Stale battery reading remained visible")
        }
        for seconds in [60.0,80,100,120] {
            record(seconds,false,try telemetry(start.addingTimeInterval(seconds),-6))
        }
        guard live.batteryRuntime == .estimate(minutes:240,averageWatts:6,observedSeconds:60) else {
            throw ScopeError.message("Runtime did not use battery-side power during hidden sampling")
        }
        let latest=try telemetry(start.addingTimeInterval(120),-6)
        record(125,true,latest)
        record(130,false,latest)
        guard live.batteryRuntime==nil else {throw ScopeError.message("Runtime reused pre-switch telemetry")}
        record(135,false,try telemetry(start.addingTimeInterval(135),-6))
        guard live.batteryRuntime == .sampling else {throw ScopeError.message("Runtime crossed a plug-in interval")}
        live.resetBatteryRuntime()
        live.update(sample(start.addingTimeInterval(140),40,ac:false),publish:false)
        guard live.batteryRuntime==nil else {throw ScopeError.message("Runtime was not reset for sleep")}
        record(145,false,try telemetry(start.addingTimeInterval(145),-6))
        guard live.batteryRuntime == .sampling else {throw ScopeError.message("No runtime sample after wake")}
    }
}
