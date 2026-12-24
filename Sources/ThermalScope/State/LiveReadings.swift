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
        case .power:return snapshot?.systemWatts
        case .chargingPower:
            guard let telemetry,telemetry.charging == true,let w=telemetry.batteryWatts,w>0 else{return nil}
            return w
        case .dischargingPower:
            guard let telemetry,telemetry.charging != true,let w=telemetry.batteryWatts,w<0 else{return nil}
            return -w
        case .gpuClock:
            return snapshot?.additionalSensors?.first{$0.key=="CG0Q" && $0.kind == .frequency}?.value
        case .gpuMemory:
            return snapshot?.additionalSensors?.first{$0.key=="CG0V" && $0.kind == .memory}?.value
        case .cpuUsage:return snapshot?.cpuUsage.flatMap{$0<=100 ? $0:nil}
        case .download:return network?.download
        case .upload:return network?.upload
        case .memory:return telemetry?.memoryPercent.flatMap{$0<=100 ? $0:nil}
        case .battery:return telemetry?.batteryPercent.flatMap{$0<=100 ? $0:nil}
        case .fan:return snapshot?.fans.compactMap(\.rpm).max()
        default:return nil
        }
    }
    var thermalMetrics:[MetricKind] {
        [MetricKind.cpuTemperature,.fan,.gpuTemperature,.storageTemperature].filter{value($0) != nil}
    }
    func resumeVisualUpdates(){objectWillChange.send()}
}
extension Snapshot {
    /// PSTR reports the whole device. Input power and individual rails are separate readings.
    var systemWatts:Double? {
        guard let value=additionalSensors?.first(where:{$0.key=="PSTR" && $0.kind == .power})?.value,
              value.isFinite,(0...10000).contains(value) else{return nil}
        return value
    }
    var needsStatusDetails:Bool {limited || (1...3).contains(thermalState)}
}

struct LiveThermalDetails:View {
    @ObservedObject var readings:LiveReadings
    var body:some View {
        if let sample=readings.snapshot,sample.needsStatusDetails {
            AppDisclosureGroup(L("状态详情")) {
                ThermalStatusCard(sample:sample).padding(.top,12)
            }.accessibilityIdentifier("thermalStatusDetails")
        }
    }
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
