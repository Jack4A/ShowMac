import Foundation
import ThermalCore

struct TokenUsageTests {
    func payload(_ events:[[String:Any]]=[])->Data {
        try! JSONSerialization.data(withJSONObject:["version":1,"engine":"tokscale","commit":AgentUsageEngine.commit,"sources":TokenProvider.allCases.map{["provider":$0.rawValue,"state":"ready","records":events.count] as [String:Any]},"events":events])
    }
    func event(_ provider:String="opencode",input:Int64=60,other:Int64=7)->[String:Any] {
        ["id":"request","provider":provider,"timestampMs":1793923200000,"model":"example","input":input,"output":5,"cacheRead":30,"cacheWrite":20,"reasoning":0,"unclassified":other]
    }
    func testAllUpstreamSourcesAreExposed()throws {
        expectEqual(TokenProvider.allCases.count,60)
        expectEqual(Set(TokenProvider.allCases.map(\.rawValue)).count,60)
        let snapshot=try AgentUsageEngine.decode(payload())
        expectEqual(snapshot.sourceStates.count,60)
    }
    func testBridgeCountersAndPrivacy()throws {
        let snapshot=try AgentUsageEngine.decode(payload([event(),event()]))
        expectEqual(snapshot.events.count,1);expectEqual(snapshot.events[0].counts.total,72)
        expectEqual(snapshot.events[0].counts.input,60);expectEqual(snapshot.events[0].counts.unclassified,7)
        let date=snapshot.events[0].date
        expectEqual(date,Date(timeIntervalSince1970:1793923200))
        let encoded=String(decoding:try JSONEncoder().encode(snapshot),as:UTF8.self)
        expectFalse(encoded.contains("content"));expectFalse(encoded.contains("projectPath"))
    }
    func testInvalidProtocolAndCounts()throws {
        var object=try JSONSerialization.jsonObject(with:payload()) as! [String:Any]
        object["commit"]="unexpected"
        expectThrows(try AgentUsageEngine.decode(JSONSerialization.data(withJSONObject:object)))
        var invalid=event();invalid["input"] = -1
        let snapshot=try AgentUsageEngine.decode(payload([invalid]));expectTrue(snapshot.events.isEmpty);expectEqual(snapshot.malformed,1)
        object["commit"]=AgentUsageEngine.commit;object["sources"]=[]
        expectThrows(try AgentUsageEngine.decode(JSONSerialization.data(withJSONObject:object)))
    }
    func testPeriodBoundariesAndUnclassified()throws {
        let snapshot=try AgentUsageEngine.decode(payload([event("gemini")]))
        let start=snapshot.events[0].date,range=DateInterval(start:start,duration:3600)
        let report=TokenUsageReport(events:snapshot.events,in:range,provider:.gemini,intervals:[range])
        expectEqual(report.counts.total,72);expectEqual(report.counts.cacheRead,30)
        expectTrue(TokenUsageReport(events:snapshot.events,in:DateInterval(start:start.addingTimeInterval(3600),duration:3600),intervals:[]).events.isEmpty)
        expectTrue(TokenUsageReport(events:snapshot.events,in:range,provider:.codex,intervals:[range]).events.isEmpty)
    }
    func testCacheHitRateUsesRecordedInputAndWeightedTotals()throws {
        expectEqual(TokenCounts(input:100,output:900,cacheRead:40,cacheWrite:20).cacheHitRate,0.4)
        expectEqual(TokenCounts(input:100,cacheRead:0).cacheHitRate,0)
        expectEqual(TokenCounts(input:100,cacheRead:100).cacheHitRate,1)
        expectEqual(TokenCounts().cacheHitRate,nil)
        expectEqual(TokenCounts(input:0,cacheRead:1).cacheHitRate,nil)
        expectEqual(TokenCounts(input:10,cacheRead:11).cacheHitRate,nil)
        expectEqual(TokenCounts(input:10,cacheRead:-1).cacheHitRate,nil)
        expectEqual(TokenCounts(input:2_000_000_000_000,cacheRead:1_000_000_000_000).cacheHitRate,0.5)
        let date=Date(timeIntervalSince1970:1793923200),range=DateInterval(start:Date(timeIntervalSince1970:1793923200),duration:3600)
        let events=[TokenUsageEvent(id:"a",provider:.codex,date:date,model:"sample",counts:TokenCounts(input:100,cacheRead:90)),TokenUsageEvent(id:"b",provider:.codex,date:date,model:"sample",counts:TokenCounts(input:900,cacheRead:90)),TokenUsageEvent(id:"other",provider:.claude,date:date,model:"sample",counts:TokenCounts(input:1000,cacheRead:1000)),TokenUsageEvent(id:"outside",provider:.codex,date:range.end,model:"sample",counts:TokenCounts(input:1000,cacheRead:1000))]
        let report=TokenUsageReport(events:events,in:range,provider:.codex,intervals:[range])
        expectEqual(report.counts.cacheHitRate,0.18)
        expectEqual(report.counts.input,1000);expectEqual(report.counts.cacheRead,180)
    }
    func testAgentStatisticsFilterAggregateAndSort()throws {
        let date=Date(timeIntervalSince1970:1793923200),range=DateInterval(start:Date(timeIntervalSince1970:1793923200),duration:3600)
        let events=[
            TokenUsageEvent(id:"a",provider:.codex,date:date,model:"one",counts:TokenCounts(input:100,output:10,cacheRead:90)),
            TokenUsageEvent(id:"b",provider:.codex,date:date,model:"two",counts:TokenCounts(input:900,output:10,cacheRead:90)),
            TokenUsageEvent(id:"c",provider:.claude,date:date,model:"sample",counts:TokenCounts(input:300,output:50,cacheRead:240)),
            TokenUsageEvent(id:"d",provider:.gemini,date:date,model:"sample",counts:TokenCounts(output:5)),
            TokenUsageEvent(id:"outside",provider:.claude,date:range.end,model:"sample",counts:TokenCounts(input:9000))]
        let report=TokenUsageReport(events:events,in:range,intervals:[range])
        expectEqual(report.agents.count,3)
        let codex=report.agents.first{$0.provider == .codex}!
        expectEqual(codex.counts.input,1000);expectEqual(codex.counts.cacheHitRate,0.18);expectEqual(codex.requests,2)
        expectEqual(report.sortedAgents().map(\.provider),[.codex,.claude,.gemini])
        expectEqual(report.sortedAgents(by:.input,ascending:true).map(\.provider),[.gemini,.claude,.codex])
        expectEqual(report.sortedAgents(by:.output).map(\.provider),[.claude,.codex,.gemini])
        expectEqual(report.sortedAgents(by:.cacheHitRate).map(\.provider),[.claude,.codex,.gemini])
        expectEqual(report.sortedAgents(by:.cacheHitRate,ascending:true).map(\.provider),[.codex,.claude,.gemini])
        expectEqual(report.sortedAgents(by:.name,ascending:true).map(\.provider),[.claude,.codex,.gemini])
        let selected=TokenUsageReport(events:events,in:range,provider:.claude,intervals:[range])
        expectEqual(selected.agents.map(\.provider),[.claude]);expectEqual(selected.counts.total,350)
        expectEqual(selected.buckets.first?.counts.total,350);expectEqual(selected.models.count,1)
        let empty=TokenUsageReport(events:events,in:DateInterval(start:range.end,duration:1),provider:.codex,intervals:[])
        expectTrue(empty.sortedAgents().isEmpty)
        let ties=TokenUsageReport(events:[TokenUsageEvent(id:"tie-b",provider:.gemini,date:date,model:"",counts:TokenCounts(output:10)),TokenUsageEvent(id:"tie-a",provider:.claude,date:date,model:"",counts:TokenCounts(output:10))],in:range,intervals:[])
        expectEqual(ties.sortedAgents(by:.cacheHitRate).map(\.id),["claude","gemini"])
        expectEqual(ties.sortedAgents(by:.total,ascending:true).map(\.id),["claude","gemini"])
    }
    func testCacheAndRuntimeFailure()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("showmac-engine-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:root)}
        let fixture=root.appendingPathComponent("fixture.json"),script=root.appendingPathComponent("engine"),cache=root.appendingPathComponent("cache.json")
        try payload([event()]).write(to:fixture)
        try "#!/bin/sh\n/bin/cat '\(fixture.path)'\n".write(to:script,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
        var environment:[String:String]=["PATH":"/usr/bin:/bin"]
        for provider in TokenProvider.allCases {environment[provider.environmentKey]=root.appendingPathComponent(provider.rawValue).path}
        let reader=AgentUsageEngine(executable:script,cacheURL:cache)
        let first=reader.scan(environment:environment);expectEqual(first.events.count,1);expectEqual(first.unreadable,0)
        let restored=AgentUsageEngine(executable:script,cacheURL:cache)
        expectEqual(restored.scan(environment:environment).events,first.events)
        try FileManager.default.removeItem(at:script)
        let failed=restored.scan(environment:environment);expectEqual(failed.events.count,1);expectTrue(failed.unreadable>0)
        expectEqual(failed.engineFailure,.missing)
        expectEqual(failed.scannedAt,first.scannedAt)
        try "#!/bin/sh\nexit 1\n".write(to:script,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
        expectEqual(restored.scan(environment:environment).engineFailure,.scanFailed)
        try "#!/bin/sh\n/bin/cat '\(fixture.path)'\n".write(to:script,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
        expectTrue(restored.scan(environment:environment).engineFailure==nil)
    }
    func testCacheBlocksAndSourceChanges()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("showmac-token-blocks-"+UUID().uuidString)
        let logs=root.appendingPathComponent("codex"),nested=logs.appendingPathComponent("2026/12")
        try FileManager.default.createDirectory(at:nested,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:root)}
        let log=nested.appendingPathComponent("rollout.jsonl"),cache=root.appendingPathComponent("cache.json")
        let script=root.appendingPathComponent("engine"),fixture=root.appendingPathComponent("events.json")
        try "#!/bin/sh\n/bin/cat '\(fixture.path)'\n".write(to:script,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
        var environment=[String:String]()
        for provider in TokenProvider.allCases {environment[provider.environmentKey]=root.appendingPathComponent(provider.rawValue).path}
        var rows=(0..<2060).map {i -> [String:Any] in
            var item=event("codex")
            item["id"]="entry-\(i)";item["timestampMs"]=1793923200000+i
            return item
        }
        try payload(rows).write(to:fixture)
        try Data([1]).write(to:log)
        try FileManager.default.createSymbolicLink(at:logs.appendingPathComponent("loop"),withDestinationURL:root)
        let engine=AgentUsageEngine(executable:script,cacheURL:cache)
        let initial=engine.scan(environment:environment)
        expectEqual(initial.fileCount,1)
        expectEqual(initial.events.count,2060)
        let original=try Data(contentsOf:cache)
        expectTrue(original.count < (try JSONEncoder().encode(initial)).count/2)
        let attributes=try FileManager.default.attributesOfItem(atPath:cache.path)
        expectEqual((attributes[.posixPermissions] as? NSNumber)?.intValue,0o600)
        let restored=AgentUsageEngine(executable:script,cacheURL:cache).scan(environment:environment)
        expectEqual(restored.unchangedFiles,1);expectEqual(restored.events,initial.events)

        // Change a full block and shorten the last one. All other values must survive.
        rows[1025]["output"]=91
        rows.removeLast(5)
        try payload(rows).write(to:fixture)
        try Data([1,2]).write(to:log,options:.atomic)
        let changed=engine.scan(environment:environment)
        expectEqual(changed.events.count,2055)
        expectEqual(changed.events.dropFirst(1025).first?.counts.output,91)
        expectEqual(AgentUsageEngine(executable:script,cacheURL:cache).scan(environment:environment).events,changed.events)
        try FileManager.default.removeItem(at:log)
        try payload().write(to:fixture)
        expectTrue(engine.scan(environment:environment).events.isEmpty)

        var damaged=try JSONSerialization.jsonObject(with:original) as! [String:Any]
        damaged["blocks"]=[Data([1,2,3]).base64EncodedString(), "", ""]
        try JSONSerialization.data(withJSONObject:damaged).write(to:cache,options:.atomic)
        expectTrue(AgentUsageEngine(executable:script,cacheURL:cache).scan(environment:environment).events.isEmpty)
        // A v1 cache must still provide the last good data after an engine failure.
        let legacy:[String:Any]=["version":1,"fingerprint":"legacy","snapshot":try JSONSerialization.jsonObject(with:JSONEncoder().encode(initial))]
        try JSONSerialization.data(withJSONObject:legacy).write(to:cache,options:.atomic)
        try FileManager.default.removeItem(at:script)
        let fallback=AgentUsageEngine(executable:script,cacheURL:cache).scan(environment:environment)
        expectEqual(fallback.engineFailure,.missing);expectEqual(fallback.events,initial.events)
    }
    func testStreamedUsage()throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("showmac-stream-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer{try? FileManager.default.removeItem(at:root)}
        let fixture=root.appendingPathComponent("stream"),script=root.appendingPathComponent("engine")
        let source=root.appendingPathComponent("codex")
        var environment=[String:String]()
        for provider in TokenProvider.allCases {environment[provider.environmentKey]=root.appendingPathComponent(provider.rawValue).path}
        try Data([1]).write(to:source)
        let header:[String:Any]=["version":1,"commit":AgentUsageEngine.commit,"engine":"tokscale","events":[],
            "sources":TokenProvider.allCases.map{["provider":$0.rawValue,"records":$0 == .codex ? 1025:0,"state":"ready"] as [String:Any]}]
        var stream=Data("SM2\n".utf8)
        stream.append(try JSONSerialization.data(withJSONObject:header));stream.append(10)
        let batch=(0..<1024).map {i -> [String:Any] in
            var row=event("codex")
            row["id"]="event-\(i)";row["timestampMs"]=1793923200000-i
            return row
        }
        let fields=["id","provider","timestampMs","model","input","output","cacheRead","cacheWrite","reasoning","unclassified"]
        let rows=batch.map{event in fields.map{event[$0]!}}
        stream.append(try JSONSerialization.data(withJSONObject:rows));stream.append(10)
        let truncated=stream
        stream.append(try JSONSerialization.data(withJSONObject:[rows[0]]));stream.append(10)
        let reference=try AgentUsageEngine.decode(payload(batch))
        expectEqual(try AgentUsageEngine.decode(stream).events,reference.events)
        expectThrows(try AgentUsageEngine.decode(truncated))
        expectThrows(try AgentUsageEngine.decode(stream.dropLast()))
        expectThrows(try AgentUsageEngine.decode(stream+Data("[{}]\n".utf8)))
        try stream.write(to:fixture)
        // Write more than a pipe buffer to both channels, with a split marker.
        let body="""
        #!/bin/sh
        test "$1" = "--stream" || exit 2
        printf 'SM'
        echo 'Warning: fixture' >&2
        /usr/bin/head -c 327680 /dev/zero >&2
        /usr/bin/tail -c +3 '\(fixture.path)'
        """
        try body.write(to:script,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
        let engine=AgentUsageEngine(executable:script)
        let result=engine.scan(environment:environment)
        expectNil(result.engineFailure);expectEqual(result.malformed,1);expectEqual(result.events,reference.events)
        try truncated.write(to:fixture)
        try Data([1,2]).write(to:source)
        let failed=engine.scan(environment:environment)
        expectEqual(failed.engineFailure,.scanFailed);expectEqual(failed.events,reference.events)
    }
    func testLegacyCountsDecodeAndSourceLocations()throws {
        let data=Data("{\"input\":60,\"output\":5,\"cacheRead\":30,\"cacheWrite\":20,\"reasoning\":0}".utf8)
        let counts=try JSONDecoder().decode(TokenCounts.self,from:data);expectEqual(counts.total,65);expectEqual(counts.unclassified,0)
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("showmac-source-"+UUID().uuidString)
        try FileManager.default.createDirectory(at:root.appendingPathComponent("sessions"),withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:root)}
        expectTrue(TokenProvider.codex.roots(environment:["CODEX_HOME":root.path]).contains(root.appendingPathComponent("sessions")))
        expectTrue(TokenProvider.cursor.requiresCache)
    }
}
