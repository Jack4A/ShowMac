import Foundation
import ThermalCore
import CSMC

final class SensorInventoryTests {
    private func decode(_ type:UInt32,_ bytes:[UInt8],size:UInt32=2)->Double {
        var value=TSValue();value.type=type;value.size=size
        withUnsafeMutableBytes(of:&value.bytes) {buffer in
            for (index,byte) in bytes.enumerated() {buffer[index]=byte}
        }
        return ts_decode(&value)
    }
    func testRegistryLimitsRejectInvalidNumbers() {
        typealias Backend=IORegistryThermalBackend
        for bad in [Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude, Double(Int.max), -1, -0.1] {
            expectNil(Backend.speedLimit(bad))
            expectNil(Backend.warningLevel(bad))
        }
        expectNil(Backend.speedLimit(100.1))
        expectNil(Backend.warningLevel(5.5))
        expectEqual(Backend.speedLimit(0),0)
        expectEqual(Backend.speedLimit(72.6),73)
        expectEqual(Backend.speedLimit(100),100)
        expectEqual(Backend.warningLevel(110),110)
    }
    func testSensorArchiveFiltersPartialHours() throws {
        let t=Date(timeIntervalSince1970:1_800_000_000)
        var history=HourlySensors()
        func values(_ h:HourlySensors) -> [Double] {
            h.points(for:"cpu",minutes:60,ending:t.addingTimeInterval(6900)).compactMap(\.value)
        }
        history.record(value:95,at:t.addingTimeInterval(60),id:"cpu")
        history.record(value:44,at:t.addingTimeInterval(6800),id:"cpu")
        expectEqual(values(history),[44])
        history.record(value:50,at:t.addingTimeInterval(3300),id:"cpu")
        history.record(value:52,at:t.addingTimeInterval(3305),id:"cpu")
        history.record(value:60,at:t.addingTimeInterval(3400),id:"cpu")
        history.record(value:99,at:t.addingTimeInterval(6950),id:"cpu")
        let data=try JSONEncoder().encode(history.archive)
        let restored=try HourlySensors(archive:JSONDecoder().decode(HourlySensors.Archive.self,from:data))
        expectEqual(values(restored),[54,44])
        let recent=restored.points(for:"cpu",minutes:60,ending:t.addingTimeInterval(6900)).filter{$0.value != nil}
        expectEqual(recent.map(\.date),[t.addingTimeInterval(3300),t.addingTimeInterval(3600)])
        var pruned=restored
        pruned.prune(now:t.addingTimeInterval(24*3600))
        expectEqual(pruned.points(for:"cpu",minutes:1440,ending:t.addingTimeInterval(24*3600+3300)).compactMap(\.value),[71.5])
        let old=Data(#"{"version":1,"series":{"cpu":[{"hour":500000,"mean":95,"min":95,"max":95,"count":1}]}}"#.utf8)
        let legacy=try HourlySensors(archive:JSONDecoder().decode(HourlySensors.Archive.self,from:old))
        expectEqual(values(legacy),[])
        expectEqual(legacy.points(for:"cpu",minutes:120,ending:t.addingTimeInterval(6900)).compactMap(\.value),[95])
    }
    func testSensorArchiveUsesPerSampleMaxima() throws {
        let t=Date(timeIntervalSince1970:1_800_000_000)
        var history=HourlySensors()
        for (offset,a,b) in [(0,60,40),(5,50,80),(7200,40,55)] {
            let snapshot=Snapshot(date:t.addingTimeInterval(Double(offset)),cpuUsage:nil,sensors:[
                .init(key:"TC0Q",label:"A",celsius:Double(a)),.init(key:"TC1Q",label:"B",celsius:Double(b))],
                fans:[.init(id:0,rpm:0,minimum:0,maximum:5000,manual:false,controllable:true)],
                speedLimit:nil,schedulerLimit:nil,availableCPUs:nil,totalCPUs:8,thermalState:0,
                thermalWarning:nil,turbo:.unsupported,acPower:true,lowPower:false,smcAvailable:true,
                additionalSensors:[.init(key:"PSTR",label:"PSTR",kind:.power,value:0)])
            history.record(snapshot)
        }
        let archive=try HourlySensors(archive:history.archive)
        let end=t.addingTimeInterval(7300)
        let cpu=archive.points(for:"common:temperature:cpu",minutes:1440,ending:end).filter{$0.value != nil}
        expectEqual(cpu.compactMap{ $0.value },[70,55])
        expectNotEqual(cpu.first?.segment,cpu.last?.segment)
        expectEqual(archive.points(for:"fan:F0Ac",minutes:1440,ending:end).compactMap{ $0.value },[0,0])
        expectEqual(archive.points(for:"power:PSTR",minutes:1440,ending:end).compactMap{ $0.value },[0,0])
        expectEqual(archive.points(for:"temperature:TC0Q",minutes:1440,ending:end).compactMap{ $0.value },[55,40])
        expectTrue(archive.points(for:"temperature:TC0Q",minutes:60,ending:end).allSatisfy{
            $0.date>=end.addingTimeInterval(-3600) && $0.date<=end
        })
    }

    func testIndependentPowerFallbacks() {
        var power=BatteryPowerFallback()
        power.systemWatts=23;power.inputWatts=27;power.inputVolts=9;power.inputAmps=3
        var reads=0
        var rows=[HardwareSensorReading(key:"PSTR",label:"System",kind:.power,value:0),
                  HardwareSensorReading(key:"VD0R",label:"Voltage",kind:.voltage,value:nil)]
        AppleSmartBatteryPower.fillMissingRails(&rows) {reads+=1;return power}
        expectEqual(rows.count,4)
        expectEqual(rows.map{$0.value},[0,9,27,3])
        AppleSmartBatteryPower.fillMissingRails(&rows) {reads+=1;return power}
        expectEqual(reads,1)
        rows[0]=HardwareSensorReading(key:"PSTR",label:"System",kind:.power,value:nil)
        AppleSmartBatteryPower.fillMissingRails(&rows) {power}
        expectEqual(rows.count,4)
        expectEqual(rows.first?.value,23)
    }

    func testPlatformPowerAndHistory() throws {
        var sampler=PlatformSampler()
        var power:[String:Any]=["TelemetryValid":true,"PackVoltageUV":4_000_000,
            "NetChargeCurrentUA":NSNumber(value:UInt64(bitPattern:-1_500_000)),
            "PackChargeCounterUAH":0,"PackCapacityHundredthPercent":6723,
            "AdapterContractKnown":true,"ExternalOnline":1,"USBConnected":true,
            "ContractMillivolts":9000,"ContractMilliamps":3000]
        let battery:[String:Any]=["BatteryData":["FullChargeCapacity":12343],"IsCharging":false,
            "ExternalConnected":false,"AvgTimeToEmpty":65535,"AvgTimeToFull":32]
        let readings=sampler.decode(["ErhaiPower":power,"AppleSmartBattery":battery],uptime:10)
        let values=Dictionary(uniqueKeysWithValues:readings.map{($0.key,$0.value!)})
        expectEqual(values["IB0Q"],-1.5)
        expectEqual(values["PB0Q"],-6)
        expectEqual(values["QB0Q"],0)
        expectEqual(values["QB0F"],12343)
        expectEqual(values["SB0Q"],67.23)
        expectEqual(values["PU0Q"],27)
        expectNil(values["PSTR"])
        expectNil(values["RB0E"])
        expectNil(values["RB0F"])
        var history=HourlySensors()
        let date=Date()
        for reading in readings {
            expectTrue(SensorCatalog.meaning(reading,platform:.generic) != nil)
            history.record(value:reading.value,at:date,id:reading.id)
        }
        let restored=try HourlySensors(archive:history.archive)
        expectEqual(restored.archive.series["power:PB0Q"]?.first?.mean,-6)
        expectEqual(restored.archive.series["percentage:SB0Q"]?.first?.mean,67.23)
        power["USBConnected"]=false
        power["PackCapacityHundredthPercent"]=10001
        power["NetChargeCurrentUA"]=false
        let unplugged=sampler.decode(["ErhaiPower":power],uptime:12)
        expectTrue(unplugged.allSatisfy{!["SB0Q","IB0Q","PB0Q","PU0Q","IU0Q","VU0Q"].contains($0.key)})
        power["TelemetryValid"]=false
        expectTrue(sampler.decode(["ErhaiPower":power],uptime:15).isEmpty)
    }

    func testPlatformDisplayAndAccessories() {
        var sampler=PlatformSampler()
        func display(_ frames:Int,_ time:Double)->[String:Double] {
            let readings=sampler.decode(["NativeGopDisplay":["frames-shown":frames],
                "Sm8750Dpu":["sm8750-display-scanout":true,"sm8750-dpu-refresh-mhz":119872],
                "ErhaiBacklight":["erhai-backlight-applied":true,
                    "IODisplayParameters":["BrightnessMilliNits":["value":204980]]]],uptime:time)
            return Dictionary(uniqueKeysWithValues:readings.map{($0.key,$0.value!)})
        }
        let first=display(5,10)
        expectNil(first["FD0Q"])
        expectEqual(first["RD0Q"],119.872)
        expectEqual(first["LD0Q"],204.98)
        expectEqual(display(95,12)["FD0Q"],45)
        expectEqual(display(95,14)["FD0Q"],0)
        expectNil(display(1,16)["FD0Q"])
        expectNil(display(100,50)["FD0Q"])
        func accessories(_ active:Bool)->[String:Double] {
            let readings=sampler.decode(["ErhaiPenCharger":["PenCharger":["Ready":true,"Attached":active,
                "Charging":true,"TxVoltageMV":5000,"TxCurrentMA":120]],
                "ErhaiPump":["PumpSession":["Ready":true,"Faulted":!active,"Delivering":true,"VbusMV":9000]],
                "ErhaiKeyboard":["erhai-keyboard-hall":active ? 1:0]],uptime:55)
            return Dictionary(uniqueKeysWithValues:readings.map{($0.key,$0.value!)})
        }
        expectEqual(accessories(false),["HK0Q":0])
        expectEqual(accessories(true),["HK0Q":1,"VP0Q":9,"IS0Q":0.12,"VS0Q":5,"PS0Q":0.6])
    }

    func testAdrenoClockRangeAndMemory() {
        let text="GPU RUN 832M b17\nDCVS 160-1100 t0\u{0}MEM 804 of 11520 MiB"
        let gpu=IORegistrySensors.parseAdreno(Data(text.utf8))
        expectEqual(gpu.current,832)
        expectEqual(gpu.dvfsMin,160)
        expectEqual(gpu.dvfsMax,1100)
        expectEqual(gpu.memoryMB,804)
        expectEqual(gpu.poolMB,11520)
        let legacy=IORegistrySensors.parseAdreno(Data("MEM pool 0 used 0 vm 3217 fw".utf8))
        expectNil(legacy.poolMB)
        expectEqual(legacy.memoryMB,3217)
        let invalid=IORegistrySensors.parseAdreno(Data("MEM 1100 of 100 MiB\nDCVS 900-160".utf8))
        expectNil(invalid.poolMB)
        expectNil(invalid.memoryMB)
        expectNil(invalid.dvfsMin)
    }

    func testPhysicalFormatsAndMissingValues() {
        expectEqual(decode(0x66703838,[0x0c,0x80]),12.5) // fp88: voltage
        expectEqual(decode(0x73703561,[0xfa,0x00]),-1.5) // sp5a: signed current
        expectEqual(decode(0x73703738,[0x2a,0x80]),42.5)
        expectEqual(decode(0x66706532,[0x0f,0xa0]),1000)
        expectTrue(decode(0x66703939,[0,1]).isNaN)
        expectTrue(decode(0x66703838,[0,1],size:1).isNaN)
        expectNil(HardwareSensorKind.smcKind(key:"PSTR",type:0x75693820,size:1))
        expectNil(HardwareSensorKind.smcKind(key:"F0Tg",type:0x666c7420,size:4))
        expectEqual(HardwareSensorKind.smcKind(key:"VC0C",type:0x66703838,size:2),.voltage)
        expectEqual(HardwareSensorKind.current.valid(-1.5),-1.5)
        expectEqual(HardwareSensorKind.power.valid(0),0)
        expectNil(HardwareSensorKind.voltage.valid(-1))
        expectNil(HardwareSensorKind.temperature.valid(0))
        expectNil(HardwareSensorKind.power.valid(.infinity))
    }
    func testCompleteInventoryAndBackwardCompatibility() throws {
        let base=CurveTests().snapshot(55)
        let sensors=(0..<160).map {SensorReading(key:String(format:"T%03d",$0),label:"探头",celsius:40+Double($0%20))}
        let extra=[HardwareSensorReading(key:"PC0C",label:"PC0C",kind:.power,value:0),HardwareSensorReading(key:"IC0C",label:"IC0C",kind:.current,value:-1.5),HardwareSensorReading(key:"VC0C",label:"VC0C",kind:.voltage,value:nil),HardwareSensorReading(key:"T999",label:"T999",kind:.temperature,value:nil)]
        let sample=Snapshot(date:base.date,cpuUsage:base.cpuUsage,sensors:sensors,fans:base.fans,speedLimit:100,schedulerLimit:100,availableCPUs:10,totalCPUs:10,thermalState:0,thermalWarning:nil,turbo:.unsupported,acPower:true,lowPower:false,smcAvailable:true,additionalSensors:extra)
        let rows=SensorInventory.readings(sample)
        expectEqual(rows.count,164+base.fans.count)
        expectEqual(rows.filter{$0.kind == .temperature}.count,161)
        expectEqual(rows.first{$0.key=="PC0C"}?.value,0)
        expectNil(rows.first{$0.key=="VC0C"}?.value)
        let data=try JSONEncoder().encode(sample)
        let restored=try JSONDecoder().decode(Snapshot.self,from:data)
        expectEqual(SensorInventory.readings(restored).count,rows.count)
        var legacy=try JSONSerialization.jsonObject(with:data) as! [String:Any]
        legacy.removeValue(forKey:"additionalSensors")
        let old=try JSONDecoder().decode(Snapshot.self,from:JSONSerialization.data(withJSONObject:legacy))
        expectNil(old.additionalSensors)
        expectEqual(old.sensors.count,160)
        expectEqual(old.cpuTemperature,sample.cpuTemperature)
    }
}
