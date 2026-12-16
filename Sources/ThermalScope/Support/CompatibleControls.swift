import AppKit
import SwiftUI

/// Centralize the material policy for the console, popover and custom controls.
/// Availability checks stay at API call sites so older deployment targets still link.
struct GlassPreference:DynamicProperty {
    @Environment(\.accessibilityReduceTransparency) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    var enabled:Bool {Self.supports(reduced:reduced,highContrast:contrast == .increased)}
    static func supports(reduced:Bool,highContrast:Bool)->Bool {
        if #available(macOS 26,*) {return !PlatformUI.classic && !reduced && !highContrast}
        return false
    }
}

struct GlassControls:ViewModifier {
    private var glass=GlassPreference()
    @ViewBuilder func body(content:Content)->some View {
        if #available(macOS 26,*),glass.enabled {
            GlassEffectContainer(spacing:4) {content}
        } else {content}
    }
}

/// Keep standard controls neutral and tint only active or primary actions.
struct GlassCapsule:ViewModifier {
    let tint:Color?
    let interactive:Bool
    let active:Bool
    private var glass=GlassPreference()
    @Environment(\.isEnabled) private var enabled

    init(tint:Color?=nil,interactive:Bool=true,active:Bool=false) {
        self.tint=tint
        self.interactive=interactive
        self.active=active
    }

    @ViewBuilder func body(content:Content)->some View {
        if #available(macOS 26,*),glass.enabled {
            let fill=tint ?? (active ? Palette.violet.opacity(0.12):Color.primary.opacity(0.045))
            content.appBackground(fill,in:Capsule())
                .glassEffect(.regular.interactive(interactive && enabled),in:Capsule())
        } else {content.appBackground(tint ?? Palette.inset,in:Capsule())}
    }
}

/// A single pane for related controls. Segments and hover highlights are ordinary fills.
struct GlassBar:ViewModifier {
    private var glass=GlassPreference()
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func body(content:Content)->some View {
        if #available(macOS 26,*),glass.enabled {
            content.modifier(GlassCapsule(interactive:false))
        } else {
            content.appBackground(Palette.inset,in:Capsule())
                .appOverlay {
                    Capsule().strokeBorder(contrast == .increased ? Palette.secondaryText:Palette.border,
                                           lineWidth:contrast == .increased ? 1:0.5).allowsHitTesting(false)
                }
        }
    }
}

private struct GroupedActionKey:EnvironmentKey {
    static let defaultValue=false
}
private extension EnvironmentValues {
    var groupedAction:Bool {
        get {self[GroupedActionKey.self]}
        set {self[GroupedActionKey.self]=newValue}
    }
}

/// Related actions share a single material, but retain individual hit targets.
struct AppActionGroup<Content:View>:View {
    @ViewBuilder let content:()->Content
    var body:some View {
        HStack(spacing:2,content:content)
            .padding(.horizontal,3)
            .environment(\.groupedAction,true)
            .modifier(AppControlSurface())
    }
}

struct AppIconButton:View {
    let title:String
    let symbol:String
    let action:()->Void
    @Environment(\.groupedAction) private var grouped
    @Environment(\.isEnabled) private var enabled
    @State private var hovered=false

    var body:some View {
        let button=Button(action:action) {
            Image(systemName:AppSymbols.resolve(symbol)).font(.system(size:13,weight:.semibold))
                .frame(width:28,height:28).contentShape(Circle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
        if grouped {
            button.appBackground(hovered && enabled ? Palette.violet.opacity(0.13):Color.clear,in:Circle())
                .onHover{hovered=$0}
        } else {
            button.modifier(AppControlSurface())
        }
    }
}

struct AppControlSurface:ViewModifier {
    private var glass=GlassPreference()
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled
    @State private var hovered=false
    let active:Bool

    init(active:Bool=false) { self.active=active }

    @ViewBuilder func body(content:Content)->some View {
        if #available(macOS 26,*),glass.enabled {
            content.foregroundColor(active ? Palette.violet:Palette.primaryText)
                .modifier(GlassCapsule(active:active))
        } else {
            content.foregroundColor(active ? Palette.violet:Palette.primaryText)
                .appBackground(active || hovered ? Palette.controlHover:Palette.controlBackground,in:Capsule())
                .appOverlay {Capsule().stroke(contrast == .increased ? Palette.secondaryText:Palette.controlBorder,lineWidth:contrast == .increased ? 1:0.5).allowsHitTesting(false)}
                .onHover{hovered=$0 && enabled}
        }
    }
}

/// Keep system controls on Big Sur, and use the richer native APIs when present.
struct AppNativeButtonStyle: PrimitiveButtonStyle {
    var prominent = false
    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if #available(macOS 12,*),!PlatformUI.classic {
            if prominent { Button(configuration).buttonStyle(.borderedProminent) }
            else { Button(configuration).buttonStyle(.bordered) }
        } else { Button(configuration).buttonStyle(DefaultButtonStyle()) }
    }
}

