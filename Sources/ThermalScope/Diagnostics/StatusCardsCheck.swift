import AppKit
import SwiftUI
import ThermalCore

@MainActor enum StatusCardsCheck {
    static func run() {
        guard CommandLine.arguments.contains("--ui-check") else{print("Use --status-cards-check --ui-check.");exit(2)}
        _=NSApplication.shared
        do {
            func require(_ condition:Bool,_ message:String)throws {if !condition {throw ScopeError.message(message)}}
            func preferences()->NSDictionary {NSDictionary(dictionary:UserDefaults.standard.persistentDomain(forName:Bundle.main.bundleIdentifier ?? "local.jack.ThermalScope") ?? [:])}
            let before=preferences(),model=AppModel(),base=Date(timeIntervalSince1970:50_000)
            try require(TurboSettingsRow.allowed(.driverNotLoaded)==true && TurboSettingsRow.allowed(.disabledDriverLoaded)==false,"Turbo toggle inverted confirmed extension state")
            try require(TurboSettingsRow.allowed(.unknown)==nil && TurboSettingsRow.allowed(.unsupported)==nil && TurboSettingsRow.allowed(nil)==nil,"Unknown/unsupported Turbo state became a confirmed choice")
            defer {model.shutdown()}
            let menu=model.effectiveMenuComponents,spacing=model.menuSpacing
            func sample(_ seconds:Double,missing:Bool=false,powerKey:String="PSTR",watts:Double = -2.125)->Snapshot {
                Snapshot(date:base.addingTimeInterval(seconds),cpuUsage:0,sensors:[SensorReading(key:"TC0P",label:"CPU",celsius:81)],
                    fans:[FanReading(id:0,rpm:0,minimum:0,maximum:6000,manual:false,controllable:true)],speedLimit:100,schedulerLimit:100,availableCPUs:4,totalCPUs:4,thermalState:0,thermalWarning:nil,turbo:.unsupported,acPower:true,lowPower:false,smcAvailable:true,
                    additionalSensors:missing ? []:[HardwareSensorReading(key:powerKey,label:powerKey,kind:.power,value:watts),HardwareSensorReading(key:"ID0R",label:"ID0R",kind:.current,value:-1.25),HardwareSensorReading(key:"VD0R",label:"VD0R",kind:.voltage,value:12.125)])
            }
            let batteryHistory=MetricHistoryStore()
            for (seconds,watts) in [(0,12),(25,8),(50,14),(75,-4),(100,-7),(125,5),(175,11)] {
                let snapshot=sample(Double(seconds))
                let data=try JSONSerialization.data(withJSONObject:["date":snapshot.date.timeIntervalSinceReferenceDate,
                    "batteryWatts":watts,"charging":watts>0,"memoryTotal":16] as [String:Any])
                batteryHistory.record(snapshot,telemetry:try JSONDecoder().decode(SystemTelemetry.self,from:data),publish:false)
            }
            let charge=batteryHistory.points(.chargingPower,minutes:5).filter{$0.value != nil}
            let discharge=batteryHistory.points(.dischargingPower,minutes:5).filter{$0.value != nil}
            try require(charge.count==5 && charge[0].segment==charge[2].segment && charge[2].segment != charge[3].segment &&
                        charge[3].segment != charge[4].segment,"Charging curve lost continuity or bridged a gap")
            try require(discharge.count==2 && discharge[0].segment==discharge[1].segment,"Discharging curve broke into dots")
            let initial=sample(0)
            model.readings.update(initial,publish:false)
            for reading in SensorInventory.readings(initial) {
                let source=StatusCardSource.sensor(.hardware(reading))
                try require(source.value(model.readings)==reading.value && source.unit==reading.kind.unit,"A physical source lost value/unit: "+reading.id)
            }
            let json="{\"date\":\(base.timeIntervalSinceReferenceDate),\"batteryPercent\":65,\"memoryUsed\":8,\"memoryTotal\":16}"
            let telemetry=try JSONDecoder().decode(SystemTelemetry.self,from:Data(json.utf8))
            model.readings.update(telemetry,publish:false)
            model.statusPanel=StatusPanelConfiguration()
            let savedCards=model.statusPanel.cards
            let downloadCard=StatusCardSource.metric(.download)
            let candidate=model.projectedStatusCards(downloadCard.id,on:savedCards[0])
            try require(candidate==[downloadCard]+savedCards && model.statusPanel.cards==savedCards,
                        "Hovering a new card altered the saved layout")
            try require(model.placeStatusCard(downloadCard.id,on:savedCards[0]) && model.statusPanel.cards.first==downloadCard,
                        "Dropping a new card did not insert at the indicated position")
            try require(model.placeStatusCard(downloadCard.id,on:savedCards.last) && model.statusPanel.cards==savedCards+[downloadCard],
                        "Dragging a card towards the end lost its destination")
            try require(!model.placeStatusCard("invalid",on:nil) && !model.placeStatusCard(downloadCard.id,on:downloadCard),
                        "Stale or duplicate card unexpectedly changed the preview")
            model.statusPanel.cards=savedCards
            try require(model.showsStatusTokenSummary,"Token summary must be available without a menu bar pin")
            try require(model.statusPanel.cards.count==5 && Set(model.statusPanel.cards.map(\.id)).count==5 && model.statusPanel.cards.contains(.metric(.power)),"Default cards missing/duplicated")
            try require(StatusCardSource.metric(.memory).value(model.readings)==50 && StatusCardSource.metric(.battery).value(model.readings)==65,"Telemetry cards reused CPU usage")
            try require(StatusCardSource.metric(.cpuUsage).value(model.readings)==0 && StatusCardSource.metric(.fan).value(model.readings)==0,"Zero reading became unavailable")
            try require(initial.systemWatts==nil && model.readings.value(.power)==nil,"Negative rail used as whole-device watts")
            try require(sample(0,powerKey:"PDTR",watts:90).systemWatts==nil,"DC input substituted for whole-device power")
            let probe=LiveReadings()
            for watts in [0.0,27.8] {
                let device=sample(0,watts:watts)
                probe.update(device,publish:false)
                let expected=String(format:"%.1f W",watts)
                try require(MenuMetric.power.value(probe)==expected && StatusCardSource.metric(.power).displayText(probe.value(.power))==expected,"Power measurements differ between menu and popover")
            }
            let download=StatusCardSource.metric(.download),upload=StatusCardSource.metric(.upload)
            let original=model.statusPanel
            try require(model.addStatusCard(download) && model.addStatusCard(upload),"Network cards failed to insert")
            let networkSettings=StatusPanelConfiguration.decode(try JSONEncoder().encode(model.statusPanel))
            try require(networkSettings==model.statusPanel && download.destination=="download" && upload.destination=="upload","Network card settings or navigation lost")
            model.statusPanel=original
            let speed=NetworkSpeed(download:6_200_000,upload:384_000)
            var widths=Set<CGFloat>(),pairedWidths=Set<CGFloat>()
            for (seconds,rate) in [(0.0,speed),(5,nil),(10,NetworkSpeed(download:0,upload:1_500_000_000))] {
                let reading=sample(seconds-15)
                model.readings.update(reading,network:rate,publish:false)
                model.metricHistory.record(reading,telemetry:nil,network:rate,publish:false)
                let down=MenuBarAppearanceRenderer.tile(component:.template(metric:.download,style:.iconValue),model:model)
                let up=MenuBarAppearanceRenderer.tile(component:.template(metric:.upload,style:.value),model:model)
                try require(down.number==rate?.download && up.number==rate?.upload,"Transfer directions or unavailable rates were mixed")
                try require(down.value==download.displayText(download.value(model.readings)) && up.value=="↑"+upload.displayText(upload.value(model.readings)),"Menu and popover speed labels differ")
                let image=MenuBarAppearanceRenderer.image(tiles:[down,up],ending:reading.date,spacing:4,graphWidth:44,background:false)
                widths.insert(image.size.width)
                try require(image.tiffRepresentation != nil && image.accessibilityDescription?.contains(up.value)==true,"Missing network menu image or accessible value")
                let pair=MenuBarAppearanceRenderer.tile(component:.template(metric:.network,style:.stacked),model:model)
                let expectedUp=upload.displayText(rate?.upload),expectedDown=download.displayText(rate?.download)
                try require(pair.networkRates?.upload==expectedUp && pair.networkRates?.download==expectedDown && pair.warningKind==nil && pair.points.isEmpty,"Combined speeds used the wrong direction, history or warning")
                let paired=MenuBarAppearanceRenderer.image(tiles:[pair],ending:reading.date,spacing:4,graphWidth:44,background:false)
                pairedWidths.insert(paired.size.width)
                try require(paired.isTemplate && paired.size.height==22 && paired.size.width<image.size.width && paired.accessibilityDescription==L("上传速度")+" "+expectedUp+", "+L("下载速度")+" "+expectedDown,"Combined speeds lost a direction, compact layout or template tint")
                guard let data=paired.tiffRepresentation,let pixels=NSBitmapImageRep(data:data) else{throw ScopeError.message("Combined speeds failed to draw")}
                for half in 0..<2 {
                    let rows=(pixels.pixelsHigh*half/2)..<(pixels.pixelsHigh*(half+1)/2)
                    let visible=rows.contains{y in (pixels.pixelsWide/3..<pixels.pixelsWide).contains{x in (pixels.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.2}}
                    try require(visible,"One row of the combined menu item is empty")
                }
            }
            try require(widths.count==1 && pairedWidths.count==1,"Network menu items moved during unit changes")
            try require(download.displayText(nil)=="—" && upload.displayText(0)=="0 B/s" && upload.displayText(0.3)=="<1 B/s","Unknown, idle and small rates must remain distinct")
            try require(download.displayText(speed.download)=="6.20 MB/s" && upload.displayText(speed.upload)=="384 KB/s" && download.displayText(999_999)=="1.00 MB/s" && upload.displayText(1_500_000_000)=="1.50 GB/s","Network unit conversion or rounding failed")
            let downloads=download.points(model,minutes:2)
            try require(downloads.map(\.value)==[speed.download,nil,0] && downloads.first?.segment != downloads.last?.segment && upload.points(model,minutes:2).first?.value==speed.upload,"Network history crossed a gap or reused the other direction")
            let power=StatusCardSource.sensor(MenuSensorReference(key:"PSTR",kind:.power)),current=StatusCardSource.sensor(MenuSensorReference(key:"ID0R",kind:.current))
            try require(model.addStatusCard(power) && model.addStatusCard(current),"Actual sensor could not be added")
            try require(!model.addStatusCard(power) && !model.addStatusCard(.sensor(MenuSensorReference(key:"NOPE",kind:.power))),"Duplicate/unavailable sensor accepted")
            try require(power.valueText(power.value(model.readings))=="-2.12" && current.valueText(current.value(model.readings))=="-1.250","Signed values or precision lost")
            try require(power.unit=="W" && current.unit=="A" && power.warningKind==nil,"Power/current units or temperature classification wrong")
            let drag=StatusCardDragController(model:model),originalCards=model.statusPanel.cards
            let first=originalCards.first!,last=originalCards.last!
            drag.begin(first.id)
            try require(drag.resolve("unrelated-external-file")==nil && !drag.remove("unrelated-external-file") && model.statusPanel.cards==originalCards,"External drag payload changed cards")
            drag.targetID=last.id;drag.end()
            try require(model.statusPanel.cards==originalCards && !drag.active,"Hover or cancelled drag edited cards")
            drag.begin(first.id)
            try require(drag.move(drag.token(first.id),before:last.id) && model.statusPanel.cards[model.statusPanel.cards.count-2]==first,"Drop did not commit card ordering")
            drag.end();model.statusPanel.cards=originalCards
            model.statusPanel.showTokenSummary=true;drag.begin(StatusCardDragController.tokenSummary)
            try require(drag.remove(drag.token(StatusCardDragController.tokenSummary)) && !model.showsStatusTokenSummary,"Token summary cannot be independently hidden")
            drag.end()
            let visibility=StatusPanelConfiguration.decode(try JSONEncoder().encode(model.statusPanel))
            try require(visibility.showTokenSummary==false,"Token summary visibility not retained")
            model.statusPanel.showTokenSummary=nil
            var legacy=try JSONSerialization.jsonObject(with:JSONEncoder().encode(model.statusPanel)) as! [String:Any];legacy.removeValue(forKey:"showTokenSummary")
            try require(StatusPanelConfiguration.decode(try JSONSerialization.data(withJSONObject:legacy)).cards==originalCards,"Legacy cards lost after adding visibility")
            let index=model.statusPanel.cards.firstIndex(of:power)!
            model.moveStatusCard(power,by:-1)
            try require(model.statusPanel.cards[index-1]==power,"Card order not updated")
            model.moveStatusCard(model.statusPanel.cards[0],by:-1)
            let saved=model.statusPanel
            try require(StatusPanelConfiguration.decode(try JSONEncoder().encode(saved))==saved,"Configuration lost source identity/order on reload")
            try require(StatusPanelConfiguration.decode(Data("broken".utf8))==StatusPanelConfiguration(),"Malformed storage has no fallback")
            var invalid=saved;invalid.cards=[power,power,.sensor(MenuSensorReference(key:"",kind:.power))]
            try require(StatusPanelConfiguration.decode(try JSONEncoder().encode(invalid)).cards==[power],"Stored invalid/duplicate sources accepted")
            invalid.cards=[]
            try require(!StatusPanelConfiguration.decode(try JSONEncoder().encode(invalid)).cards.isEmpty,"Empty storage made an unusable panel")
            for kind in MetricKind.allCases {_ = model.addStatusCard(.metric(kind))}
            try require(model.statusPanel.cards.count==StatusPanelConfiguration.limit && !model.addStatusCard(.metric(.battery)),"Card bound ignored")
            invalid.cards=MetricKind.allCases.map{.metric($0)}+[power,current]
            try require(StatusPanelConfiguration.decode(try JSONEncoder().encode(invalid)).cards.count==StatusPanelConfiguration.limit,"Stored oversized panel not bounded")
            model.statusPanel=saved
            let refs=model.retainedSensorReferences
            try require(refs.contains(power.sensor!) && Set(refs).isSuperset(of:menu.compactMap(\.sensor)),"Popover sensors displaced menu histories")
            for seconds in [0.0,5.0,180.0] {model.sensorHistory.record(sample(seconds),menuSensors:refs,publish:false)}
            try require(model.sensorHistory.points(for:power.sensor!,minutes:5).compactMap(\.value).count==3 && model.sensorHistory.menuPoints(for:power.sensor!).count==1,"Popover range truncated to the two-minute menu window")
            model.sensorHistory.record(sample(185,missing:true),menuSensors:refs,publish:false)
            model.readings.update(sample(185,missing:true),publish:false)
            try require(power.value(model.readings)==nil && power.valueText(nil)=="—","Missing physical sensor substituted a value")
            model.sensorHistory.record(sample(190),menuSensors:refs,publish:false)
            let points=model.sensorHistory.points(for:power.sensor!,minutes:5)
            try require(points.first?.segment != points.last?.segment && points.contains{$0.value==nil},"Missing samples reconnected a trend")
            model.removeStatusCard(power)
            if !menu.compactMap(\.sensor).contains(power.sensor!) {
                model.sensorHistory.record(sample(195),menuSensors:model.retainedSensorReferences,publish:false)
                try require(model.sensorHistory.points(for:power.sensor!,minutes:5).isEmpty,"Unselected physical sensor history retained")
            }
            func checkHitAreas(_ expected:[StatusCardSource],tokenDestinations:[String]=[])throws {
                var opened:[String]=[]
                let popup=StatusOverview(model:model,height:640,onNavigate:{opened.append($0)},onSettings:{},onActions:{},onResize:{_ in})
                try require(popup.visibleCards==expected,"Popover ordering changed or an unavailable sensor remained visible")
                let controller=NSHostingController(rootView:popup)
                let window=NSWindow(contentRect:NSRect(x:0,y:0,width:390,height:640),styleMask:.borderless,backing:.buffered,defer:false)
                window.contentViewController=controller
                defer {window.contentViewController=nil}
                controller.view.frame=NSRect(x:0,y:0,width:390,height:640)
                controller.view.layoutSubtreeIfNeeded()
                func descendants(_ view:NSView)->[NSView] {view.subviews.flatMap{[$0]+descendants($0)}}
                let surfaces=descendants(controller.view).compactMap{$0 as? StatusCardDragView}.filter{$0.cardID != nil}
                let summaryID=StatusCardDragController.tokenSummary
                let targets=surfaces.filter{$0.cardID==summaryID}.sorted {
                    $0.convert($0.bounds,to:nil).midY > $1.convert($1.bounds,to:nil).midY
                }
                try require(targets.count==tokenDestinations.count,"Wrong number of clickable Token sections")
                for target in targets {
                    let rect=target.convert(target.bounds,to:nil)
                    try require(rect.width>=300 && rect.height>=24,"Token link does not fill its row")
                    let center=NSPoint(x:rect.midX,y:rect.midY)
                    for type in [NSEvent.EventType.leftMouseDown,.leftMouseUp] {
                        guard let event=NSEvent.mouseEvent(with:type,location:center,modifierFlags:[],timestamp:0,
                                windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)
                            else{throw ScopeError.message("Unable to prepare a local click")}
                        if type == .leftMouseDown {target.mouseDown(with:event)} else {target.mouseUp(with:event)}
                    }
                }
                try require(opened==tokenDestinations,"Usage and allowance clicks opened the wrong details")
                let ids=surfaces.compactMap(\.cardID).filter{$0 != summaryID}
                try require(ids.sorted()==expected.map(\.id).sorted(),"Native drag hit areas must match visible cards exactly")
                try require(surfaces.filter{$0.cardID != summaryID}.allSatisfy{$0.bounds.width>=100 && $0.bounds.height>=40},"Native drag hit areas do not fill visible cards")
            }
            let retained=model.statusPanel.cards
            try require(retained.contains(current) && current.value(model.readings)==nil,"Missing-current fixture lost")
            try checkHitAreas(retained.filter{$0 != current && $0 != .metric(.power)})
            model.readings.update(sample(200),publish:false)
            try checkHitAreas(retained.filter{$0 != .metric(.power)})
            try require(model.statusPanel.cards==retained,"Missing and restored readings changed saved cards")
            while model.statusPanel.cards.count>1 {model.removeStatusCard(model.statusPanel.cards[0])}
            drag.begin(model.statusPanel.cards[0].id)
            try require(!drag.remove(drag.token(model.statusPanel.cards[0].id)),"Drag removed the last metric card")
            drag.end()
            model.removeStatusCard(model.statusPanel.cards[0])
            try require(model.statusPanel.cards.count==1,"Removed the last card")
            model.statusPanel.showProcesses=false
            let oneCard=model.statusPanel.cards.filter{$0.value(model.readings) != nil}
            model.tokens.setPreview([TokenUsageEvent(id:"status",provider:.codex,date:Date(),model:"fixture",counts:TokenCounts(input:8,output:2))])
            try checkHitAreas(oneCard,tokenDestinations:["tokenSummary","tokenAllowance"])
            model.tokens.setPreviewQuotas([])
            try checkHitAreas(oneCard,tokenDestinations:["tokenSummary","tokenAllowance"])
            model.tokens.setPreview([])
            try checkHitAreas(oneCard,tokenDestinations:["tokenAllowance"])
            model.statusPanel.showTokenSummary=false
            try checkHitAreas(oneCard)
            try require(StatusPanelConfiguration.decode(try JSONEncoder().encode(model.statusPanel))==model.statusPanel,"Section visibility lost on reload")
            try require(model.effectiveMenuComponents==menu && model.menuSpacing==spacing && before.isEqual(preferences()),"Popover editing changed the menu configuration or saved preferences during checks")
            print("PASS: native drag commit/cancel isolation, reorder, separate usage/allowance clicks, independent Token visibility, legacy configuration, compact-card defaults, bounded configuration, stable sensor identity/order, network units, menu width and gaps, all source kinds, telemetry vs CPU, zero/signed/missing values, units/precision, range/gap preservation, shared history retention/release, section visibility, reload and isolated preferences. No hardware writes.")
        } catch {print("FAIL: "+error.localizedDescription);exit(1)}
    }
}
