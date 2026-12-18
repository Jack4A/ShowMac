import SwiftUI
import ThermalCore

/// Both destinations share one drag target so the summary is still removable as a unit.
struct StatusTokenSummary:View {
    let content:TokenOverviewContent
    let drag:StatusCardDragController
    let onNavigate:(String)->Void

    private static let inset:CGFloat=12
    private static let usageHeight:CGFloat=58
    private static let gap:CGFloat=10
    private static func allowanceHeight(_ content:TokenOverviewContent)->CGFloat {
        switch content.groups.count {case 0:return 26;case 1:return 92;default:return 112}
    }
    static func height(_ content:TokenOverviewContent)->CGFloat {
        inset*2+allowanceHeight(content)+(content.usage==nil ? 0:usageHeight+gap*2+1)
    }

    var body:some View {
        VStack(spacing:Self.gap) {
            if let usage=content.usage {
                destination("tokenSummary") {
                    HStack(spacing:14) {
                        TokenHeadline(counts:usage.counts,size:30)
                        Spacer(minLength:0)
                        TokenBreakdownLines(counts:usage.counts).frame(width:142)
                    }.frame(height:Self.usageHeight)
                }
                Divider().frame(height:1).opacity(0.6)
            }
            destination("tokenAllowance") {
                Group {
                    if content.groups.isEmpty {
                        HStack(spacing:6) {
                            AppGlyph("gauge",tint:MonitorAppearance.accent,size:19)
                            Text(L("剩余额度")).font(AppTypography.section)
                            Spacer()
                            Text(L("管理额度")).font(AppTypography.caption).foregroundColor(MonitorAppearance.accent)
                            OverviewChevron()
                        }
                    } else {
                        TokenAllowanceSummary(content:content)
                    }
                }.frame(height:Self.allowanceHeight(content))
            }
        }.padding(Self.inset).modifier(StatusCardSurface())
    }

    private func destination<Label:View>(_ route:String,@ViewBuilder label:()->Label)->some View {
        let open={onNavigate(route)}
        return Button(action:open) {label().contentShape(Rectangle())}
            .buttonStyle(.plain).accessibilityIdentifier(route)
            .appOverlay {
                StatusCardDragSurface(controller:drag,id:StatusCardDragController.tokenSummary,
                                      title:L("Token 用量与余量"),onOpen:open)
            }
    }
}
