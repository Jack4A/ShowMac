import SwiftUI
import ThermalCore

struct SensorTimestamp:View {
    @ObservedObject var readings:LiveReadings
    var body:some View {
        if let date=readings.snapshot?.date {
            Text(L("采样时间")+" "+MetricPlotView.timeLabel(span:0)(date.timeIntervalSince1970))
                .appMonospacedDigit().font(AppTypography.caption).foregroundColor(Palette.secondaryText)
        }
    }
}

struct SensorInventoryPage:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    @ObservedObject var readings:LiveReadings
    @ObservedObject var history:SensorHistoryStore
    @State private var search=""
    @State private var filter:HardwareSensorKind?
    @State var showAll=false
    @State private var showOther=false
    @State private var range=TrendRange.automatic
    @State private var selected:CommonSensorReading?
    private let platform=SensorNamingPlatform.current
    var all:[HardwareSensorReading] {readings.snapshot.map{SensorInventory.readings($0).filter{$0.value != nil}} ?? []}
    private var named:[NamedSensor] {NamedSensor.rows(all,platform:platform)}
    private var query:String {search.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var filtered:[NamedSensor] {named.filter{(filter==nil || $0.reading.kind==filter) && $0.matches(query)}}
    private var common:[CommonSensorReading] {history.readings.filter{$0.value != nil || history.points(for:$0.id,minutes:range.minutes).firstReadingDate != nil}}
    var body:some View {
        VStack(alignment:.leading,spacing:layout.sectionGap) {
            toolbar
            if let issue=history.storageIssue {
                Label(L(issue),systemImage:"exclamationmark.triangle").font(AppTypography.caption).foregroundColor(.orange)
            }
            ScrollView(showsIndicators:false) {
                VStack(alignment:.leading,spacing:20) {
                    if all.isEmpty && (showAll || common.isEmpty) {empty("暂无可读传感器","设备暂未提供可读取的传感器信息，可稍后刷新。")}
                    else if showAll {completeList}
                    else {commonList}
                }.frame(maxWidth:.infinity,alignment:.leading).padding(1)
            }.id((showAll ? "all":"common")+(filter?.rawValue ?? "all")+search)
        }
        .onChange(of:search) {value in if !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {showAll=true}}
        .onChange(of:filter) {value in if value != nil {showAll=true}}
        .onChange(of:showAll) {value in if !value {search="";filter=nil}}
        .sheet(item:$selected) {reading in
            SensorTrendSheet(history:history,initial:reading,range:$range)
        }
    }
    private var availableKinds:[HardwareSensorKind] {
        let present=Set(all.map(\.kind))
        return HardwareSensorKind.allCases.filter{present.contains($0) || $0==filter}
    }
    var toolbar:some View {
        HStack(spacing:12) {
            AppSegmentedPicker(title:L("显示范围"),selection:showAll,
                               choices:[AppChoice(false,L("常用读数")+"  \(common.count)",help:L("近期趋势")),
                                        AppChoice(true,L("全部传感器")+"  \(all.count)",help:L("查看完整读数"))],onSelect:{showAll=$0})
                .fixedSize(horizontal:true,vertical:false)
            NativeSearchField(title:L("搜索传感器名称或编号"),text:$search,large:true).frame(height:30)
            AppChoicePicker(title:L("传感器类型"),selection:$filter,
                            choices:[AppChoice(nil,L("全部"))]+availableKinds.map{AppChoice(Optional($0),L($0.title))})
        }
    }
    var commonList:some View {
        let temperatures=common.filter{$0.kind == .temperature}
        let others=common.filter{$0.kind == .fan}+common.filter{$0.kind != .temperature && $0.kind != .fan}
        return VStack(alignment:.leading,spacing:layout.sectionGap) {
            if common.isEmpty {
                empty("暂无可识别的常用读数","完整读数仍可在“全部传感器”查看。")
                Button(L("查看完整读数")){showAll=true}.buttonStyle(AppChoiceButtonStyle())
            } else if !temperatures.isEmpty {
                let traces=temperatures.map{SensorTemperatureChart.Trace(reading:$0,points:history.points(for:$0.id,minutes:range.minutes))}
                SensorTemperatureChart(model:model,traces:traces,end:history.end,range:$range,open:{selected=$0})
            } else {
                HStack {
                    Text(L("近期趋势")).font(AppTypography.section)
                    Spacer()
                    SensorTrendRangePicker(range:$range)
                }
            }
            if !others.isEmpty {
                let count=min(layout.width<760 ? 2:3,others.count)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:12),count:count),spacing:12) {
                    ForEach(others) {reading in
                        CommonSensorCell(model:model,reading:reading,points:history.points(for:reading.id,minutes:range.minutes),end:history.end,range:range,onTrend:{selected=reading})
                            .contextMenu {Button(L("在状态栏显示")){_ = model.insertMenuComponent(source:.sensor(.common(reading)),style:.value)}.disabled(model.effectiveMenuComponents.count>=MenuBarComponent.limit)}
                    }
                }
            }
        }
    }
    var completeList:some View {
        let sensors=filtered
        return VStack(alignment:.leading,spacing:12) {
            if sensors.isEmpty {empty("没有匹配的传感器","尝试传感器编号、名称，或选择其他类型。")}
            else {
                if !query.isEmpty || filter != nil {
                    Text(String(format:L("找到 %d / %d 项"),sensors.count,all.count)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                ForEach(SensorComponent.allCases.filter{$0 != .unknown}) {component in
                    let rows=sensors.filter{$0.component==component}
                    if !rows.isEmpty {section(component,rows:rows)}
                }
                let other=sensors.filter{$0.component == .unknown}
                if !other.isEmpty {
                    if !query.isEmpty || filter != nil {section(.unknown,rows:other)}
                    else {
                        AppDisclosureGroup(isExpanded:$showOther) {
                            sensorRows(other).padding(.top,10)
                        } label:{Text(String(format:L("其他探头 · %d 项用途尚未公开"),other.count)).font(AppTypography.body)}
                    }
                }
            }
        }
    }
    private func section(_ component:SensorComponent,rows:[NamedSensor])->some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:9) {
                AppGlyph(component.symbol,tint:component.tint,size:23)
                Text(L(component.title)).font(AppTypography.section)
                Text(toolItemCount(rows.count)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    .padding(.horizontal,7).padding(.vertical,2).appBackground(Palette.canvas,in:Capsule())
            }
            sensorRows(rows)
        }.padding(.horizontal,16).padding(.vertical,12).modifier(NeutralPanelSurface())
    }
    private func sensorRows(_ rows:[NamedSensor])->some View {
        LazyVStack(spacing:0) {
            ForEach(rows) {row in
                if row.id != rows.first?.id {Divider().opacity(0.45)}
                HStack(spacing:12) {
                    SensorInventoryCell(sensor:row,fan:readings.snapshot?.fans.first{"F\($0.id)Ac"==row.reading.key})
                    SensorPin(model:model,sensor:.hardware(row.reading),name:row.title)
                }.frame(minHeight:36)
                    .contextMenu {Button(L("在状态栏显示")){_ = model.insertMenuComponent(source:.sensor(.hardware(row.reading)),style:.value)}.disabled(model.effectiveMenuComponents.count>=MenuBarComponent.limit)}
            }
        }
    }
    func empty(_ title:String,_ detail:String)->some View {
        EmptyPanelContent(symbol:"sensor",title:title,detail:detail).subtlePanel(padding:16)
    }
}

