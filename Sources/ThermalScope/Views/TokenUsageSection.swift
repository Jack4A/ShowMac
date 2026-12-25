import SwiftUI
import ThermalCore

struct TokenToolbar:View {
    let model:AppModel
    @ObservedObject var navigation:DiagnosticNavigation
    @ObservedObject var store:TokenUsageStore
    init(model:AppModel) {self.model=model;navigation=model.navigation;store=model.tokens}

    private var agentChoices:[AppChoice<String>] {
        var available=store.availableProviders.union(store.quotas.filter{$0.remaining() != nil}.map(\.provider))
        if let selected=TokenProvider(rawValue:navigation.tokenProvider) {available.insert(selected)}
        return [AppChoice("all",L("全部 Agent"),symbol:"square.grid.2x2")]+available.sorted{$0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending}.map {
            AppChoice($0.rawValue,AgentProviderArtwork.title($0),symbol:AgentProviderArtwork.symbol($0),image:AgentProviderArtwork.image($0))
        }
    }
    var body:some View {
        HStack(spacing:10) {
            AppChoicePicker(title:L("按 Agent 筛选"),selection:$navigation.tokenProvider,choices:agentChoices,listWidth:230,maximumListHeight:280)
                .accessibilityIdentifier("tokenProvider")
            AppActionGroup {
                TokenPinButton(model:model,provider:navigation.tokenProvider,period:navigation.tokenSelection.period)
                AppIconButton(title:L("刷新 Token 统计"),symbol:"arrow.clockwise"){store.refresh()}
                    .disabled(store.isScanning || !store.enabled)
                if store.enabled {
                    AppIconButton(title:L("管理额度"),symbol:"gauge"){navigation.showQuotaSettings=true}
                        .accessibilityIdentifier("agentQuotaSettings")
                }
                AppIconButton(title:L("数据来源与统计口径"),symbol:"slider.horizontal.3"){navigation.showTokenSources=true}
                    .accessibilityIdentifier("tokenSources")
            }
            .sheet(isPresented:$navigation.showQuotaSettings){
                AgentQuotaSettings(store:store,initial:TokenProvider(rawValue:navigation.tokenProvider),preview:model.isFanControlPreview)
                    .preferredColorScheme(model.colorScheme)
            }
        }.sheet(isPresented:$navigation.showTokenSources) {
            TokenSourcesView(store:store).preferredColorScheme(model.colorScheme)
        }
    }
}

struct TokenDashboard:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    @ObservedObject var navigation:DiagnosticNavigation
    @ObservedObject var store:TokenUsageStore
    init(model:AppModel) {self.model=model;navigation=model.navigation;store=model.tokens}

    private var provider:TokenProvider? {TokenProvider(rawValue:navigation.tokenProvider)}
    private var selection:UsageSelection {navigation.tokenSelection}
    var body:some View {
        VStack(alignment:.leading,spacing:layout.sectionGap) {
            if let emptyTitle=store.unavailableTitle() {
                HStack(spacing:12) {
                    if !store.hasScanned && store.enabled {ProgressView().appControlSize(.small)}
                    else {AppGlyph(ConsolePage.tokens.symbol,tint:Palette.plum,size:24)}
                    Text(L(emptyTitle)).font(AppTypography.body).foregroundColor(Palette.secondaryText)
                    Spacer(minLength:0)
                    if !store.enabled {
                        Button(L("恢复统计")) {store.enabled=true}
                            .buttonStyle(AppNativeButtonStyle(prominent:true))
                            .accessibilityIdentifier("resumeTokenUsage")
                    } else if store.hasScanned {
                        Button(L("数据来源与统计口径")) {navigation.showTokenSources=true}
                            .buttonStyle(AppNativeButtonStyle())
                    }
                }.subtlePanel(padding:18)
            } else {
                if let warning=store.scanWarning {
                    Label(L(warning)+" "+L("当前显示上次成功读取的用量。"),systemImage:"exclamationmark.triangle")
                        .font(AppTypography.body).fixedSize(horizontal:false,vertical:true)
                        .subtlePanel(padding:14)
                }
                let range=selection.range
                let report=store.report(in:range,provider:provider,period:selection.period)
                let controls=UsagePeriodControls(selection:$navigation.tokenSelection,firstDate:store.firstDate,identifier:"tokenPeriod")
                let days=store.activity.days(weeks:18,ending:Date(),provider:provider)
                let last=store.activity.lastDay(for:provider)
                let showCalendar=last.map{$0 >= (days.first?.id ?? .distantFuture)} ?? false
                let activity=TokenActivityCard(days:days,selection:$navigation.tokenSelection)
                if report.events.isEmpty {
                    VStack(alignment:.leading,spacing:14) {
                        controls
                        HStack {
                            Label(L("当前时段没有用量记录"),systemImage:AppSymbols.resolve("calendar")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            Spacer()
                            if let last {
                                Button(L("查看最近记录")+" · "+ElectricityFormat.date(last)) {
                                    navigation.tokenSelection = .day(last)
                                }.buttonStyle(AppChoiceButtonStyle())
                            }
                        }
                    }.subtlePanel(padding:18)
                    if showCalendar {activity}
                } else {
                    let distribution=TokenModelDistribution(report.models)
                    UsagePanels(paired:showCalendar && distribution.modelCount>0) {
                        VStack(alignment:.leading,spacing:16) {
                            controls
                            TokenSummary(report:report,period:selection.period,comparison:store.comparison(for:range,period:selection.period,provider:provider))
                                .id(navigation.tokenProvider+selection.period.rawValue+String(range.start.timeIntervalSince1970))
                        }.padding(18).modifier(NeutralPanelSurface())
                    } insights:{
                        if showCalendar {activity}
                        if distribution.modelCount>0 {TokenModelShare(distribution:distribution)}
                    }
                }
                AgentQuotaPanel(model:model)
                if !report.events.isEmpty {
                    TokenBreakdown(report:report,provider:$navigation.tokenProvider)
                }
            }
            if store.enabled,store.unavailableTitle() != nil {AgentQuotaPanel(model:model)}
        }.accessibilityElement(children:.contain).accessibilityIdentifier("tokenUsageSection")
    }
}

