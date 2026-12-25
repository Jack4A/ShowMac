import Foundation
import Darwin
import CSMC
import ThermalCore

final class SessionControl {
    private let fans:FanControlSession
    private let clamshell:ClamshellController
    init(owner:Int32,uid:UInt32) {
        let hardware=SMC()
        let sampler=FanTemperatureSampler(smc:hardware)
        fans=FanControlSession(hardware:hardware,sample:sampler.sample,now:{ts_continuous_seconds()},
                               isCancelled:{ts_should_stop() != 0 || ts_owner_alive(owner,uid) != 1})
        clamshell=ClamshellController(owner:owner,uid:uid)
    }
    func shutdown() {try? clamshell.stop();try? fans.stop()}
    func status()->ControlReply {
        var reply=fans.status()
        reply.clamshell=clamshell.status();return reply
    }
    func handle(_ request:ControlRequest) throws ->ControlReply {
        #if arch(arm64)
        try FanControlPolicy.validate(request,appleSilicon:true)
        #else
        try FanControlPolicy.validate(request,appleSilicon:false)
        #endif
        switch request.command {
        case "hello","status":return status()
        case "flush-dns":
            guard try ProcessRunner.run("/usr/bin/dscacheutil",["-flushcache"],timeout:6).status==0,
                  try ProcessRunner.run("/usr/bin/killall",["-HUP","mDNSResponder"],timeout:6).status==0 else{throw ScopeError.message("无法刷新 DNS 缓存")}
            var reply=status();reply.ok=true;reply.message="已刷新 DNS 缓存";return reply
        case "change-dns":
            guard let change=request.dns else{throw ScopeError.message("无效的 DNS 设置")}
            let connection=LocalConnection.read()
            try change.verifyConnection(connection)
            let servers=change.after.isEmpty ? ["Empty"]:change.after
            let result=try ProcessRunner.run("/usr/sbin/networksetup",["-setdnsservers",connection.name]+servers,timeout:10)
            guard result.status==0 else{throw ScopeError.message("无法修改 DNS")}
            for _ in 0..<20 {
                let current=LocalConnection.read()
                if current.serviceID==change.serviceID && current.manual==change.after {
                    var reply=status();reply.ok=true;reply.message="已更新 DNS";return reply
                }
                Thread.sleep(forTimeInterval:0.1)
            }
            throw ScopeError.message("无法确认 DNS 设置，请在系统设置中检查。")
        case "purge-cache":
            guard try ProcessRunner.run("/usr/sbin/purge",[],timeout:25).status==0 else {throw ScopeError.message("未能清理文件缓存")}
            var reply=status();reply.ok=true;reply.message="已清理文件缓存";return reply
        case "power-optimize","power-restore":
            let hardware=SystemPowerAccess()
            let outcome:PowerOutcome
            if request.command=="power-optimize" {outcome=try PowerTransaction.apply(request.powerPlan!,using:hardware)}
            else {outcome=try PowerTransaction.restore(request.powerBackup!,using:hardware)}
            if request.powerPlan?.disableTurbo == true || request.powerBackup?.turboBefore != nil {
                fans.detachTurbo()
            }
            var reply=status();reply.ok=true;reply.power=outcome
            reply.message=request.command=="power-optimize" ? (outcome.changed ? "优化设置已确认生效":"所选设置已满足"):(outcome.skipped>0 ? "恢复已结束；外部更改保留":"原设置已恢复")
            return reply
        case "clamshell-start","clamshell-stop":
            if request.command=="clamshell-start" {try clamshell.start()} else {try clamshell.stop()}
            var reply=status();reply.ok=true;reply.message=clamshell.status().message;return reply
        case "shutdown":try clamshell.stop();try fans.stop();return status()
        case "auto":
            try fans.restoreAuto();return status()
        case "turbo-disable","turbo-enable":
            try setTurbo(disable:request.command=="turbo-disable")
            // Independent Turbo adjustments keep the fan curve running, but stop
            // presenting the original combined policy as an unchanged preset.
            fans.detachTurbo();return status()
        case "test-fans":
            try fans.start(curve:.manual(percent:100),mode:"custom",name:"风扇验证",duration:5)
            return status()
        case "profile":
            guard let mode=ThermalProfile.allCases.first(where:{$0.command==request.profile}) else {throw ScopeError.message("无效模式")}
            var previous:Int32 = -1
            if mode != .custom {
                try fans.stop()
                previous=ts_turbo_driver_state()
                try setTurbo(disable:mode.disablesTurbo)
            }
            do {
                try fans.start(curve:mode == .custom ? request.curve!:mode.curve,
                               mode:mode.command,name:request.label ?? mode.rawValue,duration:request.duration ?? 1800,continuous:request.continuous==true)
            } catch {
                // A mode change is a transaction: do not leave half the preset applied.
                if mode != .custom,previous>=0 {
                    do {try setTurbo(disable:previous==1)}
                    catch let rollback {throw ScopeError.message("\(error.localizedDescription)；睿频回退失败：\(rollback.localizedDescription)")}
                }
                throw error
            }
            return status()
        default:throw ScopeError.message("未知控制命令")
        }
    }
}
func runControlSession(_ args:[String]) throws {
    guard geteuid()==0,args.count==4,let owner=Int32(args[2]),let uid=UInt32(args[3]),
          uid>0,getuid()==uid,ts_owner_alive(owner,uid)==1 else {throw ScopeError.message("原生授权会话身份验证失败")}
    signal(SIGPIPE,SIG_IGN);ts_install_stop_handlers()
    let controller=SessionControl(owner:owner,uid:uid)
    let input=ControlChannel(fd:STDIN_FILENO),output=ControlChannel(fd:STDOUT_FILENO)
    DispatchQueue.global(qos:.utility).async {
        while ts_owner_alive(owner,uid)==1 && ts_should_stop()==0 {usleep(200000)}
        controller.shutdown();exit(0)
    }
    defer{controller.shutdown()}
    while let data=try input.readLine(timeout:86400) {
        guard ts_owner_alive(owner,uid)==1 else {break}
        let reply:ControlReply
        var shutdown=false
        do {
            let request=try JSONDecoder().decode(ControlRequest.self,from:data)
            reply=try controller.handle(request);shutdown=request.command=="shutdown"
        } catch {reply=ControlReply(ok:false,message:error.localizedDescription)}
        try output.send(reply)
        if shutdown {break}
    }
}
