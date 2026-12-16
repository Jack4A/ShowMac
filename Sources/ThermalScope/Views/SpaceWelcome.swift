import SwiftUI
import ThermalCore

struct SpaceWelcome:View {
    @ObservedObject var store:SpaceStore
    private let home=FileManager.default.homeDirectoryForCurrentUser
    private let places=[("Downloads","下载项","arrow.down"),("Documents","文稿","doc.text"),("Desktop","桌面","desktopcomputer"),
                        ("Movies","影片","film"),("Pictures","图片","photo"),("Music","音乐","music.note")]
    @State private var capacity:DiskCapacity?

    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack(spacing:26) {
                VStack(alignment:.leading,spacing:13) {
                    if let disk=capacity {capacityReadout(disk)}
                    Button {store.scan(home)} label:{Label(L("扫描个人文件夹"),systemImage:"house")}
                        .buttonStyle(PrimaryToolStyle()).padding(.top,3)
                }.frame(maxWidth:.infinity,alignment:.leading)
                SpaceDrive().frame(width:176,height:154)
            }.padding(.horizontal,26).padding(.vertical,21)
                .modifier(NeutralPanelSurface())
            VStack(alignment:.leading,spacing:15) {
                HStack {
                    Text(L("扫描文件夹")).font(AppTypography.section)
                    Spacer()
                    Label(L("仅在这台 Mac 上扫描"),systemImage:"lock").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                Divider().opacity(0.65)
                LazyVGrid(columns:[GridItem(.flexible(),spacing:32),GridItem(.flexible())],spacing:18) {
                    ForEach(places.indices,id:\.self) {i in
                        let place=places[i]
                        Button {store.scan(home.appendingPathComponent(place.0))} label:{
                            HStack(spacing:13) {
                                SpaceFolderIcon(symbol:place.2)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(L(place.1)).font(.system(size:13,weight:.semibold))
                                    Text("~/"+place.0).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                                }
                                Spacer()
                                OverviewChevron()
                            }.frame(minHeight:45).contentShape(Rectangle())
                        }.buttonStyle(OverviewButtonStyle())
                    }
                }
            }.subtlePanel(padding:20)
            HStack(spacing:14) {
                ToolTile(title:L("查找重复文件"),detail:L("比对文件内容，保留一份"),symbol:"doc.on.doc") {
                    _=store.choose(initial:.duplicates)
                }
                ToolTile(title:L("查找相似图片"),detail:L("按画面相似度分组"),symbol:"photo.on.rectangle") {
                    _=store.choose(initial:.similar)
                }
            }
        }.onAppear {
            if CommandLine.arguments.contains("--ui-check") {capacity=DiskCapacity(total:1_000_000_000_000,free:348_600_000_000)}
            else {capacity=DiskCapacity.read(home)}
        }
    }
    private func capacityReadout(_ disk:DiskCapacity)->some View {
        let available=spaceSize(disk.free).split(separator:" ",maxSplits:1)
        let fraction=CGFloat(disk.total-disk.free)/CGFloat(disk.total)
        return VStack(alignment:.leading,spacing:9) {
            HStack(spacing:7) {
                AppGlyph("internaldrive.fill",size:22)
                Text(L("本机磁盘")).font(AppTypography.section)
            }
            HStack(alignment:.firstTextBaseline,spacing:8) {
                MetricValue(value:available.first.map(String.init) ?? "0",unit:available.count>1 ? String(available[1]):"",
                            size:36,unitSize:17,weight:.semibold)
                Text(L("可用空间")).font(AppTypography.body).foregroundColor(Palette.secondaryText)
            }
            GeometryReader {g in
                ZStack(alignment:.leading) {
                    Capsule().fill(Palette.inset)
                    Capsule().fill(Palette.violet)
                        .frame(width:g.size.width*fraction)
                }
            }.frame(height:9).accessibilityHidden(true)
            HStack {
                Text(L("已用空间")+"  "+spaceSize(disk.total-disk.free))
                Spacer()
                Text(L("总容量")+"  "+spaceSize(disk.total))
            }.font(AppTypography.caption).foregroundColor(Palette.secondaryText).appMonospacedDigit()
        }
    }
    private struct DiskCapacity {
        let total:Int64
        let free:Int64
        static func read(_ url:URL)->DiskCapacity? {
            guard let attributes=try? FileManager.default.attributesOfFileSystem(forPath:url.path),
                  let total=(attributes[.systemSize] as? NSNumber)?.int64Value,total>0,
                  let free=(attributes[.systemFreeSize] as? NSNumber)?.int64Value,(0...total).contains(free) else{return nil}
            return DiskCapacity(total:total,free:free)
        }
    }
}

private struct SpaceFolderIcon:View {
    let symbol:String
    var body:some View {
        ZStack {
            Image(systemName:"folder.fill").resizable().scaledToFit()
                .foregroundColor(Palette.secondaryText.opacity(0.14))
            Image(systemName:AppSymbols.resolve(symbol))
                .font(.system(size:14,weight:.medium))
                .foregroundColor(Palette.secondaryText).offset(y:3)
        }.frame(width:40,height:35).accessibilityHidden(true)
    }
}

/// Muted layers keep the drive subordinate to the capacity and scan action.
private struct SpaceDrive:View {
    var body:some View {
        ZStack {
            layer().offset(y:26)
            layer().offset(y:2)
            layer(top:true).offset(y:-22)
            Image(systemName:"square.grid.2x2.fill").font(.system(size:27,weight:.medium))
                .foregroundColor(Palette.violet).rotationEffect(.degrees(45)).scaleEffect(x:1,y:0.62).offset(y:-30)
        }.accessibilityHidden(true)
    }
    private func layer(top:Bool=false)->some View {
        ZStack {
            Path {p in
                p.move(to:CGPoint(x:14,y:69))
                p.addLine(to:CGPoint(x:162,y:69))
                p.addLine(to:CGPoint(x:162,y:85))
                p.addQuadCurve(to:CGPoint(x:155,y:92),control:CGPoint(x:162,y:89))
                p.addLine(to:CGPoint(x:100,y:121))
                p.addQuadCurve(to:CGPoint(x:76,y:121),control:CGPoint(x:88,y:128))
                p.addLine(to:CGPoint(x:21,y:92))
                p.addQuadCurve(to:CGPoint(x:14,y:85),control:CGPoint(x:14,y:89))
                p.closeSubpath()
            }.fill(Palette.secondaryText)
            let lid=Path {p in
                p.move(to:CGPoint(x:21,y:62))
                p.addLine(to:CGPoint(x:76,y:33))
                p.addQuadCurve(to:CGPoint(x:100,y:33),control:CGPoint(x:88,y:26))
                p.addLine(to:CGPoint(x:155,y:62))
                p.addQuadCurve(to:CGPoint(x:155,y:76),control:CGPoint(x:169,y:69))
                p.addLine(to:CGPoint(x:100,y:105))
                p.addQuadCurve(to:CGPoint(x:76,y:105),control:CGPoint(x:88,y:112))
                p.addLine(to:CGPoint(x:21,y:76))
                p.addQuadCurve(to:CGPoint(x:21,y:62),control:CGPoint(x:7,y:69))
                p.closeSubpath()
            }
            lid.fill(top ? Palette.controlHover:Palette.inset)
            lid.stroke(Palette.border,lineWidth:1)
            Capsule().fill(Color.white.opacity(0.72)).frame(width:20,height:2.5).rotationEffect(.degrees(28)).offset(x:-49,y:16)
            Circle().fill(Color.white).frame(width:4,height:4).offset(x:51,y:15)
        }.frame(width:176,height:154)
    }
}
