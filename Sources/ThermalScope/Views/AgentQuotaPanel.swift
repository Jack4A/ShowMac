import SwiftUI
import ThermalCore

@MainActor enum QuotaFormat {
    static func percent(_ value:Double)->String {
        if value>0,value<0.1 {return "<0.1%"}
        return ElectricityFormat.number(value,maximum:value>0 && value<1 ? 1:0)+"%"
    }
    static func window(_ row:AgentQuotaWindow,compact:Bool=false)->String {
        if row.origin == .budget,let period=ElectricityPeriod(rawValue:row.window) {return L(period.currentTitle)+" · "+L("本机预算")}
        if let title=row.title,!title.isEmpty {return title}
        if row.minutes==nil && row.window=="tertiary" {return L("第三额度")}
        guard let minutes=row.minutes else{return row.window=="secondary" ? L("长周期额度"):L("当前额度")}
        if compact {
            let formatter=DateComponentsFormatter()
            var calendar=Calendar.current
            calendar.locale=ElectricityFormat.locale
            formatter.calendar=calendar
            formatter.unitsStyle = .short
            formatter.allowedUnits=minutes.isMultiple(of:1440) ? .day:(minutes.isMultiple(of:60) ? .hour:.minute)
            if let duration=formatter.string(from:TimeInterval(minutes)*60) {return duration}
        }
        if minutes.isMultiple(of:1440) {return String(format:L("%d 天额度"),minutes/1440)}
        if minutes.isMultiple(of:60) {return String(format:L("%d 小时额度"),minutes/60)}
        return String(format:L("%d 分钟额度"),minutes)
    }
    static func reset(_ row:AgentQuotaWindow,at now:Date=Date())->String {
        guard let date=row.resetsAt else{return L("未提供重置时间")}
        let seconds=date.timeIntervalSince(now)
        if seconds<=0 {return L("周期已结束，等待新读数")}
        if seconds>=86400 {return String(format:L("%d 天后重置"),Int(ceil(seconds/86400)))}
        return ElectricityFormat.duration(seconds)+" "+L("后重置")
    }
    static func updated(_ row:AgentQuotaWindow)->String {
        let minutes=max(0,Int(Date().timeIntervalSince(row.observedAt)/60))
        if minutes<1 {return L("刚刚")}
        if minutes<60 {return String(format:L("%d 分钟前"),minutes)}
        return ElectricityFormat.powerDate(row.observedAt)
    }
    static func color(_ remaining:Double?)->Color {
        guard let remaining else{return Palette.secondaryText}
        return remaining<=5 ? .red:(remaining<=20 ? .orange:Palette.violet)
    }
}
struct AgentQuotaPanel:View {
    @ObservedObject var model:AppModel
    @ObservedObject var store:TokenUsageStore
    init(model:AppModel){self.model=model;self.store=model.tokens}
    typealias Group=TokenUsageStore.QuotaGroup
    private var quotaHelp:String {L("余量来自工具报告，与本机 Token 累计独立；超过 15 分钟未更新或已重置的读数不作为当前余量。")}
    var body:some View {
        let now=Date()
        let sections=store.quotaGroups(at:now).filter{model.navigation.tokenProvider=="all" || $0.provider.rawValue==model.navigation.tokenProvider}
        if !sections.isEmpty {
            VStack(alignment:.leading,spacing:12) {
                HStack(spacing:6) {
                    Text(L("额度余量")).font(AppTypography.section)
                    Image(systemName:"info.circle").foregroundColor(Palette.secondaryText)
                        .help(quotaHelp).accessibilityLabel(quotaHelp)
                }
                ForEach(sections) {group in
                    if group.id != sections.first?.id {Divider().opacity(0.45)}
                    providerRow(group,at:now)
                }
            }.subtlePanel(padding:16).id(ConsoleSection.quota)
        }
    }
    private func providerRow(_ group:Group,at now:Date)->some View {
        HStack(spacing:16) {
            HStack(spacing:9) {
                AgentProviderBadge(provider:group.provider,size:32)
                VStack(alignment:.leading,spacing:4) {
                    Text(AgentProviderArtwork.title(group.provider)).font(AppTypography.body).fontWeight(.semibold)
                    if group.isBudget,let budget=store.budgets[group.provider.rawValue] {
                        Text(TokenFormat.compact(budget.limit)+" Token").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    } else if !group.isStandard {
                        Text(group.rows.first?.poolName ?? group.pool).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    }
                    if !group.isBudget,let latest=group.rows.max(by:{$0.observedAt<$1.observedAt}) {
                        Text(QuotaFormat.updated(latest)).font(.system(size:11)).foregroundColor(Palette.secondaryText)
                            .help(L("最近报告")+" · "+ElectricityFormat.powerDate(latest.observedAt))
                    }
                }
            }.frame(width:126,alignment:.leading)
            Divider().frame(height:36).opacity(0.5)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:22),count:min(2,group.rows.count)),alignment:.leading,spacing:14) {
                ForEach(group.rows) {row in
                    if let remaining=row.remaining(at:now) {quotaWindow(row,remaining:remaining)}
                }
            }
        }
    }
    private func quotaWindow(_ row:AgentQuotaWindow,remaining:Double)->some View {
        let pinned=model.hasTokenMetric(.tokenQuota,provider:row.provider.rawValue,quotaID:row.id)
        let color=QuotaFormat.color(remaining)
        let value=QuotaFormat.percent(remaining)
        let title=AgentProviderArtwork.title(row.provider)+" · "+QuotaFormat.window(row)
        return HStack(spacing:10) {
            ZStack {
                Circle().stroke(color.opacity(0.14),lineWidth:4)
                Circle().trim(from:0,to:remaining/100).stroke(color,style:StrokeStyle(lineWidth:4,lineCap:.round))
                    .rotationEffect(.degrees(-90))
            }.frame(width:32,height:32).padding(2).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:3) {
                HStack(alignment:.firstTextBaseline,spacing:6) {
                    Text(value).font(AppTypography.number(19,weight:.semibold)).foregroundColor(color)
                    Text(QuotaFormat.window(row,compact:true)).font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(2).minimumScaleFactor(0.85)
                        .help(QuotaFormat.window(row))
                }
                Text(QuotaFormat.reset(row))
                    .font(.system(size:11)).foregroundColor(Palette.secondaryText).help(QuotaFormat.reset(row))
            }.accessibilityElement(children:.combine)
            Spacer(minLength:0)
            Button {model.pinTokenMetric(.tokenQuota,provider:row.provider.rawValue,quotaID:row.id)} label:{
                Image(systemName:pinned ? "checkmark":"pin").font(.system(size:12)).frame(width:22,height:28)
            }.buttonStyle(.borderless).disabled(pinned || model.effectiveMenuComponents.count>=MenuBarComponent.limit)
                .help(L(pinned ? "已添加":"显示在状态栏")).accessibilityLabel(title+" · "+L(pinned ? "已添加":"显示在状态栏"))
        }
    }
}

