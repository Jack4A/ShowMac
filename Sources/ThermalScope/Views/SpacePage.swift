import SwiftUI
import ThermalCore

private func storageFileCount(_ count:Int)->String {
    count == 1 ? L("1 个文件"):String(format:L("%d 个文件"),count)
}

struct SpacePage:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var store:SpaceStore
    @State private var highlighted:String?
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            if let message=store.message {
                Text(message).font(AppTypography.body).foregroundColor(Palette.secondaryText)
            }
            if store.working {
                let similar=store.filter == .similar
                let total=NumberFormatter.localizedString(from:NSNumber(value:store.progress),number:.decimal)
                ScanStage(title:L(store.comparing ? "正在检查文件":"正在扫描"),
                          symbol:store.comparing ? (similar ? "photo.on.rectangle":"doc.on.doc"):"folder",
                          detail:store.comparing ? L(similar ? "查找相似图片":"查找重复文件"):
                              (store.progress>0 ? String(format:L("已扫描 %@ 个文件"),total):store.scanTitle),
                          count:store.progress,cancel:store.cancel,subject:store.comparing ? nil:.storage)
            } else if store.moving {
                HStack(spacing:16) {
                    ProgressView().appControlSize(.regular)
                    Text(L("正在移入废纸篓")).font(AppTypography.section)
                    Spacer()
                }.frame(minHeight:60).padding(20).modifier(NeutralPanelSurface())
            } else if let report=store.report {
                ConsoleColumns {
                    SpaceOverview(store:store,report:report,highlighted:$highlighted)
                        .frame(width:layout.supportsColumns ? (layout.width-layout.gap)*0.39:nil)
                    SpaceResults(store:store,report:report,highlighted:$highlighted)
                        .id(report.root).onDisappear{highlighted=nil}
                }
            } else {
                SpaceWelcome(store:store)
            }
        }
    }
}

private struct SpaceOverview:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var store:SpaceStore
    let report:StorageSurvey
    @Binding var highlighted:String?
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            pathBar
            if report.bytes>0 {
                let map=SpaceMap(store:store,report:report,highlighted:$highlighted)
                if layout.supportsColumns {
                    summary
                    map.frame(height:256+layout.extra*0.44)
                } else {
                    HStack(spacing:22) {
                        summary.frame(width:164,alignment:.leading)
                        map.frame(height:174+layout.extra*0.16)
                    }
                }
            } else {
                HStack {
                    Text(spaceSize(0)).font(AppTypography.number(24,weight:.semibold))
                    Spacer()
                    Text(storageFileCount(report.count)).foregroundColor(Palette.secondaryText)
                }
            }
        }.padding(.horizontal,18).padding(.vertical,16)
            .modifier(NeutralPanelSurface())
    }
    private var pathBar:some View {
        HStack(spacing:9) {
            if store.canGoBack {
                AppIconButton(title:L("上一级"),symbol:"chevron.left",action:store.back)
                    .keyboardShortcut("[",modifiers:.command)
            }
            AppGlyph("folder.fill",size:21)
            if let parent=store.history.last {
                Menu {
                    ForEach(store.history.reversed(),id:\.self) {path in
                        Button((path as NSString).abbreviatingWithTildeInPath){store.goBack(to:path)}
                    }
                } label:{
                    Text((parent as NSString).lastPathComponent).font(AppTypography.body).lineLimit(1)
                        .truncationMode(.middle).foregroundColor(Palette.secondaryText)
                }.menuStyle(BorderlessButtonMenuStyle()).frame(maxWidth:116,alignment:.leading)
                OverviewChevron()
            }
            let title=store.canGoBack ? (report.root as NSString).lastPathComponent:(report.root as NSString).abbreviatingWithTildeInPath
            Text(verbatim:title).font(AppTypography.section).lineLimit(1).truncationMode(.middle).help(report.root)
            Spacer(minLength:0)
            SpaceActionIcon(symbol:"magnifyingglass",title:L("在访达中显示")){store.reveal(report.rootEntry)}
            if report.rootEntry.selectable && store.filter == .folders {
                Menu {
                    Button(L("将此文件夹移入废纸篓…")){store.requestTrash(report.rootEntry)}
                } label:{Image(systemName:"ellipsis.circle").frame(width:22,height:26)}
                    .menuStyle(BorderlessButtonMenuStyle()).fixedSize()
                    .help(L("更多选项")).accessibilityLabel(L("更多选项"))
            }
        }
    }
    private var summary:some View {
        let size=spaceSize(report.bytes).split(separator:" ",maxSplits:1)
        return VStack(alignment:.leading,spacing:7) {
            StatisticHeadline(title:L("已扫描占用"),value:size.first.map(String.init) ?? "0",unit:size.count>1 ? String(size[1]):"")
            Text(storageFileCount(report.count)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            Divider().opacity(0.7).padding(.vertical,3)
            ForEach(Array(report.items.prefix(3).enumerated()),id:\.offset) {index,item in
                let tint=SpaceMap.colors[index]
                HStack(spacing:6) {
                    Circle().fill(tint).frame(width:7,height:7)
                    Text(item.name).font(AppTypography.caption).truncationMode(.middle).foregroundColor(Palette.secondaryText)
                    Spacer(minLength:1)
                    Text(spaceSize(item.bytes)).font(AppTypography.number(12)).layoutPriority(1)
                }.lineLimit(1).contentShape(Rectangle()).help(item.name)
                    .onHover {inside in
                        if inside {highlighted=item.path} else if highlighted==item.path {highlighted=nil}
                    }
            }
        }
    }
}