struct SensorExplanation:View {
    let reading:CommonSensorReading
    @State private var explanationVisible=false
    var body:some View {
        let title=commonSensorTitle(reading)
        Button {explanationVisible.toggle()} label:{Image(systemName:AppSymbols.resolve("info.circle")).foregroundColor(Palette.secondaryText)}
            .buttonStyle(.borderless).accessibilityLabel(L("读数说明")+" · "+title)
            .appPopover(isPresented:$explanationVisible) {
                VStack(alignment:.leading,spacing:12) {
                    Text(title).font(AppTypography.section)
                    Text(L(reading.explanation)).font(.system(size:13))
                    if reading.kind == .temperature {Text(L("温度取已识别的相关探头最高值；探头编号不代表核心编号。")).font(.system(size:12))}
                    if !reading.sources.isEmpty {
                        Text(L("原始编号")).font(.system(size:12)).foregroundColor(Palette.secondaryText)
                        Text(reading.sources.joined(separator:" · ")).font(.system(size:11,design:.monospaced)).appTextSelection()
                    }
                }.padding(18).frame(width:300,alignment:.leading)
            }
    }
}

private struct CommonSensorCell:View {
    @Environment(\.consoleLayout) private var layout
    let model:AppModel
    let reading:CommonSensorReading
    let points:[MetricPoint]
    let end:Date
    let range:TrendRange
    let onTrend:()->Void
    private var title:String {commonSensorTitle(reading)}
    var body:some View {
        let values=points.compactMap(\.value)
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:8) {
                AppGlyph(reading.component.symbol,tint:reading.component.tint,size:22)
                Text(title).font(AppTypography.body).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.83)
                Spacer(minLength:0)
                SensorPin(model:model,sensor:.common(reading),name:title)
            }
            Button(action:onTrend) {
                VStack(alignment:.leading,spacing:7) {
                    HStack {
                        MetricValue(value:sensorNumber(reading.value,kind:reading.kind),unit:reading.value==nil ? "":reading.kind.unit,size:26)
                        Spacer(minLength:4)
                        OverviewChevron()
                    }
                    SensorSparkline(points:points,end:end,range:range,kind:reading.kind).frame(height:76+layout.extra*0.32)
                    if let low=values.min(),let high=values.max() {
                        HStack {
                            bound("最低",low)
                            Spacer(minLength:4)
                            bound("最高",high)
                        }.font(AppTypography.caption).lineLimit(1).minimumScaleFactor(0.8)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(OverviewButtonStyle())
                .accessibilityLabel(title+" · "+sensorValueText(reading.value,kind:reading.kind)+" · "+L("查看趋势"))
                .help(L("查看趋势")+" · "+range.periodText(first:points.firstReadingDate,last:points.lastReadingDate))
        }.frame(maxWidth:.infinity,alignment:.leading).subtlePanel(padding:16)
    }
    private func bound(_ label:String,_ value:Double)->some View {
        HStack(spacing:5) {
            Text(L(label)).foregroundColor(Palette.secondaryText)
            Text(sensorNumber(value,kind:reading.kind)).appMonospacedDigit()
        }
    }
}

