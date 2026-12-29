import Foundation
import ThermalCore

struct StorageTests {
    func finderProtection()throws {
        for package in [true,false] {
            try sandbox {home in
                let parent=home.appendingPathComponent("Client")
                var folder=parent.appendingPathComponent("Archive.project")
                let clips=folder.appendingPathComponent("Clips")
                try FileManager.default.createDirectory(at:clips,withIntermediateDirectories:true)
                let data=Data(repeating:1,count:8192)
                try data.write(to:clips.appendingPathComponent("take.wav"))
                try data.write(to:home.appendingPathComponent("Copy.wav"))
                let before=try StorageScanner.scan(home,home:home)
                guard let item=before.largest.first(where:{$0.name=="take.wav"}),item.selectable,
                      let client=before.items.first(where:{$0.name=="Client"}),client.selectable else{throw CocoaError(.fileReadUnknown)}
                var flags=URLResourceValues()
                if package {flags.isPackage=true} else {flags.isHidden=true}
                try folder.setResourceValues(flags)
                let after=try StorageScanner.scan(home,home:home)
                expectEqual(after.items.filter(\.selectable).map(\.name),["Copy.wav"])
                expectFalse(try StorageScanner.scan(clips,home:home).items.contains(where:\.selectable))
                expectTrue(try StorageScanner.duplicates(after.largest,home:home).isEmpty)
                expectTrue(try StorageScanner.duplicates(before.largest,home:home).isEmpty)
                var moved=false
                for row in [item,client] {
                    expectThrows(try StorageScanner.trash(row,home:home){_ in moved=true})
                }
                expectFalse(moved)
            }
        }
    }
    private func sandbox(_ test:(URL)throws->Void)throws {
        let fm=FileManager.default
        let url=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:url,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:url)}
        try test(url)
    }
    func survey()throws {
        try sandbox {root in
            let fm=FileManager.default
            for name in ["Sample.app",".codex","Project/.git","Downloads"] {
                try fm.createDirectory(at:root.appendingPathComponent(name),withIntermediateDirectories:true)
            }
            for name in ["Sample.app/Binary",".codex/data","Project/work","Downloads/video.mp4","hard"] {
                try Data(repeating:42,count:16000).write(to:root.appendingPathComponent(name))
            }
            try fm.linkItem(at:root.appendingPathComponent("hard"),to:root.appendingPathComponent("second"))
            try fm.createSymbolicLink(at:root.appendingPathComponent("alias"),withDestinationURL:root)
            try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:12)],ofItemAtPath:root.appendingPathComponent("Downloads/video.mp4").path)
            let scan=try StorageScanner.scan(root,home:root)
            expectEqual(scan.count,5)
            expectEqual(scan.items.reduce(Int64(0)){$0+$1.bytes},scan.bytes)
            expectEqual(scan.tools.map(\.name),[".codex"])
            expectEqual(scan.largest.filter(\.selectable).map(\.name),["video.mp4"])
            expectEqual(scan.older.map(\.name),["video.mp4"])
            expectFalse(scan.items.first{$0.name=="Sample.app"}?.browsable ?? true)
            expectThrows(try StorageScanner.scan(root,home:root,cancelled:{true}))
            let project=try StorageScanner.scan(root.appendingPathComponent("Project"),home:root)
            expectTrue(project.largest.allSatisfy{!$0.selectable})
        }
    }
    func markerOrdering()throws {
        try sandbox {root in
            let fm=FileManager.default
            let markers=[".git",".hg",".svn","package.json","Package.swift","Cargo.toml","pyproject.toml","go.mod","pom.xml","build.gradle"]
            for (i,marker) in markers.enumerated() {
                let dir=root.appendingPathComponent("Repo-\(i)")
                try fm.createDirectory(at:dir.appendingPathComponent("AA"),withIntermediateDirectories:true)
                try Data(repeating:7,count:4096).write(to:dir.appendingPathComponent("AA/before.dat"))
                try Data(repeating:1,count:4096).write(to:dir.appendingPathComponent(marker))
            }
            let ordinary=root.appendingPathComponent("相册 📷")
            try fm.createDirectory(at:ordinary,withIntermediateDirectories:true)
            try Data(repeating:9,count:4096).write(to:ordinary.appendingPathComponent("照片.jpg"))
            let report=try StorageScanner.scan(root,home:root)
            expectEqual(report.count,21)
            expectEqual(report.items.filter(\.selectable).map(\.name),["相册 📷"])
            expectEqual(report.largest.filter(\.selectable).map(\.name),["照片.jpg"])
            for i in 0..<520 {try Data().write(to:ordinary.appendingPathComponent("empty-\(i)"))}
            var progress=[Int]()
            expectThrows(try StorageScanner.scan(ordinary,home:root,cancelled:{!progress.isEmpty},progress:{progress.append($0)}))
            expectTrue(progress.count==1 && (progress.first ?? 0)>0)
            guard let folder=report.items.first(where:\.selectable) else{throw CocoaError(.fileNoSuchFile)}
            expectThrows(try StorageScanner.trash(folder,home:root){_ in})
        }
    }
    func trashDirectories()throws {
        try sandbox {root in
            let fm=FileManager.default
            let base=root.appendingPathComponent("Downloads")
            for folder in ["Album/Exports","Empty","Bin","Stale/Layers","Growing","Swap","NewProject"] {
                try fm.createDirectory(at:base.appendingPathComponent(folder),withIntermediateDirectories:true)
            }
            for file in ["Album/Exports/clip.mov","Album/.DS_Store","Stale/Layers/sample.txt","Swap/book.pdf","NewProject/file.txt"] {
                try Data(repeating:42,count:4096).write(to:base.appendingPathComponent(file))
            }
            try Data().write(to:base.appendingPathComponent("Empty.txt"))
            let top=try StorageScanner.scan(root,home:root)
            expectFalse(top.items.contains{$0.name=="Downloads" && $0.selectable})
            let result=try StorageScanner.scan(base,home:root)
            func item(_ name:String)throws->StorageEntry {
                guard let row=result.items.first(where:{$0.name==name}) else{throw CocoaError(.fileNoSuchFile)}
                return row
            }
            let album=try item("Album"),empty=try item("Empty"),file=try item("Empty.txt")
            expectTrue(album.directory && album.browsable && album.selectable)
            expectEqual(album.fileCount,2)
            expectTrue(empty.selectable && empty.bytes==0 && file.selectable && file.bytes==0)
            let bin=base.appendingPathComponent("Bin")
            var calls=[String]()
            func simulatedTrash(_ source:URL)throws {
                calls.append(source.lastPathComponent)
                try fm.moveItem(at:source,to:bin.appendingPathComponent(source.lastPathComponent))
            }
            try StorageScanner.trash(album,home:root,move:simulatedTrash)
            try StorageScanner.trash(empty,home:root,move:simulatedTrash)
            try StorageScanner.trash(file,home:root,move:simulatedTrash)
            expectTrue(fm.fileExists(atPath:bin.appendingPathComponent("Album/Exports/clip.mov").path))
            expectThrows(try StorageScanner.trash(album,home:root,move:simulatedTrash))
            try Data(repeating:11,count:4096).write(to:base.appendingPathComponent("Stale/Layers/sample.txt"))
            expectThrows(try StorageScanner.trash(item("Stale"),home:root,move:simulatedTrash))
            try Data().write(to:base.appendingPathComponent("Growing/added"))
            expectThrows(try StorageScanner.trash(item("Growing"),home:root,move:simulatedTrash))
            try fm.moveItem(at:base.appendingPathComponent("Swap"),to:base.appendingPathComponent("Other"))
            try fm.createSymbolicLink(at:base.appendingPathComponent("Swap"),withDestinationURL:bin)
            expectThrows(try StorageScanner.trash(item("Swap"),home:root,move:simulatedTrash))
            try Data().write(to:base.appendingPathComponent("NewProject/package.json"))
            expectThrows(try StorageScanner.trash(item("NewProject"),home:root,move:simulatedTrash))
            expectThrows(try StorageScanner.trash(StorageEntry(path:bin.path,bytes:42),home:root,move:simulatedTrash))
            expectEqual(calls,["Album","Empty","Empty.txt"])
        }
    }
    func directoryGuards()throws {
        try sandbox {root in
            let fm=FileManager.default
            for name in ["Container/Sub/Test.app","Source/Repo/.git","Restricted","Links","HardLinks","Secret","Many"] {
                try fm.createDirectory(at:root.appendingPathComponent(name),withIntermediateDirectories:true)
            }
            for file in ["Container/Sub/Test.app/Exec","Source/Repo/asset","Restricted/.hidden","Links/data","HardLinks/a","Secret/cert.pem"] {
                try Data(repeating:1,count:8192).write(to:root.appendingPathComponent(file))
            }
            try fm.createSymbolicLink(at:root.appendingPathComponent("Links/alias"),withDestinationURL:root)
            try fm.linkItem(at:root.appendingPathComponent("HardLinks/a"),to:root.appendingPathComponent("HardLinks/b"))
            for i in 0...StorageScanner.limit {
                try Data(repeating:4,count:2048).write(to:root.appendingPathComponent("Many/\(i)"))
            }
            let report=try StorageScanner.scan(root,home:root)
            expectEqual(report.items.filter(\.selectable).map(\.name),["Many"])
            expectEqual(report.largest.count,StorageScanner.limit)
            let many=try StorageScanner.scan(root.appendingPathComponent("Many"),home:root)
            expectEqual(many.items.count,StorageScanner.limit+1)
            expectTrue(many.items.allSatisfy(\.selectable))
            guard let folder=report.items.first(where:{$0.name=="Many"}) else{return}
            let outside=try StorageScanner.scan(root,home:root.appendingPathComponent("Links"))
            expectFalse(outside.items.contains(where:\.selectable))
            expectThrows(try StorageScanner.trash(folder,home:root.appendingPathComponent("Links")){_ in})
            let copies=try StorageScanner.duplicates([folder],home:root)
            expectTrue(copies.isEmpty)
        }
    }
    func resourceForks()throws {
        try sandbox {root in
            let fm=FileManager.default
            func resource(_ name:String)->URL {root.appendingPathComponent(name+"/..namedfork/rsrc")}
            let common=Data(repeating:42,count:270_000)
            for name in ["A","B","C","plain"] {
                try Data(repeating:7,count:8192).write(to:root.appendingPathComponent(name))
                if name != "plain" {try (common+Data([name=="B" ? 2:1])).write(to:resource(name))}
            }
            let scan=try StorageScanner.scan(root,home:root)
            let groups=try StorageScanner.duplicates(scan.largest,home:root)
            expectEqual(groups.map{$0.map(\.name)},[["A","C"]])
            var reads=0
            expectThrows(try StorageScanner.duplicates(scan.largest.filter{$0.name != "plain"},home:root,cancelled:{reads+=1;return reads==4}))
            let unavailable=root.appendingPathComponent("unreadable")
            try Data(repeating:7,count:8192).write(to:unavailable)
            try fm.setAttributes([.posixPermissions:0],ofItemAtPath:unavailable.path)
            defer {try? fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:unavailable.path)}
            if !fm.isReadableFile(atPath:unavailable.path) {
                let retry=try StorageScanner.scan(root,home:root)
                expectEqual(try StorageScanner.duplicates(retry.largest,home:root).map{$0.map(\.name)},[["A","C"]])
            }
            var moved=[String]()
            func move(_ file:URL) {moved.append(file.lastPathComponent)}
            let rows=Dictionary(uniqueKeysWithValues:scan.items.map{($0.name,$0)})
            expectThrows(try StorageScanner.trash(rows["B"]!,keeping:rows["A"]!,home:root,move:move))
            guard let group=groups.first,group.count==2 else{return}
            let keeper=group[0],copy=group[1]
            expectThrows(try StorageScanner.trash(copy,home:root,move:move))
            expectThrows(try StorageScanner.trash(keeper,keeping:copy,home:root,move:move))
            expectThrows(try StorageScanner.trash(copy,keeping:rows["plain"]!,home:root,move:move))
            try StorageScanner.trash(copy,keeping:keeper,home:root,move:move)
            try (common+Data([4])).write(to:resource("A"))
            expectThrows(try StorageScanner.trash(copy,keeping:keeper,home:root,move:move))
            expectEqual(moved,["C"])
        }
    }
    func duplicates()throws {
        try sandbox {root in
            let data=Data(repeating:10,count:8192)
            for f in ["a","b","c"] {try (f=="c" ? Data(repeating:11,count:data.count):data).write(to:root.appendingPathComponent(f))}
            let scan=try StorageScanner.scan(root,home:root)
            let groups=try StorageScanner.duplicates(scan.largest,home:root)
            expectEqual(groups.map{$0.map(\.name)},[["a","b"]])
            guard let group=groups.first,group.count==2 else{return}
            let original=group[0],copy=group[1]
            var moved=[String]()
            try StorageScanner.trash(copy,keeping:original,home:root){moved.append($0.path)}
            expectEqual(moved,[copy.path])
            try data.write(to:URL(fileURLWithPath:original.path),options:.atomic)
            expectThrows(try StorageScanner.trash(copy,keeping:original,home:root){moved.append($0.path)})
            try FileManager.default.removeItem(atPath:copy.path)
            try FileManager.default.createSymbolicLink(atPath:copy.path,withDestinationPath:original.path)
            expectThrows(try StorageScanner.trash(copy,home:root){moved.append($0.path)})
            expectEqual(moved,[copy.path])
        }
    }
    func taskProtection() {
        func row(_ name:String,_ pid:Int32,_ parent:Int32)->ProcessReading {
            ProcessReading(pid:pid,parentPID:parent,uid:501,started:1,name:name,cpu:0,memory:0)
        }
        let rows=[row("Xcode",10,1),row("build-service",11,10),row("swift-frontend",12,11),
                  row("Terminal",20,1),row("Codex",21,20),row("Finder",30,1),row("Safari",31,1)]
        expectEqual(ProcessTaskGuard.protectedPIDs(rows),Set<Int32>([10,11,12,20,21]))
        expectTrue(ProcessTaskGuard.protectedPIDs(rows.filter{$0.pid != 12 && $0.pid != 21}).isEmpty)
        expectEqual(ProcessTaskGuard.protectedPIDs([row("cargo",50,51),row("helper",51,50)]),Set<Int32>([50,51]))
    }
    func cacheProtocol()throws {
        for apple in [false,true] {
            try FanControlPolicy.validate(ControlRequest("purge-cache"),appleSilicon:apple)
            expectThrows(try FanControlPolicy.validate(ControlRequest("purge-cache",label:"arg"),appleSilicon:apple))
            expectThrows(try FanControlPolicy.validate(ControlRequest("purge-cache",duration:5),appleSilicon:apple))
            expectThrows(try FanControlPolicy.validate(ControlRequest("purge-cache",continuous:false),appleSilicon:apple))
        }
    }
}
