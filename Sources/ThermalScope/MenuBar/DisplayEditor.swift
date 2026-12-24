import AppKit
import SwiftUI

extension ConsoleLayout {
    // Fit the actual preview beside at least one column of draggable readings.
    static let displayEditorThreshold:CGFloat=636
    var splitDisplayEditor:Bool {
        if #available(macOS 13,*) {return width>=Self.displayEditorThreshold}
        return false
    }
    var compactDisplayLibrary:Bool {splitDisplayEditor && width<820}
}

enum DisplayDestination:String,CaseIterable {
    case menu, panel, widgets
    var title:String {
        switch self {
        case .menu:return "状态栏"
        case .panel:return "弹窗卡片"
        case .widgets:
            if #available(macOS 14,*) {return "桌面小组件"}
            return "通知中心"
        }
    }
    var symbol:String {
        switch self {
        case .menu:return "menubar.rectangle"
        case .panel:return "rectangle.grid.2x2"
        case .widgets:return "square.grid.2x2"
        }
    }
}

/// Keep hit testing on the committed layout. Only the visual layer moves while
/// the pointer is down, so the target cannot jump out from under the pointer.
enum DisplayLanding:Equatable {
    case first, item(String), end, remove
}

struct DisplayProposal:Equatable {
    var token:String
    var landing:DisplayLanding?
}

@MainActor final class DisplayTransfer:ObservableObject {
    @Published private(set) var drag:DisplayProposal?
    fileprivate let targets=NSHashTable<DisplayDropView>.weakObjects()

    func preview(_ next:DisplayProposal?) {
        if next != drag {drag=next}
    }

    fileprivate func target(at point:NSPoint,in window:NSWindow,token:String)->DisplayDropView? {
        // Bridge the small gaps between cards. Exact hits beat nearby targets,
        // and a reading wins over the empty background of its parent widget.
        var best:DisplayDropView?
        var distance:CGFloat=9,area:CGFloat = .infinity
        for view in targets.allObjects where view.window === window && !view.isHiddenOrHasHiddenAncestor {
            let box=view.visibleRect.intersection(view.bounds)
            guard !box.isEmpty,view.accepts(token) else{continue}
            let p=view.convert(point,from:nil)
            let d=hypot(max(0,box.minX-p.x,p.x-box.maxX),max(0,box.minY-p.y,p.y-box.maxY))
            guard d<distance || (d==distance && box.width*box.height<area) else{continue}
            if d>0 && (d>7 || view.landing == .remove) {continue}
            best=view;distance=d;area=box.width*box.height
        }
        return best
    }
}

private final class DisplayDropView:NSView {
    var landing:DisplayLanding = .end
    var accepts:(String)->Bool = {_ in true}
    var perform:((String)->Void)?
    override func hitTest(_ point:NSPoint)->NSView? {nil}
}

private struct DisplayDrop:NSViewRepresentable {
    let transfer:DisplayTransfer
    let landing:DisplayLanding
    let accepts:(String)->Bool
    let action:(String)->Void
    func makeNSView(context:Context)->DisplayDropView {
        let view=DisplayDropView()
        view.setAccessibilityElement(false)
        transfer.targets.add(view)
        return view
    }
    func updateNSView(_ view:DisplayDropView,context:Context) {
        view.landing=landing
        view.accepts=accepts
        view.perform=action
    }
}

enum DisplayIntent {
    case add, move, replace
    func feedback(_ landing:DisplayLanding?) -> (String,String)? {
        guard let landing else{return nil}
        if landing == .remove {return ("trash","松开移除")}
        if self == .move {return ("arrow.left.arrow.right","松开移动")}
        if self == .replace,case .item=landing {return ("arrow.triangle.2.circlepath","松开替换")}
        return ("plus","松开添加")
    }
}

private struct LiftedReading:View {
    let symbol:String
    let title:String
    let feedback:(String,String)?
    var body:some View {
        HStack(spacing:7) {
            AppGlyph(symbol,tint:Palette.accent,size:18)
            Text(title).lineLimit(1).truncationMode(.middle).frame(maxWidth:148)
                .fixedSize(horizontal:true,vertical:false)
            if let feedback {
                Label(L(feedback.1),systemImage:AppSymbols.resolve(feedback.0))
                    .font(AppTypography.caption.weight(.medium)).foregroundColor(Palette.accent)
                    .padding(.horizontal,7).padding(.vertical,4)
                    .appBackground(Palette.accent.opacity(0.1),in:Capsule())
            }
        }.font(AppTypography.body.weight(.medium)).foregroundColor(Palette.primaryText)
            .padding(.leading,11).padding(.trailing,feedback==nil ? 12:6).frame(height:35)
            .appBackground(Palette.surface,in:Capsule())
            .appOverlay {Capsule().strokeBorder(Palette.accent.opacity(feedback==nil ? 0.36:0.85),lineWidth:1)}
            .fixedSize()
    }
}

