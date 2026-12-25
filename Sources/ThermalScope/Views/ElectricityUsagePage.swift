import SwiftUI
import ThermalCore

struct ElectricitySourcePicker:View {
    @ObservedObject var store:ElectricityHistoryStore
    var body:some View {
        AppChoicePicker(title:L("统计来源"),selection:Binding(get:{store.source},set:{store.selectSource($0)}),
                        choices:(store.sources.isEmpty ? [.system]:store.sources).map{AppChoice($0,L($0.title))})
            .accessibilityIdentifier("electricitySource")
    }
}

struct ElectricityUsagePage:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var navigation:DiagnosticNavigation
    @ObservedObject var store:ElectricityHistoryStore
    private var period:ElectricityPeriod {navigation.energySelection.period}
    @State private var powerHour:DateInterval?
    @State private var fullDay=false
    @State private var showRate=false
    @State private var showMethod=false
    init(model:AppModel) {self.navigation=model.navigation;self.store=model.electricity}

    var body:some View {
        let now=Date()
        let range=period.interval(containing:navigation.energySelection.anchor ?? now)
        let power=store.powerRecords(in:range)
        let report=ElectricityBreakdown(history:store.history,source:store.source,selection:navigation.energySelection,now:now,power:power)
        let days=ElectricityBreakdown.days(history:store.history,source:store.source,now:now)
        let loggedDays=days.filter{$0.total != nil}.count
        let hours=period == .day ? report.rows.filter(\.canOpen).map(\.interval):[]
        let selected=powerHour.flatMap{hours.contains($0) ? $0:nil}
        let records=selected.map{interval in power.filter{interval.contains($0.date)}} ?? power
        return ScrollViewReader {proxy in
        VStack(alignment:.leading,spacing:layout.sectionGap) {
            livePowerStrip
            let controls=UsagePeriodControls(selection:$navigation.energySelection,firstDate:store.firstDate(for:store.source),
                                             identifier:"electricityPeriod",hasDrillDown:selected != nil || fullDay,onChange:resetPowerRange)
            UsagePanels(paired:!report.recorded.isEmpty && loggedDays>0 && !records.isEmpty) {
                if report.recorded.isEmpty {
                    VStack(alignment:.leading,spacing:14) {
                        controls
                        HStack {
                            Label(L("当前时段没有用量记录"),systemImage:AppSymbols.resolve("calendar")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                            Spacer()
                            rateButton
                        }
                    }.subtlePanel(padding:18)
                } else {
                    VStack(alignment:.leading,spacing:16) {
                        controls
                        StatisticsSplit {
                            summary(report.total)
                        } chart:{
                            ElectricityUsageChart(report:report,selected:selected,onSelect:select)
                                .id(report.range.start)
                        }
                    }.padding(18).modifier(NeutralPanelSurface()).id("electricitySummary")
                }
            } insights:{
                if loggedDays>0 {
                    UsageCalendar(days:days,title:L("用电记录"),
                                  count:String(format:L("已记录 %d 天"),loggedDays),
                                  color:MonitorAppearance.energy,magnitude:{$0},formatted:ElectricityFormat.energyLabel,
                                  selection:Binding(get:{navigation.energySelection},set:{navigation.energySelection=$0;resetPowerRange()}))
                        .accessibilityIdentifier("electricityActivity")
                }
                if !records.isEmpty {
                    powerPanel(range:range,records:records,hours:hours,selected:selected)
                }
            }
            if !report.recorded.isEmpty {
                ElectricityDetailTable(report:report,rate:store.rate,currency:store.currency,selected:selected) {row in
                    select(row)
                    DispatchQueue.main.async {proxy.scrollTo("electricitySummary",anchor:.top)}
                }
            }
            if let issue=store.storageIssue {Label(L(issue),systemImage:"exclamationmark.triangle").font(AppTypography.caption).foregroundColor(.orange)}
            AppDisclosureGroup(L("统计说明"),isExpanded:$showMethod,inset:18) {
                VStack(alignment:.leading,spacing:9) {
                    Text(L(store.source.detail))
                    Text(L("功率随时间累计为用电量，1 度电 = 1 kWh。不同来源分别记录，不相加。"))
                    Text(L("仅统计 ShowMac 运行且连续采样的时段；睡眠、退出和读取中断不补算，历史保存在本机。"))
                    Text(L("电费按当前统一单价估算；修改电价会重新估算历史费用，不含阶梯电价、峰谷电价或适配器损耗。"))
                    Text(L("功率曲线保留带时间戳的实测峰谷点，较长周期会抽稀；采样断点不连接。"))
                    Text(L("按当前系统时区显示；跨时区的小时边界采用近似分摊。"))
                    Text(L("开始记录")+" · "+ElectricityFormat.date(store.firstDate(for:store.source) ?? store.history.createdAt))
                }.font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true).padding(.top,8)
            }.subtlePanel(padding:0)
        }.onChange(of:store.source){_ in resetPowerRange()}
            .accessibilityElement(children:.contain)
            .accessibilityIdentifier("electricityUsagePage")
        }
    }

    private func resetPowerRange() {powerHour=nil;fullDay=false}
    private func select(_ row:ElectricityBreakdown.Row) {
        if period == .day {
            fullDay=false
            powerHour=powerHour==row.interval ? nil:row.interval
        } else {
            resetPowerRange()
            navigation.energySelection=period == .year ? UsageSelection(period:.month,anchor:row.id):.day(row.id)
        }
    }

    /// Keep inactive sources with a measured total today. Older records
    /// remain available through the source picker in the toolbar.
    @ViewBuilder private var livePowerStrip:some View {
        let day=ElectricityPeriod.day.interval(containing:Date())
        let sources=[ElectricitySource.system,.dcInput,.charging,.battery].filter {
            store.watts[$0] != nil || store.history.totals(source:$0,in:day).observedSeconds>0
        }
        if !sources.isEmpty {
            HStack(spacing:8) {
                ForEach(sources) {source in
                    stripColumn(source,day:day,single:sources.count==1)
                }
            }.padding(7).modifier(NeutralPanelSurface())
                .accessibilityIdentifier("electricityLiveStrip")
        }
    }

    private func stripColumn(_ source:ElectricitySource,day:DateInterval,single:Bool)->some View {
        let today=store.history.totals(source:source,in:day)
        let selected=store.source==source
        let live=store.watts[source]
        let metric=source.overviewMetric
        let tint=metric.map(MonitorAppearance.color) ?? Palette.graphite
        let title=source == .battery ? MetricKind.dischargingPower.title:source.title
        let symbol=source.powerSymbol
        let shape=RoundedRectangle(cornerRadius:9,style:.continuous)
        let total=L("今日累计")+" "+ElectricityFormat.energyLabel(today.kilowattHours)
        let value=live.map{ElectricityFormat.number($0,maximum:1)} ?? "—"
        return Button {store.selectSource(source)} label:{
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:6) {
                    AppGlyph(symbol,tint:tint,size:17)
                    Text(L(title)).font(AppTypography.caption.weight(.medium))
                    if single {
                        MetricValue(value:value,unit:live == nil ? "":"W",size:21,weight:.semibold)
                    }
                    Spacer(minLength:0)
                    if single {Text(total).font(AppTypography.caption).foregroundColor(Palette.secondaryText)}
                    if selected {Image(systemName:"checkmark.circle.fill").foregroundColor(tint)}
                }
                if !single {
                    MetricValue(value:value,unit:live == nil ? "":"W",size:22,weight:.semibold,
                                foreground:live == nil ? Palette.secondaryText:Palette.primaryText)
                    Text(total).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
            }.lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal,11).padding(.vertical,9)
                .frame(minWidth:0,maxWidth:.infinity,alignment:.leading)
                .appBackground(selected ? tint.opacity(0.08):.clear,in:shape)
                .appOverlay {shape.strokeBorder(selected ? tint.opacity(0.4):.clear,lineWidth:1)}
                .contentShape(shape)
        }.buttonStyle(OverviewButtonStyle(outset:0)).help(L(source.detail))
            .accessibilityLabel(L(title)+" · "+value+(live == nil ? "":" W")+" · "+total)
            .accessibilityAddTraits(selected ? .isSelected:[])
            .accessibilityIdentifier("electricityLiveStrip."+source.rawValue)
    }

    @ViewBuilder private func summary(_ total:ElectricityTotals)->some View {
        StatisticHeadline(title:L("已记录用电"),value:ElectricityFormat.energy(total.kilowattHours),unit:L("度"))
        if let cost=total.cost(rate:store.rate) {StatisticLine("估算电费",ElectricityFormat.money(cost,currency:store.currency))}
        StatisticLine("平均功率",ElectricityFormat.power(total)).help(L("仅计算已记录时段"))
        StatisticLine("记录时长",ElectricityFormat.duration(total.observedSeconds))
        rateButton
    }

    private var rateButton:some View {
        Button(L(store.rate==nil ? "设置电价":"修改电价")){showRate=true}
            .buttonStyle(.borderless).font(AppTypography.caption).accessibilityIdentifier("electricityRateButton")
            .appPopover(isPresented:$showRate) {ElectricityRateEditor(store:store,onClose:{showRate=false})}
    }

    private func powerPanel(range:DateInterval,records:[MetricPoint],hours:[DateInterval],selected:DateInterval?)->some View {
        let interval=selected ?? range
        let visible=fullDay || selected != nil ? interval:ElectricityBreakdown.visibleRange(interval,points:records)
        return VStack(alignment:.leading,spacing:8) {
            HStack(spacing:5) {
                Text(L("实测功率")).font(AppTypography.section)
                Text("W").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                Spacer(minLength:2)
                if !hours.isEmpty {
                    let selection=Binding<Int>(get:{
                        if let selected,let index=hours.firstIndex(of:selected) {return index}
                        return fullDay ? -1:-2
                    },set:{index in
                        fullDay=index == -1
                        powerHour=hours.indices.contains(index) ? hours[index]:nil
                    })
                    AppChoicePicker(title:L("功率时段"),selection:selection,
                                    choices:[AppChoice(-2,L("自动范围")),AppChoice(-1,L("全天"))]+hours.indices.map{AppChoice($0,ElectricityFormat.hourRange(hours[$0]))},
                                    listWidth:190,maximumListHeight:280)
                        .accessibilityIdentifier("electricityPowerHour")
                }
            }.frame(height:28)
            ElectricityPowerCurve(records:records,range:visible)
                .id("\(store.source.rawValue):\(interval.start.timeIntervalSince1970):\(interval.end.timeIntervalSince1970):\(fullDay)")
        }.frame(maxWidth:.infinity).frame(height:160,alignment:.top).subtlePanel(padding:16)
    }
}

