import SwiftUI
import ThermalCore

struct TokenToolbar:View {
    let model:AppModel
    @ObservedObject var navigation:DiagnosticNavigation
    @ObservedObject var store:TokenUsageStore
    init(model:AppModel) {self.model=model;navigation=model.navigation;store=model.tokens}

    private var agentChoices:[AppChoice<String>] {
        var available=store.availableProviders
        if let selected=TokenProvider(rawValue:navigation.tokenProvider) {available.insert(selected)}
        return [AppChoice("all",L("全部 Agent"),symbol:"square.grid.2x2")]+available.sorted{$0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending}.map {
            AppChoice($0.rawValue,AgentProviderArtwork.title($0),symbol:AgentProviderArtwork.symbol($0),image:AgentProviderArtwork.image($0))
        }
    }
    var body:some View {
        HStack(spacing:10) {
            AppChoicePicker(title:L("按 Agent 筛选"),selection:$navigation.tokenProvider,choices:agentChoices,listWidth:230,maximumListHeight:280)
                .accessibilityIdentifier("tokenProvider")
            TokenPinButton(model:model,provider:navigation.tokenProvider,period:navigation.tokenSelection.period)
            AppIconButton(title:L("刷新 Token 统计"),symbol:"arrow.clockwise"){store.refresh()}
                .disabled(store.isScanning || !store.enabled)
            AppIconButton(title:L("数据来源与统计口径"),symbol:"slider.horizontal.3"){navigation.showTokenSources=true}
                .accessibilityIdentifier("tokenSources")
        }.sheet(isPresented:$navigation.showTokenSources) {
            TokenSourcesView(store:store).preferredColorScheme(model.colorScheme)
        }
    }
}

struct TokenDashboard:View {
    let model:AppModel
    @ObservedObject var navigation:DiagnosticNavigation
    @ObservedObject var store:TokenUsageStore
    init(model:AppModel) {self.model=model;navigation=model.navigation;store=model.tokens}

    private var provider:TokenProvider? {TokenProvider(rawValue:navigation.tokenProvider)}
    private var selection:UsageSelection {navigation.tokenSelection}
    private var emptyTitle:String? {
        if !store.enabled {return "Token 统计已暂停"}
        if !store.hasScanned {return "正在读取本机用量日志…"}
        if let provider,store.state(for:provider) != "ready" {return "未检测到该工具的本机用量"}
        if !store.snapshot.events.isEmpty {return nil}
        if store.snapshot.unreadable>0 {return "暂时无法读取 Agent 用量，请重试"}
        return "未找到可统计的 Token 日志"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            if let emptyTitle {
                VStack(spacing:12) {
                    if !store.hasScanned && store.enabled {ProgressView().appControlSize(.small)}
                    else {
                        Image(systemName:store.enabled ? "doc.text.magnifyingglass":"pause.circle")
                            .font(.system(size:30)).foregroundColor(Palette.violet)
                    }
                    Text(L(emptyTitle)).foregroundColor(Palette.secondaryText)
                    if store.hasScanned || !store.enabled {
                        Button(L("数据来源与统计口径")) {navigation.showTokenSources=true}
                    }
                }.frame(maxWidth:.infinity,minHeight:180).subtlePanel(padding:18)
            } else {
                let range=selection.range
                let report=store.report(in:range,provider:provider,period:selection.period)
                VStack(alignment:.leading,spacing:16) {
                    periodControls(range)
                    if report.events.isEmpty {
                        VStack(spacing:10) {
                            Text(L("当前时段没有用量记录")).foregroundColor(Palette.secondaryText)
                            if let last=store.activity.lastDay(for:provider) {
                                Button(L("查看最近记录")+" · "+ElectricityFormat.date(last)) {
                                    navigation.tokenSelection = .day(last)
                                }.buttonStyle(.borderless)
                            }
                        }.frame(maxWidth:.infinity,minHeight:144)
                    } else {
                        TokenSummary(report:report,period:selection.period)
                            .id(navigation.tokenProvider+selection.period.rawValue+String(range.start.timeIntervalSince1970))
                    }
                }.subtlePanel(padding:18)
                HStack(spacing:14) {
                    TokenActivityCard(activity:store.activity,provider:provider,selection:$navigation.tokenSelection)
                    TokenModelShare(distribution:TokenModelDistribution(report.models))
                }
                if !report.events.isEmpty {
                    TokenBreakdown(report:report,provider:$navigation.tokenProvider)
                }
            }
            if store.enabled && store.snapshot.unreadable+store.snapshot.malformed+store.snapshot.unresolvedForks>0 {
                Label(L("部分日志无法读取或不完整，当前结果可能不完整。"),systemImage:"exclamationmark.triangle")
                    .font(AppTypography.caption).foregroundColor(.orange)
            }
            if store.enabled {AgentQuotaPanel(model:model)}
        }.accessibilityElement(children:.contain).accessibilityIdentifier("tokenUsageSection")
    }
    private func periodControls(_ range:DateInterval)->some View {
        HStack(spacing:10) {
            AppSegmentedPicker(title:L("统计周期"),selection:selection.period,
                choices:ElectricityPeriod.allCases.map{AppChoice($0,L($0.title))},
                onSelect:{navigation.tokenSelection.period=$0})
                .accessibilityIdentifier("tokenPeriod")
            Spacer(minLength:0)
            AppIconButton(title:L("上一周期"),symbol:"chevron.left"){navigation.tokenSelection.move(-1)}
                .disabled(store.firstDate.map{range.start<=$0} ?? true)
            Text(ElectricityFormat.period(range,period:selection.period)).font(.system(size:13,weight:.medium))
                .lineLimit(1).minimumScaleFactor(0.8).appMonospacedDigit()
            AppIconButton(title:L("下一周期"),symbol:"chevron.right"){navigation.tokenSelection.move(1)}
                .disabled(range.end>Date())
            AppIconButton(title:L(selection.period.currentTitle),symbol:"calendar"){navigation.tokenSelection.anchor=nil}
                .disabled(selection.anchor==nil)
        }
    }
}