extension View {
    @ViewBuilder func appHideScrollIndicators() -> some View {
        if #available(macOS 13,*),!PlatformUI.classic { scrollIndicators(.hidden) }
        else { background(ScrollIndicatorHider()) }
    }
    func appMonospacedDigit() -> some View { modifier(AppMonospacedDigits()) }
    func appBackground<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
        background(content(), alignment: alignment)
    }
    func appBackground<S: Shape>(_ color: Color, in shape: S) -> some View { background(shape.fill(color)) }
    func appOverlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
        overlay(content(), alignment: alignment)
    }
    func appMask<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View {
        mask(content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment))
    }
    @ViewBuilder func appTextSelection() -> some View {
        if #available(macOS 12,*),!PlatformUI.classic { textSelection(.enabled) } else { self }
    }
    @ViewBuilder func appControlSize(_ size: ControlSize) -> some View {
        if #available(macOS 12,*),!PlatformUI.classic { controlSize(size) } else { self }
    }
    @ViewBuilder func appGroupedForm() -> some View {
        if #available(macOS 13,*),!PlatformUI.classic { formStyle(.grouped) } else { self }
    }
    @ViewBuilder func appHideToolbarBackground() -> some View {
        if #available(macOS 13,*),!PlatformUI.classic { toolbarBackground(.hidden, for: .windowToolbar) } else { self }
    }
}

private struct ScrollIndicatorHider: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.hideIndicators() }
    final class Probe: NSView {
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); hideIndicators() }
        func hideIndicators() {
            DispatchQueue.main.async { [weak self] in
                var parent=self?.superview
                for _ in 0..<6 {
                    guard let view=parent else{return}
                    if let scroll=view as? NSScrollView {
                        scroll.hasVerticalScroller=false;scroll.hasHorizontalScroller=false;return
                    }
                    parent=view.superview
                }
            }
        }
    }
}

private struct AppMonospacedDigits: ViewModifier {
    @Environment(\.font) private var font
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 12,*),!PlatformUI.classic { content.monospacedDigit() }
        else { content.font((font ?? .body).monospacedDigit()) }
    }
}

struct AppPopoverMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover; view.blendingMode = .withinWindow; view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct AppTimelineContext { let date: Date }
struct AppTimelineView<Content: View>: View {
    let interval: TimeInterval
    let content: (AppTimelineContext) -> Content
    init(interval:TimeInterval,@ViewBuilder content:@escaping(AppTimelineContext)->Content) {
        self.interval=interval;self.content=content
    }
    @StateObject private var clock = VisibleClock()
    @ViewBuilder var body: some View {
        if #available(macOS 12,*),!PlatformUI.classic {
            TimelineView(.periodic(from: Date(), by: interval)) { context in content(AppTimelineContext(date: context.date)) }
        } else {
            content(AppTimelineContext(date: clock.date)).onAppear { clock.start(interval) }.onDisappear { clock.stop() }
        }
    }
    private final class VisibleClock: ObservableObject {
        @Published var date = Date()
        private var timer: Timer?
        func start(_ interval: TimeInterval) {
            stop(); date = Date()
            timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.date = Date() }
        }
        func stop() { timer?.invalidate(); timer = nil }
        deinit { timer?.invalidate() }
    }
}
