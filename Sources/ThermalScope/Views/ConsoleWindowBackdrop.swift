import SwiftUI

/// The sidebar extends under the title bar. Only its backing material is glass.
struct ConsoleSidebarBackdrop:View {
    private var glass=GlassPreference()
    @Environment(\.colorSchemeContrast) private var contrast

    var body:some View {
        Group {
            if #available(macOS 26,*),glass.enabled {
                Palette.sidebar.opacity(0.8).glassEffect(.regular,in:Rectangle())
            } else {
                Palette.sidebar
            }
        }.clipped()
            .appOverlay(alignment:.trailing) {
                Rectangle().fill(contrast == .increased ? Palette.secondaryText:Palette.sidebarEdge)
                    .frame(width:contrast == .increased ? 1:0.5)
            }
            .ignoresSafeArea(.container,edges:.vertical)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
