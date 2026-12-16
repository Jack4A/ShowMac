import SwiftUI

/// ShowMac's pulse on a neutral display. All positions use a 200 × 132 artboard.
struct MacIllustration:View {
    var size:CGFloat=200
    var complete=false
    var body:some View {
        ZStack {
            RoundedRectangle(cornerRadius:4).fill(Palette.border).frame(width:37,height:22).offset(y:43)
            Capsule().fill(Palette.secondaryText).frame(width:60,height:5).offset(y:54)
            screen.offset(y:-10)
            if size>=120 {
                ZStack {
                    Circle().fill(Palette.surface)
                    Circle().strokeBorder(Palette.border,lineWidth:1)
                    Image(systemName:AppSymbols.resolve(complete ? "checkmark.circle.fill":"shield.lefthalf.fill"))
                        .font(.system(size:24,weight:.semibold)).foregroundColor(Palette.violet)
                }.frame(width:44,height:44).offset(x:64,y:28)
            }
        }.frame(width:200,height:132).scaleEffect(size/200)
            .frame(width:size,height:size*0.66).accessibilityHidden(true)
    }
    private var screen:some View {
        let shape=RoundedRectangle(cornerRadius:8,style:.continuous)
        return ZStack {
            Palette.inset
            Path {path in
                path.addLines([CGPoint(x:40,y:47),CGPoint(x:55,y:47),CGPoint(x:62,y:34),
                               CGPoint(x:70,y:64),CGPoint(x:79,y:25),CGPoint(x:86,y:47),CGPoint(x:104,y:47)])
            }.stroke(Palette.violet,style:StrokeStyle(lineWidth:3.2,lineCap:.round,lineJoin:.round))
        }.frame(width:144,height:92).clipShape(shape)
            .appOverlay {shape.strokeBorder(Palette.secondaryText,lineWidth:3)}
    }
}
