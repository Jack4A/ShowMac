import SwiftUI
import ThermalCore

extension CareModule {
    var symbol:String {
        switch self {
        case .cleanup:return "trash"
        case .protection:return "shield.lefthalf.fill"
        case .applications:return "macwindow.on.rectangle"
        case .startup:return "power.circle"
        case .clutter:return "folder"
        }
    }
    var tint:Color {
        switch self {
        case .cleanup,.startup:return Palette.graphite
        case .protection:return Palette.jade
        case .applications:return Palette.plum
        case .clutter:return Palette.ochre
        }
    }
    var summary:String {
        switch self {
        case .cleanup:return "缓存、日志与构建产物"
        case .protection:return "防护状态与应用签名"
        case .applications:return "版本、卸载与残留"
        case .startup:return "登录项与后台服务"
        case .clutter:return "下载、截图与安装包"
        }
    }
}

func careBytes(_ bytes:Int64)->String {
    ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
}

struct CareToolbar:View {
    @ObservedObject var care:CareStore
    var body:some View {
        HStack(spacing:8) {
            ScanCompletion(event:care.completedScans,busy:care.busy || !care.selection.isEmpty)
            if care.applying {
                ProgressView().appControlSize(.small)
            } else if care.working != nil {
                Button(L("取消"),action:care.cancel).buttonStyle(AppChoiceButtonStyle())
            } else {
                if let module=care.screen.module {
                    AppIconButton(title:L("重新扫描"),symbol:"arrow.clockwise"){care.scan([module])}
                }
                if care.screen != .assistant {
                    Button {care.screen = .assistant} label:{Label(L("维护助手"),systemImage:"sparkles")}.buttonStyle(AppChoiceButtonStyle())
                }
                if care.screen != .options {
                    AppIconButton(title:L("检查选项"),symbol:"slider.horizontal.3"){care.screen = .options}
                }
            }
        }.sheet(item:Binding(get:{care.review},set:{if $0==nil {care.dismissReview()}})){pending in
            review(pending)
        }
    }
    private func review(_ pending:CareReview)->some View {
        VStack(alignment:.leading,spacing:14) {
            Text(pending.uninstall ? L("卸载应用") : L("检查所选")+" (\(pending.entries.count))").font(AppTypography.section)
            Text(L("文件会移入废纸篓。已变更或无法确认的文件将跳过。")).font(AppTypography.body)
            if pending.uninstall {
                Text(L("将卸载所选应用，保留文稿、偏好设置和支持文件。")).foregroundColor(Palette.warmReading)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    ForEach(pending.entries) {item in
                        Divider()
                        HStack {Text(item.title).font(AppTypography.body);Spacer();Text(careBytes(item.bytes ?? 0))}
                        Text(item.url?.path ?? "").foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
                    }
                }
            }.frame(maxHeight:250)
            HStack {
                Text(careBytes(pending.entries.reduce(0){$0+($1.bytes ?? 0)})).font(AppTypography.section)
                Spacer()
                Button(L("取消"),action:care.dismissReview).keyboardShortcut(.cancelAction)
                Button(L(pending.uninstall ? "卸载应用":"移入废纸篓")){care.move(pending)}.buttonStyle(AppNativeButtonStyle(prominent:true))
            }
        }.font(AppTypography.caption).padding(22).frame(width:520)
    }
}

