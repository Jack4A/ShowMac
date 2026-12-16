import SwiftUI
import ThermalCore

private enum DNSAction:Identifiable {
    case flush
    case set(DNSChange)
    var id:Int {switch self {case .flush:return 0;case .set:return 1}}
}

struct ConnectionPanel:View {
    @ObservedObject var model:AppModel
    @ObservedObject var monitor:DeviceMonitor
    @ObservedObject var readings:LiveReadings
    @State private var action:DNSAction?
    @State private var custom=false
    @State private var input=""
    @State private var gateway=false
    private var network:LocalConnection {monitor.sample.network}
    private var target:String {gateway ? network.router:"1.1.1.1"}
    private var customServers:[String] {
        input.split(whereSeparator:{$0.isWhitespace || $0=="," || $0=="，"}).map(String.init)
    }
    private func set(_ servers:[String]) {
        let change=DNSChange(serviceID:network.serviceID,before:network.manual,after:servers)
        do {try change.verifyConnection(network);action = .set(change)}
        catch {monitor.notice=L(error.localizedDescription)}
    }
    private func addresses(_ list:[String])->String {list.isEmpty ? L("自动获取"):list.joined(separator:"  ·  ")}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:10) {
                    AppGlyph(monitor.wifi == nil ? "network":"wifi",size:36)
                    VStack(alignment:.leading,spacing:4) {
                        Text(network.name.isEmpty ? L("网络"):network.name).font(.system(size:16,weight:.semibold)).lineLimit(1)
                        let identity=[network.interface,monitor.wifi.map{"\($0) dBm"} ?? ""].filter{!$0.isEmpty}.joined(separator:"  ·  ")
                        if !identity.isEmpty {Text(identity).font(AppTypography.caption).foregroundColor(Palette.secondaryText)}
                    }
                    Spacer()
                    if monitor.querying {ProgressView().appControlSize(.small)}
                    Text(L("点击后连接 Cloudflare 查询地址和地区。")).font(AppTypography.caption)
                        .foregroundColor(Palette.secondaryText).multilineTextAlignment(.trailing)
                    Button(L("查询公网 IP"),action:monitor.checkIP).buttonStyle(AppChoiceButtonStyle()).disabled(monitor.querying)
                }
                if !network.addresses.isEmpty || !network.router.isEmpty || network.tunnel || network.proxy || monitor.publicInfo != nil {
                    Divider().opacity(0.6)
                    HStack(alignment:.top,spacing:20) {
                        if !network.addresses.isEmpty {line("本地地址",network.addresses.joined(separator:"\n"))}
                        if !network.router.isEmpty {line("路由器",network.router)}
                        if let ip=monitor.publicInfo {line("公网地址",ip)}
                    }
                    if network.tunnel || network.proxy {
                        HStack {
                            if network.tunnel {line("网络隧道",network.interface)}
                            if network.proxy {line("系统代理",L("已开启"))}
                        }
                    }
                }
                if !AppDistribution.hardwareControlAvailable && !network.dns.isEmpty {line("DNS",addresses(network.dns))}
            }.padding(16).modifier(NeutralPanelSurface())
            if readings.network != nil {
                HStack(spacing:14) {
                    speed(.download)
                    Divider().frame(height:42)
                    speed(.upload)
                }.subtlePanel(padding:16)
            }
            diagnostics
            if AppDistribution.hardwareControlAvailable {dns}
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    ToolSection(title:"进程流量",symbol:"list.bullet.rectangle")
                    Spacer()
                    if monitor.samplingTraffic {ProgressView().appControlSize(.small)}
                    Button(L("采样 1 秒"),action:monitor.inspectTraffic).buttonStyle(AppChoiceButtonStyle()).disabled(monitor.samplingTraffic)
                }
                ForEach(monitor.traffic){row in
                    Divider()
                    HStack {
                        Text(row.id).lineLimit(1);Spacer()
                        Text("↓ "+NetworkRateFormat(row.received).text).frame(width:114,alignment:.trailing)
                        Text("↑ "+NetworkRateFormat(row.sent).text).frame(width:114,alignment:.trailing)
                    }.appMonospacedDigit()
                }
            }.subtlePanel(padding:16)
        }.alert(item:$action){value in
            let change:DNSChange?
            switch value {case .flush:change=nil;case .set(let setting):change=setting}
            let details=change.map{network.name+"\n"+addresses($0.before)+" → "+addresses($0.after)+"\n"+L("更改后，此网络的域名查询将使用新的服务器。")} ?? L("清除本机的 DNS 缓存，后续查询将重新解析。")
            return Alert(title:Text(L(change==nil ? "刷新 DNS 缓存？":"更改 DNS 服务器？")),message:Text(details),
                primaryButton:.default(Text(L("确认"))){model.updateDNS(change){ok in
                    if ok,let change {
                        monitor.restoring=DNSChange(serviceID:change.serviceID,before:change.after,after:change.before)
                        monitor.setActive(false);monitor.setActive(true)
                    }
                }},secondaryButton:.cancel(Text(L("取消"))))
        }
    }
    private func speed(_ kind:MetricKind)->some View {
        let rate=NetworkRateFormat(readings.value(kind))
        return Button {model.navigation.showMetric(kind)} label:{
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:7) {
                    HStack(spacing:6) {
                        AppGlyph(MonitorAppearance.symbol(kind),tint:MonitorAppearance.color(kind),size:18)
                        Text(L(kind.title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        OverviewChevron()
                    }
                    MetricValue(value:rate.value,unit:rate.unit,size:23,unitSize:13,weight:.semibold)
                }.fixedSize()
                MetricCardSparkline(points:model.metricHistory.points(kind,minutes:2),ending:model.metricHistory.end,kind:kind)
                    .frame(height:50)
            }.contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle())
    }
    private func line(_ title:String,_ detail:String)->some View {
        VStack(alignment:.leading,spacing:5) {
            Text(L(title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            Text(detail).font(AppTypography.number(13)).lineLimit(4).truncationMode(.middle).appTextSelection().help(detail)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var diagnostics:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                ToolSection(title:"连通性",symbol:"waveform.path.ecg");Spacer()
                AppSegmentedPicker(title:L("目标"),selection:gateway,
                    choices:[AppChoice(false,"1.1.1.1"),AppChoice(true,L("路由器"))],compact:true,
                    isEnabled:{!$0 || DNSChange.isAddress(network.router)},onSelect:{gateway=$0;monitor.resetProbe()}).disabled(monitor.probing)
                Button(L(monitor.probing ? "停止":"开始测试")) {
                    if monitor.probing {monitor.stopProbing()} else {monitor.probe(target)}
                }.buttonStyle(AppChoiceButtonStyle(expanded:monitor.probing)).disabled(!DNSChange.isAddress(target))
            }
            if !monitor.latency.isEmpty {
                let valid=monitor.latency.compactMap{$0}
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:30),spacing:4) {
                    ForEach(0..<60,id:\.self) {i in
                        if i<monitor.latency.count {
                            let latency=monitor.latency[i]
                            RoundedRectangle(cornerRadius:3).fill(latency == nil ? Palette.criticalReading:Palette.violet)
                                .frame(height:10).help(latency.map{String(format:"%.1f ms",$0)} ?? L("未响应"))
                        } else {RoundedRectangle(cornerRadius:3).fill(Palette.inset).frame(height:10)}
                    }
                }
                HStack {
                    if !valid.isEmpty {Text(L("平均延迟")+String(format:" %.1f ms",valid.reduce(0,+)/Double(valid.count)))}
                    Spacer()
                    Text(L("未响应")+" \(monitor.latency.count-valid.count) / \(monitor.latency.count)")
                }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
        }.subtlePanel(padding:16)
    }
    private var dns:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                AppGlyph("globe",size:20)
                if network.dns.isEmpty {Text("DNS").font(AppTypography.section);Spacer()}
                else {line("DNS",addresses(network.dns))}
                Button(L("刷新缓存")){action = .flush}.buttonStyle(AppChoiceButtonStyle())
                if !network.name.isEmpty,!network.tunnel,!network.serviceID.isEmpty {
                    Menu(L("切换服务器")) {
                        Button(L("自动获取")){set([])}.disabled(network.manual.isEmpty)
                        Button("Cloudflare · 1.1.1.1"){set(["1.1.1.1","1.0.0.1"])}
                        Button("Google · 8.8.8.8"){set(["8.8.8.8","8.8.4.4"])}
                        Button("AliDNS · 223.5.5.5"){set(["223.5.5.5","223.6.6.6"])}
                        Button("DNSPod · 119.29.29.29"){set(["119.29.29.29"])}
                        Button(L("自定义…")){custom.toggle()}
                        if let previous=monitor.restoring,network.serviceID==previous.serviceID,network.manual==previous.before {
                            Divider();Button(L("恢复上次设置")){action = .set(previous)}
                        }
                    }.fixedSize()
                }
            }
            if custom {
                HStack {
                    TextField(L("输入 IP 地址，用逗号分隔"),text:$input).textFieldStyle(.roundedBorder)
                    Button(L("应用")){set(customServers)}.buttonStyle(AppChoiceButtonStyle()).disabled(customServers.isEmpty || !customServers.allSatisfy(DNSChange.isAddress))
                }
            }
        }.disabled(model.busy).subtlePanel(padding:16)
    }
}
