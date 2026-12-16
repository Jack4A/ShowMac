import SwiftUI

enum AppTypography {
    static let title=Font.system(size:25,weight:.bold)
    static let section=Font.system(size:14,weight:.semibold)
    static let body=Font.system(size:13)
    static let caption=Font.system(size:12)
    static let sidebar=Font.system(size:13,weight:.medium)
    static func number(_ size:CGFloat,weight:Font.Weight = .medium)->Font {
        .system(size:size,weight:weight).monospacedDigit()
    }
}

struct ConsoleHeading:ViewModifier {
    @Environment(\.consoleLayout) private var layout
    func body(content:Content)->some View {
        content.font(.system(size:layout.wide ? 23:20,weight:.semibold))
            .accessibilityAddTraits(.isHeader)
    }
}
