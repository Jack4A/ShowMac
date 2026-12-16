import AppKit
import SwiftUI
import Combine
import ThermalCore

/// A native source list. Only destinations can receive selection.
struct SidebarNavigationTable:NSViewRepresentable {
    enum Row:Equatable {
        case destination(id:String,title:String,symbol:String,help:String)
        case heading(String)
        case footerSpace

        var id:String? {
            if case let .destination(id,_,_,_)=self {return id}
            return nil
        }
        var primary:Bool {id==ConsolePage.metrics.rawValue || id==PreferencesSection.display.rawValue}
        var help:String? {
            if case let .destination(_,_,_,help)=self {return help}
            return nil
        }
        func sameContent(as other:Row)->Bool {
            if case let .destination(id,title,symbol,_)=self,
               case let .destination(otherID,otherTitle,otherSymbol,_)=other {
                return id==otherID && title==otherTitle && symbol==otherSymbol
            }
            return self==other
        }
    }
    let rows:[Row]
    @Binding var selection:String?
    let dark:Bool
    let height:CGFloat
    let collapsed:Bool
    let history:MetricHistoryStore

    // Compute all heights from the same proposal. AppKit can still be laying
    // out the previous clip view when the SwiftUI window changes size.
    private var rowHeights:[CGFloat] {
        let headings=rows.filter {if case .heading=$0 {return true};return false}.count
        let destinations=max(1,rows.filter{$0.id != nil}.count)
        let sectionHeight=min(40,max(26,floor(height*0.05)))
        let emphasis:CGFloat=6
        let remainder=height-CGFloat(headings)*sectionHeight-CGFloat(rows.filter{$0.primary}.count)*emphasis
        let itemHeight=min(48,max(36,floor((remainder-34)/CGFloat(destinations))))
        return rows.map {row in
            switch row {
            case .destination:return itemHeight+(row.primary ? emphasis:0)
            case .heading:return sectionHeight
            case .footerSpace:return max(18,remainder-CGFloat(destinations)*itemHeight)
            }
        }
    }

    func makeCoordinator()->Coordinator {Coordinator(selection:$selection)}
    func makeNSView(context:Context)->SidebarScrollView {
        let scroll=SidebarScrollView(),table=SidebarTableView()
        scroll.setContentHuggingPriority(.defaultLow,for:.vertical)
        scroll.setContentCompressionResistancePriority(.defaultLow,for:.vertical)
        scroll.drawsBackground=false;scroll.borderType = .noBorder
        scroll.hasVerticalScroller=false
        scroll.horizontalScrollElasticity = .none;scroll.verticalScrollElasticity = .none
        let column=NSTableColumn(identifier:NSUserInterfaceItemIdentifier("destination"))
        column.resizingMask = []
        table.addTableColumn(column);table.columnAutoresizingStyle = .noColumnAutoresizing
        table.headerView=nil;table.backgroundColor = .clear;table.intercellSpacing = .zero
        table.style = .plain;table.autoresizingMask = [.width]
        table.allowsMultipleSelection=false;table.allowsEmptySelection=false
        table.selectionHighlightStyle = .none;table.focusRingType = .none
        table.dataSource=context.coordinator;table.delegate=context.coordinator
        table.target=context.coordinator;table.action=#selector(Coordinator.activate(_:))
        table.setAccessibilityLabel(L("主导航"))
        scroll.documentView=table
        context.coordinator.table=table
        return scroll
    }

    func updateNSView(_ scroll:SidebarScrollView,context:Context) {
        let coordinator=context.coordinator
        coordinator.selection=$selection
        // AppKit otherwise keeps the initial 100 pt column in an 80 pt icon rail.
        let width=collapsed ? ConsoleSidebar.collapsedWidth:ConsoleSidebar.width
        if let column=coordinator.table?.tableColumns.first,column.width != width {column.width=width}
        coordinator.update(rows:rows,heights:rowHeights,dark:dark,collapsed:collapsed,history:history)
    }

    final class Coordinator:NSObject,NSTableViewDataSource,NSTableViewDelegate {
        var selection:Binding<String?>
        weak var table:NSTableView?
        private var rows:[Row]=[]
        private var heights:[CGFloat]=[]
        private var collapsed=false
        private weak var history:MetricHistoryStore?
        private var dark=false
        private var syncing=false
        init(selection:Binding<String?>){self.selection=selection}

        func update(rows:[Row],heights:[CGFloat],dark:Bool,collapsed:Bool,history:MetricHistoryStore) {
            guard let table else{return}
            let previous=self.rows,oldHeights=self.heights
            let reload=self.collapsed != collapsed || self.dark != dark || !previous.elementsEqual(rows,by:{$0.sameContent(as:$1)})
            self.rows=rows;self.heights=heights;self.dark=dark
            self.collapsed=collapsed;self.history=history
            syncing=true
            defer {syncing=false}
            if reload {
                table.reloadData()
            } else {
                if oldHeights != heights {
                    let changes=IndexSet(heights.indices.filter{oldHeights[$0] != heights[$0]})
                    NSAnimationContext.runAnimationGroup {context in
                        context.duration=0
                        table.noteHeightOfRows(withIndexesChanged:changes)
                    }
                }
                // Live usage updates only affect the tooltip, never the focus or scroll position.
                for i in rows.indices where !collapsed && previous[i].help != rows[i].help {
                    table.view(atColumn:0,row:i,makeIfNecessary:false)?.toolTip=rows[i].help
                }
            }
            if let id=selection.wrappedValue,let index=rows.firstIndex(where:{$0.id==id}),table.selectedRow != index {
                table.selectRowIndexes(IndexSet(integer:index),byExtendingSelection:false)
            }
        }

