import Foundation
import CSMC

public final class SMC {
    private var connection: UInt32=0
    private lazy var armFans=AppleSiliconFanControl(read:{[unowned self] in self.number($0)},guardedWrite:{[unowned self] in try self.write($0,number:$1,beforeWrite:$2)},wait:{Thread.sleep(forTimeInterval:0.1)})
    public init() { connection=ts_smc_open() }
    deinit { ts_smc_close(connection) }
    public var available: Bool { connection != 0 }
    public func reopen() { ts_smc_close(connection); connection=ts_smc_open() }
    public func temperatureKeys()->[String] {
        sensorKeys().filter{$0.kind == .temperature}.map(\.key)
    }
    public func sensorKeys(including include:(String)->Bool = {_ in true})->[(key:String,kind:HardwareSensorKind)] {
        guard let count=number("#KEY"),count>0,count<=10000 else { return [] }
        var result:[(key:String,kind:HardwareSensorKind)]=[]
        for index in 0..<Int(count) {
            var bytes=[CChar](repeating:0,count:5)
            guard ts_smc_key_at_index(connection,UInt32(index),&bytes)==0,[84,80,86,73].contains(bytes[0]) else { continue }
            let key=String(cString:bytes)
            guard include(key),var value=try? raw(key),let kind=HardwareSensorKind.smcKind(key:key,type:value.type,size:value.size),
                  kind.valid(ts_decode(&value)) != nil else {continue}
            result.append((key,kind))
        }
        return result.sorted{$0.key<$1.key}
    }
    public func raw(_ key: String) throws -> TSValue {
        var value=TSValue()
        let code=key.withCString { ts_smc_read(connection,$0,&value) }
        guard code==0 else { throw ScopeError.message("SMC \(key) 读取失败（\(code)）") }
        return value
    }
    public func number(_ key: String) -> Double? {
        guard var value=try? raw(key) else { return nil }
        let number=ts_decode(&value)
        return number.isFinite ? number : nil
    }
    fileprivate struct Format {let size:UInt32,type:UInt32}
    fileprivate func sensorNumber(_ key:String,formats:inout [String:Format])->Double? {
        var value=TSValue()
        if let format=formats[key],
           key.withCString({ts_smc_read_sensor(connection,$0,format.size,format.type,&value)})==0 {
            let number=ts_decode(&value)
            return number.isFinite ? number:nil
        }
        // Refresh the format on a read failure. Never substitute an old reading.
        guard let current=try? raw(key) else{formats[key]=nil;return nil}
        value=current
        formats[key]=Format(size:value.size,type:value.type)
        let number=ts_decode(&value)
        return number.isFinite ? number:nil
    }
    public func write(_ key: String, number: Double) throws {
        try write(key,number:number,beforeWrite:{})
    }
    func write(_ key: String, number: Double, beforeWrite:()throws->Void) throws {
        var value=try raw(key)
        guard ts_encode(number,&value)==0 else { throw ScopeError.message("SMC \(key) 不支持写入这个数值") }
        try beforeWrite()
        let result=key.withCString { ts_smc_write(connection,$0,&value) }
        guard result==0 else { throw ScopeError.message("SMC \(key) 写入失败（\(result)）；此机型可能不支持控制") }
        var actual:Double?
        let verified=SMCVerification.waitFor(number,now:{ProcessInfo.processInfo.systemUptime},read:{
            actual=self.number(key);return actual
        },wait:{Thread.sleep(forTimeInterval:0.05)})
        guard verified else {
            let observed=actual.map { String(format:"%.2f",$0) } ?? "无法读取"
            throw ScopeError.message("SMC \(key) 回读不一致，操作未确认（目标 \(String(format:"%.2f",number))，读回 \(observed)；已等待最多 2 秒）")
        }
    }

