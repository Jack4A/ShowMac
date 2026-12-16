import AppKit
import SwiftUI
import ThermalCore

struct ConsoleShell:View {
    static let minimumWindowSize=NSSize(width:900,height:740)
    @ObservedObject var model:AppModel
    @ObservedObject var care:CareStore
    @ObservedObject var navigation:DiagnosticNavigation
    init(model:AppModel) {self.model=model;self.care=model.care;self.navigation=model.navigation}
    private var monitorSample:Bool {model.tab==0 && navigation.page == .metrics && navigation.metric==nil}
    private var monitoring:Bool {model.tab==0 && navigation.page == .device}
    var body:some View {
        Group {
            if monitoring && navigation.dashboard {LiveDashboard(model:model)}
            else {console}
        }.onAppear{model.device.setActive(monitoring)}
            .onChange(of:monitoring){model.device.setActive($0)}
            .onDisappear{model.device.setActive(false)}
    }
    private var console:some View {
        ConsoleNavigation {
            ConsoleSidebar(model:model)
        } detail: {
            VStack(spacing:0) {
                pageHeader.modifier(GlassControls()).consolePageContent().padding(.top,14).padding(.bottom,14)
                if monitoring {
                    DeviceTabs(monitor:model.device).consolePageContent().padding(.bottom,14)
                }
                if model.tab==0,navigation.page.isDiagnostic {
                    AppSegmentedPicker(title:L("诊断与记录"),selection:navigation.page,
                        choices:ConsolePage.diagnosticPages.map{AppChoice($0,L($0.title),help:L($0.subtitle))},
                        expands:true,onSelect:navigation.selectDiagnosticPage)
                        .accessibilityIdentifier("diagnosticPages")
                        .consolePageContent().padding(.bottom,14)
                }
                if model.noticeVisible,(model.messageIsError || (model.tab==0 && navigation.page != .thermal)) {OperationNotice(model:model).consolePageContent().padding(.bottom,12)}
                if model.tab==0,navigation.page == .thermal {
                    FanControlPage(model:model)
                } else if model.tab==0,navigation.page == .sensors {
                    SensorInventoryPage(model:model,readings:model.readings,history:model.sensorHistory).consolePageContent().padding(.bottom,24)
                } else {
                ScrollViewReader { proxy in
                ScrollView(showsIndicators:false) {
                    VStack(alignment:.leading,spacing:monitorSample ? 12:14) {
                        if monitorSample {
                            TokenOverviewCard(model:model)
                        }
                        if model.tab==1 { PreferencesPage(model:model) }
                        else if navigation.page == .electricity {ElectricityUsagePage(model:model)}
                        else if navigation.page == .tokens {TokenDashboard(model:model)}
                        else if navigation.page == .care {CarePage(care:care,model:model)}
                        else if navigation.page == .device {
                            DevicePage(model:model,scrollToTop:{proxy.scrollTo("deviceTop",anchor:.top)}).id("deviceTop")
                        }
                        else if navigation.page == .space {SpacePage(store:model.space)}
                        else if model.snapshot != nil {
                            switch navigation.page {
                            case .metrics:
                                if let metric=navigation.metric {
                                    MetricDetailView(model:model,kind:metric)
                                } else {
                                    MetricsDashboard(model:model,onOpen:showMetric)
                                    OverviewTrends(model:model,expanded:navigation.showTemperatureTrend,onOpen:showMetric)
                                    ThermalOverview(model:model,readings:model.readings,showTrend:$navigation.showTemperatureTrend,onOpen:showMetric)
                                        .id(ConsoleSection.temperature)
                                    OverviewRecommendations(store:model.diagnostics,readings:model.readings,onAction:model.follow,onReview:{navigation.go(.findings)})
                                    LiveThermalDetails(readings:model.readings)
                                    NetworkOverview(readings:model.readings,history:model.metricHistory,onOpen:showMetric)
                                }
                            case .optimization:
                                PerformanceDiagnosisPage(model:model)
                            case .electricity,.tokens,.space,.care,.device:EmptyView()
                            case .thermal:EmptyView()
                            case .sensors:EmptyView()
                            case .processes:
                                ProcessObserverPanel(observer:model.processes,onInspect:{navigation.applicationID=$0}).id(ConsoleSection.processes)
                                LoadEvidencePanel(observer:model.processes)
                            case .history:
                                VStack(alignment:.leading,spacing:14) {
                                    HStack {
                                        if model.events.isEmpty {Text(L("暂无操作记录")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)}
                                        else {Text(L("最近的操作")).font(AppTypography.section)}
                                        Spacer()
                                        Button(L("导出采样")) {model.exportCSV()}.buttonStyle(.borderless)
                                    }
                                    ForEach(model.events.prefix(20)) {event in
                                        HStack(alignment:.top,spacing:12) {
                                            Image(systemName:AppSymbols.resolve(event.warning ? "exclamationmark.circle":"checkmark.circle")).foregroundColor(event.warning ? Color.orange:Palette.violet)
                                            VStack(alignment:.leading,spacing:5) {
                                                Text(L(event.title)).font(.callout)
                                                if !event.detail.isEmpty {Text(L(event.detail)).font(AppTypography.caption).foregroundColor(Palette.secondaryText).appTextSelection()}
                                            }
                                            Spacer()
                                            Text(DateFormatter.localizedString(from:event.date,dateStyle:.short,timeStyle:.medium)).font(.system(size:12)).foregroundColor(Palette.secondaryText).appMonospacedDigit()
                                        }.padding(.vertical,6)
                                    }
                                }.subtlePanel()
                            }
                        } else { ProgressView(L("正在读取这台 Mac 的状态…")).frame(maxWidth:.infinity,minHeight:400) }
                    }.consolePageContent().padding(.bottom,24)
                }.id(scrollID).onReceive(navigation.$section) {section in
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
                if model.tab==0,navigation.page == .space {
                    SpaceCleanupBar(store:model.space)
                } else if model.tab==0,navigation.page == .care {
                    CareCleanupBar(care:care)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
            .appBackground {MonitorCanvas()}
            .appHideToolbarBackground()
            .foregroundColor(Palette.primaryText).font(AppTypography.body).id(model.language).environment(\.locale,Locale(identifier:AppLocalization.shared.resolvedLanguage)).preferredColorScheme(model.colorScheme).frame(minWidth:900,minHeight:700).transaction { $0.animation=nil;$0.disablesAnimations=true }
            .sheet(isPresented:Binding(get:{navigation.applicationID != nil},set:{if !$0{navigation.applicationID=nil}})) {
                ApplicationReviewSheet(observer:model.processes,groupID:navigation.applicationID ?? "",onClose:{navigation.applicationID=nil}).preferredColorScheme(model.colorScheme)
            }
            .sheet(isPresented:$navigation.showWakeRequests) {
                SleepRequestsSheet(optimizer:model.optimization,onInspect:model.processes.openActivityMonitor,onClose:{navigation.showWakeRequests=false}).preferredColorScheme(model.colorScheme)
            }

    }
    private var scrollID:String {
        if model.tab==1 {return "settings"}
        // Switching network direction keeps the selected chart range.
        if navigation.page == .care {return "care-"+care.screen.title}
        if navigation.metric?.isNetwork==true {return "network"}
        return navigation.metric?.rawValue ?? navigation.page.rawValue
    }
    private var pageTitle:String {
        if model.tab==1 {return "设置"}
        if navigation.page == .care {return care.screen.title}
        if navigation.page.isDiagnostic {return "诊断与记录"}
        if navigation.metric?.isNetwork==true {return "网速"}
        return navigation.metric?.title ?? navigation.page.title
    }
    private var pageHeader:some View {
        HStack(spacing:14) {
            if model.tab==0,navigation.metric != nil {
                AppIconButton(title:L("返回实时监测"),symbol:"chevron.left"){navigation.metric=nil}
                    .keyboardShortcut("[",modifiers:.command)
                    .accessibilityIdentifier("backToOverview")
            }
            if model.tab==0,navigation.page == .care,care.screen != .home {
                AppIconButton(title:L("系统维护"),symbol:"chevron.left"){care.screen = .home}.keyboardShortcut("[",modifiers:.command)
            }
            Text(L(pageTitle))
                .font(.system(size:20,weight:.semibold)).accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal:true,vertical:false)
            if monitorSample {
                Spacer(minLength:0)
                MonitorStatus(readings:model.readings,warningsEnabled:model.menuCPUWarnings) {
                    navigation.page = .thermal
                }
            } else if model.tab==0,navigation.metric?.isNetwork==true {
                Spacer(minLength:4)
                NetworkPinMenu(model:model)
            } else if model.tab==0,navigation.page == .tokens {
                Spacer(minLength:4)
                TokenToolbar(model:model)
            } else if monitoring {
                Spacer(minLength:4)
                Button {navigation.dashboard=true} label:{Label(L("监控大屏"),systemImage:"rectangle.expand.vertical")}
                    .buttonStyle(AppChoiceButtonStyle())
            } else if model.tab==0,navigation.page == .care {
                Spacer(minLength:4)
                CareToolbar(care:care)
            } else if model.tab==0,navigation.page == .space {
                Spacer(minLength:4)
                SpaceToolbar(store:model.space)
            } else if model.tab==0,navigation.page == .electricity {
                Spacer(minLength:4)
                ElectricitySourcePicker(store:model.electricity)
            } else if model.tab==0,navigation.page == .sensors {
                Spacer(minLength:4)
                SensorTimestamp(readings:model.readings)
            } else if model.tab==0,navigation.page == .thermal {
                Spacer(minLength:4)
                Button {navigation.page = .sensors} label:{
                    Label(L("查看传感器"),systemImage:AppSymbols.resolve("sensor"))
                }.buttonStyle(AppChoiceButtonStyle())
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
        self.frame(maxWidth:1120,alignment:.leading).padding(.horizontal,24)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct ConsoleNavigation<Sidebar:View,Detail:View>:View {
    let sidebar:Sidebar
    let detail:Detail
    init(@ViewBuilder sidebar:()->Sidebar,@ViewBuilder detail:()->Detail) {self.sidebar=sidebar();self.detail=detail()}
    var body:some View {
        HStack(spacing:0) {
            sidebar
            detail.frame(minWidth:620,maxWidth:.infinity,maxHeight:.infinity)
        }
    }
}
