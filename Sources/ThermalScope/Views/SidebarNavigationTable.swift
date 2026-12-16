import AppKit
import SwiftUI

/// A native table owns selection, keyboard navigation and accessibility.
/// Only the row material and symbol rendering differ from a stock source list.
struct SidebarNavigationTable:NSViewRepresentable {
    struct Item {
        let id:String
        let title:String
        let symbol:String
        let help:String
    }
    let items:[Item]
    @Binding var selection:String?
    let dark:Bool

    func makeCoordinator()->Coordinator {Coordinator(selection:$selection)}
    func makeNSView(context:Context)->SidebarScrollView {
        let scroll=SidebarScrollView(),table=NSTableView()
        scroll.setContentHuggingPriority(.defaultLow,for:.vertical)
        scroll.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        scroll.drawsBackground=false;scroll.borderType = .noBorder
        // No scroller at all: overlay scrollers follow the system scroll-bar preference and
        // stay visible whenever a traditional mouse (or USB receiver) is attached. Scrolling
        // still works without scroller UI.
        scroll.hasVerticalScroller=false
        scroll.horizontalScrollElasticity = .none;scroll.verticalScrollElasticity = .none
        let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("destination"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column);table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.headerView=nil;table.backgroundColor = .clear;table.intercellSpacing = .zero
        table.style = .plain;table.autoresizingMask = [.width]
        table.allowsMultipleSelection=false;table.allowsEmptySelection=false
        table.selectionHighlightStyle = .none;table.focusRingType = .none
        table.dataSource=context.coordinator;table.delegate=context.coordinator
        table.target=context.coordinator;table.action=#selector(Coordinator.activate(_:))
        table.setAccessibilityLabel(L("主导航"))
        scroll.documentView=table
        context.coordinator.table=table;context.coordinator.scroll=scroll
        scroll.onHeightChange={ [weak coordinator=context.coordinator] in coordinator?.resizeSpacer() }
        return scroll
    }
    func updateNSView(_ scroll:SidebarScrollView,context:Context) {
        let coordinator=context.coordinator
        coordinator.selection=$selection
        coordinator.update(items:items,dark:dark)
    }

    final class Coordinator:NSObject,NSTableViewDataSource,NSTableViewDelegate {
        var selection:Binding<String?>
        weak var table:NSTableView?
        weak var scroll:SidebarScrollView?
        private var items:[Item]=[]
        private var rows:[Item?]=[]
        private var dark=false
        private var syncing=false
        init(selection:Binding<String?>){self.selection=selection}
        // Keep infrequent destinations together at the foot of the native list.
        private var spacer:Int {max(1,rows.count-3)}
        private func item(_ row:Int)->Item? {rows.indices.contains(row) ? rows[row]:nil}
        func update(items:[Item],dark:Bool) {
            guard let table else{return}
            let changed=self.items.map(\.title) != items.map(\.title) || self.items.map(\.id) != items.map(\.id) || self.dark != dark
            self.items=items;self.dark=dark;syncing=true
            if changed {
                rows=[nil]
                for (index,item) in items.enumerated() {
                    if item.id==ConsolePage.care.rawValue || item.id==ConsolePage.sensors.rawValue || index==items.count-2 {
                        rows.append(nil)
                    }
                    rows.append(item)
                }
                table.reloadData();resizeSpacer()
            }
            let selected=(0..<numberOfRows(in:table)).first{item($0)?.id==selection.wrappedValue}
            if let selected,table.selectedRow != selected {table.selectRowIndexes(IndexSet(integer:selected),byExtendingSelection:false)}
            syncing=false
        }
        func resizeSpacer() {
            guard let table,!items.isEmpty else{return}
            table.noteHeightOfRows(withIndexesChanged:IndexSet([0,spacer]))
        }
        func numberOfRows(in tableView:NSTableView)->Int {rows.count}
        func tableView(_ tableView:NSTableView,heightOfRow row:Int)->CGFloat {
            let height=scroll?.contentView.bounds.height ?? 600
            let top:CGFloat=10
            let rowHeight:CGFloat=42
            if row==0 {return top}
            let gap:CGFloat=19
            if row==spacer {return max(24,height-top-CGFloat(items.count)*rowHeight-CGFloat(rows.count-items.count-2)*gap)}
            if item(row)==nil {return gap}
            return rowHeight
        }
        func tableView(_ tableView:NSTableView,shouldSelectRow row:Int)->Bool {item(row) != nil}
        func tableView(_ tableView:NSTableView,rowViewForRow row:Int)->NSTableRowView? {SidebarMaterialRow()}
        func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView? {
            guard let item=item(row) else {
                if row==0 || row==spacer {return NSView()}
                return SidebarDivider()
            }
            let cell=SidebarNavigationCell()
            let icon=NSImageView(),label=NSTextField(wrappingLabelWithString:item.title)
            label.isEditable=false;label.isSelectable=false;label.refusesFirstResponder=true
            icon.imageScaling = .scaleProportionallyDown
            icon.setAccessibilityElement(false)
            label.font = .systemFont(ofSize:13,weight:.medium)
            label.maximumNumberOfLines=2;label.lineBreakMode = .byWordWrapping
            cell.imageView=icon;cell.textField=label;cell.toolTip=item.help
            cell.addSubview(icon);cell.addSubview(label)
            icon.image=AppSymbols.menuImage(item.symbol)
            cell.dark=dark
            cell.applyStyle(selected:tableView.selectedRow==row)
            return cell
        }
        func tableViewSelectionDidChange(_ notification:Notification) {
            guard !syncing,let table,let item=item(table.selectedRow) else{return}
            selection.wrappedValue=item.id
        }
        @objc func activate(_ sender:NSTableView) {
            guard let item=item(sender.clickedRow) else{return}
            // Clicking the current destination also returns from an open metric detail.
            selection.wrappedValue=item.id
        }
    }
}