    public func fans() -> [FanReading] {
        guard let count=number("FNum"), count>=0, count<=10 else { return [] }
        let globalMode=number("FS! ")
        #if arch(arm64)
        let handoff=number("Ftst")
        #else
        let handoff:Double?=nil
        #endif
        return (0..<Int(count)).map { id in
            #if arch(arm64)
            let localMode=armFans.modeKey(id).flatMap {number($0)}
            #else
            let localMode=number("F\(id)Md")
            #endif
            let manual: Bool?=SMCVerification.manualState(local:localMode,flags:globalMode,id:id,handoff:handoff)
            let maxRPM=number("F\(id)Mx")
            return FanReading(id:id,rpm:number("F\(id)Ac"),minimum:number("F\(id)Mn"),maximum:maxRPM,manual:manual,
                controllable:manual != nil && number("F\(id)Tg") != nil && maxRPM.map { $0>0 && $0<=12000 } == true)
        }
    }
    public func acquireManual(_ id:Int,allowed:()->Bool,willWrite:()->Void) throws {
        try setManual(id,true,allowed:allowed,willWrite:willWrite)
    }
    public func setManual(_ id: Int, _ manual: Bool) throws {
        try setManual(id,manual,allowed:{true},willWrite:{})
    }
    private func setManual(_ id:Int,_ manual:Bool,allowed:()->Bool,willWrite:()->Void) throws {
        guard (0..<10).contains(id) else {throw ScopeError.message("无效风扇编号")}
        #if arch(arm64)
        try armFans.setManual(id,manual,allowed:allowed,willWrite:willWrite)
        #else
        func beforeWrite() throws {
            guard allowed() else {throw ScopeError.message("散热会话已取消或超时")}
            willWrite()
        }
        if number("F\(id)Md") != nil { try write("F\(id)Md",number:manual ? 1:0,beforeWrite:beforeWrite) }
        else if let flags=number("FS! ") {
            let mask=1<<id
            let changed=manual ? Int(flags)|mask : Int(flags)&(~mask)
            try write("FS! ",number:Double(changed),beforeWrite:beforeWrite)
        } else { throw ScopeError.message("风扇 \(id+1) 没有可识别的模式接口") }
        #endif
    }
}

private let temperatureCandidates=[("TC0F","CPU die"),("TC0D","CPU diode"),("TC0P","CPU proximity"),("TC0E","CPU PECI"),("TC0H","CPU heatsink"),("TG0D","GPU diode"),("TG0P","GPU proximity")]
    + (0..<10).map { ("TC\($0)C","CPU core sensor \($0)") }

/// Used on the fan worker only. Cache probe identities, never temperatures.
/// Keep every source used by CurvePolicy, even for a single-sensor curve.
public final class FanTemperatureSampler {
    private let smc:SMC
    private var keys=Set<String>()
    private var discoverAt=0.0

    public init(smc:SMC) {self.smc=smc}

    public func sample()->Snapshot {
        let now=ts_continuous_seconds()
        if now>=discoverAt {
            let probes=smc.sensorKeys {key in
                guard key.first=="T" else {return false}
                switch SensorCategory.category(for:key) {
                case .cpu,.gpu,.storage:return true
                default:return false
                }
            }
            keys.formUnion(probes.map(\.key))
            for (key,_) in temperatureCandidates where !keys.contains(key) && HardwareSensorKind.temperature.valid(smc.number(key)) != nil {
                keys.insert(key)
            }
            discoverAt=now+120
        }
        let sensors=keys.compactMap {key -> SensorReading? in
            guard let value=HardwareSensorKind.temperature.valid(smc.number(key)) else {return nil}
            return SensorReading(key:key,label:key,celsius:value)
        }
        let process=ProcessInfo.processInfo
        let reading=Snapshot(date:Date(),cpuUsage:nil,sensors:sensors,fans:[],speedLimit:nil,schedulerLimit:nil,
                             availableCPUs:nil,totalCPUs:process.processorCount,thermalState:process.thermalState.rawValue,
                             thermalWarning:nil,turbo:.unknown,acPower:nil,lowPower:false,smcAvailable:smc.available)
        if reading.cpuTemperature==nil {discoverAt=0}
        return reading
    }
}

