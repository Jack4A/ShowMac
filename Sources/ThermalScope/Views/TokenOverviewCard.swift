import SwiftUI
import ThermalCore

/// The same local day and live allowance windows in both places, regardless of
/// the history filters or the period chosen for the small menu bar counter.
struct TokenOverviewContent {
    let now:Date
    let usage:TokenUsageReport?
    let groups:[TokenUsageStore.QuotaGroup]
    let extraGroups:Int

    @MainActor init?(model:AppModel,at now:Date=Date()) {
        let pinned=model.effectiveMenuComponents.first{$0.metric == .tokenQuota}?.token
        let available=model.tokens.quotaGroups(preferred:pinned,at:now)
        usage=model.tokens.recordedUsage(at:now)
        guard usage != nil || !available.isEmpty else{return nil}
        self.now=now
        // Prefer two different tools over two pools for the same account.
        var visible=Array(available.prefix(2))
        if visible.count==2,visible[0].provider==visible[1].provider,
           let other=available.first(where:{$0.provider != visible[0].provider}) {visible[1]=other}
        groups=visible.map {group in
            var rows=Array(group.rows.prefix(2))
            if let pinned=group.rows.dropFirst(2).first(where:{$0.id==pinned?.quotaID}) {rows[1]=pinned}
            return TokenUsageStore.QuotaGroup(first:group.first,rows:rows)
        }
        extraGroups=available.count-groups.count
    }

    @MainActor static func status(_ model:AppModel,at now:Date=Date())->Self? {
        model.showsStatusTokenSummary ? Self(model:model,at:now):nil
    }
}

extension AppModel {
    func showTokenAllowance() {
        navigation.showTokens(period:.day)
        if tokens.quotaGroups().isEmpty {navigation.showQuotaSettings=true}
        else {navigation.go(.quota)}
    }
}

struct TokenOverviewCard:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    @ObservedObject private var store:TokenUsageStore
    init(model:AppModel) {self.model=model;store=model.tokens}

    var body:some View {
        if let content=TokenOverviewContent(model:model) {
            let narrow=layout.width<760
            let height:CGFloat=layout.wide || (content.usage?.counts.unclassified ?? 0)>0 ? 132:112
            let inset:CGFloat=narrow ? 14:18
            let padding:CGFloat=layout.short ? 12:16
            HStack(spacing:layout.gap) {
                if let report=content.usage {
                    HStack(spacing:narrow ? 16:24) {
                        Button {model.navigation.showTokens(period:.day)} label:{
                            VStack(alignment:.leading,spacing:5) {
                                TokenHeadline(counts:report.counts,size:layout.wide ? 42:36)
                                TokenBreakdownLines(counts:report.counts)
                            }.frame(width:narrow ? 134:164,alignment:.leading).contentShape(Rectangle())
                        }.buttonStyle(OverviewButtonStyle())
                            .help(L("今日 Token")+" · "+TokenFormat.number(report.counts.total))
                            .accessibilityHint(L("用量明细")).accessibilityIdentifier("openTodayTokens")
                        TokenUsageChart(buckets:report.buckets,period:.day,now:content.now,compact:true)
                            .id(ElectricityPeriod.day.interval(containing:content.now).start).frame(maxWidth:.infinity)
                    }.frame(minHeight:height).padding(.horizontal,inset).padding(.vertical,padding)
                        .modifier(NeutralPanelSurface())
                }
                Button(action:model.showTokenAllowance) {
                    TokenAllowanceSummary(content:content)
                        .frame(maxWidth:.infinity,minHeight:height).contentShape(Rectangle())
                }.buttonStyle(OverviewButtonStyle())
                    .accessibilityIdentifier("openTokenAllowance")
                    .padding(.horizontal,inset).padding(.vertical,padding)
                    .frame(width:content.usage==nil ? nil:max(260,layout.width*0.39))
                    .modifier(NeutralPanelSurface())
            }.accessibilityElement(children:.contain).accessibilityIdentifier("tokenOverview")
        }
    }
}

struct TokenHeadline:View {
    let counts:TokenCounts
    let size:CGFloat
    var body:some View {
        let total=TokenFormat.compactParts(counts.total)
        VStack(alignment:.leading,spacing:3) {
            HStack(spacing:6) {
                AppGlyph(ConsolePage.tokens.symbol,tint:TokenUsageChart.inputColor,size:19)
                Text(L("今日 Token")).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.8)
                OverviewChevron()
            }
            // Leave room for four digits and two decimals before the Chinese unit.
            MetricValue(value:total.value,unit:total.unit,size:size,unitSize:size*0.46,weight:.semibold,minimumScale:0.6)
        }.accessibilityElement(children:.ignore)
            .accessibilityLabel(L("今日 Token")+" · "+TokenFormat.number(counts.total))
    }
}

