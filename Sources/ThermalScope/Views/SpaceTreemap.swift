import SwiftUI
import ThermalCore

struct SpaceMap:View {
    static let colors=[
        Palette.violet, Palette.secondaryText, Palette.cool,
        Palette.violet.opacity(0.8), Palette.secondaryText.opacity(0.8), Palette.cool.opacity(0.8),
        Palette.secondaryText
    ]
    @ObservedObject var store:SpaceStore
    let report:StorageSurvey
    @Binding var highlighted:String?

    private struct Tile:Identifiable {
        let id:Int
        let rect:CGRect
        let entry:StorageEntry
    }
    private func tiles(_ size:CGSize)->[Tile] {
        var entries=Array(report.items.prefix(6).filter{$0.bytes>0})
        let other=report.bytes-entries.reduce(0){$0+$1.bytes}
        if other>0 {entries.append(StorageEntry(path:L("其他"),bytes:other))}
        var result=[Tile]()
        func split(_ indices:Range<Int>,_ rect:CGRect) {
            guard let first=indices.first else{return}
            if indices.count==1 {
                if rect.width>5,rect.height>5 {result.append(Tile(id:first,rect:rect.insetBy(dx:2,dy:2),entry:entries[first]))}
                return
            }
            let total=indices.reduce(0){$0+entries[$1].bytes}
            var mid=first,portion:Int64=0
            guard total>0 else{return}
            while mid<indices.upperBound-1 {
                let next=portion+entries[mid].bytes
                if mid>first && abs(total/2-portion)<=abs(total/2-next) {break}
                portion=next;mid+=1
            }
            let horizontal=rect.width>=rect.height
            let parts=rect.divided(atDistance:(horizontal ? rect.width:rect.height)*CGFloat(portion)/CGFloat(total),
                                   from:horizontal ? .minXEdge:.minYEdge)
            split(first..<mid,parts.slice);split(mid..<indices.upperBound,parts.remainder)
        }
        split(entries.indices,CGRect(origin:.zero,size:size))
        return result
    }
    var body:some View {
        GeometryReader {geo in
            ForEach(tiles(geo.size)) {tile in
                let item=tile.entry,rect=tile.rect
                let color=Self.colors[tile.id]
                let active=highlighted==item.path
                let selected=store.selection.contains(item.path)
                let real=item.path.hasPrefix("/")
                Button {store.open(item)} label:{
                    SpaceTile(entry:item,rect:rect,color:color,primary:tile.id==0,active:active,
                              selected:selected,portion:Double(item.bytes)/Double(max(1,report.bytes)),real:real)
                }.buttonStyle(.plain).onHover{inside in
                    if inside {highlighted=item.path} else if active {highlighted=nil}
                }.contextMenu {
                    if real {
                        if store.filter == .folders {SpaceMenu(store:store,entry:item)}
                        else {Button(L("在访达中显示")){store.reveal(item)}}
                    }
                }.allowsHitTesting(real).accessibilityHidden(!real)
                    .accessibilityLabel(item.name+" · "+spaceSize(item.bytes))
                    .accessibilityAddTraits(selected ? .isSelected:[])
                    .help(item.name+" · "+spaceSize(item.bytes))
                    .position(x:rect.midX,y:rect.midY)
            }
        }
    }
}

private struct SpaceTile:View {
    let entry:StorageEntry
    let rect:CGRect
    let color:Color
    let primary:Bool
    let active:Bool
    let selected:Bool
    let portion:Double
    let real:Bool
    private var spacious:Bool {rect.width>=102 && rect.height>=94 && real}
    private var foreground:Color {primary ? Palette.surface:Palette.primaryText}
    private var tint:Color {primary ? Palette.surface:color}
    var body:some View {
        let shape=RoundedRectangle(cornerRadius:spacious ? 13:9,style:.continuous)
        let gradient=Gradient(colors:primary ? [color.opacity(0.93),color]:
            [color.opacity(active ? 0.29:0.15),color.opacity(active ? 0.34:0.23)])
        ZStack {
            shape.fill(LinearGradient(gradient:gradient,startPoint:.topLeading,endPoint:.bottomTrailing))
            if spacious {
                VStack(alignment:.leading,spacing:4) {
                    HStack {
                        Image(systemName:AppSymbols.resolve(entry.spaceSymbol)).font(.system(size:19,weight:.medium))
                        Spacer(minLength:2)
                        if selected {
                            Image(systemName:"checkmark.circle.fill").font(.system(size:15))
                        } else {
                            Text(String(format:"%.0f%%",portion*100)).font(AppTypography.number(11,weight:.semibold))
                        }
                    }.foregroundColor(tint)
                    Spacer(minLength:3)
                    Text(entry.name).font(.system(size:13,weight:.semibold)).truncationMode(.middle)
                    Text(spaceSize(entry.bytes)).font(AppTypography.number(primary ? 19:14,weight:.semibold))
                }.foregroundColor(foreground).lineLimit(1).minimumScaleFactor(0.73).padding(12)
            } else if rect.width>=22 && rect.height>=20 {
                VStack(spacing:3) {
                    if selected && rect.height>=66 {
                        Image(systemName:"checkmark.circle.fill").foregroundColor(tint)
                    }
                    if real && (rect.width<45 || (rect.width<64 && entry.name.count>6)) {
                        Image(systemName:AppSymbols.resolve(entry.spaceSymbol)).foregroundColor(tint)
                    } else {
                        Text(entry.name).font(.system(size:12,weight:.semibold)).truncationMode(.middle)
                    }
                    if rect.height>=46 && rect.width>=60 {Text(spaceSize(entry.bytes)).font(.system(size:11))}
                }.lineLimit(1).minimumScaleFactor(0.78).padding(.horizontal,4).foregroundColor(foreground)
            }
            if selected || active {
                shape.strokeBorder(primary ? Palette.surface.opacity(0.8):(selected ? Palette.violet:color),lineWidth:2).padding(primary ? 3:0)
            }
        }.frame(width:rect.width,height:rect.height).clipShape(shape).contentShape(shape)
    }
}