        func numberOfRows(in tableView:NSTableView)->Int {rows.count}
        func tableView(_ tableView:NSTableView,heightOfRow row:Int)->CGFloat {heights[row]}
        func tableView(_ tableView:NSTableView,shouldSelectRow row:Int)->Bool {rows.indices.contains(row) && rows[row].id != nil}
        func tableView(_ tableView:NSTableView,rowViewForRow row:Int)->NSTableRowView? {
            guard rows[row].id != nil else{return NSTableRowView()}
            let view=SidebarMaterialRow()
            view.collapsed=collapsed
            return view
        }

        func tableView(_ tableView:NSTableView,viewFor tableColumn:NSTableColumn?,row:Int)->NSView? {
            switch rows[row] {
            case let .heading(title):
                if collapsed {return SidebarDivider(centered:true)}
                let header=NSTextField(labelWithString:title)
                header.font = .systemFont(ofSize:11,weight:.semibold)
                header.textColor=Palette.navigationIcon(dark:dark,selected:false)
                header.translatesAutoresizingMaskIntoConstraints=false
                let view=NSView()
                view.addSubview(header)
                NSLayoutConstraint.activate([
                    header.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:24),
                    header.bottomAnchor.constraint(equalTo:view.bottomAnchor,constant:-5)
                ])
                return view
            case .footerSpace:
                return SidebarDivider(centered:false)
            case let .destination(id,title,symbol,help):
                let cell=SidebarNavigationCell()
                let icon=NSImageView(),label=NSTextField(wrappingLabelWithString:title)
                label.isEditable=false;label.isSelectable=false;label.refusesFirstResponder=true
                label.maximumNumberOfLines=2;label.lineBreakMode = .byWordWrapping
                icon.imageScaling = .scaleProportionallyDown
                cell.primary=rows[row].primary
                cell.collapsed=collapsed
                let size:CGFloat=collapsed ? 18:(cell.primary ? 17:15)
                icon.image=NSImage(systemSymbolName:AppSymbols.resolve(symbol),accessibilityDescription:nil)?
                    .withSymbolConfiguration(.init(pointSize:size,weight:cell.primary ? .medium:.regular))
                cell.imageView=icon;cell.textField=label
                cell.toolTip=collapsed || id==ConsolePage.metrics.rawValue ? title:help
                cell.addSubview(icon);cell.addSubview(label)
                // Expose just the title. NSImageView otherwise announces the SF Symbol
                // separately, and a custom child list needs an explicit text role.
                icon.setAccessibilityElement(false)
                if collapsed {
                    label.isHidden=true
                    cell.setAccessibilityChildren([])
                    cell.setAccessibilityLabel(title)
                } else {
                    label.setAccessibilityRole(.staticText)
                    label.setAccessibilityElement(true)
                    cell.setAccessibilityChildren([label])
                    if id==ConsolePage.metrics.rawValue,let history {
                        cell.showCPUHistory(history)
                        cell.toolTip=help+" "+L("CPU 使用率")+" · "+L("最近 2 分钟")
                    }
                }
                cell.dark=dark
                cell.applyStyle(selected:tableView.selectedRow==row)
                return cell
            }
        }

        func tableViewSelectionDidChange(_ notification:Notification) {
            guard !syncing,let table,rows.indices.contains(table.selectedRow),let id=rows[table.selectedRow].id else{return}
            selection.wrappedValue=id
        }
        @objc func activate(_ sender:NSTableView) {
            // A second click on the active destination returns from a detail.
            // New selections were already delivered by tableViewSelectionDidChange.
            guard let table=sender as? SidebarTableView,table.reselecting,
                  rows.indices.contains(table.clickedRow),let id=rows[table.clickedRow].id else{return}
            selection.wrappedValue=id
        }
    }
}

final class SidebarScrollView:NSScrollView {}

private final class SidebarTableView:NSTableView {
    private(set) var reselecting=false
    override func mouseDown(with event:NSEvent) {
        reselecting=row(at:convert(event.locationInWindow,from:nil))==selectedRow
        defer {reselecting=false}
        super.mouseDown(with:event)
    }
}

private final class SidebarDivider:NSView {
    let centered:Bool
    init(centered:Bool) {self.centered=centered;super.init(frame:.zero)}
    required init?(coder:NSCoder) {fatalError("init(coder:) has not been implemented")}
    override func draw(_ dirtyRect:NSRect) {
        NSColor.separatorColor.withAlphaComponent(0.18).setFill()
        NSRect(x:22,y:centered ? floor(bounds.midY):8,width:max(0,bounds.width-44),height:1).fill()
    }
}

