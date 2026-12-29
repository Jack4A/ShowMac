import Foundation

public struct CurvePoint:Codable,Equatable,Identifiable {
    public var temperature:Double
    public var percent:Double
    public var id:Double { temperature }
    public init(_ temperature:Double,_ percent:Double) { self.temperature=temperature;self.percent=percent }
}
public enum CurveSensor:String,Codable,CaseIterable,Identifiable {
    case cpu="CPU",gpu="GPU",hottest="CPU / GPU 较高温"
    public var id:String { rawValue }
    public func temperature(in sample:Snapshot)->Double? {
        temperature(cpu:sample.cpuTemperature,gpu:sample.temperature(.gpu))
    }
    fileprivate func temperature(cpu:Double?,gpu:Double?)->Double? {
        switch self {case .cpu:return cpu;case .gpu:return gpu;case .hottest:return [cpu,gpu].compactMap{$0}.max()}
    }
}

/// The temperatures and system state used for a single control decision.
public struct FanControlInput:Codable,Equatable {
    public let cpu:Double?
    public let gpu:Double?
    public let storage:Double?
    public let thermalState:Int
    public init(_ sample:Snapshot) {
        cpu=sample.cpuTemperature;gpu=sample.temperature(.gpu)
        storage=sample.temperature(.storage);thermalState=sample.thermalState
    }
    public func temperature(_ source:CurveSensor)->Double? {
        source.temperature(cpu:cpu,gpu:gpu)
    }
    public enum Protection:Equatable {case cpu(Double),gpu(Double),storage(Double),system}
    public var protection:Protection? {
        if let cpu,cpu>=92 {return .cpu(cpu)}
        if let gpu,gpu>=88 {return .gpu(gpu)}
        if let storage,storage>=75 {return .storage(storage)}
        return (2...3).contains(thermalState) ? .system:nil
    }
    public var requiresMaximum:Bool {protection != nil}
}
public struct FanCurve:Codable,Equatable {
    public var points:[CurvePoint]
    public var sensor:CurveSensor
    public init(points:[CurvePoint],sensor:CurveSensor = .hottest) { self.points=points;self.sensor=sensor }
    public func validate() throws {
        guard (2...8).contains(points.count) else { throw ScopeError.message("曲线需要 2 至 8 个控制点") }
        for (index,p) in points.enumerated() {
            guard p.temperature.isFinite,p.percent.isFinite,(30...100).contains(p.temperature),(0...100).contains(p.percent) else { throw ScopeError.message("曲线温度范围为 30–100°C，转速范围为 0–100%") }
            if index>0 {
                guard p.temperature-points[index-1].temperature>=2-1e-9,p.percent>=points[index-1].percent else { throw ScopeError.message("温度控制点至少间隔 2°C，转速必须随温度升高而不降低") }
            }
        }
        guard let last=points.last,last.temperature<=90 else { throw ScopeError.message("最后一个控制点的温度不能超过 90°C") }
    }
    /// Drag continuously within neighboring temperatures. The last point sets the
    /// curve ceiling; lowering it caps earlier points without reversing the curve.
    /// CurveLease still overrides the curve with rated maximum RPM when hot.
    public mutating func movePoint(_ index:Int,temperature:Double,percent:Double) {
        guard points.indices.contains(index),temperature.isFinite,percent.isFinite else{return}
        let last=index==points.count-1
        let lowT=index>0 ? points[index-1].temperature+2:30
        let highT=last ? 90:points[index+1].temperature-2
        let lowP=index>0 && !last ? points[index-1].percent:0
        let highP=last ? 100:points[index+1].percent
        let target=min(highP,max(lowP,percent))
        points[index]=CurvePoint(min(highT,max(lowT,temperature)),target)
        if last {
            for prior in points.indices where prior<index {
                points[prior].percent=min(points[prior].percent,target)
            }
        }
    }
    public func percent(at temperature:Double)->Double {
        guard let first=points.first,let last=points.last else { return 100 }
        if !temperature.isFinite { return 100 }
        if temperature<=first.temperature { return first.percent }
        if temperature>=last.temperature { return last.percent }
        for index in 1..<points.count {
            let a=points[index-1],b=points[index]
            if temperature<=b.temperature {
                let fraction=(temperature-a.temperature)/(b.temperature-a.temperature)
                return a.percent+(b.percent-a.percent)*fraction
            }
        }
        return 100
    }
    /// Fixed relative RPM below 80°C; ramp to maximum by 90°C. Thermal overrides still apply.
    public static func manual(percent:Double)->FanCurve {
        let safe=percent.isFinite ? min(100,max(0,percent)):100
        return FanCurve(points:[.init(30,safe),.init(80,safe),.init(90,100)])
    }
    public static let balanced=FanCurve(points:[.init(40,10),.init(55,25),.init(70,55),.init(80,80),.init(90,100)])
    public static let performance=FanCurve(points:[.init(40,30),.init(55,50),.init(65,75),.init(75,95),.init(85,100)])
    public static let quiet=FanCurve(points:[.init(40,0),.init(55,8),.init(70,25),.init(80,60),.init(90,100)])
}
public enum ThermalProfile:String,CaseIterable,Identifiable {
    case automatic="系统自动",eco="节能",performance="性能",balanced="均衡",quiet="静音",custom="自定义"
    public var id:String { rawValue }
    public var command:String {
        switch self {case .eco:return "eco";case .automatic:return "automatic";case .performance:return "performance";case .balanced:return "balanced";case .quiet:return "quiet";case .custom:return "custom"}
    }
    public var disablesTurbo:Bool { self == .quiet || self == .eco }
    public static var energyModes:[ThermalProfile] { [.eco,.performance,.quiet] }
    public var curve:FanCurve {
        switch self {case .performance:return .performance;case .quiet:return .quiet;default:return .balanced}
    }
    public var explanation:String {
        switch self {
        case .eco:return "限制性能峰值 · 均衡散热"
        case .automatic:return "系统控制风扇 · 保留睿频设置"
        case .performance:return "开启睿频 · 积极散热"
        case .balanced:return "开启睿频 · 平衡温度与噪声"
        case .quiet:return "关闭睿频 · 温和散热"
        case .custom:return "按你的曲线运行 · 保留睿频设置"
        }
    }
}
public enum CurvePolicy {
    /// Observation only: never take control away from macOS in response to a label.
    /// All fan ranges/readings must be known before describing cooling as low.
    public static func highTemperatureWithLowFanSpeed(_ sample:Snapshot)->Bool {
        guard requiresMaximum(sample),!sample.fans.isEmpty else{return false}
        return sample.fans.allSatisfy {fan in
            guard let rpm=fan.rpm,let low=fan.minimum,let high=fan.maximum,
                  rpm.isFinite,low.isFinite,high.isFinite,rpm>=0,low>=0,high>low else{return false}
            return rpm<=low+(high-low)*0.1
        }
    }
    public static func percent(rpm:Double,minimum:Double,maximum:Double)->Double {
        guard rpm.isFinite,minimum.isFinite,maximum.isFinite,maximum>minimum else{return 0}
        return min(100,max(0,(rpm-minimum)/(maximum-minimum)*100))
    }
    public static func requiresMaximum(_ sample:Snapshot)->Bool {
        FanControlInput(sample).requiresMaximum
    }
    public static func rpm(percent:Double,minimum:Double,maximum:Double)->Double {
        minimum+(maximum-minimum)*min(100,max(0,percent))/100
    }
    public static func smooth(desired:Double,previous:Double?,elapsed:Double=2,previousDemand:Double?=nil)->Double {
        guard let previous,desired<previous else {return desired}
        // Keep a single cool reading from causing a large drop. Once two
        // readings agree on a drop, halve the confirmed gap each second.
        let seconds=min(2,max(0,elapsed))
        let confirmedGap=max(0,previous-max(desired,previousDemand ?? previous))
        let drop=max(2*seconds,confirmedGap*(1-pow(0.5,seconds)))
        return max(desired,previous-min(20*seconds,drop))
    }
}
public struct FanControlProgress {
    public let deadline:Double
    public let input:FanControlInput
    public let targets:[FanTarget]
    public let protectionActive:Bool
}
public enum CurveLease {
    struct Plan {
        let curve:FanCurve
        let deadline:Double
        init(curve:FanCurve,duration:Double,continuous:Bool,now:Double) throws {
            try curve.validate()
            guard duration.isFinite,duration>0,duration<=86400 else {throw ScopeError.message("无效控制时长")}
            self.curve=curve
            deadline=continuous ? .infinity:now+duration
        }
    }

