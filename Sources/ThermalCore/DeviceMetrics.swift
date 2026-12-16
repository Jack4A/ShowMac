import Foundation
import Darwin
import IOKit
import IOKit.ps
import SystemConfiguration

public struct CoreTicks {
    public let active:UInt64
    public let idle:UInt64
    public init(active:UInt64,idle:UInt64){self.active=active;self.idle=idle}
    public func utilization(since old:CoreTicks)->Double? {
        guard active>=old.active,idle>=old.idle else{return nil}
        let working=Double(active-old.active),sum=working+Double(idle-old.idle)
        return sum>0 ? 100*working/sum:nil
    }
}

public struct DeviceMetrics {
    public var machine="",chip="",system="",coreTypes=""
    public var date=Date()
    public var cores=[Double?]()
    public var load=[Double]()
    public var gpu:Double?,read:Double?,write:Double?,swapIn:Double?,swapOut:Double?
    public var health:Double?,adapter:Double?,minutes:Int?
    public var accessories=[String:Int]()
    public var network=LocalConnection()
    public var smart:String?
    public init(){}
}

public struct LocalConnection {
    public var name="",interface="",router="",serviceID=""
    public var addresses=[String](),dns=[String](),manual=[String]()
    public var proxy=false,tunnel=false
    public init(){}
    public static func read()->Self {
        var result=Self()
        guard let store=SCDynamicStoreCreate(nil,"ShowMac" as CFString,nil,nil) else{return result}
        func values(_ key:String)->[String:Any] {SCDynamicStoreCopyValue(store,key as CFString) as? [String:Any] ?? [:]}
        let global=values("State:/Network/Global/IPv4"),global6=values("State:/Network/Global/IPv6")
        let iface=(global["PrimaryInterface"] as? String) ?? (global6["PrimaryInterface"] as? String) ?? ""
        let id=(global["PrimaryService"] as? String) ?? (global6["PrimaryService"] as? String) ?? ""
        result.interface=iface;result.serviceID=id
        result.router=global["Router"] as? String ?? ""
        result.name=values("Setup:/Network/Service/"+id)["UserDefinedName"] as? String ?? ""
        result.tunnel=iface.hasPrefix("utun") || iface.hasPrefix("ppp") || iface.hasPrefix("ipsec")
        for suffix in ["IPv4","IPv6"] {
            if let list=values("State:/Network/Interface/"+iface+"/"+suffix)["Addresses"] as? [String] {
                result.addresses+=list.filter{!$0.hasPrefix("fe80:")}
            }
        }
        result.dns=values("State:/Network/Global/DNS")["ServerAddresses"] as? [String] ?? []
        result.manual=values("Setup:/Network/Service/"+id+"/DNS")["ServerAddresses"] as? [String] ?? []
        let proxies=values("State:/Network/Global/Proxies")
        result.proxy=["HTTPEnable","HTTPSEnable","SOCKSEnable","ProxyAutoConfigEnable","ProxyAutoDiscoveryEnable"].contains{(proxies[$0] as? NSNumber)?.boolValue==true}
        return result
    }
}

