// Standalone checks work with Command Line Tools alone; full Xcode/XCTest is not required.
import Foundation
import Darwin
import ThermalCore

var failures=0
func failCheck(_ message:String,file:StaticString,line:UInt) {
    failures+=1;print("FAIL \(file):\(line): \(message)")
}
func expectTrue(_ value:Bool,file:StaticString=#filePath,line:UInt=#line) {
    if !value { failCheck("expected true",file:file,line:line) }
}
func expectFalse(_ value:Bool,file:StaticString=#filePath,line:UInt=#line) { expectTrue(!value,file:file,line:line) }
func expectNil<T>(_ value:T?,file:StaticString=#filePath,line:UInt=#line) { expectTrue(value==nil,file:file,line:line) }
func expectEqual<T:Equatable>(_ a:T,_ b:T,file:StaticString=#filePath,line:UInt=#line) {
    if a != b { failCheck("\(a) != \(b)",file:file,line:line) }
}
func expectEqual(_ a:Double,_ b:Double,accuracy:Double,file:StaticString=#filePath,line:UInt=#line) {
    expectTrue(abs(a-b)<=accuracy,file:file,line:line)
}
func expectNotEqual<T:Equatable>(_ a:T,_ b:T,file:StaticString=#filePath,line:UInt=#line) { expectTrue(a != b,file:file,line:line) }
func expectThrows(_ expression:@autoclosure () throws ->Any,file:StaticString=#filePath,line:UInt=#line) {
    do { _=try expression();failCheck("expected error",file:file,line:line) } catch {}
}
@main struct CheckRunner {
    static func main() {
        let core=CoreTests(),cooling=CoolingTests(),history=HistoryTests(),curve=CurveTests()
        let checks:[(String,() throws ->Void)]=[
            ("Bound battery history, reject invalid values and preserve gaps",CareTests().chargeHistory),
            ("Battery runtime uses elapsed time and ignores duplicated telemetry",BatteryRuntimeTests().testTimeWeighting),
            ("Battery runtime clips the rolling window and uses the latest energy",BatteryRuntimeTests().testMovingWindow),
            ("Battery runtime rejects missing charge, invalid power and sampling gaps",BatteryRuntimeTests().testInvalidAndInterruptedReadings),
            ("Local photo comparison, hidden files and cancellation",CareTests().photos),
            ("Maintenance scope, exclusions, age, read-only items and cancellation",CareTests().cleanup),
            ("Applications, running checks, nested exclusions and identity at confirmation",CareTests().apps),
            ("Nested running helpers prevent app removal at scan and confirmation",CareTests().runningHelpers),
            ("Uncertain cache ownership, running apps and newly installed owners prevent cleanup",CareTests().cacheOwnership),
            ("Maintenance and storage protect the same projects including newly added markers",CareTests().projectFiles),
            ("Launch item inventory and label validation",CareTests().launch),
            ("DNS request allowlist, service changes and IP parsing",CareTests().dns),
            ("Per-core utilization and process traffic deltas",CareTests().telemetry),
            ("Finder packages and hidden ancestors block moves and duplicate selection",StorageTests().finderProtection),
            ("Cache cleanup rejects working copies, documents, packages and ambiguous descendants",CareTests().protectedTrees),
            ("Nested writes during confirmation invalidate application and maintenance moves",CareTests().lateTreeChanges),
            ("Desktop and Downloads share protected file rules at scan and confirmation",CareTests().sensitiveFiles),
            ("Ignored nested and hidden applications keep unidentified caches read-only",CareTests().excludedAppScope),
            ("Active helper paths protect host caches and executing descendants at confirmation",CareTests().activeCacheOwners),
            ("Allocated sizes, packages, hard links, project protection and scan cancellation",StorageTests().survey),
            ("Project markers protect all siblings and cancellation interrupts enumeration",StorageTests().markerOrdering),
            ("Directory and file moves, empty items, nested edits and replacement protection",StorageTests().trashDirectories),
            ("Directory boundaries, protected descendants, links and full folder listings",StorageTests().directoryGuards),
            ("Duplicate verification and trash revalidation with a simulated mover",StorageTests().duplicates),
            ("Compare both file forks and bind every removal to its reviewed keeper",StorageTests().resourceForks),
            ("Recognized builds and agent processes protect parent apps only while present",StorageTests().taskProtection),
            ("Cache maintenance commands accept no extra parameters",StorageTests().cacheProtocol),
            ("Network rates use per-interface 64-bit deltas over elapsed time",NetworkSpeedTests().testRates),
            ("Network resets, gaps and unavailable counters stay missing",NetworkSpeedTests().testDiscontinuities),
            ("Clamshell mode rejects desktops, battery power, unknown states and external owners",ClamshellTests().testPreflightAndOtherOwners),
            ("Clamshell runtime ownership verifies activation and restores on power or thermal changes",ClamshellTests().testVerifiedLifetimeAndRestoration),
            ("Partial clamshell activation and AC changes roll back",ClamshellTests().testPartialAcquisitionRollsBack),
            ("Clamshell restoration stays retryable and respects external restoration",ClamshellTests().testRestoreFailuresRemainRetryable),
            ("Clamshell commands are typed, cross-architecture and backwards compatible",ClamshellTests().testProtocolAndOldReplies),
            ("Every agent accepts independent live quota windows, reports and shared snapshots",AgentQuotaTests().testEveryAgentAcceptsRealWindows),
            ("Reject unknown, expired or ambiguous quota and isolate local budgets",AgentQuotaTests().testReportValidationAndBudgetIsolation),
            ("Reported quota periods expire without fabricated resets",AgentQuotaTests().testProviderWindowsAndExpiration),
            ("Invalid percentages and context windows are not account quota",AgentQuotaTests().testInvalidAndContextValuesAreNotQuota),
            ("Claude quota capture retains numeric metadata only",AgentQuotaTests().testClaudeStatusLineMetadataOnly),
            ("Quota rollout cache handles sparse, mirrored and partial records",AgentQuotaTests().testRecentRolloutsDedupAndSparseResponses),
            ("All upstream agent sources are exposed",TokenUsageTests().testAllUpstreamSourcesAreExposed),
            ("Open-source engine counters preserve metadata and unknown categories",TokenUsageTests().testBridgeCountersAndPrivacy),
            ("Agent engine rejects invalid protocol and counts",TokenUsageTests().testInvalidProtocolAndCounts),
            ("Agent reports preserve period and provider boundaries",TokenUsageTests().testPeriodBoundariesAndUnclassified),
            ("Cache hit rate uses weighted input and respects tool/date filters",TokenUsageTests().testCacheHitRateUsesRecordedInputAndWeightedTotals),
            ("Agent statistics aggregate models and preserve sorting/filter boundaries",TokenUsageTests().testAgentStatisticsFilterAggregateAndSort),
            ("Agent cache survives restart and preserves data on engine failure",TokenUsageTests().testCacheAndRuntimeFailure),
            ("Compressed agent cache handles restarts, truncated logs and v1 fallback",TokenUsageTests().testCacheBlocksAndSourceChanges),
            ("Token batches retain valid events, drain warnings and reject incomplete reports",TokenUsageTests().testStreamedUsage),
            ("Old counters decode and agent root overrides stay scoped",TokenUsageTests().testLegacyCountsDecodeAndSourceLocations),
            ("Power history retains original timestamps and measured peaks after compaction",ElectricityPowerTests().testRealSamplesSurviveCompaction),
            ("Power checkpoints restore exact statistics and ignore stale duplicates",ElectricityPowerTests().testIncrementalRestart),
            ("Power sample mean survives restart and compaction without averaging extrema",ElectricityPowerTests().testMeanSurvivesRestartAndCompaction),
            ("Live power follows the selected source and preserves missing intervals and measured zeros",ElectricityPowerTests().testLivePowerWindow),
            ("Power curves and inspection preserve outages and restart gaps",ElectricityPowerTests().testGapsAndRestartStaySeparate),
            ("Power history rejects invalid data and never derives legacy watts",ElectricityPowerTests().testRejectsInvalidAndDoesNotInventLegacyPower),
            ("Power integrates to kWh without mixing measurement sources",ElectricityUsageTests().testIntegrationAndSources),
            ("Electricity history excludes outages, sleep and restart gaps",ElectricityUsageTests().testOutagesSleepAndRestart),
            ("Electricity ignores invalid power, duplicate samples and backwards clocks",ElectricityUsageTests().testInvalidReadingsAndClockJumps),
            ("Electricity periods split midnight and retain DST calendar boundaries",ElectricityUsageTests().testCalendarBoundariesAndDST),
            ("Electricity archives reject corrupt and duplicate records",ElectricityUsageTests().testArchiveValidation),
            ("Named fan scenes persist curves and explicit resume intent",FanScenesTests().testSceneStorageAndRestoration),
            ("Invalid or deleted fan scenes cannot silently restore",FanScenesTests().testInvalidScenesCannotRestoreOrOverwrite),
            ("Continuous control exceeds thirty minutes and retains recovery",FanScenesTests().testContinuousControlOutlivesThirtyMinutesAndStops),
            ("Timed fan control and continuous protocol stay bounded",FanScenesTests().testTimedControlAndProtocolBoundaries),
            ("Application scenes prefer foreground and follow workload lifetime",FanAutomationTests().testForegroundPriorityAndWorkloadLifetime),
            ("Application mappings persist and move without duplicates",FanAutomationTests().testMappingsMoveAndSurviveRelaunch),
            ("Application rules reject invalid input and removed scenes",FanAutomationTests().testUntrustedRulesAreBoundedAndDeletedScenesDoNotRun),
            ("One-shot fan timers are bounded and count sleep without clock extension",FanStopTimerTests().testOneShotClockAndSleepBoundaries),
            ("Saved durations migrate back to continuous without losing scenes",FanStopTimerTests().testLegacyDurationsCannotBecomeTheNextDefault),
            ("Stable release versions compare numerically",ReleaseVersionTests().testNumericVersions),
            ("Update metadata excludes drafts, previews and malformed payloads",ReleaseVersionTests().testPublishedMetadata),
            ("All macOS versions share readable chart ticks",ChartCoordinatesTests().testSharedAxisTicks),
            ("Big Sur chart inspection preserves signed values and coordinates",ChartCoordinatesTests().testSignedValuesAndInspection),
            ("Big Sur fan dragging clamps outside the chart",ChartCoordinatesTests().testCurveDragClampsAtPlotEdges),
            ("Common sensor histories match cards and preserve signed power",CommonSensorHistoryTests().testMatchesCardsAndPreservesSignedPower),
            ("Common sensor outages and sleep preserve gaps and known cards",CommonSensorHistoryTests().testOutagesAndSleepBreakLinesWithoutLosingCards),
            ("Common sensor windows bound retention and ignore stale samples",CommonSensorHistoryTests().testTimeWindowsRetentionAndOutOfOrderSamples),
            ("Sensor names respect platform, case and measurement kind",SensorCatalogTests().testPlatformAndCaseSensitiveNames),
            ("Common readings preserve sources, missing values and real zero power",SensorCatalogTests().testCommonReadingsUseRecognizedSources),
            ("Temperature control uses known platform-specific CPU and GPU probes",SensorCatalogTests().testTemperatureSourcesMatchKnownPlatformProbes),
            ("IORegistry ignores non-finite and out-of-range firmware limits",SensorInventoryTests().testRegistryLimitsRejectInvalidNumbers),
            ("Hourly archive excludes readings outside both window edges",SensorInventoryTests().testSensorArchiveFiltersPartialHours),
            ("Hourly archive stores per-sample maxima, fan zeroes and gaps",SensorInventoryTests().testSensorArchiveUsesPerSampleMaxima),
            ("Smart battery fills each missing rail without replacing SMC zero",SensorInventoryTests().testIndependentPowerFallbacks),
            ("Platform power validates signed battery current, contracts and history",SensorInventoryTests().testPlatformPowerAndHistory),
            ("Display counters and accessory sensors ignore inactive sessions",SensorInventoryTests().testPlatformDisplayAndAccessories),
            ("Adreno clock range and memory use explicit driver fields",SensorInventoryTests().testAdrenoClockRangeAndMemory),
            ("Physical sensor formats preserve signed values and reject invalid flags",SensorInventoryTests().testPhysicalFormatsAndMissingValues),
            ("Sensor inventory is complete and decodes legacy snapshots",SensorInventoryTests().testCompleteInventoryAndBackwardCompatibility),
            ("Fan progress reports verified targets and thermal override",FanTelemetryTests().testProgressFollowsVerifiedTargetsAndProtection),
            ("High temperature with low fan speed needs actual evidence",FanTelemetryTests().testHighTemperatureAndLowFanObservationRequiresEvidence),
            ("Fan session telemetry preserves reply compatibility",FanTelemetryTests().testReplyMetadataCompatibility),
            ("RPM input honors rated ranges and high-temperature ramp",FanTelemetryTests().testRPMInputUsesRatedRangeAndThermalRamp),
            ("Expiry or cancellation during a write permits only rollback",curve.testSlowWritesStopAtLeaseBoundary),
            ("Continuous fan curve edits preserve decimals and persistence",curve.testContinuousEditingAndPersistence),
            ("Maximum fan curve point sets a monotonic adjustable ceiling",curve.testMaximumPointLowersCurveCeiling),
            ("Capped fan curves retain full-speed thermal protection",curve.testCappedCurveStillUsesThermalProtection),
            ("CPU and GPU share a curve using the hotter source",curve.testCPUAndGPUShareOneCurveUsingHighestTemperature),
            ("GPU curves retain cross-component protection and missing-source recovery",curve.testGPUCurveDoesNotIgnoreOtherComponentProtection),
            ("Unsupported Turbo is omitted from temperature timeline labels",NativeControlTests().testUnsupportedTurboLabels),
            ("ARM direct fan mode preserves original automatic state",AppleSiliconFanTests().testDirectAndOriginalModeRestore),
            ("ARM automatic restore is idempotent and cancellation stops handoff retries",AppleSiliconFanTests().testAutoRetryPreservesOriginalAndCancelledHandoff),
            ("ARM global handoff releases only after all fans restore",AppleSiliconFanTests().testHandoffSharedUntilAllFansRestore),
            ("ARM failed acquisition rolls back handoff",AppleSiliconFanTests().testFailedAcquisitionReleasesHandoff),
            ("ARM rejects occupied and unknown fan modes",AppleSiliconFanTests().testExistingOwnerAndUnknownModesAreRejected),
            ("ARM handoff releases after mode restore failure",AppleSiliconFanTests().testReleaseAttemptedAfterModeRestoreFailure),
            ("ARM release failures remain visible and retryable",AppleSiliconFanTests().testReleaseFailureIsReportedAndRetryable),
            ("ARM failed restore retains original mode for retry",AppleSiliconFanTests().testFailedRestoreRetainsOriginalForRetry),
            ("ARM handoff cannot masquerade as system automatic",AppleSiliconFanTests().testHandoffCannotMasqueradeAsSystemAutomatic),
            ("ARM lowercase mode without handoff flag",AppleSiliconFanTests().testLowercaseAndNoHandoffFirmware),
            ("ARM slow writes respect acquisition deadline",AppleSiliconFanTests().testSlowWritesRespectDeadline),
            ("ARM helper rejects Turbo and power requests",AppleSiliconFanTests().testARMRequestBoundary),

            ("CPU display bands respect thresholds and sustained duration",CPULoadBandsTests().testThresholdsAndDuration),
            ("CPU display bands reset across gaps and invalid samples",CPULoadBandsTests().testGapsAndMissingResetSustainedTime),
            ("CPU color runs preserve transitions and actual samples",CPULoadBandsTests().testRunsKeepTransitionsAndActualSamples),
            ("Widget state transitions coalesce without losing confirmation",WidgetTests().testReloadCoalescingKeepsConfirmedState),
            ("Widget freshness, missing readings and bounded fans",WidgetTests().testFreshnessAndMissingValues),
            ("Battery runtime survives widget storage and expires with the sample",WidgetTests().testBatteryRuntime),
            ("Widget schema, bounded histories and atomic roundtrip",WidgetTests().testBoundedRoundtripAndAtomicStorage),
            ("Custom widget layouts, legacy defaults and metric bounds",WidgetTests().testCustomLayoutsAndReadings),
            ("Widget URLs only allow safe navigation",WidgetTests().testNavigationOnlyURLs),
            ("Live windows keep inclusive bounds across repeated buffer compactions",MetricHistoryTests().testRollingWindowBoundaries),
            ("Plot preserves extrema and actual segment boundaries",MetricHistoryTests().testPlotPreservesPeaksAndSegments),
            ("Plot inspection rejects missing and distant samples",MetricHistoryTests().testPlotInspectionRejectsGaps),
            ("Fixed and automatic plot scales remain readable",MetricHistoryTests().testPlotScalesRemainReadable),
            ("Metric history preserves missing values and sample gaps",MetricHistoryTests().testMissingAndSampleGaps),
            ("Metric history is bounded and keeps actual sample timestamps",MetricHistoryTests().testBoundedHistoryAndActualTimestamps),
            ("Diagnostic metrics capture the exact evidence used by rules",DiagnosticTests().testMetricsMatchRuleEvidence),
            ("Stale, missing and invalid diagnostic metrics stay unavailable",DiagnosticTests().testStaleAndInvalidMetricsStayUnavailable),
            ("Diagnosis normal state and Turbo independence",DiagnosticTests().testNormalAndTurboIndependence),
            ("Diagnosis distinguishes sustained, stale and completed CPU work",DiagnosticTests().testSustainedVersusShortCPU),
            ("Diagnosis heat duration resets across sample gaps",DiagnosticTests().testHeatDurationAndGapReset),
            ("Elevated temperature is observed without a false fault",DiagnosticTests().testElevatedTemperatureIsObservation),
            ("Diagnosis uses native memory/thermal evidence and priority",DiagnosticTests().testThermalAndMemoryPriorities),
            ("Wake requests and disk transfers are informational",DiagnosticTests().testWakeAndDiskAreInformation),
            ("Battery advice only prepares a reviewable plan",DiagnosticTests().testBatteryOnlyPreparesPlan),
            ("Missing diagnosis data never implies healthy or zero",DiagnosticTests().testMissingAndStaleNeverHealthy),
            ("Disk counter units, PID identity and app grouping",DiagnosticTests().testDiskCountersAndGroupedActivity),
            ("Optimization baseline excludes authorization wait",DiagnosticTests().testBaselineUsesActualWriteTime),
            ("Power settings parser preserves unknown fields",PowerTests().testSettingsParsing),
            ("Power scopes, noops and Turbo independence",PowerTests().testPowerScopesAndNoops),
            ("Power preflight blocks stale supply, wake tasks and unreadable settings",PowerTests().testPowerPreflight),
            ("Partial power write failure rolls back all attempted settings",PowerTests().testPartialPowerRollback),
            ("Turbo failure rolls back system power settings",PowerTests().testTurboTransactionRollback),
            ("Power restore preserves external changes and is repeatable",PowerTests().testRestorePreservesExternalChanges),
            ("Power protocol and durable backup validation",PowerTests().testPowerProtocolValidation),
            ("Optimization comparison respects battery coverage",PowerTests().testComparisonCoverage),
            ("Sustained CPU activity groups helpers and weights time",EnergyTests().testWeightedGrouping),
            ("Sustained activity expires partial intervals",EnergyTests().testPartialIntervalExpiry),
            ("Sustained activity excludes exited and reused identities",EnergyTests().testExitedAndReusedIdentities),
            ("Sustained activity preserves gaps and unknown coverage",EnergyTests().testSamplingGapsAndUnavailableData),
            ("Mode history boundaries and gaps",{
                var h=ModeHistory();let t=Date(timeIntervalSince1970:1000)
                h.append(date:t,mode:"自动",session:nil,temperature:60,load:20)
                h.append(date:t.addingTimeInterval(2),mode:"自动",session:nil,temperature:62,load:22)
                expectEqual(h.records[1].elapsed,2)
                expectEqual(h.records[0].segment,h.records[1].segment)
                h.append(date:t.addingTimeInterval(4),mode:"性能",session:"a",temperature:65,load:30)
                expectEqual(h.records[2].elapsed,0)
                expectNotEqual(h.records[1].segment,h.records[2].segment)
                h.append(date:t.addingTimeInterval(6),mode:nil,session:nil,temperature:65,load:30)
                expectEqual(h.records.count,3)
                h.append(date:t.addingTimeInterval(8),mode:"性能",session:"a",temperature:66,load:30)
                expectNotEqual(h.records[2].segment,h.records[3].segment)
                h.append(date:t.addingTimeInterval(40),mode:"性能",session:"a",temperature:67,load:30)
                expectEqual(h.records.last!.elapsed,0)
                h.append(date:t.addingTimeInterval(1900),mode:"静音",session:"b",temperature:55,load:10)
                expectEqual(h.records.count,1)
            }),
            ("Operation issue presentation preserves recovery priority",{
                expectEqual(OperationIssue("0:492 execution error: SMC F0Tg 回读不一致").title,"风扇设置尚未确认")
                expectEqual(OperationIssue("SMC F0Tg 回读不一致；恢复自动风扇失败").title,"系统自动风扇未确认恢复")
                expectEqual(OperationIssue("User canceled. (-128)").title,"授权已取消")
                expectEqual(OperationIssue("unrecognized failure").title,"操作未完成")
            }),
            ("Battery power sign and unavailable readings",{
                expectEqual(SystemTelemetry.watts(millivolts:12000,milliamps:-2000),-24)
                expectEqual(SystemTelemetry.watts(millivolts:12000,milliamps:0),0)
                expectNil(SystemTelemetry.watts(millivolts:nil,milliamps:100))
                expectNil(SystemTelemetry.watts(millivolts:12000,milliamps:Double.nan))
                expectNil(SystemTelemetry.watts(millivolts:12000,milliamps:Double(UInt64.max)))
            }),
            ("Hourly sensor aggregation keeps 30 days, mean/min/max and gaps",{
                var h=HourlySensors()
                let base=Date(timeIntervalSince1970:1750000000)
                // Three samples in hour 0, one sample in hour 2 (hour 1 is empty).
                h.record(value:50,at:base,id:"temperature:TC0Q")
                h.record(value:60,at:base.addingTimeInterval(120),id:"temperature:TC0Q")
                h.record(value:70,at:base.addingTimeInterval(240),id:"temperature:TC0Q")
                h.record(value:90,at:base.addingTimeInterval(2*3600+60),id:"temperature:TC0Q")
                // Query 6 hours. Expect hour buckets aligned to 3600s boundaries.
                let points=h.points(for:"temperature:TC0Q",minutes:6*60)
                expectTrue(points.contains{$0.value != nil})
                // Mean of first bucket = 60 (Welford mean update).
                let nonNil=points.compactMap{$0.value}
                expectEqual(nonNil.count,2)
                // Sanity: among points we have 60 and 90, and at least one nil (hour gap).
                expectTrue(nonNil.contains{abs($0-60)<0.001})
                expectTrue(nonNil.contains{abs($0-90)<0.001})
                expectTrue(points.contains{$0.value==nil})
            }),
            ("Hourly sensor prunes buckets older than 30 days",{
                var h=HourlySensors()
                let now=Date()
                let ancient=now.addingTimeInterval(-45*24*3600)
                let recent=now.addingTimeInterval(-1*24*3600)
                h.record(value:10,at:ancient,id:"temperature:TC0Q")
                h.record(value:90,at:recent,id:"temperature:TC0Q")
                expectTrue(h.extent(for:"temperature:TC0Q") != nil)
                h.prune(now:now)
                // Only the recent bucket survives.
                if let ext=h.extent(for:"temperature:TC0Q") {
                    let midpoint=Date(timeIntervalSince1970:(ext.first.timeIntervalSince1970+ext.last.timeIntervalSince1970)/2)
                    expectTrue(abs(midpoint.timeIntervalSince(recent))<2*3600)
                } else {
                    failCheck("recent bucket was pruned incorrectly",file:#filePath,line:#line)
                }
            }),
            ("Hourly sensor archive roundtrip preserves data",{
                var h=HourlySensors()
                let t=Date(timeIntervalSince1970:1750000000)
                h.record(value:50,at:t,id:"power:PSTR")
                h.record(value:60,at:t.addingTimeInterval(60),id:"power:PSTR")
                h.record(value:75,at:t.addingTimeInterval(3600),id:"power:PSTR")
                let archived=h.archive
                let restored=try HourlySensors(archive:archived)
                let pts=restored.points(for:"power:PSTR",minutes:120)
                let values=pts.compactMap{$0.value}
                expectTrue(values.count>=2)
                expectTrue(values.contains{abs($0-55)<0.001})
                expectTrue(values.contains{abs($0-75)<0.001})
            }),
            ("Turbo changes create distinct chart segments",NativeControlTests().testTurboSegments),
            ("Per-process CPU units and PID reuse",NativeControlTests().testProcessCPUAccounting),
            ("Native process scanner reads live process counters",NativeControlTests().testNativeProcessSampler),
            ("Sensor selection and missing-source gaps",NativeControlTests().testSourcesAndGaps),
            ("Timeline decimation preserves peaks and boundaries",NativeControlTests().testDecimationPreservesExtremes),
            ("Native control allowlist and bidirectional framing",NativeControlTests().testAllowlistAndFraming),
            ("Confirmation only follows all verified fan writes",NativeControlTests().testAppliedOnlyAfterVerifiedWrites),
            ("Switch curves without releasing fans or rewriting unchanged targets",FanControlSessionTests().testSwitchKeepsOwnershipAndConfirmsNewTargets),
            ("Live curve changes abort on external control, failed writes or lost sensors",FanControlSessionTests().testSwitchRejectsLostOwnershipAndRollsBack),
            ("Switching resamples heat protection and Auto can retry restoration",FanControlSessionTests().testSwitchUsesFreshThermalProtectionAndRetriesFailedAuto),
            ("Small edits take effect and short timers expire between normal samples",FanControlSessionTests().testSmallEditAndShortDeadline),
            ("One-second fan updates preserve cooldown and raise immediately",FanControlSessionTests().testFrequentUpdatesKeepCooldownRate),
            ("A brief thermal spike clears without a long high-speed tail",curve.testThermalSpikeReturnsToCurve),
            ("Stable minor changes reach the curve without chasing single-sample noise",curve.testStableSmallChangesConvergeWithoutChasingNoise),
            ("CPU normalization",core.testNormalizedCPUUsageAndZeroDelta),
            ("CPU counter rollover",core.testCPUCounterRollover),
            ("Turbo versus system limits",core.testTurboDisabledDoesNotImplySystemThrottling),
            ("Missing metrics",core.testMissingLimitsStayUnknown),
            ("Evidence-based attribution",core.testAttributionRequiresEvidence),
            ("Delayed SMC commits and bounded mismatch",{
                var clock=0.0
                expectTrue(SMCVerification.waitFor(1,now:{clock},read:{clock>=0.6 ? 1:0},wait:{clock+=0.05}))
                expectTrue(clock>=0.65)
                clock=0
                expectFalse(SMCVerification.waitFor(1,now:{clock},read:{0},wait:{clock+=0.05}))
                expectTrue(clock>=2 && clock<2.1)
                clock=0
                expectFalse(SMCVerification.waitFor(1,now:{clock},read:{clock==0 ? 1:0},wait:{clock+=0.05}))
                clock=0
                expectFalse(SMCVerification.waitFor(1,now:{clock},read:{nil},wait:{clock+=0.05}))
            }),
            ("Fan mode semantics preserve unknown and system states",{
                expectEqual(SMCVerification.manualState(local:0,flags:nil,id:0),false)
                expectEqual(SMCVerification.manualState(local:1,flags:nil,id:0),true)
                expectEqual(SMCVerification.manualState(local:3,flags:nil,id:0),false)
                expectNil(SMCVerification.manualState(local:2,flags:nil,id:0))
                expectEqual(SMCVerification.manualState(local:nil,flags:2,id:1),true)
                expectEqual(SMCVerification.manualState(local:nil,flags:2,id:0),false)
                expectNil(SMCVerification.manualState(local:nil,flags:nil,id:0))
            }),
            ("SMC numeric encoding",core.testSMCNumberEncoding),
            ("Shell quoting",core.testShellQuotingDoesNotInterpolate),
            ("Command timeout",core.testCommandTimeout),
            ("Cooling expiry and write ordering",cooling.testExpirationRestoresAllAndManualPrecedesTarget),
            ("Automatic SMC target ownership and failed target rollback",cooling.testSMCWithAutomaticTargetOwnership),
            ("Partial activation rollback",cooling.testPartialWriteFailureRollsBackBothFans),
            ("Pre-start cancellation",cooling.testCancellationBeforeStartHasNoWrites),
            ("Owner exit / stop",cooling.testOwnerExitOrStopRestoresAutomatic),
            ("Sleep lease expiry",cooling.testSleepDoesNotExtendLease),
            ("Invalid/manual preflight rejection",cooling.testManualModeAndInvalidRPMRefuseBeforeWrites),
            ("Restore failure isolation",cooling.testRestoreFailureStillAttemptsOtherFan),
            ("Turbo curve segments and alignment",history.testSwitchCreatesIndependentSegmentsAndAlignedTime),
            ("Curve gaps and missing data",history.testUnknownMissingAndGapBreakCurves),
            ("No invented comparison samples",history.testMissingComparisonNotInvented),
            ("Three visible energy policies",{
                expectEqual(ThermalProfile.energyModes,[.eco,.performance,.quiet])
                expectTrue(ThermalProfile.eco.disablesTurbo)
                expectTrue(ThermalProfile.quiet.disablesTurbo)
                expectFalse(ThermalProfile.performance.disablesTurbo)
                try ThermalProfile.eco.curve.validate()
                expectTrue(ThermalProfile.quiet.curve.percent(at:70)<ThermalProfile.eco.curve.percent(at:70))
                expectTrue(ThermalProfile.performance.curve.percent(at:70)>ThermalProfile.eco.curve.percent(at:70))
            }),
            ("Manual fan curve preserves thermal protection",{
                for value in [0.0,50,100,-10,110,Double.nan] {
                    let c=FanCurve.manual(percent:value)
                    try c.validate()
                    expectEqual(c.percent(at:95),100)
                }
                let c=FanCurve.manual(percent:40)
                expectEqual(c.percent(at:50),40)
                expectEqual(c.percent(at:80),40)
                expectTrue(c.percent(at:85)>40)
                let fans=FakeFans();fans.rejectAutomaticTargetWrites=true;var clock=0.0
                try CurveLease.run(hardware:fans,curve:c,duration:4,sample:{curve.snapshot(clock<2 ? 50:95)},now:{clock},isCancelled:{false},wait:{clock+=2})
                expectEqual(fans.targets,[5500,5500]);expectEqual(fans.modes,[false,false])
            }),
            ("Fan curve validation and interpolation",curve.testPresetValidationAndInterpolation),
            ("Fan safety overrides and rated RPM",curve.testSafetyOverridesAndRatedRPM),
            ("Dynamic fan curve and cleanup",curve.testDynamicCurveAndCleanup),
            ("Missing control sensor recovery",curve.testMissingSensorRestoresAutomatic),
            ("GPU unavailability and partial writes",curve.testGPUUnavailableAndPartialWriteFailure),
            ("Sensor category mapping",curve.testStorageClassificationDoesNotMislabelPalmRest)
        ]
        for (name,run) in checks {
            let before=failures
            do { try run() } catch { failCheck(error.localizedDescription,file:#filePath,line:#line) }
            print("\(failures==before ? "PASS":"FAIL"): \(name)")
        }
        print("\(checks.count) checks; \(failures) failures. No hardware writes performed.")
        exit(failures==0 ? 0:1)
    }
}