    public static func run(hardware:CoolingHardware,curve:FanCurve,duration:Double=1800,continuous:Bool=false,
                           sample:()->Snapshot,now:()->Double,isCancelled:()->Bool,wait:()->Void,onUpdate:(FanControlProgress)->Void = {_ in},onApplied:()->Void = {}) throws {
        let plan=try Plan(curve:curve,duration:duration,continuous:continuous,now:now())
        try run(hardware:hardware,plan:plan,sample:sample,now:now,isCancelled:isCancelled,
                waitUntil:{_ in wait();return nil},onUpdate:{progress,applied in
                    onUpdate(progress)
                    if applied {onApplied()}
                })
    }

    static func run(hardware:CoolingHardware,plan initial:Plan,sample:()->Snapshot,now:()->Double,
                    isCancelled:()->Bool,waitUntil:(Double)->Plan?,onUpdate:(FanControlProgress,Bool)->Void) throws {
        if isCancelled() { return }
        let fans=hardware.fans()
        guard !fans.isEmpty,fans.allSatisfy({$0.controllable && $0.manual==false && $0.minimum != nil && $0.maximum != nil}) else {
            throw ScopeError.message("请先恢复系统自动风扇并退出其他控制程序")
        }
        for fan in fans {
            guard let low=fan.minimum,let high=fan.maximum,low.isFinite,high.isFinite,low>0,high>=low,high<=12000 else { throw ScopeError.message("无法验证风扇额定范围") }
        }
        for fan in fans { try CoolingLease.validateInheritedTarget(hardware,fan:fan) }
        var plan=initial
        var active=false,applying=true,previous:Double?,previousDemand:Double?
        var acquired:[Int]=[]
        func allowed()->Bool {now()<plan.deadline && !isCancelled()}
        var sampledAt=now()
        var lastTargets:[Int:Double]=[:]
        do {
            control: while allowed() {
                let curve=plan.curve
                let input=FanControlInput(sample())
                guard input.cpu != nil,let temperature=input.temperature(curve.sensor),temperature.isFinite else {
                    throw ScopeError.message("控制温度传感器不可用，已停止曲线并恢复系统自动")
                }
                if active {
                    let current=hardware.fans()
                    for fan in fans {
                        guard current.count==fans.count,let observed=current.first(where:{$0.id==fan.id}),
                              observed.manual==true,observed.minimum==fan.minimum,observed.maximum==fan.maximum,
                              let target=hardware.target(fan.id),let expected=lastTargets[fan.id],abs(target-expected)<3 else {
                            throw ScopeError.message("风扇控制被改变或无法读取，已停止曲线")
                        }
                    }
                }
                let protection=input.requiresMaximum
                let wanted=protection ? 100:curve.percent(at:temperature)
                let time=now()
                let percent=CurvePolicy.smooth(desired:wanted,previous:previous,elapsed:time-sampledAt,previousDemand:previousDemand)
                let settled=percent==wanted && wanted==previousDemand
                sampledAt=time
                for fan in fans {
                    if !active {
                        guard allowed() else {break control}
                        // A failed readback can still mean the mode write committed.
                        try hardware.acquireManual(fan.id,allowed:allowed) {acquired.append(fan.id)}
                    }
                    let rpm=CurvePolicy.rpm(percent:percent,minimum:fan.minimum!,maximum:fan.maximum!)
                    // Keep the noise deadband for regular samples only. A deliberate
                    // edit or thermal override must reach its exact target.
                    let delta=abs((lastTargets[fan.id] ?? 0)-rpm)
                    if !active || delta>=30 || ((applying || protection) && delta>0) || (settled && delta>=1) {
                        guard allowed() else {break control}
                        try hardware.setTarget(fan.id,rpm:rpm,allowed:allowed);lastTargets[fan.id]=rpm
                    }
                }
                active=true
                guard allowed() else {break}
                onUpdate(FanControlProgress(deadline:plan.deadline,input:input,targets:fanTargets(lastTargets),protectionActive:protection),applying)
                previous=percent;previousDemand=wanted
                applying=false
                if let next=waitUntil(min(plan.deadline,now()+1)) {
                    guard now()<plan.deadline else {break}
                    // A new curve starts at its own setpoint. Timer-only updates
                    // keep the existing gradual cooldown.
                    if next.curve != curve {previous=nil;previousDemand=nil}
                    plan=next
                    applying=true
                }
            }
        } catch {
            try CoolingLease.restoreAuto(hardware,ids:acquired,after:error)
            throw error
        }
        try CoolingLease.restoreAuto(hardware,ids:acquired)
    }
    private static func fanTargets(_ targets:[Int:Double])->[FanTarget] {
        targets.keys.sorted().map{FanTarget(id:$0,rpm:targets[$0]!)}
    }
}
