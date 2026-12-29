import SwiftUI
import ThermalCore

/// A stacked pair of 192 pt insight cards sits next to the chart when there
/// is room for both. A lone insight keeps the full reading width below it.
struct UsagePanels<Summary:View,Insights:View>:View {
    @Environment(\.consoleLayout) private var layout
    let paired:Bool
    @ViewBuilder let summary:()->Summary
    @ViewBuilder let insights:()->Insights

    var body:some View {
        if #available(macOS 13,*) {
            let split=layout.wide && paired
            let outer=split ? AnyLayout(HStackLayout(alignment:.top,spacing:layout.gap))
                            : AnyLayout(VStackLayout(alignment:.leading,spacing:14))
            let cards=split ? AnyLayout(VStackLayout(spacing:layout.gap))
                            : AnyLayout(HStackLayout(spacing:14))
            outer {
                summary().environment(\.usagePlotHeight,split ? 302:layout.usageHeight)
                cards {insights()}.frame(width:split ? (layout.width-layout.gap)*0.36:nil)
            }
        } else {
            summary().environment(\.usagePlotHeight,layout.usageHeight)
            HStack(spacing:14) {insights()}
        }
    }
}

private enum UsagePlotHeight:EnvironmentKey {static let defaultValue:CGFloat=136}
extension EnvironmentValues {
    var usagePlotHeight:CGFloat {
        get {self[UsagePlotHeight.self]}
        set {self[UsagePlotHeight.self]=newValue}
    }
}

/// A stable value column keeps plots aligned across usage and live metric pages.
struct StatisticsSplit<Summary:View,Chart:View>:View {
    @Environment(\.consoleLayout) private var layout
    let width:CGFloat
    let summary:Summary
    let chart:Chart

    init(width:CGFloat=184,@ViewBuilder summary:()->Summary,@ViewBuilder chart:()->Chart) {
        self.width=width;self.summary=summary();self.chart=chart()
    }

    var body:some View {
        HStack(spacing:layout.width<760 ? 16:22) {
            VStack(alignment:.leading,spacing:7) {summary}
                .frame(width:width,alignment:.leading)
            Divider().opacity(0.45)
            chart.frame(minWidth:0,maxWidth:.infinity)
        }
    }
}

struct StatisticHeadline:View {
    let title:String
    let value:String
    let unit:String
    var color:Color=Palette.primaryText
    var body:some View {
        VStack(alignment:.leading,spacing:2) {
            Text(title).font(AppTypography.caption).foregroundColor(Palette.secondaryText).lineLimit(2).minimumScaleFactor(0.88)
            MetricValue(value:value,unit:value=="—" ? "":unit,size:36,unitSize:18,weight:.semibold,foreground:color)
        }.accessibilityElement(children:.combine).padding(.bottom,5)
    }
}

struct StatisticLine:View {
    let title:String
    let value:String
    let tint:Color?
    init(_ title:String,_ value:String,tint:Color?=nil) {
        self.title=title;self.value=value;self.tint=tint
    }
    var body:some View {
        HStack(spacing:6) {
            if let tint {Circle().fill(tint).frame(width:8,height:8)}
            Text(L(title)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            Spacer(minLength:3)
            Text(value).font(AppTypography.number(13,weight:.medium)).appMonospacedDigit()
        }.lineLimit(1).minimumScaleFactor(0.80).accessibilityElement(children:.combine)
    }
}

struct RangeStatistics:View {
    let values:[Double]
    let format:(Double?)->String
    var meanTitle="采样均值"
    var archivedPower:ElectricityPowerHistory.Series?

