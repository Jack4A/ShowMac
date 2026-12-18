import AppKit
import SwiftUI
import ThermalCore

/// Reuse each metric’s symbol and data color across summaries, trends and the menu.
enum MonitorAppearance {
    static let accent=Palette.accent
    static let groupFill=Palette.surface

    static let graphicsSymbol="square.3.layers.3d"
    static let energy=Palette.teal

    static func color(_ kind:MetricKind)->Color {
        switch kind {
        case .cpuTemperature,.gpuTemperature,.storageTemperature,.fan,.download:return Palette.cool
        case .battery,.power:return energy
        case .cpuUsage,.upload:return accent
        case .memory:return Palette.teal
        }
    }

    static func sensorColor(_ kind:HardwareSensorKind)->Color {
        switch kind {
        case .temperature,.fan:return Palette.cool
        case .power,.current,.voltage:return energy
        }
    }

    static func symbol(_ kind:MetricKind)->String {
        switch kind {
        case .power:return "bolt.fill"
        case .cpuTemperature:return "thermometer.medium"
        case .gpuTemperature:return graphicsSymbol
        case .storageTemperature:return "internaldrive"
        case .cpuUsage:return "cpu"
        case .memory:return "memorychip"
        case .fan:return "fanblades"
        case .battery:return "battery.75percent"
        case .download:return "arrow.down.to.line"
        case .upload:return "arrow.up.to.line"
        }
    }
}

/// Shared by the console and the live dashboard. State is shown on the readings.
struct MonitorCanvas:View {
    var body:some View {Palette.canvas.ignoresSafeArea()}
}

/// A separate background keeps glass away from text, focus rings and drag targets.
struct GlassPanelBackdrop:View {
    let radius:CGFloat
    let tint:Color
    private var glass=GlassPreference()
    @Environment(\.colorScheme) private var scheme

    init(radius:CGFloat,tint:Color=Palette.violet) {
        self.radius=radius
        self.tint=tint
    }

    @ViewBuilder var body:some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        if #available(macOS 26,*),glass.enabled {
            let light=scheme == .light
            shape.fill(MonitorAppearance.groupFill.opacity(light ? 0.72:0.69))
                .glassEffect(.regular,in:shape)
                .overlay(shape.fill(LinearGradient(gradient:Gradient(colors:[
                    tint.opacity(light ? 0.026:0.038),tint.opacity(0.008),Color.clear
                ]),startPoint:.topLeading,endPoint:.bottomTrailing)))
        } else {
            shape.fill(MonitorAppearance.groupFill)
        }
    }
}

/// Keep a stable fill under plots. Interactive summaries can use native glass.
struct NeutralPanelSurface:ViewModifier {
    var radius:CGFloat=18
    var hovered=false
    var glassTint:Color?=nil
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        let strong=contrast == .increased
        let edge=hovered ? Palette.accent.opacity(strong ? 1:0.55):(strong ? Palette.secondaryText:Palette.border.opacity(0.53))
        return content.appBackground {
            if let glassTint {
                GlassPanelBackdrop(radius:radius,tint:glassTint).allowsHitTesting(false).accessibilityHidden(true)
            } else {
                shape.fill(MonitorAppearance.groupFill)
            }
        }
            .appOverlay {
                shape.strokeBorder(edge,lineWidth:strong || hovered ? 1:0.65)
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
    var minimumScale:CGFloat=0.8
    var foreground:Color = Palette.primaryText
    var body:some View {
        HStack(alignment:.firstTextBaseline,spacing:3) {
            Text(value).font(AppTypography.number(size,weight:weight)).appMonospacedDigit()
                .foregroundColor(foreground).lineLimit(1).minimumScaleFactor(minimumScale)
            if !unit.isEmpty {
                Text(unit).font(.system(size:unitSize)).foregroundColor(Palette.secondaryText).fixedSize()
            }
        }.accessibilityElement(children:.ignore).accessibilityLabel(value+" "+unit)
    }
}
