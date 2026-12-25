import SwiftUI

/// Measure the detail pane once, outside the scroll views. Pinned bars and
/// scrolling cards must agree on their edges even during a live window resize.
struct ConsoleLayout:Equatable {
    let size:CGSize
    var inset:CGFloat {min(48,max(22,(size.width*0.03).rounded()))}
    var width:CGFloat {min(2060,max(0,size.width-2*inset))}
    static let wideThreshold:CGFloat=1120
    var wide:Bool {width >= Self.wideThreshold}
    static let settingsThreshold:CGFloat=1040
    var splitSettings:Bool {
        if #available(macOS 13,*) {return width >= Self.settingsThreshold}
        return false
    }
    var sectionGap:CGFloat {wide ? 18:(short ? 12:14)}
    var settingsRowHeight:CGFloat {short ? 48:54}
    var supportsColumns:Bool {
        if #available(macOS 13,*) {return wide}
        return false
    }
    var short:Bool {size.height<810}
    var gap:CGFloat {wide ? 18:(short ? 9:12)}
    /// Extra vertical room is useful for plots, independently of column count.
    var extra:CGFloat {min(540,max(0,size.height-740))}
    var trendHeight:CGFloat {90+(extra*0.32).rounded()}
    var usageHeight:CGFloat {136+(extra*0.30).rounded()}
}

private enum ConsoleLayoutKey:EnvironmentKey {
    static let defaultValue=ConsoleLayout(size:CGSize(width:704,height:740))
}

extension EnvironmentValues {
    var consoleLayout:ConsoleLayout {
        get {self[ConsoleLayoutKey.self]}
        set {self[ConsoleLayoutKey.self]=newValue}
    }
}

private struct PageWidth:ViewModifier {
    let limit:CGFloat
    @Environment(\.consoleLayout) private var layout
    func body(content:Content)->some View {
        content.frame(maxWidth:.infinity,alignment:.leading)
            .frame(width:min(layout.width,limit)).frame(maxWidth:.infinity)
    }
}

extension View {
    func consolePageContent(limit:CGFloat = .infinity)->some View {modifier(PageWidth(limit:limit))}
}

/// Preserve child state (search, selection and open controls) as columns reflow.
struct ConsoleColumns<Content:View>:View {
    @Environment(\.consoleLayout) private var layout
    let threshold:CGFloat
    let content:Content

    init(threshold:CGFloat=ConsoleLayout.wideThreshold,@ViewBuilder content:()->Content) {
        self.threshold=threshold
        self.content=content()
    }
    @ViewBuilder var body:some View {
        if #available(macOS 13,*) {
            let stack=layout.width>=threshold
                ? AnyLayout(HStackLayout(alignment:.top,spacing:layout.gap))
                : AnyLayout(VStackLayout(alignment:.leading,spacing:14))
            stack {content}
        } else {
            VStack(alignment:.leading,spacing:14) {content}
        }
    }
}
