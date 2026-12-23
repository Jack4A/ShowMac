import AppKit
import SwiftUI

/// The app and its widgets use the same ink for a given type of reading.
/// Pink is reserved for the app's interactive accent.
public enum ReadingColors {
    private static func adaptive(_ light:UInt32,_ dark:UInt32)->Color {
        Color(NSColor(name:nil,dynamicProvider:{appearance in
            let rgb=appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark:light
            return NSColor(srgbRed:Double(rgb>>16)/255,green:Double((rgb>>8)&255)/255,
                           blue:Double(rgb&255)/255,alpha:1)
        }))
    }
    public static let jade=adaptive(0x00745F,0x64D5B3)
    public static let iris=adaptive(0x7051A5,0xC2A7F1)
    public static let gold=adaptive(0x94600D,0xE8BA68)
    public static let graphite=adaptive(0x4D4D4D,0xD1D1D1)
}
