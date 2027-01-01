import AppKit
import Foundation
import SwiftUI
import WidgetShared

public enum WidgetStrings {
    private static let table:[String:[String:String]]={guard let u=Bundle.main.url(forResource:"Localization",withExtension:"json"),let d=try? Data(contentsOf:u),let t=try? JSONDecoder().decode([String:[String:String]].self,from:d) else{return [:]};return t}()
    public static func text(_ key:String,language:String)->String {
        let language=language=="system" ? (Locale.preferredLanguages.first ?? "en"):language
        if language.hasPrefix("zh") {return language.contains("Hant") || language.contains("TW") || language.contains("HK") ? (key.applyingTransform(StringTransform("Hans-Hant"),reverse:false) ?? key):key}
        let code=["en","ja","ko","de","fr","es"].first(where:{language.hasPrefix($0)}) ?? "en"
        if let value=table[key]?[code]{return value}
        if key.contains(" · "){return key.components(separatedBy:" · ").map{text($0,language:language)}.joined(separator:" · ")}
        return table[key]?["en"] ?? key
    }
}
public extension WidgetMetric {
    var title:String {
        switch self {
        case .cpuTemperature:return "CPU 温度"
        case .gpuTemperature:return "GPU 温度"
        case .storageTemperature:return "存储温度"
        case .cpuUsage:return "CPU 使用率"
        case .fan:return "风扇转速"
        case .memory:return "内存"
        case .battery:return "电池电量"
        case .batteryRuntime:return "预计续航"
        case .download:return "下载速度"
        case .upload:return "上传速度"
        case .power:return "实时功率"
        case .tokens:return "今日 Token"
        case .tokenQuota:return "剩余额度"
        }
    }
    var symbol:String {
        switch self {
        case .cpuTemperature:return "thermometer.medium"
        case .gpuTemperature:return "square.3.layers.3d"
        case .storageTemperature:return "internaldrive"
        case .cpuUsage:return "cpu"
        case .fan:return "fanblades"
        case .memory:return "memorychip"
        case .battery:return "battery.75percent"
        case .batteryRuntime:return "clock"
        case .download:return "arrow.down.to.line"
        case .upload:return "arrow.up.to.line"
        case .power:return "bolt.fill"
        case .tokens:return "chart.bar.fill"
        case .tokenQuota:return "gauge"
        }
    }
}

/// Editors attach interaction to the actual metric bounds without changing WidgetKit rendering.
public struct WidgetMetricBounds:PreferenceKey {
    public static var defaultValue:[WidgetMetric:Anchor<CGRect>] {[:]}
    public static func reduce(value:inout [WidgetMetric:Anchor<CGRect>],nextValue:()->[WidgetMetric:Anchor<CGRect>]) {
        value.merge(nextValue(),uniquingKeysWith:{_,new in new})
    }
}

