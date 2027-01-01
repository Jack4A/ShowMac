import AppKit
import SwiftUI
import ThermalCore

struct ConsoleShell:View {
    static let minimumWindowSize=NSSize(width:900,height:740)
    @ObservedObject var model:AppModel
    @ObservedObject var care:CareStore
    @ObservedObject var navigation:DiagnosticNavigation
    init(model:AppModel) {self.model=model;self.care=model.care;self.navigation=model.navigation}
    // Text-heavy pages keep their controls close to the content on wide displays.
    private var pageLimit:CGFloat {
        if model.tab==1 || navigation.page.group == .diagnostics {return 1080}
        if navigation.page == .macMini {return 820}
        return .infinity
    }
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
                pageHeader.modifier(GlassControls()).consolePageContent(limit:pageLimit).padding(.top,14).padding(.bottom,14)
                if monitoring {
                    DeviceTabs(monitor:model.device).consolePageContent().padding(.bottom,14)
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
                        if monitorSample && model.snapshot == nil {
                            TokenOverviewCard(model:model)
                        }
                        if model.tab==1 {
                            switch navigation.preferencesSection {
                            case .general:PreferencesPage(model:model)
                            case .display:DisplaySettingsPage(model:model)
                            }
                        }
                        else if navigation.page == .electricity {ElectricityUsagePage(model:model)}
                        else if navigation.page == .tokens {TokenDashboard(model:model)}
                        else if navigation.page == .care {CarePage(care:care,model:model)}
                        else if navigation.page == .device {
                            DevicePage(model:model,scrollToTop:{proxy.scrollTo("deviceTop",anchor:.top)}).id("deviceTop")
                        }
                        else if navigation.page == .macMini && !AppDistribution.isAppStore {
                            ClamshellModeSettings(mode:model.clamshell,busy:model.busy,showsOptions:true)
                                .frame(maxWidth:820).frame(maxWidth:.infinity)
                        }
                        else if navigation.page == .space {SpacePage(store:model.space)}
                        else if model.snapshot != nil {
                            switch navigation.page {
                            case .metrics:
                                if let metric=navigation.metric {
                                    MetricDetailView(model:model,kind:metric)
                                } else {
                                    MonitorOverview(model:model,navigation:navigation,onOpen:showMetric)
                                }
                            case .optimization:
                                PerformanceDiagnosisPage(model:model)
                            case .electricity,.tokens,.space,.care,.device,.macMini:EmptyView()
                            case .thermal:EmptyView()
                            case .sensors:EmptyView()
                            case .processes:
                                ProcessObserverPanel(observer:model.processes,onInspect:{navigation.applicationID=$0}).id(ConsoleSection.processes)
                                LoadEvidencePanel(observer:model.processes)
                            case .history:OperationHistory(model:model)
                            }
                        } else { ProgressView(L("正在读取这台 Mac 的状态…")).frame(maxWidth:.infinity,minHeight:400) }
                    }.consolePageContent(limit:pageLimit).padding(.bottom,24)
                }.id(scrollID).onReceive(navigation.$section) {section in
                    guard model.tab==0,let section else{return}
                    DispatchQueue.main.async {proxy.scrollTo(section,anchor:.top)}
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
        if model.tab==1 {return "settings-"+navigation.preferencesSection.rawValue}
        // Switching network direction keeps the selected chart range.
        if navigation.page == .care {return "care-"+care.screen.title}
        if navigation.metric?.isNetwork==true {return "network"}
        return navigation.metric?.rawValue ?? navigation.page.rawValue
    }
    private var pageTitle:String {
        if model.tab==1 {return navigation.preferencesSection.title}
        if navigation.page == .care {return care.screen.title}
        if navigation.metric?.isNetwork==true {return "网速"}
        if navigation.metric == .power {return ElectricitySource.system.title}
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
            if model.tab==0,let group=navigation.page.group,
               navigation.page != .care || care.screen == .home {
                ConsolePageTabs(group:group,navigation:navigation)
            } else {
                Text(L(pageTitle))
                    .modifier(ConsoleHeading())
                    .fixedSize(horizontal:true,vertical:false)
            }
            if model.tab==1 {
                Spacer(minLength:4)
                switch navigation.preferencesSection {
                case .general:
                    Button {navigation.preferencesSection = .display} label:{
                        Label(L(PreferencesSection.display.title),systemImage:AppSymbols.resolve(PreferencesSection.display.symbol))
                    }.buttonStyle(AppChoiceButtonStyle()).accessibilityIdentifier("openDisplaySettings")
                case .display:
                    Button {model.statusMenuRequested?()} label:{
                        Label(L("查看状态面板"),systemImage:"arrow.up.right")
                    }.buttonStyle(AppChoiceButtonStyle()).accessibilityIdentifier("previewStatusPanel")
                }
            } else if monitorSample {
                Spacer(minLength:0)
                MonitorStatus(readings:model.readings,warningsEnabled:model.menuCPUWarnings,onBattery:{showMetric(.battery)}) {
                    navigation.page = .thermal
                }
                MonitorThermalControls(model:model,readings:model.readings,expanded:$navigation.showTemperatureTrend)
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
            } else {
                Spacer(minLength:0)
            }
        }
    }
    func showMetric(_ kind:MetricKind) {
        navigation.showMetric(kind)
        if let sensor=kind.sensor {model.timeline.sensor=sensor}
    }
}

