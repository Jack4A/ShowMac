import AppKit
import SwiftUI

/// Shared by folder scans, file comparisons and maintenance checks. Counters are
/// snapshots from the scanner. A rotating highlight does not imply an ETA.
struct ScanStage:View {
    @Environment(\.consoleLayout) private var layout
    let title:String
    let symbol:String
    let detail:String
    let count:Int
    let cancel:()->Void
    var subject:ScanSubject?=nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body:some View {
        VStack(spacing:0) {
            ZStack {
                ScanMotion(dark:scheme == .dark,animated:!reduced,count:count,subject:subject)
                if subject?.available != true {
                    Image(systemName:AppSymbols.resolve(symbol))
                        .font(.system(size:38,weight:.medium)).foregroundColor(.white)
                        .shadow(color:Color.black.opacity(0.22),radius:6,y:3)
                }
            }
            .frame(maxWidth:.infinity).frame(height:300+layout.extra*0.58)
            .allowsHitTesting(false).accessibilityHidden(true)
            VStack(spacing:10) {
                Text(title).font(AppTypography.title).lineLimit(1).minimumScaleFactor(0.78)
                    .accessibilityAddTraits(.isHeader)
                Text(detail).font(.system(size:15,weight:.medium)).appMonospacedDigit()
                    .foregroundColor(Palette.secondaryText).lineLimit(1).truncationMode(.middle)
                Button(action:cancel) {
                    Label(L("取消"),systemImage:"stop.fill").padding(.horizontal,12)
                }.buttonStyle(AppChoiceButtonStyle()).padding(.top,16)
                    .accessibilityIdentifier("cancelScan")
            }.padding(.horizontal,26)
        }
        .padding(.top,20).padding(.bottom,50)
        .modifier(ScanPanel(subject:subject ?? .storage))
        .accessibilityElement(children:.contain).accessibilityIdentifier("scanStage")
    }
}

private struct ScanMotion:NSViewRepresentable {
    let dark:Bool
    let animated:Bool
    let count:Int
    let subject:ScanSubject?
    func makeNSView(context:Context)->ScanMotionView {ScanMotionView()}
    func updateNSView(_ view:ScanMotionView,context:Context) {
        view.update(dark:dark,animated:animated,count:count,subject:subject)
    }
}

private final class ScanMotionView:NSView {
    private var scene:(root:CALayer,halo:CALayer)?
    private var dark=false,animated=false
    private var count=0
    private var subject:ScanSubject?
    private var lastPulse:CFTimeInterval=0

    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        layer?.masksToBounds=true
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder) {nil}
    override func hitTest(_ point:NSPoint)->NSView? {nil}

    func update(dark:Bool,animated:Bool,count:Int,subject:ScanSubject?) {
        if scene==nil || self.dark != dark || self.animated != animated || self.subject != subject {
            self.dark=dark;self.animated=animated;self.subject=subject
            scene?.root.removeFromSuperlayer()
            let artwork=ScanArtwork(animated:animated,dark:dark).build(subject:subject)
            scene=artwork
            layer?.addSublayer(artwork.root)
            positionScene()
            if animated {
                let entry=CABasicAnimation(keyPath:"opacity")
                entry.fromValue=0;entry.toValue=1;entry.duration=0.28
                artwork.root.add(entry,forKey:"arrival")
            }
        }
        if animated,count>self.count,CACurrentMediaTime()-lastPulse>0.85 {
            lastPulse=CACurrentMediaTime()
            scene?.halo.add(ScanMotionView.pulse(),forKey:"newReadings")
        }
        self.count=count
    }

    private static func pulse()->CAAnimation {
        let bounce=CAKeyframeAnimation(keyPath:"transform.scale")
        bounce.values=[1,1.14,1]
        bounce.duration=0.68
        bounce.timingFunctions=[CAMediaTimingFunction(name:.easeOut),CAMediaTimingFunction(name:.easeInEaseOut)]
        return bounce
    }

    override func layout() {super.layout();positionScene()}
    private func positionScene() {
        guard let stage=scene?.root else{return}
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.position=CGPoint(x:bounds.midX,y:bounds.midY)
        let scale=min(1.45,bounds.width/540,bounds.height/300)
        stage.setAffineTransform(CGAffineTransform(scaleX:scale,y:scale))
        CATransaction.commit()
    }
}

/// A successful scan briefly lights up the toolbar without covering the results.
struct ScanCompletion:View {
    let event:Int
    let busy:Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var presented:Int?

    var body:some View {
        ZStack {
            if !busy,presented==event {
                Label(L("扫描完成"),systemImage:"checkmark.circle.fill")
                    .font(.system(size:12,weight:.semibold)).foregroundColor(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal,12).frame(height:27)
                    .background(Capsule().fill(Palette.primaryAction))
                    .shadow(color:Palette.violet.opacity(0.2),radius:8,y:3)
                    .transition(.opacity.combined(with:.scale(scale:0.78,anchor:.trailing)))
            }
        }
        .allowsHitTesting(false).layoutPriority(-1)
        .transaction {transaction in
            transaction.disablesAnimations=reduced
            transaction.animation=reduced ? nil:.easeOut(duration:0.24)
        }
        .onChange(of:event) {value in
            presented=value
            DispatchQueue.main.asyncAfter(deadline:.now()+1.05) {
                if presented==value {presented=nil}
            }
        }
        .onChange(of:busy) {active in if active {presented=nil}}
    }
}
