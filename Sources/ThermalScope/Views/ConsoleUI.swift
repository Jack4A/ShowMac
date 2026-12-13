import AppKit
import SwiftUI
import ThermalCore

struct ConsoleShell:View {
    @ObservedObject var model:AppModel
    @ObservedObject var navigation:DiagnosticNavigation
    init(model:AppModel) {self.model=model;self.navigation=model.navigation}
    @State private var diagnostics=false
    @State private var loadEvidence=false
    private var monitorSample:Bool {model.tab==0 && navigation.page == .metrics && navigation.metric==nil}
    var body:some View {
        ConsoleNavigation {
            ConsoleSidebar(model:model)
        } detail: {
            VStack(spacing:0) {
                pageHeader.consolePageContent().padding(.top,14).padding(.bottom,14)
                if model.noticeVisible,(model.messageIsError || (model.tab==0 && navigation.page != .thermal)) {OperationNotice(model:model).consolePageContent().padding(.bottom,12)}
                if model.tab==0,navigation.page == .thermal {
                    FanControlPage(model:model)
                } else if model.tab==0,navigation.page == .sensors {
                    SensorInventoryPage(model:model,readings:model.readings,history:model.sensorHistory).consolePageContent().padding(.bottom,24)
                } else {
                ScrollViewReader { proxy in
                ScrollView(showsIndicators:false) {
                    VStack(alignment:.leading,spacing:14) {
                        if model.tab==1 { PreferencesPage(model:model) }
                        else if navigation.page == .electricity {ElectricityUsagePage(model:model)}
                        else if navigation.page == .tokens {TokenDashboard(model:model)}
                        else if model.snapshot != nil {
                            switch navigation.page {
                            case .metrics:
                                if let metric=navigation.metric {
                                    MetricDetailView(model:model,kind:metric).id(metric)
                                } else {
                                    MetricsDashboard(readings:model.readings,history:model.metricHistory,onTemperature:{sensor in showMetric(sensor == .gpu ? .gpuTemperature:(sensor == .storage ? .storageTemperature:.cpuTemperature))},onControl:{showMetric(.fan)},onCPU:{showMetric(.cpuUsage)})
                                    VStack(spacing:14) {
                                        NetworkOverview(readings:model.readings,history:model.metricHistory,onOpen:showMetric)
                                        Divider().opacity(0.5)
                                        ElectricityOverviewCard(store:model.electricity,tokens:model.tokens,onOpen:{navigation.page = .electricity},onTokens:{navigation.showTokens(period:.day)})
                                    }.subtlePanel(padding:16)
                                    TemperaturePanel(timeline:model.timeline,expanded:false,initialArea:true).equatable().id(ConsoleSection.temperature)
                                    SupplementaryMetrics(readings:model.readings,onTemperature:{showMetric($0)},onMemory:{showMetric(.memory)})
                                    OverviewRecommendations(store:model.diagnostics,onAction:model.follow,onReview:{navigation.go(.findings)})
                                    AppDisclosureGroup(L("状态详情"),isExpanded:$diagnostics) {LiveThermalDetails(readings:model.readings).padding(.top,12)}
                                }
                            case .optimization:
                                PerformanceDiagnosisPage(model:model)
                            case .electricity,.tokens:EmptyView()
                            case .thermal:EmptyView()
                            case .sensors:EmptyView()
                            case .processes:
                                ProcessObserverPanel(observer:model.processes,onInspect:{navigation.applicationID=$0}).id(ConsoleSection.processes)
                                AppDisclosureGroup(L("负载依据"),isExpanded:$loadEvidence) {LoadEvidencePanel(observer:model.processes).padding(.top,12)}
                            case .history:
                                VStack(alignment:.leading,spacing:14) {
                                    HStack { Text(L("最近的操作")).font(AppTypography.section);Spacer();Button(L("导出采样")) {model.exportCSV()}.buttonStyle(.borderless) }
                                    if model.events.isEmpty { Text(L("暂无操作记录")).font(.system(size:12)).foregroundColor(Palette.secondaryText) }
                                    ForEach(model.events.prefix(20)) {event in
                                        HStack(alignment:.top,spacing:12) {
                                            Image(systemName:AppSymbols.resolve(event.warning ? "exclamationmark.circle":"checkmark.circle")).foregroundColor(event.warning ? Color.orange:Palette.violet)
                                            VStack(alignment:.leading,spacing:5) {Text(L(event.title)).font(.callout);Text(L(event.detail)).font(.system(size:12)).foregroundColor(Palette.secondaryText).appTextSelection()}
                                            Spacer()
                                            Text(DateFormatter.localizedString(from:event.date,dateStyle:.short,timeStyle:.medium)).font(.system(size:12)).foregroundColor(Palette.secondaryText).appMonospacedDigit()
                                        }.padding(.vertical,6)
                                    }
                                }.subtlePanel()
                            }
                        } else { ProgressView(L("正在读取这台 Mac 的状态…")).frame(maxWidth:.infinity,minHeight:400) }
                    }.consolePageContent().padding(.bottom,24)
                }.id(model.tab==1 ? "settings":(navigation.metric?.rawValue ?? navigation.page.rawValue)).onReceive(navigation.$section) {section in
                    guard model.tab==0,let section else{return}
                    DispatchQueue.main.async {proxy.scrollTo(section,anchor:.top)}
                }
                .onReceive(navigation.$preferencesSection) {section in
                    guard model.tab==1 else{return}
                    DispatchQueue.main.async {proxy.scrollTo(section,anchor:.top)}
                }
                .onAppear {
                    if model.tab==1 {DispatchQueue.main.async {proxy.scrollTo(navigation.preferencesSection,anchor:.top)}}
                }
                }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
                .modifier(ConsoleDetailCorners())
                .environment(\.neutralPanels,monitorSample)
                .toolbar {
                    ToolbarItem(placement:.navigation) {
                        if model.tab==0,navigation.metric != nil {
                            Button {navigation.metric=nil;navigation.page = .metrics} label:{Label(L("返回实时监测"),systemImage:AppSymbols.resolve("chevron.left"))}
                                .accessibilityIdentifier("backToOverview")
                        }
                    }
                }
        }
            .appBackground {ConsoleWindowBackdrop()}
            .appHideToolbarBackground()
            .foregroundColor(Palette.primaryText).font(AppTypography.body).id(model.language).environment(\.locale,Locale(identifier:AppLocalization.shared.resolvedLanguage)).preferredColorScheme(model.colorScheme).frame(minWidth:900,minHeight:700).transaction { $0.animation=nil;$0.disablesAnimations=true }
            .sheet(isPresented:Binding(get:{navigation.applicationID != nil},set:{if !$0{navigation.applicationID=nil}})) {
                ApplicationReviewSheet(observer:model.processes,groupID:navigation.applicationID ?? "",onClose:{navigation.applicationID=nil}).preferredColorScheme(model.colorScheme)
            }
            .sheet(isPresented:$navigation.showWakeRequests) {
                SleepRequestsSheet(optimizer:model.optimization,onInspect:model.processes.openActivityMonitor,onClose:{navigation.showWakeRequests=false}).preferredColorScheme(model.colorScheme)
            }

    }
    private var pageHeader:some View {
        HStack(spacing:14) {
            Text(L(model.tab == 1 ? "设置":navigation.metric?.title ?? navigation.page.title))
                .font(.system(size:20,weight:.semibold)).accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal:true,vertical:false)
            if monitorSample {
                Spacer(minLength:0)
                MonitorStatus(readings:model.readings,mode:model.coolingStatus) {
                    navigation.page = .thermal
                }
            } else if model.tab==0,navigation.page == .tokens {
                Spacer(minLength:4)
                TokenToolbar(model:model)
            } else if model.tab==0,navigation.page == .electricity {
                Spacer(minLength:4)
                ElectricitySourcePicker(store:model.electricity)
            } else if model.tab==0,navigation.page == .thermal,AppDistribution.isAppStore {
                Text(L(AppDistribution.monitoringOnlyMessage)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
        }
    }
    func showMetric(_ kind:MetricKind) {
        navigation.showMetric(kind)
        if let sensor=kind.sensor {model.timeline.sensor=sensor}
    }
}

extension View {
    /// Shared reading width and leading edge for all main pages; wide windows stay readable.
    func consolePageContent()->some View {
        self.frame(maxWidth:1120,alignment:.leading).padding(.horizontal,28)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct ConsoleNavigation<Sidebar:View,Detail:View>:View {
    let sidebar:Sidebar
    let detail:Detail
    init(@ViewBuilder sidebar:()->Sidebar,@ViewBuilder detail:()->Detail) {self.sidebar=sidebar();self.detail=detail()}
    var body:some View {
        HStack(spacing:0) {
            sidebar.frame(width:220).frame(maxHeight:.infinity)
            detail.frame(minWidth:620,maxWidth:.infinity,maxHeight:.infinity)
        }
    }
}
