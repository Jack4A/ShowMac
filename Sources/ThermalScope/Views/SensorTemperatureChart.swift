import SwiftUI
import ThermalCore

/// Shared identity for the graph, its legend and the live readings in Thermal control.
extension SensorComponent {
    var symbol:String {
        switch self {
        case .cpu:return "cpu"
        case .gpu:return "display"
        case .storage:return "internaldrive"
        case .memory:return "memorychip"
        case .battery:return "battery.75percent"
        case .wireless:return "wifi"
        case .fan:return "fanblades"
        case .power:return "bolt.fill"
        case .unknown:return "sensor"
        }
    }
    var tint:Color {
        switch self {
        case .cpu,.unknown:return Palette.violet
        case .gpu,.power,.battery:return Palette.teal
        case .storage,.fan,.wireless:return Palette.cool
        case .memory:return Palette.rose
        }
    }
}

extension CommonSensorReading {
    var component:SensorComponent {
        if kind == .fan {return .fan}
        if kind == .power {return .power}
        return SensorComponent(rawValue:id) ?? .unknown
    }
}

struct SensorSymbol:View {
    let component:SensorComponent
    var body:some View {
        Image(systemName:AppSymbols.resolve(component.symbol)).font(.system(size:14,weight:.medium))
            .foregroundColor(component.tint).frame(width:30,height:30)
            .appBackground(component.tint.opacity(0.11),in:RoundedRectangle(cornerRadius:9,style:.continuous))
            .accessibilityHidden(true)
    }
}

struct SensorPin:View {
    let model:AppModel
    let sensor:MenuSensorReference
    let name:String
    var body:some View {
        let components=model.effectiveMenuComponents
        let pinned=components.contains{$0.sensor==sensor}
        let title=L(pinned ? "已添加":"在状态栏显示")
        Button {_ = model.insertMenuComponent(source:.sensor(sensor),style:.value)} label:{
            Image(systemName:pinned ? "checkmark":"pin").font(.system(size:12,weight:.medium))
                .foregroundColor(pinned ? Palette.violet:Palette.secondaryText)
                .frame(width:24,height:26).contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).disabled(pinned || components.count>=MenuBarComponent.limit)
            .accessibilityLabel(title+" · "+name)
            .accessibilityIdentifier("sensorPin."+sensor.id)
    }
}

/// Compare real temperature samples on one scale. Keep each component's color stable
/// even as it gets hot, and use the usual warning colors on its numeric reading.
struct SensorTemperatureChart:View {
    struct Trace:Identifiable {
        let reading:CommonSensorReading
        let points:[MetricPoint]
        var id:String {reading.id}
        var series:MetricPlotView.Series {
            let visible=MetricPlot.decimated(points,budget:180)
            return .init(id:id,points:visible.compactMap{point in
                point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0,segment:point.segment)}
            },color:reading.component.tint,filled:reading.component == .cpu)
        }
    }

    let model:AppModel
    let traces:[Trace]
    let end:Date
    @Binding var range:TrendRange
    let open:(CommonSensorReading)->Void
    @State private var inspected:Date?
    private var first:Date? {traces.compactMap{$0.points.firstReadingDate}.min()}
    private var start:Date {range.start(first:first,end:end)}
    private var scale:ClosedRange<Double> {sensorTrendScale(traces.flatMap(\.points),kind:.temperature)}
    private var focus:Date? {
        guard let inspected else{return nil}
        // One timestamp across all readings, including gaps in individual probes.
        return traces.compactMap{MetricPlot.nearest($0.points,to:inspected,maximumDistance:7.5)}
            .min{abs($0.date.timeIntervalSince(inspected))<abs($1.date.timeIntervalSince(inspected))}?.date
    }

    var body:some View {
        let date=focus
        let lower=start.timeIntervalSince1970
        let upper=end.timeIntervalSince1970
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:9) {
                Text(L("温度趋势")).font(AppTypography.section)
                Text("°C").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                Spacer(minLength:4)
                if let date {
                    Text(MetricPlotView.clock(date))
                        .font(AppTypography.number(12)).foregroundColor(Palette.violet)
                }
                SensorTrendRangePicker(range:$range)
            }
            StatisticsSplit(width:194) {
                ForEach(traces) {trace in
                    row(trace,at:date)
                }
            } chart:{
                let markers:[MetricPlotView.Series]=traces.compactMap{trace in
                    guard let date,let value=trace.points.first(where:{$0.date==date})?.value else{return nil}
                    return .init(id:"focus-"+trace.id,points:[.init(x:date.timeIntervalSince1970,y:value)],
                                 color:trace.reading.component.tint,markers:true)
                }
                MetricPlotView(series:traces.map(\.series)+markers,
                               xRange:lower...upper,yRange:scale,
                               rules:date.map{[.init(id:"focus",x:$0.timeIntervalSince1970,color:Palette.violet)]} ?? [],
                               axes:true,xTicks:[lower,(lower+upper)/2,upper],
                               xLabel:{MetricPlotView.clock(Date(timeIntervalSince1970:$0))},
                               onInspect:{inspected=$0.map(Date.init(timeIntervalSince1970:))})
                    .frame(height:traces.count>3 ? 224:194)
                    .accessibilityLabel(L("温度趋势"))
            }
        }.padding(18).modifier(NeutralPanelSurface(accent:Palette.violet))
            .onChange(of:range){_ in inspected=nil}
            .accessibilityIdentifier("sensorTemperatures")
    }

    private func row(_ trace:Trace,at date:Date?)->some View {
        let reading=trace.reading
        let value=date == nil ? reading.value:trace.points.first{$0.date==date}?.value
        let level=model.menuCPUWarnings ? MetricWarningBands.level(value,kind:MetricWarningBands.kind(commonID:reading.id)):.normal
        return HStack(spacing:4) {
            Button {open(reading)} label:{
                HStack(spacing:9) {
                    SensorSymbol(component:reading.component)
                    VStack(alignment:.leading,spacing:3) {
                        Text(L(reading.component.title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        MetricValue(value:sensorNumber(value,kind:.temperature),unit:value == nil ? "":"°C",size:19,
                                    foreground:level.readingColor())
                    }
                    Spacer(minLength:0)
                    OverviewChevron()
                }.padding(.vertical,5).contentShape(Rectangle())
            }.buttonStyle(OverviewButtonStyle()).help(L("查看趋势")+" · "+commonSensorTitle(reading))
            SensorPin(model:model,sensor:.common(reading),name:commonSensorTitle(reading))
        }
        .contextMenu {Button(L("在状态栏显示")){_ = model.insertMenuComponent(source:.sensor(.common(reading)),style:.value)}.disabled(model.effectiveMenuComponents.count>=MenuBarComponent.limit)}
    }
}
