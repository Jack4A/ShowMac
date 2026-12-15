import AppKit
import SwiftUI

/// Metric roles share the same surfaces and accent as the rest of the application.
enum MonitorAppearance {
    static let canvas=Palette.canvas
    static let accent=Palette.violet
    static let groupFill=Palette.surface

    static func metric(_ kind:MetricKind)->Color {kind == .download ? Palette.cool:accent}

    static func symbol(_ kind:MetricKind)->String {
        switch kind {
        case .cpuTemperature:return "thermometer.medium"
        case .gpuTemperature:return "display"
        case .storageTemperature:return "internaldrive"
        case .cpuUsage:return "cpu"
        case .memory:return "memorychip"
        case .fan:return "fanblades"
        case .battery:return "battery.75percent"
        case .download:return "arrow.down"
        case .upload:return "arrow.up"
        }
    }

    static func mode(_ name:String)->Color {
        Palette.mode(name)
    }
}

/// Every destination uses the same quiet canvas, including detail and settings pages.
struct MonitorCanvas:View {
    var body:some View {
        MonitorAppearance.canvas.ignoresSafeArea()
    }
}

private struct NeutralPanelsKey:EnvironmentKey {
    static let defaultValue=false
}
extension EnvironmentValues {
    var neutralPanels:Bool {
        get {self[NeutralPanelsKey.self]}
        set {self[NeutralPanelsKey.self]=newValue}
    }
}

/// A quiet body surface. Reserve the faint accent wash for the main reading.
struct NeutralPanelSurface:ViewModifier {
    var radius:CGFloat=16
    var accent:Color?=nil
    var hovered=false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var edge:Color {
        if contrast == .increased {return Color.primary.opacity(0.55)}
        if hovered {return Palette.violet.opacity(0.6)}
        return scheme == .dark ? Color.white.opacity(0.085):Color.black.opacity(0.065)
    }
    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        return content.appBackground {
            shape.fill(MonitorAppearance.groupFill)
                .appOverlay {
                    if let accent,contrast != .increased {
                        shape.fill(LinearGradient(gradient:Gradient(colors:[accent.opacity(scheme == .dark ? 0.085:0.06),accent.opacity(0)]),startPoint:.topLeading,endPoint:.center))
                    }
                }
                .shadow(color:.black.opacity(contrast == .increased ? 0:(scheme == .dark ? 0.06:0.024)),radius:3,y:1)
        }.appOverlay {
            shape.strokeBorder(edge,lineWidth:contrast == .increased || hovered ? 1:0.5)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// Values share a baseline; units provide context without competing with the number.
struct MetricValue:View {
    let value:String
    let unit:String
    var size:CGFloat=28
    var unitSize:CGFloat=12
    var weight:Font.Weight = .medium
    var foreground:Color = Palette.primaryText
    var body:some View {
        HStack(alignment:.firstTextBaseline,spacing:3) {
            Text(value).font(AppTypography.number(size,weight:weight)).appMonospacedDigit()
                .foregroundColor(foreground).lineLimit(1).minimumScaleFactor(0.8)
            if !unit.isEmpty {
                Text(unit).font(.system(size:unitSize)).foregroundColor(Palette.secondaryText).fixedSize()
            }
        }.accessibilityElement(children:.ignore).accessibilityLabel(value+" "+unit)
    }
}
