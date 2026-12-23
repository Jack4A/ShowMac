import AppKit
import SwiftUI
import WidgetUI

enum Palette {
    private static func adaptive(_ light:UInt32,_ dark:UInt32)->Color {
        Color(NSColor(name:nil,dynamicProvider:{appearance in
            native(appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark:light)
        }))
    }
    // Keep large areas and labels achromatic, including in dark appearance.
    static let windowBackground=NSColor(name:nil,dynamicProvider:{appearance in
        appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? native(0x1C1C1C):native(0xF5F5F5)
    })
    static let canvas=Color(windowBackground)
    static let primaryText=adaptive(0x1D1D1D,0xF5F5F5)
    static let secondaryText=adaptive(0x606060,0xBDBDBD)
    static let sidebar=adaptive(0xEEEEEE,0x242424)
    static let sidebarEdge=adaptive(0xD6D6D6,0x424242)
    static let surface=adaptive(0xFFFFFF,0x2A2A2A)
    static let popover=adaptive(0xFAFAFA,0x343434)
    static let inset=adaptive(0xF0F0F0,0x212121)
    static let segment=adaptive(0xFFFFFF,0x505050)
    static let selection=adaptive(0xE6E6E6,0x444444)
    static let controlBackground=adaptive(0xEDEDED,0x383838)
    static let controlHover=adaptive(0xE7E7E7,0x464646)
    static let controlBorder=border
    static let border=adaptive(0xD9D9D9,0x494949)

    private static let lightPink:UInt32=0xBF147F, darkPink:UInt32=0xFF96D5
    static let accent=adaptive(lightPink,darkPink)
    static let jade=ReadingColors.jade
    static let graphite=ReadingColors.graphite
    // Existing controls refer to the historical name of the accent.
    static let violet=accent
    static let primaryAction=adaptive(lightPink,0xC21686)
    static let action=Color.accentColor
    static let warmReading=adaptive(0xA24900,0xFFC280)
    static let criticalReading=adaptive(0xB42338,0xFF98A1)

    static let plum=ReadingColors.iris
    static let ochre=ReadingColors.gold
    static func mode(_ name:String)->Color {
        switch name.components(separatedBy:" · ").first ?? name {
        case "系统自动":return graphite
        case "均衡":return jade
        case "性能","散热优先":return ochre
        case "节能":return adaptive(0x52772D,0xB6D875)
        case "静音","安静优先":return adaptive(0x007677,0x70D6D1)
        case "手动转速","指定转速":return adaptive(0x925F4F,0xDAAD98)
        case "自定义曲线","自定义":return plum
        case "独立风扇策略":return adaptive(0x555C96,0xBBBFF9)
        default:return .secondary
        }
    }
    private static func native(_ hex:UInt32)->NSColor {
        NSColor(srgbRed:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255,alpha:1)
    }
    static func navigationIcon(dark:Bool,selected:Bool)->NSColor {
        selected ? native(dark ? darkPink:lightPink):native(dark ? 0xC5C5C5:0x555555)
    }
    static func navigationText(dark:Bool,selected:Bool)->NSColor {
        native(selected ? (dark ? 0xFFFFFF:0x151515):(dark ? 0xE5E5E5:0x303030))
    }
    static func navigationSelection(dark:Bool)->NSColor {native(dark ? 0x414141:0xDADADA)}
}
