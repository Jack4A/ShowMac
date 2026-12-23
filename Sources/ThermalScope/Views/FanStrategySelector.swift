import SwiftUI
import ThermalCore

/// Highlight only the hardware-confirmed selection, including while a request is in flight.
struct FanStrategySelector:View {
    let selected:FanStrategy?
    let busy:Bool
    let available:Bool
    let onSelect:(FanStrategy)->Void
    @State private var hovered:FanStrategy?

    var body:some View {
        HStack(spacing:3) {
            ForEach(FanStrategy.allCases) {mode in
                let active=selected==mode
                let enabled=AppDistribution.hardwareControlAvailable && (mode == .system || available)
                Button {onSelect(mode)} label:{
                    HStack(spacing:6) {
                        Image(systemName:AppSymbols.resolve(symbol(mode))).font(.system(size:15,weight:.medium))
                        Text(L(mode.shortTitle)).font(.system(size:13,weight:active ? .semibold:.medium))
                            .lineLimit(1).minimumScaleFactor(0.76)
                    }.frame(maxWidth:.infinity,minHeight:36)
                        .modifier(SegmentSurface(selected:active,hovered:hovered==mode && enabled && !busy))
                }.buttonStyle(.plain).disabled(!enabled || busy).opacity(enabled && !busy ? 1:0.55)
                    .onHover{inside in hovered=inside ? mode:nil}
                    .help(L(mode.title)+" · "+L(mode.explanation))
                    .accessibilityLabel(L(mode.title)).accessibilityAddTraits(active ? .isSelected:[])
                    .accessibilityIdentifier("fanStrategy."+mode.rawValue)
            }
        }.padding(3).modifier(SegmentBar()).accessibilityElement(children:.contain).accessibilityLabel(L("风扇档位"))
    }

    private func symbol(_ mode:FanStrategy)->String {
        switch mode {
        case .system:return "gearshape.fill"
        case .quiet:return "leaf.fill"
        case .balanced:return "gauge.with.dots.needle.50percent"
        case .cooling:return "wind"
        case .custom:return "slider.horizontal.3"
        }
    }
}
