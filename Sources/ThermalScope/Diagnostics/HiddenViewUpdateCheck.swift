import Foundation
import AppKit
import Combine
import ThermalCore

/// Isolated fixtures: verifies deferring view invalidation never pauses history collection.
enum HiddenViewUpdateCheck {
    /// Exercise real read-only sampling at normal speed. Never install this
    /// delegate on NSApp or enter the single-instance / login launch path.
    @MainActor static func measureMenuIdle() {
        let args=CommandLine.arguments
        guard args.contains("--ui-check"),let index=args.firstIndex(of:"--menu-idle-check"),
              args.indices.contains(index+1),let seconds=Int(args[index+1]),(10...3600).contains(seconds)
        else{exit(2)}
        _=NSApplication.shared
        let owner=AppDelegate()
        if args.contains("--eager-window") {owner.prepareWindow()}
        let model=owner.model
        model.setVisualUpdatesEnabled(false)
        var samples=0
        model.statusChanged={ [weak model] _ in
            guard let model else{return}
            let image=MenuBarAppearanceRenderer.currentImage(model:model,appearance:NSApp.effectiveAppearance)
            if image.size.width>0 {samples+=1}
        }
        withExtendedLifetime(owner) {RunLoop.main.run(until:Date().addingTimeInterval(Double(seconds)))}
        model.shutdown()
        guard samples>0,model.processes.sampledAt != nil,model.timeline.points.isEmpty else{exit(3)}
        print("PASS: \(samples) menu samples at \(model.interval)s, window allocated \(owner.window != nil). No controls, user logs, widgets or persistent histories.")
    }

    @MainActor static func run() {
        let readings=LiveReadings(),history=MetricHistoryStore(),sensors=SensorHistoryStore(),timeline=TemperatureTimelineStore(),fans=FanControlReadings()
        var notifications=0
        let subscriptions=[readings.objectWillChange.sink{notifications+=1},history.objectWillChange.sink{notifications+=1},sensors.objectWillChange.sink{notifications+=1},timeline.objectWillChange.sink{notifications+=1},fans.objectWillChange.sink{notifications+=1}]
        for i in 0..<120 {
            let sample=Snapshot(date:Date(timeIntervalSince1970:10_000+Double(i*5)),cpuUsage:Double(i%100),sensors:[SensorReading(key:"TC0P",label:"CPU",celsius:Double(40+i%40))],fans:[],speedLimit:100,schedulerLimit:100,availableCPUs:4,totalCPUs:4,thermalState:0,thermalWarning:nil,turbo:.driverNotLoaded,acPower:true,lowPower:false,smcAvailable:true)
            fans.update(FanSessionStatus(remainingSeconds:1800-Double(i*5),targets:[FanTarget(id:0,rpm:2000)],protectionActive:false),at:Double(i*5),publish:false)
            readings.update(sample,publish:false);history.record(sample,telemetry:nil,publish:false);sensors.record(sample,menuSensors:[MenuSensorReference(key:"TC0P",kind:.temperature)],publish:false);timeline.append(sample,mode:"system",publish:false)
        }
        guard notifications==0,readings.snapshot?.cpuUsage==19,history.points(.cpuUsage,minutes:10).count==120,history.points(.cpuUsage,minutes:10).last?.value==19,history.end==readings.snapshot?.date,timeline.points.isEmpty else{print("Hidden collection failed");exit(2)}
        guard sensors.points(for:"cpu",minutes:10).count==120,sensors.points(for:"cpu",minutes:10).last?.value==79 else{print("Hidden sensor collection failed");exit(5)}
        guard sensors.menuPoints(for:MenuSensorReference(key:"TC0P",kind:.temperature)).count==25,sensors.menuPoints(for:MenuSensorReference(key:"TC0P",kind:.temperature)).last?.value==79 else{print("Hidden menu sensor collection failed");exit(6)}
        readings.resumeVisualUpdates();history.resumeVisualUpdates();sensors.resumeVisualUpdates();timeline.resumeVisualUpdates();fans.resumeVisualUpdates()
        guard notifications==5,sensors.revision==1,fans.remaining(at:600)==1200,fans.status?.targets.first?.rpm==2000,history.revision==1,timeline.fullPoints.count==120,timeline.latest==79,timeline.end==history.end else{print("Visible catch-up failed");exit(3)}
        fans.update(nil,at:600,publish:false)
        guard fans.remaining(at:600)==nil,fans.status==nil,notifications==5 else{print("Fan session clearing failed");exit(4)}
        withExtendedLifetime(subscriptions){}
        checkProcessUpdates()
        checkTokenRefresh()
        print("PASS: 120 hidden samples retained without view notifications; common sensor histories, readings, timeline and fan telemetry catch up once.")
    }

