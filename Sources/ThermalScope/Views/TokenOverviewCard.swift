import SwiftUI
import ThermalCore

/// The overview always reports today's total across tools, independently of filters in Token usage.
struct TokenOverviewCard:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    @ObservedObject private var store:TokenUsageStore
    init(model:AppModel) {self.model=model;store=model.tokens}

    var body:some View {
        let now=Date()
        let pinned=model.effectiveMenuComponents.first{$0.metric == .tokenQuota}?.token
        let groups=store.quotaGroups(preferred:pinned,at:now)
        let report=store.recordedUsage(at:now)
        if report != nil || !groups.isEmpty {
            let split=layout.width>=900 && report != nil && !groups.isEmpty
            let height:CGFloat=layout.wide ? 126:108
            HStack(spacing:split ? layout.gap:(layout.width<720 ? 12:20)) {
                if let report {
                    HStack(spacing:layout.width<720 ? 12:20) {
                        usage(report.counts)
                        TokenUsageChart(buckets:report.buckets,period:.day,now:now,compact:true)
                            .id(ElectricityPeriod.day.interval(containing:now).start).frame(maxWidth:.infinity)
                    }.frame(minHeight:split ? height:nil).modifier(TokenSurface(active:split))
                }
                if let first=groups.first {
                    if report != nil && !split {Divider().frame(height:92).opacity(0.55)}
                    Group {
                        if groups.count==1 {
                            allowance(first.first,windows:first.rows,now:now,standalone:report==nil)
                        } else {
                            multiple(groups,now:now,standalone:report==nil)
                        }
                    }.frame(width:split ? layout.width*0.32-36:nil)
                        .frame(minHeight:split ? height:nil).modifier(TokenSurface(active:split))
                }
            }.modifier(TokenSurface(active:!split))
                .accessibilityElement(children:.contain).accessibilityIdentifier("tokenOverview")
        }
    }
    private func openToday() {model.navigation.showTokens(period:.day)}
    private var title:some View {
        HStack(spacing:7) {
            AppGlyph(ConsolePage.tokens.symbol,tint:MonitorAppearance.accent,size:22)
            Text(L("今日 Token")).font(AppTypography.section)
            OverviewChevron()
        }
    }
    private func usage(_ counts:TokenCounts)->some View {
        let total=TokenFormat.compactParts(counts.total)
        return Button(action:openToday) {
            VStack(alignment:.leading,spacing:5) {
                title
                MetricValue(value:total.value,unit:total.unit,size:34,unitSize:17,weight:.semibold)
                    .padding(.bottom,2)
                usageLine("输入",counts.input,TokenUsageChart.inputColor)
                usageLine("输出",counts.output,TokenUsageChart.outputColor)
                if counts.unclassified>0 {usageLine("未细分 Token",counts.unclassified,TokenUsageChart.otherColor)}
            }.frame(width:148,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle())
            .help(L("今日 Token")+" · "+TokenFormat.number(counts.total))
            .accessibilityLabel(L("今日 Token")+" · "+TokenFormat.number(counts.total))
            .accessibilityHint(L("用量明细")).accessibilityIdentifier("openTodayTokens")
    }
    private func usageLine(_ label:String,_ count:Int64,_ color:Color)->some View {
        HStack(spacing:6) {
            Circle().fill(color).frame(width:7,height:7)
            Text(L(label)).foregroundColor(Palette.secondaryText)
            Spacer(minLength:3)
            Text(TokenFormat.compact(count)).appMonospacedDigit()
        }.font(AppTypography.caption).lineLimit(1).minimumScaleFactor(0.85)
    }
    private func multiple(_ groups:[TokenUsageStore.QuotaGroup],now:Date,standalone:Bool)->some View {
        var rows=Array(groups.prefix(2))
        if let other=groups.first(where:{$0.provider != groups.first?.provider}) {rows[1]=other}
        return Button {
            openToday();model.navigation.go(.quota)
        } label:{
            VStack(alignment:.leading,spacing:7) {
                HStack {
                    Text(L("额度余量")).fontWeight(.semibold)
                    Spacer()
                    if groups.count>rows.count {Text("+\(groups.count-rows.count)").foregroundColor(Palette.violet)}
                    OverviewChevron()
                }.font(AppTypography.caption)
                ForEach(rows) {group in
                    HStack(spacing:7) {
                        AgentProviderBadge(provider:group.provider,size:15,background:false)
                        Text(AgentProviderArtwork.title(group.provider)).font(AppTypography.caption).fontWeight(.medium)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength:0)
                        if group.isBudget {Text(L("本机预算")).font(.system(size:11)).foregroundColor(Palette.secondaryText)}
                        else if !group.isStandard {Text(group.first.poolName ?? group.pool).font(.system(size:11)).lineLimit(1)}
                    }
                    HStack(spacing:12) {
                        ForEach(group.rows.prefix(2)) {row in
                            if let remaining=row.remaining(at:now) {
                                quotaBar(row,remaining:remaining,compact:true)
                            }
                        }
                    }
                }
            }.frame(width:standalone || layout.width>=900 ? nil:208,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle()).help(L("额度余量")).accessibilityIdentifier("openTokenAllowance")
    }
    private func allowance(_ first:AgentQuotaWindow,windows:[AgentQuotaWindow],now:Date,standalone:Bool)->some View {
        let provider=AgentProviderArtwork.title(first.provider)
        let name=["codex","default","local-budget"].contains(first.pool) ? provider:provider+" · "+(first.poolName ?? first.pool)
        let bars=ForEach(windows.prefix(2)) {row in
            if let remaining=row.remaining(at:now) {quotaBar(row,remaining:remaining)}
        }
        return Button {
            openToday()
            model.navigation.go(.quota)
        } label:{
            VStack(alignment:.leading,spacing:10) {
                HStack(spacing:6) {
                    AgentProviderBadge(provider:first.provider,size:16,background:false)
                    Text(name).fontWeight(.semibold).lineLimit(1)
                    Text(L(first.origin == .budget ? "本机预算":"余量")).foregroundColor(Palette.secondaryText).fixedSize()
                    Spacer(minLength:0)
                    OverviewChevron()
                }.font(AppTypography.caption)
                if standalone {HStack(spacing:24) {bars}}
                else {bars}
            }.frame(width:standalone || layout.width>=900 ? nil:172,alignment:.leading).contentShape(Rectangle())
        }.buttonStyle(OverviewButtonStyle())
            .help(([name]+windows.map{QuotaFormat.window($0)+" · "+QuotaFormat.reset($0)}).joined(separator:"\n"))
            .accessibilityIdentifier("openTokenAllowance")
    }
    private func quotaBar(_ row:AgentQuotaWindow,remaining:Double,compact:Bool=false)->some View {
        let color=QuotaFormat.color(remaining)
        let label=row.origin == .budget ? L(ElectricityPeriod(rawValue:row.window)?.currentTitle ?? "本机预算"):QuotaFormat.window(row,compact:true)
        return VStack(spacing:compact ? 2:4) {
            HStack(alignment:.firstTextBaseline,spacing:3) {
                Text(label).font(.system(size:compact ? 11:12)).foregroundColor(Palette.secondaryText).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength:0)
                Text(QuotaFormat.percent(remaining)).font(AppTypography.number(compact ? 12:14,weight:.semibold)).foregroundColor(color).fixedSize()
            }
            GeometryReader {geometry in
                Capsule().fill(color.opacity(0.12))
                Capsule().fill(color).frame(width:geometry.size.width*CGFloat(remaining/100))
            }.frame(height:compact ? 3:5)
        }.accessibilityElement(children:.combine)
    }
}

private struct TokenSurface:ViewModifier {
    @Environment(\.consoleLayout) private var layout
    let active:Bool
    @ViewBuilder func body(content:Content)->some View {
        if active {
            content.padding(.horizontal,18).padding(.vertical,layout.short ? 11:16)
                .modifier(NeutralPanelSurface(glassTint:Palette.accent))
        } else {content}
    }
}