private struct DisplayDrag:NSViewRepresentable {
    let transfer:DisplayTransfer
    let token:String
    let title:String
    let symbol:String
    let intent:DisplayIntent
    let click:()->Void
    @Environment(\.isEnabled) private var enabled
    func makeNSView(context:Context)->DisplayDragView {
        let view=DisplayDragView()
        view.setAccessibilityElement(false)
        return view
    }
    func updateNSView(_ view:DisplayDragView,context:Context) {
        view.transfer=transfer;view.token=token;view.title=title
        view.symbol=symbol;view.intent=intent;view.click=click;view.enabled=enabled
    }
}

private final class DisplayDragView:NSView {
    weak var transfer:DisplayTransfer?
    var token="",title="",symbol=""
    var intent:DisplayIntent = .add
    var click:(()->Void)?
    var enabled=true
    private var start:NSPoint?
    private var ghost:NSHostingView<LiftedReading>?
    private var escape:Any?
    private var reduced:Bool {NSWorkspace.shared.accessibilityDisplayShouldReduceMotion}
    override var mouseDownCanMoveWindow:Bool {false}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func hitTest(_ point:NSPoint)->NSView? {
        guard enabled,NSApp.currentEvent?.type != .rightMouseDown,
              NSApp.currentEvent?.modifierFlags.contains(.control) != true else{return nil}
        return super.hitTest(point)
    }
    override func mouseDown(with event:NSEvent) {
        clear()
        start=event.locationInWindow
    }
    private func label(_ landing:DisplayLanding?)->LiftedReading {
        LiftedReading(symbol:symbol,title:title,feedback:intent.feedback(landing))
    }
    private func lift(in root:NSView,window:NSWindow) {
        let tag=NSHostingView(rootView:label(nil))
        tag.wantsLayer=true
        tag.setFrameSize(tag.fittingSize)
        root.addSubview(tag)
        ghost=tag
        if !reduced {
            let lift=CASpringAnimation(keyPath:"transform.scale")
            lift.fromValue=0.84;lift.toValue=1;lift.stiffness=420;lift.damping=28;lift.duration=0.32
            tag.layer?.add(lift,forKey:"lift")
        }
        escape=NSEvent.addLocalMonitorForEvents(matching:.keyDown) {[weak self] key in
            guard key.keyCode==53,let self else{return key}
            self.clear(returning:true)
            return nil
        }
        NotificationCenter.default.addObserver(self,selector:#selector(lostKey(_:)),
            name:NSWindow.didResignKeyNotification,object:window)
    }
    override func mouseDragged(with event:NSEvent) {
        guard let start,let window,let root=window.contentView,let transfer,enabled else{return}
        let point=event.locationInWindow
        if ghost==nil {
            guard hypot(point.x-start.x,point.y-start.y)>=4 else{return}
            lift(in:root,window:window)
        }
        guard let ghost else{return}
        _=autoscroll(with:event)
        let landing=transfer.target(at:point,in:window,token:token)?.landing
        if landing != transfer.drag?.landing {
            ghost.rootView=label(landing)
            ghost.setFrameSize(ghost.fittingSize)
        }
        transfer.preview(DisplayProposal(token:token,landing:landing))
        let p=root.convert(point,from:nil)
        let x=min(max(6,p.x+13),root.bounds.width-ghost.frame.width-6)
        let y=root.isFlipped ? p.y-ghost.frame.height-13:p.y+13
        ghost.setFrameOrigin(NSPoint(x:x,y:min(max(6,y),root.bounds.height-ghost.frame.height-6)))
    }
    override func mouseUp(with event:NSEvent) {
        guard let start,let window,enabled else{clear();return}
        let point=event.locationInWindow
        let dragging=ghost != nil || hypot(point.x-start.x,point.y-start.y)>=4
        let action=dragging ? transfer?.target(at:point,in:window,token:token)?.perform:nil
        let value=token
        clear(returning:action==nil)
        if dragging {action?(value)}
        else if bounds.contains(convert(point,from:nil)) {click?()}
    }
    override func viewWillMove(toWindow newWindow:NSWindow?) {
        if newWindow==nil {clear()}
        super.viewWillMove(toWindow:newWindow)
    }
    @objc private func lostKey(_ notification:Notification) {clear()}
    private func clear(returning:Bool=false) {
        if let tag=ghost {
            ghost=nil
            transfer?.preview(nil)
            if returning,!reduced,let start,let root=tag.superview {
                let p=root.convert(start,from:nil)
                NSAnimationContext.runAnimationGroup {context in
                    context.duration=0.2
                    context.timingFunction=CAMediaTimingFunction(name:.easeOut)
                    tag.animator().setFrameOrigin(NSPoint(x:p.x-tag.frame.width/2,y:p.y-tag.frame.height/2))
                    tag.animator().alphaValue=0
                } completionHandler:{tag.removeFromSuperview()}
            } else {tag.removeFromSuperview()}
        }
        start=nil
        if let escape {NSEvent.removeMonitor(escape);self.escape=nil}
        NotificationCenter.default.removeObserver(self,name:NSWindow.didResignKeyNotification,object:nil)
    }
}

