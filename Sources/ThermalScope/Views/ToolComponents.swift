import SwiftUI

func toolItemCount(_ count:Int)->String {
    count == 1 ? L("1 项"):String(format:L("%d 项"),count)
}

/// Restore motion only inside interactive controls, leaving live readings stationary.
private struct ToolFeedback:ViewModifier {
    let scale:CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content:Content)->some View {
        content.scaleEffect(reduced ? 1:scale)
            .transaction {
                $0.disablesAnimations=reduced
                $0.animation=reduced ? nil:.easeOut(duration:0.15)
            }
    }
}

/// Shared symbols and actions for ShowMac's system tools.
struct PrimaryToolStyle:ButtonStyle {
    @State private var hover=false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.semibold))
            .padding(.horizontal,17).frame(minHeight:34).lineLimit(1)
            .foregroundColor(Palette.surface)
            .modifier(GlassCapsule(tint:Palette.violet))
            .opacity(configuration.isPressed ? 0.76:(hover ? 0.91:1))
            .modifier(ToolFeedback(scale:configuration.isPressed ? 0.96:1))
            .onHover{hover=$0}.opacity(enabled ? 1:0.45)
    }
}

struct ToolTile:View {
    let title:String
    let detail:String
    let symbol:String
    var vertical=false
    var checked=false
    var attention=false
    let action:()->Void
    @State private var hovered=false
    var body:some View {
        Button(action:action) {
            Group {
                if vertical {
                    VStack(alignment:.leading,spacing:11) {
                        HStack {
                            AppGlyph(symbol,size:36)
                            Spacer()
                            indicator
                        }
                        labels
                    }.padding(16).frame(maxWidth:.infinity,minHeight:126,alignment:.topLeading)
                } else {
                    HStack(spacing:12) {
                        AppGlyph(symbol,size:36)
                        labels
                        Spacer(minLength:1)
                        indicator
                    }.padding(.horizontal,15).frame(minHeight:74)
                }
            }.modifier(NeutralPanelSurface(hovered:hovered))
                .contentShape(RoundedRectangle(cornerRadius:16))
        }.buttonStyle(.plain)
            .modifier(ToolFeedback(scale:hovered ? 1.012:1))
            .onHover{hovered=$0}
    }
    private var labels:some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.84)
            Text(detail).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                .lineLimit(2).minimumScaleFactor(0.86)
        }
    }
    @ViewBuilder private var indicator:some View {
        if checked {
            Image(systemName:attention ? "exclamationmark.circle.fill":"checkmark.circle.fill")
                .foregroundColor(attention ? Palette.warmReading:Palette.violet).accessibilityHidden(true)
        }
        OverviewChevron()
    }
}

struct ToolLink:View {
    let title:String
    let symbol:String
    let action:()->Void
    var body:some View {
        Button(action:action) {
            HStack(spacing:8) {
                AppGlyph(symbol,size:18)
                Text(L(title)).font(.system(size:12,weight:.medium)).lineLimit(1).minimumScaleFactor(0.82)
                Spacer(minLength:0)
                OverviewChevron()
            }.frame(maxWidth:.infinity,minHeight:24).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle())
    }
}

/// A compact, continuous track. Clamp transient outliers without changing the reading.
struct LevelTrack:View {
    let fraction:Double
    let color:Color
    var height:CGFloat=6
    var body:some View {
        GeometryReader {g in
            ZStack(alignment:.leading) {
                Capsule().fill(Palette.inset)
                Capsule().fill(color.opacity(0.85)).frame(width:g.size.width*CGFloat(max(0,min(1,fraction))))
            }
        }.frame(height:height).accessibilityHidden(true)
    }
}

struct ToolSection:View {
    let title:String
    let symbol:String
    var body:some View {
        HStack(spacing:7) {
            AppGlyph(symbol,size:20)
            Text(L(title)).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.85)
        }.accessibilityAddTraits(.isHeader)
    }
}
