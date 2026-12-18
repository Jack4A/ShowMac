import SwiftUI
import ThermalCore
import WidgetShared
import WidgetUI

private extension WidgetCardSize {
    var previewTitle:String {
        switch self {case .small:return L("小");case .medium:return L("中");case .large:return L("大")}
    }
}

/// Uses the extension's own content and point sizes without publishing a snapshot.
struct WidgetSettings:View {
    @ObservedObject private var model:AppModel
    @ObservedObject private var publisher:WidgetPublisher
    @ObservedObject private var readings:LiveReadings
    @ObservedObject private var tokens:TokenUsageStore
    @State private var size:WidgetCardSize = .medium
    @State private var adding=false
    @State private var editing:WidgetCardSize?
    let width:CGFloat
    let showsGuide:Bool

    init(model:AppModel,width:CGFloat,showsGuide:Bool) {
        self.model=model;publisher=model.widgetPublisher;readings=model.readings;tokens=model.tokens
        self.width=width;self.showsGuide=showsGuide
    }
    private var snapshot:WidgetSnapshot? {
        readings.snapshot.map{WidgetPublisher.snapshot($0,mode:model.coolingStatus,
            language:AppLocalization.shared.resolvedLanguage,history:model.metricHistory,readings:readings,model:model,layouts:publisher.layouts)}
    }
    private var sizes:[AppChoice<WidgetCardSize>] {
        WidgetCardSize.allCases.map{AppChoice($0,$0.previewTitle)}
    }
    private var title:some View {
        if #available(macOS 14,*) {
            return Label(L("桌面小组件"),systemImage:"square.grid.2x2").font(AppTypography.section)
        }
        return Label(L("通知中心"),systemImage:"square.grid.2x2").font(AppTypography.section)
    }
    private var sizePicker:some View {
        AppSegmentedPicker(title:L("尺寸"),selection:size,choices:sizes,expands:true,onSelect:{size=$0})
            .frame(width:192).accessibilityIdentifier("widgetSize")
    }

    private var customize:some View {
        Button {editing=size} label:{
            Label(L("自定义"),systemImage:"slider.horizontal.3")
        }.buttonStyle(AppChoiceButtonStyle()).accessibilityIdentifier("editWidget")
    }

    var body:some View {
        let sample=snapshot
        VStack(alignment:.leading,spacing:18) {
            if showsGuide {
                // Preserve the native widget proportions and keep the captions at reading size.
                let scale=min(1,(width-40-20)/(364*2))
                let gallery=scale>=0.70
                HStack {
                    title
                    Spacer()
                    customize
                }
                if gallery {
                    HStack(spacing:20) {
                        VStack(spacing:16) {
                            preview(.small,sample:sample,scale:scale)
                            preview(.medium,sample:sample,scale:scale)
                        }
                        preview(.large,sample:sample,scale:scale)
                    }.frame(maxWidth:.infinity)
                } else {
                    sizePicker.frame(maxWidth:.infinity)
                    preview(size,sample:sample).frame(maxWidth:.infinity).padding(.vertical,6)
                }
                Divider().opacity(0.5)
                guide
            } else {
                HStack(alignment:.top,spacing:20) {
                    VStack(alignment:.leading,spacing:16) {
                        topLine
                        sizePicker
                        customize
                    }.frame(width:192,height:170,alignment:.leading)
                    preview(size,sample:sample).frame(maxWidth:.infinity)
                }
            }
            if publisher.error != nil {
                Label(L("暂时无法提供组件数据"),systemImage:AppSymbols.resolve("exclamationmark.circle"))
                    .font(AppTypography.body).foregroundColor(Palette.warmReading)
            }
        }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
            .accessibilityIdentifier("settingsWidgetPreview")
            .sheet(item:$editing) {card in
                WidgetLayoutEditor(model:model,size:card) {saved in
                    if let saved {size=saved}
                    editing=nil
                }.preferredColorScheme(model.colorScheme)
            }
    }

    private var topLine:some View {
        HStack {
            title
            Spacer(minLength:2)
            AppIconButton(title:L("如何添加"),symbol:"questionmark.circle") {adding.toggle()}
                .accessibilityIdentifier("widgetAddHelp")
                .popover(isPresented:$adding,arrowEdge:.bottom) {
                    guide.padding(20).frame(width:420).preferredColorScheme(model.colorScheme)
                }
        }
    }

    private var guide:some View {
        VStack(alignment:.leading,spacing:16) {
            if #available(macOS 14,*) {
                location("桌面",symbol:"desktopcomputer",text:"在桌面空白处右键，选择“编辑小组件”，搜索“ShowMac”，选择尺寸后添加。")
            }
            location("通知中心",symbol:"bell",text:"在通知中心底部点击“编辑小组件”，搜索“ShowMac”并添加。")
            Label(L("刷新由 macOS 调度，卡片显示采样时间。"),systemImage:"clock")
                .foregroundColor(Palette.secondaryText).font(AppTypography.caption)
                .fixedSize(horizontal:false,vertical:true)
        }
    }

    private func preview(_ card:WidgetCardSize,sample:WidgetSnapshot?,scale:CGFloat?=nil)->some View {
        let factor=scale ?? 1
        return Button {editing=card} label:{
            VStack(spacing:7) {
                WidgetCardPreview(size:card,sample:sample,layouts:publisher.layouts,fixedTime:model.isFanControlPreview)
                    .scaleEffect(factor)
                    .frame(width:(card == .small ? 170:364)*factor,height:(card == .large ? 382:170)*factor)
                if scale != nil {
                    Text(card.previewTitle)
                        .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(L("自定义小组件")+" · "+card.previewTitle)
            .accessibilityLabel(L("自定义小组件")+" · "+card.previewTitle)
            .accessibilityIdentifier("editWidget."+card.rawValue)
    }

    private func location(_ title:String,symbol:String,text:String)->some View {
        VStack(alignment:.leading,spacing:6) {
            Label(L(title),systemImage:symbol).font(AppTypography.body.weight(.semibold))
            Text(L(text)).font(AppTypography.body).lineSpacing(3)
                .foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct WidgetCardPreview:View {
    let size:WidgetCardSize
    let sample:WidgetSnapshot?
    let layouts:WidgetLayouts
    let fixedTime:Bool

    var body:some View {
        let now=fixedTime ? (sample?.date ?? Date()):Date()
        return WidgetStatusContent(snapshot:sample,date:now,size:size,linksEnabled:false,layouts:layouts)
            .padding(16).frame(width:size == .small ? 170:364,height:size == .large ? 382:170)
            .modifier(NeutralPanelSurface(radius:24))
            .shadow(color:Color.black.opacity(0.08),radius:8,y:4)
            .accessibilityIdentifier("widgetPreview."+size.rawValue)
    }
}

struct WidgetLayoutEditor:View {
    let model:AppModel
    @ObservedObject private var readings:LiveReadings
    @ObservedObject private var tokens:TokenUsageStore
    @State private var size:WidgetCardSize
    @State private var draft:WidgetLayouts
    let onClose:(WidgetCardSize?)->Void

    init(model:AppModel,size:WidgetCardSize,onClose:@escaping(WidgetCardSize?)->Void) {
        self.model=model;readings=model.readings;tokens=model.tokens
        _size=State(initialValue:size)
        _draft=State(initialValue:model.widgetPublisher.layouts)
        self.onClose=onClose
    }

    static func previewHeight(_ size:WidgetCardSize)->CGFloat {size == .large ? 382:260}
    private var metrics:[WidgetMetric] {draft[size].metrics}
    private var sample:WidgetSnapshot? {
        readings.snapshot.map{WidgetPublisher.snapshot($0,mode:model.coolingStatus,
            language:AppLocalization.shared.resolvedLanguage,history:model.metricHistory,readings:readings,model:model,layouts:draft)}
    }
    var body:some View {
        VStack(spacing:18) {
            HStack {
                Text(L("自定义小组件")).font(.system(size:19,weight:.semibold))
                Spacer()
                AppSegmentedPicker(title:L("尺寸"),selection:size,
                    choices:WidgetCardSize.allCases.map{AppChoice($0,$0.previewTitle)},
                    expands:true,onSelect:{size=$0})
                    .frame(width:204).accessibilityIdentifier("widgetEditorSize")
            }
            HStack(spacing:24) {
                WidgetCardPreview(size:size,sample:sample,layouts:draft,fixedTime:model.isFanControlPreview)
                    .frame(width:364,height:Self.previewHeight(size))
                VStack(alignment:.leading,spacing:12) {
                    HStack {
                        Text(L("显示内容")).font(AppTypography.section)
                        Text("\(metrics.count)/\(size.capacity)").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                        Spacer()
                        Button(L("恢复默认")) {draft[size]=size.defaults}
                            .buttonStyle(.borderless).disabled(draft[size]==size.defaults)
                            .accessibilityIdentifier("widgetReset")
                    }
                    ForEach(metrics,id:\.self) {kind in
                        metricRow(kind)
                    }
                    if metrics.count<size.capacity {
                        metricPicker(nil)
                    }
                    Divider().opacity(0.6)
                    Toggle(L("显示趋势图"),isOn:$draft[size].showsTrends)
                        .accessibilityIdentifier("widgetTrends")
                    Toggle(L("显示温控状态"),isOn:$draft[size].showsStatus)
                        .accessibilityIdentifier("widgetStatus")
                }.padding(18).frame(width:358,alignment:.leading)
                    .modifier(NeutralPanelSurface(radius:18))
            }
            HStack(spacing:12) {
                Text(L("同尺寸的小组件共用设置，刷新时间由 macOS 决定。"))
                    .foregroundColor(Palette.secondaryText).font(AppTypography.caption)
                Spacer(minLength:8)
                Button(L("取消")) {onClose(nil)}.keyboardShortcut(.cancelAction)
                    .buttonStyle(AppNativeButtonStyle())
                Button(L("保存")) {
                    model.widgetPublisher.save(draft,model:model)
                    onClose(size)
                }.keyboardShortcut(.defaultAction).buttonStyle(AppNativeButtonStyle(prominent:true))
                    .accessibilityIdentifier("widgetSave")
            }
        }.padding(24).font(AppTypography.body).foregroundColor(Palette.primaryText)
            .appBackground {MonitorCanvas()}.frame(width:794)
    }

    private func move(_ kind:WidgetMetric,by shift:Int) {
        guard let index=metrics.firstIndex(of:kind),metrics.indices.contains(index+shift) else{return}
        draft[size].metrics.swapAt(index,index+shift)
    }

    private func metricRow(_ kind:WidgetMetric)->some View {
        HStack(spacing:6) {
            metricPicker(kind)
            Spacer(minLength:0)
            AppActionGroup {
                AppIconButton(title:L("上移")+" · "+L(kind.title),symbol:"chevron.up") {
                    move(kind,by:-1)
                }.disabled(kind==metrics.first).accessibilityIdentifier("widgetUp."+kind.rawValue)
                AppIconButton(title:L("下移")+" · "+L(kind.title),symbol:"chevron.down") {
                    move(kind,by:1)
                }.disabled(kind==metrics.last).accessibilityIdentifier("widgetDown."+kind.rawValue)
                AppIconButton(title:L("移除")+" · "+L(kind.title),symbol:"minus.circle") {
                    draft[size].metrics.removeAll{$0==kind}
                }.disabled(metrics.count<=1).accessibilityIdentifier("widgetRemove."+kind.rawValue)
            }
        }
    }

    private func metricPicker(_ current:WidgetMetric?)->some View {
        let choices=WidgetMetric.allCases.filter{$0==current || !metrics.contains($0)}.map {kind in
            let missing:Bool
            switch kind {
            case .tokens:missing=tokens.recordedUsage()==nil
            case .tokenQuota:missing = !tokens.quotaGroups().contains{!$0.isBudget}
            default:missing=MetricKind(rawValue:kind.rawValue).flatMap{readings.value($0)}==nil
            }
            let name=L(kind.title)+(missing ? " · "+L("暂无读数"):"")
            return AppChoice<WidgetMetric?>(kind,name,symbol:kind.symbol)
        }
        let selection=Binding<WidgetMetric?>(get:{current},set:{value in
            guard let value,!metrics.contains(value) else{return}
            if let current,let index=metrics.firstIndex(of:current) {draft[size].metrics[index]=value}
            else if metrics.count<size.capacity {draft[size].metrics.append(value)}
        })
        return AppChoicePicker(title:current.map{L($0.title)} ?? L("添加指标"),selection:selection,
            choices:choices,placeholder:L("添加指标"),labelWidth:138,listWidth:280,maximumListHeight:288)
            .accessibilityIdentifier("widgetMetric."+(current?.rawValue ?? "add"))
    }
}