    var body:some View {
        if !values.isEmpty {
            StatisticLine("最低",format(values.min()))
            if let archivedPower {
                if let partial=archivedPower.partialSampleMean {
                    StatisticLine("部分时段均值",format(partial))
                        .help(L("只统计能还原全部采样的时段，已排除跨越范围边界的压缩记录。"))
                } else {
                    StatisticLine(meanTitle,format(archivedPower.sampleMean))
                }
            } else {
                StatisticLine(meanTitle,format(values.reduce(0,+)/Double(values.count)))
            }
            StatisticLine("最高",format(values.max()))
        }
    }
}

/// The latest reading stays live when inspection pauses the plot and its range statistics.
struct LiveMetricReading:Equatable {
    let kind:MetricKind
    let value:Double?
    let date:Date?
    let level:CPULoadLevel
    func format(_ value:Double?)->String {
        guard let value else{return "—"}
        return valueText(value,kind == .fan ? "%.0f":"%.1f")+kind.unit
    }
}

struct LiveMetricSummary:View {
    let reading:LiveMetricReading
    let values:[Double]
    var archivedPower:ElectricityPowerHistory.Series?
    var body:some View {
        let kind=reading.kind
        let title=reading.level > .normal ? MetricWarningBands.title(reading.level,kind:kind):"当前读数"
        if let value=reading.value {
            StatisticHeadline(title:L(title),value:valueText(value,kind.sensor == nil && !kind.isPower ? "%.0f":"%.1f"),
                              unit:kind.unit.trimmingCharacters(in:.whitespaces),color:reading.level.readingColor())
        }
        RangeStatistics(values:values,format:reading.format,meanTitle:kind.sensor == nil ? "采样均值":"区间均温",archivedPower:archivedPower)
        if let date=reading.date,reading.value != nil {
            HStack {
                Text(L("采样时间"))
                Spacer()
                Text(date,style:.time).appMonospacedDigit()
            }.font(AppTypography.caption).foregroundColor(Palette.secondaryText).accessibilityElement(children:.combine)
        }
    }
}

struct UsageBarGrid<Content:View>:View {
    let height:CGFloat
    let top:String
    let middle:String
    @ViewBuilder let content:()->Content
    var body:some View {
        HStack(alignment:.top,spacing:8) {
            ZStack(alignment:.top) {
                VStack(spacing:0) {
                    ForEach(0..<2) {_ in
                        Rectangle().fill(Palette.border.opacity(0.55)).frame(height:0.5)
                        Spacer(minLength:0)
                    }
                    Rectangle().fill(Palette.border).frame(height:0.5)
                }.frame(height:height).accessibilityHidden(true)
                content()
            }
            VStack(alignment:.trailing,spacing:0) {
                Text(top).offset(y:-5)
                Spacer()
                Text(middle)
                Spacer()
                Text("0").offset(y:5)
            }.font(.system(size:10)).appMonospacedDigit().foregroundColor(Palette.secondaryText)
                .frame(height:height).fixedSize(horizontal:true,vertical:false).accessibilityHidden(true)
        }
    }
}

extension ElectricityPeriod {
    func axisTick(_ date:Date,index:Int,count:Int,compact:Bool=false)->String {
        if self == .day || self == .month {
            let value=Calendar.current.component(self == .day ? .hour:.day,from:date)
            let last=count-1
            if compact {
                // Aim for three even-hour intervals. Leave at least a quarter
                // of the small overview plot for the final timestamp.
                let step=max(2,Int((Double(last)/6).rounded())*2)
                let gap=max(2,(count+3)/4)
                guard index==last || (index%step==0 && index<=last-gap) else{return ""}
                return String(format:"%02d:00",value)
            }
            let step=count<=14 ? 1:(count<=22 ? 2:(self == .day ? 4:5))
            return index==0 || index==last || (value%step==0 && (step==1 || index<last-1)) ? String(value):""
        }
        let formatter=DateFormatter();formatter.locale=ElectricityFormat.locale
        formatter.setLocalizedDateFormatFromTemplate(self == .year ? "MMM":"EEE")
        return formatter.string(from:date)
    }
}

struct UsageCalendar<Value>:View {
    let days:[ActivityDay<Value>]
    let title:String
    let count:String
    let color:Color
    let magnitude:(Value)->Double
    let formatted:(Value)->String
    @Binding var selection:UsageSelection
    @State private var hovered:Date?
    private var monthLabels:[String] {
        let dates=days
        let format=DateFormatter()
        format.locale=ElectricityFormat.locale
        format.setLocalizedDateFormatFromTemplate("MMM")
        return stride(from:0,to:dates.count,by:7).map {index in
            let date=dates[index].id
            return Calendar.current.component(.day,from:date)<=7 && index+7<dates.count ? format.string(from:date):""
        }
    }

    var body:some View {
        let peak=days.compactMap(\.total).map(magnitude).max() ?? 0
        let monthLabels=self.monthLabels
        let selected=selection.period == .day ? selection.range.start:nil
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(title).font(AppTypography.section)
                Spacer()
                Text(String(format:L("近 %d 周"),days.count/7)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
            HStack(spacing:3) {
                ForEach(monthLabels.indices,id:\.self) {week in
                    let column=days.dropFirst(week*7).prefix(7)
                    VStack(spacing:3) {
                        Color.clear.frame(height:13).appOverlay(alignment:.leading) {
                            Text(monthLabels[week]).font(.system(size:10))
                                .foregroundColor(Palette.secondaryText).fixedSize()
                        }
                        ForEach(column) {day in
                            cell(day,peak:peak,selected:day.id==selected)
                        }
                    }
                }
            }
            HStack(spacing:4) {
                if let day=days.first(where:{$0.id==hovered}),let value=day.total {
                    Text(ElectricityFormat.date(day.id))
                    Spacer(minLength:0)
                    Text(formatted(value)).appMonospacedDigit().foregroundColor(Palette.primaryText)
                } else {
                    Text(count)
                    Spacer()
                    Text(L("少"))
                    ForEach(0..<5) {level in
                        RoundedRectangle(cornerRadius:2).fill(tint(level)).frame(width:10,height:10)
                    }
                    Text(L("多"))
                }
            }.font(.system(size:11)).foregroundColor(Palette.secondaryText).frame(height:15)
        }.frame(maxWidth:.infinity).frame(height:160,alignment:.top).subtlePanel(padding:16)
            .accessibilityElement(children:.contain)
    }
    private func tint(_ level:Int)->Color {
        if level==0 {return Palette.secondaryText.opacity(0.10)}
        return color.opacity([0.0,0.14,0.32,0.56,0.90][min(level,4)])
    }
    private func cell(_ day:ActivityDay<Value>,peak:Double,selected:Bool)->some View {
        let value=day.total.map(magnitude) ?? 0
        let level=peak>0 ? Int(ceil(sqrt(value/peak)*4)):0
        let shape=RoundedRectangle(cornerRadius:2.5,style:.continuous)
        return Button {
            selection = .day(day.id)
        } label:{
            shape.fill(day.total==nil ? Palette.secondaryText.opacity(0.05):tint(level))
                .appOverlay {
                    if selected || day.id==hovered {shape.strokeBorder(Palette.primaryText,lineWidth:1.5)}
                }.frame(height:12).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(day.total==nil)
            .onHover {inside in
                if inside && day.total != nil {hovered=day.id} else if hovered==day.id {hovered=nil}
            }
            .accessibilityHidden(day.total==nil)
            .accessibilityLabel(Text(day.id,style:.date))
            .accessibilityValue(day.total.map(formatted) ?? "")
            .accessibilityAddTraits(selected ? .isSelected:[])
    }
}
