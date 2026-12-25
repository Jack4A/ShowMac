import AppKit

/// SF Symbols names evolve independently of the app's deployment target.
enum AppSymbols {
    private static let cache:NSCache<NSString,NSString> = {
        let cache=NSCache<NSString,NSString>();cache.countLimit=128;return cache
    }()
    static func resolve(_ name:String)->String {
        if let cached=cache.object(forKey:name as NSString) {return cached as String}
        let fallback:String
        switch name {
        case "thermometer.medium","thermometer.low","thermometer.high":fallback="thermometer"
        case "fanblades","fanblades.fill":fallback="wind"
        case "sensor","sensor.fill":fallback="waveform"
        case "gauge.with.dots.needle.50percent":fallback="speedometer"
        case "macwindow","menubar.rectangle","rectangle.expand.vertical":fallback="rectangle"
        case "chart.xyaxis.line","chart.line.uptrend.xyaxis":fallback="chart.bar"
        case "memorychip","cpu.fill":fallback="cpu"
        case "desktopcomputer":fallback="display"
        case "shield.lefthalf.fill","shield.lefthalf.filled":fallback="shield"
        case "battery.75percent","battery.100percent":fallback="battery.100"
        case "waveform.path.ecg":fallback="waveform.path"
        case "gearshape.fill","gearshape":fallback="gear"
        case "wrench.and.screwdriver":fallback="wrench"
        case "bolt.badge.clock":fallback="bolt"
        case "chart.bar.fill":fallback="chart.bar"
        case "powerplug":fallback="bolt.fill"
        case "cable.connector":fallback="arrow.down.circle"
        case "square.3.layers.3d":fallback="display"
        case "arrow.down.to.line":fallback="arrow.down"
        case "arrow.up.to.line":fallback="arrow.up"
        case "power.circle":fallback="power"
        case "macwindow.on.rectangle":fallback="rectangle.stack"
        case "sparkles":fallback="star.fill"
        default:fallback="circle"
        }
        let result=NSImage(systemSymbolName:name,accessibilityDescription:nil) != nil ? name:fallback
        cache.setObject(result as NSString,forKey:name as NSString)
        return result
    }

    static func fittedRect(_ source:NSSize,in box:NSRect)->NSRect {
        guard source.width>0,source.height>0 else{return .zero}
        let factor=min(box.width/source.width,box.height/source.height)
        let w=source.width*factor,h=source.height*factor
        return NSRect(x:box.midX-w/2,y:box.midY-h/2,width:w,height:h)
    }

    /// A fixed square keeps adjacent values aligned without stretching wide symbols.
    static func menuImage(_ symbol:String,title:String?=nil)->NSImage? {
        let image=NSImage(systemSymbolName:resolve(symbol),accessibilityDescription:title)
        return image?.withSymbolConfiguration(.init(pointSize:16,weight:.medium)) ?? image
    }
}