private final class SidebarDivider:NSView {
    override func draw(_ dirtyRect:NSRect) {
        NSColor.separatorColor.withAlphaComponent(0.18).setFill()
        NSRect(x:21,y:bounds.midY,width:max(0,bounds.width-42),height:0.75).fill()
    }
}

private final class SidebarNavigationCell:NSTableCellView {
    var dark=false
    func applyStyle(selected:Bool) {
        textField?.font = .systemFont(ofSize:13,weight:selected ? .semibold:.medium)
        imageView?.contentTintColor=Palette.navigationIcon(dark:dark,selected:selected)
        textField?.textColor=Palette.navigationText(dark:dark,selected:selected)
    }
    override func layout() {
        super.layout()
        imageView?.frame=NSRect(x:21,y:(bounds.height-26)/2,width:26,height:26)
        guard let label=textField else{return}
        let width=max(1,bounds.width-68)
        label.preferredMaxLayoutWidth=width
        let measured=(label.stringValue as NSString).boundingRect(with:NSSize(width:width,height:40),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:label.font ?? NSFont.systemFont(ofSize:13)])
        let height=min(38,max(18,ceil(measured.height)))
        label.frame=NSRect(x:56,y:(bounds.height-height)/2,width:width,height:height)
    }
}

final class SidebarScrollView:NSScrollView {
    var onHeightChange:(()->Void)?
    private var lastHeight:CGFloat=0
    override func layout() {
        super.layout()
        if abs(contentView.bounds.height-lastHeight)>0.5 {
            lastHeight=contentView.bounds.height;onHeightChange?()
        }
    }
}

/// A soft, light selection follows the supplied reference on every supported OS.
/// Native table semantics still own focus, keyboard navigation and accessibility.
private final class SidebarMaterialRow:NSTableRowView {
    override var interiorBackgroundStyle:NSView.BackgroundStyle {.normal}
    override var isSelected:Bool {didSet {
        if numberOfColumns>0 {(view(atColumn:0) as? SidebarNavigationCell)?.applyStyle(selected:isSelected)}
        needsDisplay=true
    }}
    override func drawSelection(in dirtyRect:NSRect) {}
    override func drawBackground(in dirtyRect:NSRect) {
        guard isSelected else{return}
        let dark=effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        let shape=NSBezierPath(roundedRect:bounds.insetBy(dx:13,dy:2),xRadius:13,yRadius:13)
        Palette.navigationSelection(dark:dark).setFill();shape.fill()
        NSGradient(starting:Palette.navigationSelectionTop(dark:dark),ending:Palette.navigationSelectionBottom(dark:dark))?.draw(in:shape,angle:-90)
        if dark {
            NSColor.white.withAlphaComponent(0.12).setStroke()
            shape.lineWidth=0.75;shape.stroke()
        }
        if NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            Palette.navigationIcon(dark:dark,selected:true).withAlphaComponent(0.6).setStroke()
            shape.lineWidth=1;shape.stroke()
        }
    }
    override func viewDidChangeEffectiveAppearance() {super.viewDidChangeEffectiveAppearance();needsDisplay=true}
}
