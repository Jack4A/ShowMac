import AppKit

/// Vector artwork for the scan panel. Coordinates are in points about the lens centre.
/// The orbits show activity, never a percentage of an unknown number of files.
struct ScanArtwork {
    let animated:Bool
    let dark:Bool
    private static let space=CGColorSpace(name:CGColorSpace.sRGB)!
    private static let turn=2*CGFloat.pi
    private let jade:UInt32=0x00745F,mint:UInt32=0x64D5B3

    private func color(_ rgb:UInt32,_ alpha:CGFloat=1)->CGColor {
        CGColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:alpha)
    }
    private func gradient(_ colors:[CGColor])->CGGradient {
        CGGradient(colorsSpace:Self.space,colors:colors as CFArray,locations:nil)!
    }
    private func disc(_ radius:CGFloat,_ center:CGPoint = .zero)->CGRect {
        CGRect(x:center.x-radius,y:center.y-radius,width:radius*2,height:radius*2)
    }
    private func glow(_ ctx:CGContext,_ point:CGPoint,_ radius:CGFloat,_ rgb:UInt32,_ alpha:CGFloat) {
        ctx.drawRadialGradient(gradient([color(rgb,alpha),color(rgb,alpha*0.34),color(rgb,0)]),
                               startCenter:point,startRadius:0,endCenter:point,endRadius:radius,options:[])
    }

    // Each texture is drawn once per appearance. Core Animation moves the layers
    // on the compositor, without a display-link callback or a SwiftUI timer.
    private func sprite(_ width:Int,_ height:Int,_ paint:(CGContext)->Void)->CALayer {
        let layer=CALayer()
        layer.bounds=CGRect(x:0,y:0,width:width,height:height)
        guard let ctx=CGContext(data:nil,width:2*width,height:2*height,bitsPerComponent:8,bytesPerRow:0,
                                space:Self.space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else{return layer}
        ctx.scaleBy(x:2,y:2)
        ctx.translateBy(x:CGFloat(width)/2,y:CGFloat(height)/2)
        ctx.setLineCap(.round);ctx.setLineJoin(.round)
        paint(ctx)
        layer.contents=ctx.makeImage()
        layer.contentsScale=2
        return layer
    }

    private func loop(_ layer:CALayer,_ property:String,_ values:[Any],_ duration:Double,offset:Double=0) {
        guard animated else{return}
        let animation=CAKeyframeAnimation(keyPath:property)
        animation.values=values;animation.duration=duration
        animation.repeatCount = .infinity
        animation.timeOffset=offset*duration
        layer.add(animation,forKey:property)
    }

    func build(subject:ScanSubject?=nil)->(root:CALayer,halo:CALayer) {
        let stage=CALayer()
        let halo=sprite(680,300) {ctx in
            ctx.scaleBy(x:1.8,y:1)
            glow(ctx,CGPoint(x:-34,y:0),146,jade,dark ? 0.19:0.08)
            glow(ctx,CGPoint(x:46,y:6),136,mint,dark ? 0.11:0.06)
        }
        stage.addSublayer(halo)
        loop(halo,"opacity",[0.72,1,0.72],3)
        for side:CGFloat in [-1,1] {streams(stage,side:side)}

        if let subject,let badge=subject.badge,let plate=ScanSubject.drive,let light=ScanSubject.halo {
            stack(stage,plate:plate,badge:badge,light:light)
            return (stage,halo)
        }
        let front=CALayer()
        for i in 0..<2 {orbit(stage,front:front,index:i)}
        let lens=CALayer()
        stage.addSublayer(lens)
        loop(lens,"transform.scale",[1,1.024,1,0.986,1],4)
        lens.addSublayer(sprite(260,260,lensBody))
        let sweep=sprite(226,226,scanner)
        loop(sweep,"transform.rotation.z",[0,Self.turn],4.8)
        lens.addSublayer(sweep)
        let globe=sprite(180,180,wireframe)
        loop(globe,"transform.rotation.z",[-0.36,-0.08,0.14,-0.08,-0.36],7.5)
        lens.addSublayer(globe)
        lens.addSublayer(sprite(180,180,glass))
        stage.addSublayer(front)
        return (stage,halo)
    }

    /// The idle artwork uses the same 520 × 330 scene. Each glass plate has its
    /// own offset so the scan opens the stack rather than stretching the image.
    private func stack(_ stage:CALayer,plate:CGImage,badge:CGImage,light:CGImage) {
        let group=CALayer()
        group.setAffineTransform(CGAffineTransform(scaleX:0.9,y:0.9))
        stage.addSublayer(group)
        func add(_ image:CGImage,y:CGFloat)->CALayer {
            let layer=CALayer()
            layer.bounds=CGRect(x:0,y:0,width:image.width/2,height:image.height/2)
            layer.contents=image;layer.contentsScale=2;layer.position=CGPoint(x:0,y:y)
            group.addSublayer(layer)
            return layer
        }
        add(light,y:0).opacity=Float(ScanSubject.haloOpacity)
        _=add(plate,y:-57)
        let middle=add(plate,y:-33)
        let top=add(plate,y:-9)
        let emblem=add(badge,y:53)
        loop(middle,"transform.translation.y",[0,5,8,5,0],3.2)
        for layer in [top,emblem] {loop(layer,"transform.translation.y",[0,10,16,10,0],3.2)}
        guard animated else{return}
        let beam=sprite(434,98) {ctx in
            let clear=color(mint,0)
            let light=gradient([clear,color(0xC5F7E6),color(0xFFFFFF),color(0xC5F7E6),clear])
            ctx.saveGState()
            ctx.setShadow(offset:.zero,blur:8,color:color(mint))
            ctx.setStrokeColor(color(0x86E7C5,0.66));ctx.setLineWidth(1.3)
            ctx.strokeEllipse(in:CGRect(x:-179,y:-31,width:358,height:62))
            ctx.restoreGState()
            ctx.scaleBy(x:1,y:0.09)
            glow(ctx,.zero,192,mint,0.66)
            ctx.clip(to:CGRect(x:-210,y:-11,width:420,height:22))
            ctx.drawLinearGradient(light,start:CGPoint(x:-210,y:0),end:CGPoint(x:210,y:0),options:[])
        }
        group.addSublayer(beam)
        let y:[CGFloat]=[-66,-38,30,87,107,87,30,-38,-66]
        loop(beam,"position",y.map{NSValue(point:CGPoint(x:0,y:$0))},2.8)
        loop(beam,"opacity",[0,1,1,1,0.3,1,1,1,0],2.8)
    }

    private func streams(_ stage:CALayer,side:CGFloat) {
        let rgb:UInt32=side>0 ? (dark ? mint:jade):(dark ? 0xBABABA:0x727272)
        let field=CALayer()
        stage.addSublayer(field)
        func point(_ u:CGFloat,_ band:CGFloat)->CGPoint {
            let y=(sin(6.6*u+band*0.58+side)*25+sin(3.2*u-side)*14+band*17)*(0.44+u)
            return CGPoint(x:side*(54+292*u),y:y)
        }
        let strands=sprite(700,250) {ctx in
            for line in -6...6 {
                let band=CGFloat(line)/6
                ctx.beginPath()
                for i in 0...72 {
                    let u=CGFloat(i)/72,p=point(u,band)
                    if i==0 {ctx.move(to:p)} else {ctx.addLine(to:p)}
                }
                ctx.setStrokeColor(color(rgb,(dark ? 0.17:0.13)*(1-abs(band)*0.55)))
                ctx.setLineWidth(line==0 ? 1:0.55)
                ctx.strokePath()
            }
            ctx.setBlendMode(.destinationIn)
            ctx.drawLinearGradient(gradient([color(rgb),color(rgb,0)]),
                                   start:CGPoint(x:210*side,y:0),end:CGPoint(x:346*side,y:0),
                                   options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        }
        field.addSublayer(strands)
        loop(field,"transform.rotation.z",[-0.06,0.05,0.09,0.05,-0.06],side>0 ? 6:7)
        loop(field,"transform.scale.y",[0.82,1,1.15,1,0.82],4.8)
        for i in 0..<57 {
            let seed=CGFloat(i)
            let position=(seed*0.618034).truncatingRemainder(dividingBy:1)
            let band=sin(seed*2.7)*(i%3==0 ? 3.1:1.2)
            let dot=CALayer()
            let size:CGFloat=i%11==0 ? 4:(i%4==0 ? 3:1.8)
            dot.bounds=CGRect(x:0,y:0,width:size,height:size)
            dot.backgroundColor=color(rgb,dark ? 0.96:0.8)
            if i%11==0 {dot.setAffineTransform(CGAffineTransform(rotationAngle:0.75))}
            else {dot.cornerRadius=size/2}
            dot.position=point(1-position,band)
            dot.opacity=Float(sin(.pi*position))
            field.addSublayer(dot)
            if animated {
                let speed=2.3+Double(i%7)*0.38
                let points=(0...24).map{NSValue(point:point(1-CGFloat($0)/24,band))}
                loop(dot,"position",points,speed,offset:position)
                loop(dot,"opacity",[0,0.55,0.95,0.90,0.35,0],speed,offset:position)
            }
        }
    }

    // The two halves of a tilted orbit pass behind and in front of the lens.
    private func orbit(_ stage:CALayer,front:CALayer,index:Int) {
        let primary=index==0
        let rgb:UInt32=primary ? (dark ? mint:jade):(dark ? 0xEEEEEE:0x707070)
        let width:CGFloat=primary ? 152:133
        let height:CGFloat=primary ? 52:70
        let tilt:CGFloat=primary ? 0.33:-0.52
        let duration=primary ? 4.2:5.4
        for near in [false,true] {
            let group=CALayer()
            group.setAffineTransform(CGAffineTransform(rotationAngle:tilt))
            let line=sprite(320,152) {ctx in
                ctx.scaleBy(x:1,y:height/width)
                ctx.addArc(center:.zero,radius:width,startAngle:near ? .pi:0,endAngle:near ? Self.turn:.pi,clockwise:false)
                ctx.setStrokeColor(color(rgb,dark ? 0.53:0.4))
                ctx.setLineWidth(1.7)
                ctx.strokePath()
            }
            group.addSublayer(line)
            let comet=sprite(42,42) {ctx in
                glow(ctx,.zero,18,rgb,0.95)
                ctx.setFillColor(color(0xFFFFFF));ctx.fillEllipse(in:disc(3.4))
                ctx.setStrokeColor(color(rgb,0.86));ctx.setLineWidth(1.3);ctx.strokeEllipse(in:disc(4.0))
            }
            var path=[NSValue](),opacity=[Double]()
            for i in 0...96 {
                let theta=CGFloat(i)*Self.turn/96*(primary ? 1:-1)+(primary ? 2.57:0.84)
                path.append(NSValue(point:CGPoint(x:width*cos(theta),y:height*sin(theta))))
                opacity.append((sin(theta)<0)==near ? 1:0)
            }
            comet.position=path[0].pointValue
            comet.opacity=Float(opacity[0])
            group.addSublayer(comet)
            (near ? front:stage).addSublayer(group)
            loop(comet,"position",path,duration)
            loop(comet,"opacity",opacity,duration)
            loop(group,"transform.rotation.z",[tilt-0.09,tilt,tilt+0.09,tilt,tilt-0.09],duration*1.5)
        }
    }

    private func lensBody(_ ctx:CGContext) {
        glow(ctx,.zero,128,jade,0.54)
        ctx.saveGState()
        ctx.addEllipse(in:disc(88));ctx.clip()
        let body=gradient([color(0xD5F8EC),color(0x259D81),color(0x0C5F4C),color(0x0D3129),color(0x3EA78F)])
        ctx.drawLinearGradient(body,start:CGPoint(x:32,y:84),end:CGPoint(x:-38,y:-82),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
        glow(ctx,CGPoint(x:65,y:-20),94,0x8DEBCB,0.92)
        glow(ctx,CGPoint(x:-58,y:35),94,0xC0F1D9,0.9)
        ctx.restoreGState()
    }

    private func scanner(_ ctx:CGContext) {
        ctx.saveGState()
        ctx.addEllipse(in:disc(88));ctx.clip()
        glow(ctx,CGPoint(x:79,y:0),58,0xF2FFF8,0.84)
        for i in 0..<36 {
            let a=CGFloat(i)/36
            ctx.move(to:.zero)
            ctx.addArc(center:.zero,radius:85,startAngle:-a*1.7,endAngle:-(a+0.031)*1.7,clockwise:true)
            ctx.closePath()
            ctx.setFillColor(color(0xD6FFED,(1-a)*(1-a)*0.42))
            ctx.fillPath()
        }
        ctx.restoreGState()
        // Instrument ticks and travelling highlights.
        for i in 0..<96 {
            let a=CGFloat(i)*Self.turn/96
            let n=CGPoint(x:cos(a),y:sin(a))
            let intensity=pow(max(0,cos(a)),12)
            let r:CGFloat=i%8==0 ? 107:103
            ctx.move(to:CGPoint(x:n.x*100,y:n.y*100))
            ctx.addLine(to:CGPoint(x:n.x*r,y:n.y*r))
            ctx.setStrokeColor(color(dark ? 0xE0E0E0:0x6A6A6A,0.25+0.62*intensity))
            ctx.strokePath()
        }
        ctx.setLineWidth(2.4)
        for start in [CGFloat(0),CGFloat.pi] {
            ctx.setStrokeColor(color(dark ? 0x9BF3D7:0x00745F,0.86))
            ctx.addArc(center:.zero,radius:94,startAngle:start-0.82,endAngle:start,clockwise:false)
            ctx.strokePath()
        }
    }

    private func wireframe(_ ctx:CGContext) {
        ctx.saveGState()
        ctx.addEllipse(in:disc(87));ctx.clip()
        ctx.setLineWidth(0.65)
        for i in 0..<17 {
            let u=CGFloat(i)/17
            let y=cos(u * .pi)*86
            let r=sin(u * .pi)*86
            ctx.setStrokeColor(color(0xE6FFF3,0.24))
            ctx.setLineWidth(0.62)
            ctx.strokeEllipse(in:CGRect(x:-r,y:y-r*0.30,width:2*r,height:r*0.60))
        }
        ctx.restoreGState()
    }

    private func glass(_ ctx:CGContext) {
        ctx.saveGState()
        ctx.addEllipse(in:disc(88));ctx.clip()
        let glass=gradient([color(0xFFFFFF,0.40),color(0xD8FFED,0.06),color(0xFFFFFF,0)])
        ctx.drawLinearGradient(glass,start:CGPoint(x:0,y:86),end:CGPoint(x:5,y:16),options:[])
        ctx.restoreGState()
        ctx.setLineWidth(1.3)
        ctx.setStrokeColor(color(0xFFFFFF,0.78));ctx.strokeEllipse(in:disc(87.4))
        ctx.setStrokeColor(color(0xE6FFF6,0.43));ctx.strokeEllipse(in:disc(68))
        let inner=gradient([color(0x1E5145,0.84),color(0x143B34,0.84),color(0x24816B,0.82)])
        ctx.drawRadialGradient(inner,startCenter:CGPoint(x:0,y:6),startRadius:0,endCenter:.zero,endRadius:56,options:[])
        ctx.setStrokeColor(color(0xE1FFF0,0.60));ctx.strokeEllipse(in:disc(56))
    }
}
