import Foundation
import ThermalCore

struct CareTests {
    func activeCacheOwners()throws {
        try fixture {home in
            let id="dev.sample.Writer"
            _=try app(home,"Writer",id)
            let helper=try app(home,"Writer.app/Contents/Library/LoginItems/Agent","org.agent")
            let executable=helper.appendingPathComponent("Contents/MacOS/Agent")
            try file(executable)
            let caches=home.appendingPathComponent("Library/Caches")
            for name in [id,id+".preview",id+"Pro"] {try file(caches.appendingPathComponent(name),days:40)}
            let studio=caches.appendingPathComponent("Studio")
            let tool=studio.appendingPathComponent("Jobs/Worker.cache")
            try file(tool,days:40)
            for dir in [studio,tool.deletingLastPathComponent()] {
                try fm.setAttributes([.modificationDate:Date().addingTimeInterval(-40*86400)],ofItemAtPath:dir.path)
            }
            let idle=CareScanner(home:home,system:false)
            let rows=try idle.scan(modules:[.cleanup]).entries
            expectEqual(rows.filter(\.selectable).count,4)
            let active:Set<String>=["org.agent",executable.path.lowercased(),tool.path]
            let running=CareScanner(home:home,system:false,running:active)
            expectEqual(try running.scan(modules:[.cleanup]).entries.filter(\.selectable).map(\.title),[id+"Pro"])
            var moved=[String]()
            for row in rows {try? idle.moveToTrash(row,running:active){moved.append($0.lastPathComponent)}}
            expectEqual(moved,[id+"Pro"])
        }
    }
    func excludedAppScope()throws {
        try fixture {home in
            let id="dev.sample.Writer"
            try file(home.appendingPathComponent("Library/Caches/"+id),days:40)
            let nested=try app(home,"Productivity/Writer",id)
            let hidden=try app(home,".Writer",id)
            for ignored in [nested,nested.deletingLastPathComponent(),hidden] {
                let scanner=CareScanner(home:home,system:false,ignored:[ignored.path])
                for scope:Set<CareModule> in [[.cleanup],[.applications],[.cleanup,.applications]] {
                    let rows=try scanner.scan(modules:scope).entries
                    expectFalse(rows.contains{$0.kind == .leftover || $0.selectable})
                    for row in rows {expectThrows(try scanner.moveToTrash(row,running:[]){_ in expectTrue(false)})}
                }
            }
        }
    }
    func sensitiveFiles()throws {
        try fixture {home in
            let scanner=CareScanner(home:home,system:false)
            for dir in ["Downloads","Desktop"] {
                let root=home.appendingPathComponent(dir)
                for name in ["Backup.KEYCHAIN-DB","notes.PLIST","work.log","settings.db","history.sqlite","keep.zip"] {
                    try file(root.appendingPathComponent(name),days:240)
                }
                let rows=try scanner.scan(modules:[.clutter]).entries.filter{$0.url?.deletingLastPathComponent().path==root.path}
                let items=try StorageScanner.scan(root,home:home).items
                expectEqual(rows.filter(\.selectable).map(\.title),["keep.zip"])
                expectEqual(items.filter(\.selectable).map(\.name),["keep.zip"])
                var calls=[String]()
                for row in rows {try? scanner.moveToTrash(row,running:[]){calls.append($0.lastPathComponent)}}
                for item in items {try? StorageScanner.trash(item,home:home){calls.append($0.lastPathComponent)}}
                expectEqual(calls,["keep.zip","keep.zip"])
            }
        }
    }
    func lateTreeChanges()throws {
        try fixture {home in
            let app=try app(home,"Editor","com.example.Editor")
            let cache=home.appendingPathComponent("Library/Caches/Writer")
            let drafts=cache.appendingPathComponent("Drafts")
            let data=drafts.appendingPathComponent("old.cache")
            let edited=cache.deletingLastPathComponent().appendingPathComponent("Render")
            let rendered=edited.appendingPathComponent("Parts/frame.cache")
            try file(data,days:40)
            try file(rendered,days:40)
            for dir in [drafts,cache,rendered.deletingLastPathComponent(),edited] {
                try fm.setAttributes([.modificationDate:Date().addingTimeInterval(-40*86400)],ofItemAtPath:dir.path)
            }
            let scanner=CareScanner(home:home,system:false)
            let scan=try scanner.scan(modules:[.cleanup,.applications])
            guard let cacheRow=scan.entries.first(where:{$0.title=="Writer" && $0.selectable}),
                  let renderRow=scan.entries.first(where:{$0.title=="Render" && $0.selectable}),
                  let appRow=scan.entries.first(where:{$0.kind == .app && $0.selectable}) else{throw CocoaError(.fileReadUnknown)}
            var calls=0,writes=0
            func save(_ url:URL)->Set<String> {
                do {try file(url);writes+=1} catch {expectTrue(false)}
                return []
            }
            expectThrows(try scanner.moveToTrash(appRow,running:save(app.appendingPathComponent("Contents/UserData/new.note"))){_ in calls+=1})
            let draft=drafts.appendingPathComponent("new.txt")
            expectThrows(try scanner.moveToTrash(cacheRow,running:save(draft)){_ in calls+=1})
            expectTrue(fm.fileExists(atPath:draft.path))
            expectThrows(try scanner.moveToTrash(renderRow,running:save(rendered)){_ in calls+=1})
            expectEqual(writes,3)
            expectEqual(calls,0)
        }
    }
    func protectedTrees()throws {
        try fixture {home in
            let base=home.appendingPathComponent("Library")
            let derived="Developer/Xcode/DerivedData"
            let paths=["Caches/Repo/.git/HEAD","Caches/Repo/Main.swift","Caches/Backup/Customer.keychain-db",
                       "Caches/Notes/old.pdf","Logs/Notes/report.txt","Caches/old.pdf","Caches/Secret/.hidden",
                       "Caches/Package/Clip.app/file.cache","Caches/Links/value.cache","Caches/Hard/value.cache",
                       derived+"/Project/SourcePackages/checkouts/Core/Package.swift",
                       derived+"/Project/SourcePackages/checkouts/Core/.git/HEAD","Caches/Clean/parts/file.cache",
                       "Logs/Service/debug.log",derived+"/Build/Objects/file.o"]
            for path in paths {try file(base.appendingPathComponent(path),days:40)}
            try fm.createSymbolicLink(at:base.appendingPathComponent("Caches/Links/link"),withDestinationURL:home)
            try fm.linkItem(at:base.appendingPathComponent("Caches/Hard/value.cache"),to:home.appendingPathComponent("other"))
            let old=Date().addingTimeInterval(-40*86400)
            for path in paths {
                var folder=base.appendingPathComponent(path).deletingLastPathComponent()
                while folder.path.hasPrefix(base.path+"/") {
                    try fm.setAttributes([.modificationDate:old],ofItemAtPath:folder.path)
                    folder.deleteLastPathComponent()
                }
            }
            let scanner=CareScanner(home:home,system:false)
            let rows=try scanner.scan(modules:[.cleanup]).entries
            expectEqual(Set(rows.filter(\.selectable).map(\.title)),["Clean","Service","Build"])
            var calls=[String]()
            for row in rows {
                do {try scanner.moveToTrash(row,running:[]){calls.append($0.lastPathComponent)}} catch {}
            }
            expectEqual(calls.sorted(),["Build","Clean","Service"])
        }
    }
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
    private func app(_ home:URL,_ name:String,_ id:String)throws->URL {
        let url=home.appendingPathComponent("Applications/"+name+".app")
        let plist=url.appendingPathComponent("Contents/Info.plist")
        try fm.createDirectory(at:plist.deletingLastPathComponent(),withIntermediateDirectories:true)
        try PropertyListSerialization.data(fromPropertyList:["CFBundleIdentifier":id],format:.xml,options:0).write(to:plist)
        return url
    }
    func cacheOwnership()throws {
        try fixture {home in
            let id="com.example.Editor"
            let cache=home.appendingPathComponent("Library/Caches")
            for name in [id,id+".preview","com.example.EditorPro"] {try file(cache.appendingPathComponent(name),days:40)}
            let scanner=CareScanner(home:home,system:false)
            let modules:Set<CareModule>=[.applications,.cleanup]
            let initial=try scanner.scan(modules:modules)
            guard let cached=try scanner.scan(modules:[.cleanup]).entries.first(where:{$0.title==id && $0.selectable}) else{throw CocoaError(.fileReadUnknown)}
            guard let stale=initial.entries.first(where:{$0.title==id && $0.kind == .leftover}) else{throw CocoaError(.fileReadUnknown)}
            let editor=try app(home,"Writer",id)
            var moved=0
            expectThrows(try scanner.moveToTrash(stale,running:[]){_ in moved+=1})
            expectThrows(try scanner.moveToTrash(cached,running:[]){_ in moved+=1})
            let normal=try scanner.scan(modules:modules)
            expectEqual(normal.entries.filter{$0.kind == .leftover}.map(\.title),["com.example.EditorPro"])
            let running=try CareScanner(home:home,system:false,running:[id]).scan(modules:modules)
            expectEqual(running.entries.filter(\.selectable).map(\.title),["com.example.EditorPro"])
            for row in normal.entries where row.kind == .cache {
                expectTrue(row.selectable)
                expectThrows(try scanner.moveToTrash(row,running:[id]){_ in moved+=1})
            }
            for path in [editor,editor.deletingLastPathComponent(),editor.appendingPathComponent("Contents/Info.plist")] {
                let ignoring=CareScanner(home:home,system:false,ignored:[path.path])
                let report=try ignoring.scan(modules:modules)
                expectFalse(report.entries.contains{$0.kind == .leftover || $0.selectable})
                expectFalse(try ignoring.scan(modules:[.applications]).entries.contains{$0.kind == .leftover})
            }
            try file(editor.appendingPathComponent("Contents/Info.plist"))
            let unreadable=try scanner.scan(modules:modules)
            for cache in normal.entries where cache.kind == .cache {
                expectThrows(try scanner.moveToTrash(cache,running:[]){_ in moved+=1})
            }
            expectFalse(unreadable.entries.contains{$0.kind == .leftover || $0.selectable})
            expectEqual(moved,0)
        }
    }
    func projectFiles()throws {
        let markers=[".git",".hg",".svn","package.json","Package.swift","Cargo.toml","pyproject.toml","go.mod","pom.xml","build.gradle"]
        for (i,marker) in markers.enumerated() {
            try fixture {home in
                let directory=home.appendingPathComponent(i%2==0 ? "Desktop":"Downloads")
                let archive=directory.appendingPathComponent("assets.zip")
                try file(archive)
                let scanner=CareScanner(home:home,system:false)
                let initial=try scanner.scan(modules:[.clutter])
                let space=try StorageScanner.scan(directory,home:home)
                guard let entry=initial.entries.first,entry.selectable,let visible=space.items.first,visible.selectable else {
                    throw CocoaError(.fileReadUnknown)
                }
                try file(directory.appendingPathComponent(marker))
                let refreshed=try scanner.scan(modules:[.clutter])
                let protected=try StorageScanner.scan(directory,home:home)
                expectFalse(refreshed.entries.contains(where:\.selectable))
                expectFalse(protected.items.contains(where:\.selectable))
                var moved=false
                expectThrows(try scanner.moveToTrash(entry,running:[]){_ in moved=true})
                expectThrows(try StorageScanner.trash(visible,home:home){_ in moved=true})
                expectFalse(moved)
            }
        }
    }
    func runningHelpers()throws {
        try fixture {home in
            let parent=try app(home,"Editor","com.example.Editor")
            let nested=try app(home,"Editor.app/Contents/Library/LoginItems/Helper","org.tools.Agent")
            let executable=nested.appendingPathComponent("Contents/MacOS/Agent")
            try file(executable)
            let scanner=CareScanner(home:home,system:false)
            let idle=try scanner.scan(modules:[.applications])
            guard let entry=idle.entries.first,entry.selectable else{throw CocoaError(.fileReadUnknown)}
            var moves=0
            for path in [nested.path,executable.path,executable.path.lowercased(),"com.example.Editor.Helper"] {
                let active=try CareScanner(home:home,system:false,running:[path]).scan(modules:[.applications])
                expectEqual(active.entries.first?.selectable,false)
                expectThrows(try scanner.moveToTrash(entry,running:[path]){_ in moves+=1})
            }
            expectEqual(moves,0)
            try scanner.moveToTrash(entry,running:[parent.path+"Copy/Contents/Agent","com.example.EditorPro"]){_ in moves+=1}
            func changedWhileChecking() throws ->Set<String> {
                try file(parent.appendingPathComponent("updated"))
                return []
            }
            expectThrows(try scanner.moveToTrash(entry,running:(try? changedWhileChecking()) ?? []){_ in moves+=1})
            expectEqual(moves,1)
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
