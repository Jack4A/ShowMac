import SwiftUI
import ThermalCore

private struct ClamshellDuration:View {
    @ObservedObject var mode:ClamshellModeModel

    static func title(_ minutes:Int)->String {
        minutes==0 ? L("不限时"):(minutes<60
            ? String(format:L("%d 分钟"),minutes)
            : String(format:L("%d 小时"),minutes/60))
    }

    var body:some View {
        AppChoicePicker(title:L("定时关闭"),selection:Binding(get:{mode.timerMinutes},set:{mode.setTimer(minutes:$0)}),
                        choices:ClamshellModeModel.durations.map{AppChoice($0,Self.title($0),symbol:"timer")})
            .accessibilityIdentifier("macMiniDuration")
    }
}

struct ClamshellModeSettings:View {
    @ObservedObject var mode:ClamshellModeModel
    let busy:Bool
    var embedded=false

    @ViewBuilder var body:some View {
        if embedded {contents}
        else {contents.subtlePanel(padding:18)}
    }

    private var description:String {
        if mode.environment==nil {return "暂时无法读取电源状态"}
        if mode.isEnabled || mode.changing || mode.status.failed || !mode.canArmAutomatic {return mode.detail}
        return "接通电源后，合盖也能继续运行。"
    }

    private var contents:some View {
        HStack(spacing:12) {
            if !embedded {
                Image(systemName:AppSymbols.resolve("laptopcomputer"))
                    .font(.system(size:20)).foregroundColor(Palette.graphite).frame(width:30)
            }
            VStack(alignment:.leading,spacing:3) {
                Text(L("Mac mini 模式")).font(embedded ? AppTypography.body:AppTypography.body.weight(.semibold))
                if let end=mode.deadline,mode.status.active {
                    AppTimelineView(interval:1) {context in
                        let seconds=max(0,Int(ceil(end.timeIntervalSince(context.date))))
                        Text(String(format:L("剩余 %02d:%02d"),seconds/60,seconds%60))
                            .font(AppTypography.caption).appMonospacedDigit().foregroundColor(Palette.primaryText)
                    }
                } else {
                    Text(L(description)).font(AppTypography.caption)
                        .foregroundColor(mode.status.failed || mode.automaticIssue != nil ? Palette.warmReading:Palette.secondaryText)
                        .fixedSize(horizontal:false,vertical:true)
                        .accessibilityIdentifier("clamshellConditionStatus")
                }
            }
            Spacer(minLength:2)
            if mode.changing {ProgressView().appControlSize(.small)}
            if mode.canArmAutomatic {
                ClamshellDuration(mode:mode).disabled(busy || mode.changing)
                Menu {
                    Picker(L("运行方式"),selection:Binding(get:{mode.activation},set:{mode.setActivation($0)})) {
                        ForEach(ClamshellActivation.allCases,id:\.self) {value in Text(L(value.title)).tag(value)}
                    }.pickerStyle(.inline).disabled(mode.timed)
                    if mode.canRetryAutomatic {
                        Divider()
                        Button(L("重试")){mode.retryAutomatic()}
                    }
                } label:{Image(systemName:AppSymbols.resolve("ellipsis")).frame(width:20,height:24).contentShape(Rectangle())}
                    .menuStyle(BorderlessButtonMenuStyle()).fixedSize()
                    .foregroundColor(Palette.secondaryText)
                    .disabled(busy || mode.changing || (mode.timed && !mode.canRetryAutomatic))
                    .help(L("更多选项")).accessibilityLabel(L("Mac mini 模式")+" · "+L("更多选项"))
                    .accessibilityIdentifier("clamshellMoreOptions")
            }
            Toggle(L("Mac mini 模式"),isOn:Binding(get:{mode.isEnabled},set:{mode.setEnabled($0)}))
                .labelsHidden().toggleStyle(.switch).accentColor(Palette.accent)
                .disabled(busy || mode.changing || !mode.canSetEnabled)
                .help(mode.canArmAutomatic ? L(mode.explanation)+" "+L("开启期间阻止系统休眠，屏幕仍可熄灭。"):L(description))
                .accessibilityIdentifier("settingsClamshellMode")
        }
    }
}

struct ClamshellStatusButton:View {
    @ObservedObject var mode:ClamshellModeModel
    let busy:Bool
    var body:some View {
        if mode.canArmAutomatic || mode.isEnabled {
            Button {mode.setEnabled(!mode.isEnabled)} label:{
                Image(systemName:AppSymbols.resolve("laptopcomputer"))
                    .foregroundColor(mode.status.active ? Palette.jade:Palette.secondaryText)
            }
            .help(L("Mac mini 模式")+" · "+L(mode.detail))
            .accessibilityLabel(L("Mac mini 模式")+" · "+L(mode.detail))
            .accessibilityIdentifier("statusClamshellMode")
            .disabled(busy || mode.changing || !mode.canSetEnabled)
            .contextMenu {
                Picker(L("定时关闭"),selection:Binding(get:{mode.timerMinutes},set:{mode.setTimer(minutes:$0)})) {
                    ForEach(ClamshellModeModel.durations,id:\.self) {minutes in
                        Text(ClamshellDuration.title(minutes)).tag(minutes)
                    }
                }
            }
        }
    }
}
