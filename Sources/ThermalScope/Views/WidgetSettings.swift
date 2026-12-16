import SwiftUI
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
    @State private var size:WidgetCardSize = .medium
    @State private var adding=false
    let width:CGFloat
    let showsGuide:Bool

    init(model:AppModel,width:CGFloat,showsGuide:Bool) {
        self.model=model;publisher=model.widgetPublisher;readings=model.readings
        self.width=width;self.showsGuide=showsGuide
    }
    private var snapshot:WidgetSnapshot? {
        readings.snapshot.map{WidgetPublisher.snapshot($0,mode:model.coolingStatus,
            language:AppLocalization.shared.resolvedLanguage,history:model.metricHistory)}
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
                    if !gallery {sizePicker}
                }
                if gallery {
                    HStack(spacing:20) {
                        VStack(spacing:16) {
                            labeledPreview(.small,sample:sample,scale:scale)
                            labeledPreview(.medium,sample:sample,scale:scale)
                        }
                        labeledPreview(.large,sample:sample,scale:scale)
                    }.frame(maxWidth:.infinity)
                } else {
                    preview(size,sample:sample).frame(maxWidth:.infinity).padding(.vertical,14)
                }
                Divider().opacity(0.5)
                guide
            } else {
                HStack(alignment:.top,spacing:20) {
                    VStack(alignment:.leading,spacing:16) {
                        title
                        sizePicker
                        Button {adding.toggle()} label:{
                            Label(L("如何添加"),systemImage:"questionmark.circle")
                        }.buttonStyle(AppChoiceButtonStyle(expanded:adding))
                            .accessibilityIdentifier("widgetAddHelp")
                            .popover(isPresented:$adding,arrowEdge:.bottom) {
                                guide.padding(20).frame(width:420).preferredColorScheme(model.colorScheme)
                            }
                    }.frame(height:170) // Keep the size control still as the preview grows.
                    preview(size,sample:sample).frame(maxWidth:.infinity)
                }
            }
            if publisher.error != nil {
                Label(L("暂时无法提供组件数据"),systemImage:AppSymbols.resolve("exclamationmark.circle"))
                    .font(AppTypography.body).foregroundColor(Palette.warmReading)
            }
        }.padding(20).frame(maxWidth:.infinity,alignment:.leading)
            .accessibilityIdentifier("settingsWidgetPreview")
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

    private func labeledPreview(_ card:WidgetCardSize,sample:WidgetSnapshot?,scale:CGFloat)->some View {
        VStack(spacing:7) {
            preview(card,sample:sample)
                .scaleEffect(scale)
                .frame(width:(card == .small ? 170:364)*scale,height:(card == .large ? 382:170)*scale)
            Text(card.previewTitle)
                .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
        }
    }

    private func preview(_ card:WidgetCardSize,sample:WidgetSnapshot?)->some View {
        // The preview fixture uses a fixed clock. Live widgets still age in real time.
        let now=model.isFanControlPreview ? (sample?.date ?? Date()):Date()
        return WidgetStatusContent(snapshot:sample,date:now,size:card,linksEnabled:false)
            .padding(16).frame(width:card == .small ? 170:364,height:card == .large ? 382:170)
            .modifier(NeutralPanelSurface(radius:24))
            .shadow(color:Color.black.opacity(0.08),radius:8,y:4)
            .accessibilityIdentifier("widgetPreview."+card.rawValue)
    }

    private func location(_ title:String,symbol:String,text:String)->some View {
        VStack(alignment:.leading,spacing:6) {
            Label(L(title),systemImage:symbol).font(AppTypography.body.weight(.semibold))
            Text(L(text)).font(AppTypography.body).lineSpacing(3)
                .foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
