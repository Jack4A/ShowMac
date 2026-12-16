import SwiftUI
import ThermalCore

/// The totals are integrated watt-hours. The power plot uses separate, retained watt samples.
struct ElectricityBreakdown {
    struct Row:Identifiable {
        let interval:DateInterval
        let totals:ElectricityTotals
        let canOpen:Bool
        var id:Date {interval.start}
        var hasData:Bool {totals.observedSeconds>0}
        func label(_ period:ElectricityPeriod)->String {
            switch period {
            case .day:return ElectricityFormat.hourRange(interval)
            case .week,.month:return ElectricityFormat.date(id)
            case .year:return ElectricityFormat.period(interval,period:.month)
            }
        }
    }
    let period:ElectricityPeriod
    let range:DateInterval
    let total:ElectricityTotals
    let rows:[Row]
    let recorded:[Row]

    init(history:ElectricityHistory,source:ElectricitySource,selection:UsageSelection,now:Date=Date(),power:[MetricPoint]=[]) {
        period=selection.period
        let window=selection.period.interval(containing:selection.anchor ?? now)
        range=window
        total=history.totals(source:source,in:window)
        let all=selection.period.chartIntervals(containing:window.start).map {interval in
            let canOpen=selection.period != .day || power.contains{interval.contains($0.date)}
            return Row(interval:interval,totals:history.totals(source:source,in:interval),canOpen:canOpen)
        }
        let last=all.lastIndex{$0.id<=now || $0.hasData}
        rows=selection.period == .week ? all:Array(all.prefix((last ?? -1)+1))
        recorded=rows.filter(\.hasData)
    }

    static func days(history:ElectricityHistory,source:ElectricitySource,now:Date=Date())->[ActivityDay<Double>] {
        activityDates(weeks:18,ending:now).map {date in
            let stats=history.totals(source:source,in:ElectricityPeriod.day.interval(containing:date))
            return ActivityDay(id:date,total:date<=now && stats.observedSeconds>0 ? stats.kilowattHours:nil)
        }
    }

    static func visibleRange(_ interval:DateInterval,points:[MetricPoint])->DateInterval {
        guard let first=points.first?.date,let last=points.last?.date else{return interval}
        let duration=min(interval.duration,max(60,last.timeIntervalSince(first)))
        let centered=first.addingTimeInterval(-(duration-last.timeIntervalSince(first))/2)
        let start=max(interval.start,min(centered,interval.end.addingTimeInterval(-duration)))
        return DateInterval(start:start,duration:duration)
    }
}

extension ElectricityFormat {
    static func energy(_ value:Double)->String {number(value,maximum:value<0.001 ? 6:(value<0.01 ? 4:3))}
    static func energyLabel(_ value:Double)->String {energy(value)+" "+L("度")}
    static func power(_ totals:ElectricityTotals)->String {totals.averageWatts.map{number($0,maximum:1)+" W"} ?? "—"}
}

struct ElectricityUsageChart:View {
    @Environment(\.usagePlotHeight) private var height
    let report:ElectricityBreakdown
    let selected:DateInterval?
    let onSelect:(ElectricityBreakdown.Row)->Void
    @State private var hovered:Date?

    var body:some View {
        let peak=report.rows.map{$0.totals.kilowattHours}.max() ?? 0
        let step=pow(10.0,floor(log10(max(0.000001,peak))))/5
        let maximum=max(0.000002,ceil(peak/step)*step)
        return UsageBarGrid(height:height,top:ElectricityFormat.energy(maximum),middle:ElectricityFormat.energy(maximum/2)) {
            HStack(alignment:.bottom,spacing:0) {
                ForEach(Array(report.rows.enumerated()),id:\.element.id) {index,row in
                    column(row,index:index,maximum:maximum)
                }
            }
            if let index=report.rows.firstIndex(where:{$0.id==hovered}) {
                let row=report.rows[index]
                VStack(alignment:.leading,spacing:4) {
                    Text(row.label(report.period)).foregroundColor(Palette.secondaryText)
                    Text(ElectricityFormat.energyLabel(row.totals.kilowattHours)).fontWeight(.semibold)
                    Text(L("已记录")+" · "+ElectricityFormat.duration(row.totals.observedSeconds))
                }.font(.system(size:11)).appMonospacedDigit().padding(10)
                    .appBackground {RoundedRectangle(cornerRadius:10).fill(Palette.surface).shadow(color:.black.opacity(0.14),radius:6,y:2)}
                    .frame(maxWidth:.infinity,alignment:index<report.rows.count/2 ? .trailing:.leading)
                    .allowsHitTesting(false)
            }
        }.accessibilityElement(children:.contain).accessibilityLabel(L("已记录用电"))
    }

