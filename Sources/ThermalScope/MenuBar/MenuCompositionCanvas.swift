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
    @State private var priorIDs=[String]()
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

    var body:some View {
        let plan=transfer.drag.flatMap{MenuPlacement($0,items:components)}
        VStack(alignment:.leading,spacing:16) {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Text(L("状态栏预览")).font(AppTypography.section)
                    Text("\(plan?.items.count ?? components.count)/\(MenuBarComponent.limit)").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    Spacer()
                    MenuPresetGallery(model:model)
                }
                preview(plan)
                HStack {
                    Text(L("拖动添加或排序，点按编辑。")).foregroundColor(Palette.secondaryText)
                    Spacer()
                    Label(L("拖到这里移除"),systemImage:"trash")
                        .foregroundColor(transfer.drag?.landing == .remove ? Palette.accent:Palette.secondaryText).padding(6)
                        .appBackground(Palette.accent.opacity(transfer.drag?.landing == .remove ? 0.11:0),in:Capsule())
                        .displayDrop(transfer,at:.remove,accepts:{token in
                            if case .existing=MenuComponentDrag(token) {return components.count>1}
                            return false
                        }) {commit($0,at:.remove)}
                }.font(AppTypography.caption)
            }.subtlePanel(padding:18)
            VStack(alignment:.leading,spacing:16) {
                Text(L("添加组件")).font(AppTypography.section)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:180),spacing:10)],spacing:10) {
                    ForEach(MenuMetric.allCases) {metric in
                        let style=metric.defaultTileStyle
                        DisplayOption(title:metric.title,symbol:metric.symbol,transfer:transfer,token:MenuComponentDrag.template(metric,style).token,
                                      add:{model.insertMenuComponent(metric:metric,style:style)}) {
                            AppGlyph(metric.symbol,tint:metric.historyKind.map(MonitorAppearance.color) ?? Palette.graphite,size:19)
                        }.disabled(full).accessibilityIdentifier("addMenu."+metric.rawValue)
                    }
                }
                Divider().opacity(0.55)
                HStack(spacing:10) {
                    Text(L("显示样式")).font(AppTypography.body).foregroundColor(Palette.secondaryText)
                    MenuSensorPicker(model:model,source:$source)
                    ForEach(templateStyles) {style in template(style)}
                }
            }.subtlePanel(padding:18)
        }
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
        var regions=[CGRect]()
        let image=MenuBarAppearanceRenderer.currentImage(model:model,appearance:appearance){regions=$0}
        let items=components
        return ScrollViewReader {proxy in
            GeometryReader {geometry in
                let gap=max(12,(geometry.size.width-image.size.width)/2)
                ScrollView(.horizontal,showsIndicators:true) {
                    HStack(spacing:0) {
                        Color.clear.frame(width:gap,height:56)
                            .displayDrop(transfer,at:.first){commit($0,at:.first)}
                        Image(nsImage:image).fixedSize().frame(height:48)
                            .opacity(transfer.drag==nil ? 1:0)
                            .appOverlay {
                                HStack(spacing:0) {
                                    ForEach(Array(items.enumerated()),id:\.element.id) {index,item in
                                        hit(item,index:index).frame(width:regions[index].width,height:48).id(item.id)
                                    }
                                }
                            }
                        Color.clear.frame(width:gap,height:56)
                            .displayDrop(transfer){commit($0,at:.end)}
                    }.frame(height:64)
                    .appOverlay {
                        if transfer.drag != nil {
                            movingStrip(plan?.items ?? items,focus:plan?.focus)
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                }
            }.onAppear {priorIDs=items.map(\.id)}
            .onChange(of:items.map(\.id)) {ids in
                if let added=ids.first(where:{!priorIDs.contains($0)}) {proxy.scrollTo(added,anchor:.center)}
                priorIDs=ids
            }
        }.padding(.horizontal,10).frame(height:64)
            .appBackground(Palette.inset,in:RoundedRectangle(cornerRadius:13,style:.continuous))
            .appOverlay {
                RoundedRectangle(cornerRadius:13).strokeBorder(Palette.accent.opacity(transfer.drag==nil ? 0:0.38),
                    style:StrokeStyle(lineWidth:1.2,dash:[5,4])).allowsHitTesting(false)
            }
            .accessibilityIdentifier("liveMenuPreview")
    }

    // Clip one rendered strip into measured pieces, keeping the spacing,
    // typography and all dividers identical to the final status item.
    private func movingStrip(_ items:[MenuBarComponent],focus:String?)->some View {
        var regions=[CGRect]()
        let strip=MenuBarAppearanceRenderer.currentImage(model:model,appearance:appearance,components:items){regions=$0}
        return HStack(spacing:0) {
            ForEach(Array(items.enumerated()),id:\.element.id) {index,item in
                let area=regions[index]
                let active=focus==item.id
                Image(nsImage:strip).fixedSize().offset(x:-area.minX)
                    .frame(width:area.width,height:38,alignment:.leading).clipped()
                    .transaction {$0.animation=nil}
                    .appBackground {
                        RoundedRectangle(cornerRadius:9).fill(Palette.accent.opacity(active ? 0.11:0))
                            .appOverlay {RoundedRectangle(cornerRadius:9).strokeBorder(active ? Palette.accent:.clear,lineWidth:1.5)}
                            .padding(.leading,index==0 ? -7:0)
                            .padding(.trailing,index==items.count-1 ? -7:0)
                    }
                    .offset(y:active ? -3:0)
            }
        }.fixedSize().displayMotion(transfer.drag)
    }

    private func hit(_ component:MenuBarComponent,index:Int)->some View {
        Button {onEdit(component)} label:{
            RoundedRectangle(cornerRadius:8).fill(hovered==component.id ? Palette.accent.opacity(0.1):.clear)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .displayDrag(transfer,token:MenuComponentDrag.existing(component.id).token,title:component.title(in:model),symbol:component.source.symbol,intent:.move) {onEdit(component)}
            .onHover {if $0 {hovered=component.id} else if hovered==component.id {hovered=nil}}
            .accessibilityLabel(component.title(in:model)+" · "+L(component.style.title)+" · "+L("编辑"))
            .accessibilityIdentifier("menuComponent."+component.id)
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
        let token=sourceDrag(style)
        return Button {model.applyMenuDrop([token],before:nil)} label:{
            Image(nsImage:image).fixedSize().frame(minWidth:28,minHeight:24).padding(6)
                .appBackground(Palette.inset,in:RoundedRectangle(cornerRadius:9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(full)
            .displayDrag(transfer,token:token,title:source.title(in:model),symbol:source.symbol) {model.applyMenuDrop([token],before:nil)}
            .accessibilityLabel(source.title(in:model)+" · "+L(style.title)+" · "+L("添加组件"))
            .help(L(style.title)+" · "+L("拖到上方，或点按添加"))
    }
    private func sourceDrag(_ style:MenuTileStyle)->String {
        switch source {
        case .metric(let metric):return MenuComponentDrag.template(metric,style).token
        case .sensor(let sensor):return MenuComponentDrag.sensorTemplate(sensor,style).token
        }
    }
}
