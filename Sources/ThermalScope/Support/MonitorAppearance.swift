import AppKit
import SwiftUI
import ThermalCore

/// Reuse each metric’s symbol and data color across summaries, trends and the menu.
enum MonitorAppearance {
    static let graphicsSymbol="square.3.layers.3d"
    static let energy=Palette.ochre

    static func color(_ kind:MetricKind)->Color {
        switch kind {
        case .cpuTemperature,.storageTemperature,.fan,.upload,.memory:return Palette.graphite
        case .gpuTemperature:return Palette.plum
        case .battery,.power:return energy
        case .chargingPower,.gpuClock:return Palette.accent
        case .dischargingPower:return Palette.ochre
        case .gpuMemory:return Palette.graphite
        case .cpuUsage,.download:return Palette.jade
        }
    }

    static func sensorColor(_ kind:HardwareSensorKind)->Color {
        switch kind {
        case .temperature,.fan:return Palette.graphite
        case .power,.current,.voltage:return energy
        case .frequency:return Palette.accent
        case .illuminance:return energy
        case .memory,.signal:return Palette.graphite
        case .percentage,.capacity,.duration:return Palette.jade
        case .luminance:return energy
        case .frameRate,.refreshRate:return Palette.plum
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
        case .chargingPower:return "powerplug"
        case .dischargingPower:return "bolt"
        case .gpuClock:return "speedometer"
        case .gpuMemory:return "memorychip"
        case .download:return "arrow.down.to.line"
        case .upload:return "arrow.up.to.line"
        }
    }
}

extension MetricKind {
    /// The validation ceilings for GPU readings are much larger than
    /// typical samples. Scale the plot using the sensor's physical units.
    var gpuSensorKind:HardwareSensorKind? {
        switch self {
        case .gpuClock:return .frequency
        case .gpuMemory:return .memory
        default:return nil
        }
    }
}

/// Shared by the console and the live dashboard. State is shown on the readings.
struct MonitorCanvas:View {
    var body:some View {Palette.canvas.ignoresSafeArea()}
}

/// Charts and summaries share an opaque surface, including inside a popover.
struct NeutralPanelSurface:ViewModifier {
    var radius:CGFloat=14
    var hovered=false
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content:Content)->some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        let strong=contrast == .increased
        let edge=strong ? Palette.secondaryText:(hovered ? Palette.accent.opacity(0.55):Palette.border.opacity(0.65))
        return content.background(shape.fill(Palette.surface))
            .appOverlay {
                shape.strokeBorder(edge,lineWidth:strong || hovered ? 1:0.6)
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
