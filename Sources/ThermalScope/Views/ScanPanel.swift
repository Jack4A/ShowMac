import AppKit
import SwiftUI

/// The header and the running scan share the same transparent, double-resolution
/// layers. The inactive header has no timer or continuously running animation.
enum ScanSubject:CaseIterable {
    case storage,maintenance
    static let drive=load("drive")
    static let halo=load("halo")
    private static let folder=load("folder")
    private static let shield=load("shield")
    var badge:CGImage? {self == .storage ? Self.folder:Self.shield}
    var available:Bool {Self.drive != nil && Self.halo != nil && badge != nil}
    var tint:Color {self == .storage ? Palette.cool:Palette.teal}
    private static func load(_ name:String)->CGImage? {
        guard let file=Bundle.main.url(forResource:name,withExtension:"png",subdirectory:"ScanArtwork"),
              let source=CGImageSourceCreateWithURL(file as CFURL,nil) else{return nil}
        return CGImageSourceCreateImageAtIndex(source,0,nil)
    }
}

struct ScanPanel:ViewModifier {
    let subject:ScanSubject
    var centered=true
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:20,style:.continuous)
        let dark=scheme == .dark
        let tint=subject.tint
        return content.appBackground {
            ZStack {
                Palette.surface
                if contrast != .increased {
                    LinearGradient(gradient:Gradient(colors:[tint.opacity(dark ? 0.05:0.02),Color.clear]),
                                   startPoint:.topLeading,endPoint:.bottomTrailing)
                    RadialGradient(gradient:Gradient(colors:[tint.opacity(dark ? 0.15:0.13),tint.opacity(0)]),
                                   center:UnitPoint(x:centered ? 0.5:0.78,y:0.25),startRadius:0,endRadius:258)
                }
            }.clipShape(shape).allowsHitTesting(false)
        }.appOverlay {
            shape.strokeBorder(contrast == .increased ? Palette.secondaryText:tint.opacity(dark ? 0.22:0.18),lineWidth:1)
                .allowsHitTesting(false)
        }
    }
}

struct ScanHeader<Content:View>:View {
    @Environment(\.consoleLayout) private var layout
    let subject:ScanSubject
    let content:Content
    let report:Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var lifted=false

    init(_ subject:ScanSubject,report:Bool=false,@ViewBuilder content:()->Content) {
        self.subject=subject
        self.report=report
        self.content=content()
    }
    var body:some View {
        let centered = !report && (subject == .maintenance || !layout.short)
        let artHeight:CGFloat=(layout.short ? 135:162)+min(108,layout.extra*0.26)
        Group {
            if centered {
                VStack(spacing:0) {
                    illustration.frame(width:artHeight*1.6,height:artHeight)
                        .allowsHitTesting(false).accessibilityHidden(true)
                    content.frame(maxWidth:500).multilineTextAlignment(.center)
                        .padding(.bottom,layout.short ? 18:26)
                }.frame(maxWidth:.infinity)
            } else {
                HStack(spacing:8) {
                    content.frame(minWidth:304,maxWidth:.infinity,alignment:.leading).padding(.vertical,20)
                    illustration.frame(minWidth:220,maxWidth:380).frame(height:report ? 182:218)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }.padding(.leading,layout.wide ? 40:24).padding(.trailing,12)
            }
        }.modifier(ScanPanel(subject:subject,centered:centered))
            .onHover {inside in
                guard !reduced else{return}
                withAnimation(.easeInOut(duration:0.34)){lifted=inside}
            }
    }
    @ViewBuilder private var illustration:some View {
        if let halo=ScanSubject.halo,let drive=ScanSubject.drive,let badge=subject.badge {
            let lift:CGFloat=lifted && !reduced ? 9:0
            ZStack {
                Image(decorative:halo,scale:2)
                Image(decorative:drive,scale:2).offset(y:57)
                Image(decorative:drive,scale:2).offset(y:33-lift/2)
                Image(decorative:drive,scale:2).offset(y:9-lift)
                Image(decorative:badge,scale:2).offset(y:-53-lift)
            }.frame(width:520,height:330)
            .modifier(FitScanArtwork())
        } else {
            AppGlyph(subject == .storage ? "internaldrive.fill":"shield.lefthalf.fill",size:74)
        }
    }
}

private struct FitScanArtwork:ViewModifier {
    func body(content:Content)->some View {
        GeometryReader {geo in
            content.scaleEffect(min(geo.size.width/520,geo.size.height/330))
                .position(x:geo.size.width/2,y:geo.size.height/2)
        }
    }
}

struct ScanButtonStyle:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered=false
    func makeBody(configuration:Configuration)->some View {
        let tint=Palette.primaryAction
        return configuration.label.font(.system(size:14,weight:.semibold))
            .lineLimit(1).minimumScaleFactor(0.85)
            .padding(.horizontal,28).frame(minWidth:144,minHeight:42)
            .foregroundColor(.white)
            .modifier(GlassCapsule(tint:tint))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25),lineWidth:1).allowsHitTesting(false))
            .shadow(color:tint.opacity(hovered ? 0.38:0.24),radius:8,y:4)
            .opacity(!enabled ? 0.45:(configuration.isPressed ? 0.74:1))
            .onHover{hovered=$0}
    }
}
