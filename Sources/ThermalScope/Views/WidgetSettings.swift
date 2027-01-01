import SwiftUI
import ThermalCore
import WidgetShared
import WidgetUI

private extension WidgetCardSize {
    var previewTitle:String {
        switch self {case .small:return L("小");case .medium:return L("中");case .large:return L("大")}
    }
}

extension WidgetLayout {
    /// Moving an existing reading preserves every other reading. A new reading
    /// replaces only an explicit target, never a neighbour in a full widget.
    @discardableResult mutating func place(_ kind:WidgetMetric,on target:WidgetMetric?,capacity:Int)->Bool {
        guard target != kind else{return false}
        if let target {
            guard let index=metrics.firstIndex(of:target) else{return false}
            if let old=metrics.firstIndex(of:kind) {
                metrics.remove(at:old)
                metrics.insert(kind,at:index)
            } else {metrics[index]=kind}
        } else if let old=metrics.firstIndex(of:kind) {
            guard old != metrics.count-1 else{return false}
            metrics.remove(at:old);metrics.append(kind)
        } else {
            guard metrics.count<capacity else{return false}
            metrics.append(kind)
        }
        return true
    }
}

/// Edits use the widget's own content and hit areas. Only a committed drop,
/// click or keyboard action publishes a layout.
struct WidgetLayoutEditor:View {
    let model:AppModel
    @ObservedObject private var publisher:WidgetPublisher
    @ObservedObject private var readings:LiveReadings
    @ObservedObject private var tokens:TokenUsageStore
    @Environment(\.consoleLayout) private var layout
    @State private var size:WidgetCardSize
    @State private var selected:WidgetMetric?
    @State private var previous:WidgetLayout?
    @ObservedObject private var transfer:DisplayTransfer
    @State private var adding=false

    init(model:AppModel,size:WidgetCardSize) {
        self.model=model;publisher=model.widgetPublisher;readings=model.readings;tokens=model.tokens
        _size=State(initialValue:size)
        transfer=model.navigation.displayTransfer
    }

    private var card:WidgetLayout {publisher.layouts[size]}
    private var metrics:[WidgetMetric] {card.metrics}
    private var full:Bool {metrics.count>=size.capacity}
    private var focused:WidgetMetric? {
        if let selected,metrics.contains(selected) {return selected}
        return full ? metrics.first:nil
    }
    private func sample(_ layouts:WidgetLayouts)->WidgetSnapshot? {
        readings.snapshot.map{WidgetPublisher.snapshot($0,mode:model.coolingStatus,
            language:AppLocalization.shared.resolvedLanguage,history:model.metricHistory,
            readings:readings,model:model,layouts:layouts)}
    }
    var body:some View {
        ConsoleColumns(threshold:ConsoleLayout.displayEditorThreshold) {
            VStack(spacing:15) {
                HStack {
                    AppSegmentedPicker(title:L("尺寸"),selection:size,
                        choices:WidgetCardSize.allCases.map{AppChoice($0,$0.previewTitle)},
                        expands:true,compact:true,onSelect:{next in
                            if size != next {size=next;selected=nil;previous=nil}
                        }).frame(width:218).accessibilityIdentifier("widgetEditorSize")
                    Spacer(minLength:0)
                    Button {adding.toggle()} label:{
                        Label(L("如何添加"),systemImage:"questionmark.circle")
                            .lineLimit(1).minimumScaleFactor(0.85)
                    }.buttonStyle(AppChoiceButtonStyle(expanded:adding))
                        .accessibilityIdentifier("widgetAddHelp")
                        .appPopover(isPresented:$adding,arrowEdge:.bottom) {
                            guide.padding(20).frame(width:400).preferredColorScheme(model.colorScheme)
                        }
                }
                ZStack {
                    RoundedRectangle(cornerRadius:18,style:.continuous).fill(Palette.inset)
                        .displayDrop(transfer,accepts:{_ in !full}){drop($0,on:nil)}
                    preview
                }.frame(height:size == .large ? 416:208)
                HStack {
                    if let focused,let index=metrics.firstIndex(of:focused) {
                        DisplayActions(name:L(focused.title),index:index,count:metrics.count,vertical:size != .medium,
                            move:{offset in place(focused,on:metrics[index+offset])},
                            remove:{remove(focused)})
                    }
                    if !full {
                        Button {selected=nil} label:{
                            if focused == nil {Label(L("添加指标"),systemImage:"plus")}
                            else {Image(systemName:"plus")}
                        }
                            .buttonStyle(AppChoiceButtonStyle(expanded:focused==nil))
                            .help(L("添加指标")).accessibilityLabel(L("添加指标"))
                            .displayDrop(transfer){drop($0,on:nil)}
                    }
                    Spacer(minLength:0)
                    if let previous {
                        AppIconButton(title:L("撤销"),symbol:"arrow.uturn.backward") {
                            save(previous);self.previous=nil;selected=nil
                        }
                    }
                    Text("\(projection?[size].metrics.count ?? metrics.count)/\(size.capacity)").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }.frame(minHeight:30)
                Divider().opacity(0.55)
                HStack(spacing:18) {
                    Toggle(L("显示趋势图"),isOn:option(\.showsTrends)).accessibilityIdentifier("widgetTrends")
                    Toggle(L("显示温控状态"),isOn:option(\.showsStatus)).accessibilityIdentifier("widgetStatus")
                    Spacer(minLength:0)
                }.font(AppTypography.body).accentColor(Palette.accent)
                if publisher.error != nil {
                    Label(L("暂时无法提供组件数据"),systemImage:"exclamationmark.circle").foregroundColor(Palette.warmReading)
                }
            }.subtlePanel(padding:18).frame(width:layout.splitDisplayEditor ? (layout.compactDisplayLibrary ? 412:438):nil)
                .accessibilityIdentifier("settingsWidgetPreview")
            library
        }
    }

