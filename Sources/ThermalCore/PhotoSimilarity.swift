import Foundation
import ImageIO
import CoreGraphics

/// Local candidates for manual comparison. A match does not establish byte equality.
struct PhotoFingerprint {
    let gradient:UInt64
    let brightness:[UInt8]
    let aspect:Double
    func resembles(_ other:Self)->Bool {
        guard abs(aspect/other.aspect-1)<0.08,(gradient ^ other.gradient).nonzeroBitCount<=7 else{return false}
        let difference=zip(brightness,other.brightness).reduce(0){$0+abs(Int($1.0)-Int($1.1))}
        return difference<14*brightness.count
    }
    init?(_ url:URL) {
        guard let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary),
              let image=CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:64,
                kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{return nil}
        aspect=Double(image.width)/Double(image.height)
        var pixels=[UInt8](repeating:0,count:72)
        let drawn=pixels.withUnsafeMutableBytes {buffer->Bool in
            guard let context=CGContext(data:buffer.baseAddress,width:9,height:8,bitsPerComponent:8,bytesPerRow:9,
                                        space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue) else{return false}
            context.interpolationQuality = .high
            context.draw(image,in:CGRect(x:0,y:0,width:9,height:8));return true
        }
        guard drawn else{return nil}
        brightness=pixels
        var bits:UInt64=0
        for y in 0..<8 {
            for x in 0..<8 where pixels[y*9+x]>pixels[y*9+x+1] {bits |= 1 << (y*8+x)}
        }
        gradient=bits
    }
}
