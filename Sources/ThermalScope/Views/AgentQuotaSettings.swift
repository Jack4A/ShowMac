import UniformTypeIdentifiers
import AppKit
import SwiftUI
import ThermalCore

struct AgentQuotaSettings:View {
    @ObservedObject var store:TokenUsageStore
    let preview:Bool
    @State private var provider:TokenProvider
    @State private var search=""
    @State private var connecting=false
    @Environment(\.presentationMode) private var presentation
    init(store:TokenUsageStore,initial:TokenProvider?,preview:Bool) {
        self.store=store;self.preview=preview
        _provider=State(initialValue:initial ?? store.quotaGroups().first?.provider ?? .codex)
    }
    var body:some View {
        let active=Set(store.quotaGroups().map(\.provider))
        let configured=store.availableProviders.map(\.rawValue)+Array(store.budgets.keys)+Array(store.quotaPaths.keys)
        let agents=TokenProvider.allCases.filter{
            search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.rawValue.localizedCaseInsensitiveContains(search)
        }.sorted{
            func rank(_ p:TokenProvider)->Int {
                if active.contains(p) {return 0}
                if configured.contains(p.rawValue) {return 1}
                return 2
            }
            return (rank($0),$0.title)<(rank($1),$1.title)
        }
        VStack(spacing:16) {
            HStack {
                Text(L("管理额度")).font(.system(size:18,weight:.semibold))
                Spacer()
                Button(L("完成")){presentation.wrappedValue.dismiss()}.keyboardShortcut(.cancelAction)
            }
            HStack(alignment:.top,spacing:16) {
                VStack(spacing:10) {
                    NativeSearchField(title:L("搜索 Agent"),text:$search).frame(height:26)
                    ScrollView {
                        LazyVStack(spacing:3) {
                            ForEach(agents) {agent in
                                Button {provider=agent} label:{
                                    HStack(spacing:8) {
                                        AgentProviderBadge(provider:agent,size:18,background:false)
                                        Text(AgentProviderArtwork.title(agent)).lineLimit(1).minimumScaleFactor(0.8)
                                        Spacer(minLength:0)
                                        if active.contains(agent) {Image(systemName:"checkmark").foregroundColor(Palette.violet)}
                                    }.font(AppTypography.body).padding(8).contentShape(Rectangle())
                                        .appBackground(provider==agent ? Palette.selection:Color.clear,in:RoundedRectangle(cornerRadius:8))
                                }.buttonStyle(.plain).accessibilityAddTraits(provider==agent ? .isSelected:[])
                            }
                        }
                    }
                }.frame(width:184)
                Divider()
                ScrollView(showsIndicators:false) {
                    VStack(alignment:.leading,spacing:14) {
                        HStack {
                            AgentProviderBadge(provider:provider,size:28)
                            Text(AgentProviderArtwork.title(provider)).font(AppTypography.section)
                            Spacer()
                            if provider == .claude {
                                Button(L("Claude Code 同步")){connecting=true}
                                    .buttonStyle(AppChoiceButtonStyle()).accessibilityIdentifier("claudeQuotaConnection")
                            }
                        }
                        AgentQuotaSetup(store:store,agent:provider,preview:preview).id(provider)
                        VStack(alignment:.leading,spacing:8) {
                            Toggle(L("读取 CodexBar 共享额度"),isOn:Binding(get:{store.useSharedQuota},set:store.setSharedQuota))
                                .toggleStyle(.checkbox).font(AppTypography.body)
                            Text(L("适用于所有匹配的 Agent。请先在 CodexBar 中启用 shareUsageWithCLI。"))
                                .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
                        }.frame(maxWidth:.infinity,alignment:.leading).subtlePanel(padding:14)
                    }.padding(1)
                }
            }
        }.padding(20).frame(width:698,height:510).background(Palette.canvas)
            .sheet(isPresented:$connecting){ClaudeQuotaConnectionSheet(store:store,preview:preview)}
    }
}

private struct AgentQuotaSetup:View {
    @ObservedObject var store:TokenUsageStore
    let agent:TokenProvider
    let preview:Bool
    @State private var amount=""
    @State private var period:ElectricityPeriod = .month
    @State private var issue=false
    @State private var copied=false

