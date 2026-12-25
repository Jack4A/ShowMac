import SwiftUI
import ThermalCore

/// Both entry points edit the same saved configuration and share their row actions/picker.
struct StatusCardEditor:View {
    @ObservedObject var model:AppModel
    var embedded=false
    var showsHeading=true
    @ObservedObject private var transfer:DisplayTransfer
    @Environment(\.consoleLayout) private var layout
    @State private var choosing=false
    @State private var search=""
    private var query:String {search.trimmingCharacters(in:.whitespacesAndNewlines)}
    init(model:AppModel,embedded:Bool=false,showsHeading:Bool=true) {
        self.model=model
        self.embedded=embedded
        self.showsHeading=showsHeading
        transfer=model.navigation.displayTransfer
    }
    var body:some View {
        Group {
            if embedded {settingsContents}
            else {popoverContents}
        }.font(AppTypography.body)
    }
    private var cards:[StatusCardSource] {model.statusPanel.cards}
    private var settingsContents:some View {
        ConsoleColumns(threshold:ConsoleLayout.displayEditorThreshold) {
            VStack(spacing:12) {
                HStack {
                    ToolSection(title:"弹窗卡片",symbol:DisplayDestination.panel.symbol)
                    count
                    Spacer()
                    AppChoicePicker(title:L("趋势时间范围"),selection:$model.statusMinutes,
                        choices:[AppChoice(2,L("2 分钟")),AppChoice(5,L("5 分钟")),AppChoice(10,L("10 分钟"))])
                }
                cardCanvas.padding(14)
                    .frame(maxWidth:.infinity)
                    .appBackground(Palette.inset,in:RoundedRectangle(cornerRadius:16,style:.continuous))
                Text(L("拖动卡片排序，点按减号移除。"))
                    .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }.subtlePanel(padding:16).frame(width:layout.splitDisplayEditor ? 422:nil)
            VStack(alignment:.leading,spacing:layout.compactDisplayLibrary && layout.short ? 9:14) {
                ToolSection(title:"常用读数",symbol:"waveform.path.ecg")
                LazyVGrid(columns:[GridItem(.adaptive(minimum:154),spacing:9)],spacing:layout.compactDisplayLibrary ? 5:9) {
                    ForEach(MetricKind.allCases) {kind in
                        let source=StatusCardSource.metric(kind)
                        let active=cards.contains(source)
                        DisplayOption(title:L(kind.title),symbol:source.symbol,transfer:transfer,token:source.id,active:active,
                                      compact:layout.compactDisplayLibrary,removesActive:true,
                                      add:{if active {model.removeStatusCard(source)} else {model.addStatusCard(source)}}) {
                            AppGlyph(source.symbol,tint:MonitorAppearance.color(kind),size:17)
                        }.disabled(active ? cards.count<=1:cards.count>=StatusPanelConfiguration.limit)
                            .accessibilityIdentifier("panelOption."+source.id)
                    }
                }
                Divider().opacity(0.5)
                visibilityControls
            }.subtlePanel(padding:layout.compactDisplayLibrary ? 14:18).accentColor(Palette.accent)
        }
    }

    private var arrangement:[StatusCardSource] {
        guard let drag=transfer.drag,let landing=drag.landing else{return cards}
        switch landing {
        case .end:return model.projectedStatusCards(drag.token,on:nil) ?? cards
        case .item(let id):
            guard let target=cards.first(where:{$0.id==id}) else{return cards}
            return model.projectedStatusCards(drag.token,on:target) ?? cards
        default:return cards
        }
    }

    private func frame(at index:Int,count:Int)->CGRect {
        let gap=StatusCardLayout.spacing
        let width=(360-gap)/2
        let wide=index.isMultiple(of:2) && index==count-1
        return CGRect(x:index.isMultiple(of:2) ? 0:width+gap,
                      y:CGFloat(index/2)*(StatusCardLayout.tileHeight+gap),
                      width:wide ? 360:width,height:wide ? StatusCardLayout.wideHeight:StatusCardLayout.tileHeight)
    }

