import AppKit
import SwiftUI

enum Palette {
    private static func adaptive(_ light:UInt32,_ dark:UInt32)->Color {
        Color(NSColor(name:nil,dynamicProvider:{appearance in
            native(appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark:light)
        }))
    }
    // Surfaces are neutral. Reserve color for actions, series and warning levels.
    static let accent=adaptive(0xA52A78,0xFF9BD5)
    // Existing controls refer to the historical name of the accent.
    static let violet=accent
    static let primaryAction=adaptive(0xB32580,0xB32980)
    static let action=Color.accentColor
    static let windowBackground=NSColor(name:nil,dynamicProvider:{appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? native(0x19191F):native(0xF0F1F4)
    })
    static let canvas=Color(windowBackground)
    static let primaryText=adaptive(0x212127,0xF6F6F8)
    static let secondaryText=adaptive(0x595A65,0xBDBDC8)
    static let sidebarEdge=adaptive(0xDCDCE1,0x41414B)
    static let surface=adaptive(0xFFFFFF,0x26262E)
    static let inset=adaptive(0xECECF0,0x1F1F26)
    static let segment=adaptive(0xFFFFFF,0x484851)
    static let selection=adaptive(0xF7E6F0,0x493044)
    static let controlBackground=inset
    static let controlHover=adaptive(0xE5E5EB,0x3B3B46)
    static let controlBorder=border
    static let border=adaptive(0xD7D7DE,0x484852)
    static let highlight=adaptive(0xFFFFFF,0x393940)
    static let warmReading=adaptive(0xA24900,0xFFC280)
    static let criticalReading=adaptive(0xB42338,0xFF98A1)
    static let teal=adaptive(0x00776C,0x60E0CB)
    static let rose=adaptive(0x934567,0xF2B3CC)
    static let cool=adaptive(0x1967B9,0x7ACBFF)
    static let base=Color(.windowBackgroundColor)
    // Mode series keep distinct, related colors and their existing text labels.
    static func mode(_ name:String)->Color {
        switch name.components(separatedBy:" · ").first ?? name {
        case "系统自动":return accent
        case "均衡":return adaptive(0x536195,0xA7AFD6)
        case "性能","散热优先":return cool
        case "节能":return adaptive(0x48745D,0xA2C4AF)
        case "静音","安静优先":return teal
        case "手动转速","指定转速":return adaptive(0x596881,0xA3B0CC)
        case "自定义曲线","自定义":return adaptive(0x735498,0xC5A8D9)
        case "独立风扇策略":return cool
        default:return .secondary
        }
    }
    static func native(_ hex:UInt32)->NSColor {
        NSColor(srgbRed:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255,alpha:1)
    }
    static func navigationIcon(dark:Bool,selected:Bool)->NSColor {
        selected ? navigationText(dark:dark,selected:true):native(dark ? 0xBDBDC9:0x61616D)
    }
    static func navigationText(dark:Bool,selected:Bool)->NSColor {
        native(selected ? (dark ? 0xF9F9FC:0x202027):(dark ? 0xDFDFE5:0x3E3E48))
    }
    static func navigationSelection(dark:Bool)->NSColor {native(dark ? 0x393940:0xE7E7EB)}
}
