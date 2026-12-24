import SwiftUI
import ThermalCore

struct TokenSourcesView:View {
    @ObservedObject var store:TokenUsageStore
    @Environment(\.presentationMode) private var presentation
    @State private var details=false
    @State private var sourceSearch=""
    @State private var showAllSources=false
    private var visibleSources:[TokenProvider] {
        TokenProvider.allCases.filter {provider in
            let matches=sourceSearch.isEmpty || provider.title.localizedCaseInsensitiveContains(sourceSearch) || provider.rawValue.localizedCaseInsensitiveContains(sourceSearch)
            return matches && (showAllSources || !sourceSearch.isEmpty || store.state(for:provider)=="ready")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Text(L("数据来源与统计口径")).font(AppTypography.section)
                Spacer()
                Toggle(L("本机 Token 统计"),isOn:$store.enabled).toggleStyle(.switch)
            }
            if let warning=store.scanWarning {
                Label(L(warning),systemImage:"exclamationmark.triangle")
                    .font(AppTypography.body).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                TextField(L("搜索 Agent…"),text:$sourceSearch).textFieldStyle(.roundedBorder).frame(maxWidth:260)
                Spacer()
                Toggle(L("显示全部支持的工具"),isOn:$showAllSources).toggleStyle(.checkbox)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:14) {
                    ForEach(visibleSources) {provider in sourceRow(provider)}
                }.padding(.trailing,6)
            }.frame(height:240)
            Divider()
            AppDisclosureGroup(L("统计说明"),isExpanded:$details) {
                VStack(alignment:.leading,spacing:8) {
                    Text(L("Cursor 读取本机 Tokscale 已同步的用量缓存；ShowMac 不会登录或自动同步账户。部分工具由上游根据文本估算 Token，并非精确账单。"))
                    Link("Tokscale · MIT",destination:URL(string:"https://github.com/junhoyeo/tokscale")!).font(AppTypography.caption)
                    Text(L("随包原生引擎每分钟检查日志变化，后台更新并复用缓存；只保存用量元数据，不保存对话内容或读取登录密钥。"))
                    Text(L("总量 = 输入 + 输出 + 未细分 Token（若有）；缓存与推理已包含在对应分类内，不重复相加。未提供分类的数据会单独标明。"))
                    Text(L("解析和去重直接复用 Tokscale。部分来源包含上游估算值；删除本机日志会改变覆盖范围。统计不代表账户额度或实际账单。"))
                    Text(L("仅支持日志中实际记录的用量；其他设备、网页聊天和未记录的请求不会自动计入。"))
                }.font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true).padding(.top,8)
            }
            HStack {
                Button(L("恢复默认日志位置")){store.resetDirectories()}.buttonStyle(.borderless)
                if store.hasScanned,store.snapshot.engineFailure==nil {
                    Text(store.snapshot.scannedAt,style:.time).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        .help(ElectricityFormat.powerDate(store.snapshot.scannedAt))
                }
                Spacer()
                Button(L("完成")){presentation.wrappedValue.dismiss()}.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width:580)
            .onAppear {if store.availableProviders.isEmpty {showAllSources=true}}
    }
    private func sourceStateTitle(_ provider:TokenProvider)->String {
        switch store.state(for:provider) {
        case "ready":return "已检测到"
        case "error":return "读取失败"
        case "pending":return "等待扫描"
        default:return "未检测到用量"
        }
    }
    private func sourceRow(_ provider:TokenProvider)->some View {
        HStack(alignment:.top,spacing:12) {
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:8) {
                    Text(provider.title).font(AppTypography.body)
                    Text(L(sourceStateTitle(provider))).font(AppTypography.caption)
                }
                Text(store.location(for:provider)).font(AppTypography.caption).appTextSelection().lineLimit(2)
            }
            Spacer(minLength:4)
            if provider.supportsCustom {Button(L("选择文件夹…")){store.chooseDirectory(for:provider)}.buttonStyle(.borderless)}
        }.foregroundColor(Palette.secondaryText)
    }
}