struct TokenBreakdownLines:View {
    let counts:TokenCounts
    var body:some View {
        VStack(spacing:4) {
            line("输入",counts.input,TokenUsageChart.inputColor)
            line("输出",counts.output,TokenUsageChart.outputColor)
            if counts.unclassified>0 {line("未细分 Token",counts.unclassified,TokenUsageChart.otherColor)}
        }
    }
    private func line(_ label:String,_ count:Int64,_ color:Color)->some View {
        HStack(spacing:6) {
            Circle().fill(color).frame(width:7,height:7)
            Text(L(label)).foregroundColor(Palette.secondaryText)
            Spacer(minLength:3)
            Text(TokenFormat.compact(count)).appMonospacedDigit()
        }.font(AppTypography.caption).lineLimit(1).minimumScaleFactor(0.8)
    }
}

struct TokenAllowanceSummary:View {
    @Environment(\.consoleLayout) private var layout
    let content:TokenOverviewContent
    var body:some View {
        VStack(alignment:.leading,spacing:layout.wide ? 12:7) {
            HStack(spacing:6) {
                AppGlyph("gauge",tint:Palette.jade,size:19)
                Text(L("剩余额度")).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength:0)
                if content.extraGroups>0 {Text("+\(content.extraGroups)").font(AppTypography.caption).foregroundColor(Palette.secondaryText)}
                OverviewChevron()
            }
            if content.groups.isEmpty {
                Text(L("暂不可用")).font(AppTypography.body).foregroundColor(Palette.secondaryText)
                Text(L("管理额度")).font(AppTypography.caption).foregroundColor(Palette.accent)
            } else {
                HStack(alignment:.top,spacing:layout.wide ? 26:16) {
                    ForEach(content.groups) {group in
                        VStack(alignment:.leading,spacing:6) {
                            provider(group)
                            if content.groups.count==1 {
                                HStack(spacing:18) {windows(group,large:true)}
                            } else {
                                windows(group,large:false)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }
        }.help(helpText)
    }

    private func provider(_ group:TokenUsageStore.QuotaGroup)->some View {
        HStack(spacing:5) {
            AgentProviderBadge(provider:group.provider,size:16,background:false)
            if group.isBudget {
                Text(AgentProviderArtwork.title(group.provider)).lineLimit(1).minimumScaleFactor(0.8)
                Text(L("本机预算")).foregroundColor(Palette.secondaryText).lineLimit(1)
                    .minimumScaleFactor(0.8).layoutPriority(1)
            } else {
                Text(name(group)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }.font(AppTypography.caption.weight(.medium))
    }
    private func name(_ group:TokenUsageStore.QuotaGroup)->String {
        let title=AgentProviderArtwork.title(group.provider)
        if group.isBudget {return title+" · "+L("本机预算")}
        return group.isStandard ? title:title+" · "+(group.first.poolName ?? group.pool)
    }
    private var helpText:String {
        if content.groups.isEmpty {return L("管理额度")}
        return content.groups.map {group in
            ([name(group)]+group.rows.map{QuotaFormat.window($0)+" · "+QuotaFormat.reset($0,at:content.now)}).joined(separator:"\n")
        }.joined(separator:"\n")
    }
    private func windows(_ group:TokenUsageStore.QuotaGroup,large:Bool)->some View {
        ForEach(group.rows) {row in
            if let remaining=row.remaining(at:content.now) {
                let color=QuotaFormat.color(remaining)
                let label=row.origin == .budget ? L(ElectricityPeriod(rawValue:row.window)?.currentTitle ?? "本机预算"):QuotaFormat.window(row,compact:true)
                VStack(spacing:large ? 6:3) {
                    HStack(alignment:.firstTextBaseline,spacing:3) {
                        Text(label).font(.system(size:12)).foregroundColor(Palette.secondaryText).lineLimit(1).minimumScaleFactor(0.78)
                        Spacer(minLength:0)
                        Text(QuotaFormat.percent(remaining)).font(AppTypography.number(large ? 22:(layout.wide ? 19:16),weight:.semibold))
                            .foregroundColor(remaining<=20 ? color:Palette.primaryText).fixedSize()
                    }
                    GeometryReader {geometry in
                        Capsule().fill(Palette.controlBackground)
                        Capsule().fill(color).frame(width:geometry.size.width*CGFloat(remaining/100))
                    }.frame(height:large ? 6:4)
                }.accessibilityElement(children:.combine)
            }
        }
    }
}
