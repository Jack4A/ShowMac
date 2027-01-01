import AppKit
import SwiftUI
import ThermalCore
import WidgetShared
import WidgetUI

/// Exercise the old-system branches with isolated fixtures on a current runner.
@MainActor enum CompatibilityUICheck {
    // Exercise AppKit selection delivery with an isolated window, including
    // the return trip from preferences and the remembered page of each group.
    private static func checkSidebar(_ model:AppModel)throws {
        let host=NSHostingView(rootView:ConsoleSidebar(model:model))
        let window=NSWindow(contentRect:NSRect(x:-10000,y:-10000,width:ConsoleSidebar.width,height:700),
                            styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView=host
        host.layoutSubtreeIfNeeded()
        guard let scroll=descendants(host).compactMap({$0 as? SidebarScrollView}).first,
              let table=scroll.documentView as? NSTableView else {
            throw ScopeError.message("Missing sidebar table")
        }
        scroll.contentView.scroll(to:NSPoint(x:60,y:500))
        table.scrollRowToVisible(table.numberOfRows-1)
        guard scroll.contentView.bounds.origin == .zero else {throw ScopeError.message("Sidebar scrolled out of view")}
        func select(_ title:String)throws {
            guard let index=(0..<table.numberOfRows).first(where:{row in
                (table.view(atColumn:0,row:row,makeIfNecessary:true) as? NSTableCellView)?.textField?.stringValue==L(title)
            }) else {throw ScopeError.message("Missing sidebar title: "+title)}
            table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)
            host.layoutSubtreeIfNeeded()
        }
        for group in ConsoleGroup.allCases {
            try select(group.title)
            guard model.tab==0,model.navigation.page==group.pages.first else {
                throw ScopeError.message("Incorrect initial page in "+group.rawValue)
            }
            for page in group.pages {
                model.navigation.selectPage(page)
                try select("状态栏与小组件")
                guard model.tab==1,model.navigation.preferencesSection == .display else {
                    throw ScopeError.message("Display preferences did not open")
                }
                try select(group.title)
                guard model.tab==0,model.navigation.page==page else {
                    throw ScopeError.message("Sidebar selection lost "+page.rawValue)
                }
            }
            model.navigation.selectPage(group.pages[0])
        }
        try select("设置")
        guard model.tab==1,model.navigation.preferencesSection == .general else {throw ScopeError.message("Settings did not open")}
        try select("实时监测")
        guard model.tab==0,model.navigation.page == .metrics else {throw ScopeError.message("Monitor did not reopen")}
    }

    private static func checkWidgetPersistence(_ model:AppModel,snapshot:WidgetSnapshot,layouts:WidgetLayouts)throws {
        let suite="local.showmac.widget-check."+UUID().uuidString
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let file=directory.appendingPathComponent("status.json")
        guard let defaults=UserDefaults(suiteName:suite) else{throw ScopeError.message("No widget test suite")}
        defer {
            defaults.removePersistentDomain(forName:suite)
            try? FileManager.default.removeItem(at:directory)
        }
        let publisher=WidgetPublisher(preferences:defaults)
        guard !publisher.enabled else {throw ScopeError.message("Unexpected live widget publication")}
        publisher.save(layouts,model:model)
        guard WidgetPublisher(preferences:defaults).layouts==layouts else {
            throw ScopeError.message("Widget settings did not survive a new publisher")
        }
        try WidgetStorage.write(snapshot,to:file)
        guard let loaded=WidgetStorage.read(from:file),loaded==snapshot else {
            throw ScopeError.message("Widget file lost custom readings")
        }
        for size in WidgetCardSize.allCases {
            let view=WidgetStatusContent(snapshot:loaded,date:loaded.date,size:size)
            guard view.layout==layouts[size] else {throw ScopeError.message("Extension read a different layout")}
        }
    }

    private static func checkRecentReports() throws {
        var recent=RecentSpaceReports()
        let start=Date()
        for index in 0...6 {
            recent.remember(StorageSurvey(root:"/sample/\(index)",count:index),at:start)
        }
        guard recent.lookup("/sample/0",now:start)==nil,
              recent.lookup("/sample/6",now:start.addingTimeInterval(59))?.report.count==6,
              recent.lookup("/sample/6",now:start.addingTimeInterval(60))==nil,
              recent.lookup("/sample/6",now:start.addingTimeInterval(-1))==nil else {
            throw ScopeError.message("Storage history bounds or expiration failed")
        }
    }

    private static func checkScanMotion() throws {
        func keys(_ layer:CALayer)->[String] {
            (layer.animationKeys() ?? []) + (layer.sublayers ?? []).flatMap(keys)
        }
        for dark in [false,true] {
            let still=ScanArtwork(animated:false,dark:dark).build()
            let active=ScanArtwork(animated:true,dark:dark).build()
            guard keys(still.root).isEmpty,still.halo.contents != nil,
                  Set(keys(active.root)).isSuperset(of:["position","transform.rotation.z","opacity"]) else {
                throw ScopeError.message("Scan activity or reduced motion failed")
            }
            for subject in ScanSubject.allCases {
                guard subject.available else{throw ScopeError.message("Missing scan artwork in app bundle")}
                let reduced=ScanArtwork(animated:false,dark:dark).build(subject:subject)
                let motion=ScanArtwork(animated:true,dark:dark).build(subject:subject)
                guard keys(reduced.root).isEmpty,
                      Set(keys(motion.root)).isSuperset(of:["position","transform.translation.y","opacity"]) else {
                    throw ScopeError.message("Storage or maintenance scan motion failed")
                }
            }
        }
    }

