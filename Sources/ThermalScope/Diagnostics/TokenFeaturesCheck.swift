import AppKit
import ThermalCore

@MainActor enum TokenFeaturesCheck {
    static func run() {
        guard CommandLine.arguments.contains("--ui-check") else{exit(2)}
        _=NSApplication.shared
        let key=Bundle.main.bundleIdentifier!,before=NSDictionary(dictionary:UserDefaults.standard.persistentDomain(forName:key) ?? [:])
        let model=AppModel();model.shutdown()
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("showmac-token-features-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        do {
            guard AgentProviderArtwork.image(.codex)?.isValid==true,AgentProviderArtwork.image(.claude)?.isValid==true else{throw ScopeError.message("Provider artwork not bundled")}
            let localized:[(Int64,String)]=[(9999,"9,999"),(10_000,"1万"),(75_750,"7.58万"),(1_500_000,"150万"),(25_000_000,"2500万"),(559_710_000,"5.6亿"),(1_200_000_000_000,"1.2万亿")]
            for (value,expected) in localized {guard TokenFormat.compact(value,language:"zh-Hans")==expected else{throw ScopeError.message("Chinese token magnitude: "+String(value))}}
            let compactExamples:[(Int64,String,String,String)]=[
                (9999,"zh-Hans","9,999",""),(1_500_000,"zh-Hans","150","万"),
                (25_000_000,"zh-Hant","2500","萬"),(559_710_000,"zh-Hant","5.6","億"),(75_750,"en","75.75","K")
            ]
            for (value,language,number,unit) in compactExamples {
                let parts=TokenFormat.compactParts(value,language:language)
                guard parts.value==number,parts.unit==unit else{throw ScopeError.message("Token headline number or unit")}
            }
            let english:[(Int64,String)]=[(0,"0"),(999,"999"),(1000,"1K"),(1500,"1.5K"),(9500,"9.5K"),(1_000_000,"1M"),(1_000_000_000,"1B")]
            for (value,expected) in english {guard TokenFormat.compact(value,language:"en")==expected else{throw ScopeError.message("English token magnitude: "+String(value))}}
            guard TokenFormat.compact(1500,language:"zh-Hans")=="1,500" else{throw ScopeError.message("Chinese counts must retain the ten-thousand abbreviation threshold")}
            guard TokenFormat.compact(1_500_000,language:"en")=="1.5M",TokenFormat.compact(75_750,language:"en")=="75.75K",TokenFormat.compact(559_710_000,language:"zh-Hant")=="5.6億",!TokenFormat.compact(Int64.max,language:"zh-Hans").isEmpty else{throw ScopeError.message("Token magnitude locale or overflow")}
            guard TokenFormat.percent(nil,language:"zh-Hans")=="—",TokenFormat.percent(0,language:"zh-Hans")=="0%",TokenFormat.percent(0.4,language:"zh-Hans")=="40%",TokenFormat.percent(0.3984,language:"en")=="39.8%",TokenFormat.percent(1,language:"en")=="100%",TokenFormat.percent(0.0001,language:"en")=="<0.1%",TokenFormat.percent(.nan,language:"en")=="—",TokenFormat.percent(1.1,language:"en")=="—" else{throw ScopeError.message("Cache hit percent formatting or missing values")}
            let now=Date(),range=ElectricityPeriod.day.interval(containing:now)
            guard TokenUsageChart.axisMaximum(0)==2,TokenUsageChart.axisMaximum(9)==10,TokenUsageChart.axisMaximum(99_150)==100_000,TokenUsageChart.axisMaximum(.max) == .max else{throw ScopeError.message("Invalid token chart bounds")}
            let windowEvents=[
                TokenUsageEvent(id:"end",provider:.claude,date:range.end,model:"later",counts:TokenCounts(input:100)),
                TokenUsageEvent(id:"start",provider:.codex,date:range.start,model:"one",counts:TokenCounts(input:40,output:10,cacheRead:20)),
                TokenUsageEvent(id:"other",provider:.claude,date:range.start,model:"two",counts:TokenCounts(unclassified:15)),
                TokenUsageEvent(id:"before",provider:.codex,date:range.start.addingTimeInterval(-1),model:"earlier",counts:TokenCounts(output:30))]
            try verifyDashboard(model.navigation)
            let yesterday=Calendar.current.date(byAdding:.day,value:-1,to:range.start)!
            let cutoff=Calendar.current.date(bySettingHour:12,minute:0,second:0,of:range.start)!
            let priorCutoff=Calendar.current.date(byAdding:.day,value:-1,to:cutoff)!
            model.tokens.setPreview([
                TokenUsageEvent(id:"early",provider:.codex,date:yesterday,model:"a",counts:TokenCounts(input:40)),
                TokenUsageEvent(id:"second",provider:.claude,date:yesterday,model:"b",counts:TokenCounts(output:10)),
                TokenUsageEvent(id:"late",provider:.codex,date:priorCutoff,model:"a",counts:TokenCounts(output:80))
            ])
            let beforeNoon=model.tokens.comparison(for:range,period:.day,provider:nil,at:cutoff)
            guard beforeNoon?.previous==50,beforeNoon?.change(from:75)==0.5,
                  model.tokens.comparison(for:range,period:.day,provider:.codex,at:cutoff)?.previous==40,
                  model.tokens.comparison(for:range,period:.day,provider:.cursor,at:cutoff)==nil,
                  model.tokens.comparison(for:range,period:.day,provider:nil,at:range.end)?.previous==130,
                  TokenComparison(previous:0,period:.day,partial:false).change(from:80)==nil else{
                throw ScopeError.message("Prior-period comparisons must match elapsed time and tool without inventing a baseline")
            }
            model.navigation.go(.quota)
            guard model.navigation.page == .tokens,model.navigation.section == .quota else{throw ScopeError.message("Quota shortcut")}
            model.navigation.showTokens(period:.day)
            guard model.navigation.section==nil,model.navigation.tokenProvider=="all" else{throw ScopeError.message("Today's tokens inherited a stale quota link or filter")}
            model.tokens.setPreview([TokenUsageEvent(id:"recorded-zero",provider:.codex,date:range.start,model:"",counts:TokenCounts())])
            guard model.tokens.recordedUsage(at:now)?.counts.total==0,
                  model.tokens.recordedUsage(at:range.end)==nil else{throw ScopeError.message("Empty period and recorded zero must remain distinct")}
            model.tokens.setPreview(windowEvents)
            let overview=model.tokens.overviewQuotas(preferred:nil,at:now)
            guard model.tokens.unavailableTitle()==nil,overview.map(\.minutes)==[300,10080],
                  overview.map({$0.remaining(at:now)})==[68,42] else{throw ScopeError.message("Dashboard allowance periods or values")}
            let menu=model.menuComposition
            model.menuComposition=[MenuBarComponent(metric:.cpu,style:.iconValue)]
            model.pinTokenMetric(.tokens,provider:"codex",period:.month)
            model.pinTokenMetric(.tokenQuota,provider:"claude")
            let secondary=AgentQuotaWindow(provider:.claude,window:"primary",minutes:300,usedPercent:100,resetsAt:now.addingTimeInterval(300),observedAt:now)
            model.tokens.setPreviewQuotas(overview+[secondary])
            guard let home=TokenOverviewContent(model:model,at:now),let status=TokenOverviewContent.status(model,at:now),
                  home.usage?.counts.total==65,status.usage?.counts==home.usage?.counts,
                  home.groups.map({$0.provider})==[.claude,.codex],status.groups.map({$0.rows})==[[secondary],overview],
                  status.groups.first?.first.remaining(at:now)==0 else{throw ScopeError.message("Home and status must agree on today's usage, pinned priority and exhausted quotas")}
            model.statusPanel.showTokenSummary=false
            guard TokenOverviewContent.status(model,at:now)==nil,TokenOverviewContent(model:model,at:now) != nil else{throw ScopeError.message("Hiding the popover summary hid the dashboard")}
            model.statusPanel.showTokenSummary=nil
            model.menuComposition=menu
            model.showTokenAllowance()
            guard model.navigation.section == .quota,model.navigation.tokenProvider=="all" else{throw ScopeError.message("Live allowance did not open its detail")}
            model.tokens.enabled=false
            guard model.tokens.unavailableTitle()=="Token 统计已暂停",model.tokens.overviewQuotas(preferred:nil).isEmpty,
                  model.tokens.recordedUsage(at:now)==nil,TokenOverviewContent.status(model,at:now)==nil,
                  model.tokenMenuReading(metric:.tokenQuota).number==nil else{throw ScopeError.message("Paused statistics leaked the previous allowance")}
            model.tokens.enabled=true
            let scoped=model.tokens.report(in:range)
            guard scoped.counts.total==65,scoped.buckets.first?.counts==scoped.counts,scoped.counts.cacheHitRate==0.5,
                  model.tokens.report(in:range,provider:.codex).counts.total==50,
                  model.tokens.availableProviders==[.codex,.claude] else{throw ScopeError.message("Token period boundary, unclassified counts or provider filtering")}
            let today=model.tokens.activity.days(weeks:2,ending:now,provider:nil)
            let codex=model.tokens.activity.days(weeks:2,ending:now,provider:.codex)
            guard today.count==14,today.first(where:{$0.id==range.start})?.total==65,
                  codex.first(where:{$0.id==range.start})?.total==50,
                  today.allSatisfy({$0.id<=now || $0.total==nil}),
                  model.tokens.activity.lastDay(for:.claude,until:now)==range.start,
                  model.tokens.activity.lastDay(for:.cursor,until:now)==nil else{throw ScopeError.message("Heatmap and report disagree")}
            model.tokens.setPreview([TokenUsageEvent(id:"fixture",provider:.codex,date:now,model:"sample",counts:TokenCounts(input:100,output:20,cacheRead:40))])
            guard model.tokens.availableProviders==[.codex] else{throw ScopeError.message("Stale token provider filter after refresh")}
            model.menuComposition=[MenuBarComponent(metric:.cpu,style:.iconValue)]
            model.pinTokenMetric(.tokens,provider:"codex")
            model.pinTokenMetric(.tokens,provider:"codex")
            guard model.effectiveMenuComponents.count==2 else{throw ScopeError.message("Duplicate token pin")}
            let token=model.effectiveMenuComponents.last!,reading=model.tokenMenuReading(metric:.tokens,configuration:token.token!)
            guard reading.number==120,reading.range?.start==range.start,reading.points.reduce(0,{($1.value ?? 0)+$0})==120 else{throw ScopeError.message("Token menu totals or real time scale")}
            guard let decoded=MenuBarComponent.decode(try JSONEncoder().encode(model.effectiveMenuComponents)),decoded==model.effectiveMenuComponents else{throw ScopeError.message("Token menu configuration round trip")}
            let malformed=Data("{\"provider\":\"unknown-tool\",\"period\":\"future-period\"}".utf8)
            guard let normalized=try? JSONDecoder().decode(TokenMenuConfiguration.self,from:malformed),normalized.provider=="all",normalized.period == .day else{throw ScopeError.message("Malformed token settings fallback")}
            let quota=model.tokenMenuReading(metric:.tokenQuota)
            guard quota.number==42,quota.quotaWindow?.minutes==10080 else{throw ScopeError.message("Most constrained quota selection")}
            let shared=AgentQuotaWindow(provider:.codex,pool:"codex",window:"primary",minutes:300,usedPercent:30,resetsAt:now.addingTimeInterval(3000),observedAt:now)
            let separate=AgentQuotaWindow(provider:.codex,pool:"model-specific",window:"primary",minutes:300,usedPercent:95,resetsAt:now.addingTimeInterval(3000),observedAt:now)
            model.tokens.setPreviewQuotas([shared,separate])
            let pinnedPool=TokenMenuConfiguration(provider:"codex",quotaID:separate.id)
            guard model.tokens.overviewQuotas(preferred:nil,at:now)==[shared],
                  model.tokens.overviewQuotas(preferred:pinnedPool,at:now)==[separate],
                  model.tokens.overviewQuotas(preferred:pinnedPool,at:now.addingTimeInterval(901)).isEmpty else{
                throw ScopeError.message("Dashboard mixed allowance pools or showed an expired window")
            }
            guard model.tokenMenuReading(metric:.tokenQuota).number==70,model.tokenMenuReading(metric:.tokenQuota,configuration:TokenMenuConfiguration(provider:"codex",quotaID:separate.id)).number==5 else{throw ScopeError.message("Independent model quota mixed with shared account allowance")}
            guard model.tokenMenuReading(metric:.tokenQuota,configuration:TokenMenuConfiguration(provider:"codex",quotaID:"codex:missing:primary")).number==nil else{throw ScopeError.message("Missing explicit quota silently fell back to another pool")}
            model.tokens.setPreviewQuotas([AgentQuotaWindow(provider:.codex,pool:"codex",window:"primary",minutes:300,usedPercent:42,resetsAt:now.addingTimeInterval(-1),observedAt:now.addingTimeInterval(-2))])
            guard model.tokenMenuReading(metric:.tokenQuota).number==nil else{throw ScopeError.message("Expired quota shown as fresh")}
            model.showTokenAllowance()
            guard model.navigation.section==nil,model.navigation.showQuotaSettings,
                  TokenOverviewContent.status(model,at:now)?.groups.isEmpty==true else{throw ScopeError.message("Expired allowance did not offer settings")}
            model.navigation.showQuotaSettings=false
            let everyAgent=TokenProvider.allCases.map{AgentQuotaWindow(provider:$0,window:"primary",minutes:300,
                usedPercent:23,resetsAt:now.addingTimeInterval(900),observedAt:now,origin:.report)}
            model.tokens.setPreviewQuotas(everyAgent)
            guard model.tokens.quotaGroups(at:now).count==TokenProvider.allCases.count else{throw ScopeError.message("Quota groups collapsed different agents")}
            for agent in TokenProvider.allCases {
                let configuration=TokenMenuConfiguration(provider:agent.rawValue)
                guard model.tokens.overviewQuotas(preferred:configuration,at:now).first?.provider==agent,
                      model.tokenMenuReading(metric:.tokenQuota,configuration:configuration,at:now).number==77 else{
                    throw ScopeError.message("An agent could not be selected in the allowance overview or menu bar")
                }
            }
            model.tokens.setBudget(AgentTokenBudget(limit:200,period:.day),for:.codex)
            model.tokens.setBudget(AgentTokenBudget(limit:200,period:.day),for:.cursor)
            guard model.tokens.quotas.filter({$0.origin == .budget}).count==1,
                  model.tokens.quotas.first(where:{$0.origin == .budget})?.remaining()==40,
                  model.tokenMenuReading(metric:.tokenQuota,at:now).number==77 else{throw ScopeError.message("Budget replaced a report or invented missing usage")}
            model.tokens.setBudget(nil,for:.codex)
            model.tokens.setBudget(nil,for:.cursor)
            model.tokens.setPreviewQuotas([shared])
            guard MenuBarComponent.template(metric:.tokenQuota,style:.history).style == .ring else{throw ScopeError.message("Quota is not a token history graph")}
            for dark in [false,true] {
                let tile=MenuBarAppearanceRenderer.tile(component:token,model:model)
                let image=MenuBarAppearanceRenderer.image(tiles:[tile],ending:now,spacing:18,graphWidth:44,background:false,appearance:NSAppearance(named:dark ? .darkAqua:.aqua))
                guard image.isTemplate,image.size.width>10,tile.warningKind==nil else{throw ScopeError.message("Token menu monochrome rendering")}
            }
            let settings=root.appendingPathComponent("settings.json"),directory=root.appendingPathComponent("integration"),executable=URL(fileURLWithPath:"/Applications/showmac.app/Contents/MacOS/ThermalScope")
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
            let original:[String:Any]=["statusLine":["type":"command","command":"printf original-output","padding":3],"env":["KEEP":"UNCHANGED"],"theme":"dark"]
            try JSONSerialization.data(withJSONObject:original).write(to:settings)
            try ClaudeQuotaIntegration.enable(settings:settings,directory:directory,executable:executable)
            let enabled=try JSONSerialization.jsonObject(with:Data(contentsOf:settings)) as! [String:Any]
            guard enabled["env"] as? [String:String]==["KEEP":"UNCHANGED"],enabled["theme"] as? String=="dark",ClaudeQuotaIntegration.isInstalled(settings:settings,executable:executable) else{throw ScopeError.message("Status-line opt-in touched unrelated settings")}
            try ClaudeQuotaIntegration.disable(settings:settings,directory:directory,executable:executable)
            let restored=try JSONSerialization.jsonObject(with:Data(contentsOf:settings)) as! NSDictionary
            guard restored==original as NSDictionary else{throw ScopeError.message("Original status-line restoration")}
            let payload=try JSONSerialization.data(withJSONObject:["rate_limits":["five_hour":["used_percentage":23,"resets_at":Date().addingTimeInterval(3600).timeIntervalSince1970]],"prompt":"PRIVATE_PAYLOAD","api_key":"PRIVATE_KEY"])
            guard ClaudeQuotaIntegration.capture(input:payload,directory:directory,chain:false)==0 else{throw ScopeError.message("Claude quota capture")}
            let cached=try String(contentsOf:directory.appendingPathComponent("quota.json"),encoding:.utf8)
            guard !cached.contains("PRIVATE"),cached.contains("usedPercent") else{throw ScopeError.message("Capture retained non-quota data")}
            guard before.isEqual(NSDictionary(dictionary:UserDefaults.standard.persistentDomain(forName:key) ?? [:])) else{throw ScopeError.message("Token fixtures changed preferences")}
            print("PASS: independent navigation, activity across DST, model ranking, cache hit percent formatting, Chinese/English/Traditional token magnitudes, token menu pinning/dedup, period and provider totals, real graph scale, monochrome rendering, quota expiration, configuration round trip, opt-in Claude status-line preservation/restoration and metadata-only capture. Isolated fixtures; no hardware or real CLI settings changed.")
        }catch{fputs("Token feature check failed: \(error)\n",stderr);exit(1)}
    }