private final class SidebarNavigationCell:NSTableCellView {
    var dark=false
    var collapsed=false
    var primary=false
    private weak var history:MetricHistoryStore?
    private var sampleChanges:AnyCancellable?
    private var trendRect=NSRect.zero

    func showCPUHistory(_ store:MetricHistoryStore) {
        history=store
        sampleChanges=store.$revision.sink { [weak self] _ in self?.needsDisplay=true }
    }

    func applyStyle(selected:Bool) {
        let weight:NSFont.Weight=selected ? .semibold:(primary ? .medium:.regular)
        textField?.font = .systemFont(ofSize:primary ? 14:13,weight:weight)
        imageView?.contentTintColor=Palette.navigationIcon(dark:dark,selected:selected)
        textField?.textColor=Palette.navigationText(dark:dark,selected:selected)
        needsLayout=true
    }
    override func layout() {
        super.layout()
        imageView?.frame=NSRect(x:collapsed ? bounds.midX-13:19,y:(bounds.height-26)/2,width:26,height:26)
        guard !collapsed,let label=textField else{return}
        let width=max(1,bounds.width-72)
        label.preferredMaxLayoutWidth=width
        let measured=label.cell?.cellSize(forBounds:NSRect(x:0,y:0,width:width,height:60)).height ?? 18
        let height=min(38,max(18,ceil(measured)))
        let showTrend=history != nil && label.intrinsicContentSize.width+54<=width
        label.frame=NSRect(x:52,y:floor((bounds.height-height)/2),width:width-(showTrend ? 54:0),height:height)
        trendRect=showTrend ? NSRect(x:bounds.width-64,y:bounds.midY-8,width:42,height:16):.zero
    }

    // Use the same samples as the menu bar, without starting another timer.
    // A gap in the history must also break the preview line.
    override func draw(_ dirtyRect:NSRect) {
        super.draw(dirtyRect)
        guard let history,!trendRect.isEmpty else{return}
        let points=MetricPlot.decimated(history.menuCPU,budget:42)
        // Let the trace fill its slot as samples arrive. Two readings would
        // otherwise produce a nearly vertical scratch just after launch.
        guard points.count>=5,let first=points.first else{return}
        let duration=max(1,history.end.timeIntervalSince(first.date))
        let scale=MetricPlot.scale(points.compactMap(\.value),automatic:true)
        let line=NSBezierPath()
        var segment:Int?
        for point in points {
            guard let value=point.value else{continue}
            let x=trendRect.minX+point.date.timeIntervalSince(first.date)*trendRect.width/duration
            let ratio=(value-scale.lowerBound)/(scale.upperBound-scale.lowerBound)
            let location=NSPoint(x:x,y:trendRect.minY+(isFlipped ? 1-ratio:ratio)*trendRect.height)
            if segment==point.segment {line.line(to:location)} else {line.move(to:location)}
            segment=point.segment
        }
        Palette.navigationIcon(dark:dark,selected:false).setStroke()
        line.lineWidth=1.4;line.lineJoinStyle = .round;line.lineCapStyle = .round
        line.stroke()
    }
}

/// Provide subtle pointer feedback without replacing AppKit's selection semantics.
private final class SidebarMaterialRow:NSTableRowView {
    var collapsed=false
    private var tracking:NSTrackingArea?
    private var hovered=false {didSet {if oldValue != hovered {needsDisplay=true}}}
    override var interiorBackgroundStyle:NSView.BackgroundStyle {.normal}
    override var isSelected:Bool {didSet {
        if numberOfColumns>0 {(view(atColumn:0) as? SidebarNavigationCell)?.applyStyle(selected:isSelected)}
        needsDisplay=true
    }}
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {removeTrackingArea(tracking)}
        let area=NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeInKeyWindow,.inVisibleRect],owner:self,userInfo:nil)
        addTrackingArea(area);tracking=area
        hovered=window?.isKeyWindow==true && bounds.contains(convert(window?.mouseLocationOutsideOfEventStream ?? .zero,from:nil))
    }
    override func mouseEntered(with event:NSEvent) {hovered=true}
    override func mouseExited(with event:NSEvent) {hovered=false}
    override func drawSelection(in dirtyRect:NSRect) {}
    override func drawBackground(in dirtyRect:NSRect) {
        guard isSelected || hovered else{return}
        let dark=effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
        let rect=bounds.insetBy(dx:collapsed ? max(0,bounds.midX-22):10,dy:max(3,(bounds.height-42)/2))
        let shape=NSBezierPath(roundedRect:rect,xRadius:11,yRadius:11)
        let color=Palette.navigationSelection(dark:dark)
        (isSelected ? color:color.withAlphaComponent(0.48)).setFill();shape.fill()
        if isSelected && NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
            Palette.navigationIcon(dark:dark,selected:true).withAlphaComponent(0.6).setStroke()
            shape.lineWidth=1;shape.stroke()
        }
    }
    override func viewDidChangeEffectiveAppearance() {super.viewDidChangeEffectiveAppearance();needsDisplay=true}
}
