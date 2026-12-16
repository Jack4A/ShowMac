import AppKit
import SwiftUI
import ThermalCore

func valueText(_ value:Double?,_ format:String="%.0f")->String { value.map { String(format:format,$0) } ?? "—" }

struct PreferencesPage:View {
    @ObservedObject var model:AppModel
    @ObservedObject private var lid:ClamshellModeModel
    @Environment(\.consoleLayout) private var layout

    init(model:AppModel) {self.model=model;lid=model.clamshell}

    var body:some View {
        VStack(alignment:.leading,spacing:layout.short ? 16:22) {
            settingsGroup("外观与语言") {
                ThemeChooser(theme:$model.theme)
                    .padding(.top,layout.short ? 16:20).padding(.bottom,14)
                SettingsDivider()
                SettingsRow("界面语言") {
                    AppChoicePicker(title:L("界面语言"),selection:$model.language,
                                    choices:AppLanguage.allCases.map{AppChoice($0.rawValue,$0.title)})
                        .accessibilityIdentifier("settingsLanguage")
                }
            }
            ConsoleColumns(threshold:ConsoleLayout.settingsThreshold) {
                monitoring
                settingsGroup("关于与更新") {
                    AppUpdateSettings(updates:model.updates,extraRows:(showLid ? 1:0)+(showTurbo ? 1:0))
                }
            }
        }.appControlSize(.small)
    }

    // A desktop has no lid. Keep the control available for an active rule or
    // an unreadable power state so it can still be stopped or diagnosed.
    private var showLid:Bool {
        !AppDistribution.isAppStore && (lid.environment?.portable != false || lid.isEnabled ||
            lid.changing || lid.status.failed || lid.automaticIssue != nil)
    }

    private var showTurbo:Bool {!AppDistribution.isAppStore && !ControlAvailability.isAppleSilicon}

    private var monitoring:some View {
        settingsGroup("运行与监测") {
            LoginItemSettings(login:model.loginItem)
            SettingsDivider()
            SettingsRow("采样频率") {
                AppSegmentedPicker(title:L("采样频率"),selection:model.interval,
                    choices:[AppChoice(2.0,L("2 秒")),AppChoice(5.0,L("5 秒"))],
                    expands:true,onSelect:{if model.interval != $0 {model.interval=$0}})
                    .frame(width:132).accessibilityIdentifier("samplingInterval")
                AppIconButton(title:L("刷新读数"),symbol:"arrow.clockwise"){model.refresh()}
                    .disabled(model.busy)
            }
            SettingsDivider()
            WakeButton(session:model.wake,observer:model.processes,embedded:true).modifier(SettingsRowSize())
            if showLid {
                SettingsDivider()
                ClamshellModeSettings(mode:lid,busy:model.busy,embedded:true).modifier(SettingsRowSize())
            }
            if showTurbo {
                SettingsDivider()
                TurboSettings(model:model).modifier(SettingsRowSize())
            }
        }
    }

