import SwiftUI
import ThermalCore

struct TokenBreakdown:View {
    @Environment(\.consoleLayout) private var layout
    private var numberWidth:CGFloat {layout.wide ? layout.width*0.15:86}
    let report:TokenUsageReport
    @Binding var provider:String
    @State private var agentSort=TokenAgentSort.total
    @State private var agentAscending=false
    @State private var models=false
    @State private var details=false

    private var columns:[TokenAgentSort] {
        report.counts.cacheHitRate == nil ? [.total,.input,.output]:[.total,.input,.output,.cacheHitRate]
    }
    private var sort:TokenAgentSort {agentSort == .cacheHitRate && report.counts.cacheHitRate == nil ? .total:agentSort}
    var body:some View {
        VStack(spacing:5) {
            HStack(spacing:6) {
                Text(L("用量明细")).font(AppTypography.section)
                Button {details.toggle()} label:{Image(systemName:"info.circle").foregroundColor(Palette.secondaryText)}
                    .buttonStyle(.plain).accessibilityLabel(L("Token 明细"))
                    .appPopover(isPresented:$details) {countDetails}
                Spacer()
                AppSegmentedPicker(title:L("用量明细"),selection:models,
                    choices:[AppChoice(false,"Agent"),AppChoice(true,L("模型"))],compact:true,onSelect:{models=$0})
            }
            HStack(spacing:10) {
                columnHeader(.name).frame(maxWidth:.infinity,alignment:.leading)
                ForEach(columns,id:\.self) {sort in
                    columnHeader(sort).frame(width:numberWidth,alignment:.trailing)
                }
            }.padding(.horizontal,6)
            Divider().opacity(0.5)
            if models {
                let rows=report.sortedModels(by:sort,ascending:agentAscending)
                table(rows) {row in
                    let name=row.model.isEmpty ? L("未记录模型"):row.model
                    rowContent(row.provider,name:name,counts:row.counts)
                        .help(row.provider.title+" · "+name+"\n"+summary(row.counts))
                        .accessibilityElement(children:.ignore)
                        .accessibilityLabel(row.provider.title+" · "+name)
                        .accessibilityValue(summary(row.counts)).accessibilityIdentifier("tokenModelTotal-"+row.id)
                }
            } else {
                let rows=report.sortedAgents(by:sort,ascending:agentAscending)
                table(rows) {agent in
                    let selected=provider==agent.id
                    Button {provider = selected ? "all":agent.id} label:{
                        rowContent(agent.provider,name:AgentProviderArtwork.title(agent.provider),counts:agent.counts)
                            .appBackground(selected ? Palette.controlHover:Color.clear,in:RoundedRectangle(cornerRadius:6))
                    }.buttonStyle(.plain).help(summary(agent.counts)+"\n"+L("点击筛选该 Agent，再次点击显示全部"))
                        .accessibilityElement(children:.ignore).accessibilityLabel(AgentProviderArtwork.title(agent.provider))
                        .accessibilityValue(summary(agent.counts)).accessibilityIdentifier("tokenAgentRow-"+agent.id)
                }
            }
        }.subtlePanel(padding:16).accessibilityElement(children:.contain).accessibilityLabel(L("用量明细"))
    }
    @ViewBuilder private func table<Row:Identifiable,Content:View>(_ rows:[Row],@ViewBuilder row:@escaping(Row)->Content)->some View {
        if rows.count>7 {
            ScrollView {LazyVStack(spacing:2) {ForEach(rows,content:row)}}.frame(height:250)
        } else {
            VStack(spacing:2) {ForEach(rows,content:row)}
        }
    }
    private var countDetails:some View {
        let counts=report.counts
        return VStack(alignment:.leading,spacing:10) {
            detail("总 Token",counts.total)
            Divider()
            detail("输入",counts.input)
            detail("其中缓存读取",counts.cacheRead)
            detail("其中缓存写入",counts.cacheWrite)
            detail("输出",counts.output)
            detail("其中推理输出",counts.reasoning)
            if counts.unclassified>0 {detail("未细分 Token",counts.unclassified)}
        }.font(AppTypography.body).padding(18).frame(width:310)
    }
    private func detail(_ title:String,_ count:Int64)->some View {
        HStack {
            Text(L(title)).foregroundColor(Palette.secondaryText)
            Spacer()
            Text(TokenFormat.number(count)).appMonospacedDigit()
        }
    }
    private func columnHeader(_ sort:TokenAgentSort)->some View {
        let active=self.sort==sort
        let title=sort == .name ? (models ? L("模型"):"Agent"):L(sort.title)
        return Button {
            if active {agentSort=sort;agentAscending.toggle()}
            else {agentSort=sort;agentAscending=sort == .name}
        } label:{
            HStack(spacing:4) {
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                if active {Image(systemName:agentAscending ? "chevron.up":"chevron.down").font(.system(size:9,weight:.semibold))}
            }.font(.system(size:11,weight:.medium)).foregroundColor(active ? Palette.violet:Palette.secondaryText)
                .frame(height:24).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(L(models ? "模型排序":"Agent 排序")+" · "+title)
            .accessibilityValue(active ? L(agentAscending ? "升序":"降序"):"")
            .help(active ? L("切换排序方向"):L(models ? "模型排序":"Agent 排序")+" · "+title)
            .accessibilityIdentifier("tokenAgentSort."+sort.rawValue)
    }
    private func summary(_ counts:TokenCounts)->String {
        [L("总 Token")+" "+TokenFormat.number(counts.total),
         L("输入")+" "+TokenFormat.number(counts.input),
         L("输出")+" "+TokenFormat.number(counts.output),
         counts.cacheHitRate.map{L("缓存命中率")+" "+TokenFormat.percent($0)}].compactMap{$0}.joined(separator:", ")
    }
    private func rowContent(_ agent:TokenProvider,name:String,counts:TokenCounts)->some View {
        HStack(spacing:10) {
            HStack(spacing:8) {
                AgentProviderBadge(provider:agent,size:23)
                Text(name).lineLimit(1).truncationMode(.middle)
            }.frame(maxWidth:.infinity,alignment:.leading)
            agentColumn(TokenFormat.compact(counts.total),emphasis:true)
            agentColumn(TokenFormat.compact(counts.input))
            agentColumn(TokenFormat.compact(counts.output))
            if report.counts.cacheHitRate != nil {agentColumn(TokenFormat.percent(counts.cacheHitRate))}
        }.font(AppTypography.caption).appMonospacedDigit().foregroundColor(Palette.primaryText)
            .padding(.horizontal,6).frame(height:32).contentShape(Rectangle())
    }
    private func agentColumn(_ text:String,emphasis:Bool=false)->some View {
        Text(text).fontWeight(emphasis ? .semibold:.regular).lineLimit(1).minimumScaleFactor(0.8)
            .frame(width:numberWidth,alignment:.trailing).foregroundColor(emphasis ? Palette.primaryText:Palette.secondaryText)
    }
}