    static func run(classic:Bool=true) {
        guard CommandLine.arguments.contains("--ui-check") else {print("Use --compatibility-ui-check --ui-check.");exit(2)}
        setenv("THERMALSCOPE_CLASSIC_UI",classic ? "1":"0",1)
        _=NSApplication.shared
        let key=Bundle.main.bundleIdentifier ?? "local.jack.ThermalScope"
        let before=NSDictionary(dictionary:UserDefaults.standard.persistentDomain(forName:key) ?? [:])
        AppLocalization.shared.set(ProcessInfo.processInfo.environment["THERMALSCOPE_CAPTURE_LANGUAGE"] == "en" ? "en":"zh-Hans")
        let model=AppModel()
        model.shutdown()
        do {
            try checkScanMotion()
            try checkRecentReports()
            try checkSidebar(model)
            guard !GlassPreference.supports(reduced:true,highContrast:false),
                  !GlassPreference.supports(reduced:false,highContrast:true),
                  !GlassPreference.supports(reduced:true,highContrast:true) else {
                throw ScopeError.message("Accessibility preferences must override glass")
            }
            let navigation=DiagnosticNavigation()
            navigation.showMetric(.cpuUsage)
            navigation.go(.processes)
            guard navigation.page == .processes,navigation.metric==nil,navigation.section == .processes else {
                throw ScopeError.message("Process shortcut did not open the process tab")
            }
            navigation.selectPage(.history)
            navigation.page = .tokens
            navigation.openGroup(.diagnostics)
            guard navigation.page == .history,navigation.section==nil else {
                throw ScopeError.message("Returning to diagnostics lost the selected tab")
            }
            navigation.go(.findings)
            guard navigation.page == .optimization,navigation.section == .findings else {
                throw ScopeError.message("Findings shortcut did not override the selected tab")
            }
            let grouped=ConsoleGroup.allCases.flatMap(\.pages)
            let expectedPages=ConsolePage.allCases.filter{$0 != .metrics && !(AppDistribution.isAppStore && $0 == .macMini)}
            guard grouped.count==expectedPages.count,Set(grouped)==Set(expectedPages) else {
                throw ScopeError.message("Every secondary page must belong to exactly one group")
            }
            let end=Calendar.current.date(bySettingHour:16,minute:0,second:0,of:Date())!
            model.statusPanel=StatusPanelConfiguration()
            model.applyMenuPreset(0)
            var evidence:[String:RenderEvidence]=[:]
            // Keep the sustained-load fixture for regression tests. The public
            // gallery uses a separate, everyday example with the same native views.
            let gallery=ProcessInfo.processInfo.environment["THERMALSCOPE_GALLERY"]=="1"
            let load:[Double]=[18,22,21,28,36,31,26,23,27,35,39,32,28,30,26,27,36,47,40,33,29,24,31,34,28]
            for index in 0..<25 {
                let temperature=Double([56,58,61,60,64,67,64,63,60,59,61,65,72,75,71,69,71,76,81,85,82,79,81,83,84][index])-(gallery ? Double(max(0,index-7))*1.25:0)
                let watts=Double([18,21,24,30,32,27,26,25,20,22,24,30,43,39,34,36,38,51,52,45,46,51,49,44,47][index])
                let probes=[HardwareSensorReading(key:"PSTR",label:"PSTR",kind:.power,value:watts),
                            HardwareSensorReading(key:"PG0R",label:"PG0R",kind:.power,value:watts*0.2),
                            HardwareSensorReading(key:"VD0R",label:"VD0R",kind:.voltage,value:20.3),
                            HardwareSensorReading(key:"ID0R",label:"ID0R",kind:.current,value:2.12)]
                let sample=Snapshot(date:end.addingTimeInterval(Double(index-24)*5),cpuUsage:gallery ? load[index]:(index>15 ? 95:Double(index*4)),sensors:[SensorReading(key:"TC0P",label:"CPU",celsius:temperature),SensorReading(key:"TG0P",label:"GPU",celsius:index==24 ? 50:Double(41+index/3)+2*sin(Double(index)*0.8)),SensorReading(key:"TH0x",label:"Storage",celsius:Double(35+index/8))],fans:[FanReading(id:0,rpm:Double(1100+index*16+index%5*4),minimum:1000,maximum:6000,manual:false,controllable:true)],speedLimit:100,schedulerLimit:100,availableCPUs:8,totalCPUs:8,thermalState:0,thermalWarning:nil,turbo:.unsupported,acPower:true,lowPower:false,smcAvailable:true,memoryPressure:.normal,additionalSensors:probes)
                let network=NetworkSpeed(
                    download:Double([3,5,2,8,6,9,4,7,5,10,6,4,8][index%13])*1_550_000,
                    upload:Double([6,3,4,7,2,5,3,8,7,4,5][index%11])*96_000)
                model.readings.update(sample,network:network,publish:false)
                // Exercise a double-digit used value next to a 32 GB capacity at the minimum window width.
                let telemetry=try JSONDecoder().decode(SystemTelemetry.self,from:JSONSerialization.data(withJSONObject:["date":sample.date.timeIntervalSinceReferenceDate,"memoryUsed":15.6*1_073_741_824.0,"memoryTotal":32*1_073_741_824.0,"compressedMemory":1_280_000_000.0,"swapUsed":536_870_912.0,"batteryPercent":65.0]))
                model.readings.update(telemetry,publish:false)
                model.metricHistory.record(sample,telemetry:telemetry,network:network,publish:false)
                model.diagnostics.receive(sample,telemetry:telemetry,processes:model.processes,power:model.optimization)
                model.timeline.append(sample,mode:index<12 ? "系统自动":"均衡",publish:false)
            }
            model.timeline.resumeVisualUpdates()
            model.electricity.resume()
            // Keep example records inside the displayed day, including captures after midnight.
            let energyEnd=Calendar.current.startOfDay(for:Date()).addingTimeInterval(12*3600)
            for day in (0..<126).reversed() where day%9 != 3 && day%11 != 5 {
                let date=Calendar.current.date(byAdding:.day,value:-day,to:energyEnd)!
                for hour in day==0 ? Array(7...15):[10] {
                    let start=Calendar.current.date(bySettingHour:hour,minute:0,second:0,of:date)!
                    let count=day==0 ? 250:24+(day*37)%255
                    for i in 0...count {
                        let watts=24+Double((hour*17+day*13)%40)+8*sin(Double(i)*0.08)+Double(i%5)
                        model.electricity.recordPower(watts,source:.system,at:start.addingTimeInterval(Double(i)*12),publish:false)
                    }
                }
            }
            for index in 0...60 {
                let load=Double([18,24,32,26,20,24,43,34,38,52,46,49,47][index/5])
                let watts=load+3*sin(Double(index)*0.7)+Double(index%4)
                model.electricity.recordPower(watts,source:.system,at:end.addingTimeInterval(Double(index-60)*2),publish:false)
            }
            model.electricity.resumeVisualUpdates()
            model.electricity.selectSource(.system);model.electricity.rate=0.6;model.electricity.currency="CNY"
            var tokenPreview:[TokenUsageEvent]=[]
            let models=["Claude Sonnet","GPT-5","Gemini Pro","GPT-5 mini"]
            for day in (0..<126).reversed() where day%11 != 5 && day%13 != 3 {
                let start=Calendar.current.date(byAdding:.day,value:-day,to:Calendar.current.startOfDay(for:energyEnd))!
                let requests=4+(day*43+day*day*17+39)%79
                for index in 0..<requests {
                    let i=index%4
                    let provider:TokenProvider=[.claude,.codex,.gemini,.cursor][i]
                    let input=Int64((1900+(day+index*37)%2400)*[4,6,2,1][i])
                    let counts=TokenCounts(input:input,output:input/Int64(4+i+day%6),cacheRead:input*Int64(5+i)/10)
                    let date=start.addingTimeInterval(Double(7*3600+index*675))
                    tokenPreview.append(TokenUsageEvent(id:"preview-\(day)-\(index)",provider:provider,date:date,model:models[i],counts:counts))
                }
            }
            model.tokens.setPreview(tokenPreview)
            let now=Date()
            let additional=[AgentQuotaWindow(provider:.claude,window:"five_hour",minutes:300,usedPercent:22,resetsAt:now.addingTimeInterval(7200),observedAt:now),
                            AgentQuotaWindow(provider:.claude,window:"seven_day",minutes:10080,usedPercent:49,resetsAt:now.addingTimeInterval(345600),observedAt:now)]
            model.tokens.setPreviewQuotas(model.tokens.quotas+additional)
            let usage:[(String,Int,Double,Double,UInt64)]=[("Xcode",12,81.6,73.4,2860),("Safari",18,23.2,19.8,1980),("Codex",7,18.1,13.3,938),("Finder",2,6.8,2.3,462),("Music",3,2.5,1.8,264)]
            model.processes.setPreviewUsage(usage.map{ApplicationUsage(id:$0.0,name:$0.0,count:$0.1,cpu:$0.2,average:$0.3,memory:$0.4*1048576,protected:$0.0=="Xcode")})
            let workspace=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at:workspace,withIntermediateDirectories:true)
            defer {try? FileManager.default.removeItem(at:workspace)}
            for (index,name) in ["Archive.zip","Recording.mov","Slides.pdf","Report.csv","Notes.txt"].enumerated() {
                try Data(repeating:14,count:(5-index)*128*1024).write(to:workspace.appendingPathComponent(name))
            }
            let album=workspace.appendingPathComponent("Photos")
            try FileManager.default.createDirectory(at:album,withIntermediateDirectories:true)
            for i in 1...3 {try Data(repeating:UInt8(i),count:340_000).write(to:album.appendingPathComponent("Photo \(i).jpg"))}
            let downloads=try StorageScanner.scan(workspace,home:workspace)
            guard downloads.items.filter(\.selectable).count==6,downloads.items.first?.directory==true else {throw ScopeError.message("Storage selection fixture failed")}
            var count=0
            let fullscreen=CGSize(width:1728,height:1060)
            for theme in ["light","dark"] {
                model.theme=theme
                for page in [ConsolePage.metrics,.thermal,.sensors,.optimization,.electricity] {
                    model.tab=0;model.navigation.metric=nil;model.navigation.page=page
                    evidence[theme+"-"+page.rawValue]=try render(ConsoleShell(model:model),name:theme+"-"+page.rawValue,size:CGSize(width:1000,height:760))
                    _=try render(ConsoleShell(model:model),name:theme+"-"+page.rawValue+"-full",size:fullscreen);count+=1
                    count+=1
                    if page == .metrics {
                        _=try render(ConsoleShell(model:model),name:theme+"-metrics-laptop",size:CGSize(width:1440,height:900));count+=1
                        _=try render(ConsoleShell(model:model),name:theme+"-metrics-ultrawide",size:CGSize(width:2560,height:1080));count+=1
                    }
                    if page == .sensors || page == .thermal {
                        _=try render(ConsoleShell(model:model),name:theme+"-"+page.rawValue+"-compact",size:ConsoleShell.minimumWindowSize);count+=1
                    }
                }
                let lid=ClamshellModeModel(readEnvironment:{ClamshellEnvironment(portable:true,acPower:true,sleepDisabled:false)})
                lid.setTimer(minutes:60)
                let options=ClamshellModeSettings(mode:lid,busy:false)
                _=try render(options.preferredColorScheme(model.colorScheme),name:theme+"-mac-mini-mode-popover",size:CGSize(width:540,height:110));count+=1
                if !AppDistribution.isAppStore {
                    model.navigation.page = .macMini
                    _=try render(ConsoleShell(model:model),name:theme+"-macMini",size:ConsoleShell.minimumWindowSize);count+=1
                }
                model.navigation.page = .device
                model.device.previewMetrics(at:model.metricHistory.end)
                for (index,tab) in DeviceTab.allCases.enumerated() {
                    model.device.tab=tab
                    _=try render(ConsoleShell(model:model),name:theme+"-device-"+String(index),size:ConsoleShell.minimumWindowSize);count+=1
                    if index==0 {_=try render(ConsoleShell(model:model),name:theme+"-device-full",size:fullscreen);count+=1}
                }
                _=try render(LiveDashboard(model:model),name:theme+"-dashboard-popover",size:CGSize(width:1120,height:810));count+=1
                _=try render(LiveDashboard(model:model),name:theme+"-dashboard-compact-popover",size:ConsoleShell.minimumWindowSize);count+=1
                _=try render(LiveDashboard(model:model),name:theme+"-dashboard-wide-popover",size:CGSize(width:1440,height:960));count+=1
                model.navigation.page = .care
                let care=model.care
                let folder=workspace.appendingPathComponent("Library/Logs")
                if theme=="light" {
                    try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                    let file=folder.appendingPathComponent("Studio.log")
                    try Data(repeating:1,count:2_000_000).write(to:file)
                    try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970:60)],ofItemAtPath:file.path)
                }
                let fixture=try CareScanner(home:workspace,system:false).scan(modules:[.cleanup])
                guard fixture.entries.contains(where:{$0.selectable}) else{throw ScopeError.message("Missing selectable maintenance fixture")}
                care.screen = .home;care.previewReport(CareReport())
                _=try render(ConsoleShell(model:model),name:theme+"-care",size:ConsoleShell.minimumWindowSize);count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-care-wide",size:CGSize(width:1280,height:860));count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-care-full",size:fullscreen);count+=1
                var sampleReport=CareReport()
                sampleReport.finished=Set(CareModule.allCases)
                sampleReport.entries=[
                    CareEntry(.cache,"com.example.preview",bytes:2681000000),
                    CareEntry(.log,"Archive.log",bytes:42800000),
                    CareEntry(.build,"DerivedData",bytes:4073000000),
                    CareEntry(.trash,"Archive.zip",bytes:570000000),
                    CareEntry(.security,"FileVault",detail:"已开启"),CareEntry(.security,"Gatekeeper",detail:"已开启"),
                    CareEntry(.security,"SIP",detail:"已开启"),CareEntry(.security,"防火墙",detail:"已关闭",attention:true),
                    CareEntry(.agent,"dev.example.agent",detail:"/Library/Example/Helper",disabled:false),
                    CareEntry(.login,"Studio",detail:"dev.example.studio"),CareEntry(.daemon,"dev.example.service"),
                    CareEntry(.app,"Studio",detail:"2.1",bytes:370000000),CareEntry(.app,"Canvas",detail:"4.6",bytes:284000000),
                    CareEntry(.leftover,"com.example.editor",bytes:84200000),
                    CareEntry(.installer,"Studio.dmg",bytes:319000000),CareEntry(.screenshot,"Screenshot.png",bytes:6400000)]
                sampleReport.entries+=fixture.entries;care.previewReport(sampleReport)
                for screen in [CareScreen.home,.options,.assistant]+CareModule.allCases.map(CareScreen.module) {
                    care.screen=screen
                    let suffix=screen.module.map{String(CareModule.allCases.firstIndex(of:$0)!)} ?? (screen == .home ? "report":(screen == .options ? "options":"assistant"))
                    _=try render(ConsoleShell(model:model),name:theme+"-care-"+suffix,size:ConsoleShell.minimumWindowSize);count+=1
                }
                care.screen = .module(.cleanup)
                guard let selectable=care.visible.first(where:\.selectable) else{throw ScopeError.message("No reviewable cleanup entry")}
                care.selection=[selectable.id]
                _=try render(ConsoleShell(model:model),name:theme+"-care-selection",size:ConsoleShell.minimumWindowSize);count+=1
                care.screen = .home
                guard care.chosen.isEmpty else{throw ScopeError.message("Module change retained cleanup selection")}
                model.space.reset();model.navigation.page = .space
                _=try render(ConsoleShell(model:model),name:theme+"-space-start",size:ConsoleShell.minimumWindowSize);count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-space-wide",size:CGSize(width:1280,height:860));count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-space-start-full",size:fullscreen);count+=1
                let scan=ScanStage(title:L("正在扫描"),symbol:"folder",detail:String(format:L("已扫描 %@ 个文件"),"12,824"),
                                   count:12824,cancel:{},subject:.storage)
                _=try render(scan.preferredColorScheme(model.colorScheme),name:theme+"-scan-popover",size:CGSize(width:656,height:510));count+=1
                let folders:[(String,Int64)]=[("Library",864),("Movies",454),("Downloads",315),("Documents",187),("Pictures",139),("Projects",97),("Music",72),("Desktop",34)]
                let items=folders.map{StorageEntry(path:"/Users/ShowMac/"+$0.0,bytes:$0.1*100000000)}
                model.space.show(StorageSurvey(root:"/Users/ShowMac",items:items,largest:downloads.largest,count:213628))
                _=try render(ConsoleShell(model:model),name:theme+"-space",size:ConsoleShell.minimumWindowSize);count+=1
                model.space.filter = .large
                guard model.space.rows.contains(where:model.space.canTrash) else {
                    throw ScopeError.message("Protected home folders must not hide selectable large files")
                }
                model.space.show(StorageSurvey(root:"/Users/ShowMac/Downloads",items:downloads.items,count:downloads.count))
                _=try render(ConsoleShell(model:model),name:theme+"-space-folder",size:CGSize(width:1060,height:844));count+=1
                model.space.selection=Set(downloads.items.prefix(2).map(\.path))
                _=try render(ConsoleShell(model:model),name:theme+"-space-selection",size:ConsoleShell.minimumWindowSize);count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-space-selection-full",size:fullscreen);count+=1
                model.space.requestTrash(downloads.items[1])
                guard model.space.review?.entries.count==1,model.space.review?.folders==0 else{throw ScopeError.message("Single delete included other selected rows")}
                model.space.review=nil
                model.space.requestTrash()
                guard let pending=model.space.review,pending.folders==1,pending.entries.count==2 else{throw ScopeError.message("Mixed selection not preserved")}
                let dialog=SpaceReviewSheet(store:model.space,pending:pending).preferredColorScheme(model.colorScheme)
                _=try render(dialog,name:theme+"-space-review-popover",size:CGSize(width:536,height:398));count+=1
                model.space.reset()
                guard model.space.selection.isEmpty,model.space.review==nil else{throw ScopeError.message("Stale space confirmation")}
                model.navigation.page = .electricity
                _=try render(ConsoleShell(model:model),name:theme+"-electricity-compact",size:ConsoleShell.minimumWindowSize);count+=1
                for period in [ElectricityPeriod.week,.month,.year] {
                    model.navigation.energySelection=UsageSelection(period:period)
                    _=try render(ConsoleShell(model:model),name:theme+"-electricity-"+period.rawValue,size:ConsoleShell.minimumWindowSize);count+=1
                }
                model.navigation.energySelection = .day(Calendar.current.date(byAdding:.day,value:-3,to:energyEnd)!)
                _=try render(ConsoleShell(model:model),name:theme+"-electricity-empty",size:ConsoleShell.minimumWindowSize);count+=1
                model.navigation.energySelection=UsageSelection()
                model.navigation.page = .metrics
                _=try render(ConsoleShell(model:model),name:theme+"-metrics-compact",size:ConsoleShell.minimumWindowSize);count+=1
                model.sidebarCollapsed=true
                _=try render(ConsoleShell(model:model),name:theme+"-metrics-collapsed",size:ConsoleShell.minimumWindowSize);count+=1
                model.sidebarCollapsed=false
                model.navigation.go(.temperature)
                guard model.navigation.showTemperatureTrend else {throw ScopeError.message("Temperature shortcut left the chart collapsed")}
                _=try render(ConsoleShell(model:model),name:theme+"-metrics-trend",size:CGSize(width:1000,height:960));count+=1
                model.navigation.showTemperatureTrend=false;model.navigation.section=nil
                let savedQuotas=model.tokens.quotas
                let quotaSettings=AgentQuotaSettings(store:model.tokens,initial:.cursor,preview:true)
                _=try render(quotaSettings.preferredColorScheme(model.colorScheme),name:theme+"-allowance-settings-popover",size:CGSize(width:698,height:510));count+=1
                model.tokens.setPreviewQuotas(Array(savedQuotas.prefix(2)))
                _=try render(ConsoleShell(model:model),name:theme+"-metrics-single-quota",size:ConsoleShell.minimumWindowSize);count+=1
                model.tokens.setPreviewQuotas([])
                _=try render(ConsoleShell(model:model),name:theme+"-metrics-no-quota",size:ConsoleShell.minimumWindowSize);count+=1
                model.tokens.setPreview([])
                _=try render(ConsoleShell(model:model),name:theme+"-metrics-no-logs",size:ConsoleShell.minimumWindowSize);count+=1
                model.tokens.enabled=false
                _=try render(ConsoleShell(model:model),name:theme+"-metrics-paused",size:ConsoleShell.minimumWindowSize);count+=1
                model.tokens.setPreview(tokenPreview)
                model.tokens.setPreviewQuotas(savedQuotas)
                for page in [ConsolePage.processes,.history] {
                    model.navigation.selectPage(page)
                    _=try render(ConsoleShell(model:model),name:theme+"-"+page.rawValue,size:ConsoleShell.minimumWindowSize)
                    count+=1
                }
                model.navigation.showTokens(period:.month)
                evidence[theme+"-tokens"]=try render(ConsoleShell(model:model),name:theme+"-tokens",size:CGSize(width:1000,height:840));count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-compact",size:ConsoleShell.minimumWindowSize);count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-detail",size:CGSize(width:1080,height:gallery ? 1040:930));count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-full",size:fullscreen);count+=1
                model.navigation.showTokens(period:.day,provider:"codex")
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-day",size:ConsoleShell.minimumWindowSize);count+=1
                model.navigation.showTokens(period:.week)
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-week",size:ConsoleShell.minimumWindowSize);count+=1
                model.navigation.tokenSelection=UsageSelection(period:.day,anchor:Calendar.current.date(byAdding:.day,value:-3,to:energyEnd))
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-empty",size:ConsoleShell.minimumWindowSize);count+=1
                model.tokens.enabled=false
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-paused",size:ConsoleShell.minimumWindowSize);count+=1
                model.tokens.enabled=true
                model.navigation.metric = .cpuUsage
                model.navigation.page = .metrics
                evidence[theme+"-metric"]=try render(ConsoleShell(model:model),name:theme+"-metric",size:CGSize(width:1000,height:760));count+=1
                for kind in [MetricKind.cpuTemperature,.memory,.fan,.battery] {
                    model.navigation.showMetric(kind)
                    if let sensor=kind.sensor {model.timeline.sensor=sensor}
                    _=try render(ConsoleShell(model:model),name:theme+"-metric-"+kind.rawValue,size:ConsoleShell.minimumWindowSize);count+=1
                }
                if let reading=model.sensorHistory.readings.first {
                    let sheet=SensorTrendSheet(history:model.sensorHistory,initial:reading,range:.constant(.automatic))
                    _=try render(sheet.preferredColorScheme(model.colorScheme),name:theme+"-sensor-detail-popover",size:CGSize(width:620,height:400));count+=1
                }
                model.navigation.showMetric(.download)
                _=try render(ConsoleShell(model:model),name:theme+"-network",size:ConsoleShell.minimumWindowSize);count+=1
                model.navigation.showMetric(.upload)
                _=try render(ConsoleShell(model:model),name:theme+"-network-upload",size:ConsoleShell.minimumWindowSize);count+=1
                model.tab=1
                evidence[theme+"-settings"]=try render(ConsoleShell(model:model),name:theme+"-settings",size:CGSize(width:1000,height:760));count+=1
                for (suffix,dimensions) in [("-compact",ConsoleShell.minimumWindowSize),("-laptop",CGSize(width:1440,height:900)),("-full",fullscreen)] {
                    _=try render(ConsoleShell(model:model),name:theme+"-settings"+suffix,size:dimensions);count+=1
                }
                model.sidebarCollapsed=true
                _=try render(ConsoleShell(model:model),name:theme+"-settings-collapsed",size:ConsoleShell.minimumWindowSize);count+=1
                model.sidebarCollapsed=false
                let previousComponents=model.menuComposition
                model.navigation.preferencesSection = .display
                model.navigation.showsDisplayPractice=true
                _=try render(ConsoleShell(model:model),name:theme+"-display-practice",size:ConsoleShell.minimumWindowSize);count+=1
                model.navigation.showsDisplayPractice=false
                for (suffix,dimensions) in [("",ConsoleShell.minimumWindowSize),("-regular",CGSize(width:1080,height:820)),
                                            ("-laptop",CGSize(width:1440,height:900)),("-full",fullscreen)] {
                    // Exercise the narrowest editor column with a populated menu and stacked rates.
                    if suffix=="-laptop" || suffix=="-full" {
                        let metrics:[MenuMetric]=[.cpu,.temperature,.gpu,.fan,.tokens,.tokenQuota,.network]
                        model.menuComposition=metrics.map{MenuBarComponent.template(metric:$0,style:$0.defaultTileStyle)}
                    }
                    _=try render(ConsoleShell(model:model),name:theme+"-display"+suffix,size:dimensions);count+=1
                    model.menuComposition=previousComponents
                }
                let drag=model.navigation.displayTransfer
                drag.preview(DisplayProposal(token:MenuComponentDrag.template(.network,.stacked).token,landing:.end))
                _=try render(ConsoleShell(model:model),name:theme+"-display-drag",size:ConsoleShell.minimumWindowSize);count+=1
                drag.preview(nil)
                let publisher=model.widgetPublisher
                guard !publisher.enabled,let reading=model.readings.snapshot else {
                    throw ScopeError.message("Widget fixture must remain isolated")
                }
                let original=publisher.layouts
                let defaults=WidgetPublisher.snapshot(reading,mode:model.coolingStatus,language:"en",model:model)
                guard defaults.power==reading.systemWatts,defaults.tokens==nil,defaults.allowance==nil else{
                    throw ScopeError.message("Default widget must include system watts without exposing Token statistics")
                }
                var custom=original
                custom[.small]=WidgetLayout(metrics:[.battery],showsTrends:false,showsStatus:false)
                custom[.medium]=WidgetLayout(metrics:[.power,.tokens,.tokenQuota],showsStatus:false)
                custom[.large]=WidgetLayout(metrics:[.cpuUsage,.memory,.fan,.download,.upload])
                publisher.save(custom,model:model)
                let widget=WidgetPublisher.snapshot(reading,mode:model.coolingStatus,language:"en",history:model.metricHistory,
                                                    readings:model.readings,model:model,layouts:publisher.layouts)
                guard widget.layouts==custom,widget.memory != nil,widget.download != nil,widget.battery != nil,
                      widget.upload != nil,widget.trends["download"]?.isEmpty==false,
                      widget.power==reading.systemWatts,widget.power != nil,widget.trends["power"]?.isEmpty==false,
                      widget.tokens?.total==model.tokens.recordedUsage()?.counts.total,widget.allowance != nil,
                      WidgetMetric.allCases.allSatisfy({[.tokens,.tokenQuota,.batteryRuntime].contains($0) || MetricKind(rawValue:$0.rawValue) != nil}) else {
                    throw ScopeError.message("Custom widget lost local readings, trends or destinations")
                }
                try checkWidgetPersistence(model,snapshot:widget,layouts:custom)
                for size in WidgetCardSize.allCases {
                    let editor=WidgetLayoutEditor(model:model,size:size)
                    _=try render(editor.environment(\.consoleLayout,ConsoleLayout(size:CGSize(width:990,height:740))).preferredColorScheme(model.colorScheme),name:theme+"-widget-"+size.rawValue+"-popover",
                                 size:CGSize(width:960,height:size == .large ? 660:546));count+=1
                }
                model.navigation.displayDestination = .widgets
                _=try render(ConsoleShell(model:model),name:theme+"-display-widgets",size:ConsoleShell.minimumWindowSize);count+=1
                drag.preview(DisplayProposal(token:WidgetMetric.memory.rawValue,landing:.item(WidgetMetric.tokens.rawValue)))
                _=try render(ConsoleShell(model:model),name:theme+"-display-widgets-drag",size:ConsoleShell.minimumWindowSize);count+=1
                drag.preview(nil)
                guard publisher.layouts==custom else {throw ScopeError.message("The widget hover preview was published")}
                model.navigation.displayDestination = .panel
                _=try render(ConsoleShell(model:model),name:theme+"-display-panel",size:ConsoleShell.minimumWindowSize);count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-display-panel-full",size:fullscreen);count+=1
                let saved=model.statusPanel.cards
                if let first=saved.first,let last=saved.last {
                    drag.preview(DisplayProposal(token:first.id,landing:.item(last.id)))
                    _=try render(ConsoleShell(model:model),name:theme+"-display-panel-drag",size:ConsoleShell.minimumWindowSize);count+=1
                    drag.preview(nil)
                }
                guard model.statusPanel.cards==saved && model.menuComposition==previousComponents else {
                    throw ScopeError.message("A hover preview changed the menu or popover layout")
                }
                model.navigation.displayDestination = .menu
                _=try render(ConsoleShell(model:model),name:theme+"-display-custom",size:fullscreen);count+=1
                publisher.save(original,model:model)
                model.navigation.preferencesSection = .general
                model.pinCombinedNetwork()
                let menuImage=MenuBarAppearanceRenderer.image(tiles:MenuBarAppearanceRenderer.tiles(model:model),ending:end,spacing:18,graphWidth:44,background:false,appearance:NSAppearance(named:theme=="dark" ? .darkAqua:.aqua))
                _=try render(Image(nsImage:menuImage).fixedSize().padding(.horizontal,16).padding(.vertical,6).background(Palette.surface).preferredColorScheme(model.colorScheme),name:theme+"-network-menu-popover",size:CGSize(width:menuImage.size.width+32,height:34));count+=1
                model.pinTokenMetric(.tokens)
                model.pinTokenMetric(.tokenQuota,provider:"codex")
                let previousProcesses=model.statusPanel.showProcesses
                model.statusPanel.showProcesses=false
                guard let summary=TokenOverviewContent.status(model),summary.usage != nil,summary.groups.count==2 else {
                    throw ScopeError.message("Missing usage or provider in status preview")
                }
                let previewHeight=StatusCardLayout.chromeHeight+StatusTokenSummary.height(summary)+10+StatusCardLayout.height(count:model.statusPanel.cards.count)
                evidence[theme+"-popover"]=try render(StatusOverview(model:model,height:previewHeight,onNavigate:{_ in},onSettings:{},onActions:{},onResize:{_ in}),name:theme+"-popover",size:CGSize(width:390,height:previewHeight));count+=1
                let rangeMenu=AppChoicePicker(title:L("趋势时间范围"),selection:Binding.constant(2),
                    choices:[AppChoice(2,L("2 分钟")),AppChoice(5,L("5 分钟")),AppChoice(10,L("10 分钟"))])
                _=try render(rangeMenu.options.appPopoverSurface().preferredColorScheme(model.colorScheme),
                             name:theme+"-range-menu-popover",size:CGSize(width:160,height:100));count+=1
                let originalCards=model.statusPanel.cards
                model.statusPanel.cards += [.metric(.download),.metric(.upload)]
                let networkHeight=previewHeight+StatusCardLayout.tileHeight+StatusCardLayout.spacing
                _=try render(StatusOverview(model:model,height:networkHeight,onNavigate:{_ in},onSettings:{},onActions:{},onResize:{_ in}),name:theme+"-network-popover",size:CGSize(width:390,height:networkHeight));count+=1
                model.statusPanel.cards=originalCards
                let dragging=StatusCardDragController(model:model)
                dragging.begin(model.statusPanel.cards[0].id);dragging.removalTarget=true
                _=try render(StatusOverview(model:model,height:previewHeight,onNavigate:{_ in},onSettings:{},onActions:{},onResize:{_ in},dragController:dragging),name:theme+"-card-drag-popover",size:CGSize(width:390,height:previewHeight));count+=1
                model.menuComposition=previousComponents;model.statusPanel.showProcesses=previousProcesses
                _=try render(FanSceneManager(model:model,curve:.balanced,onClose:{}),name:theme+"-scene-manager-popover",size:CGSize(width:520,height:580));count+=1
                model.fanStopTimer=try FanStopTimer(minutes:30)
                _=try render(FanStopTimerButton(model:model).timerOptions.appPopoverSurface(),name:theme+"-stop-timer-popover",size:CGSize(width:260,height:250));count+=1
                model.fanStopTimer=nil
                for (name,state) in [("allowed",TurboState.driverNotLoaded),("disabled",.disabledDriverLoaded),("unknown",.unknown)] {
                    _=try render(TurboSettingsRow(state:state,busy:false,setAllowed:{_ in}).padding(16).frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.surface).preferredColorScheme(model.colorScheme),name:theme+"-turbo-"+name+"-popover",size:CGSize(width:520,height:60));count+=1
                }
            }
            count+=try verifyHardwareLayouts(model,end:end)
            count+=try verifyVisibility(model,end:end)
            guard before.isEqual(NSDictionary(dictionary:UserDefaults.standard.persistentDomain(forName:key) ?? [:])) else {throw ScopeError.message("Compatibility check changed saved preferences")}
            if let folder=ProcessInfo.processInfo.environment["THERMALSCOPE_COMPATIBILITY_OUTPUT"] {
                let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
                try encoder.encode(evidence).write(to:URL(fileURLWithPath:folder).appendingPathComponent("appearance-metrics.json"))
            }
            print("PASS: \(count) unified light/dark layouts (overview, maintenance, dashboard, storage, device, fan curve, sensors, diagnosis, electricity, token tabs, quota, tokens, metric detail, settings, popover, native drag state, scene manager and stop timer). Current-OS rendering only; not a macOS 11 runtime certification. No hardware writes or saved preference changes.")
        } catch {print("FAIL: "+error.localizedDescription);exit(1)}
    }
    private static func verifyHardwareLayouts(_ model:AppModel,end:Date)throws->Int {
        guard let sample=model.snapshot,let first=sample.fans.first else{throw ScopeError.message("Missing sensor fixture")}
        let second=FanReading(id:1,rpm:1720,minimum:1200,maximum:6500,manual:false,controllable:true)
        model.tab=0;model.navigation.metric=nil
        var count=0
        // Exercise all three GPU readings and the battery caption in the same
        // narrow pane as the CPU, memory and power readings.
        let graphics=[HardwareSensorReading(key:"CG0Q",label:"GPU clock",kind:.frequency,value:1100),
                      HardwareSensorReading(key:"CG0V",label:"GPU mapped memory",kind:.memory,value:2048)]
        let portable=Snapshot(date:end,cpuUsage:sample.cpuUsage,sensors:sample.sensors.filter{$0.category != .storage},
                              fans:[],speedLimit:100,schedulerLimit:100,availableCPUs:8,totalCPUs:8,thermalState:0,
                              thermalWarning:nil,turbo:.unsupported,acPower:true,lowPower:false,smcAvailable:false,
                              memoryPressure:.normal,additionalSensors:(sample.additionalSensors ?? [])+graphics)
        model.navigation.page = .metrics
        model.readings.update(portable,network:model.readings.network,publish:false)
        model.electricity.recordPower(12.5,source:.charging,at:end,publish:false)
        for theme in ["light","dark"] {
            model.theme=theme
            _=try render(ConsoleShell(model:model),name:theme+"-metrics-adreno",size:ConsoleShell.minimumWindowSize);count+=1
        }
        model.electricity.recordPower(nil,source:.charging,at:end.addingTimeInterval(1),publish:false)
        let pack=[HardwareSensorReading(key:"QB0Q",label:"Charge",kind:.capacity,value:8000),
                  HardwareSensorReading(key:"VB0Q",label:"Voltage",kind:.voltage,value:4),
                  HardwareSensorReading(key:"PB0Q",label:"Net power",kind:.power,value:-10)]
        for offset in stride(from:-900,through:0,by:15) {
            let unplugged=Snapshot(date:end.addingTimeInterval(Double(offset)),cpuUsage:portable.cpuUsage,
                sensors:portable.sensors,fans:[],speedLimit:100,schedulerLimit:100,availableCPUs:8,totalCPUs:8,
                thermalState:0,thermalWarning:nil,turbo:.unsupported,acPower:false,lowPower:false,smcAvailable:false,
                memoryPressure:.normal,additionalSensors:(portable.additionalSensors ?? [])+pack)
            model.readings.update(unplugged,network:model.readings.network,publish:false)
        }
        guard model.readings.batteryRuntime == .estimate(minutes:192,averageWatts:10,observedSeconds:900) else {
            throw ScopeError.message("Tablet runtime did not use the pack charge, voltage and net power")
        }
        let component=MenuBarComponent.template(metric:.batteryRuntime,style:.iconValue)
        let tile=MenuBarAppearanceRenderer.tile(component:component,model:model)
        guard tile.number==192,tile.value=="3h12m",tile.points.isEmpty,
              MenuBarComponent.template(metric:.batteryRuntime,style:.history).style == .iconValue,
              MenuBarComponent.decode(try JSONEncoder().encode([component]))==[component],
              let batterySample=model.readings.snapshot else {
            throw ScopeError.message("Runtime was lost in the custom menu bar")
        }
        var layouts=WidgetLayouts()
        for size in WidgetCardSize.allCases {
            layouts[size]=WidgetLayout(metrics:[.batteryRuntime,.battery,.cpuUsage],showsStatus:false)
        }
        func widgetSnapshot(_ layouts:WidgetLayouts)->WidgetSnapshot {
            WidgetPublisher.snapshot(batterySample,mode:model.coolingStatus,language:AppLocalization.shared.resolvedLanguage,
                                     history:model.metricHistory,readings:model.readings,layouts:layouts)
        }
        let widget=widgetSnapshot(layouts)
        guard widgetSnapshot(WidgetLayouts()).batteryRuntime==nil,widget.runtime(at:end)?.compactText==tile.value else {
            throw ScopeError.message("Widget runtime must match the menu bar and be opt-in")
        }
        try checkWidgetPersistence(model,snapshot:widget,layouts:layouts)
        for theme in ["light","dark"] {
            model.theme=theme
            for size in WidgetCardSize.allCases {
                let content=WidgetStatusContent(snapshot:widget,date:end,size:size,linksEnabled:false)
                    .padding(16).background(Palette.canvas).preferredColorScheme(model.colorScheme)
                let frame=CGSize(width:size == .small ? 170:364,height:size == .large ? 382:170)
                _=try render(content,name:theme+"-runtime-"+size.rawValue+"-popover",size:frame);count+=1
            }
            model.navigation.selectPage(.metrics)
            _=try render(ConsoleShell(model:model),name:theme+"-runtime-home",size:ConsoleShell.minimumWindowSize);count+=1
            let popup=StatusOverview(model:model,height:640,onNavigate:{_ in},onSettings:{},onActions:{},onResize:{_ in})
            _=try render(popup,name:theme+"-runtime-popover",size:CGSize(width:390,height:640));count+=1
            model.navigation.showMetric(.battery)
            _=try render(ConsoleShell(model:model),name:theme+"-runtime-detail",size:ConsoleShell.minimumWindowSize);count+=1
            model.navigation.selectPage(.device)
            model.device.tab = .battery
            _=try render(ConsoleShell(model:model),name:theme+"-runtime-device",size:ConsoleShell.minimumWindowSize);count+=1
        }
        model.navigation.selectPage(.metrics)
        for fans in [[first,second],[]] {
            let date=end.addingTimeInterval(fans.isEmpty ? 2:1)
            let update=Snapshot(date:date,cpuUsage:40,sensors:sample.sensors,fans:fans,speedLimit:100,schedulerLimit:100,
                                availableCPUs:8,totalCPUs:8,thermalState:0,thermalWarning:nil,turbo:.unsupported,acPower:true,
                                lowPower:false,smcAvailable:true,additionalSensors:sample.additionalSensors)
            model.readings.update(update,publish:false)
            guard MenuBarAppearanceRenderer.tile(component:component,model:model).value=="—",
                  WidgetPublisher.snapshot(update,mode:model.coolingStatus,language:"en",readings:model.readings,layouts:layouts).batteryRuntime==nil else {
                throw ScopeError.message("A battery estimate remained after reconnecting power")
            }
            model.metricHistory.record(update,telemetry:nil,publish:false)
            for theme in ["light","dark"] {
                model.theme=theme
                model.navigation.page = .thermal
                let variant=fans.isEmpty ? "fanless":"dual"
                _=try render(ConsoleShell(model:model),name:theme+"-thermal-"+variant,size:ConsoleShell.minimumWindowSize);count+=1
                if !fans.isEmpty {
                    model.navigation.page = .sensors
                    _=try render(ConsoleShell(model:model),name:theme+"-sensors-dual",size:ConsoleShell.minimumWindowSize);count+=1
                    let all=SensorInventoryPage(model:model,readings:model.readings,history:model.sensorHistory,showAll:true)
                    _=try render(all.padding(16).background(Palette.canvas).preferredColorScheme(model.colorScheme),
                                 name:theme+"-sensors-all-popover",size:CGSize(width:688,height:770));count+=1
                    let editor=FanCurveEditor(savedCurve:.balanced,draft:.constant(.balanced),sample:update,
                                              mode:.system,sceneName:nil,busy:false,onApply:{_ in})
                    _=try render(editor.padding(12).background(Palette.canvas).preferredColorScheme(model.colorScheme),
                                 name:theme+"-thermal-edit-popover",size:CGSize(width:680,height:392));count+=1
                    // Deliberately use a different temperature than the dashboard.
                    let decision=Snapshot(date:date,cpuUsage:nil,sensors:[.init(key:"TC0F",label:"CPU",celsius:55)],
                                          fans:fans,speedLimit:nil,schedulerLimit:nil,availableCPUs:nil,totalCPUs:8,
                                          thermalState:0,thermalWarning:nil,turbo:.unsupported,acPower:true,lowPower:false,smcAvailable:true)
                    let status=FanSessionStatus(remainingSeconds:0,targets:[.init(id:first.id,rpm:3800),.init(id:1,rpm:4200)],
                                                protectionActive:false,continuous:true,input:FanControlInput(decision))
                    let active=FanCurveEditor(savedCurve:.balanced,draft:.constant(nil),sample:update,mode:.balanced,
                                              sceneName:nil,busy:false,onApply:{_ in},status:status)
                    guard active.controlTemperature==55 else{throw ScopeError.message("Curve used a stale dashboard temperature")}
                    _=try render(active.padding(12).background(Palette.canvas).preferredColorScheme(model.colorScheme),
                                 name:theme+"-thermal-live-popover",size:CGSize(width:680,height:368));count+=1
                }
            }
        }
        return count
    }
    /// Measure the rendered view so an empty card, divider or padding cannot survive a hidden label.
    private static func occupied<V:View>(_ content:V)->Bool {
        NSHostingView(rootView:content.frame(width:650).fixedSize(horizontal:false,vertical:true)).fittingSize.height>0
    }
    private static func verifyVisibility(_ model:AppModel,end:Date)throws->Int {
        model.tab=0;model.navigation.metric=nil;model.navigation.page = .metrics
        model.statusPanel=StatusPanelConfiguration()
        model.statusPanel.showProcesses=false
        let configured=model.statusPanel.cards
        func recommendations()->OverviewRecommendations {
            OverviewRecommendations(store:model.diagnostics,readings:model.readings,onAction:{_ in},onReview:{})
        }
        func update(_ step:Int,limit:Int?,thermal:Int) {
            let sample=Snapshot(date:end.addingTimeInterval(Double(step)*5),cpuUsage:0,sensors:[],fans:[],
                                speedLimit:limit,schedulerLimit:100,availableCPUs:8,totalCPUs:8,
                                thermalState:thermal,thermalWarning:nil,turbo:.unsupported,acPower:nil,
                                lowPower:false,smcAvailable:false,memoryPressure:nil)
            model.readings.update(sample,publish:false)
            model.metricHistory.record(sample,telemetry:nil,publish:false)
            model.diagnostics.receive(sample,telemetry:nil,processes:model.processes,power:model.optimization)
        }
        func trends(expanded:Bool=false)->OverviewTrends {
            OverviewTrends(model:model,expanded:expanded,onOpen:{_ in})
        }
        func electricitySummary()->ElectricityOverviewCard {
            let store=model.electricity
            let today=store.history.totals(source:store.source,in:ElectricityPeriod.day.interval(containing:end))
            return ElectricityOverviewCard(store:store,today:today,now:end,onOpen:{})
        }
        // With power unavailable the compact temperature chart fills the row until expanded.
        var count=0
        model.electricity.selectSource(.dcInput)
        guard occupied(electricitySummary()),occupied(trends(expanded:true)) else {
            throw ScopeError.message("Selecting an unavailable input hid the system power reading or trend")
        }
        model.electricity.recordPower(nil,source:.system,at:end.addingTimeInterval(1))
        guard !occupied(electricitySummary()),occupied(trends()),!occupied(trends(expanded:true)) else {
            throw ScopeError.message("Missing system power left a card or duplicated the temperature trend")
        }
        for theme in ["light","dark"] {
            model.theme=theme
            _=try render(ConsoleShell(model:model),name:theme+"-metrics-temperature-only",size:ConsoleShell.minimumWindowSize);count+=1
        }
        // A first reading is meaningful before a pair of samples can establish energy usage.
        model.electricity.recordPower(0,source:.system,at:end.addingTimeInterval(2))
        guard occupied(electricitySummary()) else{throw ScopeError.message("Initial zero watts was hidden")}
        model.electricity.selectSource(.system)
        model.tokens.setPreview([])
        guard TokenOverviewContent.status(model)?.usage==nil,TokenOverviewContent.status(model)?.groups.isEmpty==false,
              occupied(TokenOverviewCard(model:model)) else{throw ScopeError.message("Allowance-only overview was hidden")}
        model.tokens.setPreviewQuotas([])
        // The initial CPU load may still be pending, and a GPU sensor must
        // never replace the missing CPU reading in the middle tile.
        let gpuOnly=Snapshot(date:end.addingTimeInterval(3),cpuUsage:nil,
                             sensors:[SensorReading(key:"TG0P",label:"GPU",celsius:48)],fans:[],
                             speedLimit:100,schedulerLimit:100,availableCPUs:8,totalCPUs:8,
                             thermalState:0,thermalWarning:nil,turbo:.unsupported,acPower:true,
                             lowPower:false,smcAvailable:true)
        model.readings.update(gpuOnly,publish:false)
        model.metricHistory.record(gpuOnly,telemetry:nil,publish:false)
        guard model.readings.value(.cpuTemperature)==nil,model.readings.value(.gpuTemperature)==48,
              occupied(MonitorThermalControls(model:model,readings:model.readings,expanded:.constant(false))) else {
            throw ScopeError.message("A GPU-only snapshot lost its temperature controls or reported a CPU value")
        }
        for theme in ["light","dark"] {
            model.theme=theme
            _=try render(ConsoleShell(model:model),name:theme+"-metrics-gpu-only",size:ConsoleShell.minimumWindowSize);count+=1
        }
        update(1,limit:nil,thermal:0)
        let height=100+StatusCardLayout.height(count:2)
        let popup=StatusOverview(model:model,height:height,onNavigate:{_ in},onSettings:{},onActions:{},onResize:{_ in})
        guard popup.visibleCards == [.metric(.cpuUsage),.metric(.memory)],model.statusPanel.cards==configured,
              TokenOverviewContent.status(model)==nil,!occupied(TokenOverviewCard(model:model)),!occupied(AgentQuotaPanel(model:model)),
              !occupied(NetworkOverview(readings:model.readings,history:model.metricHistory,onOpen:{_ in})),
              !occupied(ThermalOverview(model:model,readings:model.readings,onOpen:{_ in})),
              !occupied(MonitorThermalControls(model:model,readings:model.readings,expanded:.constant(false))),
              !occupied(recommendations()),!occupied(LiveThermalDetails(readings:model.readings)) else {
            throw ScopeError.message("Empty panels took space, a real zero disappeared or card settings changed")
        }
        guard occupied(trends()) else{throw ScopeError.message("Power-only trend was hidden")}
        for theme in ["light","dark"] {
            model.theme=theme
            _=try render(ConsoleShell(model:model),name:theme+"-metrics-sparse",size:ConsoleShell.minimumWindowSize);count+=1
            _=try render(LiveDashboard(model:model),name:theme+"-dashboard-sparse-popover",size:ConsoleShell.minimumWindowSize);count+=1
            _=try render(popup,name:theme+"-sparse-popover",size:CGSize(width:390,height:height));count+=1
        }
        model.electricity.recordPower(nil,source:.system,at:end.addingTimeInterval(6))
        guard !occupied(trends()),occupied(electricitySummary()) else {
            throw ScopeError.message("A missing live sample must hide the trend but keep today's energy")
        }
        model.electricity.recordPower(0,source:.system,at:end.addingTimeInterval(7))
        update(2,limit:100,thermal:1)
        guard occupied(trends()) else{throw ScopeError.message("Measured zero power was hidden")}
        guard occupied(LiveThermalDetails(readings:model.readings)),!occupied(recommendations()) else {
            throw ScopeError.message("Elevated pressure must be independent from actionable findings")
        }
        update(3,limit:75,thermal:2)
        guard occupied(LiveThermalDetails(readings:model.readings)),occupied(recommendations()) else {
            throw ScopeError.message("Performance limit and actionable recommendation disappeared")
        }
        for theme in ["light","dark"] {
            model.theme=theme
            _=try render(ConsoleShell(model:model),name:theme+"-metrics-alert",size:ConsoleShell.minimumWindowSize);count+=1
        }
        update(4,limit:100,thermal:0)
        guard !occupied(recommendations()),!occupied(LiveThermalDetails(readings:model.readings)) else {
            throw ScopeError.message("Recovered measurements left an empty status section")
        }
        return count
    }

    private struct RenderEvidence:Codable {
        let width:Double
        let height:Double
        let sidebarWidth:Double?
        let sidebarHeight:Double?
        let sidebarTop:Double?
        let settingsTop:Double?
        let selectedColor:[Int]?
        let sidebarColor:[Int]?
        let contentTopColor:[Int]?
    }
    private static func descendants(_ root:NSView)->[NSView] {root.subviews.flatMap{[$0]+descendants($0)}}
    private static func render<V:View>(_ content:V,name:String,size:CGSize)throws->RenderEvidence {
        let controller=NSHostingController(rootView:content)
        let host=controller.view
        let popup=name.hasSuffix("popover")
        let style:NSWindow.StyleMask=popup ? .borderless:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView]
        let window=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:style,backing:.buffered,defer:false)
        window.titleVisibility = .hidden;window.titlebarAppearsTransparent=true;window.toolbarStyle = .unified
        // A fixed backing color keeps offscreen material captures independent of the CI desktop.
        window.backgroundColor = Palette.windowBackground;window.isOpaque=false
        window.contentViewController=controller
        // Keep the live pointer from selecting a column in offscreen chart captures.
        window.setFrame(CGRect(origin:CGPoint(x:-10000,y:-10000),size:size),display:false)
        host.frame=CGRect(origin:.zero,size:size)
        host.layoutSubtreeIfNeeded()
        host.layoutSubtreeIfNeeded()
        guard let displayBitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw ScopeError.message("Could not allocate layout bitmap: "+name)}
        host.cacheDisplay(in:host.bounds,to:displayBitmap)
        // CI Macs carry different display ICC profiles. Convert the bitmap itself
        // before comparing sRGB samples; retagging NSColor would change the meaning.
        guard let bitmap=displayBitmap.converting(to:.sRGB,renderingIntent:.default) else {throw ScopeError.message("Could not normalize capture color space: "+name)}
        guard let data=bitmap.representation(using:.png,properties:[:]),data.count>1000 else {throw ScopeError.message("Empty layout: "+name)}
        if let folder=ProcessInfo.processInfo.environment["THERMALSCOPE_COMPATIBILITY_OUTPUT"] {
            let directory=URL(fileURLWithPath:folder,isDirectory:true)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            try data.write(to:directory.appendingPathComponent(name+".png"))
        }
        if name.hasSuffix("-range-menu-popover") {
            // Check the entire outside gutter. A second outline or an inset
            // shadow darkens it, particularly at the rounded corners.
            let level:CGFloat=name.hasPrefix("dark") ? 52:250
            func checkEdge(_ x:Int,_ y:Int)throws {
                guard let sample=bitmap.colorAt(x:x,y:y),sample.alphaComponent>0.99,
                      [sample.redComponent,sample.greenComponent,sample.blueComponent].allSatisfy({abs($0*255-level)<=3})
                else {throw ScopeError.message("Unexpected menu edge at \(x),\(y): "+name)}
            }
            for x in 0..<bitmap.pixelsWide {
                try checkEdge(x,0)
                try checkEdge(x,bitmap.pixelsHigh-1)
            }
            for y in 0..<bitmap.pixelsHigh {
                try checkEdge(0,y)
                try checkEdge(bitmap.pixelsWide-1,y)
            }
            // The checkmark is the only colored element in this menu. Allow
            // for antialiasing and different symbol sizes on older systems.
            let pinkCheck=(0..<(bitmap.pixelsHigh/3)).contains {y in
                (0..<(bitmap.pixelsWide/4)).contains {x in
                    guard let pixel=bitmap.colorAt(x:x,y:y) else{return false}
                    return pixel.redComponent > pixel.blueComponent+0.06 &&
                           pixel.blueComponent > pixel.greenComponent+0.12
                }
            }
            guard pinkCheck else {throw ScopeError.message("Missing pink selection checkmark: "+name)}
        }
        var sidebarWidth:Double?,sidebarHeight:Double?,sidebarTop:Double?,settingsTop:Double?,selected:[Int]?,background:[Int]?,contentTop:[Int]?
        if let sidebar=descendants(host).compactMap({$0 as? SidebarScrollView}).first,let table=sidebar.documentView as? NSTableView,let row=table.rowView(atRow:table.selectedRow,makeIfNecessary:true) {
            let titles=(0..<table.numberOfRows).compactMap {
                (table.view(atColumn:0,row:$0,makeIfNecessary:true) as? NSTableCellView)?.textField?.stringValue
            }
            let expectedTitles=["实时监测","状态栏与小组件","用量统计","硬件管理","电脑管理","诊断与记录","设置"].map{L($0)}
            guard titles==expectedTitles else {throw ScopeError.message("Unexpected primary navigation: "+name)}
            if let group=ConsoleGroup.allCases.first(where:{$0.pages.contains(where:{name.hasSuffix("-"+$0.rawValue)})}) {
                guard (table.view(atColumn:0,row:table.selectedRow,makeIfNecessary:true) as? NSTableCellView)?.textField?.stringValue==L(group.title) else {
                    throw ScopeError.message("Wrong sidebar group selected: "+name)
                }
            }
            if name.contains("-display") {
                guard table.selectedRow==1,
                      (table.view(atColumn:0,row:1,makeIfNecessary:true) as? NSTableCellView)?.textField?.stringValue==L(PreferencesSection.display.title) else {
                    throw ScopeError.message("Expected shared Menu Bar & Widgets destination below monitoring: "+name)
                }
            }
            let collapsed=name.hasSuffix("-collapsed")
            if collapsed {
                let cells=(0..<table.numberOfRows).compactMap{table.view(atColumn:0,row:$0,makeIfNecessary:true) as? NSTableCellView}
                guard cells.count==expectedTitles.count,cells.allSatisfy({cell in
                    guard let label=cell.textField,let icon=cell.imageView else{return false}
                    return label.isHidden && cell.accessibilityLabel()==label.stringValue &&
                        cell.toolTip==label.stringValue && abs(icon.convert(icon.bounds,to:sidebar).midX-sidebar.bounds.midX)<=1
                }) else {throw ScopeError.message("Collapsed navigation lost a label or icon: "+name)}
            }
            if name.hasSuffix("-metrics") {
                let icons=try (0..<table.numberOfRows).compactMap {index -> NSImage? in
                    guard let cell=table.view(atColumn:0,row:index,makeIfNecessary:true) as? NSTableCellView else{return nil}
                    let fields=descendants(cell).compactMap{$0 as? NSTextField}.filter{!$0.isHidden && !$0.stringValue.isEmpty}
                    guard fields.count==1,fields.first === cell.textField,
                          fields.first?.accessibilityRole() == .staticText,
                          cell.accessibilityChildren()?.count==1 else {
                        throw ScopeError.message("Expected title only in the sidebar: "+name+" row \(index)")
                    }
                    let tint=Palette.navigationIcon(dark:name.hasPrefix("dark"),selected:index==table.selectedRow)
                    guard let view=cell.imageView,view.bounds.size==NSSize(width:26,height:26),view.contentTintColor==tint,
                          (view.layer?.backgroundColor?.alpha ?? 0)==0 else {
                        throw ScopeError.message("Navigation icon size or tint drift: "+name+" row \(index)")
                    }
                    return view.image
                }
                guard icons.count==expectedTitles.count,icons.allSatisfy({$0.isValid && $0.isTemplate && $0.size.width>0 && $0.size.height>0}),
                      Set(icons.map{ObjectIdentifier($0)}).count==icons.count else {
                    throw ScopeError.message("Missing or repeated navigation artwork: "+name)
                }
            }
            sidebarWidth=sidebar.bounds.width
            sidebarHeight=sidebar.bounds.height
            sidebarTop=sidebar.convert(.zero,to:host).y
            let footer=table.rect(ofRow:table.numberOfRows-1)
            guard abs(footer.maxY-sidebar.contentView.bounds.height)<=1 else {
                throw ScopeError.message("Settings row not pinned: "+name+" \(footer.maxY) vs \(sidebar.contentView.bounds.height)")
            }
            let settings=table.convert(footer,to:host)
            guard settings.minY >= host.bounds.minY-1,settings.maxY <= host.bounds.maxY+1 else {
                throw ScopeError.message("Settings row clipped: "+name)
            }
            settingsTop=settings.minY
            func color(_ point:CGPoint)->[Int]? {
                let scaleX=Double(bitmap.pixelsWide)/size.width,scaleY=Double(bitmap.pixelsHigh)/size.height
                let y=host.isFlipped ? point.y:size.height-point.y
                guard let rgb=bitmap.colorAt(x:min(bitmap.pixelsWide-1,max(0,Int(point.x*scaleX))),y:min(bitmap.pixelsHigh-1,max(0,Int(y*scaleY)))) else{return nil}
                return [rgb.redComponent,rgb.greenComponent,rgb.blueComponent,rgb.alphaComponent].map{Int(($0*255).rounded())}
            }
            // Verify the body too. A failed compositing layer can erase a panel
            // while leaving the sidebar and the title-bar samples intact.
            for x in 1...6 {
                for y in 1...5 {
                    let point=CGPoint(x:sidebar.bounds.width+(size.width-sidebar.bounds.width)*CGFloat(x)/7,
                                      y:size.height*CGFloat(y)/6)
                    guard let rgba=color(point),rgba[3]>=210 else {
                        throw ScopeError.message("Missing content surface: "+name+" \(x),\(y)")
                    }
                }
            }
            // The leading gutter stays clear of both the icon and localized titles.
            selected=color(row.convert(CGPoint(x:row.bounds.minX+(collapsed ? 22:16),y:row.bounds.midY),to:host))
            background=color(sidebar.convert(CGPoint(x:sidebar.bounds.maxX-5,y:sidebar.bounds.height*0.4),to:host))
            contentTop=color(CGPoint(x:sidebar.bounds.width+28,y:host.isFlipped ? 6:size.height-6))
            guard let sidebarRGB=background?.prefix(3),let minChannel=sidebarRGB.min(),let maxChannel=sidebarRGB.max(),
                  maxChannel-minChannel<=3 else {throw ScopeError.message("Tinted sidebar background: "+name)}
            let expected=name.hasPrefix("dark") ? [65,65,65,255]:[218,218,218,255]
            guard let selected,zip(selected,expected).allSatisfy({abs($0-$1)<=3}) else {throw ScopeError.message("Selection color drift: "+name+" "+String(describing:selected))}
            let expectedTop=name.hasPrefix("dark") ? [28,28,28,255]:[245,245,245,255]
            guard let contentTop,zip(contentTop,expectedTop).allSatisfy({abs($0-$1)<=3}) else {throw ScopeError.message("Content background does not reach titlebar: "+name+" "+String(describing:contentTop))}
            if name.hasSuffix("-metrics-compact") || name.hasSuffix("-metrics-adreno") {
                // A higher layout priority on one tile can collapse its siblings
                // even when all three still have a visible background.
                let pane=ConsoleLayout(size:CGSize(width:size.width-sidebar.bounds.width,height:size.height))
                let center=(size.width+sidebar.bounds.width)/2
                let offset=(pane.width+pane.gap)/6
                for (x,y) in [(center-offset,269.0),(center+offset,269.0),(center,430.0),(center,600.0)] {
                    guard let gap=color(CGPoint(x:x,y:host.isFlipped ? y:size.height-y)),
                          zip(gap,expectedTop).allSatisfy({abs($0-$1)<=3}) else {
                        throw ScopeError.message("Uneven overview columns at \(x),\(y): "+name)
                    }
                }
            }
            // Sample the clear space inside the middle tile, away from its
            // number, title and thermometer. A bare label on the canvas fails.
            if ["-metrics-compact","-metrics-sparse","-metrics-gpu-only"].contains(where:name.hasSuffix) {
                let x=(size.width+sidebar.bounds.width)/2
                let y:CGFloat=name.hasSuffix("-metrics-compact") ? 269:124
                guard let surface=color(CGPoint(x:x,y:host.isFlipped ? y:size.height-y)),
                      zip(surface,expectedTop).contains(where:{abs($0-$1)>5}) else {
                    throw ScopeError.message("CPU temperature card lost its surface: "+name)
                }
            }
            guard abs(sidebar.bounds.width-(collapsed ? ConsoleSidebar.collapsedWidth:ConsoleSidebar.width))<=1 else {
                throw ScopeError.message("Sidebar width drift: "+name+" \(sidebar.bounds.width)")
            }
        }
        if !name.hasSuffix("popover"),sidebarWidth==nil {throw ScopeError.message("Missing sidebar measurement: "+name)}
        window.contentViewController=nil
        return RenderEvidence(width:size.width,height:size.height,sidebarWidth:sidebarWidth,sidebarHeight:sidebarHeight,sidebarTop:sidebarTop,settingsTop:settingsTop,selectedColor:selected,sidebarColor:background,contentTopColor:contentTop)
    }
}
