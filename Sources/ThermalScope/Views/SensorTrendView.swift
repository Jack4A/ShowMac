import SwiftUI
import ThermalCore

/// Auto grows with the first real samples, then follows the last ten minutes.
/// Fixed ranges always keep their full horizontal scale, including empty intervals.
enum TrendRange:Int,CaseIterable {
    case automatic=0,five=5,ten=10,thirty=30,hour=60,day=1440,week=10080,month=43200
    var minutes:Int {self == .automatic ? 10:rawValue}
    var title:String {
        switch self {
        case .automatic:return "自动范围"
        case .five:return "5 分钟"
        case .ten:return "10 分钟"
        case .thirty:return "30 分钟"
        case .hour:return "1 小时"
        case .day:return "24 小时"
        case .week:return "7 天"
        case .month:return "30 天"
        }
    }
    var isHourly:Bool {minutes>30}
    func inspectionDistance(_ live:Double)->Double {isHourly ? 1800:live}
    func start(first:Date?,end:Date)->Date {
        let cutoff=end.addingTimeInterval(-Double(minutes*60))
        guard self == .automatic else{return cutoff}
        return max(cutoff,min(first ?? end,end.addingTimeInterval(-30)))
    }
    func periodText(first:Date?,last:Date?)->String {
        guard let first,let last,last>first else{return L("采样中")}
        let seconds=min(minutes*60,Int(last.timeIntervalSince(first)))
        if minutes>=1440 {
            let days=Int(round(Double(minutes)/1440.0))
            if seconds>=minutes*60-600 {return String(format:L("近 %d 天"),days)}
            let recordedDays=seconds/86400
            if recordedDays>0 {return String(format:L("已记录 %d 天"),recordedDays)}
            let recordedHours=seconds/3600
            if recordedHours>0 {return String(format:L("已记录 %d 小时"),recordedHours)}
            return String(format:L("已记录 %d 分钟"),seconds/60)
        }
        if minutes>=60 {
            let hours=minutes/60
            if seconds>=minutes*60-120 {return String(format:L("近 %d 小时"),hours)}
            let recordedHours=seconds/3600
            if recordedHours>0 {return String(format:L("已记录 %d 小时"),recordedHours)}
            return String(format:L("已记录 %d 分钟"),seconds/60)
        }
        if seconds>=minutes*60-5 {return String(format:L("近 %d 分钟"),minutes)}
        if seconds<60 {return String(format:L("已记录 %d 秒"),seconds)}
        if seconds%60==0 {return String(format:L("已记录 %d 分钟"),seconds/60)}
        return String(format:L("已记录 %d 分 %d 秒"),seconds/60,seconds%60)
    }
}

extension Array where Element==MetricPoint {
    var firstReadingDate:Date? {first{$0.value != nil}?.date}
    var lastReadingDate:Date? {last{$0.value != nil}?.date}
}

struct SensorTrendRangePicker:View {
    @Binding var range:TrendRange
    var allowsHourly=true
    var body:some View {
        AppChoicePicker(title:L("时间范围"),selection:$range,
                        choices:TrendRange.allCases.filter{allowsHourly || !$0.isHourly}.map{AppChoice($0,L($0.title))})
            .accessibilityIdentifier("chartTimeRange")
    }
}

/// Share units and bounds between the compact drawing and the detailed chart.
func sensorTrendScale(_ points:[MetricPoint],kind:HardwareSensorKind)->ClosedRange<Double> {
    let values=points.compactMap(\.value).filter(\.isFinite)
    let minimumSpan:Double
    switch kind {
    case .fan:minimumSpan=200
    case .temperature:minimumSpan=4
    case .power:minimumSpan=2
    case .voltage,.current:minimumSpan=0.2
    case .frequency:minimumSpan=200        // MHz swings are larger than 0.2-watt changes
    case .illuminance:minimumSpan=50       // lux readings span several orders of magnitude
    case .memory:minimumSpan=64            // MB
    case .capacity:minimumSpan=100
    case .duration,.percentage:minimumSpan=5
    case .luminance,.refreshRate,.frameRate:minimumSpan=10
    case .signal:return 0...1
    }
    guard let low=values.min(),let high=values.max() else{return 0...minimumSpan}
    let padding=max(minimumSpan,high-low)*0.15
    let center=(high+low)/2,half=max(minimumSpan/2,(high-low)/2+padding)
    let lower=kind == .power || kind == .current ? center-half:max(0,center-half)
    return lower...max(lower+minimumSpan,center+half)
}