    private var cardCanvas:some View {
        let projected=arrangement
        let height=StatusCardLayout.height(count:cards.count)
        let adding=projected.count>cards.count
        let available=cards.count<StatusPanelConfiguration.limit
        return ZStack(alignment:.topLeading) {
            ForEach(Array(projected.enumerated()),id:\.element.id) {index,source in
                let box=frame(at:index,count:projected.count)
                let focus=transfer.drag?.token==source.id && transfer.drag?.landing != nil
                StatusMetricCard(model:model,source:source,wide:box.width==360,onOpen:nil)
                    .frame(width:box.width,height:box.height)
                    .appOverlay {RoundedRectangle(cornerRadius:12).strokeBorder(focus ? Palette.accent:.clear,lineWidth:1.8)}
                    .offset(x:box.minX,y:box.minY)
                    .allowsHitTesting(false).accessibilityHidden(true)
                    .displayMotion(transfer.drag)
            }
            ForEach(Array(cards.enumerated()),id:\.element.id) {index,source in
                let box=frame(at:index,count:cards.count)
                controls(source).frame(width:box.width,height:box.height).offset(x:box.minX,y:box.minY)
            }
            if available {
                Button {search="";choosing=true} label:{
                    Label(L("添加卡片"),systemImage:"plus").font(AppTypography.body)
                        .frame(width:360,height:36)
                        .appOverlay {RoundedRectangle(cornerRadius:10)
                            .strokeBorder(Palette.secondaryText.opacity(0.5),style:StrokeStyle(lineWidth:1,dash:[5,4]))}
                        .contentShape(Rectangle())
                        .opacity(adding ? 0:1)
                }.buttonStyle(.plain).displayDrop(transfer){model.placeStatusCard($0,on:nil)}
                    .appPopover(isPresented:$choosing,arrowEdge:.bottom) {
                        sourcePicker.padding(12).frame(width:390,height:440)
                            .preferredColorScheme(model.colorScheme)
                    }
                    .offset(y:height+StatusCardLayout.spacing)
            }
        }.frame(width:360,height:max(height+(available ? 36+StatusCardLayout.spacing:0),
                                      StatusCardLayout.height(count:projected.count)),alignment:.topLeading)
    }

