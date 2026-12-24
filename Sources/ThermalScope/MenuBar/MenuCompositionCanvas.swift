import AppKit
import SwiftUI

/// A temporary menu arrangement. Reuse the same order on mouse-up, but give
/// newly inserted components a permanent identifier only when committing.
struct MenuPlacement {
    var items:[MenuBarComponent]
    var focus:String?
    init?(_ drag:DisplayProposal,items:[MenuBarComponent]) {
        guard let landing=drag.landing,let command=MenuComponentDrag(drag.token) else{return nil}
        self.items=items
        let index:Int
        switch landing {
        case .first:index=0
        case .item(let id):
            guard let i=items.firstIndex(where:{$0.id==id}) else{return nil}
            index=i
        case .end:index=items.count
        case .remove:
            guard case .existing(let id)=command,items.count>1,items.contains(where:{$0.id==id}) else{return nil}
            self.items.removeAll{$0.id==id}
            return
        }
        var item:MenuBarComponent
        let temporaryID="preview."+drag.token
        switch command {
        case .existing(let id):
            guard let i=items.firstIndex(where:{$0.id==id}) else{return nil}
            item=self.items.remove(at:i)
        case .template(let kind,let style):
            item = .template(metric:kind,style:style)
            item.id=temporaryID
        case .sensorTemplate(let sensor,let style):
            item = .template(source:.sensor(sensor),style:style)
            item.id=temporaryID
        }
        guard self.items.count<MenuBarComponent.limit else{return nil}
        focus=item.id
        self.items.insert(item,at:min(index,self.items.count))
    }
}

/// The preview and the real menu bar share the same measured bitmap. Transparent
/// hit areas split its gaps so that no extra padding is added between items.
struct MenuCompositionCanvas:View {
    @ObservedObject var model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    @ObservedObject var tokens:TokenUsageStore
    @Environment(\.colorScheme) private var scheme
    @Binding private var source:MenuComponentSource
    @ObservedObject private var transfer:DisplayTransfer
    @State private var hovered:String?
    let onEdit:(MenuBarComponent)->Void
    init(model:AppModel,source:Binding<MenuComponentSource>,onEdit:@escaping(MenuBarComponent)->Void) {
        _source=source
        transfer=model.navigation.displayTransfer
        self.model=model;readings=model.readings;history=model.metricHistory;tokens=model.tokens;self.onEdit=onEdit
    }
    private var components:[MenuBarComponent] {model.effectiveMenuComponents}
    private var full:Bool {components.count>=MenuBarComponent.limit}
    private var appearance:NSAppearance? {NSAppearance(named:scheme == .dark ? .darkAqua:.aqua)}
    private var templateStyles:[MenuTileStyle] {
        switch source.metric {
        case .network:return [.stacked]
        case .tokenQuota:return [.icon,.value,.ring]
        default:return [.icon,.value,.history]
        }
    }

    @Environment(\.consoleLayout) private var layout
    @State private var showsTemplates=false
    @State private var showsAppearance=false
    private var editorWidth:CGFloat {
        let available=min(layout.width,1080)
        return layout.splitDisplayEditor ? max(422,available*0.56):available
    }
    private static let gpuShortcuts:[(kind:MetricKind,sensor:MenuSensorReference)]=[
        (.gpuClock,.init(key:"CG0Q",kind:.frequency)),
        (.gpuMemory,.init(key:"CG0V",kind:.memory))
    ]

