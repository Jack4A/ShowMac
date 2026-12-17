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
        func group(_ group:ConsoleGroup)->Row {
            var help=group.pages.map{L($0.title)}.joined(separator:" · ")
            if group == .usage,let today=tokens.recordedUsage() {
                help+="\n"+L("今日 Token")+"  "+TokenFormat.compact(today.counts.total)
            }
            return .destination(id:group.rawValue,title:L(group.title),symbol:group.symbol,help:help)
        }
        func settings(_ section:PreferencesSection)->Row {
            .destination(id:section.rawValue,title:L(section.title),symbol:section.symbol,help:L(section.title))
        }
        let live=ConsolePage.metrics
        return [
            .destination(id:live.rawValue,title:L(live.title),symbol:live.symbol,help:L(live.subtitle)),
            settings(.display),.divider
        ] + ConsoleGroup.allCases.map(group) + [.footerSpace,settings(.general)]
    }
    private var selection:Binding<String?> {
        Binding(get:{
            if model.tab==1 {return navigation.preferencesSection.rawValue}
            return navigation.page.group?.rawValue ?? navigation.page.rawValue
        },set:{value in
            guard let value else{return}
            if navigation.metric != nil {navigation.metric=nil}
            if navigation.section != nil {navigation.section=nil}
            if let section=PreferencesSection(rawValue:value) {
                if navigation.preferencesSection != section {navigation.preferencesSection=section}
                if model.tab != 1 {model.tab=1}
            } else {
                let reselectedCare=model.tab==0 && navigation.page == .care && value==ConsoleGroup.maintenance.rawValue
                if model.tab != 0 {model.tab=0}
                if let group=ConsoleGroup(rawValue:value) {navigation.openGroup(group)}
                else if value==ConsolePage.metrics.rawValue {navigation.selectPage(.metrics)}
                if reselectedCare {model.care.screen = .home}
            }
        })
    }
}
