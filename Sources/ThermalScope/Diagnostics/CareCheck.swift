import AppKit
import ThermalCore

/// Use a synthetic home and an isolated move destination for the whole flow.
@MainActor enum CareCheck {
    static func run() {
        guard CommandLine.arguments.contains("--ui-check") else{exit(2)}
        _=NSApplication.shared
        Task { @MainActor in
            do {try await check();print("PASS: maintenance confirmations, partial refresh and isolated file moves.");exit(0)}
            catch {print("FAIL: "+error.localizedDescription);exit(1)}
        }
        NSApp.run()
    }

    static func check()async throws {
        let fm=FileManager.default
        let home=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:home,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:home)}
        let app=home.appendingPathComponent("Applications/Editor.app")
        let info=app.appendingPathComponent("Contents/Info.plist")
        try fm.createDirectory(at:info.deletingLastPathComponent(),withIntermediateDirectories:true)
        try PropertyListSerialization.data(fromPropertyList:["CFBundleIdentifier":"com.example.Editor"],format:.xml,options:0).write(to:info)
        for name in ["Downloads/trial.zip","Library/Caches/com.example.Unused","Library/Logs/old.log","Library/Caches/com.example.Editor.preview"] {
            let file=home.appendingPathComponent(name)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data(repeating:17,count:8192).write(to:file)
            try fm.setAttributes([.modificationDate:Date(timeIntervalSince1970:60)],ofItemAtPath:file.path)
        }
        let modules:Set<CareModule>=[.cleanup,.applications,.clutter]
        let bin=home.appendingPathComponent("simulated-bin")
        try fm.createDirectory(at:bin,withIntermediateDirectories:true)
        // Supply a file in place of a folder to exercise the inaccessible flag.
        try Data([1]).write(to:home.appendingPathComponent("Library/Preferences"))
        let store=CareStore(fixture:CareFileOperations(
            scan:{CareScanner(home:home,system:false,ignored:$0,running:$1)},running:{[]},
            move:{source in
                guard source.path.hasPrefix(home.path+"/") else{throw CocoaError(.fileWriteNoPermission)}
                try FileManager.default.moveItem(at:source,to:bin.appendingPathComponent(source.lastPathComponent))
            }))
        func settle()async throws {
            let deadline=Date().addingTimeInterval(5)
            while store.busy {
                guard Date()<deadline else{throw ScopeError.message("Maintenance check timed out")}
                try await Task.sleep(nanoseconds:10_000_000)
            }
        }
        store.scan(modules)
        try await settle()
        guard store.report.inaccessible.contains(.cleanup) else{throw ScopeError.message("Missing unreadable fixture")}
        store.screen = .module(.applications)
        guard let editor=store.visible.first(where:{$0.kind == .app && $0.selectable}),
              let residue=store.visible.first(where:{$0.kind == .leftover && $0.selectable}) else {
            throw ScopeError.message("Missing app and leftover fixtures")
        }
        store.selection=[residue.id,editor.id]
        store.filter = .leftover;store.query="Unused"
        guard store.chosen.isEmpty else {throw ScopeError.message("Mixed uninstall and file cleanup reached review")}
        store.requestCleanup()
        guard store.review==nil else{throw ScopeError.message("Accepted a mixed batch")}
        store.filter=nil;store.query="";store.selection=[residue.id]
        store.requestUninstall(editor)
        guard store.review==nil else{throw ScopeError.message("Uninstall accepted a file selection")}
        store.selection=[]
        store.requestUninstall(editor)
        guard let cancelled=store.review,cancelled.uninstall,cancelled.entries.map(\.id)==[editor.id] else {
            throw ScopeError.message("Uninstall confirmation was not isolated")
        }
        store.dismissReview();store.move(cancelled)
        guard !store.busy,fm.fileExists(atPath:app.path) else {throw ScopeError.message("Replayed a cancelled uninstall")}
        store.ignore(app)
        guard !store.candidates.contains(where:{$0.kind == .leftover || $0.kind == .cache}) else {
            throw ScopeError.message("New exclusion retained stale cache permissions")
        }
        store.restore(app.path)
        store.enabled=modules;store.scanEnabled();try await settle()

        store.screen = .assistant
        guard let zip=store.candidates.first(where:{$0.kind == .archive}),let log=store.candidates.first(where:{$0.kind == .log}),
              let cache=store.candidates.first(where:{$0.kind == .cache}) else {
            throw ScopeError.message("Missing assistant candidates")
        }
        store.selection=[zip.id];store.requestCleanup()
        guard let stale=store.review else{throw ScopeError.message("No file confirmation")}
        store.selection=[log.id];store.move(stale)
        guard !store.busy,store.review==nil else{throw ScopeError.message("Changed selection reused an old confirmation")}
        store.selection=[zip.id];store.requestCleanup()
        guard let batch=store.review,!batch.uninstall else{throw ScopeError.message("Missing cleanup confirmation")}
        store.move(batch);try await settle()
        guard try fm.contentsOfDirectory(atPath:bin.path)==["trial.zip"],store.report.finished==modules,
              store.report.inaccessible.contains(.cleanup),Set(store.candidates.map(\.id))==[residue.id,log.id,cache.id] else {
            throw ScopeError.message("Partial assistant refresh lost untouched modules or moved unreviewed files")
        }
        store.selection=[log.id];store.requestCleanup()
        guard let other=store.review else{throw ScopeError.message("Untouched module lost its actions")}
        store.move(other);try await settle()
        guard fm.fileExists(atPath:bin.appendingPathComponent("old.log").path) else{throw ScopeError.message("Untouched scanner lost its proof")}
        store.screen = .module(.applications)
        store.requestUninstall(editor)
        guard let uninstall=store.review else{throw ScopeError.message("Independent uninstall unavailable")}
        store.move(uninstall);try await settle()
        guard fm.fileExists(atPath:bin.appendingPathComponent("Editor.app").path),
              fm.fileExists(atPath:home.appendingPathComponent("Library/Caches/com.example.Unused").path),
              fm.fileExists(atPath:home.appendingPathComponent("Library/Caches/com.example.Editor.preview").path) else {
            throw ScopeError.message("Uninstall did not move exactly the reviewed app")
        }
        store.scan([.cleanup,.clutter],replaceAll:true);try await settle()
        guard let cached=store.candidates.first(where:{$0.kind == .cache}) else{throw ScopeError.message("Missing cache fixture")}
        try fm.createDirectory(at:info.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Data([0]).write(to:info)
        store.scan([.applications]);try await settle()
        store.screen = .assistant
        store.selection=[cached.id];store.requestCleanup()
        guard store.review==nil,!store.candidates.contains(where:{$0.kind == .cache || $0.kind == .leftover}),
              store.report.finished==modules else {
            throw ScopeError.message("Partial app refresh retained invalid cache permissions")
        }
        store.enabled=[.clutter];store.scanEnabled();try await settle()
        guard store.report.finished==[.clutter],store.candidates.isEmpty else{throw ScopeError.message("Full scan retained old modules")}
    }
}