    private func controls(_ source:StatusCardSource)->some View {
        Color.clear.contentShape(Rectangle())
            .displayDrag(transfer,token:source.id,title:source.title(model),symbol:source.symbol,intent:.move) {}
            .displayDrop(transfer,at:.item(source.id)){model.placeStatusCard($0,on:source)}
            .contextMenu {
                Button(L("上移")){model.moveStatusCard(source,by:-1)}.disabled(cards.first==source)
                Button(L("下移")){model.moveStatusCard(source,by:1)}.disabled(cards.last==source)
                Button(L("移除")){model.removeStatusCard(source)}.disabled(cards.count<=1)
            }
            .appOverlay(alignment:.topTrailing) {
                Button {model.removeStatusCard(source)} label:{
                    Image(systemName:"minus.circle.fill").font(.system(size:16)).foregroundColor(Palette.secondaryText)
                        .background(Palette.surface.clipShape(Circle()))
                }.buttonStyle(.plain).offset(x:4,y:-4).disabled(cards.count<=1)
                    .opacity(transfer.drag == nil ? 1:0)
                    .accessibilityLabel(L("移除")+" · "+source.title(model))
            }
    }
    private var popoverContents:some View {
        VStack(alignment:.leading,spacing:10) {
            if choosing {sourcePicker}
            else {
                if showsHeading {
                    HStack {
                        Text(L("显示内容")).font(.system(size:12,weight:.medium))
                        Spacer()
                        count
                    }
                }
                ScrollView(showsIndicators:false) {
                    cardRows
                    addButton.padding(.top,10)
                        .frame(maxWidth:.infinity,alignment:.leading)
                }
                Divider()
                visibilityControls
            }
        }.padding(.vertical,6)
    }
    private var count:some View {
        Text("\(embedded ? arrangement.count:cards.count)/\(StatusPanelConfiguration.limit)").font(.system(size:11)).foregroundColor(.secondary)
    }
    private var addButton:some View {
        Button {search="";choosing=true} label:{Label(L("添加卡片"),systemImage:AppSymbols.resolve("plus"))}
            .disabled(model.statusPanel.cards.count>=StatusPanelConfiguration.limit).buttonStyle(AppChoiceButtonStyle(expanded:choosing))
    }
    @ViewBuilder private var visibilityControls:some View {
        Toggle(L("显示 Token 用量与余量"),isOn:Binding(get:{model.showsStatusTokenSummary},set:{model.statusPanel.showTokenSummary=$0}))
        Toggle(L("显示 CPU 占用排行"),isOn:$model.statusPanel.showProcesses)
    }
    private var cardRows:some View {
        VStack(spacing:0) {
            ForEach(Array(model.statusPanel.cards.enumerated()),id:\.element.id) {index,source in
                HStack(spacing:8) {
                    AppGlyph(source.symbol,size:18)
                    Text(source.title(model)).lineLimit(1).help(source.title(model))
                    Spacer(minLength:2)
                    Button {model.moveStatusCard(source,by:-1)} label:{Image(systemName:AppSymbols.resolve("chevron.up"))}
                        .disabled(index==0).help(L("上移")).accessibilityLabel(L("上移")+" · "+source.title(model))
                    Button {model.moveStatusCard(source,by:1)} label:{Image(systemName:AppSymbols.resolve("chevron.down"))}
                        .disabled(index==model.statusPanel.cards.count-1).help(L("下移")).accessibilityLabel(L("下移")+" · "+source.title(model))
                    Button {model.removeStatusCard(source)} label:{Image(systemName:AppSymbols.resolve("minus.circle"))}
                        .disabled(model.statusPanel.cards.count<=1).help(L("移除")).accessibilityLabel(L("移除")+" · "+source.title(model))
                }.font(.system(size:12)).buttonStyle(.borderless).appControlSize(.small).padding(.vertical,10)
                if index<model.statusPanel.cards.count-1 {Divider().opacity(0.5)}
            }
        }.padding(.horizontal,10).appBackground(Palette.surface,in:RoundedRectangle(cornerRadius:12,style:.continuous))
    }
    private var sourcePicker:some View {
        VStack(spacing:10) {
            HStack {
                Button {choosing=false} label:{Label(L("返回"),systemImage:AppSymbols.resolve("chevron.left"))}.buttonStyle(AppChoiceButtonStyle())
                Spacer()
                Text(L("添加卡片")).font(.system(size:12,weight:.medium))
            }
            NativeSearchField(title:L("搜索传感器名称或编号"),text:$search).frame(height:24)
            List(selection:Binding<StatusCardSource?>(get:{nil},set:{source in
                if let source,model.addStatusCard(source) {choosing=false}
            })) {
                let metrics=MetricKind.allCases.filter{query.isEmpty || L($0.title).localizedCaseInsensitiveContains(query) || ($0.isNetwork && L("网速").localizedCaseInsensitiveContains(query))}
                let common=model.menuCommonSensorOptions.filter{matches($0) && $0.reference.isCommon && $0.reference.key=="memory"}
                let hardware=model.menuHardwareSensorOptions.filter(matches)
                if !metrics.isEmpty || !common.isEmpty {
                    Section(header:Text(L("常用读数"))) {
                        ForEach(metrics) {kind in choice(.metric(kind),title:L(kind.title),detail:nil,value:StatusCardSource.metric(kind).value(model.readings))}
                        ForEach(common) {option in choice(.sensor(option.reference),title:option.title,detail:option.detail,value:option.value)}
                    }
                }
                ForEach(HardwareSensorKind.allCases) {kind in
                    let options=hardware.filter{$0.reference.kind==kind}
                    if !options.isEmpty {
                        Section(header:Text(L(kind.title))) {ForEach(options) {option in choice(.sensor(option.reference),title:option.title,detail:option.detail,value:option.value)}}
                    }
                }
                if metrics.isEmpty && common.isEmpty && hardware.isEmpty {Text(L("没有匹配的传感器")).foregroundColor(.secondary)}
            }.listStyle(.inset).appChoiceListSurface().appHideScrollIndicators()
        }
    }
    private func matches(_ option:MenuSensorOption)->Bool {
        query.isEmpty || [option.title,option.detail,L(option.reference.kind.title),option.reference.kind.unit].contains{$0.localizedCaseInsensitiveContains(query)}
    }
    private func choice(_ source:StatusCardSource,title:String,detail:String?,value:Double?)->some View {
        let selected=model.statusPanel.cards.contains(source)
        return HStack(spacing:7) {
                AppGlyph(source.symbol,size:18)
                VStack(alignment:.leading,spacing:2) {
                    Text(title).lineLimit(2)
                    if let detail {Text(detail).font(.system(size:10)).foregroundColor(.secondary).lineLimit(1)}
                }
                Spacer(minLength:2)
                Text(source.displayText(value)).font(.system(size:11)).appMonospacedDigit().foregroundColor(.secondary)
                if selected {Image(systemName:AppSymbols.resolve("checkmark")).font(.system(size:10))}
            }.font(.system(size:12)).padding(.vertical,4).contentShape(Rectangle()).tag(source)
            .foregroundColor(selected ? Palette.violet:Palette.primaryText)
            .listRowBackground(selected ? Palette.controlHover:Palette.popover)
            .accessibilityLabel(title+(detail.map{" · "+$0} ?? "")+(selected ? " · "+L("已添加"):""))
    }
}
