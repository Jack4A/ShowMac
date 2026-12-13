import SwiftUI
import ThermalCore

struct TokenActivityCard:View {
    private let days:[TokenActivity.Day]
    private let monthLabels:[String]
    @Binding var selection:UsageSelection
    @State private var hovered:Date?
    private let weeks=18

    init(activity:TokenActivity,provider:TokenProvider?,selection:Binding<UsageSelection>) {
        self._selection=selection
        let dates=activity.days(weeks:weeks,ending:Date(),provider:provider)
        days=dates
        let format=DateFormatter()
        format.locale=ElectricityFormat.locale
        format.setLocalizedDateFormatFromTemplate("MMM")
        monthLabels=stride(from:0,to:dates.count,by:7).map {index in
            let date=dates[index].id
            return Calendar.current.component(.day,from:date)<=7 && index+7<dates.count ? format.string(from:date):""
        }
    }

    var body:some View {
        let peak=days.compactMap(\.total).max() ?? 0
        let selected=selection.period == .day ? selection.range.start:nil
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(L("活跃记录")).font(AppTypography.section)
                Spacer()
                Text(String(format:L("近 %d 周"),weeks)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
            }
            HStack(spacing:3) {
                ForEach(monthLabels.indices,id:\.self) {week in
                    let column=days.dropFirst(week*7).prefix(7)
                    VStack(spacing:3) {
                        Color.clear.frame(height:13).appOverlay(alignment:.leading) {
                            Text(monthLabels[week]).font(.system(size:10))
                                .foregroundColor(Palette.secondaryText).fixedSize()
                        }
                        ForEach(column) {day in
                            cell(day,peak:peak,selected:day.id==selected)
                        }
                    }
                }
            }
            HStack(spacing:4) {
                if let day=days.first(where:{$0.id==hovered}),let value=day.total {
                    Text(ElectricityFormat.date(day.id))
                    Spacer(minLength:0)
                    Text(TokenFormat.number(value)+" tokens").appMonospacedDigit().foregroundColor(Palette.primaryText)
                } else {
                    Text(String(format:L("%d 天活跃"),days.filter{($0.total ?? 0)>0}.count))
                    Spacer()
                    Text(L("少"))
                    ForEach(0..<5) {level in
                        RoundedRectangle(cornerRadius:2).fill(tint(level)).frame(width:10,height:10)
                    }
                    Text(L("多"))
                }
            }.font(.system(size:11)).foregroundColor(Palette.secondaryText).frame(height:15)
        }.frame(maxWidth:.infinity).frame(height:160,alignment:.top).subtlePanel(padding:16)
            .accessibilityElement(children:.contain).accessibilityIdentifier("tokenActivity")
    }
    private func tint(_ level:Int)->Color {
        if level==0 {return Palette.secondaryText.opacity(0.10)}
        return Palette.violet.opacity([0.0,0.14,0.32,0.56,0.90][min(level,4)])
    }
    private func cell(_ day:TokenActivity.Day,peak:Int64,selected:Bool)->some View {
        let value=day.total ?? 0
        let level=Int(ceil(sqrt(Double(value)/Double(max(1,peak)))*4))
        let shape=RoundedRectangle(cornerRadius:2.5,style:.continuous)
        return Button {
            selection = .day(day.id)
        } label:{
            shape.fill(day.total==nil ? Palette.secondaryText.opacity(0.05):tint(level))
                .appOverlay {
                    if selected || day.id==hovered {shape.strokeBorder(Palette.primaryText,lineWidth:1.5)}
                }.frame(height:12).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(day.total==nil)
            .onHover {inside in
                if inside && day.total != nil {hovered=day.id} else if hovered==day.id {hovered=nil}
            }
            .accessibilityHidden(day.total==nil)
            .accessibilityLabel(Text(day.id,style:.date))
            .accessibilityValue(String(value)+" tokens")
            .accessibilityAddTraits(selected ? .isSelected:[])
    }
}

struct TokenModelShare:View {
    let distribution:TokenModelDistribution
    @State private var hovered:Int?
    private let colors=[Palette.violet,Palette.teal,Palette.cool,Palette.secondaryText.opacity(0.65)]

    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text(L("模型分布")).font(AppTypography.section)
            if distribution.slices.isEmpty {
                Text("—").font(AppTypography.section).foregroundColor(Palette.secondaryText)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                HStack(spacing:18) {
                    ZStack {
                        ForEach(distribution.slices) {slice in
                            let gap=distribution.slices.count>1 ? min(0.004,slice.fraction/6):0
                            Circle().trim(from:slice.start+gap,to:slice.end-gap)
                                .stroke(colors[slice.id],style:StrokeStyle(lineWidth:10,lineCap:.butt))
                                .rotationEffect(.degrees(-90)).opacity(hovered==nil || hovered==slice.id ? 1:0.35)
                        }
                        VStack(spacing:1) {
                            Text(distribution.modelCount>0 ? String(distribution.modelCount):"—").font(AppTypography.number(23,weight:.semibold))
                            Text(L("模型")).font(.system(size:11)).foregroundColor(Palette.secondaryText)
                        }
                    }.frame(width:84,height:84).padding(6).accessibilityElement(children:.combine)
                    VStack(spacing:10) {
                        ForEach(distribution.slices) {slice in
                            HStack(spacing:6) {
                                Circle().fill(colors[slice.id]).frame(width:8,height:8)
                                Text(slice.name).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength:0)
                                Text(TokenFormat.percent(slice.fraction)).appMonospacedDigit().fixedSize()
                                    .foregroundColor(Palette.secondaryText)
                            }.font(AppTypography.caption).contentShape(Rectangle())
                                .help(slice.name+" · "+TokenFormat.number(slice.total)+" tokens")
                                .onHover {inside in
                                    if inside {hovered=slice.id} else if hovered==slice.id {hovered=nil}
                                }.accessibilityElement(children:.combine)
                        }
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.frame(maxWidth:.infinity,alignment:.leading).frame(height:160).subtlePanel(padding:16)
            .accessibilityElement(children:.contain).accessibilityIdentifier("tokenModels")
    }
}