private struct TokenSummary:View {
    let report:TokenUsageReport
    let period:ElectricityPeriod
    private var cacheHitHelp:String {
        [L("缓存命中率 = 缓存读取 Token ÷ 输入 Token；输入已包含缓存读取与写入。"),
         TokenFormat.number(report.counts.cacheRead)+" / "+TokenFormat.number(report.counts.input),
         L("按当前工具和时间范围的日志合计计算；无输入时显示 —。未上报的缓存细分无法反映实际命中情况。")].joined(separator:"\n")
    }
    var body:some View {
        let counts=report.counts
        HStack(spacing:26) {
            VStack(alignment:.leading,spacing:8) {
                MetricValue(value:TokenFormat.compact(counts.total),unit:"tokens",size:34,weight:.semibold)
                    .help(TokenFormat.number(counts.total)+" tokens")
                    .accessibilityLabel(L("总 Token")+" "+TokenFormat.number(counts.total))
                    .padding(.bottom,3)
                tokenStat("输入",counts.input,tint:TokenUsageChart.inputColor)
                tokenStat("输出",counts.output,tint:TokenUsageChart.outputColor)
                if counts.unclassified>0 {tokenStat("未细分 Token",counts.unclassified,tint:TokenUsageChart.otherColor)}
                stat("缓存命中率",TokenFormat.percent(counts.cacheHitRate))
                    .help(cacheHitHelp).accessibilityIdentifier("tokenCacheHitRate")
                stat("用量记录",TokenFormat.number(Int64(report.events.count)))
            }.frame(width:196,alignment:.leading)
            TokenUsageChart(buckets:report.buckets,period:period)
        }
    }
    private func tokenStat(_ title:String,_ count:Int64,tint:Color)->some View {
        stat(title,TokenFormat.compact(count),tint:tint).help(TokenFormat.number(count)+" tokens")
            .accessibilityElement(children:.ignore).accessibilityLabel(L(title)).accessibilityValue(TokenFormat.number(count))
    }
    private func stat(_ title:String,_ value:String,tint:Color?=nil)->some View {
        HStack(spacing:6) {
            if let tint {Circle().fill(tint).frame(width:8,height:8)}
            Text(L(title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            Spacer(minLength:3)
            Text(value).font(AppTypography.number(13,weight:.medium)).appMonospacedDigit()
        }.lineLimit(1).minimumScaleFactor(0.85).accessibilityElement(children:.combine)
    }
}