/// Used only on the sampler queue. No subprocesses or polling of `top`.
public enum SystemCapabilities {
    public static var lowPowerMode:Bool {
        if #available(macOS 12,*) {return true}
        return false
    }
}
public final class HardwareSampler: @unchecked Sendable {
    private static var lowPowerModeEnabled:Bool {
        if #available(macOS 12,*) {return ProcessInfo.processInfo.isLowPowerModeEnabled}
        return false // Low Power Mode was introduced in macOS 12.
    }
    private let lock=NSLock()
    private let smc=SMC()
    private var previous: CPUCounters?
    private var knownSensors: [(key:String,label:String,kind:HardwareSensorKind)]=[]
    private let reuseSensorMetadata:Bool
    private var formats:[String:SMC.Format]=[:]
    private var needsDiscovery=true
    private var platformSampler=PlatformSampler()
    private var ticks=0
    private var turbo: TurboState = .unknown
    public init(reuseSensorMetadata:Bool=false) {self.reuseSensorMetadata=reuseSensorMetadata}
    public func reset() { lock.lock();defer { lock.unlock() };previous=nil; platformSampler=PlatformSampler(); smc.reopen();knownSensors=[];formats=[:];needsDiscovery=true }
    public func readFans()->[FanReading] {
        lock.lock();defer {lock.unlock()}
        return smc.fans()
    }
    public func sample() -> Snapshot {
        lock.lock();defer { lock.unlock() }
        var counters=TSTicks()
        var usage: Double?
        if ts_cpu_ticks(&counters)==0 {
            let now=CPUCounters(user:UInt32(truncatingIfNeeded:counters.user),system:UInt32(truncatingIfNeeded:counters.system),idle:UInt32(truncatingIfNeeded:counters.idle),nice:UInt32(truncatingIfNeeded:counters.nice))
            if let old=previous { usage=now.usage(since:old) }
            previous=now
        }
        if needsDiscovery || ticks % 60 == 0 {
            formats.removeAll(keepingCapacity:true)
            let candidates=temperatureCandidates
            let names=Dictionary(uniqueKeysWithValues:candidates)
            var discovered=smc.sensorKeys().map {item in
                (key:item.key,label:names[item.key] ?? (item.kind == .temperature ? SensorCategory.category(for:item.key).rawValue+" · "+item.key:item.key),kind:item.kind)
            }
            let keys=Set(discovered.map(\.key))
            discovered += candidates.filter{!keys.contains($0.0) && HardwareSensorKind.temperature.valid(smc.number($0.0)) != nil}.map{(key:$0.0,label:$0.1,kind:.temperature)}
            // Retain discovered metadata through a temporary read failure.
            let found=Set(discovered.map(\.key))
            knownSensors=discovered+knownSensors.filter{!found.contains($0.key)}
            needsDiscovery=false
        }
        let hardwareReadings=knownSensors.map {sensor in
            let value=reuseSensorMetadata ? smc.sensorNumber(sensor.key,formats:&formats):smc.number(sensor.key)
            return HardwareSensorReading(key:sensor.key,label:sensor.label,kind:sensor.kind,value:value)
        }
        var sensors=hardwareReadings.compactMap {reading -> SensorReading? in
            guard reading.kind == .temperature,let value=reading.value else{return nil}
            return SensorReading(key:reading.key,label:reading.label,celsius:value)
        }
        var additional=hardwareReadings.filter{$0.kind != .temperature || $0.value == nil}
        // When AppleSMC is unreachable (e.g. privilege-restricted stub on community
        // Snapdragon macOS ports) or exposes no temperature keys, fall back to the
        // matching IORegistry thermal driver. Cheap no-op on real Apple Silicon.
        var fallback: IORegistryThermalBackend.Reading?
        if sensors.isEmpty, let probe = IORegistrySensors.read() {
            sensors = probe.sensors
            fallback = probe
        }
        if ticks % 5 == 0 {
            #if arch(x86_64)
            let state=ts_turbo_driver_state()
            turbo = state==1 ? .disabledDriverLoaded : (state==0 ? .driverNotLoaded : .unknown)
            #else
            turbo = .unsupported
            #endif
        }
        ticks+=1
        AppleSmartBatteryPower.fillMissingRails(&additional)
        // Clock frequencies: AppleSMC does not expose CPU/GPU clocks on this
        // platform either, but the Sm8750 / Adreno IOService drivers do. The
        // helper returns an empty array on hardware it does not recognize, so
        // this is a free no-op on real Apple Silicon Macs.
        additional += IORegistrySensors.readFrequency()
        // Ambient light sensor (lux) published by Sm8750Sensors. Same as above,
        // empty array on unsupported hardware.
        additional += IORegistrySensors.readIlluminance()
        additional += platformSampler.sample()
        let p=ts_power_status(), ac=ts_ac_power()
        func percent(_ x:Int32)->Int? { (0...100).contains(x) ? Int(x):nil }
        // IOPM root domain usually supplies these. Use the IORegistry thermal
        // backend as a source only when the standard API is silent so we do
        // not second-guess macOS power telemetry on real Macs.
        let speedLimit = percent(p.speed) ?? fallback?.speedLimit
        let thermalWarning = p.warning >= 0 ? Int(p.warning) : fallback?.thermalWarning
        return Snapshot(date:Date(),cpuUsage:usage,sensors:sensors,fans:smc.fans(),speedLimit:speedLimit,schedulerLimit:percent(p.scheduler),availableCPUs:p.available>=0 ? Int(p.available):nil,totalCPUs:ProcessInfo.processInfo.processorCount,thermalState:ProcessInfo.processInfo.thermalState.rawValue,thermalWarning:thermalWarning,turbo:turbo,acPower:ac<0 ? nil:ac==1,lowPower:Self.lowPowerModeEnabled,smcAvailable:smc.available,memoryPressure:MemoryPressure(rawValue:Int(ts_memory_pressure())),additionalSensors:additional)
    }
    public func refreshTurbo() { lock.lock();defer { lock.unlock() };ticks=0 }
}
