import AppKit
import Combine
import ThermalCore

/// Persistence and hidden sampling use an explicit temporary file and isolated preferences.
@MainActor enum ElectricityHistoryCheck {
    private static func checkPowerCheckpoint(in directory:URL,defaults:UserDefaults)throws {
        let root=directory.appendingPathComponent("checkpoints")
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        let file=root.appendingPathComponent("electricity-history.json")
        let power=root.appendingPathComponent("electricity-power-history.json")
        let checkpoint=power.appendingPathExtension("current")
        let start=Date(timeIntervalSince1970:1_800_000_000)
        let range=DateInterval(start:start,duration:3600)
        var measured=ElectricityPowerHistory()
        measured.record(0,source:.system,at:start)
        try JSONEncoder().encode(measured.archive).write(to:power)
        measured.record(60,source:.system,at:start.addingTimeInterval(5))
        measured.record(12,source:.charging,at:start.addingTimeInterval(10))
        try JSONEncoder().encode(measured.checkpoint).write(to:checkpoint)
        let session=ElectricityHistoryStore(fileURL:file,defaults:defaults)
        guard session.storageIssue==nil,session.powerSeries(in:range,source:.system).sampleMean==30,
              session.powerSeries(in:range,source:.charging).sampleMean==12 else{
            throw ScopeError.message("Power checkpoint recovery lost samples")
        }
        session.shutdown()
        let saved=try Data(contentsOf:power)
        guard !FileManager.default.fileExists(atPath:checkpoint.path) else{
            throw ScopeError.message("Power checkpoint was not merged at shutdown")
        }
        let corrupt=Data("damaged".utf8)
        try corrupt.write(to:checkpoint)
        let broken=ElectricityHistoryStore(fileURL:file,defaults:defaults)
        broken.recordPower(19,source:.system,at:start.addingTimeInterval(120),publish:false)
        broken.shutdown()
        guard broken.storageIssue != nil,try Data(contentsOf:power)==saved,try Data(contentsOf:checkpoint)==corrupt else{
            throw ScopeError.message("Corrupt checkpoint or the last good power file was overwritten")
        }
    }
    private static func checkStatistics()throws {
        let calendar=Calendar.current
        let day=calendar.startOfDay(for:Date())
        let noon=day.addingTimeInterval(12*3600)
        let now=noon.addingTimeInterval(90)
        let prior=calendar.date(byAdding:.day,value:-1,to:day)!
        var history=ElectricityHistory(createdAt:prior)
        // Yesterday has real zero-watt samples. Today spans two hours across noon.
        for date in [prior,prior.addingTimeInterval(10)] {history.record(0,source:.system,at:date)}
        for i in -6...6 {
            let date=noon.addingTimeInterval(Double(i)*10)
            history.record(60,source:.system,at:date)
            history.record(120,source:.dcInput,at:date)
        }
        for period in ElectricityPeriod.allCases {
            let selection=UsageSelection(period:period,anchor:noon)
            let report=ElectricityBreakdown(history:history,source:.system,selection:selection,now:now)
            let sum=report.recorded.reduce(0.0){$0+$1.totals.wattHours}
            let duration=report.recorded.reduce(0.0){$0+$1.totals.observedSeconds}
            guard abs(report.total.wattHours-2)<0.000001,abs(sum-report.total.wattHours)<0.000001,
                  duration==report.total.observedSeconds,report.recorded.allSatisfy({$0.hasData}),
                  period != .day || report.recorded.count==2 else{throw ScopeError.message("Electricity breakdown totals or source isolation")}
        }
        let summaryOnly=ElectricityBreakdown(history:history,source:.system,selection:UsageSelection(),now:now)
        let point=MetricPoint(date:noon.addingTimeInterval(5),value:0,segment:0)
        let withPower=ElectricityBreakdown(history:history,source:.system,selection:UsageSelection(),now:now,power:[point])
        guard !summaryOnly.rows.contains(where:{$0.canOpen}),withPower.recorded.filter(\.canOpen).count==1 else {
            throw ScopeError.message("Hourly power drill-down must require retained measurements")
        }
        let days=ElectricityBreakdown.days(history:history,source:.system,now:now)
        guard days.count==126,days.compactMap({$0.total}).count==2,
              days.first(where:{$0.id==prior})?.total==0,let today=days.first(where:{$0.id==day})?.total,abs(today-0.002)<1e-10 else {
            throw ScopeError.message("Energy calendar lost recorded zero or filled a gap")
        }
        let window=ElectricityPeriod.day.interval(containing:day)
        let visible=ElectricityBreakdown.visibleRange(window,points:[MetricPoint(date:day,value:0,segment:0)])
        guard visible.start==day,visible.duration==60,ElectricityBreakdown.visibleRange(window,points:[])==window else {
            throw ScopeError.message("Power curve range at the start of a day")
        }
    }

