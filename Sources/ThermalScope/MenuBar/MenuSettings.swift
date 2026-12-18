import SwiftUI
import AppKit
import ThermalCore

enum MenuMetric:String,CaseIterable,Identifiable,Codable {
    case cpu,temperature,gpu,battery,fan,power,network,download,upload,tokens,tokenQuota
    var id:String { rawValue }
    var title:String {switch self {case .power:return L(MetricKind.power.title);case .cpu:return L("CPU 使用率");case .temperature:return L("CPU 温度");case .gpu:return L("GPU 温度");case .battery:return L("电池电量");case .fan:return L("风扇转速");case .network:return L("上传 + 下载");case .download:return L(MetricKind.download.title);case .upload:return L(MetricKind.upload.title);case .tokens:return L("Token 用量");case .tokenQuota:return L("额度余量")}}
    var symbol:String {switch self {case .power:return "bolt.fill";case .cpu:return "cpu";case .temperature:return "thermometer.medium";case .gpu:return "display";case .battery:return "battery.75percent";case .fan:return "fanblades";case .network:return "arrow.up.arrow.down";case .download:return MonitorAppearance.symbol(.download);case .upload:return MonitorAppearance.symbol(.upload);case .tokens:return ConsolePage.tokens.symbol;case .tokenQuota:return "chart.pie"}}
    var shortTitle:String {switch self {case .power:return "W";case .cpu:return "CPU";case .temperature:return L("温度");case .gpu:return "GPU";case .battery:return L("电池");case .fan:return L("风扇");case .network:return "↑↓";case .download:return "↓";case .upload:return "↑";case .tokens:return "Token";case .tokenQuota:return L("余量")}}
    @MainActor func value(_ readings:LiveReadings)->String {
        switch self {
        case .power:return barValue(barNumber(readings),style:.iconValue)
        case .cpu:return valueText(readings.snapshot?.cpuUsage)+"%"
        case .temperature:return valueText(readings.snapshot?.cpuTemperature)+"°"
        case .gpu:return valueText(readings.snapshot?.temperature(.gpu))+"°"
        case .battery:return valueText(readings.telemetry?.batteryPercent)+"%"
        case .fan:return valueText(readings.snapshot?.fans.compactMap(\.rpm).max())
        case .network:return NetworkMenuRates(readings.network).text
        case .download,.upload:return NetworkRateFormat(barNumber(readings)).text
        case .tokens,.tokenQuota:return "—"
        }
    }
    @MainActor func value(_ model:AppModel)->String {isToken ? model.tokenMenuReading(metric:self).text:value(model.readings)+(self == .fan ? " rpm":"")}
}

/// Both previews stay visible while the user changes menu items or the panel.
struct DisplaySettingsPage:View {
    private enum Editor {case components,cards,appearance}
    @ObservedObject var model:AppModel
    @Environment(\.consoleLayout) private var layout
    @State private var editing:MenuBarComponent?
    @State private var editor:Editor = .components
    @State private var source:MenuComponentSource = .metric(.cpu)

    private var split:Bool {layout.supportsColumns}
    // Leave enough room for both the font picker and the labeled sliders.
    private var expandedEditor:Bool {
        split && layout.size.height>=850 && layout.width-layout.gap-previewWidth>=565
    }
    private var previewWidth:CGFloat {
        guard split else{return layout.width}
        if layout.width-layout.gap>=788+620 {
            return min(850,layout.width-layout.gap-620)
        }
        // Leave room for the source picker, three templates and the removal target.
        return min(850,layout.width-layout.gap-max(565,(layout.width*0.42).rounded()))
    }

    var body:some View {
        ConsoleColumns {
            VStack(spacing:0) {
                LiveMenuPreview(model:model)
                Divider().opacity(0.55)
                WidgetSettings(model:model,width:previewWidth,showsGuide:split)
            }
            .frame(width:previewWidth)
            .modifier(NeutralPanelSurface(glassTint:Palette.cool))
            editorPane.frame(maxWidth:.infinity,alignment:.leading)
        }.appControlSize(.small)
        .sheet(item:$editing) {component in
            MenuTileEditor(model:model,componentID:component.id,metric:component.metric,onClose:{editing=nil})
                .preferredColorScheme(model.colorScheme)
        }
    }