private struct SpaceResults:View {
    @ObservedObject var store:SpaceStore
    let report:StorageSurvey
    @Binding var highlighted:String?
    @State private var query=""
    @State private var byName=false
    @State private var shown=StorageScanner.limit
    private var matching:[StorageEntry] {
        let rows=store.rows
        let result=query.isEmpty ? rows:rows.filter{$0.name.localizedStandardContains(query)}
        if byName && !comparison {return result.sorted{$0.name.localizedStandardCompare($1.name) == .orderedAscending}}
        return result
    }
    private var comparison:Bool {store.filter == .duplicates || store.filter == .similar}
    private var detailTitle:String {
        switch store.filter {
        case .folders:return "文件与文件夹"
        case .older:return "超过 180 天未修改"
        case .large:return "大文件"
        case .duplicates:return "内容相同的文件"
        case .similar:return "相似图片，请逐一核对"
        case .tools:return "开发工具与 AI 数据"
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            AppSegmentedPicker(title:L("文件分类"),selection:store.filter,
                choices:SpaceFilter.allCases.map{AppChoice($0,L($0.rawValue))},expands:true,compact:true,onSelect:{store.filter=$0})
            if comparison && store.copies==nil {
                comparisonPrompt
            } else {
                let items=matching
                HStack(spacing:8) {
                    Text(L(detailTitle)).font(AppTypography.section).lineLimit(1).minimumScaleFactor(0.8)
                    Text(toolItemCount(items.count)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    Spacer(minLength:4)
                    if !store.rows.isEmpty {
                        NativeSearchField(title:L("搜索名称"),text:$query).frame(width:170,height:24)
                        if !comparison {
                            Button {byName.toggle()} label:{
                                HStack(spacing:5) {
                                    Image(systemName:"arrow.up.arrow.down")
                                    Text(L(byName ? "名称":"大小"))
                                }
                            }.buttonStyle(AppChoiceButtonStyle()).help(L("切换排序"))
                        }
                    }
                }.frame(minHeight:30)
                if store.filter != .folders && store.rows.count==StorageScanner.limit {
                    Text(L("仅显示占用最大的 200 项")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                if store.filter == .tools && !store.rows.isEmpty {
                    Text(L("项目、应用包和开发数据仅供查看。")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                if items.isEmpty {
                    Text(L("没有符合条件的文件")).font(AppTypography.body).foregroundColor(Palette.secondaryText)
                        .frame(maxWidth:.infinity,minHeight:75)
                } else {
                    LazyVStack(spacing:0) {
                        ForEach(items.prefix(shown)) {entry in
                            if entry.id != items.first?.id {Divider().opacity(0.52).padding(.leading,66)}
                            SpaceRow(store:store,entry:entry,report:report,highlighted:$highlighted)
                        }
                        if items.count>shown {
                            Button(L("显示更多")){shown+=StorageScanner.limit}.buttonStyle(AppChoiceButtonStyle()).padding(.top,10)
                        }
                    }
                }
            }
        }.subtlePanel(padding:16)
            .onChange(of:store.filter){_ in query="";shown=StorageScanner.limit;byName=false;highlighted=nil}
            .onChange(of:query){_ in shown=StorageScanner.limit}
    }
    private var comparisonPrompt:some View {
        let similar=store.filter == .similar
        return HStack(spacing:13) {
            AppGlyph(similar ? "photo.on.rectangle":"doc.on.doc",size:42)
            Text(L(similar ? "比较前 200 个大文件中的可选图片。相似图片可能不同，请先在访达中核对。":"比对前 200 个大文件中可清理的文件内容，每组保留一份。"))
                .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
            Spacer()
            Button(L(similar ? "查找相似图片":"检查重复文件"),action:store.compare)
                .buttonStyle(PrimaryToolStyle()).fixedSize()
        }.padding(.vertical,15)
    }
}

private struct SpaceRow:View {
    @ObservedObject var store:SpaceStore
    let entry:StorageEntry
    let report:StorageSurvey
    @Binding var highlighted:String?
    private var selected:Bool {store.selection.contains(entry.path)}
    private var keep:Bool {store.original(for:entry)?.path==entry.path}
    private var color:Color {
        if let i=report.items.prefix(6).firstIndex(where:{$0.path==entry.path}) {return SpaceMap.colors[i]}
        return entry.directory ? Palette.violet:Palette.secondaryText
    }
    var body:some View {
        let fraction=Double(entry.bytes)/Double(max(1,report.bytes))
        let active=highlighted==entry.path
        let allowed=store.canTrash(entry)
        HStack(spacing:10) {
            if allowed {
                Toggle(entry.name,isOn:Binding(get:{selected},set:{ flag in
                    if flag {store.selection.insert(entry.path)} else {store.selection.remove(entry.path)}
                })).labelsHidden().toggleStyle(.checkbox).frame(width:18).accessibilityLabel(entry.name)
            } else {
                Image(systemName:keep ? "checkmark.shield":"lock").font(.system(size:11,weight:.medium))
                    .frame(width:18).foregroundColor(keep ? Palette.violet:Palette.secondaryText)
                    .help(keep ? L("保留"):entry.readOnlyHint).accessibilityLabel(keep ? L("保留"):entry.readOnlyHint)
            }
            Button {store.open(entry)} label:{
                HStack(spacing:10) {
                    AppGlyph(entry.spaceSymbol,size:32)
                    VStack(alignment:.leading,spacing:3) {
                        HStack(spacing:6) {
                            Text(entry.name).font(.system(size:13,weight:.medium))
                            if entry.browsable {OverviewChevron()}
                        }
                        if store.filter != .folders {
                            Text(((entry.path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                                .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        } else if let count=entry.fileCount {
                            Text(storageFileCount(count)).font(.system(size:11)).foregroundColor(Palette.secondaryText)
                        }
                    }.lineLimit(1).truncationMode(.middle)
                }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(entry.path)
            if keep {Text(L("保留")).font(AppTypography.caption).foregroundColor(Palette.violet)}
            if store.filter == .folders {
                LevelTrack(fraction:fraction,color:color,height:5).frame(width:90)
                Text(String(format:"%.1f%%",fraction*100)).font(AppTypography.number(11))
                    .foregroundColor(Palette.secondaryText).frame(width:49,alignment:.trailing)
            }
            Text(spaceSize(entry.bytes)).font(AppTypography.number(13,weight:.medium))
                .frame(width:92,alignment:.trailing).lineLimit(1).minimumScaleFactor(0.85)
            HStack(spacing:4) {
                SpaceActionIcon(symbol:"magnifyingglass",title:L("在访达中显示")){store.reveal(entry)}
                if allowed {
                    SpaceActionIcon(symbol:"trash",title:L("移入废纸篓…")+" · "+entry.name,danger:true){store.requestTrash(entry)}
                } else {Color.clear.frame(width:28,height:1)}
            }
        }.padding(.vertical,9).contentShape(Rectangle())
            .appBackground {
                if active || selected {
                    RoundedRectangle(cornerRadius:10).fill((selected ? Palette.violet:color).opacity(selected ? 0.10:0.06)).padding(.horizontal,-7)
                }
            }.onHover{inside in
                if inside {highlighted=entry.path} else if active {highlighted=nil}
            }.contextMenu {SpaceMenu(store:store,entry:entry)}
    }
}