struct CarePage:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var care:CareStore
    let model:AppModel
    var body:some View {
        VStack(alignment:.leading,spacing:layout.sectionGap) {
            if let notice=care.notice,!care.busy {
                Text(notice).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
            if let operation=care.working {
                let module=care.scanningModule
                let checked=care.amount>0 ? String(format:L("已检查 %d 项"),care.amount):nil
                let detail=module == nil ? (checked ?? L("系统维护")):[operation,checked].compactMap{$0}.joined(separator:" · ")
                ScanStage(title:module == nil ? operation:L("正在检查"),
                          symbol:module == .cleanup ? "magnifyingglass":(module?.symbol ?? "shield.lefthalf.fill"),
                          detail:detail,
                          count:care.amount,cancel:care.cancel,subject:.maintenance)
            } else if care.applying && care.screen != .home {
                hero
            } else {
                switch care.screen {
                case .home:
                    hero
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:layout.gap),count:3),spacing:layout.gap) {
                        ForEach(CareModule.allCases) {m in
                            ToolTile(title:L(m.rawValue),detail:detail(m),symbol:m.symbol,vertical:true,
                                     checked:care.report.finished.contains(m),attention:care.report.rows(m).contains(where:\.attention),tint:m.tint) {
                                care.open(m)
                            }
                        }
                        ToolTile(title:L("空间透视"),detail:L("目录占用与重复文件"),symbol:ConsolePage.space.symbol,vertical:true,tint:Palette.ochre) {
                            model.navigation.page = .space
                        }
                    }.frame(maxWidth:.infinity).disabled(care.busy)
                    HStack(spacing:18) {
                        ToolLink(title:"本机概览",symbol:"desktopcomputer"){model.navigation.page = .device}
                        Divider().frame(height:20)
                        ToolLink(title:"性能诊断",symbol:"stethoscope"){model.navigation.selectPage(.optimization)}
                        Divider().frame(height:20)
                        ToolLink(title:"进程活动",symbol:"list.bullet.rectangle"){model.navigation.go(.processes)}
                    }.subtlePanel(padding:16)
                case .module(let module):CareResults(care:care,model:model,module:module)
                case .assistant:assistant
                case .options:options
                }
            }
        }
    }
    private var hero:some View {
        let scanned = !care.report.finished.isEmpty
        let total=care.candidates.reduce(Int64(0)){$0+($1.bytes ?? 0)}
        let actionable = !care.candidates.isEmpty || care.report.entries.contains(where:\.attention)
        return ScanHeader(.maintenance,report:scanned) {
            VStack(alignment:scanned ? .leading:.center,spacing:layout.short ? 7:11) {
                if care.applying {
                    HStack(spacing:10) {
                        ProgressView().appControlSize(.small)
                        Text(L("正在处理")).font(.system(size:21,weight:.semibold))
                    }
                } else {
                    if scanned {
                        if total>0 {
                            Text(L("可复核的文件")+" · "+toolItemCount(care.candidates.count))
                                .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            Text(careBytes(total)).font(AppTypography.number(30,weight:.semibold))
                        } else {
                            Text(L(actionable ? "查看待复核项目":"本次检查没有待复核项目")).font(.system(size:20,weight:.semibold))
                        }
                        HStack(spacing:6) {
                            Text(care.report.finished.count==1 ? L("已检查 1 个模块"):String(format:L("已检查 %d 个模块"),care.report.finished.count))
                            Text("·");Text(care.report.date,style:.time)
                        }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    } else {
                        Text(L("检查这台 Mac")).font(.system(size:layout.wide ? 32:25,weight:.semibold))
                        Text(L("检查缓存、启动项与安全设置，确认后再处理。"))
                            .font(AppTypography.body).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
                    }
                    HStack(spacing:12) {
                        if scanned && actionable {
                            Button {care.screen = .assistant} label:{Label(L("查看建议"),systemImage:"list.bullet")}
                                .buttonStyle(ScanButtonStyle())
                            Button(L("重新检查"),action:care.scanEnabled).buttonStyle(AppChoiceButtonStyle())
                        } else {
                            Button(action:care.scanEnabled) {
                                Label(L(scanned ? "重新检查":"开始检查"),systemImage:AppSymbols.resolve("viewfinder"))
                            }.buttonStyle(ScanButtonStyle())
                            if scanned {moduleOptions}
                        }
                    }.padding(.top,4)
                    if !scanned {moduleOptions}
                }
            }.frame(maxWidth:.infinity,alignment:scanned ? .leading:.center)
        }
    }
    private var moduleOptions:some View {
        Button {care.screen = .options} label:{
            HStack(spacing:5) {
                Text(care.enabled.count==1 ? L("1 个模块"):String(format:L("%d 个模块"),care.enabled.count))
                OverviewChevron()
            }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
        }.buttonStyle(.plain).help(L("检查选项"))
    }
    private func detail(_ module:CareModule)->String {
        guard care.report.finished.contains(module) else{return L(module.summary)}
        let rows=care.report.rows(module)
        let n=rows.filter(\.attention).count
        if module == .protection || module == .startup {
            return String(format:L("已检查 %d 项"),rows.count)+(n>0 ? " · "+String(format:L("%d 项待复核"),n):"")
        }
        let sum=rows.reduce(Int64(0)){$0+($1.bytes ?? 0)}
        return toolItemCount(rows.count)+(sum>0 ? " · "+careBytes(sum):"")
    }
    private var assistant:some View {
        VStack(alignment:.leading,spacing:14) {
            let groups=CareModule.allCases.filter{m in care.report.rows(m).contains{$0.attention || ($0.selectable && $0.kind != .app)}}
            if !care.report.finished.isEmpty {
                ForEach(groups) {m in
                    let rows=care.report.rows(m).filter{$0.attention || ($0.selectable && $0.kind != .app)}
                    let size=rows.reduce(Int64(0)){$0+($1.bytes ?? 0)}
                    ToolTile(title:L(m.rawValue),detail:String(format:L("%d 项待复核"),rows.count)+(size>0 ? " · "+careBytes(size):""),symbol:m.symbol) {
                        care.screen = .module(m);care.filter=Set(rows.map(\.kind)).count==1 ? rows.first?.kind:nil
                    }
                }
                if groups.isEmpty {Text(L("本次检查没有待复核项目")).font(AppTypography.body).subtlePanel()}
                if !care.candidates.isEmpty {
                    VStack(alignment:.leading,spacing:10) {
                        Text(L("集中复核")).font(AppTypography.section)
                        NativeSearchField(title:L("搜索名称或标识"),text:$care.query).frame(height:24)
                        LazyVStack(spacing:0) {
                            ForEach(care.candidates.filter{care.query.isEmpty || $0.title.localizedStandardContains(care.query)}) {item in
                                Divider()
                                HStack {
                                    Toggle(item.title,isOn:Binding(get:{care.selection.contains(item.id)},set:{checked in
                                        if checked {care.selection.insert(item.id)} else {care.selection.remove(item.id)}
                                    })).labelsHidden().toggleStyle(.checkbox)
                                    Text(item.title).lineLimit(1).truncationMode(.middle).help(item.url?.path ?? "")
                                    Spacer()
                                    Text(L(item.kind.rawValue)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                                    Text(careBytes(item.bytes ?? 0)).appMonospacedDigit().frame(width:94,alignment:.trailing)
                                    if let url=item.url {AppIconButton(title:L("在访达中显示"),symbol:"magnifyingglass"){NSWorkspace.shared.activateFileViewerSelecting([url])}}
                                }.padding(.vertical,7)
                            }
                        }
                    }.subtlePanel(padding:16)
                }
            } else {hero}
            ToolTile(title:L("查看性能建议"),detail:L("根据实时负载、温度与内存压力诊断"),symbol:"stethoscope") {model.navigation.go(.findings)}
            HStack(spacing:18) {
                ToolLink(title:"CPU 使用率",symbol:"cpu"){model.navigation.showMetric(.cpuUsage)}
                ToolLink(title:"内存",symbol:"memorychip"){model.navigation.showMetric(.memory)}
                ToolLink(title:"空间透视",symbol:ConsolePage.space.symbol){model.navigation.page = .space}
            }.subtlePanel(padding:16)
        }
    }
    private var options:some View {
        VStack(alignment:.leading,spacing:14) {
            VStack(alignment:.leading,spacing:14) {
                Text(L("检查范围")).font(AppTypography.section)
                ForEach(CareModule.allCases) {module in
                    HStack {
                        AppGlyph(module.symbol,size:34)
                        VStack(alignment:.leading,spacing:4) {
                            Text(L(module.rawValue)).font(.system(size:13,weight:.medium))
                            Text(L(module.summary)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        }
                        Spacer()
                        Toggle(L(module.rawValue),isOn:Binding(get:{care.enabled.contains(module)},set:{care.configure(module,$0)}))
                            .labelsHidden().toggleStyle(.switch).accentColor(Palette.violet)
                            .disabled(care.enabled.count==1 && care.enabled.contains(module))
                    }
                    if module != CareModule.allCases.last {Divider()}
                }
            }.subtlePanel(padding:18)
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(L("维护忽略列表")).font(AppTypography.section);Spacer()
                    Button(L("添加项目…"),action:care.addExclusion).buttonStyle(AppChoiceButtonStyle())
                }
                ForEach(care.ignored.sorted(),id:\.self){path in
                    HStack {
                        Text((path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).help(path)
                        Spacer();AppIconButton(title:L("取消忽略"),symbol:"xmark"){care.restore(path)}
                    }
                }
            }.subtlePanel(padding:18)
        }
    }
}
