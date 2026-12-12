import SwiftUI
import ThermalCore

@MainActor final class LiveReadings:ObservableObject {
    private(set) var snapshot:Snapshot?
    private(set) var telemetry:SystemTelemetry?
    private(set) var network:NetworkSpeed?
    func update(_ value:Snapshot,network:NetworkSpeed?=nil,publish:Bool) {
        if publish {objectWillChange.send()};snapshot=value;self.network=network
    }
    func update(_ value:SystemTelemetry,publish:Bool) {
        if publish {objectWillChange.send()};telemetry=value
    }
    func value(_ kind:MetricKind)->Double? {
        if let sensor=kind.sensor {return snapshot?.temperature(sensor)}
        switch kind {
        case .cpuUsage:return snapshot?.cpuUsage.flatMap{$0<=100 ? $0:nil}
        case .download:return network?.download
        case .upload:return network?.upload
        case .memory:return telemetry?.memoryPercent.flatMap{$0<=100 ? $0:nil}
        case .battery:return telemetry?.batteryPercent.flatMap{$0<=100 ? $0:nil}
        case .fan:return snapshot?.fans.compactMap(\.rpm).max()
        default:return nil
        }
    }
    func resumeVisualUpdates(){objectWillChange.send()}
}
struct LiveAuxiliary:View {
    @ObservedObject var readings:LiveReadings
    var body:some View {
        HStack(spacing:16) {
            Label("GPU "+valueText(readings.snapshot?.temperature(.gpu))+"°C",systemImage:AppSymbols.resolve("display"))
            Label(L("存储 ")+valueText(readings.snapshot?.temperature(.storage))+"°C",systemImage:AppSymbols.resolve("internaldrive"))
            Spacer();Label(valueText(readings.telemetry?.batteryPercent)+"%",systemImage:AppSymbols.resolve("battery.75percent"))
        }.font(.system(size:11)).foregroundColor(.secondary).padding(.horizontal,4)
    }
}
struct LiveThermalDetails:View {
    @ObservedObject var readings:LiveReadings
    var body:some View {if let sample=readings.snapshot {ThermalStatusCard(sample:sample)}}
}
struct MenuLivePreview:View {
    @ObservedObject var readings:LiveReadings
    let items:[MenuMetric]
    let style:String
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false) {
        HStack(spacing:14) {
            ForEach(items) {metric in
                HStack(spacing:4) {
                    if style != "values" {Image(systemName:AppSymbols.resolve(metric.symbol))}
                    if style != "icons" {Text(value(metric)).appMonospacedDigit()}
                }.help(metric.title)
            }
        }.font(.system(size:12,weight:.medium)).fixedSize(horizontal:true,vertical:false).padding(.horizontal,10).frame(minHeight:32)
        }.frame(height:32).appBackground(.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:8))
    }
    func value(_ metric:MenuMetric)->String {
        metric.value(readings)+(metric == .fan ? " rpm":"")
    }
}
