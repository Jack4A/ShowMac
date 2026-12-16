import SwiftUI
import ThermalCore

func spaceSize(_ bytes:Int64)->String {
    ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
}

extension StorageEntry {
    var spaceSymbol:String {
        if directory {return browsable ? "folder.fill":"shippingbox.fill"}
        switch (path as NSString).pathExtension.lowercased() {
        case "zip","tar","rar","7z","gz","bz2","xz":return "archivebox.fill"
        case "png","jpg","jpeg","heic","tiff","webp","gif":return "photo.fill"
        case "m4v","mov","mp4","avi","mkv":return "film.fill"
        case "m4a","wav","aac","flac","mp3":return "music.note"
        case "dmg","iso":return "externaldrive.fill"
        case "pdf","rtf","txt","md":return "doc.text.fill"
        default:return "doc.fill"
        }
    }
    var readOnlyHint:String {
        L(directory ? "此文件夹受保护，或包含无法安全移除的内容。":"此文件受保护或不在个人目录内。")
    }
}

struct SpaceToolbar:View {
    @ObservedObject var store:SpaceStore
    var body:some View {
        HStack(spacing:9) {
            ScanCompletion(event:store.completedScans,busy:store.working || store.moving || !store.selection.isEmpty)
            if store.working {
                Button(L("取消"),action:store.cancel).buttonStyle(AppChoiceButtonStyle())
            } else if !store.selection.isEmpty {
                let selected=store.chosen
                Text(String(format:L("已选 %d 项"),selected.count)+" · "+spaceSize(selected.reduce(0){$0+$1.bytes}))
                    .font(AppTypography.caption).appMonospacedDigit().foregroundColor(Palette.secondaryText).lineLimit(1)
                Button {store.requestTrash()} label:{
                    Label(L("移入废纸篓…"),systemImage:"trash")
                }.buttonStyle(SpaceTrashStyle()).keyboardShortcut(.delete,modifiers:.command).disabled(selected.isEmpty)
                AppIconButton(title:L("取消选择"),symbol:"xmark"){store.selection.removeAll()}
            } else if !store.moving {
                if let report=store.report {
                    AppActionGroup {
                        AppIconButton(title:L("返回磁盘概览"),symbol:"house",action:store.reset)
                        AppIconButton(title:L("重新扫描"),symbol:"arrow.clockwise"){store.scan(URL(fileURLWithPath:report.root),refresh:true)}
                    }
                }
                Button(action:store.choose) {Label(L("选择文件夹"),systemImage:"folder")}
                    .buttonStyle(AppChoiceButtonStyle())
            }
        }.disabled(store.moving)
            .sheet(item:$store.review) {pending in SpaceReviewSheet(store:store,pending:pending)}
    }
}

private struct SpaceTrashStyle:ButtonStyle {
    var filled=false
    @State private var hovered=false
    func makeBody(configuration:Configuration)->some View {
        let color=Palette.criticalReading
        return configuration.label.font(.system(size:12,weight:.semibold)).lineLimit(1)
            .foregroundColor(filled ? Palette.surface:color)
            .padding(.horizontal,14).frame(minHeight:filled ? 32:28)
            .modifier(GlassCapsule(tint:filled ? color:color.opacity(hovered ? 0.15:0.09)))
            .opacity(configuration.isPressed ? 0.65:1).onHover{hovered=$0}
    }
}

struct SpaceReviewSheet:View {
    @ObservedObject var store:SpaceStore
    let pending:SpaceReview
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:13) {
                AppGlyph("trash",tint:Palette.criticalReading,size:44)
                VStack(alignment:.leading,spacing:5) {
                    Text(L("移入废纸篓？")).font(.system(size:19,weight:.semibold))
                    Text(String(format:L("已选 %d 项"),pending.entries.count)).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                }
                Spacer()
                Text(spaceSize(pending.bytes)).font(AppTypography.number(21,weight:.semibold))
            }
            if pending.folders>0 {
                Text(String(format:L("含 %d 个文件夹，文件夹内的所有内容将一并移入废纸篓。"),pending.folders))
                    .foregroundColor(Palette.warmReading).fixedSize(horizontal:false,vertical:true)
            }
            if pending.similar {
                Text(L("相似图片可能不同，请先核对内容。")).foregroundColor(Palette.warmReading)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    ForEach(pending.entries) {entry in
                        HStack(alignment:.top,spacing:12) {
                            Image(systemName:AppSymbols.resolve(entry.spaceSymbol)).foregroundColor(Palette.violet).frame(width:19)
                            VStack(alignment:.leading,spacing:5) {
                                HStack {
                                    Text(entry.name).lineLimit(1).truncationMode(.middle).font(.system(size:13,weight:.semibold))
                                    Spacer(minLength:6)
                                    Text(spaceSize(entry.bytes)).font(AppTypography.number(12))
                                }
                                Text(verbatim:entry.path).font(AppTypography.caption).foregroundColor(Palette.secondaryText)
                                    .fixedSize(horizontal:false,vertical:true).appTextSelection()
                            }
                            AppIconButton(title:L("在访达中显示"),symbol:"magnifyingglass"){store.reveal(entry)}
                        }.padding(.vertical,11)
                        if entry.id != pending.entries.last?.id {Divider().opacity(0.65)}
                    }
                }.padding(.horizontal,14)
            }.frame(height:min(268,CGFloat(pending.entries.count)*84+10))
                .modifier(NeutralPanelSurface(radius:12))
            Text(L("跳过已变更的项目。清空废纸篓前，可在访达中放回原处。"))
                .font(AppTypography.caption).foregroundColor(Palette.secondaryText).fixedSize(horizontal:false,vertical:true)
            HStack(spacing:12) {
                Spacer()
                Button(L("取消")){store.review=nil}.buttonStyle(AppChoiceButtonStyle()).keyboardShortcut(.cancelAction)
                Button(L("移入废纸篓")){store.confirmTrash(pending)}.buttonStyle(SpaceTrashStyle(filled:true))
            }
        }.padding(24).frame(width:536).font(AppTypography.body)
            .foregroundColor(Palette.primaryText).background(Palette.canvas)
    }
}

struct SpaceMenu:View {
    let store:SpaceStore
    let entry:StorageEntry
    var body:some View {
        if entry.browsable {
            Button(L("查看文件夹")) {store.open(entry)}
        }
        Button(L("在访达中显示")) {store.reveal(entry)}
        if store.canTrash(entry) {
            Divider()
            Button(L("移入废纸篓…")) {store.requestTrash(entry)}
        }
    }
}

struct SpaceActionIcon:View {
    let symbol:String
    let title:String
    var danger=false
    let action:()->Void
    @State private var hovered=false
    var body:some View {
        let color=danger ? Palette.criticalReading:Palette.violet
        return Button(action:action) {
            Image(systemName:AppSymbols.resolve(symbol)).font(.system(size:13,weight:.medium))
                .frame(width:28,height:28).foregroundColor(hovered ? color:Palette.secondaryText)
                .appBackground(hovered ? color.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title).onHover{hovered=$0}
    }
}
