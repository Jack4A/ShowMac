import SwiftUI
import ThermalCore

/// Both usage pages put the period on the left and the same date controls on the right.
struct UsagePeriodControls:View {
    @Binding var selection:UsageSelection
    let firstDate:Date?
    let identifier:String
    var hasDrillDown=false
    var onChange:()->Void={}

    var body:some View {
        let range=selection.range
        HStack(spacing:8) {
            AppSegmentedPicker(title:L("统计周期"),selection:selection.period,
                choices:ElectricityPeriod.allCases.map{AppChoice($0,L($0.title),help:L($0.title))},
                onSelect:{selection.period=$0;onChange()})
                .accessibilityIdentifier(identifier)
            Spacer(minLength:0)
            AppActionGroup {
                AppIconButton(title:L("上一周期"),symbol:"chevron.left"){selection.move(-1);onChange()}
                    .disabled(firstDate.map{range.start<=$0} ?? true)
                Text(ElectricityFormat.period(range,period:selection.period))
                    .font(.system(size:12,weight:.medium)).foregroundColor(Palette.primaryText)
                    .lineLimit(1).minimumScaleFactor(0.80).appMonospacedDigit()
                AppIconButton(title:L("下一周期"),symbol:"chevron.right"){selection.move(1);onChange()}
                    .disabled(range.end>Date())
            }
            AppIconButton(title:L(selection.period.currentTitle),symbol:"calendar"){selection.anchor=nil;onChange()}
                .disabled(selection.anchor==nil && !hasDrillDown)
        }.modifier(GlassControls())
    }
}
