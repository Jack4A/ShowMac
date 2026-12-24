import SwiftUI
import AppKit
import ThermalCore

enum MenuMetric:String,CaseIterable,Identifiable,Codable {
    case cpu,temperature,gpu,battery,fan,power,charging,discharging,network,download,upload,tokens,tokenQuota
    var id:String { rawValue }
    var title:String {switch self {case .power:return L(MetricKind.power.title);case .charging:return L(MetricKind.chargingPower.title);case .discharging:return L(MetricKind.dischargingPower.title);case .cpu:return L("CPU 使用率");case .temperature:return L("CPU 温度");case .gpu:return L("GPU 温度");case .battery:return L("电池电量");case .fan:return L("风扇转速");case .network:return L("上传 + 下载");case .download:return L(MetricKind.download.title);case .upload:return L(MetricKind.upload.title);case .tokens:return L("Token 用量");case .tokenQuota:return L("额度余量")}}
    var symbol:String {switch self {case .power,.charging:return "bolt.fill";case .discharging:return "bolt";case .cpu:return "cpu";case .temperature:return "thermometer.medium";case .gpu:return "display";case .battery:return "battery.75percent";case .fan:return "fanblades";case .network:return "arrow.up.arrow.down";case .download:return MonitorAppearance.symbol(.download);case .upload:return MonitorAppearance.symbol(.upload);case .tokens:return ConsolePage.tokens.symbol;case .tokenQuota:return "chart.pie"}}
    var shortTitle:String {switch self {case .power:return "W";case .charging:return L("充电");case .discharging:return L("放电");case .cpu:return "CPU";case .temperature:return L("温度");case .gpu:return "GPU";case .battery:return L("电池");case .fan:return L("风扇");case .network:return "↑↓";case .download:return "↓";case .upload:return "↑";case .tokens:return "Token";case .tokenQuota:return L("余量")}}
    @MainActor func value(_ readings:LiveReadings)->String {
        switch self {
        case .power,.charging,.discharging:return barValue(barNumber(readings),style:.iconValue)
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

/// One destination at a time, regardless of the window width.
struct DisplaySettingsPage:View {
    @ObservedObject var model:AppModel
    @ObservedObject private var navigation:DiagnosticNavigation
    @State private var editing:MenuBarComponent?
    @State private var source:MenuComponentSource = .metric(.cpu)
    @State private var showsAppearance=false

    init(model:AppModel) {self.model=model;navigation=model.navigation}

    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:10) {
                AppSegmentedPicker(title:L("状态栏与小组件"),selection:navigation.displayDestination,
                    choices:DisplayDestination.allCases.map{AppChoice($0,L($0.title),symbol:$0.symbol)},
                    expands:true,onSelect:{navigation.displayDestination=$0})
                    .frame(maxWidth:540).accessibilityIdentifier("menuSettingsSections")
                Spacer(minLength:0)
                Button {navigation.showsDisplayPractice.toggle()} label:{
                    Label(L("拖拽练习"),systemImage:AppSymbols.resolve("hand.draw")).lineLimit(1)
                }.buttonStyle(AppChoiceButtonStyle(expanded:navigation.showsDisplayPractice))
                    .fixedSize().accessibilityIdentifier("replayDisplayPractice")
            }
            if navigation.showsDisplayPractice {DisplayPractice(model:model)}
            switch navigation.displayDestination {
            case .menu:menuEditor
            case .panel:StatusCardEditor(model:model,embedded:true)
                .accessibilityIdentifier("settingsStatusCards")
            case .widgets:WidgetLayoutEditor(model:model,size:.medium)
            }
        }.frame(maxWidth:1080,alignment:.leading).frame(maxWidth:.infinity,alignment:.center)
        .appControlSize(.small)
        .onAppear {
            guard !model.isFanControlPreview || ProcessInfo.processInfo.environment["THERMALSCOPE_PREVIEW_GUIDE"]=="1" else{return}
            navigation.offerDisplayPractice(defaults:model.isFanControlPreview ? nil:.standard)
        }
        .onDisappear {navigation.showsDisplayPractice=false}
        .sheet(item:$editing) {component in
            MenuTileEditor(model:model,componentID:component.id,metric:component.metric,onClose:{editing=nil})
                .preferredColorScheme(model.colorScheme)
        }
    }

    @ViewBuilder private var menuEditor:some View {
        if model.menuStyle=="custom" {
            MenuCompositionCanvas(model:model,source:$source,onEdit:{editing=$0})
                .accessibilityIdentifier("settingsMenuComponents")
            VStack(alignment:.leading,spacing:18) {
                Button {showsAppearance.toggle()} label:{
                    HStack {
                        Label(L("字体与间距"),systemImage:"textformat")
                        Spacer()
                        Image(systemName:showsAppearance ? "chevron.up":"chevron.down")
                            .foregroundColor(Palette.secondaryText)
                    }.contentShape(Rectangle()).font(AppTypography.body.weight(.medium))
                }.buttonStyle(.plain)
                if showsAppearance {
                    HStack(alignment:.top,spacing:20) {
                        MenuFontControls(model:model).frame(maxWidth:280)
                        Divider().opacity(0.5)
                        MenuAppearanceControls(model:model)
                    }
                }
            }.subtlePanel(padding:18).accessibilityIdentifier("settingsMenuAppearance")
        } else {
            VStack(alignment:.leading,spacing:18) {
                MenuLivePreview(readings:model.readings,items:model.menuItems,style:model.menuStyle)
                Button(L("启用逐项定制")) {
                    let legacy=model.menuStyle
                    for metric in model.menuItems {
                        let style:MenuTileStyle=legacy=="icons" ? .icon:(legacy=="both" ? .iconValue:(legacy=="values" ? .value:.stacked))
                        model.menuTileStyles[metric.rawValue]=style.rawValue
                    }
                    model.menuStyle="custom"
                }.buttonStyle(AppNativeButtonStyle())
            }.subtlePanel().accessibilityIdentifier("settingsMenuComponents")
        }
    }
}
