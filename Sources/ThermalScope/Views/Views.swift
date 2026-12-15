import AppKit
import SwiftUI
import ThermalCore

struct ChartOptions:View {
    @Binding var automatic:Bool
    @Binding var filled:Bool
    let paused:Bool
    let onPause:()->Void
    var baselineTitle="固定刻度"
    @State private var showOptions=false
    var body:some View {
        AppActionGroup {
            AppIconButton(title:L(paused ? "继续实时":"暂停图表"),symbol:paused ? "play.fill":"pause.fill",action:onPause)
            AppIconButton(title:L("图表选项"),symbol:"slider.horizontal.3"){showOptions.toggle()}
                .popover(isPresented:$showOptions,arrowEdge:.bottom) {
                    VStack(alignment:.leading,spacing:12) {
                        AppSegmentedPicker(title:L("纵轴刻度"),selection:automatic,
                            choices:[AppChoice(false,L(baselineTitle)),AppChoice(true,L("自动刻度"))],expands:true,onSelect:{automatic=$0})
                        AppSegmentedPicker(title:L("图形样式"),selection:filled,
                            choices:[AppChoice(false,L("线条")),AppChoice(true,L("面积"))],expands:true,onSelect:{filled=$0})
                    }.padding(14).frame(width:252)
                }
        }
    }
}

