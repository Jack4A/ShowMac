import SwiftUI
import ThermalCore

struct FanCurveEditor:View {
    @Environment(\.consoleLayout) private var layout
    let savedCurve:FanCurve
    @Binding var draft:FanCurve?
    let sample:Snapshot?
    let mode:FanStrategy?
    let sceneName:String?
    let busy:Bool
    let onApply:(FanCurve)->Void
    private var curve:FanCurve {draft ?? savedCurve}
    private var editing:Bool {draft != nil}
    private var editable:Bool {editing && !busy && available}
    private var preview:Bool {mode == .system || mode==nil}
    private var chartTitle:String {
        if AppDistribution.isAppStore {return L("温度曲线")}
        if editing {return L("曲线草稿")}
        return L(preview ? "自定义曲线 · 预览":"温度曲线 · 已启用")
    }
    private var applyTitle:String {
        if sceneName != nil {return L("保存并应用到场景")}
        return L(mode == .custom ? "应用更改":"应用并切换到自定义")
    }
    @State private var dragging:Int?
    @State private var original:FanCurve?
    @State private var selectedPoint=2
    var fan:FanReading? {sample?.fans.sorted{$0.id<$1.id}.first}
    var minimum:Double {fan?.minimum ?? 0}
    var maximum:Double {max(minimum+1,fan?.maximum ?? 6000)}
    var available:Bool {ControlAvailability.fansAvailable(sample)}
    var cpuSelected:Bool {curve.sensor != .gpu}
    var gpuSelected:Bool {curve.sensor != .cpu}
    var controlTemperature:Double? {sample.flatMap{curve.sensor.temperature(in:$0)}}
    func rpm(_ percent:Double)->Double {CurvePolicy.rpm(percent:percent,minimum:minimum,maximum:maximum)}
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                AppGlyph("chart.xyaxis.line",size:21)
                Text(chartTitle).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.85)
                if (sample?.fans.count ?? 0)>1,let fan {
                    Text(String(format:L("风扇 %d"),fan.id+1)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                Spacer(minLength:4)
                if editing {
                    sourceToggle(.cpu)
                    sourceToggle(.gpu)
                    if curve.sensor == .hottest,let controlTemperature {
                        Text("MAX "+valueText(controlTemperature,"%.1f")+"°C")
                            .font(AppTypography.caption).foregroundColor(Palette.secondaryText).appMonospacedDigit()
                            .accessibilityLabel(L("取最高温")+" · "+valueText(controlTemperature,"%.1f")+"°C")
                    }
                } else {
                    if let controlTemperature {
                        Text(L(curve.sensor.rawValue)+" · "+valueText(controlTemperature,"%.1f")+"°C")
                            .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            .appMonospacedDigit().lineLimit(1).minimumScaleFactor(0.8).help(L("温度来源"))
                    }
                    if available && !AppDistribution.isAppStore {
                        Button {draft=savedCurve} label:{Label(L("编辑曲线"),systemImage:AppSymbols.resolve("pencil"))}
                            .buttonStyle(AppChoiceButtonStyle()).disabled(busy).fixedSize()
                            .accessibilityIdentifier("editFanCurve")
                    }
                }
            }
            HStack(spacing:16) {
                pointTable.frame(width:148)
                Divider().opacity(0.45)
                curveChart
            }.frame(height:max(198+layout.extra*0.74,CGFloat(curve.points.count+1)*25))
            if editing {
                HStack {
                    Text(L("连续拖动调节，末端点设置最高转速")).foregroundColor(Palette.secondaryText)
                        .help(L("最高转速不超过风扇额定范围；高温保护可能超过曲线上限。"))
                    Spacer(minLength:8)
                    if curve.points.indices.contains(dragging ?? selectedPoint) {
                        let point=curve.points[dragging ?? selectedPoint]
                        Text(String(format:"%.1f°C → %.0f RPM",point.temperature,rpm(point.percent))).appMonospacedDigit()
                    }
                }.font(AppTypography.caption)
            }
            if !AppDistribution.isAppStore && editing {
                Divider().opacity(0.45)
                editorActions
            }
            if !available && !AppDistribution.isAppStore {Text(L("风扇或温度读数不可用，暂不能调速。")).font(.system(size:12)).foregroundColor(.orange)}
            else if gpuSelected,sample?.temperature(.gpu)==nil {
                Text(L(curve.sensor == .hottest ? "GPU 温度暂不可读，当前参考 CPU。":"GPU 温度暂不可读，无法按 GPU 调速。"))
                    .font(.system(size:12)).foregroundColor(.orange)
            }
        }.padding(18).modifier(NeutralPanelSurface())
            .onChange(of:editing){active in
                if active {selectedPoint=min(selectedPoint,max(0,curve.points.count-1))}
            }
            .onChange(of:editable){_ in dragging=nil;original=nil}
    }
    private var editorActions:some View {
        HStack(spacing:12) {
            if let draft {
                Text(L("尚未应用")+(sceneName.map{" · "+L($0)} ?? ""))
                    .font(AppTypography.caption).foregroundColor(Palette.violet).lineLimit(1)
                Spacer(minLength:4)
                Button(L("取消")) {self.draft=nil}.buttonStyle(AppNativeButtonStyle()).disabled(busy)
                    .accessibilityIdentifier("cancelFanCurve")
                Button(applyTitle) {onApply(draft)}
                    .buttonStyle(AppNativeButtonStyle(prominent:true)).accentColor(Palette.violet)
                    .disabled(!editable || controlTemperature==nil || (try? draft.validate())==nil)
                    .accessibilityIdentifier("applyFanCurve")
            }
        }
    }

    /// Use the chart's fan range for each RPM conversion. Selecting a row only moves
    /// the editor's focus, so inspecting a point never applies a fan command.
    private var pointTable:some View {
        VStack(spacing:3) {
            HStack {
                Text("°C")
                Spacer()
                Text("RPM")
            }.font(AppTypography.caption).foregroundColor(Palette.secondaryText).padding(.horizontal,10)
            ForEach(curve.points.indices,id:\.self) {index in
                let point=curve.points[index]
                let isSelected=editing && (dragging ?? selectedPoint)==index
                let row=HStack(spacing:6) {
                    Text(valueText(point.temperature,point.temperature.rounded()==point.temperature && !editing ? "%.0f":"%.1f"))
                    Spacer()
                    Image(systemName:"arrow.right").font(.system(size:10)).foregroundColor(Palette.secondaryText)
                    Spacer()
                    Text(valueText(rpm(point.percent))).frame(minWidth:40,alignment:.trailing)
                }.font(AppTypography.number(13,weight:isSelected ? .semibold:.medium))
                    .padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:21,maxHeight:28)
                    .foregroundColor(isSelected ? Palette.violet:Palette.primaryText)
                    .appBackground(isSelected ? Palette.selection:Color.clear,in:RoundedRectangle(cornerRadius:6))
                    .contentShape(Rectangle())
                if editing {
                    Button {selectedPoint=index} label:{row}.buttonStyle(.plain).disabled(!editable)
                        .onMoveCommand(perform:moveSelectedPoint)
                        .accessibilityAddTraits(isSelected ? .isSelected:[])
                        .accessibilityLabel(String(format:"%.1f°C → %.0f RPM",point.temperature,rpm(point.percent)))
                } else {row.accessibilityElement(children:.combine)}
            }
        }
    }
    private func sourceToggle(_ source:CurveSensor)->some View {
        let selected=source == .cpu ? cpuSelected:gpuSelected
        let temperature=sample.flatMap{source.temperature(in:$0)}
        let isOnlySource=curve.sensor==source
        let otherTemperature=sample.flatMap{(source == .cpu ? CurveSensor.gpu:.cpu).temperature(in:$0)}
        return Toggle(source.rawValue+" "+valueText(temperature,"%.1f")+"°C",isOn:Binding(get:{selected},set:{enabled in
            guard editable,var updated=draft else{return}
            updated.sensor=enabled ? .hottest:(source == .cpu ? .gpu:.cpu)
            draft=updated
        })).toggleStyle(.checkbox).font(AppTypography.caption).fixedSize()
            .disabled(!editable || isOnlySource || (!selected && temperature==nil) || (selected && otherTemperature==nil))
            .help(L(isOnlySource ? "至少保留一个温度来源":"勾选 CPU 和 GPU 时，按两者最高温度调速。"))
            .accessibilityIdentifier(source == .cpu ? "curveSourceCPU":"curveSourceGPU")
    }
    private var selectedMarker:MetricPlotView.Point? {
        let index=dragging ?? selectedPoint
        guard editing,curve.points.indices.contains(index) else{return nil}
        let point=curve.points[index]
        return .init(x:point.temperature,y:rpm(point.percent))
    }
    @ViewBuilder var curveChart:some View {
        MetricPlotView(series:[.init(id:"fan",points:curve.points.map{.init(x:$0.temperature,y:rpm($0.percent))},color:MonitorAppearance.color(.fan),filled:true,markers:true)],xRange:30...100,yRange:minimum...(maximum+(maximum-minimum)*0.12),rules:sample.flatMap{curve.sensor.temperature(in:$0)}.map{[.init(id:"current",x:$0)]} ?? [],axes:true,xTicks:[30,40,50,60,70,80,90,100],xLabel:{String(format:"%.0f°C",$0)},selection:selectedMarker,selectionColor:Palette.violet,onDrag:{location,coordinates in
            guard editable else{return}
            if dragging==nil {
                let distances=curve.points.enumerated().map {index,point in
                    let p=coordinates.position(x:point.temperature,y:rpm(point.percent))
                    return (index,hypot(location.x-p.x,location.y-p.y))
                }
                if let nearest=distances.min(by:{$0.1<$1.1}),nearest.1<32 {dragging=nearest.0;selectedPoint=nearest.0;original=curve}
            }
            if let index=dragging,let value=coordinates.value(at:location,clamped:true) {
                setPoint(index,temperature:value.x,percent:CurvePolicy.percent(rpm:value.y,minimum:minimum,maximum:maximum))
            }
        },onDragEnd:{
            dragging=nil;original=nil
        },onNudge:editable ? moveSelectedPoint:nil)
            .allowsHitTesting(editable).focusable(editable).onMoveCommand(perform:moveSelectedPoint)
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(editable ? L("可拖动的温度风扇转速曲线"):chartTitle)
            .accessibilityValue(curve.points.map{String(format:"%.1f°C → %.0f RPM",$0.temperature,rpm($0.percent))}.joined(separator:", "))
            .help(editable ? L("拖动控制点调节温度和转速；方向键微调选中点。"):chartTitle)

    }
    private func moveSelectedPoint(_ direction:MoveCommandDirection) {
        guard editable,curve.points.indices.contains(selectedPoint) else{return}
        let point=curve.points[selectedPoint]
        switch direction {
        case .left:setPoint(selectedPoint,temperature:point.temperature-0.1,percent:point.percent)
        case .right:setPoint(selectedPoint,temperature:point.temperature+0.1,percent:point.percent)
        case .up:setPoint(selectedPoint,temperature:point.temperature,percent:point.percent+1)
        case .down:setPoint(selectedPoint,temperature:point.temperature,percent:point.percent-1)
        @unknown default:return
        }
    }

    func setPoint(_ index:Int,temperature:Double,percent:Double) {
        // Reversing an endpoint drag restores the original shape below its new
        // ceiling instead of leaving points flattened by an earlier pointer move.
        var edited=dragging==curve.points.count-1 ? (original ?? curve):curve
        edited.movePoint(index,temperature:temperature,percent:percent)
        draft=edited
    }
}