struct SensorSparkline:View {
    @AppStorage("menuCPUWarnings") private var warningsEnabled=true
    let points:[MetricPoint]
    let end:Date
    let range:TrendRange
    let kind:HardwareSensorKind
    var warningKind:MetricKind?
    private var color:Color {MonitorAppearance.sensorColor(kind)}
    @ViewBuilder var body:some View {
        let runs=MetricWarningBands.runs(points,kind:warningKind,enabled:warningsEnabled,budget:80,hourly:range.isHourly)
        MetricPlotView(series:MetricPlotView.metricSeries(runs,normal:color,filled:true),xRange:range.start(first:points.firstReadingDate,end:end).timeIntervalSince1970...end.timeIntervalSince1970,yRange:sensorTrendScale(points,kind:kind)).accessibilityHidden(true)

    }

}

struct SensorTrendSheet:View {
    @AppStorage("menuCPUWarnings") private var warningsEnabled=true
    @ObservedObject var history:SensorHistoryStore
    let initial:CommonSensorReading
    @Binding var range:TrendRange
    @Environment(\.presentationMode) private var presentationMode
    @State private var hovered:MetricPoint?
    private var reading:CommonSensorReading? {history.readings.first{$0.id==initial.id}}
    private var title:String {commonSensorTitle(initial)}
    private var full:[MetricPoint] {history.points(for:initial.id,minutes:range.minutes)}
    private var values:[Double] {full.compactMap(\.value)}
    private var runs:[CPULoadRun] {MetricWarningBands.runs(full,kind:MetricWarningBands.kind(commonID:initial.id),enabled:warningsEnabled,budget:240,hourly:range.isHourly)}
    private var end:Date {history.end}
    private var start:Date {range.start(first:full.firstReadingDate,end:end)}
    private var scale:ClosedRange<Double> {sensorTrendScale(full,kind:initial.kind)}
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:5) {
                    Text(title).font(AppTypography.title)
                    Text(L(initial.explanation)).font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:16)
                SensorExplanation(reading:initial)
                Button(L("完成")){presentationMode.wrappedValue.dismiss()}.keyboardShortcut(.cancelAction)
            }
            if reading?.value==nil && !values.isEmpty {
                Text(L("当前读数暂时中断，以下为已有历史采样。")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    Text(L("趋势图")).font(AppTypography.section)
                    Text(initial.kind.unit).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                    Spacer()
                    SensorTrendRangePicker(range:$range)
                }
                if values.isEmpty {
                    Text(L("暂不可用")).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                } else {
                    StatisticsSplit(width:148) {
                        if let value=reading?.value {
                            StatisticHeadline(title:L("当前读数"),value:sensorNumber(value,kind:initial.kind),unit:initial.kind.unit)
                        }
                        RangeStatistics(values:values,format:{sensorValueText($0,kind:initial.kind)})
                    } chart:{
                        trendChart
                    }
                    HStack {
                        if let hovered {
                            if range.isHourly {Text(hovered.date,style:.date)}
                            Text(hovered.date,style:.time)
                            Text(sensorValueText(hovered.value,kind:initial.kind)).foregroundColor(.primary)
                        } else {Text(L("悬停或点击查看读数"))}
                        Spacer()
                        Text(range.periodText(first:full.firstReadingDate,last:full.lastReadingDate))
                    }.font(AppTypography.caption).appMonospacedDigit().foregroundColor(Palette.secondaryText).frame(height:18)
                }
            }.padding(16).modifier(NeutralPanelSurface())
            Text(L(range.isHourly
                   ? "图中显示小时均值，本机最多保留 30 天。"
                   : "最近 30 分钟显示本次运行的采样，1 小时及以上显示本地保存的小时均值。"))
                .font(AppTypography.caption).foregroundColor(Palette.secondaryText)
        }.padding(24).frame(width:620).background(Palette.canvas)
            .onChange(of:range){_ in hovered=nil}
    }
    @ViewBuilder private var trendChart:some View {
        MetricPlotView(series:MetricPlotView.metricSeries(runs,normal:MonitorAppearance.sensorColor(initial.kind),filled:true),xRange:start.timeIntervalSince1970...end.timeIntervalSince1970,yRange:scale,axes:true,xLabel:MetricPlotView.timeLabel(span:end.timeIntervalSince(start)),selection:hovered.flatMap{point in point.value.map{.init(x:point.date.timeIntervalSince1970,y:$0)}},selectionColor:MonitorAppearance.sensorColor(initial.kind),onInspect:{value in
            hovered=value.flatMap{MetricPlot.nearest(full,to:Date(timeIntervalSince1970:$0),maximumDistance:range.inspectionDistance(15))}
        }).frame(height:160).accessibilityElement(children:.ignore).accessibilityLabel(title+" · "+L("趋势图"))

    }
}
