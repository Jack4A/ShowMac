import SwiftUI
import ThermalCore

/// Reject cached telemetry across a power-source switch. A plugged-in
/// battery may still supply net current when the adapter cannot meet demand.
struct BatteryPowerFlow {
    private var previousAC:Bool?
    private var changedAt:Date?
    private(set) var charging:Double?
    private(set) var discharging:Double?
    private(set) var date:Date = .distantPast

    mutating func update(_ sample:Snapshot,telemetry:SystemTelemetry?) {
        if let ac=sample.acPower {
            if let previousAC,previousAC != ac {changedAt=sample.date}
            previousAC=ac
        }
        charging=nil
        discharging=nil
        date=sample.date
        guard let telemetry,abs(sample.date.timeIntervalSince(telemetry.date))<=35,
              telemetry.date >= (changedAt ?? .distantPast),
              let watts=telemetry.batteryWatts,watts.isFinite,abs(watts)<=10000 else{return}
        date=telemetry.date
        if telemetry.charging == true, sample.acPower != false, watts>0 {
            charging=watts
        } else if telemetry.charging != true, watts<0 || (watts==0 && sample.acPower==false) {
            discharging=abs(watts)
        }
    }
}

/// The inventory is shared by history, the menu bar and any open sensor views.
/// Fan readbacks can change the values without advancing the sample date.
struct SensorInventorySnapshot {
    let rows:[HardwareSensorReading]
    let common:[CommonSensorReading]
    init(_ sample:Snapshot) {
        rows=SensorInventory.readings(sample)
        common=SensorCatalog.common(rows,platform:.current)
    }
}

@MainActor final class LiveReadings:ObservableObject {
    private var inventory:SensorInventorySnapshot?
    var sensors:SensorInventorySnapshot? {
        if let inventory {return inventory}
        inventory=snapshot.map(SensorInventorySnapshot.init)
        return inventory
    }
    private var flow=BatteryPowerFlow()
    private var runtimeEstimator=BatteryRuntimeEstimator()
    private var preSleepTelemetry:Date?
    var batteryRuntime:BatteryRuntime? {runtimeEstimator.runtime}
    private(set) var snapshot:Snapshot?
    private(set) var telemetry:SystemTelemetry?
    private(set) var network:NetworkSpeed?
    func update(_ value:Snapshot,network:NetworkSpeed?=nil,publish:Bool) {
        if publish {objectWillChange.send()};snapshot=value;self.network=network
        inventory=nil
        flow.update(value,telemetry:telemetry)
        updateBatteryRuntime(value)
    }
    func resetBatteryRuntime() {
        runtimeEstimator=BatteryRuntimeEstimator()
        preSleepTelemetry=telemetry?.date
    }
    private func updateBatteryRuntime(_ sample:Snapshot) {
        guard sample.acPower==false,telemetry?.charging != true else {runtimeEstimator=BatteryRuntimeEstimator();return}
        // Erhai reports a synchronized pack charge, voltage and signed current on
        // every hardware tick. Elsewhere use the slower, source-checked battery feed.
        func sensor(_ key:String,_ kind:HardwareSensorKind)->Double? {
            sample.additionalSensors?.first{$0.key==key && $0.kind==kind}?.value
        }
        if let charge=sensor("QB0Q",.capacity),let net=sensor("PB0Q",.power) {
            let energy=BatteryRuntimeEstimator.wattHours(milliampHours:charge,volts:sensor("VB0Q",.voltage))
            runtimeEstimator.record(dischargingWatts: -net,remainingWh:energy,at:sample.date)
        } else if flow.date != preSleepTelemetry {
            runtimeEstimator.record(dischargingWatts:flow.discharging,remainingWh:telemetry?.batteryWattHours,at:flow.date)
        }
    }
    func update(_ value:SystemTelemetry,publish:Bool) {
        if publish {objectWillChange.send()};telemetry=value
        if let snapshot {flow.update(snapshot,telemetry:value)}
    }
    func value(_ kind:MetricKind)->Double? {
        if let sensor=kind.sensor {return snapshot?.temperature(sensor)}
        switch kind {
        case .power:return snapshot?.systemWatts
        case .chargingPower:return flow.charging
        case .dischargingPower:return flow.discharging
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
