import Foundation
import ThermalCore

struct ActivityDay<Value>:Identifiable {
    let id:Date
    let total:Value?
}

func activityDates(weeks:Int,ending now:Date,calendar:Calendar = .current)->[Date] {
    guard weeks>0,let week=calendar.dateInterval(of:.weekOfYear,for:now) else{return []}
    return (0..<(weeks*7)).compactMap {
        calendar.date(byAdding:.day,value:$0-(weeks-1)*7,to:week.start)
    }
}

/// Build day totals on the scan queue. The UI only looks up the visible calendar cells.
struct TokenActivity {
    typealias Day=ActivityDay<Int64>

    private var totals:[Date:Int64]=[:]
    private var byProvider:[TokenProvider:[Date:Int64]]=[:]
    private let calendar:Calendar

    init(events:[TokenUsageEvent]=[],calendar:Calendar = .current) {
        self.calendar=calendar
        var interval:DateInterval?
        for event in events {
            if interval.map({event.date >= $0.end || event.date < $0.start}) ?? true {
                interval=calendar.dateInterval(of:.day,for:event.date)
            }
            guard let day=interval?.start else{continue}
            totals[day,default:0]+=event.counts.total
            byProvider[event.provider,default:[:]][day,default:0]+=event.counts.total
        }
    }
    var providers:Set<TokenProvider> {Set(byProvider.keys)}
    private func dailyTotals(for provider:TokenProvider?)->[Date:Int64] {
        provider.map{byProvider[$0] ?? [:]} ?? totals
    }
    /// Reuse indexed daily totals for complete days in a comparison.
    func total(from start:Date,until end:Date,provider:TokenProvider?)->Int64? {
        guard start<end else{return nil}
        var sum:Int64?
        for (date,count) in dailyTotals(for:provider) where date>=start && date<end {
            sum=(sum ?? 0)+count
        }
        return sum
    }
    func budgetWindows(_ budgets:[String:AgentTokenBudget],at now:Date)->[AgentQuotaWindow] {
        budgets.compactMap{key,budget in
            guard let agent=TokenProvider(rawValue:key),let days=byProvider[agent] else{return nil}
            let range=budget.period.interval(containing:now,calendar:calendar)
            // A missing log is not evidence of an untouched budget.
            var consumed:Int64?
            for (date,count) in days where date>=range.start && date<range.end && date<=now {
                let (sum,overflow)=(consumed ?? 0).addingReportingOverflow(count)
                consumed=overflow ? Int64.max:sum
            }
            guard let consumed else{return nil}
            return budget.window(for:agent,consumed:consumed,at:now,calendar:calendar)
        }
    }
    func lastDay(for provider:TokenProvider?,until now:Date=Date())->Date? {
        dailyTotals(for:provider).keys.lazy.filter{$0<=now}.max()
    }
    func days(weeks:Int,ending now:Date,provider:TokenProvider?)->[Day] {
        let counts=dailyTotals(for:provider)
        let first=counts.keys.min()
        return activityDates(weeks:weeks,ending:now,calendar:calendar).map {date in
            let available=date<=now && first.map{date >= $0} == true
            return Day(id:date,total:available ? counts[date] ?? 0:nil)
        }
    }
}

/// The same model may be used by several agents. Give it one slice across all selected sources.
struct TokenModelDistribution {
    struct Slice:Identifiable {
        let id:Int
        let name:String
        let total:Int64
        let start:Double
        let end:Double
        var fraction:Double {end-start}
    }
    let modelCount:Int
    let slices:[Slice]

    init(_ models:[TokenModelUsage]) {
        let totals=Dictionary(grouping:models,by:\.model).mapValues{$0.reduce(Int64(0)){$0+$1.counts.total}}
        let ranked=totals.filter{$0.value>0}.sorted{$0.value == $1.value ? $0.key<$1.key:$0.value>$1.value}
        modelCount=ranked.filter{!$0.key.isEmpty}.count
        let sum=totals.values.reduce(0,+)
        var offset:Int64=0
        var pieces=[Slice]()
        for (index,model) in ranked.prefix(4).enumerated() where sum>0 {
            let others=index==3 && ranked.count>4
            let count=others ? sum-offset:model.value
            let name=others ? L("其他模型"):(model.key.isEmpty ? L("未记录模型"):model.key)
            pieces.append(Slice(id:index,name:name,total:count,start:Double(offset)/Double(sum),end:Double(offset+count)/Double(sum)))
            offset+=count
        }
        slices=pieces
    }
}