struct ClaudeQuotaConnectionSheet:View {
    @ObservedObject var store:TokenUsageStore
    let preview:Bool
    @Environment(\.presentationMode) private var presentation
    @State private var installed:Bool
    init(store:TokenUsageStore,preview:Bool) {self.store=store;self.preview=preview;_installed=State(initialValue:preview ? false:ClaudeQuotaIntegration.installed)}
    @State private var issue:String?
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            Label(L("Claude Code 本机额度同步"),systemImage:"link").font(AppTypography.section)
            Text(L("Claude Code 每次更新状态行时，将官方提供的额度百分比与重置时间写入 ShowMac 的本机缓存。无需 API 密钥，也不会读取钥匙串。"))
            Text(L("启用会修改 ~/.claude/settings.json 的 statusLine，并串联保留原命令的输出。原状态行会私密保存，可在这里恢复；其余设置保持原值。"))
                .foregroundColor(Palette.secondaryText)
            if let issue {Text(L(issue)).foregroundColor(.orange)}
            HStack {
                Link(L("查看官方状态行说明"),destination:URL(string:"https://code.claude.com/docs/en/statusline#rate-limit-usage")!)
                Spacer()
                Button(L("关闭")){presentation.wrappedValue.dismiss()}.buttonStyle(AppNativeButtonStyle()).keyboardShortcut(.cancelAction)
                Button(L(installed ? "恢复原状态行":"启用同步")) {
                    do {
                        if installed {try ClaudeQuotaIntegration.disable()}else{try ClaudeQuotaIntegration.enable()}
                        installed=ClaudeQuotaIntegration.installed;issue=nil;store.refresh()
                    }catch{installed=ClaudeQuotaIntegration.installed;issue=error.localizedDescription}
                }.buttonStyle(AppChoiceButtonStyle()).disabled(preview)
            }
        }.font(AppTypography.body).padding(24).frame(width:520).fixedSize(horizontal:false,vertical:true).appBackground{Palette.canvas}
    }
}
/// Sharing the same snapshot with the popover sizing code avoids reserving an empty row.
struct StatusTokenContent {
    let period:ElectricityPeriod
    let usage:TokenMenuReading?
    let allowance:TokenMenuReading?
    @MainActor init?(model:AppModel,at now:Date=Date()) {
        guard model.showsStatusTokenSummary,model.tokens.enabled else{return nil}
        let components=model.effectiveMenuComponents
        let config=components.first{$0.metric == .tokens}?.token ?? TokenMenuConfiguration()
        period=config.period
        usage=model.tokens.recordedUsage(config,at:now).map{_ in model.tokenMenuReading(metric:.tokens,configuration:config,at:now)}
        let fallback=model.tokens.overviewQuotas(preferred:config,at:now).first?.provider ?? model.tokens.quotaGroups(at:now).first?.provider ?? .codex
        let quota=components.first{$0.metric == .tokenQuota}?.token ?? TokenMenuConfiguration(provider:fallback.rawValue)
        let reading=model.tokenMenuReading(metric:.tokenQuota,configuration:quota,at:now)
        allowance=reading.number==nil ? nil:reading
        guard usage != nil || allowance != nil else{return nil}
    }
}