private struct ElectricityRateEditor:View {
    @ObservedObject var store:ElectricityHistoryStore
    let onClose:()->Void
    @State private var text:String
    @State private var currency:String
    init(store:ElectricityHistoryStore,onClose:@escaping ()->Void) {
        self.store=store;self.onClose=onClose
        _text=State(initialValue:store.rate.map{ElectricityFormat.number($0,maximum:4)} ?? "")
        _currency=State(initialValue:store.currency)
    }
    private var rate:Double? {
        let separator=Locale(identifier:AppLocalization.shared.resolvedLanguage).decimalSeparator ?? "."
        let clean=text.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:separator,with:".")
        guard !clean.isEmpty,clean.allSatisfy({"0123456789.".contains($0)}),clean.filter({$0=="."}).count<=1,
              let value=Double(clean),value.isFinite,(0...10000).contains(value) else{return nil}
        return value
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text(L("设置电价")).font(AppTypography.section)
            HStack(spacing:8) {
                AppChoicePicker(title:L("币种"),selection:$currency,choices:["CNY","USD","EUR","GBP","JPY","HKD"].map{AppChoice($0,$0)})
                TextField(L("例如 0.60"),text:$text).textFieldStyle(.roundedBorder).frame(width:100)
                    .accessibilityLabel(L("每度电单价")).accessibilityIdentifier("electricityRateInput")
                Text(L(" / 度")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
            Text(L("按统一单价估算；历史费用也会随单价更新。"))
                .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
            HStack {
                Button(L("取消"),action:onClose).buttonStyle(AppNativeButtonStyle()).keyboardShortcut(.cancelAction)
                Spacer()
                Button(L("保存")){if let rate {store.rate=rate;store.currency=currency;onClose()}}
                    .buttonStyle(AppChoiceButtonStyle()).disabled(rate==nil).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("saveElectricityRate")
            }
        }.padding(18).frame(width:300)
    }
}

