import AppKit
import SwiftUI

/// Native drag sessions commit only on a valid drop; hovering or cancelling never edits settings.
struct MenuCompositionCanvas:View {
    @ObservedObject var model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:MetricHistoryStore
    @ObservedObject var tokens:TokenUsageStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.consoleLayout) private var layout
    @Binding private var source:MenuComponentSource
    @State private var targetedID:String?
    @State private var targetedEnd=false
    @State private var targetedRemoval=false
    let onEdit:(MenuBarComponent)->Void
    init(model:AppModel,source:Binding<MenuComponentSource>,onEdit:@escaping(MenuBarComponent)->Void) {
        _source=source
        self.model=model;self.readings=model.readings;self.history=model.metricHistory;self.tokens=model.tokens;self.onEdit=onEdit
    }
    private static let dragType="public.utf8-plain-text"
    private var components:[MenuBarComponent] {model.effectiveMenuComponents}
    private var templateStyles:[MenuTileStyle] {
        switch source.metric {
        case .network:return [.stacked]
        case .tokenQuota:return [.icon,.value,.ring]
        default:return [.icon,.value,.history]
        }
    }
    // In a split layout the editor is narrower than the compact window.
    private var compactItems:Bool {layout.supportsColumns && components.count>=6}
    private var dark:Bool {scheme == .dark}
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:10) {
                Text(L("状态栏组件")).font(AppTypography.section)
                Text(String(format:L("%d 项"),components.count)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                Spacer()
                MenuPresetGallery(model:model)
            }
            HStack(spacing:0) {
                ScrollView(.horizontal,showsIndicators:true) {
                    HStack(spacing:compactItems ? 4:6) {
                        ForEach(components) {component in activeComponent(component)}
                    }.padding(8)
                }
                Divider().frame(height:30).opacity(0.55)
                addMenu
            }.frame(height:66)
                .appBackground(Palette.inset,in:RoundedRectangle(cornerRadius:8))
                .help(L("拖动添加或排序，点按编辑。"))
            HStack(spacing:8) {
                MenuSensorPicker(model:model,source:$source)
                ForEach(templateStyles) {style in template(style)}
                Spacer(minLength:0)
                Image(systemName:AppSymbols.resolve("trash")).foregroundColor(targetedRemoval ? Color.red:Color.secondary)
                    .frame(width:32,height:32).contentShape(Rectangle())
                    .appBackground(targetedRemoval ? Color.red.opacity(0.10):.clear,in:RoundedRectangle(cornerRadius:6))
                    .accessibilityLabel(L("拖到这里移除"))
                    .onDrop(of:[Self.dragType],isTargeted:$targetedRemoval) {providers in receive(providers) {token in
                        guard let drag=MenuComponentDrag(token),case .existing(let id)=drag else{return false}
                        return model.removeMenuComponent(id:id)
                    }}
                    .help(L("拖到这里移除"))
            }
            Text(L("拖动添加或排序，点按编辑。")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
        }.subtlePanel(padding:18)
    }
    // Always reachable, even when the last item is offscreen. Dropping here appends.
    private var addMenu:some View {
        Menu {
            Text(source.title(in:model))
            ForEach(templateStyles) {style in
                Button(L(style.title)) {_ = model.insertMenuComponent(source:source,style:style)}
            }
        } label:{
            Image(systemName:AppSymbols.resolve("plus"))
        }.menuStyle(BorderlessButtonMenuStyle()).fixedSize()
            .disabled(components.count>=MenuBarComponent.limit)
            .accessibilityLabel(L("添加组件")+" · "+source.title(in:model))
            .help(L("添加组件")+" · "+source.title(in:model))
            .frame(width:48,height:44)
            .appBackground(targetedEnd ? Palette.selection.opacity(0.5):.clear,in:RoundedRectangle(cornerRadius:6))
            .contentShape(Rectangle()).accessibilityHint(L("拖到此处"))
            .onDrop(of:[Self.dragType],isTargeted:$targetedEnd) {providers in
                receive(providers){model.applyMenuDrop([$0],before:nil)}
            }
    }
    private func provider(_ token:String)->NSItemProvider {
        NSItemProvider(object:token as NSString)
    }
    private func receive(_ providers:[NSItemProvider],action:@escaping(String)->Bool)->Bool {
        guard providers.count==1,let provider=providers.first,provider.hasItemConformingToTypeIdentifier(Self.dragType) else{return false}
        provider.loadDataRepresentation(forTypeIdentifier:Self.dragType) {data,_ in
            guard let data,data.count<1024,let token=String(data:data,encoding:.utf8),MenuComponentDrag(token) != nil else{return}
            DispatchQueue.main.async {_ = action(token)}
        }
        return true
    }
    private func image(_ component:MenuBarComponent,darkAppearance:Bool?=nil)->NSImage {
        MenuBarAppearanceRenderer.image(tiles:[MenuBarAppearanceRenderer.tile(component:component,model:model)],ending:history.end,spacing:model.menuSpacing,graphWidth:model.menuGraphWidth,background:model.menuGraphBackground,appearance:NSAppearance(named:(darkAppearance ?? dark) ? .darkAqua:.aqua),warningsEnabled:model.menuCPUWarnings,typography:model.menuTypography,dividers:false,innerPadding:model.menuInnerPadding)
    }
    private func activeComponent(_ component:MenuBarComponent)->some View {
        Button {onEdit(component)} label:{
            Image(nsImage:image(component)).fixedSize()
                .frame(minWidth:28,minHeight:22).padding(.vertical,10).padding(.horizontal,compactItems ? 5:10)
                .modifier(MenuActionSurface(fallbackOpacity:0.045))
                .contentShape(Rectangle())
                .onDrag {provider(MenuComponentDrag.existing(component.id).token)}
        }.buttonStyle(.plain)
            .accessibilityLabel(component.title(in:model)+" · "+L(component.style.title)+" · "+L("编辑"))
            .help(component.title(in:model)+" · "+L("拖动排序，点按编辑；可重复添加同一指标。"))
            .contextMenu {
                Button(L("编辑")){onEdit(component)}
                if let index=components.firstIndex(where:{$0.id==component.id}) {
                    Button(L("向左移动")){if index>0 {_ = model.moveMenuComponent(id:component.id,before:components[index-1].id)}}.disabled(index==0)
                    Button(L("向右移动")){_ = model.moveMenuComponent(id:component.id,before:index+2<components.count ? components[index+2].id:nil)}.disabled(index==components.count-1)
                }
                Divider()
                Button(L("移除组件")){_ = model.removeMenuComponent(id:component.id)}.disabled(components.count<=1)
            }
            .appOverlay(alignment:.leading) {if targetedID==component.id {Rectangle().fill(Palette.violet).frame(width:2).allowsHitTesting(false)}}
            .onDrop(of:[Self.dragType],isTargeted:Binding(get:{targetedID==component.id},set:{value in
                if value {targetedID=component.id} else if targetedID==component.id {targetedID=nil}
            })) {providers in receive(providers){model.applyMenuDrop([$0],before:component.id)}}
    }
    private func template(_ style:MenuTileStyle)->some View {
        return Button {_ = model.insertMenuComponent(source:source,style:style)} label:{
            HStack(spacing:5) {
                if style == .stacked {
                    Image(nsImage:image(.template(source:source,style:style))).fixedSize()
                } else {
                    Image(systemName:AppSymbols.resolve(style == .icon ? source.symbol:style == .value ? "textformat.123":(style == .ring ? "chart.pie":"waveform.path")))
                    Text(L(style == .icon ? "图标":style == .value ? "数值":"趋势")).font(AppTypography.caption)
                }
            }.frame(height:22).padding(6)
                .modifier(MenuActionSurface(fallbackOpacity:0.035))
                .contentShape(Rectangle())
                .onDrag {provider(drag(style).token)}
        }.buttonStyle(.plain)
            .disabled(components.count>=MenuBarComponent.limit)
            .accessibilityLabel(source.title(in:model)+" · "+L(style.title)+" · "+L("添加组件"))
            .help(L("拖到上方，或点按添加"))
    }
    private func drag(_ style:MenuTileStyle)->MenuComponentDrag {
        switch source {case .metric(let metric):return .template(metric,style);case .sensor(let sensor):return .sensorTemplate(sensor,style)}
    }
}

private struct MenuActionSurface:ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let fallbackOpacity:Double
    func body(content:Content)->some View {
        content.appBackground(Palette.primaryText.opacity(fallbackOpacity),in:RoundedRectangle(cornerRadius:8,style:.continuous))
            .appOverlay {
                RoundedRectangle(cornerRadius:8,style:.continuous)
                    .stroke(Palette.sidebarEdge.opacity(contrast == .increased ? 1:0.35),lineWidth:contrast == .increased ? 1:0.5)
                    .allowsHitTesting(false)
            }
    }
}
