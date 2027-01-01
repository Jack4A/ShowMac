import Foundation
import WidgetShared

struct WidgetTests {
    func sample(at date:Date)->WidgetSnapshot {WidgetSnapshot(date:date,cpuTemperature:70,gpuTemperature:nil,storageTemperature:35,cpuUsage:20,fans:[WidgetFan(id:0,rpm:2000,maximum:5000,manual:false)],mode:"系统自动",turbo:"已关闭",language:"zh-Hans")}
    func testFreshnessAndMissingValues() {
        let date=Date(timeIntervalSince1970:1000);var s=sample(at:date)
        expectEqual(s.freshness(at:date),.recent);expectEqual(s.freshness(at:date.addingTimeInterval(301)),.previous)
        expectEqual(s.freshness(at:date.addingTimeInterval(86401)),.unavailable);expectEqual(s.freshness(at:date.addingTimeInterval(-121)),.unavailable)
        s.running=false;expectEqual(s.freshness(at:date),.paused);expectNil(s.gpuTemperature)
        let invalid=WidgetSnapshot(date:date,cpuTemperature:.nan,gpuTemperature:160,storageTemperature:-1,cpuUsage:101,fans:[WidgetFan(id:0,rpm:-1,maximum:.infinity,manual:nil),WidgetFan(id:0,rpm:3000,maximum:5000,manual:true)],mode:"",turbo:"",language:"")
        expectNil(invalid.cpuTemperature);expectNil(invalid.gpuTemperature);expectNil(invalid.cpuUsage);expectNil(invalid.fans.first?.rpm);expectNil(invalid.fans.first?.manual);expectEqual(invalid.fans.count,1)
    }
    func testBatteryRuntime() throws {
        let date=Date(timeIntervalSince1970:1000)
        var snapshot=sample(at:date)
        func roundTrip()throws->WidgetSnapshot {
            try WidgetSnapshot.decode(JSONEncoder().encode(snapshot))
        }
        let legacy=try roundTrip()
        expectNil(legacy.runtime(at:date))
        expectNil(legacy.runtimeExpiration)
        snapshot.batteryRuntime = .sampling
        let sampling=try roundTrip()
        expectEqual(sampling.runtime(at:date),.sampling)
        expectNil(sampling.value(.batteryRuntime,at:date))
        for (minutes,text) in [(0,"<1m"),(42,"42m"),(60,"1h"),(63,"1h03m"),(192,"3h12m"),(10080,"168h")] {
            snapshot.batteryRuntime = .estimate(minutes:minutes,averageWatts:10,observedMinutes:15)
            let saved=try roundTrip()
            expectEqual(saved.runtime(at:date)?.compactText,text)
            expectEqual(saved.value(.batteryRuntime,at:date),Double(minutes))
            expectEqual(saved.runtimeExpiration,date.addingTimeInterval(301))
            expectNil(saved.runtime(at:date.addingTimeInterval(301)))
            expectNil(saved.value(.batteryRuntime,at:date.addingTimeInterval(-121)))
        }
        snapshot.running=false
        expectNil(snapshot.runtime(at:date))
        for (minutes,watts,window) in [(-1,10.0,15),(10081,10,15),(120,0,5),(120,10,16)] {
            snapshot.batteryRuntime = .estimate(minutes:minutes,averageWatts:watts,observedMinutes:window)
            let saved=try roundTrip()
            expectNil(saved.batteryRuntime)
        }
    }
    func testBoundedRoundtripAndAtomicStorage() throws {
        let now=Date(timeIntervalSince1970:2000)
        let points=(0..<250).reversed().map{WidgetPoint(date:now.addingTimeInterval(Double($0-200)),value:Double($0),segment:0)}
        var s=sample(at:now)
        s=WidgetSnapshot(date:now,cpuTemperature:s.cpuTemperature,gpuTemperature:nil,storageTemperature:nil,cpuUsage:s.cpuUsage,fans:s.fans,mode:s.mode,turbo:s.turbo,language:s.language,trends:["cpuUsage":points])
        expectTrue((s.trends["cpuUsage"]?.count ?? 0)<=120);expectTrue(s.trends["cpuUsage"]!.allSatisfy{$0.date<=now})
        let encoded=try JSONEncoder().encode(s),decoded=try WidgetSnapshot.decode(encoded)
        expectEqual(decoded,s)
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("ThermalScope-widget-check-"+UUID().uuidString),url=folder.appendingPathComponent("status.json")
        defer {try? FileManager.default.removeItem(at:folder)}
        try WidgetStorage.write(s,to:url);expectEqual(WidgetStorage.read(from:url),s)
        var unknown=s;unknown.schema=999;expectThrows(try WidgetSnapshot.decode(JSONEncoder().encode(unknown)))
        expectThrows(try WidgetSnapshot.decode(Data(repeating:0,count:262145)))
    }
    func testCustomLayoutsAndReadings() throws {
        let old=sample(at:Date())
        let legacy=try WidgetSnapshot.decode(JSONEncoder().encode(old))
        expectNil(legacy.layouts)
        let defaults=WidgetLayouts()
        expectEqual(defaults[.small].metrics,[.cpuTemperature,.cpuUsage,.power])
        expectEqual(defaults[.large].metrics,[.cpuTemperature,.cpuUsage,.power,.fan,.gpuTemperature])
        expectEqual(defaults[.medium].metrics,[.cpuTemperature,.cpuUsage,.power])
        expectNil(legacy.power);expectNil(legacy.tokens);expectNil(legacy.allowance)
        var live=old
        live.power=12.7
        live.tokens=WidgetTokenUsage(total:11200,hourly:[0,11200])
        live.allowance=WidgetAllowance(title:"Codex",remaining:0,expiresAt:old.date.addingTimeInterval(30))
        let checked=try WidgetSnapshot.decode(JSONEncoder().encode(live))
        expectEqual(checked.value(.power),12.7)
        expectEqual(checked.value(.tokens,at:old.date),11200)
        expectEqual(checked.value(.tokenQuota,at:old.date),0)
        expectNil(checked.value(.tokens,at:old.date.addingTimeInterval(90000)))
        expectNil(checked.value(.tokenQuota,at:old.date.addingTimeInterval(30)))
        live.power = -1
        let rejected=try WidgetSnapshot.decode(JSONEncoder().encode(live))
        expectNil(rejected.power)
        let data=Data(#"{"small":{"metrics":["new","download","download","memory","upload","battery"],"showsStatus":false},"medium":{"metrics":["unknown"]},"future":{"metrics":[]}}"#.utf8)
        var layouts=try JSONDecoder().decode(WidgetLayouts.self,from:data)
        expectEqual(layouts[.small].metrics,[.download,.memory,.upload])
        expectFalse(layouts[.small].showsStatus)
        expectEqual(layouts[.medium],defaults[.medium])
        layouts[.medium].metrics=[.battery]
        layouts[.large].showsTrends=false
        layouts[.small].metrics.swapAt(0,2)
        expectEqual(layouts[.small].metrics,[.upload,.memory,.download])
        expectEqual(layouts[.medium].metrics,[.battery])
        var saved=old
        saved.layouts=layouts
        saved.memory=53.4;saved.battery=78;saved.download=0;saved.upload=2097152
        let restored=try WidgetSnapshot.decode(JSONEncoder().encode(saved))
        expectEqual(restored,saved)
        expectEqual(restored.value(.download),0)
        expectEqual(restored.value(.upload),2097152)
        expectEqual(restored.value(.battery),78)
        expectEqual(restored.value(.memory),53.4)
        saved.memory=101;saved.battery = -1;saved.download = -10
        let invalid=try WidgetSnapshot.decode(JSONEncoder().encode(saved))
        expectNil(invalid.memory);expectNil(invalid.battery);expectNil(invalid.download)
        layouts[.small].metrics=[]
        expectEqual(layouts[.small].metrics,defaults[.small].metrics)
        layouts[.small]=WidgetCardSize.small.defaults
        expectEqual(layouts[.small],defaults[.small])
        expectFalse(layouts[.large].showsTrends)
    }
    func testNavigationOnlyURLs() {
        for metric in WidgetMetric.allCases {expectEqual(WidgetRoute(WidgetRoute.metric(metric).url),.metric(metric))}
        expectEqual(WidgetRoute(WidgetRoute.overview.url),.overview);expectEqual(WidgetRoute(WidgetRoute.thermal.url),.thermal)
        for value in ["thermalscope://turbo-disable","thermalscope://metric/cpuUsage?command=auto","thermalscope://metric/../../thermal","https://metric/cpuUsage","thermalscope://metric/cpuUsage#run","thermalscope://user:pass@metric/cpuUsage","thermalscope://metric:55/fan"] {expectNil(WidgetRoute(URL(string:value)!))}
    }
    func testReloadCoalescingKeepsConfirmedState() {
        var schedule=WidgetPublishSchedule();let base=Date(timeIntervalSince1970:1000)
        let first=schedule.receive(date:base,state:"automatic")
        expectTrue(first.write);expectTrue(first.reload)
        let pending=schedule.receive(date:base.addingTimeInterval(5),state:"waiting")
        expectTrue(pending.write);expectFalse(pending.reload)
        let confirmed=schedule.receive(date:base.addingTimeInterval(10),state:"performance")
        expectTrue(confirmed.write);expectFalse(confirmed.reload)
        expectFalse(schedule.receive(date:base.addingTimeInterval(20),state:"performance").write)
        let final=schedule.receive(date:base.addingTimeInterval(60),state:"performance")
        expectTrue(final.write);expectTrue(final.reload)
        expectFalse(schedule.receive(date:base.addingTimeInterval(130),state:"performance").reload)
        expectTrue(schedule.receive(date:base.addingTimeInterval(1870),state:"performance").reload)
    }
}
