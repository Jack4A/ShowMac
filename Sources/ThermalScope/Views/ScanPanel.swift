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
                    LinearGradient(gradient:Gradient(colors:[tint.opacity(dark ? 0.06:0.025),Palette.violet.opacity(0.06)]),
                                   startPoint:.topLeading,endPoint:.bottomTrailing)
                    RadialGradient(gradient:Gradient(colors:[tint.opacity(dark ? 0.21:0.23),tint.opacity(0)]),
                                   center:UnitPoint(x:0.78,y:0.24),startRadius:0,endRadius:290)
                }
            }.clipShape(shape).allowsHitTesting(false)
        }.appOverlay {
            shape.strokeBorder(contrast == .increased ? Palette.secondaryText:tint.opacity(dark ? 0.22:0.18),lineWidth:1)
                .allowsHitTesting(false)
        }
    }
}

struct ScanHeader<Content:View>:View {
    let subject:ScanSubject
    let content:Content
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var lifted=false

    init(_ subject:ScanSubject,@ViewBuilder content:()->Content) {
        self.subject=subject
        self.content=content()
    }
    var body:some View {
        HStack(spacing:0) {
            content.frame(minWidth:304,maxWidth:.infinity,alignment:.leading).padding(.vertical,22)
            illustration.frame(minWidth:232,maxWidth:368).frame(height:222)
                .allowsHitTesting(false).accessibilityHidden(true)
        }.padding(.leading,25).padding(.trailing,5)
            .modifier(ScanPanel(subject:subject))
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
    @Environment(\.colorScheme) private var scheme
    @State private var hovered=false
    func makeBody(configuration:Configuration)->some View {
        let dark=scheme == .dark
        let tint=Color(Palette.native(dark ? 0x91DFFF:0x225CD6))
        return configuration.label.font(.system(size:14,weight:.semibold))
            .lineLimit(1).minimumScaleFactor(0.85)
            .padding(.horizontal,22).frame(minHeight:40)
            .foregroundColor(dark ? Color(Palette.native(0x10294B)):.white)
            .modifier(GlassCapsule(tint:tint))
            .shadow(color:tint.opacity(hovered ? 0.32:0.18),radius:9,y:4)
            .opacity(!enabled ? 0.45:(configuration.isPressed ? 0.74:1))
            .onHover{hovered=$0}
    }
}