    private static func checkTokenRefresh() {
        let now=Date(timeIntervalSince1970:10_000)
        let idle=TokenRefreshDemand(visible:false,usage:false,quota:false,budgets:true)
        let quota=TokenRefreshDemand(visible:false,usage:false,quota:true,budgets:false)
        guard idle == .idle,idle.nextDelay(lastUsage:nil,lastQuota:nil,now:now)==nil,
              quota == .allowance,quota.nextDelay(lastUsage:nil,lastQuota:now,now:now)==60,
              TokenRefreshDemand(visible:false,usage:false,quota:true,budgets:true) == .full,
              TokenRefreshDemand(visible:false,usage:true,quota:false,budgets:false) == .full,
              TokenRefreshDemand(visible:true,usage:false,quota:false,budgets:false) == .full,
              TokenRefreshDemand.full.nextDelay(lastUsage:nil,lastQuota:now,now:now)==0,
              TokenRefreshDemand.full.nextDelay(lastUsage:now,lastQuota:nil,now:now.addingTimeInterval(42))==18,
              TokenRefreshDemand.full.nextDelay(lastUsage:now,lastQuota:nil,now:now.addingTimeInterval(90))==0,
              !TokenRefreshDemand.full.canEvict(saved:true,lastUsage:now,now:now.addingTimeInterval(600)),
              !idle.canEvict(saved:false,lastUsage:now,now:now.addingTimeInterval(600)),
              !idle.canEvict(saved:true,lastUsage:now,now:now.addingTimeInterval(299)),
              quota.canEvict(saved:true,lastUsage:now,now:now.addingTimeInterval(300)),
              TokenRefreshDemand.full.nextDelay(lastUsage:now,lastQuota:nil,now:now.addingTimeInterval(-1))==0
        else{print("Invalid background token scan schedule");exit(11)}
    }

    @MainActor private static func checkProcessUpdates() {
        let processes=ProcessObserver(startSampling:false)
        var changes=0
        let subscription=processes.objectWillChange.sink{changes+=1}
        processes.setVisualUpdatesEnabled(false)
        let start=Date(timeIntervalSince1970:10_000)
        for i in 0...12 {
            let elapsed=Double(i*5)
            let values=[ProcessReading(pid:2_000_000,parentPID:1,uid:501,started:1,name:"A",cpu:elapsed+10,memory:1),
                        ProcessReading(pid:2_000_001,parentPID:1,uid:501,started:2,name:"B",cpu:5,memory:10)]
            processes.receive(values,skipped:i,now:elapsed,date:start.addingTimeInterval(elapsed))
        }
        guard changes==0,processes.observedSeconds==60,processes.diagnosticActivity.first?.currentCPU==70,
              processes.sampledAt==start.addingTimeInterval(60),processes.unavailable==12 else{exit(7)}
        processes.setVisualUpdatesEnabled(true)
        processes.setVisualUpdatesEnabled(true)
        guard changes==1,processes.rows.first?.name=="A",processes.usage.count==2 else{exit(8)}
        processes.sort = .memory
        guard processes.rows.first?.name=="B",processes.allRows.first?.name=="A" else{exit(9)}
        processes.receive([],skipped:0,now:65,date:start.addingTimeInterval(65))
        guard changes==3,processes.rows.isEmpty,processes.usage.isEmpty,processes.sampledAt==nil else{exit(10)}
        withExtendedLifetime(subscription){}
    }
}