    private var editorPane:some View {
        VStack(alignment:.leading,spacing:layout.gap) {
            if model.menuStyle=="custom" {
                if split {components}
                if expandedEditor {
                    cards
                    appearance
                } else {
                    let active:Editor=split && editor == .components ? .cards:editor
                    AppSegmentedPicker(title:L("状态栏设置"),selection:active,choices:sections,
                                       expands:true,onSelect:{editor=$0})
                        .accessibilityIdentifier("menuSettingsSections")
                    switch active {
                    case .components:components
                    case .cards:cards
                    case .appearance:appearance
                    }
                }
            } else {
                Button(L("启用逐项定制")){enableCustomization()}.buttonStyle(AppNativeButtonStyle())
                    .accessibilityIdentifier("settingsMenuComponents")
                cards
            }
        }
    }

    private var sections:[AppChoice<Editor>] {
        var choices:[AppChoice<Editor>]=[]
        if !split {choices.append(AppChoice(.components,L("状态栏"),symbol:"menubar.rectangle"))}
        choices.append(AppChoice(.cards,L("弹窗卡片"),symbol:"rectangle.grid.2x2"))
        choices.append(AppChoice(.appearance,L("字体与间距"),symbol:"textformat"))
        return choices
    }

    private var components:some View {
        MenuCompositionCanvas(model:model,source:$source,onEdit:{editing=$0})
            .accessibilityIdentifier("settingsMenuComponents")
    }

    private var cards:some View {
        StatusCardEditor(model:model,embedded:true,usesCardTitle:expandedEditor)
            .frame(maxWidth:.infinity).subtlePanel(padding:18)
            .accessibilityIdentifier("settingsStatusCards")
    }

    private var appearance:some View {
        VStack(alignment:.leading,spacing:14) {
            if expandedEditor {
                Text(L("字体与间距")).font(AppTypography.section).accessibilityAddTraits(.isHeader)
                HStack(alignment:.top,spacing:16) {
                    MenuFontControls(model:model).frame(width:232)
                    Divider().opacity(0.5)
                    MenuAppearanceControls(model:model)
                }
            } else {
                MenuFontControls(model:model)
                Divider().opacity(0.5)
                MenuAppearanceControls(model:model)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).subtlePanel(padding:18)
            .accessibilityIdentifier("settingsMenuAppearance")
    }

    private func enableCustomization() {
        let legacy=model.menuStyle
        for metric in model.menuItems {
            let style:MenuTileStyle=legacy=="icons" ? .icon:(legacy=="both" ? .iconValue:(legacy=="values" ? .value:.stacked))
            model.menuTileStyles[metric.rawValue]=style.rawValue
        }
        model.menuStyle="custom"
    }
}

private struct LiveMenuPreview:View {
    @ObservedObject var model:AppModel
    @ObservedObject private var history:MetricHistoryStore
    @ObservedObject private var readings:LiveReadings
    @ObservedObject private var tokens:TokenUsageStore
    @Environment(\.colorScheme) private var scheme

    init(model:AppModel) {
        self.model=model;history=model.metricHistory;readings=model.readings;tokens=model.tokens
    }

    private var title:some View {
        Label(L("状态栏预览"),systemImage:AppSymbols.resolve("menubar.rectangle"))
            .font(AppTypography.section).fixedSize()
    }

    var body:some View {
        Group {
            if model.menuStyle == "custom" {
                let image=MenuBarAppearanceRenderer.currentImage(model:model,appearance:NSAppearance(named:scheme == .dark ? .darkAqua:.aqua))
                let strip=Image(nsImage:image).fixedSize()
                    .accessibilityLabel(image.accessibilityDescription ?? L("状态栏预览"))
                if #available(macOS 13,*) {
                    // Give long menus a full row before resorting to horizontal scrolling.
                    ViewThatFits(in:.horizontal) {
                        HStack(spacing:0) {title;Spacer(minLength:14);strip}.frame(minHeight:32)
                        fullRow(strip)
                    }
                } else {
                    fullRow(strip)
                }
            } else {
                HStack(spacing:14) {
                    title
                    MenuLivePreview(readings:readings,items:model.menuItems,style:model.menuStyle)
                }
            }
        }.padding(.horizontal,20).padding(.vertical,9)
            .accessibilityIdentifier("liveMenuPreview")
    }

    private func fullRow(_ strip:some View)->some View {
        VStack(alignment:.leading,spacing:6) {
            title
            GeometryReader {geometry in
                ScrollView(.horizontal) {
                    strip.frame(minWidth:geometry.size.width,minHeight:32,alignment:.trailing)
                }
            }.frame(height:32)
        }
    }
}
