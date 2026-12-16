import AppKit
import SwiftUI
import ThermalCore

/// Reuse each metric’s symbol and data color across summaries, trends and the menu.
enum MonitorAppearance {
    static let canvas=Palette.canvas
    static let accent=Palette.violet
    static let groupFill=Palette.surface

    static let graphicsSymbol="square.3.layers.3d"
    static let energy=Palette.teal

    static func color(_ kind:MetricKind)->Color {
        switch kind {
        case .cpuTemperature,.gpuTemperature,.storageTemperature,.fan,.download:return Palette.cool
        case .battery:return energy
        case .cpuUsage,.memory,.upload:return accent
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

/// Every destination uses the same quiet canvas, including detail and settings pages.
struct MonitorCanvas:View {
    var body:some View {MonitorAppearance.canvas.ignoresSafeArea()}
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
            shape.fill(MonitorAppearance.groupFill.opacity(light ? 0.58:0.42))
                .glassEffect(.regular,in:shape)
                .overlay(shape.fill(LinearGradient(gradient:Gradient(colors:[
                    tint.opacity(light ? 0.075:0.105),tint.opacity(0.015),Color.clear
                ]),startPoint:.topLeading,endPoint:.bottomTrailing)))
        } else {
            shape.fill(MonitorAppearance.groupFill)
        }
    }
}

/// Data plots use solid panels. Navigation and compact summaries may opt in to glass.
struct NeutralPanelSurface:ViewModifier {
    var radius:CGFloat=14
    var hovered=false
    var glassTint:Color?=nil
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        let strong=contrast == .increased
        let edge=hovered ? Palette.violet:Color.primary.opacity(strong ? 0.55:0.075)
        return content.appBackground {
            if let glassTint {
                GlassPanelBackdrop(radius:radius,tint:glassTint).allowsHitTesting(false).accessibilityHidden(true)
            } else {shape.fill(MonitorAppearance.groupFill)}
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