private struct SensorInventoryCell:View {
    let sensor:NamedSensor
    let fan:FanReading?
    var body:some View {
        HStack(spacing:10) {
            VStack(alignment:.leading,spacing:5) {
                Text(sensor.title).font(.system(size:13,weight:.medium)).lineLimit(2)
                if let fan {
                    let mode=fan.manual.map{L($0 ? "手动":"自动")}
                    let range=fan.minimum.flatMap{low in fan.maximum.map{valueText(low)+"–"+valueText($0)+" RPM"}}
                    if mode != nil || range != nil {
                        Text([mode,range].compactMap{$0}.joined(separator:" · "))
                            .font(.system(size:11)).foregroundColor(Palette.secondaryText)
                    }
                }
            }
            Spacer(minLength:4)
            Text(sensor.reading.key).font(.system(size:12,design:.monospaced)).foregroundColor(Palette.secondaryText)
                .padding(.horizontal,6).padding(.vertical,3)
                .appBackground(Palette.canvas,in:RoundedRectangle(cornerRadius:5,style:.continuous))
                .frame(width:90,alignment:.leading)
            Text(L(sensor.reading.kind.title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                .lineLimit(1).minimumScaleFactor(0.8).frame(width:88,alignment:.leading)
            Text(sensorValueText(sensor.reading.value,kind:sensor.reading.kind))
                .font(AppTypography.number(14,weight:.medium)).appMonospacedDigit().fixedSize().frame(minWidth:106,alignment:.trailing)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,5)
            .appTextSelection().accessibilityElement(children:.combine)
            .help(L(sensor.meaning?.explanation ?? "该探头的具体位置和用途尚无可靠映射。"))
    }
}

func commonSensorTitle(_ reading:CommonSensorReading)->String {
    reading.kind == .fan ? localizedFanTitle(reading.sources.first ?? ""):L(reading.title)
}
func localizedFanTitle(_ key:String)->String {
    let id=Int(key.dropFirst().dropLast(2)) ?? 0
    return String(format:L("风扇 %d"),id+1)
}
func sensorValueText(_ value:Double?,kind:HardwareSensorKind)->String {
    guard value != nil else{return "—"}
    return sensorNumber(value,kind:kind)+(kind.unit.isEmpty ? "":" "+kind.unit)
}
func sensorNumber(_ value:Double?,kind:HardwareSensorKind)->String {
    guard let value else{return "—"}
    let format:String
    switch kind {
    case .fan:format="%.0f"
    case .temperature:format="%.1f"
    case .power:format="%.2f"
    case .voltage,.current:format="%.3f"
    case .frequency:format="%.0f"           // MHz: 1234 rather than 1234.567
    case .illuminance:format="%.0f"         // lux: integer precision is enough
    case .memory,.capacity,.duration,.signal:format="%.0f"
    case .percentage,.refreshRate:format="%.2f"
    case .luminance,.frameRate:format="%.1f"
    }
    return String(format:format,value)
}