    var body:some View {
        let plan=transfer.drag.flatMap{MenuPlacement($0,items:components)}
        ConsoleColumns(threshold:ConsoleLayout.displayEditorThreshold) {
            VStack(spacing:layout.sectionGap) {
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        ToolSection(title:"状态栏预览",symbol:DisplayDestination.menu.symbol)
                        Text("\(plan?.items.count ?? components.count)/\(MenuBarComponent.limit)")
                            .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        Spacer()
                        MenuPresetGallery(model:model)
                    }
                    preview(plan)
                    componentGrid
                    instructions
                }.subtlePanel(padding:16)
                appearanceSettings
            }.frame(width:editorWidth)
            componentLibrary
        }
    }

    private var componentGrid:some View {
        let items=components
        return VStack(spacing:StatusCardLayout.spacing) {
            ForEach(Array(stride(from:0,to:items.count,by:2)),id:\.self) {index in
                HStack(spacing:StatusCardLayout.spacing) {
                    componentCard(items[index],index:index,wide:index+1==items.count)
                    if index+1<items.count {componentCard(items[index+1],index:index+1,wide:false)}
                }
            }
            if !full {
                Button {showsTemplates.toggle()} label:{
                    Label(L(showsTemplates ? "完成":"添加组件"),systemImage:showsTemplates ? "checkmark":"plus").font(AppTypography.body)
                        .frame(maxWidth:.infinity,minHeight:36)
                        .appOverlay {RoundedRectangle(cornerRadius:10)
                            .strokeBorder(transfer.drag?.landing == .end ? Palette.accent:Palette.secondaryText.opacity(0.5),
                                          style:StrokeStyle(lineWidth:1,dash:[5,4]))}
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).displayDrop(transfer){commit($0,at:.end)}
                    .accessibilityIdentifier("menuAddComponent")
                if showsTemplates {
                    HStack {
                        ToolSection(title:"显示样式",symbol:"slider.horizontal.3")
                        Spacer(minLength:4)
                        MenuSensorPicker(model:model,source:$source)
                    }
                    HStack(spacing:8) {ForEach(templateStyles) {style in template(style)}}
                }
            }
        }.padding(14).appBackground(Palette.inset,in:RoundedRectangle(cornerRadius:16,style:.continuous))
    }

    private func componentCard(_ item:MenuBarComponent,index:Int,wide:Bool)->some View {
        let source=item.sensor.map {sensor in
            Self.gpuShortcuts.first{$0.sensor==sensor}.map{StatusCardSource.metric($0.kind)} ?? .sensor(sensor)
        } ?? item.metric.historyKind.map(StatusCardSource.metric)
        return Group {
            if let source {
                StatusMetricCard(model:model,source:source,wide:wide,onOpen:nil)
            } else {
                // Combined network rates and agent totals have no single MetricKind.
                let tile=MenuBarAppearanceRenderer.tile(component:item,model:model)
                VStack(alignment:.leading,spacing:6) {
                    HStack(spacing:5) {
                        AppGlyph(item.metric.symbol,tint:item.metric.isToken ? Palette.plum:Palette.jade,size:16)
                        Text(item.title(in:model)).font(AppTypography.caption.weight(.medium)).foregroundColor(Palette.secondaryText)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    if let rates=tile.networkRates,!wide {
                        VStack(alignment:.leading,spacing:3) {
                            Text("↑ "+rates.upload)
                            Text("↓ "+rates.download)
                        }.font(AppTypography.number(16,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    } else {
                        Text(tile.value).font(AppTypography.number(item.metric.isNetwork ? 16:21,weight:.semibold))
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                }.padding(.horizontal,12).frame(minWidth:0,maxWidth:.infinity,alignment:.leading)
                    .frame(height:wide ? StatusCardLayout.wideHeight:StatusCardLayout.tileHeight)
                    .modifier(NeutralPanelSurface(radius:12))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
        .appOverlay {
            hit(item,index:index,card:true)
                .appOverlay {RoundedRectangle(cornerRadius:12).strokeBorder(transfer.drag?.landing == .item(item.id) ? Palette.accent:.clear,lineWidth:1.5).allowsHitTesting(false)}
        }
        .appOverlay(alignment:.topTrailing) {
            Button {model.removeMenuComponent(id:item.id)} label:{
                Image(systemName:"minus.circle.fill").font(.system(size:16)).foregroundColor(Palette.secondaryText)
                    .background(Palette.surface.clipShape(Circle()))
            }.buttonStyle(.plain).offset(x:4,y:-4).disabled(components.count<=1)
                .opacity(transfer.drag == nil ? 1:0)
                .accessibilityLabel(L("移除")+" · "+item.title(in:model))
        }
    }

    private var instructions:some View {
        HStack(spacing:6) {
            Text(L("拖动添加或排序，点按编辑。")).foregroundColor(Palette.secondaryText)
                .fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            Label(L("拖到这里移除"),systemImage:"trash")
                .foregroundColor(transfer.drag?.landing == .remove ? Palette.accent:Palette.secondaryText).padding(6)
                .appBackground(Palette.accent.opacity(transfer.drag?.landing == .remove ? 0.11:0),in:Capsule())
                .displayDrop(transfer,at:.remove,accepts:{token in
                    if case .existing=MenuComponentDrag(token) {return components.count>1}
                    return false
                }) {commit($0,at:.remove)}
        }.font(AppTypography.caption)
    }

    private var componentLibrary:some View {
        let options=model.menuHardwareSensorOptions.map(\.reference)
        return VStack(alignment:.leading,spacing:14) {
            ToolSection(title:"常用读数",symbol:"waveform.path.ecg")
            LazyVGrid(columns:[GridItem(.adaptive(minimum:154),spacing:9)],spacing:layout.compactDisplayLibrary ? 5:9) {
                ForEach(MenuMetric.allCases) {metric in
                    let kind=metric.historyKind
                    libraryOption(.metric(metric),title:metric.title,symbol:kind.map(MonitorAppearance.symbol) ?? metric.symbol,
                                  tint:kind.map(MonitorAppearance.color) ?? (metric.isToken ? Palette.plum:Palette.jade),
                                  identifier:metric.rawValue)
                }
                ForEach(Self.gpuShortcuts,id:\.kind) {shortcut in
                    if options.contains(shortcut.sensor) {
                        let kind=shortcut.kind
                        libraryOption(.sensor(shortcut.sensor),title:L(kind.title),symbol:MonitorAppearance.symbol(kind),
                                      tint:MonitorAppearance.color(kind),identifier:kind.rawValue)
                    }
                }
            }
        }.subtlePanel(padding:layout.compactDisplayLibrary ? 14:18)
    }

    private func libraryOption(_ option:MenuComponentSource,title:String,symbol:String,tint:Color,identifier:String)->some View {
        let item=components.last{$0.source==option}
        let style=option.metric.defaultTileStyle
        let token=item.map{MenuComponentDrag.existing($0.id).token} ?? sourceDrag(option,style)
        return DisplayOption(title:title,symbol:symbol,transfer:transfer,token:token,active:item != nil,
                             compact:layout.compactDisplayLibrary,removesActive:true,add:{
            if let item {model.removeMenuComponent(id:item.id)}
            else {model.insertMenuComponent(source:option,style:style)}
        }) {AppGlyph(symbol,tint:tint,size:17)}
            .disabled(item == nil ? full:components.count<=1)
            .accessibilityIdentifier("addMenu."+identifier)
    }

    private var appearanceSettings:some View {
        AppDisclosureGroup(isExpanded:$showsAppearance,inset:16) {
            VStack(spacing:14) {
                MenuFontControls(model:model)
                Divider().opacity(0.5)
                MenuAppearanceControls(model:model)
            }
        } label:{
            ToolSection(title:"字体与间距",symbol:"textformat")
        }.subtlePanel(padding:0).accessibilityIdentifier("settingsMenuAppearance")
    }

    private func commit(_ token:String,at landing:DisplayLanding) {
        guard let plan=MenuPlacement(DisplayProposal(token:token,landing:landing),items:components) else{return}
        if landing == .remove,case .existing(let id)=MenuComponentDrag(token) {
            model.removeMenuComponent(id:id)
        } else if let index=plan.items.firstIndex(where:{$0.id==plan.focus}) {
            let before=plan.items.dropFirst(index+1).first?.id
            model.applyMenuDrop([token],before:before)
        }
    }

    private func preview(_ plan:MenuPlacement?)->some View {
        // A proposed extra row must not move the drop targets under the pointer.
        strip(components).appOverlay {
            if transfer.drag != nil {
                GeometryReader {bounds in
                    strip(plan?.items ?? components,previewHeight:bounds.size.height,focus:plan?.focus)
                        .frame(height:bounds.size.height)
                }.allowsHitTesting(false).accessibilityHidden(true)
            }
        }.padding(.horizontal,10).padding(.vertical,8)
            .appBackground(Palette.inset,in:RoundedRectangle(cornerRadius:13,style:.continuous))
            .appOverlay {
                RoundedRectangle(cornerRadius:13).strokeBorder(Palette.accent.opacity(transfer.drag==nil ? 0:0.38),
                    style:StrokeStyle(lineWidth:1.2,dash:[5,4])).allowsHitTesting(false)
            }
            .accessibilityIdentifier("liveMenuPreview")
    }

    // Break only at measured component boundaries, preserving the native bitmap at 1:1.
    private func strip(_ items:[MenuBarComponent],previewHeight:CGFloat?=nil,focus:String?=nil)->some View {
        var regions=[CGRect]()
        let image=MenuBarAppearanceRenderer.currentImage(model:model,appearance:appearance,components:items){regions=$0}
        let limit=max(1,editorWidth-32-20-16)
        var rows=[Range<Int>]()
        var start=0
        for index in regions.indices where index>start && regions[index].maxX-regions[start].minX>limit {
            rows.append(start..<index)
            start=index
        }
        if start<regions.count {rows.append(start..<regions.count)}
        let interactive=previewHeight==nil
        let rowHeight=min(48,(previewHeight ?? .infinity)/CGFloat(max(1,rows.count)))
        return VStack(spacing:0) {
            ForEach(rows,id:\.lowerBound) {row in
                HStack(spacing:0) {
                    if interactive {stripGap(row.lowerBound==0 ? .first:.item(items[row.lowerBound].id))}
                    else {Spacer(minLength:8)}
                    ForEach(row,id:\.self) {index in
                        let item=items[index]
                        let area=regions[index]
                        let active=focus==item.id
                        Image(nsImage:image).fixedSize().offset(x:-area.minX)
                            .frame(width:area.width,height:min(rowHeight,38),alignment:.leading).clipped()
                            .opacity(interactive && transfer.drag != nil ? 0:1)
                            .appBackground {
                                RoundedRectangle(cornerRadius:9).fill(Palette.accent.opacity(active ? 0.11:0))
                                    .appOverlay {RoundedRectangle(cornerRadius:9).strokeBorder(active ? Palette.accent:.clear,lineWidth:1.5)}
                                    .padding(.horizontal,-4)
                            }
                            .appOverlay {
                                if interactive {hit(item,index:index).frame(width:area.width,height:48)}
                            }
                    }
                    if interactive {stripGap(row.upperBound==items.count ? .end:.item(items[row.upperBound].id))}
                    else {Spacer(minLength:8)}
                }.frame(height:rowHeight)
            }
        }
    }

    private func stripGap(_ landing:DisplayLanding)->some View {
        Color.clear.frame(minWidth:8,maxWidth:.infinity,minHeight:48)
            .displayDrop(transfer,at:landing){commit($0,at:landing)}
    }

    private func hit(_ component:MenuBarComponent,index:Int,card:Bool=false)->some View {
        Button {onEdit(component)} label:{
            RoundedRectangle(cornerRadius:8).fill(hovered==component.id ? Palette.accent.opacity(0.1):.clear)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .displayDrag(transfer,token:MenuComponentDrag.existing(component.id).token,title:component.title(in:model),symbol:component.source.symbol,intent:.move) {onEdit(component)}
            .onHover {if $0 {hovered=component.id} else if hovered==component.id {hovered=nil}}
            .accessibilityLabel(component.title(in:model)+" · "+L(component.style.title)+" · "+L("编辑"))
            .accessibilityIdentifier((card ? "menuCard.":"menuComponent.")+component.id)
            .help(component.title(in:model)+" · "+L("拖动排序，点按编辑；可重复添加同一指标。"))
            .contextMenu {
                Button(L("编辑")){onEdit(component)}
                Button(L("向左移动")){move(component.id,to:index-1)}.disabled(index==0)
                Button(L("向右移动")){move(component.id,to:index+1)}.disabled(index==components.count-1)
                Divider()
                Button(L("移除组件")){model.removeMenuComponent(id:component.id)}.disabled(components.count<=1)
            }
            .displayDrop(transfer,at:.item(component.id)){commit($0,at:.item(component.id))}
    }

    private func move(_ id:String,to index:Int) {
        var others=components
        others.removeAll{$0.id==id}
        guard (0...others.count).contains(index) else{return}
        model.moveMenuComponent(id:id,before:index<others.count ? others[index].id:nil)
    }

    private func template(_ style:MenuTileStyle)->some View {
        let item=MenuBarComponent.template(source:source,style:style)
        let tile=MenuBarAppearanceRenderer.tile(component:item,model:model)
        let image=MenuBarAppearanceRenderer.image(tiles:[tile],ending:history.end,spacing:model.menuSpacing,
            graphWidth:model.menuGraphWidth,background:model.menuGraphBackground,appearance:appearance,
            warningsEnabled:model.menuCPUWarnings,typography:model.menuTypography)
        let token=sourceDrag(source,style)
        let add:()->Void={
            model.applyMenuDrop([token],before:nil)
            showsTemplates=false
        }
        return Button(action:add) {
            VStack(spacing:6) {
                Image(nsImage:image).resizable().scaledToFit().frame(maxWidth:image.size.width,maxHeight:22).frame(height:24)
                Text(L(style.title)).font(AppTypography.caption).lineLimit(1).minimumScaleFactor(0.8)
            }.padding(8).frame(minWidth:0,maxWidth:.infinity)
                .appBackground(Palette.inset,in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(full)
            .displayDrag(transfer,token:token,title:source.title(in:model),symbol:source.symbol,click:add)
            .accessibilityLabel(source.title(in:model)+" · "+L(style.title)+" · "+L("添加组件"))
            .help(L(style.title)+" · "+L("拖到上方，或点按添加"))
    }
    private func sourceDrag(_ source:MenuComponentSource,_ style:MenuTileStyle)->String {
        switch source {
        case .metric(let metric):return MenuComponentDrag.template(metric,style).token
        case .sensor(let sensor):return MenuComponentDrag.sensorTemplate(sensor,style).token
        }
    }
}