private struct TokenSummary:View {
    let report:TokenUsageReport
    let period:ElectricityPeriod
    let comparison:TokenComparison?
    private var cacheHitHelp:String {
        [L("缓存命中率 = 缓存读取 Token ÷ 输入 Token；输入已包含缓存读取与写入。"),
         TokenFormat.number(report.counts.cacheRead)+" / "+TokenFormat.number(report.counts.input),
         L("按当前工具和时间范围的日志合计计算；无输入时显示 —。未上报的缓存细分无法反映实际命中情况。")].joined(separator:"\n")
    }
    var body:some View {
        let counts=report.counts
        let total=TokenFormat.compactParts(counts.total)
        StatisticsSplit {
            StatisticHeadline(title:L("总 Token"),value:total.value,unit:total.unit)
                .help(TokenFormat.number(counts.total)+" tokens")
                .accessibilityLabel(L("总 Token")+" "+TokenFormat.number(counts.total))
            if let comparison {
                HStack(spacing:4) {
                    Text(L(comparison.title)).foregroundColor(Palette.secondaryText).layoutPriority(1)
                    Spacer(minLength:0)
                    Text(TokenFormat.compact(comparison.previous))
                    if let delta=comparison.change(from:counts.total) {
                        Text(changeText(delta)).fontWeight(.medium).foregroundColor(Palette.primaryText)
                    }
                }.font(AppTypography.caption).appMonospacedDigit().lineLimit(1).minimumScaleFactor(0.78)
                    .help(L(comparison.title)+" · "+TokenFormat.number(comparison.previous))
                    .accessibilityElement(children:.combine).accessibilityIdentifier("tokenComparison")
                Divider().opacity(0.55)
            }
            tokenStat("输入",counts.input,tint:TokenUsageChart.inputColor)
            tokenStat("输出",counts.output,tint:TokenUsageChart.outputColor)
            if counts.unclassified>0 {tokenStat("未细分 Token",counts.unclassified,tint:TokenUsageChart.otherColor)}
            if let rate=counts.cacheHitRate {
                StatisticLine("缓存命中率",TokenFormat.percent(rate))
                    .help(cacheHitHelp).accessibilityIdentifier("tokenCacheHitRate")
            }
            StatisticLine("用量记录",TokenFormat.number(Int64(report.events.count)))
        } chart:{
            TokenUsageChart(buckets:report.buckets,period:period)
        }
    }
    private func changeText(_ value:Double)->String {
        let format=NumberFormatter()
        format.locale=ElectricityFormat.locale
        format.numberStyle = .percent
        format.maximumFractionDigits=1
        let text=format.string(from:NSNumber(value:value)) ?? "—"
        return value>0 ? "+"+text:text
    }
    private func tokenStat(_ title:String,_ count:Int64,tint:Color)->some View {
        StatisticLine(title,TokenFormat.compact(count),tint:tint).help(TokenFormat.number(count)+" tokens")
            .accessibilityElement(children:.ignore).accessibilityLabel(L(title)).accessibilityValue(TokenFormat.number(count))
    }
}
