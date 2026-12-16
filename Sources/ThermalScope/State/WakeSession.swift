import Foundation
import ThermalCore
import CSMC

enum WakeMode:String,CaseIterable {
    case system="保持运行",display="屏幕常亮",lid="合盖运行"
    var detail:String {
        switch self {
        case .system:return "阻止闲置休眠，屏幕可以自动熄灭。"
        case .display:return "保持系统和屏幕唤醒，适合演示。"
        case .lid:return "仅接电生效，可能需要授权。请保持通风，放入包前关闭。"
        }
    }
}

struct WakeTarget:Hashable {
    let name:String
    let pid:Int32
    let start:UInt64
    var title:String {name+" · \(pid)"}
    var running:Bool {ts_process_identity(pid,getuid(),start)==1}
}

@MainActor final class WakeSession:ObservableObject {
    @Published private(set) var mode:WakeMode?
    @Published private(set) var deadline:Date?
    @Published private(set) var target:WakeTarget?
    @Published private(set) var issue:String?
    let lid:ClamshellModeModel
    private let battery:()->Double?
    private let acquire:(WakeMode)->()->Void
    private let alive:(WakeTarget)->Bool
    private var release:(()->Void)?
    private var startedOnAC=false
    private var timer:Timer?
    init(lid:ClamshellModeModel,battery:@escaping()->Double?,
         alive:@escaping(WakeTarget)->Bool={$0.running},
         acquire:@escaping(WakeMode)->()->Void={ mode in
             let options:ProcessInfo.ActivityOptions=mode == .display ? [.idleSystemSleepDisabled,.idleDisplaySleepDisabled]:[.idleSystemSleepDisabled]
             let token=ProcessInfo.processInfo.beginActivity(options:options,reason:"ShowMac keep awake")
             return {ProcessInfo.processInfo.endActivity(token)}
         }) {
        self.lid=lid;self.battery=battery;self.acquire=acquire;self.alive=alive
    }
    var active:Bool {mode != nil}
    func start(_ choice:WakeMode,hours:Int,target:WakeTarget?=nil,now:Date=Date()) {
        guard !active,[0,1,2,4,8].contains(hours) else{return}
        lid.refresh()
        issue=nil
        if let target,!alive(target) {issue="所选进程已结束";return}
        guard !unsafe else{issue="电量过低或热压力过高，无法启动。";return}
        startedOnAC=lid.environment?.acPower==true && lid.environment?.portable==true
        if choice == .lid {
            guard lid.beginTimed() else{issue=lid.detail;return}
        } else {
            release=acquire(choice)
        }
        self.target=target
        deadline=hours==0 ? nil:now.addingTimeInterval(Double(hours*3600))
        mode=choice
        let timer=Timer(timeInterval:2,repeats:true){[weak self] _ in
            MainActor.assumeIsolated {self?.check()}
        }
        self.timer=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    private var unsafe:Bool {
        lid.environment?.thermalCritical==true || ProcessInfo.processInfo.thermalState == .critical ||
            (lid.environment?.acPower != true && (battery() ?? 100)<=20)
    }
    func check(now:Date=Date()) {
        guard let mode else{return}
        lid.refresh()
        if mode == .lid && !lid.timed {
            if lid.status.failed {issue=lid.detail}
            stop();return
        }
        if unsafe || (startedOnAC && lid.environment?.acPower != true) ||
            (deadline.map{now >= $0} ?? false) || target.map({!alive($0)})==true {stop()}
    }
    func stop() {
        timer?.invalidate();timer=nil
        if mode == .lid && lid.timed {lid.setEnabled(false)}
        release?();release=nil;deadline=nil;target=nil;mode=nil
    }
    func remaining(at date:Date)->String {
        guard let deadline else{return L("不限时")}
        let seconds=max(0,Int(ceil(deadline.timeIntervalSince(date))))
        return String(format:"%d:%02d:%02d",seconds/3600,seconds/60%60,seconds%60)
    }
}
