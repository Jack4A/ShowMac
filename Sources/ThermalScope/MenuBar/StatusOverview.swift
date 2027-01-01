import SwiftUI
import ThermalCore

/// Exists only while the system popover is open. Sampling stays in the shared stores.
struct StatusOverview:View {
    @ObservedObject var model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var tokens:TokenUsageStore
    @ObservedObject var control:FanControlReadings
    @ObservedObject var processes:ProcessObserver
    @State private var editing=false
    @StateObject private var drag:StatusCardDragController
    let height:CGFloat
    let onNavigate:(String)->Void
    let onSettings:()->Void
    let onActions:()->Void
    let onResize:(CGFloat)->Void
    init(model:AppModel,height:CGFloat,onNavigate:@escaping(String)->Void,onSettings:@escaping()->Void,onActions:@escaping()->Void,onResize:@escaping(CGFloat)->Void,dragController:StatusCardDragController?=nil) {
        self._drag=StateObject(wrappedValue:dragController ?? StatusCardDragController(model:model))
        self.model=model;self.readings=model.readings;self.tokens=model.tokens;self.control=model.fanControl;self.processes=model.processes;self.height=height
        self.onNavigate=onNavigate;self.onSettings=onSettings;self.onActions=onActions;self.onResize=onResize
    }
    var visibleCards:[StatusCardSource] {
        model.statusPanel.cards.filter{$0.value(readings) != nil}
    }
    private var thermalWarning:String? {
        if control.status?.protectionActive==true {return L("高温保护中")}
        return model.systemFanHeatWarning ? L("温度较高，系统风扇仍接近最低转速"):nil
    }
    private func panelHeight(cardCount:Int,summary:TokenOverviewContent?)->CGFloat {
        if editing {return min(height,640)}
        let warningHeight:CGFloat=thermalWarning==nil ? 0:42
        let tokenHeight:CGFloat=summary.map{StatusTokenSummary.height($0)+10} ?? 0
        let rows=model.statusPanel.showProcesses ? StatusCPUContributor.visibleRows(processes).count:0
        let processHeight:CGFloat=rows>0 ? 10+28+CGFloat(rows)*24:0
        let contents:CGFloat=StatusCardLayout.chromeHeight+tokenHeight+StatusCardLayout.height(count:cardCount)+warningHeight+processHeight+(model.messageIsError ? 48:0)
        return min(height,contents)
    }
    var body:some View {
        let cards=visibleCards
        let summary=TokenOverviewContent.status(model)
        let panelHeight=panelHeight(cardCount:cards.count,summary:summary)
        VStack(spacing:0) {
            header(hasCards:!cards.isEmpty).padding(.bottom,10)
            if editing {
                StatusCardEditor(model:model,showsHeading:false)
            } else {
                ScrollView {
                    VStack(spacing:10) {
                        if let summary {
                            StatusTokenSummary(content:summary,drag:drag,onNavigate:onNavigate)
                                .opacity(drag.sourceID==StatusCardDragController.tokenSummary ? 0.45:1)
                        }
                        if let warning=thermalWarning {
                            Button {onNavigate("thermal")} label:{
                                Label(warning,systemImage:AppSymbols.resolve("exclamationmark.triangle"))
                                    .font(AppTypography.caption).foregroundColor(Palette.warmReading)
                                    .frame(maxWidth:.infinity,minHeight:32,alignment:.leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        if !cards.isEmpty {
                            LazyVStack(spacing:StatusCardLayout.spacing) {
                                ForEach(Array(stride(from:0,to:cards.count,by:2)),id:\.self) {index in
                                    HStack(spacing:StatusCardLayout.spacing) {
                                        let source=cards[index]
                                        draggableCard(source,wide:index+1==cards.count)
                                        if index+1<cards.count {
                                            let next=cards[index+1]
                                            draggableCard(next)
                                        }
                                    }
                                }
                            }.padding(.top,2).padding(.horizontal,1)
                        }
                        if model.statusPanel.showProcesses {StatusCPUContributor(observer:model.processes,onOpen:{onNavigate(MetricKind.cpuUsage.rawValue)})}
                        if model.messageIsError {
                            Button {onNavigate("thermal")} label:{Label(L(model.operationIssue.title),systemImage:AppSymbols.resolve("exclamationmark.circle.fill")).font(.callout).foregroundColor(.orange).frame(maxWidth:.infinity,alignment:.leading)}.buttonStyle(.plain).padding(.vertical,8)
                        }
                    }
                    .padding(.bottom,10)
                }
            }
            Group {
                if drag.active {
                    Label(L(drag.sourceID.map{drag.canRemove($0)} == true ? "拖到这里移除":"至少保留一个指标卡片"),systemImage:"trash")
                        .font(AppTypography.caption).foregroundColor(drag.removalTarget ? .white:.red)
                        .frame(maxWidth:.infinity,minHeight:32)
                        .appBackground(drag.removalTarget ? Color.red:Color.red.opacity(0.07),in:RoundedRectangle(cornerRadius:8))
                        .appOverlay {StatusCardDragSurface(controller:drag,trash:true)}
                        .accessibilityIdentifier("statusCardRemovalZone")
                } else {footer.padding(.horizontal,12).frame(minHeight:32).modifier(NeutralPanelSurface(radius:16))}
            }.padding(.top,5)
        }.foregroundColor(Palette.primaryText).font(AppTypography.body).padding(.horizontal,16).padding(.vertical,12).frame(width:390,height:panelHeight)
            .appFlatScrollEdges().background(Palette.canvas.ignoresSafeArea())
            .id(model.language).environment(\.locale,Locale(identifier:AppLocalization.shared.resolvedLanguage)).preferredColorScheme(model.colorScheme)
            .transaction{$0.animation=nil;$0.disablesAnimations=true}
            .onDisappear{drag.end()}
            .onAppear{onResize(panelHeight)}.onChange(of:panelHeight){onResize($0)}
    }
    private func draggableCard(_ source:StatusCardSource,wide:Bool=false)->some View {
        StatusMetricCard(model:model,source:source,wide:wide,onOpen:{onNavigate(source.destination)})
            .opacity(drag.sourceID==source.id ? 0.45:1)
            .appOverlay {
                RoundedRectangle(cornerRadius:12).stroke(drag.targetID==source.id ? Palette.violet:Color.clear,lineWidth:2).allowsHitTesting(false)
            }
            .appOverlay {StatusCardDragSurface(controller:drag,id:source.id,title:source.title(model),detail:source.displayText(source.value(readings)),onOpen:{onNavigate(source.destination)})}
    }
    private func header(hasCards:Bool)->some View {
        HStack(spacing:readings.batteryRuntime == nil ? 8:4) {
            if editing {
                Text(L("显示内容")).font(.system(size:12,weight:.semibold))
                Spacer()
                Button(L("完成")){editing=false}.buttonStyle(AppChoiceButtonStyle(expanded:true))
            } else {
                if let sample=readings.snapshot,sample.limited || (0...3).contains(sample.thermalState) {
                    Button {onNavigate("optimization")} label:{
                        HStack(spacing:6) {
                            let tone=sample.thermalState>=3 ? Palette.criticalReading:(sample.needsStatusDetails ? Palette.warmReading:Palette.jade)
                            AppGlyph(sample.needsStatusDetails ? "exclamationmark.triangle.fill":"waveform.path.ecg",tint:tone,size:19)
                            Text(sample.limited ? L("系统正在限制性能"):L("热压力")+" · "+L(sample.thermalTitle))
                                .font(.system(size:12,weight:.medium)).foregroundColor(tone).lineLimit(1).minimumScaleFactor(0.8)
                        }.padding(.horizontal,10).frame(height:27).appBackground(Palette.surface,in:Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain).help(L("性能诊断"))
                }
                Spacer(minLength:4)
                if let runtime=readings.batteryRuntime {
                    BatteryRuntimeButton(runtime:runtime,compact:true) {onNavigate(MetricKind.battery.rawValue)}
                        .font(AppTypography.caption)
                    Spacer(minLength:4)
                }
                if hasCards {
                    AppChoicePicker(title:L("趋势时间范围"),selection:$model.statusMinutes,
                                    choices:[AppChoice(2,L("2 分钟")),AppChoice(5,L("5 分钟")),AppChoice(10,L("10 分钟"))])
                        .accessibilityIdentifier("statusTimeRange")
                }
            }
        }
    }
    var footer:some View {
        HStack(spacing:10) {
            Button {onNavigate("metrics")} label:{
                HStack(spacing:5) {
                    AppGlyph(ConsolePage.metrics.symbol,tint:Palette.accent,size:16)
                    Text(L("打开主窗口")).lineLimit(1).minimumScaleFactor(0.82)
                }.frame(minHeight:24).contentShape(Rectangle())
            }
                .font(.system(size:12,weight:.medium)).buttonStyle(.plain)
            Spacer(minLength:4)
            AppUpdateBadge(updates:model.updates)
            freshness
            Button {onNavigate("thermal")} label:{Image(systemName:AppSymbols.resolve("fanblades"))}
                .help(L("打开主窗口")+" · "+L("温度控制")).accessibilityLabel(L("温度控制"))
                .accessibilityIdentifier("openThermalControls")
            ClamshellStatusButton(mode:model.clamshell,busy:model.busy)
            if !editing {
                Button {editing=true} label:{Image(systemName:AppSymbols.resolve("square.and.pencil"))}
                    .help(L("编辑卡片")).accessibilityLabel(L("编辑卡片")).accessibilityIdentifier("statusEditCards")
            }
            Button(action:onSettings) {Image(systemName:AppSymbols.resolve("gearshape"))}.help(L("设置")).accessibilityLabel(L("设置"))
            Button(action:onActions) {Image(systemName:AppSymbols.resolve("ellipsis"))}.help(L("更多操作")).accessibilityLabel(L("更多操作"))
        }.buttonStyle(.borderless).appControlSize(.small).frame(minHeight:24)
    }
    var freshness:some View {
        AppTimelineView(interval:5) {context in
            let date=readings.snapshot?.date
            let stale=date.map{context.date.timeIntervalSince($0)>max(15,model.interval*3)} ?? false
            let description=date.map{L(stale ? "读数未更新":"采样时间")+" · "+DateFormatter.localizedString(from:$0,dateStyle:.none,timeStyle:.medium)} ?? L("正在读取…")
            Image(systemName:AppSymbols.resolve(stale ? "exclamationmark.circle":"waveform.path"))
                .font(.system(size:11)).foregroundColor(stale ? Palette.warmReading:Palette.secondaryText)
                .accessibilityElement(children:.ignore).accessibilityLabel(description).help(description)
        }
    }
}

struct StatusCPUContributor:View {
    @ObservedObject var observer:ProcessObserver
    let onOpen:()->Void
    static func visibleRows(_ observer:ProcessObserver)->[ObservedProcess] {guard let date=observer.sampledAt,Date().timeIntervalSince(date)<20 else{return []};return Array(observer.allRows.prefix(3))}
    var body:some View {
        let currentRows=Self.visibleRows(observer)
        if !currentRows.isEmpty {
            VStack(alignment:.leading,spacing:6) {
                HStack {Text(L("CPU 占用排行"));Spacer();Text(L("单核 100%"))}.font(.system(size:10)).foregroundColor(.secondary)
                ForEach(currentRows) {row in
                    Button(action:onOpen) {
                        HStack(spacing:6) {
                            if let icon=row.application?.icon {Image(nsImage:icon).resizable().frame(width:14,height:14)} else {Image(systemName:AppSymbols.resolve("app")).frame(width:14,height:14).foregroundColor(.secondary)}
                            Text(row.name).lineLimit(1).minimumScaleFactor(0.9);Spacer(minLength:2)
                            MetricValue(value:String(format:"%.1f",row.reading.cpu),unit:"%",size:12,unitSize:10,weight:.regular).fixedSize(horizontal:true,vertical:false)
                        }.font(.system(size:12)).foregroundColor(.primary).frame(minHeight:18).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(row.name+" · "+L("每 5 秒更新；进程 CPU 以单个核心 100% 计，多线程应用可能超过 100%。"))
                }
            }.padding(.vertical,8)
        }
    }
}
