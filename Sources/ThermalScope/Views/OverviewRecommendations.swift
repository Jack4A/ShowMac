import SwiftUI
import ThermalCore

extension DiagnosticReport {
    var priorityFinding:DiagnosticFinding? {findings.first{$0.severity != .information}}
}

/// A system limit may be reported on a Mac that has no readable temperature sensors.
struct FindingActionButton:View {
    @ObservedObject var readings:LiveReadings
    let finding:DiagnosticFinding
    let onAction:(DiagnosticAction)->Void
    var body:some View {
        if finding.action != .temperatureTimeline || readings.thermalMetrics.contains(where:{$0.sensor != nil}) {
            Button(L(finding.actionTitle)){onAction(finding.action)}.buttonStyle(AppNativeButtonStyle())
        }
    }
}

struct OverviewRecommendations:View {
    @ObservedObject var store:DiagnosisStore
    let readings:LiveReadings
    let onAction:(DiagnosticAction)->Void
    let onReview:()->Void
    var body:some View {
        if let finding=store.report.priorityFinding {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(L("优先建议")).font(AppTypography.section)
                    Spacer()
                    Button(L("查看全部建议"),action:onReview).buttonStyle(.borderless).font(AppTypography.caption)
                }
                HStack(alignment:.top) {
                    VStack(alignment:.leading,spacing:5) {
                        Text(L(finding.title)).font(.system(size:12,weight:.medium))
                        if let subject=finding.subject {Text(subject).font(.system(size:12)).foregroundColor(Palette.secondaryText).lineLimit(1)}
                        if let evidence=finding.evidence {Text(evidence).font(.system(size:12)).foregroundColor(Palette.secondaryText).lineLimit(2)}
                    }
                    Spacer()
                    FindingActionButton(readings:readings,finding:finding,onAction:onAction)
                }
            }.subtlePanel().accessibilityIdentifier("priorityRecommendation")
        }
    }
}
