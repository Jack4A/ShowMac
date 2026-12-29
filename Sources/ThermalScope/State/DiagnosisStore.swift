import Foundation
import SwiftUI
import ThermalCore

enum ConsoleSection:String,Hashable {case findings,optimization,temperature,processes,quota}
enum PreferencesSection:String,CaseIterable,Identifiable {
    case general,display
    var id:String {rawValue}
    var title:String {switch self {case .general:return "设置";case .display:return "状态栏与小组件"}}
    var symbol:String {switch self {case .general:return "gearshape";case .display:return "menubar.rectangle"}}
}
enum ConsolePage:String,CaseIterable,Identifiable {
    case metrics,thermal,optimization,processes,history,sensors,electricity,tokens,space,care,device,macMini
    var id:String {rawValue}
    var title:String {switch self {case .metrics:return "实时监测";case .optimization:return "性能诊断";case .thermal:return "温度控制";case .processes:return "进程活动";case .history:return "操作记录";case .sensors:return "传感器";case .electricity:return "用电统计";case .care:return "系统维护";case .macMini:return "Mac mini 模式";case .device:return "本机概览";case .space:return "空间透视";case .tokens:return "Token 统计"}}
    var group:ConsoleGroup? {ConsoleGroup.allCases.first{$0.pages.contains(self)}}
    var subtitle:String {switch self {case .metrics:return "查看今日 Token 用量、网络和系统指标。";case .optimization:return "先看需要关注的问题，再查看原因和处理方式。";case .thermal:return "选择风扇档位，或编辑和应用曲线。";case .processes:return "找出 CPU、内存和磁盘活动的来源。";case .history:return "回看最近的操作，导出采样记录。";case .sensors:return "查看这台 Mac 实际提供的全部传感器读数。";case .electricity:return "查看已记录的用电量与电费估算。";case .care:return "检查缓存、启动项、应用和系统防护。";case .macMini:return "接通电源后，合盖也能继续运行。";case .device:return "查看硬件、存储、网络与电池。";case .space:return "按文件夹查看磁盘占用，检查大文件与重复文件。";case .tokens:return "Token 用量与余量"}}
    var symbol:String {
        switch self {
        case .metrics:return "gauge.with.dots.needle.50percent"
        case .tokens:return "chart.bar.fill"
        case .electricity:return "bolt.badge.clock"
        case .device:return "desktopcomputer"
        case .care:return "wrench.and.screwdriver"
        case .macMini:return "laptopcomputer"
        case .space:return "internaldrive"
        case .sensors:return "waveform.path.ecg"
        case .thermal:return "fanblades"
        case .optimization:return "stethoscope"
        case .processes:return "list.bullet.rectangle"
        case .history:return "clock.arrow.circlepath"
        }
    }
}
/// A sidebar destination owns multiple existing, independently addressable pages.
enum ConsoleGroup:String,CaseIterable {
    case usage,hardware,maintenance,diagnostics
    var pages:[ConsolePage] {
        switch self {
        case .usage:return [.tokens,.electricity]
        case .hardware:return [.device,.sensors,.thermal]
        case .maintenance:return AppDistribution.isAppStore ? [.care,.space]:[.care,.space,.macMini]
        case .diagnostics:return [.optimization,.processes,.history]
        }
    }
    var title:String {
        switch self {
        case .usage:return "用量统计"
        case .hardware:return "硬件管理"
        case .maintenance:return "电脑管理"
        case .diagnostics:return "诊断与记录"
        }
    }
    var symbol:String {pages[0].symbol}
}
extension ConsoleSection {
    var page:ConsolePage {switch self {case .findings,.optimization:return .optimization;case .temperature:return .metrics;case .processes:return .processes;case .quota:return .tokens}}
}
/// A nil anchor follows the current calendar period across midnight.
struct UsageSelection {
    var period:ElectricityPeriod = .day
    var anchor:Date?
    var range:DateInterval {period.interval(containing:anchor ?? Date())}
    static func day(_ date:Date)->Self {
        UsageSelection(period:.day,anchor:Calendar.current.isDateInToday(date) ? nil:date)
    }
    mutating func move(_ step:Int) {
        guard let next=Calendar.current.date(byAdding:period.component,value:step,to:range.start),next<=Date() else{return}
        anchor=period.interval(containing:Date()).start==next ? nil:next
    }
}
@MainActor final class DiagnosticNavigation:ObservableObject {
    @Published var energySelection=UsageSelection()
    @Published var tokenSelection=UsageSelection(period:.day)
    @Published var showTokenSources=false
    @Published var showQuotaSettings=false
    @Published var tokenProvider="all"
    func showTokens(period:ElectricityPeriod,provider:String="all") {
        tokenSelection=UsageSelection(period:period)
        tokenProvider=provider
        section=nil
        page = .tokens
    }
    let displayTransfer=DisplayTransfer()
    @Published var displayDestination:DisplayDestination = .menu
    @Published var showsDisplayPractice=false
    var didCheckPractice=false
    @Published var preferencesSection:PreferencesSection = .general
    private var lastPages:[ConsoleGroup:ConsolePage]=[:]
    func openGroup(_ group:ConsoleGroup) {
        selectPage(lastPages[group] ?? group.pages[0])
    }
    @Published var dashboard=false
    @Published var page:ConsolePage = .metrics {
        didSet {
            if page != .device {dashboard=false}
            if page != .metrics {metric=nil}
            if let group=page.group {lastPages[group]=page}
            if let section,section.page != page {self.section=nil}
        }
    }
    func selectPage(_ destination:ConsolePage) {
        section=nil
        if page != destination {page=destination}
    }
    @Published var metric:MetricKind?
    @Published var section:ConsoleSection?
    @Published var applicationID:String?
    @Published var showTemperatureTrend=false
    @Published var showWakeRequests=false
    @Published var showFanTroubleshooting=false
    @Published var showFanSceneManager=false
    @Published var optimizationExpanded=false
    @Published var optimizationTab=0
    func go(_ section:ConsoleSection) {
        if section == .temperature {showTemperatureTrend=true}
        metric=nil;page=section.page;self.section=nil;self.section=section
    }
    func showMetric(_ kind:MetricKind) {page = .metrics;metric=kind;section=nil}
}
@MainActor final class DiagnosisStore:ObservableObject {
    @Published private var revision=0
    private(set) var report=DiagnosticReport()
    func resumeVisualUpdates(){revision &+= 1}
    private var engine=DiagnosticEngine()
    private var lastBuild=Date.distantPast
    func receive(_ sample:Snapshot,telemetry:SystemTelemetry?,processes:ProcessObserver,power:PowerOptimizationModel,publish:Bool=true) {
        guard sample.date.timeIntervalSince(lastBuild)>=4 || sample.date<lastBuild else{return}
        lastBuild=sample.date
        report=DiagnosticPreview.report(at:sample.date) ?? engine.evaluate(DiagnosticInput(snapshot:sample,sources:processes.diagnosticActivity,processSeconds:processes.observedSeconds,processDate:processes.sampledAt,blockers:power.sleepKnown ? power.blockers.count:nil,batteryPercent:telemetry?.batteryPercent))
        if publish {resumeVisualUpdates()}
    }
}
func diskRateText(_ value:Double?)->String {
    guard let value,value.isFinite,value>=0 else{return "—"}
    if value>=1024*1024 {return String(format:"%.1f MB/s",value/1024/1024)}
    if value>=1024 {return String(format:"%.0f KB/s",value/1024)}
    return String(format:"%.0f B/s",value)
}
