import Foundation
import IOKit
import IOKit.ps
import Darwin

public struct SystemTelemetry:Identifiable,Codable {
    public let date:Date
    public var id:Date { date }
    public let batteryPercent:Double?
    public let batteryWatts:Double?
    public let batteryWattHours:Double?
    public let charging:Bool?
    public let cycles:Int?
    public let memoryUsed:Double?
    public let memoryTotal:Double
    public let compressedMemory:Double?
    public let swapUsed:Double?
    public var memoryPercent:Double? { memoryUsed.map { $0 / memoryTotal * 100 } }
    public static func watts(millivolts:Double?,milliamps:Double?)->Double? {
        guard let v=millivolts,let a=milliamps,v.isFinite,a.isFinite,(1000...30000).contains(v),abs(a)<30000 else { return nil }
        return v*a/1_000_000
    }
    public static func read()->SystemTelemetry {
        var percent:Double?,watts:Double?,wattHours:Double?,charging:Bool?,cycles:Int?
        if let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),let sources=IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let d=IOPSGetPowerSourceDescription(info,source)?.takeUnretainedValue() as? [String:Any],d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
                if let c=d[kIOPSCurrentCapacityKey] as? Double,let m=d[kIOPSMaxCapacityKey] as? Double,m>0 { percent=min(100,max(0,c/m*100)) }
                charging=d[kIOPSIsChargingKey] as? Bool
            }
        }
        let battery=IOServiceGetMatchingService(kIOMasterPortDefault,IOServiceMatching("AppleSmartBattery"))
        if battery != 0 {
            defer { IOObjectRelease(battery) }
            func number(_ key:String)->Double? {
                guard let value=IORegistryEntryCreateCFProperty(battery,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue(),
                      CFGetTypeID(value)==CFNumberGetTypeID() else { return nil }
                // Some battery firmware (and community macOS ports such as the
                // Sm8750 series) publishes signed 64-bit values as big unsigned
                // wrap-arounds (e.g. -3122 mA shows up as 18446744073709548494).
                // Reading via CFNumber SInt64 first recovers the true signed value.
                let cf=value as! CFNumber
                var int:Int64=0
                if CFNumberGetValue(cf,.sInt64Type,&int) { return Double(int) }
                var d:Double=0
                if CFNumberGetValue(cf,.float64Type,&d) { return d }
                return nil
            }
            let voltage=number("Voltage")
            watts=Self.watts(millivolts:voltage,milliamps:number("Amperage"))
            wattHours=BatteryRuntimeEstimator.wattHours(milliampHours:number("AppleRawCurrentCapacity"),
                                                       volts:voltage.map{$0/1000})
            cycles=number("CycleCount").flatMap { $0>=0 && $0<100000 ? Int($0):nil }
        }
        var vm=vm_statistics64_data_t()
        var count=mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size/MemoryLayout<integer_t>.size)
        let host=mach_host_self()
        defer {mach_port_deallocate(mach_task_self_,host)}
        let result=withUnsafeMutablePointer(to:&vm) { pointer in
            pointer.withMemoryRebound(to:integer_t.self,capacity:Int(count)) { host_statistics64(host,HOST_VM_INFO64,$0,&count) }
        }
        let total=Double(ProcessInfo.processInfo.physicalMemory)
        let used:Double?=result==KERN_SUCCESS ? min(total,Double(UInt64(vm.active_count)+UInt64(vm.wire_count)+UInt64(vm.compressor_page_count))*Double(vm_kernel_page_size)):nil
        let compressed=result==KERN_SUCCESS ? Double(vm.compressor_page_count)*Double(vm_kernel_page_size):nil
        var swap=xsw_usage()
        var size=MemoryLayout.size(ofValue:swap)
        let swapUsed=sysctlbyname("vm.swapusage",&swap,&size,nil,0)==0 ? Double(swap.xsu_used):nil
        return SystemTelemetry(date:Date(),batteryPercent:percent,batteryWatts:watts,batteryWattHours:wattHours,charging:charging,cycles:cycles,memoryUsed:used,memoryTotal:total,compressedMemory:compressed,swapUsed:swapUsed)
    }
}