struct ChartReadout:View {
    let date:Date
    let value:String
    var mode:String?=nil
    var color:Color=Palette.violet
    var body:some View {
        HStack(spacing:8) {
            Text(value).font(AppTypography.number(14,weight:.semibold)).foregroundColor(color)
            Text(date,style:.time).appMonospacedDigit().foregroundColor(Palette.secondaryText)
            if let mode {Text(L(mode)).lineLimit(1)}
        }.font(AppTypography.caption).padding(.vertical,6).padding(.horizontal,10)
            .appBackground {Capsule().fill(Palette.surface).shadow(color:.black.opacity(0.12),radius:5,y:2)}
            .padding(.horizontal,32).allowsHitTesting(false).accessibilityElement(children:.combine)
    }
}
struct TemperaturePanel:View,Equatable {
    @ObservedObject var timeline:TemperatureTimelineStore
    @AppStorage("menuCPUWarnings") private var warningsEnabled=true
    @Environment(\.neutralPanels) private var neutralPanels
    static func ==(lhs:Self,rhs:Self)->Bool {lhs.timeline === rhs.timeline && lhs.detail==rhs.detail}
    let detail:LiveMetricReading?
    @State private var hovered:ModeRecord?
    @State private var frozen:[ModeRecord]?
    @State private var frozenEnd:Date?
    @State private var automatic=false
    @State private var filled=false
    init(timeline:TemperatureTimelineStore,detail:LiveMetricReading?=nil,initialArea:Bool=false) {
        self.timeline=timeline;self.detail=detail
        self._filled=State(initialValue:initialArea)
    }
    var end:Date {frozenEnd ?? timeline.end}
    var start:Date {timeline.range.start(first:full.first?.date,end:end)}
    var full:[ModeRecord] {frozen ?? timeline.fullPoints}
    var points:[ModeRecord] {frozen.map{SensorTimeline.decimated($0)} ?? timeline.points}
    var scale:ClosedRange<Double> {MetricPlot.scale(full.map(\.temperature),automatic:automatic,baseline:20,upper:130)}
    var average:Double? {full.isEmpty ? nil:full.map(\.temperature).reduce(0,+)/Double(full.count)}
    private var warningKind:MetricKind? {timeline.sensor == .cpu ? .cpuTemperature:(timeline.sensor == .gpu ? .gpuTemperature:nil)}
    private var warningRuns:[CPULoadRun] {
        MetricWarningBands.runs(full.map{MetricPoint(date:$0.date,value:$0.temperature,segment:$0.segment)},kind:warningKind,enabled:warningsEnabled,budget:300).filter{$0.level > .normal}
    }
    private var accent:Color {neutralPanels ? MonitorAppearance.accent:Palette.violet}
    func color(_ mode:String)->Color {neutralPanels ? MonitorAppearance.mode(mode):Palette.mode(mode)}
    var transitions:[ModeRecord] {
        zip(full,full.dropFirst()).compactMap {previous,next in previous.mode != next.mode && next.date.timeIntervalSince(previous.date)<=15 ? next:nil}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(alignment:.firstTextBaseline,spacing:8) {
                Text(L("温度趋势")).font(.system(size:14,weight:.semibold))
                Text("°C").font(.system(size:11)).foregroundColor(Palette.secondaryText)
                if detail != nil || !transitions.isEmpty {
                    let hint=L(ControlAvailability.isAppleSilicon ? "竖线：检测到运行模式切换。":"虚线：睿频关闭；竖线：检测到切换。")
                    Image(systemName:"info.circle").foregroundColor(Palette.secondaryText).help(hint).accessibilityLabel(hint)
                }
                if !full.isEmpty {
                    Text(timeline.range.periodText(first:full.first?.date,last:full.last?.date))
                        .font(AppTypography.caption).foregroundColor(Palette.secondaryText).appMonospacedDigit().lineLimit(1)
                }
                Spacer(minLength:8)
                if timeline.isPreview {Text(L("模拟")).font(AppTypography.caption).foregroundColor(.orange)}
                HStack(spacing:8) {
                    if detail == nil {
                        temperatureSourceMenu
                    }
                    SensorTrendRangePicker(range:$timeline.range)
                    if !points.isEmpty {ChartOptions(automatic:$automatic,filled:$filled,paused:frozen != nil,onPause:togglePause)}
                }.fixedSize(horizontal:true,vertical:false)
            }
            if points.isEmpty {
                SensorUnavailableNotice()
            } else if let detail {
                StatisticsSplit {
                    LiveMetricSummary(reading:detail,values:full.map(\.temperature))
                } chart:{
                    inspectedChart
                }
            } else {
                inspectedChart
                Divider().opacity(0.4)
                HStack(spacing:20) {
                    summary(L("最低"),full.map(\.temperature).min(),"°C").frame(maxWidth:.infinity,alignment:.leading)
                    Divider().frame(height:36).opacity(0.45)
                    summary(L("区间均温"),average,"°C").frame(maxWidth:.infinity,alignment:.leading)
                    Divider().frame(height:36).opacity(0.45)
                    summary(L("最高"),full.map(\.temperature).max(),"°C").frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }.modifier(TemperaturePanelSurface(detail:detail?.kind)).onChange(of:timeline.sensor){_ in resume()}.onChange(of:timeline.range){_ in resume()}.onDisappear{resume()}
    }
    private var inspectedChart:some View {
        temperatureChart.help(L("悬停或点击查看读数"))
            .appOverlay(alignment:(hovered?.date ?? end)<start.addingTimeInterval(end.timeIntervalSince(start)/2) ? .topTrailing:.topLeading) {
                if let hovered {
                    ChartReadout(date:hovered.date,value:String(format:"%.1f°C",hovered.temperature),mode:hovered.mode,color:color(hovered.mode))
                }
            }
    }
    private var temperatureSourceMenu:some View {
        AppChoicePicker(title:L("温度来源"),selection:$timeline.sensor,
                        choices:[AppChoice(.cpu,"CPU"),AppChoice(.gpu,"GPU"),AppChoice(.storage,L("存储")),AppChoice(.battery,L("电池"))])
            .accessibilityIdentifier("chartTemperatureSource")
    }
    @ViewBuilder var temperatureChart:some View {
        let grouped=Dictionary(grouping:points,by:\.segment)
        let base=grouped.keys.sorted().map {segment in
            let values=grouped[segment]!
            return MetricPlotView.Series(id:"mode:\(segment)",points:values.map{.init(x:$0.date.timeIntervalSince1970,y:$0.temperature,segment:$0.segment)},color:color(values[0].mode),filled:filled,dash:values[0].turboDisabled == true ? [5,3]:[])
        }
        let warnings=MetricPlotView.metricSeries(warningRuns)
        MetricPlotView(series:base+warnings,xRange:start.timeIntervalSince1970...end.timeIntervalSince1970,yRange:scale,rules:transitions.map{.init(id:String(describing:$0.id),x:$0.date.timeIntervalSince1970,color:color($0.mode))},axes:true,xLabel:MetricPlotView.timeLabel(span:end.timeIntervalSince(start)),selection:hovered.map{.init(x:$0.date.timeIntervalSince1970,y:$0.temperature)},selectionColor:hovered.map{color($0.mode)} ?? accent,onInspect:{value in
            guard let value,let nearest=full.min(by:{abs($0.date.timeIntervalSince1970-value)<abs($1.date.timeIntervalSince1970-value)}),abs(nearest.date.timeIntervalSince1970-value)<=15 else {hovered=nil;return}
            hovered=nearest
        }).frame(height:detail == nil ? 136:172).accessibilityElement(children:.ignore).accessibilityLabel(L("按运行模式分色的温度时间线"))

    }


    func togglePause() {if frozen != nil {resume()} else {frozen=timeline.fullPoints;frozenEnd=timeline.end;hovered=nil}}
    func resume() {frozen=nil;frozenEnd=nil;hovered=nil}
    func summary(_ title:String,_ value:Double?,_ unit:String)->some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            if neutralPanels {MetricValue(value:value.map{String(format:"%.1f",$0)} ?? "—",unit:unit,size:21,unitSize:11)}
            else {Text(value.map{String(format:"%.1f",$0)+unit} ?? "—").font(AppTypography.number(21,weight:.medium)).appMonospacedDigit()}
        }
    }
}
private struct TemperaturePanelSurface:ViewModifier {
    let detail:MetricKind?
    func body(content:Content)->some View {
        content.padding(detail == nil ? 16:18).modifier(NeutralPanelSurface(accent:detail.map(MonitorAppearance.metric)))
    }
}
struct AmbientCanvas:View {
    var body:some View {
        MonitorCanvas()
    }
}
struct PanelSurface:ViewModifier {
    func body(content:Content)->some View {
        content.modifier(NeutralPanelSurface())
    }
}
/// Keep native GroupBox semantics with the shared application surface.
private struct AppPanelStyle:GroupBoxStyle {
    let padding:CGFloat
    @Environment(\.neutralPanels) private var neutralPanels
    @ViewBuilder func makeBody(configuration:Configuration)->some View {
        if neutralPanels {
            configuration.content.frame(maxWidth:.infinity,alignment:.leading)
                .padding(padding).modifier(NeutralPanelSurface())
        } else {
            configuration.content.frame(maxWidth:.infinity,alignment:.leading)
                .padding(padding).modifier(PanelSurface())
        }
    }
}
extension View {
    func subtlePanel(padding:CGFloat=22)->some View {
        GroupBox {self}.groupBoxStyle(AppPanelStyle(padding:padding))
    }
}

struct SensorUnavailableNotice:View {
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Label(L("未发现可读传感器"),systemImage:AppSymbols.resolve("sensor")).font(AppTypography.section)
            Text(L("此设备可能未提供该传感器，或当前读取失败。可刷新重试；缺失读数不会当作零。"))
                .font(.system(size:13)).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,minHeight:100,alignment:.leading).padding(.vertical,12)
    }
}