    static func run() {
        let name="local.showmac.electricity-check."+UUID().uuidString
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(name,isDirectory:true)
        let file=directory.appendingPathComponent("history.json")
        let domain=Bundle.main.bundleIdentifier ?? "local.jack.ThermalScope"
        let before=NSDictionary(dictionary:UserDefaults.standard.persistentDomain(forName:domain) ?? [:])
        let defaults=UserDefaults(suiteName:name)!
        defer {defaults.removePersistentDomain(forName:name);try? FileManager.default.removeItem(at:directory)}
        do {
            try checkStatistics()
            try SensorHistoryCheck.run(in:directory)
            try checkPowerCheckpoint(in:directory,defaults:defaults)
            let start=Date(timeIntervalSince1970:1_800_000_000)
            let live=ElectricityHistoryStore(persistent:false,defaults:defaults)
            let window=DateInterval(start:start,duration:120)
            live.recordPower(18,source:.system,at:start)
            live.recordPower(20,source:.system,at:start.addingTimeInterval(2))
            for (source,value) in [(ElectricitySource.charging,6.0),(.battery,12.0),(.dcInput,26.0)] {
                live.selectSource(source)
                live.recordPower(value,source:source,at:start)
                guard live.source==source,live.watts[source]==value,live.overviewWatts==20,
                      live.overviewPowerTrend(in:window).compactMap(\.value)==[18,20] else {
                    throw ScopeError.message("The report filter changed the home power reading or trend")
                }
                live.recordPower(nil,source:source,at:start.addingTimeInterval(1))
                guard live.overviewWatts==20 else{throw ScopeError.message("Inactive report hid system power")}
            }
            live.selectSource(.charging)
            live.recordPower(9,source:.charging,at:start.addingTimeInterval(4))
            live.recordPower(nil,source:.system,at:start.addingTimeInterval(4))
            guard live.overviewWatts==nil,live.overviewPowerTrend(in:window).isEmpty else {
                throw ScopeError.message("Charging or stale history replaced a missing system sample")
            }
            live.recordPower(0,source:.system,at:start.addingTimeInterval(6))
            guard live.overviewWatts==0,live.overviewPowerTrend(in:window).last?.value==0 else {
                throw ScopeError.message("A measured zero must remain visible on the overview")
            }
            let store=ElectricityHistoryStore(fileURL:file,defaults:defaults)
            store.rate=0.6;store.currency="USD";store.selectSource(.dcInput)
            var notifications=0
            let subscription=store.objectWillChange.sink{notifications+=1}
            for index in 0...120 {
                store.recordPower(60,source:.system,at:start.addingTimeInterval(Double(index)*5),publish:false)
                store.recordPower(80,source:.dcInput,at:start.addingTimeInterval(Double(index)*5),publish:false)
                if index<12 {store.recordPower(index==5 ? 120:12,source:.charging,at:start.addingTimeInterval(Double(index)*5),publish:false)}
            }
            guard notifications==0 else{throw ScopeError.message("Hidden energy sampling invalidated views")}
            store.resumeVisualUpdates()
            guard notifications==1 else{throw ScopeError.message("Energy view did not catch up once")}
            store.suspend();store.recordPower(60,source:.system,at:start.addingTimeInterval(605),publish:false)
            store.resume();store.recordPower(60,source:.system,at:start.addingTimeInterval(610),publish:false)
            store.shutdown()
            let range=DateInterval(start:start,duration:7200)
            let reloaded=ElectricityHistoryStore(fileURL:file,defaults:defaults)
            let total=reloaded.history.totals(source:.system,in:range)
            guard abs(total.wattHours-10)<0.000001,total.observedSeconds==600,
                  reloaded.source == .dcInput,reloaded.rate==0.6,reloaded.currency=="USD" else{throw ScopeError.message("Electricity persistence lost usage or preferences")}
            let powers=reloaded.powerRecords(in:range,source:.system)
            guard !powers.isEmpty,powers.allSatisfy({$0.value==60}) else{throw ScopeError.message("Measured power history did not survive restart")}
            guard reloaded.powerSeries(in:range,source:.charging).sampleMean==21 else{throw ScopeError.message("Restored mean used only chart extrema")}
            reloaded.recordPower(60,source:.charging,at:start.addingTimeInterval(80),publish:false)
            guard reloaded.powerSeries(in:range,source:.charging).sampleMean==24 else{throw ScopeError.message("Cached mean omitted a new reading")}
            reloaded.recordPower(60,source:.system,at:start.addingTimeInterval(3600),publish:false)
            guard reloaded.history.totals(source:.system,in:range)==total else{throw ScopeError.message("Restart fabricated electricity for a missing interval")}
            let powerFile=directory.appendingPathComponent("electricity-power-history.json")
            let badPower=Data("unreadable power fixture".utf8)
            try badPower.write(to:powerFile,options:.atomic)
            let brokenPower=ElectricityHistoryStore(fileURL:file,defaults:defaults)
            brokenPower.recordPower(100,source:.system,at:start.addingTimeInterval(4000),publish:false)
            brokenPower.shutdown()
            guard brokenPower.storageIssue != nil,try Data(contentsOf:powerFile)==badPower else{throw ScopeError.message("Unreadable power history was overwritten")}
            let original=Data("unreadable history fixture".utf8)
            try original.write(to:file,options:.atomic)
            let damaged=ElectricityHistoryStore(fileURL:file,defaults:defaults)
            damaged.recordPower(100,source:.system,at:start,publish:false)
            damaged.recordPower(100,source:.system,at:start.addingTimeInterval(10),publish:false)
            damaged.shutdown()
            guard damaged.storageIssue != nil,try Data(contentsOf:file)==original else{throw ScopeError.message("Unreadable energy history was overwritten")}
            guard before.isEqual(NSDictionary(dictionary:UserDefaults.standard.persistentDomain(forName:domain) ?? [:])) else{throw ScopeError.message("Electricity check modified application preferences")}
            withExtendedLifetime(subscription){}
            print("PASS: energy breakdown, recorded zero, source isolation and power chart range; electricity history persists exact usage, source and tariff; hidden sampling, sleep/restart gaps, corrupt-file preservation and preference isolation. No hardware writes.")
        } catch {print("FAIL: "+error.localizedDescription);exit(1)}
    }
}
