import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count == 2 else {fatalError("Usage: swift make-icon.swift <output.iconset>")}
let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
let master=root.appendingPathComponent("Resources/AppIcon.png")
guard let source=CGImageSourceCreateWithURL(master as CFURL,nil),
      let artwork=CGImageSourceCreateImageAtIndex(source,0,nil),
      artwork.width==1024,artwork.height==1024 else {fatalError("Expected a 1024 × 1024 AppIcon.png")}
let iconset=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:iconset,withIntermediateDirectories:true)

// At 16 px the master stroke is only 0.65 px wide. Align the white trace
// with pixel centers and simplify the pedestal to keep the silhouette legible.
func drawSmallIcon(_ context:CGContext) {
    func tile(_ rect:CGRect,_ radius:CGFloat,_ color:CGColor) {
        context.setFillColor(color)
        context.addPath(CGPath(roundedRect:rect,cornerWidth:radius,cornerHeight:radius,transform:nil))
        context.fillPath()
    }
    tile(CGRect(x:1,y:1,width:14,height:14),3.3,CGColor(gray:0.97,alpha:1))
    tile(CGRect(x:7,y:3,width:2,height:2),0.3,CGColor(gray:0.72,alpha:1))
    tile(CGRect(x:5.5,y:2.5,width:5,height:1),0.5,CGColor(gray:0.63,alpha:1))
    tile(CGRect(x:2,y:5,width:12,height:8),2,CGColor(srgbRed:0.88,green:0.14,blue:0.68,alpha:1))
    context.setStrokeColor(CGColor(gray:1,alpha:1))
    context.setLineWidth(1.1)
    context.setLineJoin(.round)
    context.setLineCap(.round)
    context.addLines(between:[CGPoint(x:3.5,y:7.5),CGPoint(x:5.25,y:7.5),CGPoint(x:6.5,y:10.75),
                              CGPoint(x:8,y:7.5),CGPoint(x:9.5,y:10),CGPoint(x:10.75,y:7.5),CGPoint(x:12.5,y:7.5)])
    context.strokePath()
}

for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels=size*scale
        let suffix=scale==2 ? "@2x":""
        let url=iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        if pixels==artwork.width {
            try Data(contentsOf:master).write(to:url)
            continue
        }
        guard let colorSpace=CGColorSpace(name:CGColorSpace.sRGB),
              let context=CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,
                                    space:colorSpace,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
        else {fatalError("Cannot create icon canvas")}
        if pixels==16 {
            drawSmallIcon(context)
        } else {
            context.interpolationQuality = .high
            context.draw(artwork,in:CGRect(x:0,y:0,width:pixels,height:pixels))
        }
        guard let image=context.makeImage(),
              let destination=CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)
        else {fatalError("Cannot render \(url.lastPathComponent)")}
        CGImageDestinationAddImage(destination,image,nil)
        guard CGImageDestinationFinalize(destination) else {fatalError("Cannot save \(url.lastPathComponent)")}
    }
}
