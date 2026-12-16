import SwiftUI
import ThermalCore

struct WakeButton:View {
    @ObservedObject var session:WakeSession
    let observer:ProcessObserver
    var embedded=false
    @State private var presented=false

    var body:some View {
        Group {
            if embedded {
                HStack(spacing:12) {
                    Text(L("定时防休眠")).font(AppTypography.body)
                    Spacer()
                    if let mode=session.mode {
                        Text(L(mode.rawValue)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        WakeCountdown(session:session)
                    }
                    Button(L(session.active ? "管理":"设置时长…")){presented=true}.buttonStyle(AppChoiceButtonStyle(expanded:session.active))
                }
            } else {
                Button {presented=true} label:{
                    Image(systemName:AppSymbols.resolve(session.active ? "moon.fill":"moon"))
                        .foregroundColor(session.active ? Palette.violet:Palette.secondaryText)
                }.help(L("定时防休眠")).accessibilityLabel(L("定时防休眠"))
            }
        }.popover(isPresented:$presented) {
            WakeOptions(session:session,lid:session.lid,observer:observer)
        }
    }
}

private struct WakeCountdown:View {
    @ObservedObject var session:WakeSession
    var body:some View {
        AppTimelineView(interval:1) {context in
            Text(session.remaining(at:context.date)).font(AppTypography.number(14,weight:.semibold))
                .foregroundColor(Palette.violet).appMonospacedDigit()
        }
    }
}

struct WakeOptions:View {
    @ObservedObject var session:WakeSession
    @ObservedObject var lid:ClamshellModeModel
    @ObservedObject var observer:ProcessObserver
    @State private var mode=WakeMode.system
    @State private var hours=1
    @State private var target:WakeTarget?
    private var modes:[WakeMode] {
        lid.canArmAutomatic || mode == .lid ? WakeMode.allCases:[.system,.display]
    }
    private var targets:[WakeTarget] {
        observer.allRows.compactMap {row in
            let r=row.reading
            guard r.uid==getuid(),ProcessTaskGuard.isTask(r.name) else{return nil}
            return WakeTarget(name:r.name,pid:r.pid,start:r.started)
        }.sorted{$0.pid<$1.pid}
    }
    private var blocked:Bool {mode == .lid && (lid.isEnabled || !lid.canEnable || lid.changing || !lid.canPerform())}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label(L("定时防休眠"),systemImage:"moon").font(AppTypography.section)
                Spacer()
                if session.active {WakeCountdown(session:session)}
            }
            if let current=session.mode {
                Text(L(current == .lid && lid.changing ? "正在确认合盖运行状态…":current.rawValue)).font(AppTypography.body)
                if let selected=session.target {Text(selected.title).font(AppTypography.caption).foregroundColor(Palette.secondaryText)}
                Button(L("结束防休眠"),action:session.stop).buttonStyle(AppChoiceButtonStyle(expanded:true))
            } else {
                AppSegmentedPicker(title:L("运行方式"),selection:mode,
                    choices:modes.map{AppChoice($0,L($0.rawValue))},expands:true,compact:true,onSelect:{mode=$0})
                Text(L(blocked ? (lid.isEnabled ? "合盖运行已开启，请先关闭原有开关。":lid.detail):mode.detail))
                    .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
                AppSegmentedPicker(title:L("时长"),selection:hours,
                    choices:[1,2,4,8,0].map{AppChoice($0,$0==0 ? L("不限时"):String(format:L("%d 小时"),$0))},
                    expands:true,compact:true,onSelect:{hours=$0})
                if !targets.isEmpty || target != nil {
                    HStack {
                        Text(L("进程退出时结束")).font(AppTypography.caption)
                        Spacer()
                        AppChoicePicker(title:L("跟随进程"),selection:$target,
                            choices:[AppChoice(nil,L("不跟随"))]+targets.map{AppChoice(Optional($0),$0.title)},labelWidth:144)
                    }
                }
                if let issue=session.issue {Text(L(issue)).font(AppTypography.caption).foregroundColor(Palette.warmReading)}
                HStack(spacing:10) {
                    Text(L("拔电、低电量或热压力过高时自动结束。"))
                        .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                    Button(L("开始")){session.start(mode,hours:hours,target:target)}.buttonStyle(AppChoiceButtonStyle(expanded:true)).disabled(blocked)
                }
            }
        }.padding(18).frame(width:370).background(Palette.surface)
    }
}
