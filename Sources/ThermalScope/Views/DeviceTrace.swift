import SwiftUI
import ThermalCore

/// Leave gaps between sampling sessions, including after the device view has been hidden.
func devicePoints(_ samples:[DeviceMetrics],_ key:KeyPath<DeviceMetrics,Double?>)->[MetricPoint] {
    var last:Date?,segment=0
    return samples.compactMap {item in
        guard let value=item[keyPath:key] else{segment+=1;return nil}
        if let last,item.date.timeIntervalSince(last)>6 {segment+=1}
        last=item.date
        return MetricPoint(date:item.date,value:value,segment:segment)
    }
}

struct DeviceTrace:View {
    let title:String
    let symbol:String
    let points:[MetricPoint]
    let end:Date
    let current:Double
    var kind:MetricKind?=nil
    var seconds:Double=120
    var rate=false
    var height:CGFloat=92
    var action:(()->Void)?=nil
    @AppStorage("menuCPUWarnings") private var warnings=true
    @State private var inspected:Double?

    var body:some View {
        let isRate=rate || kind?.isNetwork==true
        let limit=points.compactMap(\.value).max() ?? current
        let scale=NetworkRateFormat.scale(for:max(limit,current))
        let factor=isRate ? scale.divisor:1
        let upper=isRate ? max(1,limit/factor*1.08):(kind?.fixedUpper ?? 100)
        let bands=MetricWarningBands.runs(points,kind:kind,enabled:warnings)
        let last=end.timeIntervalSince1970
        let first=last-seconds
        let selected=inspected.flatMap{ElectricityPowerHistory.nearest(in:Dictionary(grouping:points.filter{$0.value != nil},by:\.segment),
                                                                        at:Date(timeIntervalSince1970:$0),pointTolerance:1)}
        let value=selected?.value ?? current
        let accent=kind.map(MonitorAppearance.color) ?? Palette.graphite
        let tone=MetricWarningBands.current(value,points:points,at:selected?.date ?? end,kind:kind,enabled:warnings).readingColor()
        let displayRate=isRate ? (value>0 && value/factor<0.005 ? "<0.01":ElectricityFormat.number(value/factor,maximum:2)):""
        let label=isRate ? displayRate+" "+scale.unit:
            ElectricityFormat.number(value,maximum:kind == .fan ? 0:1)+(kind?.unit ?? "%")
        let range=MetricPlot.scale(points.compactMap(\.value).map{$0/factor},automatic:kind?.sensor != nil || kind == .fan,upper:upper)
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:6) {
                if let action {
                    Button(action:action) {
                        HStack(spacing:6) {ToolSection(title:title,symbol:symbol,tint:accent);OverviewChevron()}
                    }.buttonStyle(OverviewButtonStyle())
                } else {ToolSection(title:title,symbol:symbol,tint:accent)}
                Spacer(minLength:2)
                if let selected {Text(MetricPlotView.clock(selected.date)).font(AppTypography.number(10)).foregroundColor(Palette.secondaryText)}
                Text(label).font(AppTypography.number(16,weight:.semibold)).foregroundColor(tone).lineLimit(1).minimumScaleFactor(0.76)
            }.frame(minHeight:22)
            MetricPlotView(series:MetricPlotView.metricSeries(bands,normal:accent,filled:true,divisor:factor),
                           xRange:first...last,yRange:range,axes:true,xTicks:[first,(first+last)/2,last],
                           xLabel:MetricPlotView.timeLabel(span:seconds),
                           selection:selected.flatMap{p in p.value.map{.init(x:p.date.timeIntervalSince1970,y:$0/factor)}},
                           selectionColor:tone,onInspect:{inspected=$0})
                .frame(height:height).accessibilityLabel(L(title)).accessibilityValue(label)
        }.frame(minWidth:0,maxWidth:.infinity).subtlePanel(padding:16).onDisappear{inspected=nil}
    }
}

struct DeviceCores:View {
    let values:[Double?]
    var height:CGFloat=66
    var body:some View {
        let columns=values.count<=12 ? max(1,values.count):min(12,(values.count+1)/2)
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:7),count:columns),spacing:10) {
            ForEach(values.indices,id:\.self) {index in
                let value=values[index]
                let text=value.map{String(format:"%.0f%%",$0)} ?? "—"
                let shape=RoundedRectangle(cornerRadius:5,style:.continuous)
                VStack(spacing:6) {
                    ZStack(alignment:.bottom) {
                        shape.fill(Palette.inset)
                        if let value {
                            shape.fill(LinearGradient(gradient:Gradient(colors:[MonitorAppearance.color(.cpuUsage).opacity(0.68),MonitorAppearance.color(.cpuUsage)]),
                                                      startPoint:.top,endPoint:.bottom))
                                .frame(height:height*CGFloat(max(0,min(100,value)))/100)
                        }
                    }.frame(height:height)
                    Text(text).font(AppTypography.number(11)).lineLimit(1).minimumScaleFactor(0.74)
                }.help("CPU \(index+1) · "+text).accessibilityElement(children:.ignore)
                    .accessibilityLabel("CPU \(index+1)").accessibilityValue(text)
            }
        }
    }
}
