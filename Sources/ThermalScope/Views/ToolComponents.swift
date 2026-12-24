import SwiftUI

func toolItemCount(_ count:Int)->String {
    count == 1 ? L("1 项"):String(format:L("%d 项"),count)
}

struct EmptyPanelContent:View {
    let symbol:String
    let title:String
    var detail:String?=nil
    var body:some View {
        VStack(spacing:9) {
            AppGlyph(symbol,tint:Palette.secondaryText,size:32)
            Text(L(title)).font(AppTypography.section)
            if let detail {
                Text(L(detail)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    .multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(.horizontal,16).frame(maxWidth:.infinity,minHeight:130)
            .accessibilityElement(children:.combine)
    }
}

/// Restore motion only inside interactive controls, leaving live readings stationary.
private struct ToolFeedback:ViewModifier {
    let scale:CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ViewBuilder func body(content:Content)->some View {
        let scaled=content.scaleEffect(reduced ? 1:scale)
        if #available(macOS 12,*) {
            // A general transaction animates *layout* too, leaving tiles at their
            // old coordinates over the scan banner during a window resize.
            scaled.animation(reduced ? nil:.easeOut(duration:0.15),value:scale)
                .transaction {$0.disablesAnimations=reduced}
        } else {scaled}
    }
}

/// Shared symbols and actions for ShowMac's system tools.
struct PrimaryToolStyle:ButtonStyle {
    @State private var hover=false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.semibold))
            .padding(.horizontal,17).frame(minHeight:34).lineLimit(1)
            .foregroundColor(.white)
            .appBackground(Palette.primaryAction,in:Capsule())
            .opacity(configuration.isPressed ? 0.76:(hover ? 0.91:1))
            .modifier(ToolFeedback(scale:configuration.isPressed ? 0.96:1))
            .onHover{hover=$0}.opacity(enabled ? 1:0.45)
    }
}

/// Repeated operations share an emblem, including their compact menu variants.
struct ToolEmblem:View {
    let symbol:String
    let tint:Color
    let size:CGFloat

    var body:some View {
        let shape=RoundedRectangle(cornerRadius:size*0.30,style:.continuous)
        ZStack {
            shape.fill(LinearGradient(gradient:Gradient(colors:[tint.opacity(0.24),tint.opacity(0.07)]),
                                      startPoint:.topLeading,endPoint:.bottomTrailing))
            shape.strokeBorder(tint.opacity(0.22),lineWidth:0.7)
            AppGlyph(symbol,tint:tint,size:size*0.75)
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}

struct ToolTile:View {
    @Environment(\.consoleLayout) private var layout
    let title:String
    let detail:String
    let symbol:String
    var vertical=false
    var checked=false
    var attention=false
    var tint:Color=Palette.graphite
    let action:()->Void
    var body:some View {
        Button(action:action) {
            Group {
                if vertical {
                    VStack(alignment:.leading,spacing:layout.wide ? 18:8) {
                        HStack {
                            ToolEmblem(symbol:symbol,tint:tint,size:layout.wide ? 46:35)
                            Spacer()
                            indicator
                        }
                        labels
                    }.padding(layout.wide ? 20:13).frame(maxWidth:.infinity,minHeight:112+layout.extra*0.16,alignment:.leading)
                } else {
                    HStack(spacing:12) {
                        ToolEmblem(symbol:symbol,tint:tint,size:layout.wide ? 46:35)
                        labels
                        Spacer(minLength:1)
                        indicator
                    }.padding(.horizontal,layout.wide ? 22:15).frame(maxWidth:.infinity,minHeight:74+layout.extra*0.14)
                }
            }.contentShape(RoundedRectangle(cornerRadius:14,style:.continuous))
        }.buttonStyle(OverviewButtonStyle(panel:true)).frame(minWidth:0,maxWidth:.infinity)
    }
    private var labels:some View {
        VStack(alignment:.leading,spacing:5) {
            Text(title).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.84)
            Text(detail).font(checked ? .system(size:layout.wide ? 18:14,weight:.semibold):AppTypography.caption).foregroundColor(checked ? Palette.primaryText:Palette.secondaryText)
                .lineLimit(2).minimumScaleFactor(0.86)
        }
    }
    @ViewBuilder private var indicator:some View {
        if checked {
            Image(systemName:attention ? "exclamationmark.circle.fill":"checkmark.circle.fill")
                .foregroundColor(attention ? Palette.warmReading:Palette.jade).accessibilityHidden(true)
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
    var tint:Color=Palette.secondaryText
    var body:some View {
        HStack(spacing:7) {
            AppGlyph(symbol,tint:tint,size:20)
            Text(L(title)).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.85)
        }.accessibilityAddTraits(.isHeader)
    }
}
