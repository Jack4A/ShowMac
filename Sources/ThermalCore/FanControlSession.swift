import Foundation

/// The helper serializes commands. One worker owns the hardware until it
/// restores Auto, including across independent curve and timer changes.
public final class FanControlSession {
    private let hardware:CoolingHardware
    private let sample:()->Snapshot
    private let now:()->Double
    private let isCancelled:()->Bool
    private let condition=NSCondition()
    private var running=false
    private var cancelled=false
    private var applied=false
    private var pending:CurveLease.Plan?
    private var failure:String?
    private var restoreFailure:CoolingLease.RestoreFailure?
    private var session:String?
    private var profile:String?
    private var label:String?
    private var progress:FanControlProgress?

    public init(hardware:CoolingHardware,sample:@escaping ()->Snapshot,now:@escaping ()->Double,isCancelled:@escaping ()->Bool) {
        self.hardware=hardware;self.sample=sample;self.now=now;self.isCancelled=isCancelled
    }

    public func status()->ControlReply {
        condition.lock();defer{condition.unlock()}
        let status:FanSessionStatus?
        if running,applied,let progress {
            status=FanSessionStatus(remainingSeconds:progress.deadline.isFinite ? max(0,progress.deadline-now()):0,
                                    targets:progress.targets,protectionActive:progress.protectionActive,
                                    continuous:progress.deadline.isInfinite,input:progress.input)
        } else {status=nil}
        return ControlReply(ok:failure==nil,message:failure ?? (running ? "控制已确认生效":"风扇由系统管理"),session:session,profile:profile,label:label,fanStatus:status)
    }

    public func detachTurbo() {
        condition.lock();defer{condition.unlock()}
        if running {profile="custom";label="独立风扇策略"}
    }

    public func stop() throws {
        condition.lock();defer{condition.unlock()}
        try stopLocked()
        if let restoreFailure {throw restoreFailure}
    }

    private func stopLocked() throws {
        cancelled=true
        condition.broadcast()
        let limit=Date().addingTimeInterval(12)
        while running {
            guard condition.wait(until:limit) else {throw ScopeError.message("等待风扇恢复自动超时，未开始下一操作")}
        }
    }

    public func restoreAuto() throws {
        condition.lock();defer{condition.unlock()}
        try stopLocked()
        let fans=hardware.fans()
        guard !fans.isEmpty else {throw ScopeError.message("没有可读取的风扇")}
        // The worker already restored its original modes. Avoid a second write
        // (which can replace automatic mode 3 with 0), but retry failed handoffs.
        let ids=restoreFailure?.ids ?? fans.filter{$0.manual != false}.map(\.id)
        do {
            try CoolingLease.restoreAuto(hardware,ids:ids)
        } catch let error as CoolingLease.RestoreFailure {
            restoreFailure=error;failure=error.localizedDescription
            throw error
        }
        restoreFailure=nil;failure=nil
    }

    public func start(curve:FanCurve,mode:String,name:String,duration:Double,continuous:Bool=false) throws {
        let plan=try CurveLease.Plan(curve:curve,duration:duration,continuous:continuous,now:now())
        condition.lock();defer{condition.unlock()}
        if running,applied,!cancelled,profile=="custom",mode=="custom" {
            pending=plan
            applied=false
            condition.broadcast()
        } else {
            if running {try stopLocked()}
            if let restoreFailure {throw restoreFailure}
            cancelled=false;running=true;applied=false;failure=nil
            DispatchQueue.global(qos:.userInitiated).async { [self] in run(plan) }
        }
        let limit=Date().addingTimeInterval(12)
        while running && !applied {
            guard condition.wait(until:limit) else {
                cancelled=true;condition.broadcast()
                throw ScopeError.message("控制确认超时，已请求恢复系统自动")
            }
        }
        guard running,applied,!cancelled else {throw ScopeError.message(failure ?? "控制未生效")}
        session=UUID().uuidString;profile=mode;label=name
    }

    private func shouldStop()->Bool {
        condition.lock();let stop=cancelled;condition.unlock()
        return stop || isCancelled()
    }

    private func waitForChange(until deadline:Double)->CurveLease.Plan? {
        condition.lock();defer{condition.unlock()}
        while pending==nil && !cancelled && !isCancelled() {
            let remaining=deadline-now()
            if remaining<=0 {break}
            // Stop and reconfigure signal immediately. Still check owner death
            // and termination signals while idle, even across system sleep.
            _=condition.wait(until:Date().addingTimeInterval(min(0.1,remaining)))
        }
        defer {pending=nil}
        return pending
    }

    private func run(_ plan:CurveLease.Plan) {
        var workerError:Error?
        do {
            try CurveLease.run(hardware:hardware,plan:plan,sample:sample,now:now,isCancelled:shouldStop,
                               waitUntil:waitForChange) {progress,confirmed in
                condition.lock();defer{condition.unlock()}
                self.progress=progress
                // A regular tick already in flight cannot confirm a queued change.
                if confirmed {applied=true;condition.broadcast()}
            }
        } catch {workerError=error}
        condition.lock()
        restoreFailure=workerError as? CoolingLease.RestoreFailure
        failure=workerError?.localizedDescription;running=false;applied=false;pending=nil
        session=nil;profile=nil;label=nil;progress=nil
        condition.broadcast();condition.unlock()
    }
}