public final class DeviceSampler {
    private var ticks=[CoreTicks]()
    private var previous=[UInt64:(UInt64,UInt64)]()
    private var lastSwap:(UInt64,UInt64)?
    private var lastTime:Double?
    private var latest=DeviceMetrics()
    private var lastDetail:Double?
    public init(){}
    private func text(_ key:String)->String {
        var size=0
        guard sysctlbyname(key,nil,&size,nil,0)==0,size>0,size<=4096 else{return ""}
        var data=[CChar](repeating:0,count:size+1)
        return sysctlbyname(key,&data,&size,nil,0)==0 ? String(cString:data):""
    }
    private func count(_ key:String)->Int {
        var n:Int32=0,length=MemoryLayout<Int32>.size
        return sysctlbyname(key,&n,&length,nil,0)==0 ? Int(n):0
    }
    private func properties(_ name:String,keys:[String],visit:(UInt64,[String:Any])->Void) {
        var iterator:io_iterator_t=0
        guard IOServiceGetMatchingServices(kIOMasterPortDefault,IOServiceMatching(name),&iterator)==KERN_SUCCESS else{return}
        defer {IOObjectRelease(iterator)}
        while true {
            let item=IOIteratorNext(iterator)
            guard item != 0 else{break}
            defer {IOObjectRelease(item)}
            var id:UInt64=0
            guard IORegistryEntryGetRegistryEntryID(item,&id)==KERN_SUCCESS else{continue}
            var properties=[String:Any]()
            for key in keys {
                if let value=IORegistryEntryCreateCFProperty(item,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() {properties[key]=value}
            }
            visit(id,properties)
        }
    }
    private func detail(_ data:inout DeviceMetrics) {
        data.machine=text("hw.model");data.chip=text("machdep.cpu.brand_string")
        let os=ProcessInfo.processInfo.operatingSystemVersion
        data.system="macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        let p=count("hw.perflevel0.physicalcpu"),e=count("hw.perflevel1.physicalcpu")
        if p>0,e>0 {data.coreTypes="\(p)P + \(e)E"}
        data.network=LocalConnection.read()
        data.accessories=[:];data.health=nil;data.adapter=nil;data.minutes=nil;data.smart=nil
        properties("AppleSmartBattery",keys:["DesignCapacity","AppleRawMaxCapacity","MaxCapacity","AdapterDetails","TimeRemaining","BatteryData"]){_,values in
            let maxNow=(values["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue ?? (values["MaxCapacity"] as? NSNumber)?.doubleValue
            if let design=(values["DesignCapacity"] as? NSNumber)?.doubleValue,let maxNow,design>0,maxNow>100,maxNow<design*1.5 {
                data.health=min(100,maxNow/design*100)
            }
            if let adapter=values["AdapterDetails"] as? [String:Any],let watts=(adapter["Watts"] as? NSNumber)?.doubleValue,watts>0 {data.adapter=watts}
            if let minutes=values["TimeRemaining"] as? Int,minutes>0,minutes<65535 {data.minutes=minutes}
        }
        for service in ["AppleDeviceManagementHIDEventService","IOBluetoothHIDDriver","AppleHSBluetoothDevice","IOHIDEventService"] {
            properties(service,keys:["Product","BatteryPercent","Transport"]){_,values in
                guard let product=values["Product"] as? String,let percent=values["BatteryPercent"] as? Int,(0...100).contains(percent) else{return}
                data.accessories[product]=percent
            }
        }
        for service in ["IONVMeBlockStorageDevice","IOAHCIBlockStorageDevice"] {
            properties(service,keys:["SMART Status"]){_,values in
                if let status=values["SMART Status"] as? String,!status.isEmpty {data.smart=status}
            }
        }
    }
    public func sample()->DeviceMetrics {
        let time=ProcessInfo.processInfo.systemUptime
        let duration=time-(lastTime ?? time)
        let valid=duration>0 && duration<=10
        var result=latest
        result.date=Date()
        if lastDetail.map({time-$0>=12}) ?? true {detail(&result);lastDetail=time}
        let host=mach_host_self()
        defer {mach_port_deallocate(mach_task_self_,host)}
        var cores:natural_t=0,info:processor_info_array_t?,size:mach_msg_type_number_t=0
        var current=[CoreTicks]()
        if host_processor_info(host,PROCESSOR_CPU_LOAD_INFO,&cores,&info,&size)==KERN_SUCCESS,let info {
            defer {vm_deallocate(mach_task_self_,vm_address_t(UInt(bitPattern:info)),vm_size_t(size)*vm_size_t(MemoryLayout<integer_t>.size))}
            if Int(size)>=Int(cores)*Int(CPU_STATE_MAX) {
                for i in 0..<Int(cores) {
                    func value(_ state:Int32)->UInt64 {UInt64(UInt32(bitPattern:info[i*Int(CPU_STATE_MAX)+Int(state)]))}
                    current.append(CoreTicks(active:value(CPU_STATE_USER)+value(CPU_STATE_SYSTEM)+value(CPU_STATE_NICE),idle:value(CPU_STATE_IDLE)))
                }
            }
        }
        result.cores=valid && current.count==ticks.count ? zip(current,ticks).map{$0.utilization(since:$1)}:[]
        ticks=current
        result.load=Array(repeating:0.0,count:3)
        if getloadavg(&result.load,3) != 3 {result.load=[]}
        result.gpu=nil
        properties("IOAccelerator",keys:["PerformanceStatistics"]){_,values in
            guard let stats=values["PerformanceStatistics"] as? [String:Any] else{return}
            for key in ["Device Utilization %","GPU Activity(%)","Renderer Utilization %"] {
                if let n=(stats[key] as? NSNumber)?.doubleValue,(0...100).contains(n) {result.gpu=max(result.gpu ?? 0,n);break}
            }
        }
        var devices=[UInt64:(UInt64,UInt64)](),read=0.0,write=0.0,recorded=false
        properties("IOBlockStorageDriver",keys:["Statistics"]){id,values in
            guard let stats=values["Statistics"] as? [String:Any],
                  let r=(stats["Bytes (Read)"] as? NSNumber)?.uint64Value,let w=(stats["Bytes (Write)"] as? NSNumber)?.uint64Value else{return}
            devices[id]=(r,w)
            if valid,let old=previous[id],r>=old.0,w>=old.1 {read+=Double(r-old.0);write+=Double(w-old.1);recorded=true}
        }
        result.read=recorded ? read/duration:nil;result.write=recorded ? write/duration:nil;previous=devices
        var vm=vm_statistics64_data_t()
        var count=mach_msg_type_number_t(MemoryLayout.size(ofValue:vm)/MemoryLayout<integer_t>.size)
        let status=withUnsafeMutablePointer(to:&vm){ptr in ptr.withMemoryRebound(to:integer_t.self,capacity:Int(count)){host_statistics64(host,HOST_VM_INFO64,$0,&count)}}
        result.swapIn=nil;result.swapOut=nil
        if status==KERN_SUCCESS {
            if valid,let old=lastSwap,vm.swapins>=old.0,vm.swapouts>=old.1 {
                result.swapIn=Double(vm.swapins-old.0)*Double(vm_kernel_page_size)/duration
                result.swapOut=Double(vm.swapouts-old.1)*Double(vm_kernel_page_size)/duration
            }
            lastSwap=(vm.swapins,vm.swapouts)
        } else {lastSwap=nil}
        lastTime=time;latest=result
        return result
    }
}
