import AppKit
import SwiftUI
import ThermalCore

/// Exercise the old-system branches with isolated fixtures on a current runner.
@MainActor enum CompatibilityUICheck {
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
            let end=Date(timeIntervalSince1970:1_800_000_000)
            model.statusPanel=StatusPanelConfiguration()
            model.applyMenuPreset(0)
            var evidence:[String:RenderEvidence]=[:]
            for index in 0..<25 {
                let sample=Snapshot(date:end.addingTimeInterval(Double(index-24)*5),cpuUsage:index>15 ? 95:Double(index*4),sensors:[SensorReading(key:"TC0P",label:"CPU",celsius:Double(60+index)),SensorReading(key:"TG0P",label:"GPU",celsius:50),SensorReading(key:"TH0x",label:"Storage",celsius:38)],fans:[FanReading(id:0,rpm:1500,minimum:1000,maximum:6000,manual:false,controllable:true)],speedLimit:100,schedulerLimit:100,availableCPUs:8,totalCPUs:8,thermalState:0,thermalWarning:nil,turbo:.unsupported,acPower:true,lowPower:false,smcAvailable:true,memoryPressure:.normal)
                let network=NetworkSpeed(
                    download:Double([3,5,2,8,6,9,4,7,5,10,6,4,8][index%13])*1_550_000,
                    upload:Double([6,3,4,7,2,5,3,8,7,4,5][index%11])*96_000)
                model.readings.update(sample,network:network,publish:false)
                let telemetry=try JSONDecoder().decode(SystemTelemetry.self,from:JSONSerialization.data(withJSONObject:["date":sample.date.timeIntervalSinceReferenceDate,"memoryUsed":8_589_934_592.0,"memoryTotal":17_179_869_184.0,"batteryPercent":65.0]))
                model.readings.update(telemetry,publish:false)
                model.metricHistory.record(sample,telemetry:telemetry,network:network,publish:false)
                model.sensorHistory.record(sample,menuSensors:[],publish:false)
                model.timeline.append(sample,mode:index<12 ? "系统自动":"均衡",publish:false)
            }
            model.timeline.resumeVisualUpdates()
            model.electricity.resume()
            // Keep example records inside the displayed day, including captures after midnight.
            let energyEnd=Calendar.current.startOfDay(for:Date()).addingTimeInterval(12*3600)
            for index in 0...360 {
                model.electricity.recordPower(25+Double(index%80),source:.system,at:energyEnd.addingTimeInterval(Double(index-360)*10),publish:false)
            }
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
            var count=0
            for theme in ["light","dark"] {
                model.theme=theme
                for page in [ConsolePage.metrics,.thermal,.sensors,.optimization,.electricity] {
                    model.tab=0;model.navigation.metric=nil;model.navigation.page=page
                    evidence[theme+"-"+page.rawValue]=try render(ConsoleShell(model:model),name:theme+"-"+page.rawValue,size:CGSize(width:1000,height:760))
                    count+=1
                }
                model.navigation.showTokens(period:.month)
                evidence[theme+"-tokens"]=try render(ConsoleShell(model:model),name:theme+"-tokens",size:CGSize(width:1000,height:840));count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-compact",size:CGSize(width:900,height:740));count+=1
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-detail",size:CGSize(width:1060,height:1100));count+=1
                model.navigation.showTokens(period:.day,provider:"codex")
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-day",size:CGSize(width:900,height:740));count+=1
                model.navigation.showTokens(period:.week)
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-week",size:CGSize(width:900,height:740));count+=1
                model.navigation.tokenSelection=UsageSelection(period:.day,anchor:Calendar.current.date(byAdding:.day,value:-3,to:energyEnd))
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-empty",size:CGSize(width:900,height:740));count+=1
                model.tokens.enabled=false
                _=try render(ConsoleShell(model:model),name:theme+"-tokens-paused",size:CGSize(width:900,height:740));count+=1
                model.tokens.enabled=true
                model.navigation.metric = .cpuUsage
                model.navigation.page = .metrics
                evidence[theme+"-metric"]=try render(ConsoleShell(model:model),name:theme+"-metric",size:CGSize(width:1000,height:760));count+=1
                model.navigation.showMetric(.download)
                _=try render(ConsoleShell(model:model),name:theme+"-network",size:CGSize(width:900,height:740));count+=1
                model.tab=1
                evidence[theme+"-settings"]=try render(ConsoleShell(model:model),name:theme+"-settings",size:CGSize(width:1000,height:760));count+=1
                let previousComponents=model.menuComposition
                model.pinCombinedNetwork()
                let menuImage=MenuBarAppearanceRenderer.image(tiles:MenuBarAppearanceRenderer.tiles(model:model),ending:end,spacing:18,graphWidth:44,background:false,appearance:NSAppearance(named:theme=="dark" ? .darkAqua:.aqua))
                _=try render(Image(nsImage:menuImage).fixedSize().padding(.horizontal,16).padding(.vertical,6).background(Palette.surface).preferredColorScheme(model.colorScheme),name:theme+"-network-menu-popover",size:CGSize(width:menuImage.size.width+32,height:34));count+=1
                model.pinTokenMetric(.tokens)
                model.pinTokenMetric(.tokenQuota,provider:"codex")
                let previousProcesses=model.statusPanel.showProcesses
                model.statusPanel.showProcesses=false
                let previewHeight:CGFloat=100+78+StatusCardLayout.height(count:model.statusPanel.cards.count)+94
                evidence[theme+"-popover"]=try render(StatusOverview(model:model,height:previewHeight,onNavigate:{_ in},onSettings:{},onActions:{},onResize:{_ in}),name:theme+"-popover",size:CGSize(width:390,height:previewHeight));count+=1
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
                _=try render(FanStopTimerButton(model:model).timerOptions,name:theme+"-stop-timer-popover",size:CGSize(width:260,height:250));count+=1
                model.fanStopTimer=nil
                for (name,state) in [("allowed",TurboState.driverNotLoaded),("disabled",.disabledDriverLoaded),("unknown",.unknown)] {
                    _=try render(TurboSettingsRow(state:state,busy:false,setAllowed:{_ in}).padding(16).frame(maxWidth:.infinity,maxHeight:.infinity).background(Palette.surface).preferredColorScheme(model.colorScheme),name:theme+"-turbo-"+name+"-popover",size:CGSize(width:520,height:60));count+=1
                }
            }
            guard before.isEqual(NSDictionary(dictionary:UserDefaults.standard.persistentDomain(forName:key) ?? [:])) else {throw ScopeError.message("Compatibility check changed saved preferences")}
            if let folder=ProcessInfo.processInfo.environment["THERMALSCOPE_COMPATIBILITY_OUTPUT"] {
                let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
                try encoder.encode(evidence).write(to:URL(fileURLWithPath:folder).appendingPathComponent("appearance-metrics.json"))
            }
            print("PASS: \(count) unified light/dark layouts (overview, fan curve, sensors, diagnosis, electricity, token tabs, quota, tokens, metric detail, settings, popover, native drag state, scene manager and stop timer). Current-OS rendering only; not a macOS 11 runtime certification. No hardware writes or saved preference changes.")
        } catch {print("FAIL: "+error.localizedDescription);exit(1)}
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
        var sidebarWidth:Double?,sidebarHeight:Double?,sidebarTop:Double?,settingsTop:Double?,selected:[Int]?,background:[Int]?,contentTop:[Int]?
        if let sidebar=descendants(host).compactMap({$0 as? SidebarScrollView}).first,let table=sidebar.documentView as? NSTableView,let row=table.rowView(atRow:table.selectedRow,makeIfNecessary:true) {
            sidebarWidth=sidebar.bounds.width
            sidebarHeight=sidebar.bounds.height
            sidebarTop=sidebar.convert(.zero,to:host).y
            settingsTop=table.convert(CGPoint(x:0,y:table.rect(ofRow:table.numberOfRows-1).minY),to:host).y
            func color(_ point:CGPoint)->[Int]? {
                let scaleX=Double(bitmap.pixelsWide)/size.width,scaleY=Double(bitmap.pixelsHigh)/size.height
                let y=host.isFlipped ? point.y:size.height-point.y
                guard let rgb=bitmap.colorAt(x:min(bitmap.pixelsWide-1,max(0,Int(point.x*scaleX))),y:min(bitmap.pixelsHigh-1,max(0,Int(y*scaleY)))) else{return nil}
                return [rgb.redComponent,rgb.greenComponent,rgb.blueComponent,rgb.alphaComponent].map{Int(($0*255).rounded())}
            }
            selected=color(row.convert(CGPoint(x:row.bounds.maxX-24,y:row.bounds.midY),to:host))
            background=color(sidebar.convert(CGPoint(x:sidebar.bounds.maxX-5,y:sidebar.bounds.height*0.4),to:host))
            contentTop=color(CGPoint(x:sidebar.bounds.width+28,y:host.isFlipped ? 6:size.height-6))
            let expected=name.hasPrefix("dark") ? [76,69,80,255]:[255,255,255,255]
            guard let selected,zip(selected,expected).allSatisfy({abs($0-$1)<=3}) else {throw ScopeError.message("Selection color drift: "+name+" "+String(describing:selected))}
            let expectedTop=name.hasPrefix("dark") ? [35,33,44,255]:[244,245,247,255]
            guard let contentTop,zip(contentTop,expectedTop).allSatisfy({abs($0-$1)<=3}) else {throw ScopeError.message("Content background does not reach titlebar: "+name+" "+String(describing:contentTop))}
            guard abs(sidebar.bounds.width-220)<=1 else {
                throw ScopeError.message("Sidebar width drift: "+name+" \(sidebar.bounds.width)")
            }
        }
        if !name.hasSuffix("popover"),sidebarWidth==nil {throw ScopeError.message("Missing sidebar measurement: "+name)}
        window.contentViewController=nil
        return RenderEvidence(width:size.width,height:size.height,sidebarWidth:sidebarWidth,sidebarHeight:sidebarHeight,sidebarTop:sidebarTop,settingsTop:settingsTop,selectedColor:selected,sidebarColor:background,contentTopColor:contentTop)
    }
}
