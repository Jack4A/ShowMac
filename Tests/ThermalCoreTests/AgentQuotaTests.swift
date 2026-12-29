import Foundation
import ThermalCore

struct AgentQuotaTests {
    private let date=Date(timeIntervalSince1970:1793952000)
    private func codex(_ limits:[String:Any],stamp:String="2026-11-06T08:00:00Z")->Data {
        try! JSONSerialization.data(withJSONObject:["timestamp":stamp,"type":"event_msg","payload":["type":"token_count","rate_limits":limits]])
    }
    func testProviderWindowsAndExpiration()throws {
        let data=codex(["limit_id":"codex","primary":["used_percent":32.5,"window_minutes":10080,"resets_at":1794556800]])
        let rows=AgentQuotaParser.codex(data);expectEqual(rows.count,1);expectEqual(rows[0].minutes,10080);expectEqual(rows[0].remaining(at:date),67.5)
        expectEqual(rows[0].remaining(at:date.addingTimeInterval(901)),nil)
        let expires=AgentQuotaWindow(provider:.codex,window:"primary",minutes:300,usedPercent:100,resetsAt:date.addingTimeInterval(10),observedAt:date)
        expectEqual(expires.remaining(at:date),0);expectEqual(expires.remaining(at:date.addingTimeInterval(10)),nil)
        let over=AgentQuotaWindow(provider:.codex,window:"primary",minutes:300,usedPercent:110,resetsAt:nil,observedAt:date);expectEqual(over.remaining(at:date),0)
    }
    func testInvalidAndContextValuesAreNotQuota()throws {
        expectTrue(AgentQuotaParser.codex(codex(["primary":["used_percent":true]])).isEmpty)
        expectTrue(AgentQuotaParser.codex(codex(["primary":["used_percent":-1]])).isEmpty)
        let context=try JSONSerialization.data(withJSONObject:["context_window":["remaining_percentage":98]])
        expectTrue(AgentQuotaParser.claude(context,at:date).isEmpty)
        let invalid=AgentQuotaWindow(provider:.codex,window:"primary",minutes:300,usedPercent:.nan,resetsAt:nil,observedAt:date);expectFalse(invalid.valid)
    }
    func testClaudeStatusLineMetadataOnly()throws {
        let payload:[String:Any]=["rate_limits":["five_hour":["used_percentage":10.25,"resets_at":1793955600],"seven_day":["used_percentage":42,"resets_at":1794556800]],"context_window":["remaining_percentage":1],"content":"PRIVATE_TRANSCRIPT","api_key":"PRIVATE_CREDENTIAL"]
        let rows=AgentQuotaParser.claude(try JSONSerialization.data(withJSONObject:payload),at:date)
        expectEqual(rows.count,2);expectEqual(rows.first?.remaining(at:date),89.75)
        let cache=String(decoding:try JSONEncoder().encode(rows),as:UTF8.self);expectFalse(cache.contains("PRIVATE"));expectFalse(cache.contains("api_key"));expectFalse(cache.contains("context_window"))
    }
    func testRecentRolloutsDedupAndSparseResponses()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("showmac-quota-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:root)}
        let older=codex(["primary":["used_percent":10,"window_minutes":300],"secondary":["used_percent":20,"window_minutes":10080]],stamp:"2026-11-06T07:59:00Z")
        let latest=codex(["primary":["used_percent":30,"window_minutes":10080]])
        var lines=Data();lines.append(older);lines.append(10);lines.append(latest);lines.append(10);lines.append(Data("{\"partial\":".utf8))
        let path=root.appendingPathComponent("rollout.jsonl");try lines.write(to:path)
        let hidden=root.appendingPathComponent(".hidden")
        try FileManager.default.createDirectory(at:hidden,withIntermediateDirectories:true)
        try lines.write(to:hidden.appendingPathComponent("ignored.jsonl"))
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("linked.jsonl"),withDestinationURL:hidden.appendingPathComponent("ignored.jsonl"))
        let reader=AgentQuotaReader(),first=reader.readCodex(roots:[root]);expectEqual(first.count,1);expectEqual(first[0].usedPercent,30);expectEqual(first[0].minutes,10080)
        expectEqual(reader.readCodex(roots:[root]),first)
        try lines.write(to:root.appendingPathComponent("mirror.jsonl"));expectEqual(reader.readCodex(roots:[root]).count,1)
        try FileManager.default.removeItem(at:path);try FileManager.default.removeItem(at:root.appendingPathComponent("mirror.jsonl"));expectTrue(reader.readCodex(roots:[root]).isEmpty)
    }
    func testEveryAgentAcceptsRealWindows()throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:folder)}
        let stamp=ISO8601DateFormatter().string(from:date)
        let inputs=TokenProvider.allCases.map {agent -> [String:Any] in
            let usage:[String:Any]=["updatedAt":stamp,"primary":["remainingPercent":75,"windowMinutes":300],
                                    "secondary":["remaining":15,"limit":30,"windowMinutes":10080],
                                    "tertiary":["usedPercent":100,"title":"Monthly"],
                                    "extraRateWindows":[["id":"pro","title":"Pro","window":["usedPercent":80]]]]
            return ["provider":agent.rawValue,"usage":usage]
        }
        for (index,agent) in TokenProvider.allCases.enumerated() {
            let data=try JSONSerialization.data(withJSONObject:inputs[index])
            try data.write(to:folder.appendingPathComponent(agent.rawValue+".json"))
            expectEqual(AgentQuotaReports.parse(data,for:agent,at:date).count,4)
        }
        let windows=AgentQuotaReports.collect(native:[],folder:folder,paths:[:],shared:nil,at:date)
        expectEqual(Set(windows.map(\.provider)),Set(TokenProvider.allCases))
        expectEqual(Set(windows.map(\.id)).count,4*TokenProvider.allCases.count)
        let combined=try JSONSerialization.data(withJSONObject:["entries":inputs])
        let file=folder.appendingPathComponent("usage.json")
        try combined.write(to:file)
        let cache=AgentQuotaReports.read(file,at:date,shared:true)
        expectTrue(cache.allSatisfy{$0.origin == .codexBar})
        expectEqual(cache.count,windows.count)
        let agent=AgentQuotaReports.read(file,for:.cursor,at:date)
        expectEqual(agent.compactMap{$0.remaining(at:date)}.sorted(),[0,20,50,75])
        expectTrue(AgentQuotaReports.read(file,for:.cursor,at:date.addingTimeInterval(901)).isEmpty)
        let named=folder.appendingPathComponent("cursor.json")
        expectTrue(AgentQuotaReports.read(named,for:.gemini,at:date).isEmpty)
        let shortcut=folder.appendingPathComponent("shortcut.json")
        try FileManager.default.createSymbolicLink(at:shortcut,withDestinationURL:named)
        expectTrue(AgentQuotaReports.read(shortcut,at:date).isEmpty)
        let codex=AgentQuotaWindow(provider:.codex,window:"primary",minutes:300,usedPercent:66,resetsAt:nil,observedAt:date)
        let folder2=folder.appendingPathComponent("missing")
        let merged=AgentQuotaReports.collect(native:[codex],folder:folder2,paths:["gemini":named.path],shared:file,at:date)
        expectEqual(merged.filter{$0.provider == .codex},[codex])
        expectTrue(merged.filter{$0.provider == .gemini}.isEmpty)
        expectEqual(merged.filter{$0.provider == .cursor}.count,4)
    }
    func testReportValidationAndBudgetIsolation()throws {
        let stamp=ISO8601DateFormatter().string(from:date)
        let invalid:[[String:Any]]=[["remainingPercent":true],["remainingPercent":101],["remaining":1,"limit":0],
                                    ["usedPercent":0,"isSyntheticPlaceholder":true],["usedPercent":30,"remainingPercent":90],
                                    ["usedPercent":99,"resetsAt":stamp],["remainingPercent":-1],["context_window":90]]
        for window in invalid {
            let usage:[String:Any]=["updatedAt":stamp,"primary":window,"extraRateWindows":[["id":"pro","title":"Pro","usageKnown":false,"window":["usedPercent":0]]]]
            let data=try JSONSerialization.data(withJSONObject:["provider":"gemini","usage":usage])
            expectTrue(AgentQuotaReports.parse(data,at:date).isEmpty)
        }
        expectTrue(AgentQuotaReports.parse(Data(repeating:1,count:AgentQuotaReports.maxBytes+1)).isEmpty)
        for agent in TokenProvider.allCases {
            let budget=AgentTokenBudget(limit:1000,period:.day)
            let row=budget.window(for:agent,consumed:300,at:date)
            expectEqual(row?.origin,.budget);expectEqual(row?.remaining(at:date),70)
            expectEqual(row?.resetsAt,ElectricityPeriod.day.interval(containing:date).end)
            expectEqual(budget.window(for:agent,consumed:1100,at:date)?.remaining(at:date),0)
        }
    }
}
