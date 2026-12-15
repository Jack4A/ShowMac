import AppKit
import SwiftUI

enum Palette {
    // Silver surfaces in light mode reserve plum for selection, controls and data.
    private static func adaptive(_ light:(CGFloat,CGFloat,CGFloat),_ dark:(CGFloat,CGFloat,CGFloat))->Color {
        Color(NSColor(name:nil,dynamicProvider:{appearance in
            let rgb=appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark:light
            return NSColor(srgbRed:rgb.0,green:rgb.1,blue:rgb.2,alpha:1)
        }))
    }
    // Readable strokes and links need a lighter plum than selected control fills in dark mode.
    static let violet=adaptive((0.416,0.303,0.731),(0.745,0.677,0.984))
    static let action=Color.accentColor
    static let windowBackground=NSColor(name:nil,dynamicProvider:{appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? native(0x19181E):native(0xF4F5F7)
    })
    static let canvas=Color(windowBackground)
    static let detailTop=adaptive((0.957,0.961,0.969),(0.137,0.129,0.173))
    static let primaryText=adaptive((0.141,0.141,0.149),(0.922,0.918,0.941))
    static let sidebarEdge=adaptive((0.835,0.847,0.886),(0.259,0.251,0.302))
    static let surface=adaptive((1,1,1),(0.159,0.152,0.188))
    static let inset=adaptive((0.925,0.937,0.953),(0.110,0.104,0.130))
    static let sidebarTop=adaptive((0.925,0.933,0.957),(0.204,0.176,0.200))
    static let sidebarBottom=adaptive((0.953,0.957,0.973),(0.137,0.129,0.157))
    static let selection=adaptive((0.933,0.906,0.969),(0.231,0.200,0.294))
    static let controlBackground=adaptive((0.957,0.941,0.973),(0.188,0.165,0.231))
    static let controlHover=adaptive((0.925,0.898,0.957),(0.231,0.192,0.282))
    static let controlBorder=adaptive((0.859,0.812,0.914),(0.294,0.239,0.376))
    static let border=adaptive((0.851,0.871,0.906),(0.231,0.212,0.271))
    static let highlight=adaptive((1,1,1),(0.24,0.23,0.32))
    static let warmReading=adaptive((0.66,0.31,0.025),(1,0.70,0.40))
    static let criticalReading=adaptive((0.74,0.16,0.22),(1,0.53,0.57))
    static let teal=adaptive((0.100,0.535,0.536),(0.332,0.806,0.752))
    static let rose=adaptive((0.674,0.282,0.479),(0.938,0.627,0.755))
    static let cool=adaptive((0.229,0.457,0.671),(0.532,0.746,0.940))
    static let secondaryText=Color(NSColor(name:nil,dynamicProvider:{appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? native(0xAEAAB9):native(0x5D6470)
    }))
    static let base=Color(.windowBackgroundColor)
    // Mode series keep distinct, related colors and their existing text labels.
    static func mode(_ name:String)->Color {
        switch name.components(separatedBy:" · ").first ?? name {
        case "系统自动":return violet
        case "均衡":return adaptive((0.365,0.388,0.569),(0.654,0.686,0.839))
        case "性能","散热优先":return cool
        case "节能":return adaptive((0.384,0.502,0.451),(0.635,0.769,0.686))
        case "静音","安静优先":return teal
        case "手动转速","指定转速":return adaptive((0.39,0.43,0.54),(0.64,0.69,0.80))
        case "自定义曲线","自定义":return adaptive((0.529,0.384,0.616),(0.772,0.659,0.851))
        case "独立风扇策略":return cool
        default:return .secondary
        }
    }
    private static func native(_ hex:UInt32)->NSColor {
        NSColor(srgbRed:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255,alpha:1)
    }
    static func navigationIcon(dark:Bool,selected:Bool)->NSColor {
        native(selected ? (dark ? 0xBEADFB:0x6A4DBA):(dark ? 0xB4B1C1:0x71788C))
    }
    static func navigationText(dark:Bool,selected:Bool)->NSColor {
        native(selected ? (dark ? 0xF0EDF7:0x513A97):(dark ? 0xCAC5D1:0x56606E))
    }
    static func navigationSelection(dark:Bool)->NSColor {native(dark ? 0x4C4550:0xFFFFFF)}
    static func navigationSelectionTop(dark:Bool)->NSColor {native(dark ? 0x544D58:0xFFFFFF)}
    static func navigationSelectionBottom(dark:Bool)->NSColor {native(dark ? 0x443D48:0xFFFFFF)}
}