/// The console normally suppresses animations for live readings. Restore them
/// only on the visual layer when a pointer crosses a new destination.
private struct DisplayMotion<Key:Equatable>:ViewModifier {
    let key:Key
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ViewBuilder func body(content:Content)->some View {
        if #available(macOS 12,*) {
            content.animation(reduced ? nil:.interactiveSpring(response:0.29,dampingFraction:0.83),value:key)
                .transaction {$0.disablesAnimations=reduced}
        } else {content}
    }
}

extension View {
    func displayMotion<Key:Equatable>(_ key:Key)->some View {modifier(DisplayMotion(key:key))}
    func displayDrop(_ transfer:DisplayTransfer,at landing:DisplayLanding = .end,
                     accepts:@escaping(String)->Bool={_ in true},perform:@escaping(String)->Void)->some View {
        appOverlay {DisplayDrop(transfer:transfer,landing:landing,accepts:accepts,action:perform)}
    }
    func displayDrag(_ transfer:DisplayTransfer,token:String,title:String,symbol:String,
                     intent:DisplayIntent = .add,click:@escaping()->Void)->some View {
        appOverlay {DisplayDrag(transfer:transfer,token:token,title:title,symbol:symbol,intent:intent,click:click)}
    }
}

struct DisplayOption<Preview:View>:View {
    @Environment(\.consoleLayout) private var layout
    let title:String
    let symbol:String
    @ObservedObject var transfer:DisplayTransfer
    let token:String
    var active=false
    var detail:String?
    var compact=false
    var replacing=false
    var removesActive=false
    var dragIntent:DisplayIntent = .add
    let add:()->Void
    @ViewBuilder var preview:()->Preview
    @State private var hovering=false
    private var lifted:Bool {transfer.drag?.token==token}
    private var actionTitle:String {
        if active {return L(removesActive ? "移除":"已添加")}
        return L(replacing ? "替换所选指标":"添加指标")
    }
    var body:some View {
        Button(action:add) {
            HStack(spacing:9) {
                preview()
                Text(title).font(AppTypography.body).lineLimit(1).minimumScaleFactor(0.84)
                Spacer(minLength:0)
                Image(systemName:active ? (removesActive && hovering ? "minus":"checkmark"):(replacing ? "arrow.left.arrow.right":"plus"))
                    .font(.system(size:11,weight:.semibold))
                    .foregroundColor(active || hovering ? Palette.accent:Palette.secondaryText)
            }.padding(.horizontal,compact ? 10:12).frame(height:compact ? (layout.short ? 28:31):43)
                .appBackground(active ? Palette.accent.opacity(hovering ? 0.12:0.065):(hovering ? Palette.controlHover:Palette.inset),
                               in:RoundedRectangle(cornerRadius:10,style:.continuous))
                .appOverlay {
                    if active {
                        RoundedRectangle(cornerRadius:10,style:.continuous).strokeBorder(Palette.accent.opacity(0.3),lineWidth:0.7)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
                .opacity(lifted ? 0.45:1)
                .scaleEffect(lifted ? 0.965:1)
                .displayMotion(lifted)
        }.buttonStyle(.plain)
            .displayDrag(transfer,token:token,title:title,symbol:symbol,intent:active ? .move:dragIntent,click:add)
            .onHover{hovering=$0}
            .help((detail ?? title)+" · "+(active || replacing ? actionTitle:L("拖到预览中添加，点按也可以。")))
            .accessibilityLabel(title+" · "+actionTitle)
    }
}

struct DisplayActions:View {
    let name:String
    let index:Int
    let count:Int
    var vertical=false
    let move:(Int)->Void
    let remove:()->Void
    var body:some View {
        HStack(spacing:10) {
            Text(name).font(AppTypography.body.weight(.medium)).lineLimit(1)
            AppIconButton(title:L(vertical ? "上移":"向左移动"),symbol:vertical ? "arrow.up":"arrow.left"){move(-1)}.disabled(index==0)
            AppIconButton(title:L(vertical ? "下移":"向右移动"),symbol:vertical ? "arrow.down":"arrow.right"){move(1)}.disabled(index+1==count)
            AppIconButton(title:L("移除"),symbol:"minus.circle",action:remove).disabled(count<=1)
        }
    }
}