    private var projection:WidgetLayouts? {
        guard let drag=transfer.drag,let landing=drag.landing,let kind=WidgetMetric(rawValue:drag.token) else{return nil}
        let target:WidgetMetric?
        switch landing {
        case .item(let id):
            guard let current=WidgetMetric(rawValue:id) else{return nil}
            target=current
        case .end:target=nil
        default:return nil
        }
        var next=card
        guard next.place(kind,on:target,capacity:size.capacity) else{return nil}
        var proposed=publisher.layouts
        proposed[size]=next
        return proposed
    }

    private func content(_ layouts:WidgetLayouts)->some View {
        let snapshot=sample(layouts)
        let now=model.isFanControlPreview ? (snapshot?.date ?? Date()):Date()
        return WidgetStatusContent(snapshot:snapshot,date:now,size:size,linksEnabled:false,layouts:layouts)
            .padding(16).frame(width:size == .small ? 170:364,height:size == .large ? 382:170)
            .modifier(NeutralPanelSurface(radius:24))
    }

    private var preview:some View {
        let projected=projection
        return content(publisher.layouts)
            .opacity(projected==nil ? 1:0)
            .overlayPreferenceValue(WidgetMetricBounds.self) {anchors in
                GeometryReader {geometry in
                    ForEach(metrics,id:\.self) {kind in
                        if let anchor=anchors[kind] {
                            let rect=geometry[anchor].insetBy(dx:-4,dy:size == .small ? -1:-3)
                            slot(kind).frame(width:rect.width,height:rect.height)
                                .position(x:rect.midX,y:rect.midY)
                        }
                    }
                }
            }
            .appOverlay {
                if let projected,let drag=transfer.drag,let kind=WidgetMetric(rawValue:drag.token) {
                    content(projected)
                        .overlayPreferenceValue(WidgetMetricBounds.self) {anchors in
                            GeometryReader {geometry in
                                if let anchor=anchors[kind] {
                                    let rect=geometry[anchor].insetBy(dx:-4,dy:size == .small ? -1:-3)
                                    RoundedRectangle(cornerRadius:8)
                                        .fill(Palette.accent.opacity(0.07))
                                        .appOverlay {RoundedRectangle(cornerRadius:8).strokeBorder(Palette.accent,lineWidth:1.6)}
                                        .frame(width:rect.width,height:rect.height)
                                        .position(x:rect.midX,y:rect.midY)
                                        .displayMotion(drag.landing)
                                }
                            }
                        }
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }.accessibilityIdentifier("widgetPreview."+size.rawValue)
    }

    private func slot(_ kind:WidgetMetric)->some View {
        Button {selected=kind} label:{
            RoundedRectangle(cornerRadius:8,style:.continuous)
                .strokeBorder(focused==kind && transfer.drag==nil ? Palette.accent.opacity(0.82):.clear,lineWidth:1.5)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .displayDrag(transfer,token:kind.rawValue,title:L(kind.title),symbol:kind.symbol,intent:.move) {selected=kind}
            .accessibilityLabel(L(kind.title)).accessibilityIdentifier("widgetSlot."+kind.rawValue)
            .accessibilityAddTraits(focused==kind ? .isSelected:[])
            .contextMenu {Button(L("移除")){remove(kind)}.disabled(metrics.count<=1)}
            .displayDrop(transfer,at:.item(kind.rawValue)){drop($0,on:kind)}
    }

    private var library:some View {
        VStack(alignment:.leading,spacing:layout.compactDisplayLibrary && layout.short ? 9:14) {
            HStack {
                ToolSection(title:"显示内容",symbol:DisplayDestination.widgets.symbol)
                Spacer()
                Button(L("恢复默认")){save(size.defaults);selected=nil}
                    .buttonStyle(AppChoiceButtonStyle()).disabled(card==size.defaults).accessibilityIdentifier("widgetReset")
            }
            Text(L("拖到指标上替换，拖动预览中的指标排序。"))
                .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
            LazyVGrid(columns:[GridItem(.adaptive(minimum:156),spacing:9)],spacing:layout.compactDisplayLibrary ? 5:9) {
                ForEach(WidgetMetric.allCases,id:\.self) {kind in
                    let active=metrics.contains(kind)
                    DisplayOption(title:L(kind.title),symbol:kind.symbol,transfer:transfer,token:kind.rawValue,active:active,
                                  detail:hint(kind),compact:layout.compactDisplayLibrary,replacing:focused != nil,dragIntent:.replace,add:{
                        if active {selected=kind}
                        else {place(kind,on:focused)}
                    }) {
                        AppGlyph(kind.symbol,tint:tint(kind),size:17)
                    }.accessibilityIdentifier("widgetMetric."+kind.rawValue)
                }
            }
            Text(L("同尺寸的小组件共用设置，刷新时间由 macOS 决定。"))
                .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
        }.subtlePanel(padding:layout.compactDisplayLibrary ? 14:18)
    }
    private func tint(_ kind:WidgetMetric)->Color {
        if kind == .batteryRuntime {return MonitorAppearance.energy}
        if kind == .tokens {return Palette.plum}
        if kind == .tokenQuota {return Palette.jade}
        return MetricKind(rawValue:kind.rawValue).map(MonitorAppearance.color) ?? Palette.graphite
    }
    private func hint(_ kind:WidgetMetric)->String {
        let missing:Bool
        switch kind {
        case .batteryRuntime:missing=readings.batteryRuntime==nil
        case .tokens:missing=tokens.recordedUsage()==nil
        case .tokenQuota:missing = !tokens.quotaGroups().contains{!$0.isBudget}
        default:missing=MetricKind(rawValue:kind.rawValue).flatMap{readings.value($0)}==nil
        }
        return L(kind.title)+(missing ? " · "+L("暂无读数"):"")
    }
    private func option(_ key:WritableKeyPath<WidgetLayout,Bool>)->Binding<Bool> {
        Binding(get:{card[keyPath:key]},set:{var next=card;next[keyPath:key]=$0;save(next)})
    }
    private func drop(_ token:String,on target:WidgetMetric?) {
        if let kind=WidgetMetric(rawValue:token) {place(kind,on:target)}
    }
    private func place(_ kind:WidgetMetric,on target:WidgetMetric?) {
        var next=card
        guard next.place(kind,on:target,capacity:size.capacity) else{return}
        save(next);selected=next.metrics.count==size.capacity ? kind:nil
    }
    private func remove(_ kind:WidgetMetric) {
        var next=card
        guard next.metrics.count>1 else{return}
        next.metrics.removeAll{$0==kind};save(next);selected=nil
    }
    private func save(_ next:WidgetLayout) {
        guard next != card else{return}
        previous=card
        var layouts=publisher.layouts
        layouts[size]=next
        publisher.save(layouts,model:model)
    }
    private var guide:some View {
        VStack(alignment:.leading,spacing:12) {
            if #available(macOS 14,*) {
                Label(L("桌面"),systemImage:"desktopcomputer").font(AppTypography.section)
                Text(L("在桌面空白处右键，选择“编辑小组件”，搜索“ShowMac”，选择尺寸后添加。"))
            }
            Label(L("通知中心"),systemImage:"bell").font(AppTypography.section)
            Text(L("在通知中心底部点击“编辑小组件”，搜索“ShowMac”并添加。"))
            Text(L("刷新由 macOS 调度，卡片显示采样时间。")).foregroundColor(Palette.secondaryText)
        }.font(AppTypography.body).fixedSize(horizontal:false,vertical:true)
    }
}