    private static func verifyDashboard(_ navigation:DiagnosticNavigation)throws {
        let yesterday=Calendar.current.date(byAdding:.day,value:-1,to:Date())!
        navigation.energySelection = .day(yesterday)
        navigation.showTokens(period:.week,provider:"codex")
        guard navigation.page == .tokens,navigation.tokenProvider=="codex",navigation.tokenSelection.period == .week,
              navigation.energySelection.anchor==yesterday else{throw ScopeError.message("Independent usage page navigation")}
        navigation.tokenSelection = .day(yesterday)
        navigation.tokenSelection.move(1)
        guard navigation.tokenSelection.anchor==nil,navigation.tokenSelection.period == .day,
              navigation.tokenProvider=="codex" else{throw ScopeError.message("Selected calendar day must preserve the agent")}

        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(identifier:"America/Los_Angeles")!
        cal.firstWeekday=2
        let start=cal.date(from:DateComponents(year:2026,month:3,day:8))!
        let end=cal.date(byAdding:.day,value:1,to:start)!
        let now=cal.date(byAdding:.day,value:3,to:start)!
        let events=[
            TokenUsageEvent(id:"midnight",provider:.codex,date:end,model:"A",counts:TokenCounts(input:30)),
            TokenUsageEvent(id:"last",provider:.claude,date:end.addingTimeInterval(-1),model:"A",counts:TokenCounts(input:40)),
            TokenUsageEvent(id:"first",provider:.codex,date:start,model:"B",counts:TokenCounts(input:50)),
            TokenUsageEvent(id:"third",provider:.codex,date:now,model:"C",counts:TokenCounts(output:20)),
            TokenUsageEvent(id:"fourth",provider:.codex,date:now,model:"D",counts:TokenCounts(output:10)),
            TokenUsageEvent(id:"other",provider:.claude,date:now,model:"E",counts:TokenCounts(unclassified:5))]
        let activity=TokenActivity(events:events,calendar:cal)
        let grid=activity.days(weeks:2,ending:now,provider:nil)
        guard grid.count==14,grid[5].total==nil,grid[6].total==90,grid[7].total==30,
              grid[8].total==0,grid[9].total==35,grid[10].total==nil else{throw ScopeError.message("Local activity day boundaries")}
        let report=TokenUsageReport(events:events,in:DateInterval(start:start,end:now.addingTimeInterval(1)),intervals:[])
        let distribution=TokenModelDistribution(report.models)
        guard distribution.modelCount==5,distribution.slices.count==4,
              distribution.slices.first?.total==70,distribution.slices.last?.total==15,
              distribution.slices.last?.end==1,distribution.slices.reduce(0,{$0+$1.total})==report.counts.total,
              report.sortedModels(by:.input).first?.model=="B",
              report.sortedModels(by:.output,ascending:false).first?.model=="C",
              report.sortedModels(by:.name,ascending:false).first?.model=="E",
              report.sortedModels(by:.cacheHitRate,ascending:true).last?.counts.cacheHitRate==nil,
              TokenModelDistribution([]).slices.isEmpty else{throw ScopeError.message("Model grouping, sorting and totals")}
    }
}
