import SwiftUI

/// Most symbols are labels. Only a status or chart legend needs an explicit tint.
struct AppGlyph:View {
    let name:String
    let tint:Color
    let size:CGFloat

    init(_ name:String,tint:Color=Palette.secondaryText,size:CGFloat=19) {
        self.name=name
        self.tint=tint
        self.size=size
    }

    var body:some View {
        Image(systemName:AppSymbols.resolve(name))
            .renderingMode(.template)
            .font(.system(size:size*0.74,weight:.medium))
            .foregroundColor(tint).frame(width:size,height:size)
            .accessibilityHidden(true)
    }
}
