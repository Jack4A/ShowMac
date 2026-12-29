import Foundation
import ThermalCore

final class FanControlSessionTests {
    private func session(_ fans:FakeFans,sample:@escaping ()->Snapshot = {CurveTests().snapshot()}) -> FanControlSession {
        FanControlSession(hardware:fans,sample:sample,now:{ProcessInfo.processInfo.systemUptime},isCancelled:{false})
    }

    func testSwitchKeepsOwnershipAndConfirmsNewTargets() throws {
        let fans=FakeFans(),control=session(fans)
        defer {try? control.stop()}
        try control.start(curve:.performance,mode:"custom",name:"A",duration:60)
        let first=control.status()
        try control.start(curve:.quiet,mode:"custom",name:"B",duration:60,continuous:true)
        let next=control.status()
        expectNotEqual(first.session,next.session)
        expectEqual(next.label,"B")
        expectEqual(next.fanStatus?.continuous,true)
        let quiet=CurvePolicy.rpm(percent:FanCurve.quiet.percent(at:60),minimum:1800,maximum:5500)
        expectEqual(next.fanStatus?.targets.map(\.rpm),[quiet,quiet])
        expectEqual(fans.writes,["mode0=true","target0","mode1=true","target1","target0","target1"])
        let before=fans.writes
        try control.start(curve:.quiet,mode:"custom",name:"C",duration:15)
        expectTrue((control.status().fanStatus?.remainingSeconds ?? 0)>13)
        expectEqual(fans.writes,before)
        try control.restoreAuto()
        expectEqual(fans.writes,before+["mode0=false","mode1=false"])
        expectNil(control.status().session)
    }

    func testSwitchRejectsLostOwnershipAndRollsBack() throws {
        for failure in ["external","write","sensor"] {
            let fans=FakeFans()
            var samples=0
            let control=session(fans) {
                samples+=1
                if samples==2 {
                    if failure=="external" {fans.targets[1]+=100}
                    if failure=="write" {fans.failTarget=1}
                }
                return CurveTests().snapshot(failure=="sensor" && samples>1 ? nil:60)
            }
            defer {try? control.stop()}
            try control.start(curve:.quiet,mode:"custom",name:"A",duration:60)
            expectThrows(try control.start(curve:.performance,mode:"custom",name:"B",duration:60))
            expectFalse(control.status().ok)
            expectNil(control.status().fanStatus)
            expectEqual(fans.modes,[false,false])
            expectEqual(fans.writes.filter{$0.hasSuffix("=true")}.count,2)
            if failure != "write" {expectEqual(fans.writes.filter{$0.hasPrefix("target")}.count,2)}
        }
    }

    func testSmallEditAndShortDeadline() throws {
        let fans=FakeFans(),control=session(fans)
        defer {try? control.stop()}
        try control.start(curve:.manual(percent:50),mode:"custom",name:"A",duration:60,continuous:true)
        try control.start(curve:.manual(percent:50.5),mode:"custom",name:"B",duration:0.25)
        expectEqual(control.status().fanStatus?.targets.map(\.rpm),[3668.5,3668.5])
        let limit=ProcessInfo.processInfo.systemUptime+1.5
        while control.status().session != nil && ProcessInfo.processInfo.systemUptime<limit {
            Thread.sleep(forTimeInterval:0.01)
        }
        expectNil(control.status().session)
        try control.stop()
        expectEqual(fans.modes,[false,false])
    }

    func testFrequentUpdatesKeepCooldownRate() throws {
        let fans=FakeFans()
        var clock=0.0,rpms=[Double]()
        try CurveLease.run(hardware:fans,curve:.quiet,duration:3,sample:{
            CurveTests().snapshot(clock==1 ? 50:95)
        },now:{clock},isCancelled:{false},wait:{clock+=1},onUpdate:{rpms.append($0.targets[0].rpm)})
        expectEqual(rpms,[5500,5426,5500])
        expectEqual(CurvePolicy.smooth(desired:20,previous:80,elapsed:0),80)
        expectEqual(CurvePolicy.smooth(desired:20,previous:80,elapsed:30),76)
    }

    func testSwitchUsesFreshThermalProtectionAndRetriesFailedAuto() throws {
        let fans=FakeFans()
        var samples=0
        let control=session(fans) {
            samples+=1
            return CurveTests().snapshot(55,storage:samples==1 ? 45:76)
        }
        defer {try? control.stop()}
        try control.start(curve:.balanced,mode:"custom",name:"A",duration:60)
        try control.start(curve:.quiet,mode:"custom",name:"B",duration:60)
        expectEqual(control.status().fanStatus?.protectionActive,true)
        expectEqual(fans.targets,[5500,5500])
        fans.failRestore=0
        expectThrows(try control.restoreAuto())
        fans.failRestore=nil
        try control.restoreAuto()
        expectTrue(control.status().ok)
        expectEqual(fans.modes,[false,false])
        expectEqual(fans.writes.filter{$0=="mode1=false"}.count,1)
    }
}
