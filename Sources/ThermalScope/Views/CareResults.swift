import SwiftUI
import ThermalCore

struct CareResults:View {
    @ObservedObject var care:CareStore
    let model:AppModel
    let module:CareModule
    @State private var confirming:CareEntry?
    @State private var sortByName=false
    @State private var selectableOnly=false
    private var kinds:[CareKind] {
        let available=Set(care.moduleRows.map(\.kind))
        return CareKind.allCases.filter{available.contains($0)}
    }
    private var rows:[CareEntry] {
        let rows=selectableOnly ? care.visible.filter(\.selectable):care.visible
        if sortByName {
            let order:ComparisonResult=module == .protection || module == .startup ? .orderedDescending:.orderedAscending
            return rows.sorted{$0.title.localizedStandardCompare($1.title) == order}
        }
        return rows
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            controls
            if !care.report.finished.contains(module) {
                Button(L("开始检查")){care.scan([module])}.buttonStyle(AppChoiceButtonStyle(expanded:true))
            } else {
                VStack(alignment:.leading,spacing:12) {
                    HStack(spacing:10) {
                        let choices:[AppChoice<CareKind?>]=[AppChoice(nil,L("全部"))]+kinds.map{AppChoice(Optional($0),L($0.rawValue))}
                        if choices.count>2 {
                            AppChoicePicker(title:L("文件分类"),selection:$care.filter,choices:choices,labelWidth:132)
                        }
                        NativeSearchField(title:L("搜索名称或标识"),text:$care.query).frame(height:24)
                        if selectableOnly || (care.moduleRows.contains(where:\.selectable) && care.moduleRows.contains(where:{!$0.selectable})) {
                            Button {selectableOnly.toggle()} label:{
                                Label(L("仅可选项"),systemImage:selectableOnly ? "checkmark.square.fill":"square")
                            }.buttonStyle(AppChoiceButtonStyle(expanded:selectableOnly))
                                .accessibilityAddTraits(selectableOnly ? .isSelected:[])
                        }
                        AppIconButton(title:L("切换排序"),symbol:sortByName ? "textformat.abc":"arrow.up.arrow.down"){sortByName.toggle()}
                    }
                    let visible=rows
                    if visible.isEmpty {
                        Text(L("没有符合条件的项目")).foregroundColor(Palette.secondaryText).font(AppTypography.body).frame(maxWidth:.infinity,minHeight:65)
                    } else {
                        HStack {
                            Text(toolItemCount(visible.count)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            Spacer()
                            if visible.count != care.moduleRows.count {
                                let bytes=visible.reduce(Int64(0)){$0+($1.bytes ?? 0)}
                                if bytes>0 {Text(careBytes(bytes)).font(AppTypography.number(14,weight:.medium))}
                            } else if !care.selection.isEmpty {
                                Text(String(format:L("已选 %d 项"),care.selection.count)).font(AppTypography.caption).foregroundColor(Palette.violet)
                            }
                        }
                        LazyVStack(spacing:0) {
                            ForEach(visible) {entry in
                                Divider().opacity(0.65)
                                row(entry)
                            }
                        }
                    }
                }.subtlePanel(padding:16)
            }
        }.onChange(of:care.filter) {_ in selectableOnly=false}
            .alert(item:$confirming){item in
            if item.kind == .app {
                return Alert(title:Text(L("查询 App Store 版本？")),
                    message:Text(L("将以下应用标识发送给 Apple")+" \n"+(item.identifier ?? "")),
                    primaryButton:.default(Text(L("检查更新"))){care.checkUpdate(item)},secondaryButton:.cancel(Text(L("取消"))))
            }
            return Alert(title:Text(L(item.disabled==true ? "允许下次登录时启动？":"禁止下次登录时启动？")),
                message:Text(item.title+"\n"+L("只更改当前用户的启动设置，不结束正在运行的任务。")),
                primaryButton:.default(Text(L("确认"))){care.toggle(item)},secondaryButton:.cancel(Text(L("取消"))))
        }
    }
    private func settings(_ key:String) {
        guard let url=URL(string:"x-apple.systempreferences:"+key),NSWorkspace.shared.open(url) else {
            NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/System Settings.app"));return
        }
    }
    @ViewBuilder private var controls:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:10) {
                AppGlyph(module.symbol,size:23)
                Text(L(module.summary)).font(AppTypography.section)
                Spacer()
                if care.report.finished.contains(module) {Text(care.report.date,style:.time).font(AppTypography.caption).foregroundColor(Palette.secondaryText)}
            }
            if !care.moduleRows.isEmpty {
                CareBreakdown(module:module,rows:care.moduleRows)
                Divider().opacity(0.6)
            }
            switch module {
            case .cleanup:
                note("缓存、日志和构建产物需超过 7 天未修改。邮件、版本、废纸篓和偏好设置仅供查看。")
                HStack {
                    tool("打开废纸篓"){if let url=URL(string:"trash:") {NSWorkspace.shared.open(url)}}
                    tool("文稿版本"){let panel=NSOpenPanel();panel.canChooseFiles=true;if panel.runModal() == .OK,let file=panel.url {versionFile=file}}
                }
            case .applications:
                note("每次单独确认卸载一个应用。疑似残留仅包含超过 30 天未修改、未匹配到应用的缓存。")
                HStack {
                    tool("App Store 更新"){if let url=URL(string:"macappstore://showUpdatesPage") {NSWorkspace.shared.open(url)}}
                    tool("系统更新"){settings("com.apple.Software-Update-Settings.extension")}
                }
            case .clutter:
                note("检查下载和桌面的文件。进入空间透视可逐层查看其他目录并比较文件内容。")
                HStack {
                    tool("空间透视"){model.navigation.page = .space}
                    tool("查找重复文件"){if model.space.choose(initial:.duplicates) {model.navigation.page = .space}}
                    tool("相似图片"){if model.space.choose(initial:.similar) {model.navigation.page = .space}}
                }
            case .startup:
                note("可切换当前用户的启动代理。系统服务只读，其他登录项可在系统设置中管理。")
                HStack {
                    tool("登录项与扩展"){settings("com.apple.LoginItems-Settings.extension")}
                    tool("进程活动"){model.navigation.go(.processes)}
                    tool("性能诊断"){model.navigation.go(.findings)}
                }
            case .protection:
                note("系统状态和签名检查不会判定文件是否含有恶意软件。")
                HStack {
                    tool("验证应用签名",care.verifyApplications)
                    tool("隐私与安全性"){settings("com.apple.settings.PrivacySecurity.extension")}
                    if care.clam != nil {tool("用 ClamAV 扫描…",care.checkFolder)}
                    else {tool("安装 ClamAV 指南"){NSWorkspace.shared.open(URL(string:"https://docs.clamav.net/manual/Installing.html")!)}}
                }
                if care.clam != nil {
                    HStack {
                        Toggle(L("扫描压缩文件"),isOn:$care.scanArchives)
                        Toggle(L("扫描邮件附件"),isOn:$care.scanMail)
                    }.toggleStyle(.checkbox)
                }
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(18).modifier(NeutralPanelSurface())
            .sheet(isPresented:Binding(get:{versionFile != nil},set:{if !$0 {versionFile=nil}})){
                if let file=versionFile {DocumentVersions(file:file,close:{versionFile=nil})}
            }
    }
    @State private var versionFile:URL?
    private func tool(_ label:String,_ action:@escaping()->Void)->some View {
        Button(L(label),action:action).buttonStyle(AppChoiceButtonStyle())
    }
    private func note(_ text:String)->some View {
        Text(L(text)).font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
    }
    private func row(_ entry:CareEntry)->some View {
        let selected=care.selection.contains(entry.id)
        let protection=module == .protection
        let status=entry.attention ? Palette.warmReading:Palette.jade
        return HStack(spacing:11) {
            if entry.kind == .app && entry.selectable {
                Color.clear.frame(width:20,height:1)
            } else if entry.selectable {
                Toggle(entry.title,isOn:Binding(get:{care.selection.contains(entry.id)},set:{select in
                    if select {care.selection.insert(entry.id)} else {care.selection.remove(entry.id)}
                })).labelsHidden().toggleStyle(.checkbox).frame(width:20)
            } else if !protection && !entry.canToggle {
                Image(systemName:entry.attention ? "exclamationmark.circle":"lock")
                    .font(.system(size:11)).frame(width:20)
                    .foregroundColor(entry.attention ? Palette.warmReading:Palette.secondaryText)
                    .help(L(entry.attention ? "待复核":"仅查看"))
            } else if !protection {Color.clear.frame(width:20,height:1)}
            if entry.kind == .app,let url=entry.url {
                Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:30,height:30)
            } else if protection {
                AppGlyph(entry.attention ? "exclamationmark.shield":"checkmark.shield",tint:status,size:30)
            } else {
                AppGlyph(entry.kind.toolSymbol,size:30)
            }
            VStack(alignment:.leading,spacing:4) {
                Text(entry.kind == .security ? L(entry.title):entry.title).font(.system(size:13,weight:.medium)).lineLimit(1).truncationMode(.middle)
                let description=entry.detail.isEmpty ? L(entry.kind.rawValue) : L(entry.kind.rawValue)+" · "+L(entry.detail)
                if entry.kind != .security {
                    Text(description).font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(1).truncationMode(.middle)
                }
            }.frame(maxWidth:.infinity,alignment:.leading).help(entry.url?.path ?? entry.detail)
            if entry.kind == .security && !entry.detail.isEmpty {
                Text(L(entry.detail)).font(.system(size:12,weight:.medium)).foregroundColor(status)
                    .padding(.horizontal,10).frame(minHeight:24).appBackground(status.opacity(0.10),in:Capsule())
            }
            if let bytes=entry.bytes {Text(careBytes(bytes)).font(AppTypography.number(13)).lineLimit(1)}
            if entry.canToggle {
                Button(L(entry.disabled==true ? "启用":"停用")){confirming=entry}.buttonStyle(AppChoiceButtonStyle())
            }
            if entry.kind == .app {
                if entry.selectable {
                    Button(L("卸载…")){care.requestUninstall(entry)}.buttonStyle(AppChoiceButtonStyle())
                        .disabled(!care.selection.isEmpty)
                        .help(L(care.selection.isEmpty ? "卸载应用":"请先清空文件选择，再单独卸载应用。"))
                }
                AppIconButton(title:L("检查更新"),symbol:"arrow.down.circle"){confirming=entry}
            }
            if entry.kind == .versions,let file=entry.url {tool("查看版本"){versionFile=file}}
            if let url=entry.url,url.isFileURL {
                AppIconButton(title:L("在访达中显示"),symbol:"magnifyingglass"){NSWorkspace.shared.activateFileViewerSelecting([url])}
                AppIconButton(title:L("忽略此项"),symbol:"minus.circle"){care.ignore(url)}
            } else if let url=entry.url,entry.kind == .update {tool("前往更新"){NSWorkspace.shared.open(url)}}
        }.padding(.vertical,9)
            .appBackground {
                if selected {RoundedRectangle(cornerRadius:9).fill(Palette.violet.opacity(0.08)).padding(.horizontal,-7)}
            }
    }
}

private struct DocumentVersions:View {
    let file:URL
    let close:()->Void
    @State private var versions=[NSFileVersion]()
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {Text(file.lastPathComponent).font(AppTypography.section).lineLimit(1);Spacer();Button(L("完成"),action:close)}
            if versions.isEmpty {Text(L("没有可查看的版本")).foregroundColor(Palette.secondaryText)}
            ScrollView {
                VStack(spacing:10) {
                    ForEach(versions.indices,id:\.self) {i in
                        let version=versions[i]
                        HStack {
                            if let date=version.modificationDate {Text(date,style:.date);Text(date,style:.time)}
                            Spacer()
                            Button(L("打开")){NSWorkspace.shared.open(version.url)}.buttonStyle(AppChoiceButtonStyle())
                        }
                    }
                }
            }
        }.padding(20).frame(width:470,height:300).onAppear{versions=NSFileVersion.otherVersionsOfItem(at:file) ?? []}
    }
}