enum ElectricityFormat {
    static var locale:Locale {Locale(identifier:AppLocalization.shared.resolvedLanguage)}
    static func number(_ value:Double,maximum:Int)->String {
        let formatter=NumberFormatter();formatter.locale=locale;formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator=false;formatter.maximumFractionDigits=maximum
        return formatter.string(from:NSNumber(value:value)) ?? "—"
    }
    static func money(_ value:Double,currency:String)->String {
        let formatter=NumberFormatter();formatter.locale=locale;formatter.numberStyle = .currency
        formatter.currencyCode=currency;formatter.minimumFractionDigits=2;formatter.maximumFractionDigits=value<0.01 ? 6:4
        return formatter.string(from:NSNumber(value:value)) ?? "—"
    }
    static func duration(_ seconds:Double)->String {
        let value=max(0,Int(seconds.rounded(.down)))
        if value<60 {return String(format:L("%d 秒"),value)}
        if value<3600 {return String(format:L("%d 分钟"),value/60)}
        return String(format:L("%d 小时 %d 分钟"),value/3600,value%3600/60)
    }
    static func date(_ date:Date)->String {
        let formatter=DateFormatter();formatter.locale=locale;formatter.dateStyle = .medium;formatter.timeStyle = .none;return formatter.string(from:date)
    }
    static func period(_ range:DateInterval,period:ElectricityPeriod)->String {
        if period == .day {return date(range.start)}
        if period == .week {return date(range.start)+" – "+date(range.end.addingTimeInterval(-1))}
        return formatted(range.start,template:period == .month ? "yMMMM":"y")
    }
    static func powerDate(_ date:Date)->String {
        let formatter=DateFormatter();formatter.locale=locale;formatter.dateStyle = .short;formatter.timeStyle = .medium;return formatter.string(from:date)
    }
    static func powerAxis(_ date:Date,duration:Double)->String {formatted(date,template:duration<=90000 ? "Hm":(duration<=32*86400 ? "MMM d":"MMM"))}
    static func hourRange(_ range:DateInterval)->String {
        let formatter=DateFormatter();formatter.locale=locale;formatter.dateFormat="HH:mm"
        return formatter.string(from:range.start)+"–"+formatter.string(from:range.end)
    }
    private static func formatted(_ date:Date,template:String)->String {
        let formatter=DateFormatter();formatter.locale=locale;formatter.setLocalizedDateFormatFromTemplate(template);return formatter.string(from:date)
    }
}
