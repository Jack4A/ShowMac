import Foundation
import ThermalCore

struct CareTests {
    private let fm=FileManager.default
    private func fixture(_ block:(URL)throws->Void)throws {
        let home=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:home,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:home)}
        try block(home)
    }
    private func file(_ url:URL,days:Int=0)throws {
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data(repeating:43,count:12288).write(to:url)
        try fm.setAttributes([.modificationDate:Date().addingTimeInterval(-Double(days)*86400)],ofItemAtPath:url.path)
    }
    func cleanup()throws {
        try fixture {home in
            let paths=["Library/Caches/com.example.missing","Library/Caches/old","Library/Caches/new","Library/Caches/com.apple.foo","Library/Logs/example.log","Library/Developer/Xcode/DerivedData/old","Library/Preferences/test.plist",".Trash/file","Downloads/Test.dmg","Desktop/Screenshot-test.png","Downloads/ignored.zip","Library/Containers/com.apple.mail/Data/Library/Mail Downloads/test.pdf"]
            for p in paths {try file(home.appendingPathComponent(p),days:p.hasSuffix("new") ? 1:40)}
            try fm.createSymbolicLink(at:home.appendingPathComponent("Downloads/alias.zip"),withDestinationURL:home)
            let scan=CareScanner(home:home,system:false,ignored:[home.appendingPathComponent("Downloads/ignored.zip").path])
            let report=try scan.scan(modules:Set(CareModule.allCases))
            expectEqual(report.entries.count,paths.count-1)
            expectEqual(report.rows(.applications).map(\.kind),[.leftover])
            expectEqual(Set(report.entries.filter(\.selectable).map(\.kind)),[.cache,.log,.build,.installer,.screenshot,.leftover])
            expectFalse(report.entries.contains{$0.title=="alias.zip" || $0.title=="ignored.zip"})
            expectFalse(report.entries.contains{$0.selectable && ["new","com.apple.foo"].contains($0.title)})
            var simulated=[URL]()
            for item in report.entries {
                if item.selectable {try scan.moveToTrash(item,running:[]){simulated.append($0)}}
                else {expectThrows(try scan.moveToTrash(item,running:[]){simulated.append($0)})}
            }
            expectEqual(simulated.count,6)
            expectThrows(try scan.scan(modules:[.cleanup],cancel:{true}))
        }
    }
    func apps()throws {
        try fixture {home in
            let root=home.appendingPathComponent("Applications")
            for id in ["com.example.App","com.apple.Finder","local.jack.ThermalScope","com.example.Running"] {
                let plist=root.appendingPathComponent(id+".app/Contents/Info.plist")
                try fm.createDirectory(at:plist.deletingLastPathComponent(),withIntermediateDirectories:true)
                try PropertyListSerialization.data(fromPropertyList:["CFBundleIdentifier":id,"CFBundleShortVersionString":"1"],format:.xml,options:0).write(to:plist)
            }
            let scan=CareScanner(home:home,system:false,running:["com.example.Running"])
            let apps=try scan.scan(modules:[.applications]).entries
            expectEqual(apps.count,4)
            let allowed=apps.filter(\.selectable)
            expectEqual(allowed.compactMap(\.identifier),["com.example.App"])
            guard let app=allowed.first,let url=app.url else{return}
            var count=0
            try scan.moveToTrash(app,running:[]){_ in count+=1}
            expectThrows(try scan.moveToTrash(app,running:["com.example.App"]){_ in count+=1})
            try file(url.appendingPathComponent("Contents/changed"))
            expectThrows(try scan.moveToTrash(app,running:[]){_ in count+=1})
            let excluded=CareScanner(home:home,system:false,ignored:[url.appendingPathComponent("Contents/changed").path])
            let next=try excluded.scan(modules:[.applications])
            expectFalse(next.entries.contains{$0.identifier=="com.example.App" && $0.selectable})
            expectEqual(count,1)
        }
    }
    func launch()throws {
        let source="UUID: aaa\nName: Example\nType: login item (0x4)\nIdentifier: com.example.App\nURL: file:///Applications/Example.app\nUUID: bbb\nName: Other\nType: daemon\nIdentifier: com.example.Other"
        let values=CareScanner.loginEntries(source)
        expectEqual(values.map(\.title),["Example"])
        expectFalse(values.first?.canToggle ?? true)
        expectFalse(CareScanner.validID("foo/../Login"))
        expectFalse(CareScanner.validID("-arg"))
        try fixture {home in
            let plist=home.appendingPathComponent("Library/LaunchAgents/demo.plist")
            try fm.createDirectory(at:plist.deletingLastPathComponent(),withIntermediateDirectories:true)
            try PropertyListSerialization.data(fromPropertyList:["Label":"com.demo.local","Program":"/missing/example"],format:.xml,options:0).write(to:plist)
            let results=try CareScanner(home:home,system:false).scan(modules:[.startup])
            expectEqual(results.rows(.startup).count,1)
            expectTrue(results.entries.first?.attention==true)
            expectFalse(results.entries.first?.selectable==true)
        }
    }
    func dns()throws {
        let id=UUID().uuidString
        var source=LocalConnection()
        source.name="Wi-Fi";source.serviceID=id
        let change=DNSChange(serviceID:id,before:[],after:["1.1.1.1","2606:4700:4700::1111"])
        try change.verifyConnection(source)
        source.tunnel=true
        expectThrows(try change.verifyConnection(source))
        source.tunnel=false;source.manual=["8.8.8.8"]
        expectThrows(try change.verifyConnection(source))
        for invalid in ["1.2.3.4\n","--help","127.0.0.1\0x","0.0.0.256","hostname","fe80::1%en0"] {expectFalse(DNSChange.isAddress(invalid))}
        var config=ControlRequest("change-dns")
        expectThrows(try config.validate())
        config.dns=change
        for arch in [false,true] {
            try FanControlPolicy.validate(config,appleSilicon:arch)
            try FanControlPolicy.validate(ControlRequest("flush-dns"),appleSilicon:arch)
            expectThrows(try FanControlPolicy.validate(ControlRequest("flush-dns",duration:1),appleSilicon:arch))
        }
        config.command="status"
        expectThrows(try config.validate())
        config.command="change-dns";config.dns=DNSChange(serviceID:id,before:[],after:["-invalid"])
        expectThrows(try config.validate())
    }
    func chargeHistory()throws {
        let now=Date()
        var log=ChargeHistory()
        expectFalse(log.record(nil,at:now));expectFalse(log.record(105,at:now))
        expectTrue(log.record(0,at:now))
        expectFalse(log.record(10,at:now.addingTimeInterval(240)))
        for i in 1...400 {log.record(50,at:now.addingTimeInterval(Double(i*300)))}
        let saved=try JSONDecoder().decode(ChargeHistory.self,from:JSONEncoder().encode(log))
        expectEqual(saved.samples.count,289)
        expectTrue(log.record(77,at:now))
        expectEqual(log.samples.count,1)
    }
    func photos()throws {
        try fixture {home in
            let icon=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/AppIcon.png")
            for name in ["One.png","Two.png",".Hidden.png"] {try fm.copyItem(at:icon,to:home.appendingPathComponent(name))}
            let scan=try StorageScanner.scan(home,home:home)
            let groups=try StorageScanner.similarImages(scan.largest,home:home)
            expectEqual(groups.count,1)
            expectEqual(Set(groups.first?.map(\.name) ?? []),Set(["One.png","Two.png"]))
            expectThrows(try StorageScanner.similarImages(scan.largest,home:home,cancelled:{true}))
        }
    }
    func telemetry() {
        let initial=CoreTicks(active:20,idle:100)
        expectEqual(CoreTicks(active:25,idle:115).utilization(since:initial),25)
        expectNil(initial.utilization(since:initial))
        expectNil(CoreTicks(active:1,idle:2).utilization(since:initial))
        let head=",bytes_in,bytes_out,\n"
        let samples=head+"Task.1,600,400,\n"+head+"Task.1,1,414,\nEditor.2,2000,0,\nIdle.3,0,0,\nError.4,inf,1,\n"
        expectEqual(TrafficSample.parse(samples).map(\.id),["Editor.2","Task.1"])
        expectTrue(TrafficSample.parse(head+"Task.1,600,400,\n").isEmpty)
    }
}