    private func column(_ row:ElectricityBreakdown.Row,index:Int,maximum:Double)->some View {
        let value=row.totals.kilowattHours
        let active=row.id==hovered || row.interval==selected
        return Button {onSelect(row)} label:{
            VStack(spacing:6) {
                ZStack(alignment:.bottom) {
                    RoundedRectangle(cornerRadius:4).fill(active ? Palette.controlHover:Color.clear)
                    if row.hasData {
                        if value>0 {
                            RoundedRectangle(cornerRadius:4,style:.continuous)
                                .fill(LinearGradient(gradient:Gradient(colors:[MonitorAppearance.energy,MonitorAppearance.energy.opacity(0.6)]),startPoint:.top,endPoint:.bottom))
                                .frame(maxWidth:24).frame(height:max(1,height*CGFloat(value/maximum)))
                                .padding(.horizontal,2)
                        } else {Circle().fill(MonitorAppearance.energy).frame(width:5,height:5)}
                    }
                }.frame(height:height)
                Text(report.period.axisTick(row.id,index:index,count:report.rows.count))
                    .font(.system(size:10)).foregroundColor(Palette.secondaryText).fixedSize().frame(width:0,height:13)
            }.frame(maxWidth:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!row.hasData || !row.canOpen)
            .onHover {inside in
                if inside && row.hasData {hovered=row.id} else if hovered==row.id {hovered=nil}
            }
            .accessibilityHidden(!row.hasData).accessibilityLabel(row.label(report.period))
            .accessibilityValue(ElectricityFormat.energyLabel(value))
            .accessibilityAddTraits(row.interval==selected ? .isSelected:[])
    }
}

struct ElectricityDetailTable:View {
    let report:ElectricityBreakdown
    let rate:Double?
    let currency:String
    let selected:DateInterval?
    let onSelect:(ElectricityBreakdown.Row)->Void
    @State private var newestFirst=true
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(L("用电明细")).font(AppTypography.section)
            HStack(spacing:10) {
                Button {newestFirst.toggle()} label:{
                    HStack(spacing:5) {
                        Text(L("时间"))
                        Image(systemName:newestFirst ? "chevron.down":"chevron.up").font(.system(size:9,weight:.semibold))
                    }
                }.buttonStyle(.plain).foregroundColor(Palette.violet).frame(maxWidth:.infinity,alignment:.leading)
                cell(L("已记录用电"))
                if rate != nil {cell(L("估算电费"))}
                cell(L("平均功率"))
                cell(L("记录时长"))
                Color.clear.frame(width:12,height:1)
            }.font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            ForEach(newestFirst ? Array(report.recorded.reversed()):report.recorded) {row in
                Divider().opacity(0.5)
                Button {onSelect(row)} label:{
                    HStack(spacing:10) {
                        Text(row.label(report.period)).frame(maxWidth:.infinity,alignment:.leading)
                        cell(ElectricityFormat.energyLabel(row.totals.kilowattHours))
                        if let cost=row.totals.cost(rate:rate) {cell(ElectricityFormat.money(cost,currency:currency))}
                        cell(ElectricityFormat.power(row.totals))
                        cell(ElectricityFormat.duration(row.totals.observedSeconds))
                        if row.canOpen {
                            Image(systemName:selected==row.interval ? "checkmark":"chevron.right").font(.system(size:10)).frame(width:12)
                        } else {Color.clear.frame(width:12,height:1)}
                    }.font(AppTypography.caption).appMonospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundColor(selected==row.interval ? Palette.violet:Palette.primaryText)
                        .padding(.vertical,3).contentShape(Rectangle())
                }.buttonStyle(OverviewButtonStyle()).disabled(!row.canOpen).accessibilityAddTraits(selected==row.interval ? .isSelected:[])
            }
        }.subtlePanel(padding:16).accessibilityIdentifier("electricityDetails")
    }
    private func cell(_ text:String)->some View {
        Text(text).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth:.infinity,alignment:.trailing)
    }
}
