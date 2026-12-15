import SwiftUI
import ThermalCore

/// Highlight only the hardware-confirmed selection, including while a request is in flight.
struct FanStrategySelector:View {
    let selected:FanStrategy?
    let busy:Bool
    let available:Bool
    let onSelect:(FanStrategy)->Void
    @State private var hovered:FanStrategy?
    @Environment(\.colorSchemeContrast) private var contrast

    var body:some View {
        HStack(spacing:8) {
            ForEach(FanStrategy.allCases) {mode in
                let active=selected==mode
                let enabled=AppDistribution.hardwareControlAvailable && (mode == .system || available)
                let shape=RoundedRectangle(cornerRadius:10,style:.continuous)
                Button {onSelect(mode)} label:{
                    HStack(spacing:6) {
                        Image(systemName:AppSymbols.resolve(symbol(mode))).font(.system(size:14,weight:.medium))
                        Text(L(mode.shortTitle)).font(.system(size:13,weight:active ? .semibold:.medium))
                            .lineLimit(1).minimumScaleFactor(0.76)
                    }.foregroundColor(active ? Palette.violet:Palette.primaryText)
                        .frame(maxWidth:.infinity,minHeight:42)
                        .appBackground {
                            shape.fill(active ? Palette.selection:(hovered==mode ? Palette.controlBackground:Palette.canvas))
                        }
                        .appOverlay {
                            shape.strokeBorder(active ? Palette.violet.opacity(0.68):Palette.border.opacity(0.55),
                                               lineWidth:contrast == .increased ? 1.5:(active ? 1:0.5))
                        }.contentShape(shape)
                }.buttonStyle(.plain).disabled(!enabled || busy).opacity(enabled && !busy ? 1:0.55)
                    .onHover{inside in hovered=inside ? mode:nil}
                    .help(L(mode.title)+" · "+L(mode.explanation))
                    .accessibilityLabel(L(mode.title)).accessibilityAddTraits(active ? .isSelected:[])
                    .accessibilityIdentifier("fanStrategy."+mode.rawValue)
            }
        }.accessibilityElement(children:.contain).accessibilityLabel(L("风扇档位"))
    }

    private func symbol(_ mode:FanStrategy)->String {
        switch mode {
        case .system:return "gearshape"
        case .quiet:return "leaf"
        case .balanced:return "gauge"
        case .cooling:return "wind"
        case .custom:return "slider.horizontal.3"
        }
    }
}
