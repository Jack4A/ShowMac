import SwiftUI

/// Run the sidebar material all the way under the title bar and window controls.
struct ConsoleSidebarBackdrop:View {
    @Environment(\.colorSchemeContrast) private var contrast
    var body:some View {
        GlassPanelBackdrop(radius:0,tint:.clear)
            .clipped()
            .appOverlay(alignment:.trailing) {
                Rectangle().fill(contrast == .increased ? Palette.secondaryText:Palette.border.opacity(0.68))
                    .frame(width:contrast == .increased ? 1:0.6)
            }
            .ignoresSafeArea(.container,edges:.vertical)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