struct StatusTokenSummary:View {
    let content:StatusTokenContent
    let onOpen:()->Void
    var body:some View {
        let description=[content.usage,content.allowance].compactMap{$0}.map{$0.title+" · "+$0.text}.joined(separator:" · ")
        return Button(action:onOpen) {
            HStack(spacing:12) {
                if let count=content.usage {
                    ToolEmblem(symbol:ConsolePage.tokens.symbol,tint:MonitorAppearance.accent,size:32)
                    VStack(alignment:.leading,spacing:4) {
                        Text(content.period == .day ? L("今日 Token"):L(content.period.currentTitle)+" Token")
                            .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        Text(count.text).font(AppTypography.number(18,weight:.semibold))
                    }
                    Spacer(minLength:4)
                }
                if let remaining=content.allowance,let window=remaining.quotaWindow {
                    VStack(alignment:content.usage==nil ? .leading:.trailing,spacing:4) {
                        HStack(spacing:4) {
                            AgentProviderBadge(provider:window.provider,size:15,background:false)
                            Text(AgentProviderArtwork.title(window.provider)+" · "+QuotaFormat.window(window,compact:true))
                                .lineLimit(1).minimumScaleFactor(0.85)
                        }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        HStack(alignment:.firstTextBaseline,spacing:5) {
                            Text(L(window.origin == .budget ? "本机预算":"余量")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            Text(remaining.text).font(AppTypography.number(18,weight:.semibold))
                                .foregroundColor(QuotaFormat.color(remaining.number))
                        }
                    }
                    if content.usage==nil {Spacer(minLength:4)}
                }
                Image(systemName:"chevron.right").font(.system(size:10)).foregroundColor(Palette.secondaryText)
            }.padding(12).contentShape(Rectangle()).modifier(StatusCardSurface())
        }.buttonStyle(.plain).help(description).accessibilityLabel(description)
    }
}