    private func settingsGroup<Content:View>(_ title:String,@ViewBuilder content:()->Content)->some View {
        VStack(alignment:.leading,spacing:9) {
            Text(L(title)).font(AppTypography.section).padding(.leading,3)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment:.leading,spacing:0,content:content)
                .frame(maxWidth:.infinity,alignment:.leading)
                .padding(.horizontal,18).modifier(NeutralPanelSurface())
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

struct SettingsRowSize:ViewModifier {
    @Environment(\.consoleLayout) private var layout
    func body(content:Content)->some View {
        content.padding(.vertical,7).frame(minHeight:layout.settingsRowHeight)
    }
}

struct SettingsRow<Controls:View>:View {
    let title:String
    let controls:Controls
    init(_ title:String,@ViewBuilder controls:()->Controls) {
        self.title=title;self.controls=controls()
    }
    var body:some View {
        HStack(spacing:10) {
            Text(L(title)).font(AppTypography.body)
            Spacer(minLength:8)
            controls
        }.modifier(SettingsRowSize())
    }
}

struct SettingsDivider:View {
    var body:some View {Divider().frame(height:1).opacity(0.48)}
}

private struct ThemeChooser:View {
    @Binding var theme:String
    @Environment(\.consoleLayout) private var layout
    private var options:[AppChoice<String>] {
        [AppChoice("system",L("跟随系统")),AppChoice("light",L("浅色")),AppChoice("dark",L("深色"))]
    }
    var body:some View {
        HStack(spacing:layout.short ? 14:18) {
            ForEach(options,id:\.value) {option in
                ThemeButton(option:option,selected:theme==option.value) {
                    if theme != option.value {theme=option.value}
                }
            }
        }.accessibilityElement(children:.contain)
            .accessibilityLabel(L("主题")).accessibilityIdentifier("appTheme")
    }
}

private struct ThemeButton:View {
    let option:AppChoice<String>
    let selected:Bool
    let choose:()->Void
    @Environment(\.consoleLayout) private var layout
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered=false
    var body:some View {
        let shape=RoundedRectangle(cornerRadius:11,style:.continuous)
        let edge=selected ? Palette.primaryText:(hovered || contrast == .increased ? Palette.secondaryText:Palette.border)
        Button(action:choose) {
            VStack(spacing:9) {
                ZStack {
                    ThemeThumbnail(dark:option.value=="dark")
                    if option.value=="system" {
                        ThemeThumbnail(dark:true).mask(HStack(spacing:0) {Color.clear;Color.black})
                    }
                }
                .frame(height:min(200,max(86,(layout.width*0.136).rounded())))
                .clipShape(shape)
                .appOverlay {shape.strokeBorder(edge,lineWidth:selected ? 2:(hovered ? 1.4:0.7))}
                .accessibilityHidden(true)
                HStack(spacing:5) {
                    if selected {
                        Image(systemName:"checkmark.circle.fill").font(.system(size:12))
                    }
                    Text(option.title).font(AppTypography.body.weight(selected ? .semibold:.regular))
                }.foregroundColor(selected ? Palette.primaryText:Palette.secondaryText)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover{hovered=$0}
            .accessibilityLabel(option.title)
            .accessibilityIdentifier("appTheme."+option.value)
            .accessibilityAddTraits(selected ? .isSelected:[])
    }
}

/// An abstract miniature of the console. Its colors stay fixed when the host
/// switches appearance, including the two halves of the system preview.
private struct ThemeThumbnail:View {
    let dark:Bool

    var body:some View {
        GeometryReader {proxy in
            let width=proxy.size.width,height=proxy.size.height
            let inset=height*0.08
            let surface=Color(Palette.native(dark ? 0x34343F:0xFFFFFF))
            let ink=Color(Palette.native(dark ? 0xD0D0DB:0x62626C))
            let accent=Color(Palette.native(dark ? 0xB4CBE6:0x435B78))
            HStack(spacing:0) {
                VStack(alignment:.leading,spacing:height*0.075) {
                    HStack(spacing:height*0.025) {
                        ForEach(0..<3,id:\.self) {_ in
                            Circle().fill(ink.opacity(0.48)).frame(width:height*0.035,height:height*0.035)
                        }
                    }
                    Capsule().fill(ink.opacity(0.23)).frame(height:height*0.09)
                    ForEach(0..<3,id:\.self) {_ in
                        Capsule().fill(ink.opacity(0.32)).frame(width:width*0.105,height:height*0.026)
                    }
                    Spacer(minLength:0)
                    Capsule().fill(ink.opacity(0.32)).frame(width:width*0.075,height:height*0.026)
                }.padding(height*0.07).frame(width:width*0.205)
                    .background(surface.opacity(0.8))
                VStack(alignment:.leading,spacing:inset) {
                    Capsule().fill(ink.opacity(0.58)).frame(width:width*0.18,height:height*0.048)
                    HStack(spacing:inset*0.7) {
                        ForEach(0..<3,id:\.self) {_ in
                            RoundedRectangle(cornerRadius:height*0.05,style:.continuous).fill(surface)
                        }
                    }.frame(height:height*0.21)
                    GeometryReader {area in
                        let w=area.size.width,h=area.size.height
                        let trend=Path {path in
                            path.move(to:CGPoint(x:0,y:0.74*h))
                            path.addCurve(to:CGPoint(x:0.48*w,y:0.52*h),control1:CGPoint(x:0.24*w,y:0.74*h),control2:CGPoint(x:0.22*w,y:0.08*h))
                            path.addCurve(to:CGPoint(x:w,y:0.19*h),control1:CGPoint(x:0.73*w,y:0.94*h),control2:CGPoint(x:0.70*w,y:0.06*h))
                        }
                        Path {path in
                            path.addPath(trend)
                            path.addLine(to:CGPoint(x:w,y:h))
                            path.addLine(to:CGPoint(x:0,y:h))
                        }.fill(LinearGradient(gradient:Gradient(colors:[accent.opacity(0.28),accent.opacity(0.02)]),startPoint:.top,endPoint:.bottom))
                        trend.stroke(accent,lineWidth:max(1.4,height*0.015))
                    }.padding(inset*0.75)
                        .appBackground(surface,in:RoundedRectangle(cornerRadius:height*0.065,style:.continuous))
                }.padding(inset)
            }.background(Color(Palette.native(dark ? 0x19191F:0xEAEAEE)))
        }
    }
}
