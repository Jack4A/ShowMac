import SwiftUI
import ThermalCore

/// A native source list with stable app-owned surfaces on every supported OS.
struct ConsoleSidebar:View {
    static let width:CGFloat=208
    static let collapsedWidth:CGFloat=80
    @State private var toggleHovered=false
    @ObservedObject var model:AppModel
    @ObservedObject var navigation:DiagnosticNavigation
    @ObservedObject private var tokens:TokenUsageStore
    @Environment(\.colorScheme) private var scheme
    init(model:AppModel) {
        self.model=model;navigation=model.navigation
        tokens=model.tokens
    }

    var body:some View {
        let collapsed=model.sidebarCollapsed
        VStack(spacing:0) {
            header(collapsed:collapsed)
            GeometryReader {pane in
                SidebarNavigationTable(rows:rows,selection:selection,dark:scheme == .dark,
                    height:pane.size.height,collapsed:collapsed,history:model.metricHistory)
                    .accessibilityLabel(L("主导航"))
            }
        }
        .padding(.bottom,12)
        .frame(width:collapsed ? Self.collapsedWidth:Self.width).frame(maxHeight:.infinity)
        .appBackground {ConsoleSidebarBackdrop()}
    }

    private func header(collapsed:Bool)->some View {
        let label=L(collapsed ? "展开侧边栏":"收起侧边栏")
        return HStack(spacing:7) {
            if !collapsed {
                if let icon=AppInfo.icon {
                    Image(nsImage:icon).resizable().aspectRatio(contentMode:.fit)
                        .frame(width:30,height:30).accessibilityHidden(true)
                }
                Text("ShowMac").font(.system(size:16,weight:.semibold)).fixedSize()
                Spacer(minLength:0)
            }
            Button {model.sidebarCollapsed.toggle()} label:{
                Image(systemName:"sidebar.left")
                    .font(.system(size:16,weight:.medium))
                    .foregroundColor(toggleHovered ? Palette.primaryText:Palette.secondaryText)
                    .frame(width:32,height:30)
                    .appBackground(toggleHovered ? Palette.border.opacity(0.48):.clear,in:RoundedRectangle(cornerRadius:8))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .keyboardShortcut("s",modifiers:[.command,.control])
                .onHover{toggleHovered=$0}
                .help(label+"  ⌃⌘S").accessibilityLabel(label).accessibilityIdentifier("toggleSidebar")
        }.padding(.horizontal,16).frame(maxWidth:.infinity,minHeight:56)
    }
    private var rows:[SidebarNavigationTable.Row] {
        typealias Row=SidebarNavigationTable.Row
        func page(_ page:ConsolePage)->Row {
            .destination(id:page.rawValue,title:L(page.title),symbol:page.symbol,help:tooltip(page))
        }
        func settings(_ section:PreferencesSection)->Row {
            .destination(id:section.rawValue,title:L(section.title),symbol:section.symbol,help:L(section.title))
        }
        return [
            page(.metrics),settings(.display),
            .heading(L("用量")),page(.tokens),page(.electricity),
            .heading(L("硬件")),page(.device),page(.sensors),page(.thermal),
            .heading(L("系统工具")),page(.care),page(.space),
            .destination(id:"diagnostics",title:L("诊断与记录"),symbol:ConsolePage.optimization.symbol,
                         help:ConsolePage.diagnosticPages.map{L($0.title)}.joined(separator:" · ")),
            .footerSpace,settings(.general)
        ]
    }
    private func tooltip(_ page:ConsolePage)->String {
        guard page == .tokens,let today=tokens.recordedUsage() else{return L(page.subtitle)}
        return L("今日 Token")+"  "+TokenFormat.compact(today.counts.total)+" · "+L(page.subtitle)
    }
    private var selection:Binding<String?> {
        Binding(get:{model.tab==1 ? navigation.preferencesSection.rawValue:(navigation.page.isDiagnostic ? "diagnostics":navigation.page.rawValue)},set:{value in
            guard let value else{return}
            if navigation.metric != nil {navigation.metric=nil}
            if navigation.section != nil {navigation.section=nil}
            if let section=PreferencesSection(rawValue:value) {
                if navigation.preferencesSection != section {navigation.preferencesSection=section}
                if model.tab != 1 {model.tab=1}
            } else if value=="diagnostics" {
                if model.tab != 0 {model.tab=0}
                navigation.selectDiagnosticPage(navigation.lastDiagnosticPage)
            } else if let page=ConsolePage(rawValue:value) {
                if model.tab != 0 {model.tab=0}
                if navigation.page != page {navigation.page=page}
                else if page == .care {model.care.screen = .home}
            }
        })
    }
}