    private var limit:Int64? {Int64(amount.trimmingCharacters(in:.whitespacesAndNewlines)).flatMap{$0>0 ? $0:nil}}
    private var file:URL {TokenUsageStore.quotaFolder.appendingPathComponent(agent.rawValue+".json")}
    private var saved:AgentTokenBudget? {store.budgets[agent.rawValue]}
    var body:some View {
        let path=store.quotaPaths[agent.rawValue]
        let groups=store.quotaGroups().filter{$0.provider==agent && !$0.isBudget}
        VStack(alignment:.leading,spacing:14) {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Text(L("账户余量")).font(AppTypography.section)
                    Spacer()
                    if let row=groups.first?.first {
                        Text(row.origin == .codexBar ? "CodexBar":QuotaFormat.updated(row)).foregroundColor(Palette.secondaryText)
                    }
                }
                ForEach(groups) {group in
                    ForEach(group.rows) {row in
                        if let left=row.remaining() {
                            HStack {
                                if !group.isStandard {Text(group.first.poolName ?? group.pool).lineLimit(1)}
                                Text(QuotaFormat.window(row,compact:true))
                                Spacer()
                                Text(QuotaFormat.percent(left)).font(AppTypography.number(13,weight:.semibold)).foregroundColor(QuotaFormat.color(left))
                            }
                        }
                    }
                }
                if agent == .codex && path==nil {Text(L("自动读取 Codex 的本机额度报告。")).foregroundColor(Palette.secondaryText)}
                Text(L("选择会持续更新的 JSON 额度报告，或将报告写入默认路径。"))
                    .foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
                Text((path ?? file.path).replacingOccurrences(of:FileManager.default.homeDirectoryForCurrentUser.path,with:"~"))
                    .font(.system(size:11,design:.monospaced)).fixedSize(horizontal:false,vertical:true).appTextSelection()
                HStack {
                    Button(L("选择报告…"),action:choose).disabled(preview)
                    Button(L(copied ? "已复制示例":"复制 JSON 示例"),action:copyTemplate)
                    if path != nil {Button(L("恢复默认")){store.setQuotaFile(nil,for:agent);issue=false}}
                }.buttonStyle(AppChoiceButtonStyle())
                if issue {Text(L("请选择匹配该 Agent 且仍有效的额度报告。")).foregroundColor(Palette.warmReading)}
            }.font(AppTypography.caption).subtlePanel(padding:14)
            VStack(alignment:.leading,spacing:9) {
                Text(L("本机预算")).font(AppTypography.section)
                Text(L("仅按本机记录的 Token 计算，独立于账户余量。")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                HStack {
                    AppChoicePicker(title:L("统计周期"),selection:$period,choices:ElectricityPeriod.allCases.map{AppChoice($0,L($0.currentTitle))})
                    TextField(L("Token 上限"),text:$amount).textFieldStyle(.roundedBorder)
                    if saved != nil {Button(L("移除")){store.setBudget(nil,for:agent);amount=""}.buttonStyle(AppChoiceButtonStyle())}
                    Button(L("保存")){if let limit {store.setBudget(AgentTokenBudget(limit:limit,period:period),for:agent)}}
                        .buttonStyle(AppChoiceButtonStyle()).disabled(limit==nil || (limit==saved?.limit && period==saved?.period))
                }
            }.subtlePanel(padding:14)
        }.onAppear {
            if let saved {amount=String(saved.limit);period=saved.period}
        }
    }
    private func choose() {
        let panel=NSOpenPanel()
        panel.canChooseDirectories=false;panel.allowsMultipleSelection=false;panel.allowedContentTypes=[.json]
        guard panel.runModal() == .OK,let file=panel.url else{return}
        guard !AgentQuotaReports.read(file,for:agent).isEmpty else{issue=true;return}
        issue=false;store.setQuotaFile(file,for:agent)
    }
    private func copyTemplate() {
        let stamp=ISO8601DateFormatter().string(from:Date())
        let example="""
        {"provider":"\(agent.rawValue)","usage":{"updatedAt":"\(stamp)","primary":{"remainingPercent":65,"windowMinutes":300}}}
        """
        NSPasteboard.general.clearContents()
        copied=NSPasteboard.general.setString(example,forType:.string)
    }
}
