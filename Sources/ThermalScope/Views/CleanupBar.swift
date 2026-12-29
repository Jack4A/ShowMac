import SwiftUI
import ThermalCore

/// Keep the review action in reach while scrolling. The button only opens the
/// existing review sheet. The sheet owns the actual move and its revalidation.
private struct CleanupBar:View {
    let count:Int
    let bytes:Int64
    let hint:String
    let actionTitle:String
    let clear:()->Void
    let review:()->Void
    var showLarge:(()->Void)?=nil
    var body:some View {
        HStack(spacing:12) {
            if count>0 {
                Text(String(format:L("已选 %d 项"),count)+" · "+spaceSize(bytes))
                    .appMonospacedDigit().font(.system(size:13,weight:.semibold))
                Button(L("取消选择"),action:clear).buttonStyle(AppChoiceButtonStyle())
            } else {
                Text(hint).font(AppTypography.body).foregroundColor(Palette.secondaryText)
                    .lineLimit(2).fixedSize(horizontal:false,vertical:true)
                if let showLarge {
                    Button(L("查看大文件"),action:showLarge).buttonStyle(AppChoiceButtonStyle()).fixedSize()
                }
            }
            Spacer(minLength:4)
            Button(action:review) {
                Label(actionTitle,systemImage:"trash").font(.system(size:13,weight:.semibold))
                    .padding(.horizontal,17).frame(height:36).fixedSize()
                    .foregroundColor(count==0 ? Palette.secondaryText:Color.white)
                    .appBackground(count==0 ? Palette.inset:Palette.primaryAction,in:Capsule())
            }.buttonStyle(.plain).disabled(count==0)
                .keyboardShortcut(.delete,modifiers:.command)
                .accessibilityIdentifier("reviewCleanup")
        }.padding(.horizontal,17).padding(.vertical,11)
            .modifier(NeutralPanelSurface())
            .consolePageContent().padding(.top,6).padding(.bottom,15)
    }
}

struct SpaceCleanupBar:View {
    @ObservedObject var store:SpaceStore
    @ViewBuilder var body:some View {
        if let report=store.report,!store.working,!store.moving {
            let selected=store.chosen
            let canSelect=store.rows.contains(where:store.canTrash)
            let drillDown=store.filter == .folders && !canSelect && report.items.contains(where:\.browsable)
            let pending=(store.filter == .duplicates || store.filter == .similar) && store.copies==nil
            if !pending {
                CleanupBar(count:selected.count,bytes:selected.reduce(0){$0+$1.bytes},
                           hint:L(canSelect ? "勾选要清理的项目":(drillDown ? "打开文件夹，选择里面的文件。":"当前没有可清理的项目")),
                           actionTitle:L("移入废纸篓…"),clear:{store.selection.removeAll()},review:{store.requestTrash()},
                           showLarge:drillDown && !report.largest.isEmpty ? {store.filter = .large}:nil)
            }
        }
    }
}

struct CareCleanupBar:View {
    @ObservedObject var care:CareStore
    private var reviewable:Bool {
        if care.screen == .assistant {return !care.candidates.isEmpty}
        guard let module=care.screen.module,care.report.finished.contains(module) else{return false}
        return module == .cleanup || module == .clutter ||
            (module == .applications && care.moduleRows.contains{$0.kind == .leftover && $0.selectable})
    }
    @ViewBuilder var body:some View {
        if !care.busy,reviewable {
            let selected=care.selection.isEmpty ? []:care.chosen
            let available=care.screen == .assistant || care.moduleRows.contains(where:\.selectable)
            CleanupBar(count:selected.count,bytes:selected.reduce(Int64(0)){$0+($1.bytes ?? 0)},
                       hint:L(available ? "勾选要清理的项目":"当前没有可清理的项目"),
                       actionTitle:L("检查所选"),clear:{care.selection=[]},review:care.requestCleanup)
        }
    }
}