private struct ConsoleNavigation<Sidebar:View,Detail:View>:View {
    let sidebar:Sidebar
    let detail:Detail
    init(@ViewBuilder sidebar:()->Sidebar,@ViewBuilder detail:()->Detail) {self.sidebar=sidebar();self.detail=detail()}
    var body:some View {
        HStack(spacing:0) {
            sidebar
            GeometryReader {pane in
                detail.environment(\.consoleLayout,ConsoleLayout(size:pane.size))
            }.frame(minWidth:620,maxWidth:.infinity,maxHeight:.infinity)
        }
    }
}

private struct OperationHistory:View {
    @ObservedObject var model:AppModel
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                ToolSection(title:"最近的操作",symbol:ConsolePage.history.symbol)
                Spacer()
                Button {model.exportCSV()} label:{
                    Label(L("导出采样"),systemImage:AppSymbols.resolve("square.and.arrow.up"))
                }.buttonStyle(AppChoiceButtonStyle())
            }
            Divider().opacity(0.5)
            if model.events.isEmpty {
                EmptyPanelContent(symbol:"clock",title:"暂无操作记录")
            } else {
                ForEach(model.events.prefix(20)) {event in
                    if event.id != model.events.first?.id {Divider().opacity(0.45)}
                    HStack(alignment:.top,spacing:10) {
                        AppGlyph(event.warning ? "exclamationmark.circle.fill":"checkmark.circle.fill",
                                 tint:event.warning ? Palette.warmReading:Palette.jade,size:18)
                        VStack(alignment:.leading,spacing:4) {
                            Text(L(event.title)).font(AppTypography.body.weight(.medium))
                            if !event.detail.isEmpty {
                                Text(L(event.detail)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                                    .fixedSize(horizontal:false,vertical:true).appTextSelection()
                            }
                        }
                        Spacer(minLength:6)
                        Text(DateFormatter.localizedString(from:event.date,dateStyle:.short,timeStyle:.medium))
                            .font(AppTypography.caption).foregroundColor(Palette.secondaryText).appMonospacedDigit().fixedSize()
                    }
                }
            }
        }.subtlePanel(padding:18)
    }
}

/// Keep primary navigation in the title row. Device filters remain a separate control.
private struct ConsolePageTabs:View {
    let group:ConsoleGroup
    @ObservedObject var navigation:DiagnosticNavigation
    @State private var hovered:ConsolePage?
    @Environment(\.consoleLayout) private var layout

    var body:some View {
        HStack(spacing:2) {
            ForEach(group.pages) {page in
                let selected=navigation.page==page
                Button {navigation.selectPage(page)} label:{
                    HStack(spacing:6) {
                        AppGlyph(page.symbol,tint:selected ? Palette.accent:Palette.secondaryText,size:18)
                        Text(L(page.title)).font(.system(size:layout.wide ? 14:13,weight:selected ? .semibold:.medium))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }.padding(.horizontal,layout.width<760 ? 10:14).frame(minHeight:30)
                        .modifier(SegmentSurface(selected:selected,hovered:hovered==page))
                }.buttonStyle(.plain)
                    .onHover {inside in hovered=inside ? page:nil}
                    .help(L(page.subtitle))
                    .accessibilityIdentifier("consolePage."+page.rawValue)
                    .accessibilityAddTraits(selected ? .isSelected:[])
            }
        }.padding(3).modifier(SegmentBar())
            .accessibilityElement(children:.contain).accessibilityLabel(L(group.title))
            .accessibilityIdentifier(group == .diagnostics ? "diagnosticPages":group.rawValue+"Pages")
            .onMoveCommand {direction in
                guard let index=group.pages.firstIndex(of:navigation.page) else{return}
                let step=direction == .left || direction == .up ? -1:1
                navigation.selectPage(group.pages[(index+step+group.pages.count)%group.pages.count])
            }
    }
}
