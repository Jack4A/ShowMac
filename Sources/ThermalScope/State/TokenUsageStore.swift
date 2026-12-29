import AppKit
import SwiftUI
import ThermalCore

enum TokenRefreshDemand {
    case idle,allowance,full

    init(visible:Bool,usage:Bool,quota:Bool,budgets:Bool) {
        if visible || usage || (quota && budgets) {self = .full}
        else {self = quota ? .allowance:.idle}
    }

    func nextDelay(lastUsage:Date?,lastQuota:Date?,now:Date)->TimeInterval? {
        guard self != .idle else{return nil}
        guard let last=self == .full ? lastUsage:lastQuota else{return 0}
        let elapsed=now.timeIntervalSince(last)
        return elapsed<0 ? 0:max(0,60-elapsed)
    }

    func canEvict(saved:Bool,lastUsage:Date?,now:Date)->Bool {
        guard self != .full,saved,let lastUsage else{return false}
        return now.timeIntervalSince(lastUsage)>=300
    }
}

@MainActor final class TokenUsageStore:ObservableObject {
    @Published private(set) var snapshot=TokenScanSnapshot()
    private(set) var activity=TokenActivity()
    var availableProviders:Set<TokenProvider> {activity.providers}
    @Published private(set) var quotas:[AgentQuotaWindow]=[]
    @Published private(set) var budgets:[String:AgentTokenBudget]=[:]
    @Published private(set) var quotaPaths:[String:String]=[:]
    @Published private(set) var useSharedQuota=false
    nonisolated static var quotaFolder:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("ShowMac/Quotas",isDirectory:true)
    }
    nonisolated static var sharedQuotaURL:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("CodexBar/CLIUsageCache/usage.json")
    }
    var onChange:(()->Void)?
    @Published private(set) var hasScanned=false
    @Published private(set) var isScanning=false
    @Published var enabled:Bool {
        didSet {
            guard persistent,enabled != oldValue else{return}
            defaults.set(enabled,forKey:"tokenUsageEnabled")
            generation+=1
            scheduleRefresh()
            if enabled {refresh()} else {onChange?()}
        }
    }
    private let defaults:UserDefaults
    private let persistent:Bool
    private let queue=DispatchQueue(label:"local.showmac.token-usage",qos:.utility)
    private let worker=Worker()
    private var timer:DispatchSourceTimer?
    private var demand=TokenRefreshDemand.full
    private var lastUsage:Date?
    private var lastQuota:Date?
    private var saved=false
    private var generation=0
    private var stopped=false
    private var custom:[String:String]
    private struct Query:Hashable {let start:Date;let end:Date;let provider:TokenProvider?;let period:ElectricityPeriod}
    private var reports:[Query:TokenUsageReport]=[:]
    private final class Worker:@unchecked Sendable {
        var engine:AgentUsageEngine?
        let quotaReader=AgentQuotaReader()
        func quota(custom:[String:String],paths:[String:String],shared:Bool)->[AgentQuotaWindow] {
            var environment=ProcessInfo.processInfo.environment
            if let path=custom["codex"] {environment[TokenProvider.codex.environmentKey]=path}
            let native=quotaReader.readCodex(roots:TokenProvider.codex.roots(environment:environment))+ClaudeQuotaIntegration.read()
            return AgentQuotaReports.collect(native:native,folder:TokenUsageStore.quotaFolder,paths:paths,
                                             shared:shared ? TokenUsageStore.sharedQuotaURL:nil)
        }
        func scan(custom:[String:String],cache:URL?)->TokenScanSnapshot {
            if engine==nil {
                let executable=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ShowMacUsageEngine")
                engine=AgentUsageEngine(executable:executable,cacheURL:cache)
            }
            return engine!.scan(custom:custom)
        }
    }
    init(persistent:Bool=true,defaults:UserDefaults = .standard) {
        self.defaults=defaults
        self.persistent=persistent && !CommandLine.arguments.contains{$0.hasSuffix("-check") || $0=="--ui-check"}
        enabled=(defaults.object(forKey:"tokenUsageEnabled") as? Bool) ?? true
        custom=(defaults.dictionary(forKey:"tokenUsageLocations") as? [String:String]) ?? [:]
        if self.persistent {
            quotaPaths=defaults.dictionary(forKey:"agentQuotaPaths") as? [String:String] ?? [:]
            useSharedQuota=defaults.bool(forKey:"agentQuotaSharing")
            if let data=defaults.data(forKey:"agentTokenBudgets"),let rules=try? JSONDecoder().decode([String:AgentTokenBudget].self,from:data) {
                budgets=rules.filter{TokenProvider(rawValue:$0.key) != nil && $0.value.limit>0}
            }
            scheduleRefresh(initialDelay:1)
        }
    }
    func setDemand(_ next:TokenRefreshDemand) {
        guard next != demand else{return}
        demand=next
        let delay=next.nextDelay(lastUsage:lastUsage,lastQuota:lastQuota,now:Date())
        scheduleRefresh(initialDelay:delay ?? 60)
    }
    // Reuse the existing sampling tick. Retain the last good in-memory copy
    // on an I/O failure, and keep quota-only display independent of usage.
    func trimIdleUsage(at now:Date) {
        guard !stopped,!isScanning,!snapshot.events.isEmpty,
              (enabled ? demand:.idle).canEvict(saved:saved,lastUsage:lastUsage,now:now) else{return}
        lastUsage=nil;saved=false
        reports.removeAll()
        activity=TokenActivity()
        hasScanned=false
        snapshot=TokenScanSnapshot()
        queue.async{[worker] in worker.engine=nil}
    }
    private func scheduleRefresh(initialDelay:Double=60) {
        timer?.cancel();timer=nil
        guard persistent,enabled,!stopped,demand != .idle else{return}
        let timer=DispatchSource.makeTimerSource(queue:.main)
        timer.schedule(deadline:.now()+initialDelay,repeating:60,leeway:.seconds(2))
        timer.setEventHandler{[weak self] in MainActor.assumeIsolated{self?.refresh()}}
        self.timer=timer;timer.resume()
    }
    func report(in range:DateInterval,provider:TokenProvider?=nil,period:ElectricityPeriod = .day)->TokenUsageReport {
        let query=Query(start:range.start,end:range.end,provider:provider,period:period)
        if let report=reports[query] {return report}
        let window=events(in:range)
        let result=TokenUsageReport(events:window,in:range,provider:provider,intervals:period.chartIntervals(containing:range.start))
        if reports.count>=8 {reports.removeAll(keepingCapacity:true)};reports[query]=result;return result
    }
    private func events(in range:DateInterval)->ArraySlice<TokenUsageEvent> {
        // The engine sorts events by date. Only visit the requested half-open window on a cache miss.
        let events=snapshot.events
        func lowerBound(_ date:Date)->Int {
            var low=0,high=events.count
            while low<high {
                let middle=(low+high)/2
                if events[middle].date<date {low=middle+1} else {high=middle}
            }
            return low
        }
        return events[lowerBound(range.start)..<lowerBound(range.end)]
    }
    /// Match local wall time in the prior calendar period. Completed periods use the entire prior period.
    func comparison(for range:DateInterval,period:ElectricityPeriod,provider:TokenProvider?,at now:Date=Date(),
                    calendar:Calendar = .current)->TokenComparison? {
        guard enabled,hasScanned,now>=range.start,
              let start=calendar.date(byAdding:period.component,value:-1,to:range.start) else{return nil}
        let current=now<range.end
        let cutoff=current ? calendar.date(byAdding:period.component,value:-1,to:now) ?? start:range.start
        guard cutoff>start else{return nil}
        let end=min(range.start,cutoff)
        let lastDay=calendar.startOfDay(for:end)
        var total=activity.total(from:start,until:lastDay,provider:provider)
        let partial=DateInterval(start:lastDay,end:end)
        for event in events(in:partial) where provider==nil || provider==event.provider {
            total=(total ?? 0)+event.counts.total
        }
        guard let total else{return nil}
        return TokenComparison(previous:total,period:period,partial:current)
    }
    /// A valid zero-token event is different from an empty reporting period.
    func recordedUsage(_ configuration:TokenMenuConfiguration=TokenMenuConfiguration(),at now:Date=Date())->TokenUsageReport? {
        guard enabled,hasScanned else{return nil}
        let range=configuration.period.interval(containing:now)
        let usage=report(in:range,provider:configuration.tool,period:configuration.period)
        return usage.events.isEmpty ? nil:usage
    }
    var scanWarning:String? {
        guard enabled,hasScanned,let failure=snapshot.engineFailure else{return nil}
        return failure == .missing ? "缺少用量统计引擎，请重新安装完整的 ShowMac。":"用量刷新失败，请稍后重试。"
    }
    func unavailableTitle()->String? {
        if !enabled {return "Token 统计已暂停"}
        if !hasScanned {return "正在读取本机用量日志…"}
        if snapshot.events.isEmpty {return scanWarning ?? "当前时段没有用量记录"}
        return nil
    }
    func setBudget(_ budget:AgentTokenBudget?,for provider:TokenProvider) {
        if let budget,budget.limit<=0 {return}
        budgets[provider.rawValue]=budget
        if persistent,let data=try? JSONEncoder().encode(budgets) {defaults.set(data,forKey:"agentTokenBudgets")}
        quotas=quotas.filter{$0.origin != .budget}+activity.budgetWindows(budgets,at:Date())
        onChange?()
    }
    func setQuotaFile(_ file:URL?,for provider:TokenProvider) {
        quotaPaths[provider.rawValue]=file?.path
        if persistent {defaults.set(quotaPaths,forKey:"agentQuotaPaths")}
        quotas.removeAll{$0.provider==provider && $0.origin != .budget}
        generation+=1;refresh();onChange?()
    }
    func setSharedQuota(_ value:Bool) {
        useSharedQuota=value
        if persistent {defaults.set(value,forKey:"agentQuotaSharing")}
        if !value {quotas.removeAll{$0.origin == .codexBar}}
        generation+=1;refresh();onChange?()
    }

    struct QuotaGroup:Identifiable {
        let first:AgentQuotaWindow
        let rows:[AgentQuotaWindow]
        var id:String {first.provider.rawValue+":"+first.pool}
        var provider:TokenProvider {first.provider}
        var pool:String {first.pool}
        var isBudget:Bool {first.origin == .budget}
        var isStandard:Bool {pool=="codex" || pool=="default"}
    }
    func quotaGroups(preferred:TokenMenuConfiguration?=nil,at now:Date=Date())->[QuotaGroup] {
        guard enabled else{return []}
        let live=quotas.filter{$0.remaining(at:now) != nil}
        let groups=Dictionary(grouping:live,by:{$0.provider.rawValue+":"+$0.pool}).values.compactMap {rows->QuotaGroup? in
            let sorted=rows.sorted{($0.minutes ?? 0,$0.window)<($1.minutes ?? 0,$1.window)}
            guard let first=sorted.first else{return nil}
            return QuotaGroup(first:first,rows:sorted)
        }
        func rank(_ group:QuotaGroup)->Int {
            if preferred?.tool==group.provider && group.rows.contains(where:{$0.id==preferred?.quotaID}) {return 0}
            if group.isBudget {return 5}
            if group.isStandard && preferred?.tool==group.provider {return 1}
            if group.isStandard && group.provider == .codex {return 2}
            return group.isStandard ? 3:4
        }
        return groups.sorted{(rank($0),$0.id)<(rank($1),$1.id)}
    }
    /// Prefer the user's pinned allowance. Never blend separate providers or pools.
    func overviewQuotas(preferred:TokenMenuConfiguration?,at now:Date=Date())->[AgentQuotaWindow] {
        let groups=quotaGroups(preferred:preferred,at:now)
        if let id=preferred?.quotaID {
            return groups.first{$0.provider==preferred?.tool && $0.rows.contains{$0.id==id}}?.rows ?? []
        }
        return groups.first{preferred?.tool==nil || $0.provider==preferred?.tool}?.rows ?? []
    }
    var firstDate:Date? {snapshot.events.first?.date}
    func location(for provider:TokenProvider)->String {
        let home=FileManager.default.homeDirectoryForCurrentUser.path
        return (custom[provider.rawValue].map{[$0]} ?? provider.roots().map(\.path)).map{$0.replacingOccurrences(of:home,with:"~")}.joined(separator:" + ")
    }
    func state(for provider:TokenProvider)->String {
        snapshot.sourceStates[provider.rawValue] ?? (hasScanned ? "missing":"pending")
    }
    func chooseDirectory(for provider:TokenProvider) {
        let panel=NSOpenPanel();panel.canChooseFiles=false;panel.canChooseDirectories=true;panel.allowsMultipleSelection=false
        panel.message=L("选择该 Agent 的数据目录，可包含 JSON、JSONL 或 SQLite 数据库。")
        panel.directoryURL=custom[provider.rawValue].map{URL(fileURLWithPath:$0)} ?? provider.roots().first
        guard panel.runModal() == .OK,let url=panel.url else{return}
        custom[provider.rawValue]=url.path;saveLocations()
    }
    func resetDirectories(){custom=[:];saveLocations()}
    private func saveLocations(){if persistent {defaults.set(custom,forKey:"tokenUsageLocations")};generation+=1;refresh()}
    func refresh() {
        guard persistent,enabled,!stopped,!isScanning,demand != .idle else{return}
        isScanning=true
        let full=demand == .full
        let current=generation,custom=self.custom,paths=quotaPaths,shared=useSharedQuota
        let cache=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask).first?.appendingPathComponent("ShowMac/agent-usage-cache.json")
        let previousEvents=snapshot.events,previousCalendar=activity.calendar
        queue.async{[weak self,worker] in
            let quotas=worker.quota(custom:custom,paths:paths,shared:shared)
            let result=full ? worker.scan(custom:custom,cache:cache):nil
            let saved=worker.engine?.hasSavedSnapshot==true
            let updated=result.flatMap { scan -> TokenActivity? in
                let calendar=Calendar.current
                return calendar==previousCalendar && previousEvents==scan.events ? nil:TokenActivity(events:scan.events,calendar:calendar)
            }
            DispatchQueue.main.async {
                guard let self,!self.stopped else{return}
                self.isScanning=false
                guard self.enabled,self.generation==current else{self.refresh();return}
                let now=Date()
                self.lastQuota=now
                if let result {
                    if let updated {self.reports.removeAll(keepingCapacity:true);self.activity=updated}
                    self.snapshot=result
                    self.hasScanned=true
                    self.lastUsage=now
                    self.saved=saved
                }
                self.quotas=quotas+self.activity.budgetWindows(self.budgets,at:now)
                self.onChange?()
                // A window may have opened during a quota-only read.
                if !full,self.demand == .full {self.refresh()}
            }
        }
    }
    func setPreview(_ events:[TokenUsageEvent]) {
        guard !persistent else{return}
        enabled=true;reports.removeAll()
        activity=TokenActivity(events:events)
        snapshot.events=events.sorted{$0.date<$1.date}
        snapshot.fileCount=2
        snapshot.sourceStates=Dictionary(uniqueKeysWithValues:TokenProvider.allCases.map{($0.rawValue,availableProviders.contains($0) ? "ready":"missing")})
        hasScanned=true
        quotas=[AgentQuotaWindow(provider:.codex,pool:"codex",window:"primary",minutes:300,usedPercent:32,resetsAt:Date().addingTimeInterval(7200),observedAt:Date()),AgentQuotaWindow(provider:.codex,pool:"codex",window:"secondary",minutes:10080,usedPercent:58,resetsAt:Date().addingTimeInterval(172800),observedAt:Date())]
    }
    func setPreviewQuotas(_ rows:[AgentQuotaWindow]) {guard !persistent else{return};quotas=rows}
    func shutdown(){stopped=true;timer?.cancel();timer=nil}
}

struct TokenComparison {
    let previous:Int64
    let period:ElectricityPeriod
    let partial:Bool

    var title:String {
        switch period {
        case .day:return partial ? "昨日同期":"前一天"
        case .week:return partial ? "上周同期":"前一周"
        case .month:return partial ? "上月同期":"前一月"
        case .year:return partial ? "去年同期":"前一年"
        }
    }
    func change(from current:Int64)->Double? {
        guard previous>0 else{return nil}
        return (Double(current)-Double(previous))/Double(previous)
    }
}
