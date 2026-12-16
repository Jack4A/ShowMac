import AppKit
import ThermalCore
import CoreWLAN

enum DeviceTab:String,CaseIterable {case overview="硬件",storage="磁盘",connection="网络",battery="电源与外设",history="历史趋势"}
struct DeviceDisk:Identifiable {
    var id:String {url.path}
    let url:URL
    let name:String
    let total:Int64
    let available:Int64
    let removable:Bool
    static func read()->[DeviceDisk] {
        let keys:[URLResourceKey]=[.volumeNameKey,.volumeTotalCapacityKey,.volumeAvailableCapacityKey,.volumeIsInternalKey,.volumeIsLocalKey,.volumeIsEjectableKey]
        let volumes=FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:keys,options:.skipHiddenVolumes) ?? []
        var items=[DeviceDisk]()
        for url in volumes where url.path=="/" || url.path.hasPrefix("/Volumes/") {
            guard let v=try? url.resourceValues(forKeys:Set(keys)),v.volumeIsLocal==true,
                  let total=v.volumeTotalCapacity,total>0,let free=v.volumeAvailableCapacity,free>=0,free<=total else{continue}
            items.append(DeviceDisk(url:url,name:v.volumeName ?? url.lastPathComponent,total:Int64(total),available:Int64(free),removable:url.path != "/" && v.volumeIsInternal==false && v.volumeIsEjectable==true))
        }
        return items.sorted{$0.url.path<$1.url.path}
    }
}
@MainActor final class DeviceMonitor:ObservableObject {
    @Published var tab=DeviceTab.overview
    @Published private(set) var sample=DeviceMetrics()
    @Published private(set) var history=[DeviceMetrics]()
    @Published private(set) var disks=[DeviceDisk]()
    @Published private(set) var traffic=[TrafficSample]()
    @Published private(set) var wifi:Int?
    @Published private(set) var latency=[Double?]()
    @Published private(set) var publicInfo:String?
    @Published private(set) var probing=false
    @Published private(set) var querying=false
    @Published private(set) var samplingTraffic=false
    @Published var notice:String?
    @Published var restoring:DNSChange?
    private let queue=DispatchQueue(label:"local.showmac.device",qos:.utility)
    private var timer:DispatchSourceTimer?
    private var timerGeneration=0
    private var active=false,visible=true
    private let preview=CommandLine.arguments.contains("--ui-check")
    private var probeTask:Task<Void,Never>?
    private var publicTask:URLSessionDataTask?
    private var probeID=0
    private var queryID=0
    private(set) var charge=ChargeHistory()
    init() {
        if !preview,let data=UserDefaults.standard.data(forKey:"battery.day"),let saved=try? JSONDecoder().decode(ChargeHistory.self,from:data) {
            charge=saved
        }
    }
    func record(_ telemetry:SystemTelemetry) {
        guard !preview,charge.record(telemetry.batteryPercent,at:telemetry.date) else{return}
        if let data=try? JSONEncoder().encode(charge) {UserDefaults.standard.set(data,forKey:"battery.day")}
    }
    func setVisible(_ value:Bool){visible=value;sync()}
    func setActive(_ value:Bool){active=value;sync()}
    private func sync() {
        guard active && visible && !preview else {
            timer?.cancel();timer=nil;timerGeneration+=1;stopProbing();queryID+=1;publicTask?.cancel();publicTask=nil;querying=false;return
        }
        guard timer==nil else{return}
        let sampler=DeviceSampler(),source=DispatchSource.makeTimerSource(queue:queue),id=timerGeneration
        var iteration=0
        source.schedule(deadline:.now(),repeating:2,leeway:.milliseconds(300))
        source.setEventHandler { [weak self] in
            let reading=sampler.sample()
            let detail=iteration%6==0
            let volumes=detail ? DeviceDisk.read():nil
            let signal=detail && reading.network.interface.hasPrefix("en") ? CWWiFiClient.shared().interface(withName:reading.network.interface)?.rssiValue():nil
            iteration+=1
            DispatchQueue.main.async {
                guard let self,self.timerGeneration==id else{return}
                if let volumes {self.disks=volumes;self.wifi=signal.flatMap{(-120 ... -1).contains($0) ? $0:nil}}
                self.sample=reading
                self.history.removeAll{reading.date.timeIntervalSince($0.date)>120}
                self.history.append(reading)
            }
        }
        timer=source;source.resume()
    }
    func eject(_ disk:DeviceDisk) {
        guard !preview,disk.removable,disks.contains(where:{$0.id==disk.id && $0.removable}) else{return}
        do {try NSWorkspace.shared.unmountAndEjectDevice(at:disk.url);disks.removeAll{$0.id==disk.id}}
        catch {notice=L("推出失败，请先关闭正在使用此磁盘的文件。")}
    }
    func inspectTraffic() {
        guard !preview,!samplingTraffic else{return}
        samplingTraffic=true;notice=nil
        Task.detached(priority:.utility){[weak self] in
            let result=try? ProcessRunner.run("/usr/bin/nettop",["-P","-n","-L","2","-s","1","-d","-x","-J","bytes_in,bytes_out"],timeout:8,maxBytes:2_000_000)
            let rows=result?.status==0 ? result.map{TrafficSample.parse($0.output)}:nil
            await self?.finishTraffic(rows)
        }
    }
    private func finishTraffic(_ rows:[TrafficSample]?) {
        samplingTraffic=false;traffic=Array((rows ?? []).prefix(8))
        if traffic.isEmpty {notice=L(rows==nil ? "未能读取进程流量":"本次采样没有活跃流量")}
    }
    func checkIP() {
        guard !preview,!querying else{return}
        publicInfo=nil;querying=true;notice=nil
        let id=queryID
        var request=URLRequest(url:URL(string:"https://www.cloudflare.com/cdn-cgi/trace")!)
        request.timeoutInterval=8;request.cachePolicy = .reloadIgnoringLocalCacheData
        publicTask=URLSession(configuration:.ephemeral).dataTask(with:request) { [weak self] data,response,_ in
            var fields=[String:String]()
            if let data,data.count<4096,(response as? HTTPURLResponse)?.statusCode==200 {
                for line in String(decoding:data,as:UTF8.self).split(separator:"\n") {
                    let parts=line.split(separator:"=",maxSplits:1)
                    if parts.count==2 {fields[String(parts[0])]=String(parts[1])}
                }
            }
            let ip=fields["ip"].flatMap{DNSChange.isAddress($0) ? $0:nil}
            let region=fields["loc"].flatMap{$0.count==2 ? $0:nil}
            DispatchQueue.main.async {
                guard let self,id==self.queryID else{return}
                self.querying=false
                self.publicInfo=ip.map{$0+(region.map{" · "+$0} ?? "")}
                if ip==nil {self.notice=L("未能获取公网地址")}
            }
        }
        publicTask?.resume()
    }
    func resetProbe(){stopProbing();latency=[]}
    func stopProbing() {probeID+=1;probeTask?.cancel();probeTask=nil;probing=false}
    func probe(_ host:String) {
        guard !preview,!probing,DNSChange.isAddress(host),!host.contains(":") else{return}
        latency=[];probing=true;let id=probeID
        probeTask=Task.detached(priority:.utility){[weak self] in
            for _ in 0..<60 {
                if Task.isCancelled {return}
                let result=try? ProcessRunner.run("/sbin/ping",["-n","-c","1","-W","1000",host],timeout:2,cancel:{Task.isCancelled})
                var ms:Double?
                if let result,result.status==0,let range=result.output.range(of:"time=") {
                    ms=Double(result.output[range.upperBound...].prefix{$0.isNumber || $0=="."})
                }
                await self?.record(ms,id:id)
                try? await Task.sleep(nanoseconds:1_000_000_000)
            }
            await self?.finishProbe(id)
        }
    }
    private func record(_ ms:Double?,id:Int){if probeID==id {latency.append(ms)}}
    private func finishProbe(_ id:Int){if probeID==id {stopProbing()}}
    func previewMetrics(at date:Date) {
        guard preview else{return}
        var fixture=DeviceMetrics()
        fixture.chip="Apple M4";fixture.machine="Mac16,1";fixture.system="macOS 26.0";fixture.coreTypes="4P + 6E"
        fixture.cores=[78,64,51,76,25,22,10,14,23,37];fixture.load=[2.31,2.69,2.84]
        fixture.health=96;fixture.minutes=189;fixture.adapter=67;fixture.accessories=["Magic Keyboard":83,"Magic Mouse":74]
        fixture.network.name="Wi-Fi";fixture.network.serviceID="2911C799-4391-417D-8F72-9AD845FB4521";fixture.network.interface="en0";fixture.network.router="192.168.1.1"
        fixture.network.addresses=["192.168.1.22"];fixture.network.dns=["192.168.1.1"]
        fixture.swapIn=22000;fixture.swapOut=18000
        history=(0..<61).map{i in
            var s=fixture
            s.date=date.addingTimeInterval(Double(i-60)*2)
            s.gpu=Double(7+i%9)+abs(32*cos(Double(i)*0.23))
            s.read=Double(3+i%5)*13000000+abs(28000000*sin(Double(i)*0.43))
            s.write=Double(2+i%7)*3100000
            return s
        }
        for i in 0...288 {
            charge.record(65+20*sin(Double(i)/38),at:date.addingTimeInterval(Double(i-288)*300))
        }
        sample=history.last!;wifi = -60
        latency=(0..<42).map { (index:Int) -> Double? in
            if index==16 {return nil}
            return Double(index%5+8)
        }
        disks=[DeviceDisk(url:URL(fileURLWithPath:"/"),name:"Macintosh HD",total:1_000_000_000_000,available:364_000_000_000,removable:false)]
    }
}
