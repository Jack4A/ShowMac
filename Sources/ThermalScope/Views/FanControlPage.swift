import SwiftUI
import ThermalCore

struct FanControlPage:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var control:FanControlReadings
    @ObservedObject var navigation:DiagnosticNavigation
    @State private var draft:FanCurve?
    private var curve:FanCurve {model.sessionCurve ?? model.customCurve}
    @State private var confirmTest=false
    @State private var manageScenes=false
    init(model:AppModel) {self.model=model;self.readings=model.readings;self.control=model.fanControl;self.navigation=model.navigation}
    private var available:Bool {ControlAvailability.fansAvailable(readings.snapshot)}
    private var hasControl:Bool {model.coolingToken != nil || draft != nil || available}
    private var input:FanControlInput? {control.status?.input ?? readings.snapshot.map(FanControlInput.init)}
    var body:some View {
        ScrollView(showsIndicators:false) {
            VStack(alignment:.leading,spacing:layout.sectionGap) {
                FanLiveReadings(model:model,readings:readings,history:model.metricHistory,sensors:model.sensorHistory,input:input)
                if hasControl {
                    modePanel
                    if model.systemFanHeatWarning {
                        Label(L("温度较高，风扇仍接近最低转速。当前由 macOS 控制，可选择“均衡”或“强劲”主动散热。"),systemImage:AppSymbols.resolve("exclamationmark.triangle"))
                            .font(AppTypography.caption).foregroundColor(Palette.warmReading).fixedSize(horizontal:false,vertical:true)
                    }
                    FanCurveEditor(savedCurve:curve,draft:$draft,sample:readings.snapshot,mode:model.activeFanStrategy,
                                   sceneName:model.activeFanScene?.name,busy:model.busy,onApply:model.applyEditedFanCurve,
                                   status:control.status)
                    HStack(spacing:12) {
                        if model.systemFansAutomatic || model.coolingToken != nil {
                            Text(L(model.fanControlSummary)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                                .fixedSize(horizontal:false,vertical:true)
                        }
                        Spacer(minLength:4)
                        if available {
                            Button {confirmTest=true} label:{Label(L("风扇测试…"),systemImage:AppSymbols.resolve("waveform.path.ecg"))}
                                .buttonStyle(AppChoiceButtonStyle()).fixedSize().disabled(model.busy || draft != nil)
                        }
                    }.padding(.horizontal,3)
                } else {
                    if readings.thermalMetrics.contains(where:{$0.sensor != nil}) {
                        TemperaturePanel(timeline:model.timeline,initialArea:true).equatable()
                            .onAppear {
                                if readings.snapshot?.temperature(model.timeline.sensor)==nil,
                                   let first=readings.thermalMetrics.compactMap(\.sensor).first {
                                    model.timeline.sensor=first
                                }
                            }
                    }
                    Label(L(AppDistribution.isAppStore ? AppDistribution.monitoringOnlyMessage:"风扇或温度读数不可用，暂不能调速。"),
                          systemImage:AppSymbols.resolve("info.circle"))
                        .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        .fixedSize(horizontal:false,vertical:true).padding(.horizontal,4)
                }
            }.consolePageContent().padding(.bottom,20)
        }.onAppear {
                model.resumeFanReadback()
                if navigation.showFanTroubleshooting {confirmTest=true;navigation.showFanTroubleshooting=false}
                if navigation.showFanSceneManager {manageScenes=true;navigation.showFanSceneManager=false}
            }
            .sheet(isPresented:$manageScenes){FanSceneManager(model:model,curve:curve,onClose:{manageScenes=false})}
            // A timer or app rule may replace the edit target while this page is open.
            .onChange(of:model.sessionCurve) {_ in draft=nil}
            .onChange(of:model.activeFanSceneID) {_ in draft=nil}
            .onChange(of:model.fanScenes.selection) {_ in draft=nil}
            .onChange(of:model.busy) {busy in
                if !busy,!model.messageIsError {
                    model.noticeVisible=false
                    if let draft,draft==model.sessionCurve {self.draft=nil}
                }
            }
            .onChange(of:navigation.showFanTroubleshooting) {show in
                if show {confirmTest=true;navigation.showFanTroubleshooting=false}
            }
            .onChange(of:navigation.showFanSceneManager) {show in
                if show {manageScenes=true;navigation.showFanSceneManager=false}
            }
            .alert(isPresented:$confirmTest) {
                Alert(title:Text(L("开始 5 秒满速测试？")),message:Text(L("风扇将短暂提高至最高目标转速，声音会变大；测试后恢复自动。")),primaryButton:.default(Text(L("开始测试"))){model.startFanTest()},secondaryButton:.cancel(Text(L("取消"))))
            }
    }
    private var modePanel:some View {
        VStack(alignment:.leading,spacing:13) {
            HStack(spacing:10) {
                ToolSection(title:"风扇模式",symbol:"fanblades")
                if model.isFanControlPreview {
                    Text(L("模拟")).font(AppTypography.caption).foregroundColor(Palette.warmReading)
                        .help(L("界面模拟 · 不会控制硬件"))
                }
                Spacer(minLength:4)
                statusLine.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
            FanStrategySelector(selected:model.activeFanStrategy,busy:model.busy || draft != nil,
                                available:available,onSelect:model.applyFanStrategy)
            FanSceneControls(model:model,onManage:{manageScenes=true}).disabled(draft != nil)
        }.subtlePanel(padding:16)
    }
    private var protectionTitle:String {
        let title=L("高温保护中")
        switch control.status?.input?.protection {
        case .cpu(let t):return title+" · CPU "+valueText(t,"%.1f")+"°C"
        case .gpu(let t):return title+" · GPU "+valueText(t,"%.1f")+"°C"
        case .storage(let t):return title+" · "+L("存储")+" "+valueText(t,"%.1f")+"°C"
        case .system:return title+" · "+L("热压力")
        case nil:return title
        }
    }
    @ViewBuilder private var statusLine:some View {
        if model.busy {ProgressView().appControlSize(.small);Text(L("正在应用…"))}
        else if control.status?.protectionActive==true {Label(protectionTitle,systemImage:AppSymbols.resolve("shield.lefthalf.filled")).foregroundColor(.orange)}
        else if model.coolingToken != nil {
            AppTimelineView(interval:1) {_ in
                if control.status?.continuous==true {Text(L("持续控制"))}
                else if let seconds=control.remaining() {Text(seconds>0 ? String(format:L("剩余 %02d:%02d"),Int(ceil(seconds))/60,Int(ceil(seconds))%60):L("正在恢复自动…")).appMonospacedDigit()}
                else {Text(L("控制中"))}
            }
        } else {Text(L(model.fanStrategyTitle))}
        if model.coolingToken != nil,!model.busy {
            Button(L("恢复系统自动")) {draft=nil;model.restoreAuto()}
                .buttonStyle(AppChoiceButtonStyle()).accessibilityIdentifier("restoreAutomaticFans")
        }
    }
}

private struct FanLiveReadings:View {
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    @ObservedObject var sensors:SensorHistoryStore
    let input:FanControlInput?

    private func temperature(_ kind:MetricKind)->Double? {
        kind == .cpuTemperature ? input?.cpu:input?.gpu
    }

    var body:some View {
        let temperatures=[MetricKind.cpuTemperature,.gpuTemperature].filter{temperature($0) != nil}
        let fans=(readings.snapshot?.fans ?? []).filter{$0.rpm != nil}
        let count=temperatures.count+fans.count
        if count>0 {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:min(count,4)),spacing:12) {
                ForEach(temperatures) {kind in
                    if let value=temperature(kind) {
                        let component:SensorComponent=kind == .cpuTemperature ? .cpu:.gpu
                        tile(component,title:L(kind.title),value:value,points:history.points(kind,minutes:2),kind:kind,stacked:count>=4)
                    }
                }
                ForEach(fans) {fan in
                    if let rpm=fan.rpm {
                        let key="F\(fan.id)Ac"
                        let id=HardwareSensorReading(key:key,label:key,kind:.fan,value:rpm).id
                        tile(.fan,title:localizedFanTitle(key),value:rpm,points:sensors.points(for:id,minutes:2),kind:.fan,stacked:count>=4)
                    }
                }
            }
        }
    }
    private func tile(_ component:SensorComponent,title:String,value:Double,points:[MetricPoint],kind:MetricKind,stacked:Bool)->some View {
        let level=model.menuCPUWarnings ? MetricWarningBands.level(value,kind:kind):.normal
        let runs=MetricWarningBands.runs(points,kind:kind,enabled:model.menuCPUWarnings,budget:60)
        let end=history.end.timeIntervalSince1970
        let reading=MetricValue(value:valueText(value),unit:component == .fan ? "RPM":"°C",size:24,
                                foreground:level.readingColor())
        let chart=MetricPlotView(series:MetricPlotView.metricSeries(runs,normal:MonitorAppearance.color(kind),filled:true),
                                 xRange:(end-120)...end,yRange:sensorTrendScale(points,kind:component == .fan ? .fan:.temperature))
            .frame(height:34).accessibilityHidden(true)
        return VStack(alignment:.leading,spacing:stacked ? 6:10) {
            HStack(spacing:8) {
                AppGlyph(component.symbol,tint:MonitorAppearance.color(kind),size:22)
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }.font(AppTypography.body).foregroundColor(Palette.secondaryText)
            if stacked {
                reading
                chart
            } else {
                HStack(spacing:8) {
                    reading.layoutPriority(1)
                    Spacer(minLength:0)
                    if !points.isEmpty {chart.frame(maxWidth:96)}
                }
            }
        }.padding(.horizontal,16).padding(.vertical,14)
            .modifier(NeutralPanelSurface())
            .accessibilityElement(children:.combine).help(title+" · "+L("最近 2 分钟"))
    }
}
