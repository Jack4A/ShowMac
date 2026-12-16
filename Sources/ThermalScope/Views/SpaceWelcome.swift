import SwiftUI
import ThermalCore

struct SpaceWelcome:View {
    @Environment(\.consoleLayout) private var layout
    @ObservedObject var store:SpaceStore
    private let home=FileManager.default.homeDirectoryForCurrentUser
    private let places=[("Downloads","下载项","arrow.down"),("Documents","文稿","doc.text"),("Desktop","桌面","desktopcomputer"),
                        ("Movies","影片","film"),("Pictures","图片","photo"),("Music","音乐","music.note")]
    @State private var capacity:DiskCapacity?
    @State private var scope=""
    private var targets:[AppChoice<String>] {
        [AppChoice("",L("个人文件夹"),symbol:"house")]+places.map{AppChoice($0.0,L($0.1),symbol:$0.2)}
    }

    var body:some View {
        VStack(alignment:.leading,spacing:layout.gap) {
            ScanHeader(.storage) {
                VStack(alignment:layout.short ? .leading:.center,spacing:17) {
                    if let disk=capacity {capacityReadout(disk)}
                    HStack(spacing:12) {
                        AppChoicePicker(title:L("扫描范围"),selection:$scope,choices:targets)
                        Button {store.scan(scope.isEmpty ? home:home.appendingPathComponent(scope))} label:{
                            Label(L("开始扫描"),systemImage:AppSymbols.resolve("viewfinder"))
                        }.buttonStyle(ScanButtonStyle()).accessibilityIdentifier("scanStorage")
                            .help(scope.isEmpty ? L("扫描个人文件夹"):"~/"+scope)
                    }
                }
            }
            VStack(alignment:.leading,spacing:11) {
                HStack {
                    Text(L("扫描文件夹")).font(AppTypography.section)
                    Spacer()
                    Label(L("仅在这台 Mac 上扫描"),systemImage:"lock").font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                Divider().opacity(0.65)
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:32),count:layout.wide ? 3:2),spacing:layout.gap) {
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
                            }.frame(minHeight:43+layout.extra*0.11).contentShape(Rectangle())
                        }.buttonStyle(OverviewButtonStyle())
                    }
                }
            }.subtlePanel(padding:16)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:layout.gap),count:2),spacing:layout.gap) {
                ToolTile(title:L("大文件"),detail:L("按占用空间排序"),symbol:"doc.text.magnifyingglass") {
                    _=store.choose(initial:.large)
                }
                ToolTile(title:L("久未修改"),detail:L("超过 180 天未修改"),symbol:"clock.arrow.circlepath") {
                    _=store.choose(initial:.older)
                }
                ToolTile(title:L("查找重复文件"),detail:L("比对文件内容，保留一份"),symbol:"doc.on.doc") {
                    _=store.choose(initial:.duplicates)
                }
                ToolTile(title:L("查找相似图片"),detail:L("按画面相似度分组"),symbol:"photo.on.rectangle") {
                    _=store.choose(initial:.similar)
                }
            }.frame(maxWidth:.infinity)
        }.onAppear {
            if CommandLine.arguments.contains("--ui-check") {capacity=DiskCapacity(total:1_000_000_000_000,free:348_600_000_000)}
            else {capacity=DiskCapacity.read(home)}
        }
    }
    private func capacityReadout(_ disk:DiskCapacity)->some View {
        let available=spaceSize(disk.free).split(separator:" ",maxSplits:1)
        let fraction=CGFloat(disk.total-disk.free)/CGFloat(disk.total)
        return VStack(alignment:layout.short ? .leading:.center,spacing:9) {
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
                    Capsule().fill(LinearGradient(gradient:Gradient(colors:[Palette.violet,Palette.cool]),startPoint:.leading,endPoint:.trailing))
                        .frame(width:g.size.width*fraction)
                }
            }.frame(height:7).accessibilityHidden(true)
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
                .foregroundColor(Palette.cool.opacity(0.17))
            Image(systemName:AppSymbols.resolve(symbol))
                .font(.system(size:14,weight:.medium))
                .foregroundColor(Palette.cool).offset(y:3)
        }.frame(width:36,height:31).accessibilityHidden(true)
    }
}