public struct WidgetStatusContent:View {
    public let snapshot:WidgetSnapshot?
    public let date:Date
    public let size:WidgetCardSize
    public let layout:WidgetLayout
    public var linksEnabled:Bool
    public init(snapshot:WidgetSnapshot?,date:Date=Date(),size:WidgetCardSize,linksEnabled:Bool=true,layouts:WidgetLayouts?=nil) {
        self.snapshot=snapshot;self.date=date;self.size=size;self.linksEnabled=linksEnabled
        self.layout=(layouts ?? snapshot?.layouts ?? WidgetLayouts())[size]
    }
    var state:WidgetFreshness {snapshot?.freshness(at:date) ?? .unavailable}
    var data:WidgetSnapshot? {state == .unavailable ? nil:snapshot}
    var language:String {snapshot?.language ?? "system"}
    private func tint(_ kind:WidgetMetric)->Color {
        if kind == .tokenQuota,let remaining=data?.value(kind,at:date),remaining<=20 {return remaining<=5 ? .red:.orange}
        switch kind {
        case .cpuTemperature,.gpuTemperature,.storageTemperature,.fan,.upload,.memory:return ReadingColors.graphite
        case .cpuUsage,.download,.tokenQuota:return ReadingColors.jade
        case .battery,.batteryRuntime,.power:return ReadingColors.gold
        case .tokens:return ReadingColors.iris
        }
    }
    func t(_ key:String)->String {WidgetStrings.text(key,language:language)}
    var badge:String {switch state {case .recent:return "最近状态";case .previous:return "上次状态";case .paused:return "监测已暂停";case .unavailable:return "等待状态数据"}}
    public var body:some View {
        VStack(alignment:.leading,spacing:size == .small ? 4:7) {
            if size == .small {small}
            else if size == .medium {medium}
            else {large}
            footer
        }.foregroundColor(.primary)
    }
    private func symbol(_ name:String,size:CGFloat,metric:WidgetMetric?=nil)->some View {
        Image(systemName:widgetSymbol(name)).font(.system(size:size,weight:.semibold))
            .foregroundColor(metric.map(tint) ?? ReadingColors.graphite).frame(width:size+2).accessibilityHidden(true)
    }
    private var small:some View {
        let first=layout.metrics[0]
        return VStack(alignment:.leading,spacing:3) {
            metricLink(first) {
                VStack(alignment:.leading,spacing:3) {
                    heading(first,font:11)
                    reading(first,font:layout.metrics.count==1 ? 36:27)
                    if layout.showsTrends {trend(first).frame(minHeight:10,maxHeight:52)}
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
            ForEach(Array(layout.metrics.dropFirst()),id:\.self) {kind in
                metricLink(kind) {
                    HStack(spacing:4) {
                        Text(title(kind)).font(.system(size:10)).lineLimit(1).minimumScaleFactor(0.75)
                        Spacer(minLength:0)
                        reading(kind,font:11).layoutPriority(1)
                    }
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
    }
    private var medium:some View {
        HStack(alignment:.center,spacing:12) {
            ForEach(layout.metrics,id:\.self) {kind in
                metricLink(kind) {
                    VStack(alignment:.leading,spacing:5) {
                        heading(kind,font:11)
                        reading(kind,font:layout.metrics.count==3 ? 22:28)
                        if layout.showsTrends {trend(kind).frame(minHeight:14,maxHeight:44)}
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                }
            }
        }
    }
    private var large:some View {
        VStack(spacing:8) {
            ForEach(layout.metrics,id:\.self) {kind in
                metricLink(kind) {
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:6) {
                            heading(kind,font:12)
                            Spacer(minLength:0)
                            reading(kind,font:layout.metrics.count>3 ? 19:24)
                        }
                        if layout.showsTrends {trend(kind).frame(minHeight:12,maxHeight:140)}
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
                }
            }
            if layout.showsStatus,layout.metrics.contains(.fan),let data,!data.fans.isEmpty {
                HStack {ForEach(data.fans,id:\.id) {fan in Text(fanText(fan)).font(.system(size:9)).lineLimit(1)}}
            }
        }
    }
    private func title(_ kind:WidgetMetric)->String {
        if kind == .tokenQuota,let info=data?.allowance,date<info.expiresAt {
            return String(format:t("%@ 余量"),info.title)
        }
        return t(kind.title)
    }
    private func heading(_ kind:WidgetMetric,font:CGFloat)->some View {
        HStack(spacing:5) {
            symbol(kind.symbol,size:font,metric:kind)
            Text(title(kind)).font(.system(size:font,weight:.medium)).lineLimit(1).minimumScaleFactor(0.75)
        }
    }
    private func reading(_ kind:WidgetMetric,font:CGFloat)->some View {
        let parts=formatted(kind)
        return (Text(parts.0).font(.system(size:font,weight:.medium,design:.rounded)) +
                Text(parts.1).font(.system(size:max(9,font*0.6),weight:.medium,design:.rounded)))
            .appMonospacedDigit().lineLimit(1).minimumScaleFactor(0.62)
    }
    private func formatted(_ kind:WidgetMetric)->(String,String) {
        if kind == .batteryRuntime, data?.runtime(at:date) == .sampling {return (t("正在估算…"),"")}
        guard let value=data?.value(kind,at:date) else{return ("—","")}
        let number=String(format:"%.0f",value)
        switch kind {
        case .batteryRuntime:return (data?.runtime(at:date)?.compactText ?? "—","")
        case .power:return (String(format:"%.1f",value)," W")
        case .tokens:
            let lang=language=="system" ? Locale.current.identifier:language
            let parts=TokenMagnitude.parts(data?.tokens?.total ?? 0,language:lang)
            return (parts.value,parts.unit)
        case .tokenQuota:
            if value>0,value<0.1 {return ("<0.1","%")}
            return (value>0 && value<1 ? String(format:"%.1f",value):number,"%")
        case .fan:return (number," RPM")
        case .cpuUsage,.battery,.memory:return (number,"%")
        case .cpuTemperature,.gpuTemperature,.storageTemperature:return (number,"°C")
        case .download,.upload:
            if value>=1_073_741_824 {return (String(format:"%.1f",value/1_073_741_824)," GB/s")}
            if value>=1_048_576 {return (String(format:"%.1f",value/1_048_576)," MB/s")}
            if value>=1024 {return (String(format:"%.0f",value/1024)," KB/s")}
            return (number," B/s")
        }
    }
    @ViewBuilder private func trend(_ kind:WidgetMetric)->some View {
        if kind == .batteryRuntime {
            // Explain the estimate in the chart slot without inventing a duration history.
            if case .estimate(_,let watts,let window)=data?.runtime(at:date) {
                let power=String(format:"%.1f W",watts)
                let basis=String(format:t("%d 分钟均值"),window)
                Text(size == .medium ? basis+"\n"+power:basis+" · "+power)
                    .font(.system(size:size == .small ? 10:11)).foregroundColor(.secondary)
                    .lineLimit(size == .medium ? 2:1).minimumScaleFactor(0.72)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
            } else if size == .medium {
                Color.clear
            }
        } else if kind == .tokens {
            if data?.value(kind,at:date) != nil,let hours=data?.tokens?.hourly {
                GeometryReader {geometry in
                    let peak=CGFloat(max(1,hours.max() ?? 0))
                    HStack(alignment:.bottom,spacing:1) {
                        ForEach(hours.indices,id:\.self) {i in
                            RoundedRectangle(cornerRadius:1.5).fill(tint(kind).opacity(hours[i]>0 ? 0.9:0.12))
                                .frame(maxWidth:12).frame(height:max(1,geometry.size.height*CGFloat(hours[i])/peak))
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottomLeading)
                }.accessibilityHidden(true)
            }
        } else if kind == .tokenQuota {
            if let remaining=data?.value(kind,at:date) {
                GeometryReader {geometry in
                    ZStack(alignment:.leading) {
                        Capsule().fill(tint(kind).opacity(0.14))
                        Capsule().fill(tint(kind)).frame(width:geometry.size.width*CGFloat(remaining/100))
                    }.frame(height:5).frame(maxHeight:.infinity)
                }.accessibilityHidden(true)
            }
        } else {
            sparkline(kind)
        }
    }
    private func sparkline(_ kind:WidgetMetric)->some View {
        let points=data?.trends[kind.rawValue] ?? []
        let upper:Double
        switch kind {
        case .cpuUsage,.battery,.memory:upper=100
        case .batteryRuntime,.download,.upload,.power,.tokens,.tokenQuota:upper=max(1,points.compactMap(\.value).max() ?? 0)
        case .fan:upper=max(6000,points.compactMap(\.value).max() ?? 0)
        case .cpuTemperature,.gpuTemperature,.storageTemperature:upper=130
        }
        return WidgetTrend(points:points,end:data?.date ?? date,upper:upper,color:tint(kind))
    }
    func fanText(_ fan:WidgetFan)->String {
        let value=fan.rpm.map{String(format:"%.0f",$0)} ?? "—"
        let state=t(fan.manual.map{$0 ? "手动":"自动"} ?? "未知")
        return t("风扇")+" \(fan.id+1) · "+value+" · "+state
    }
    var footer:some View {
        VStack(alignment:.leading,spacing:3) {
            if layout.showsStatus,let data {
                HStack {
                    Text(t(data.mode)).lineLimit(1)
                    if size != .small {
                        Spacer(minLength:0)
                        Text(t("睿频")+" · "+t(data.turbo)).lineLimit(1)
                    }
                }.font(.system(size:9))
            }
            HStack(spacing:3) {
                Text(t(badge)).foregroundColor(state == .recent ? Color.secondary:Color.orange)
                if let snapshot {
                    if linksEnabled {Text(snapshot.date,style:.relative).appMonospacedDigit()}
                    else {Text(snapshot.date,style:.time).appMonospacedDigit()}
                }
            }.font(.system(size:8)).foregroundColor(.secondary).lineLimit(1)
            if state == .unavailable {Text(t("打开ShowMac开始监测")).font(.system(size:9)).foregroundColor(.secondary).lineLimit(2)}
        }
    }
    @ViewBuilder func metricLink<Content:View>(_ kind:WidgetMetric,@ViewBuilder content:()->Content)->some View {
        if !linksEnabled {content().anchorPreference(key:WidgetMetricBounds.self,value:.bounds){[kind:$0]}}
        else if size != .small {Link(destination:WidgetRoute.metric(kind).url,label:content)}
        else {content()}
    }
}
private struct WidgetTrend:View {
    let points:[WidgetPoint]
    let end:Date
    let upper:Double
    let color:Color
    var body:some View {
        GeometryReader {geometry in
            let paths=paths(size:geometry.size)
            ZStack(alignment:.topLeading) {
                paths.1.fill(LinearGradient(gradient:Gradient(colors:[color.opacity(0.22),color.opacity(0.015)]),startPoint:.top,endPoint:.bottom))
                paths.0.stroke(color,style:StrokeStyle(lineWidth:1.5,lineCap:.round,lineJoin:.round))
            }
        }.accessibilityHidden(true)
    }
    func paths(size:CGSize)->(Path,Path) {
        var line=Path(),area=Path(),previous:Int?,first:CGPoint?,last:CGPoint?
        // When monitoring has just started, fill the sparkline from the
        // first recorded point, retaining any gaps between sessions.
        let duration=max(1,min(300,end.timeIntervalSince(points.first?.date ?? end)))
        let start=end.addingTimeInterval(-duration)
        func close(){guard let first,let last else{return};area.addLine(to:CGPoint(x:last.x,y:size.height));area.addLine(to:CGPoint(x:first.x,y:size.height));area.closeSubpath()}
        for point in points {
            guard let value=point.value else{close();previous=nil;first=nil;continue}
            let p=CGPoint(x:min(1,max(0,point.date.timeIntervalSince(start)/duration))*size.width,y:size.height-min(1,max(0,value/max(1,upper)))*size.height)
            if previous==point.segment {line.addLine(to:p);area.addLine(to:p)} else {close();line.move(to:p);area.move(to:p);first=p}
            previous=point.segment;last=p
        }
        close();return(line,area)
    }
}

private struct WidgetMonospacedDigits:ViewModifier {
    @Environment(\.font) private var font
    @ViewBuilder func body(content:Content)->some View {
        if #available(macOS 12,*) {content.monospacedDigit()}
        else {content.font((font ?? .body).monospacedDigit())}
    }
}
private extension View {
    func appMonospacedDigit()->some View {modifier(WidgetMonospacedDigits())}
}

private func widgetSymbol(_ name:String)->String {
    if NSImage(systemSymbolName:name,accessibilityDescription:nil) != nil {return name}
    switch name {
    case "fanblades":return "wind"
    case "battery.75percent":return "battery.100"
    case "memorychip":return "cpu"
    case "arrow.down.to.line":return "arrow.down"
    case "arrow.up.to.line":return "arrow.up"
    case "square.3.layers.3d":return "display"
    default:return "thermometer"
    }
}
