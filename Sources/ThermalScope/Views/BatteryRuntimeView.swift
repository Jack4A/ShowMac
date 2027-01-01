import SwiftUI
import ThermalCore
import WidgetShared

extension BatteryRuntime {
    var compactReading:WidgetBatteryRuntime {
        switch self {
        case .sampling:return .sampling
        case .estimate(let minutes,let watts,let seconds):
            return .estimate(minutes:minutes,averageWatts:watts,observedMinutes:Int((seconds/60).rounded()))
        }
    }
    var durationText:String {
        switch self {
        case .sampling:return L("正在估算…")
        case .estimate(let minutes,_,_):
            if minutes<1 {return L("不足 1 分钟")}
            if minutes.isMultiple(of:60) {return String(format:L("%d 小时"),minutes/60)}
            return ElectricityFormat.duration(Double(minutes)*60)
        }
    }
    var basisText:String {
        switch self {
        case .sampling:return L("采集 1 分钟放电数据后开始估算。")
        case .estimate(_,let watts,let seconds):
            return String(format:L("近 %d 分钟平均放电功率 %@ W"),Int((seconds/60).rounded()),ElectricityFormat.number(watts,maximum:1))
        }
    }
    var summary:String {L("预计续航")+" "+durationText}
}

struct BatteryRuntimeButton:View {
    let runtime:BatteryRuntime
    var compact=false
    let action:()->Void
    var body:some View {
        Button(action:action) {
            HStack(spacing:6) {
                AppGlyph("battery.75percent",tint:MonitorAppearance.energy,size:16)
                Text(compact ? runtime.durationText:runtime.summary).appMonospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.82)
                if !compact {OverviewChevron()}
            }.contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle(outset:4))
            .help(runtime.summary+" · "+runtime.basisText)
            .accessibilityLabel(runtime.summary).accessibilityIdentifier("openBatteryRuntime")
    }
}

struct BatteryRuntimeView:View {
    @ObservedObject var model:AppModel
    let runtime:BatteryRuntime
    var body:some View {
        let items=model.effectiveMenuComponents
        let pinned=items.contains{$0.metric == .batteryRuntime && $0.style != .icon}
        HStack(spacing:12) {
            AppGlyph("battery.75percent",tint:MonitorAppearance.energy,size:22)
            VStack(alignment:.leading,spacing:4) {
                Text(L("预计续航")).font(AppTypography.section)
                Text(runtime.basisText).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
            Spacer(minLength:0)
            Text(runtime.durationText).font(AppTypography.number(18,weight:.semibold))
                .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
            AppIconButton(title:pinned ? L("已添加"):L("固定到菜单栏"),symbol:pinned ? "checkmark":"pin") {
                model.insertMenuComponent(metric:.batteryRuntime,style:.iconValue)
            }.disabled(pinned || items.count>=MenuBarComponent.limit)
                .accessibilityIdentifier("pin.batteryRuntime")
        }.appMonospacedDigit().accessibilityElement(children:.contain)
            .accessibilityIdentifier("batteryRuntime")
    }
}
