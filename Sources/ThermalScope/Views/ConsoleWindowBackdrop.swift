import SwiftUI

/// The sidebar sits on the same opaque canvas as the title bar and content.
struct ConsoleSidebarBackdrop:View {
    private var glass=GlassPreference()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body:some View {
        let shape=RoundedRectangle(cornerRadius:18,style:.continuous)
        Group {
            if glass.enabled {GlassPanelBackdrop(radius:18)}
            else {shape.fill(Color.primary.opacity(scheme == .dark ? 0.036:0.032))}
        }
            .appOverlay {
                if contrast == .increased {shape.strokeBorder(Palette.secondaryText,lineWidth:1)}
            }
            .padding(6).ignoresSafeArea(.container,edges:.vertical)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
