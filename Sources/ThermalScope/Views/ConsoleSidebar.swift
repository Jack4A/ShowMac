import SwiftUI

/// A native source list with stable app-owned surfaces on every supported OS.
struct ConsoleSidebar:View {
    static let width:CGFloat=196
    @ObservedObject var model:AppModel
    @ObservedObject var navigation:DiagnosticNavigation
    @Environment(\.colorScheme) private var scheme
    init(model:AppModel){self.model=model;self.navigation=model.navigation}

    var body:some View {
        SidebarNavigationTable(items:items,selection:selection,dark:scheme == .dark)
            .accessibilityLabel(L("主导航"))
            .padding(.bottom,12)
            .frame(width:Self.width).frame(maxHeight:.infinity)
    }
    private var items:[SidebarNavigationTable.Item] {
        let symbols:[ConsolePage:String]=[.metrics:"waveform.path.ecg.rectangle.fill",.sensors:"sensor.fill",.thermal:"thermometer.sun.fill"]
        let pages:[ConsolePage]=[.metrics,.tokens,.electricity,.sensors,.thermal]
        return pages.map {page in
            SidebarNavigationTable.Item(id:page.rawValue,title:L(page.title),symbol:symbols[page] ?? page.symbol,help:L(page.subtitle))
        }+[
            SidebarNavigationTable.Item(id:"diagnostics",title:L("诊断与记录"),symbol:"stethoscope",help:ConsolePage.diagnosticPages.map{L($0.title)}.joined(separator:" · ")),
            SidebarNavigationTable.Item(id:"preferences",title:L("设置"),symbol:"gearshape.fill",help:L("设置"))
        ]
    }
    private var selection:Binding<String?> {
        Binding(get:{model.tab==1 ? "preferences":(navigation.page.isDiagnostic ? "diagnostics":navigation.page.rawValue)},set:{value in
            guard let value else{return}
            if navigation.metric != nil {navigation.metric=nil}
            if navigation.section != nil {navigation.section=nil}
            if value=="preferences" {if model.tab != 1 {navigation.preferencesSection = .general;model.tab=1}}
            else if value=="diagnostics" {
                if model.tab != 0 {model.tab=0}
                navigation.selectDiagnosticPage(navigation.lastDiagnosticPage)
            } else if let page=ConsolePage(rawValue:value) {
                if model.tab != 0 {model.tab=0}
                if navigation.page != page {navigation.page=page}
            }
        })
    }
}
