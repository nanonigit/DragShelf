import AppKit
import DragShelfCore
import OSLog
import QuickLookUI

@MainActor
final class ShelfDropView: NSView, NSDraggingSource, NSMenuDelegate,
                           @preconcurrency QLPreviewPanelDataSource,
                           @preconcurrency QLPreviewPanelDelegate {
    private static let internalReorderType = NSPasteboard.PasteboardType("com.github.nanonigit.DragShelf.internal-index")

    enum DropVisualState: Equatable {
        case idle
        case approaching
        case droppable(count: Int)
        case added
        case rejected
    }

    private let log = Logger(subsystem: "dev.local.DragShelf", category: "Drop")
    var model: ShelfModel?
    var previews: FilePreviewStore?
    var settings = ShelfSettings() {
        didSet {
            refreshContent()
        }
    }
    var displayMode: ShelfDisplayMode {
        get { settings.displayMode }
        set { settings.displayMode = newValue; refreshContent() }
    }
    var expansionDirection: ShelfExpansionDirection = .up
    var isCompact = false {
        didSet {
            if isCompact { closePreview() }
            needsDisplay = true
        }
    }
    var selectedIndices: IndexSet = [] {
        didSet { needsDisplay = true }
    }

    var onDisplayModeChange: ((ShelfDisplayMode) -> Void)?
    var onPlacementChange: ((ShelfPlacement) -> Void)?
    var onItemSizeChange: ((ShelfItemSize) -> Void)?
    var onOpenManagement: (() -> Void)?
    var onOpenAbout: (() -> Void)?
    var onQuit: (() -> Void)?
    var onUserInteraction: (() -> Void)?
    var onHoverStateChange: ((Bool) -> Void)?
    var onDragHoverStateChange: ((Bool) -> Void)?
    var onRequestExpandFromCompact: (() -> Void)?

    private var scrollOffset: CGFloat = 0
    private var pendingDragIndices: [Int] = []
    private var pendingAnchorIndex: Int?
    private var lastClickedIndex: Int?
    private var mouseDownEvent: NSEvent?
    private var mouseDownPoint = NSPoint.zero
    private var isDraggingAllPill = false
    private var didStartDragSession = false
    private var hoverTrackingArea: NSTrackingArea?
    private var hoveredURL: URL?
    private var hoveredIndex: Int?
    private var hoverPoint: NSPoint?
    private var hoveredHeaderControl: HeaderControl?
    private var previewedURLs: [URL] = []
    private var previewedURL: URL? {
        guard let panel = controlledPreviewPanel,
              previewedURLs.indices.contains(panel.currentPreviewItemIndex) else {
            return previewedURLs.first
        }
        return previewedURLs[panel.currentPreviewItemIndex]
    }
    private weak var controlledPreviewPanel: QLPreviewPanel?
    private var originalPreviewLevel: NSWindow.Level?
    private weak var previousKeyWindow: NSWindow?
    private var dropState: DropVisualState = .idle
    private var dropStateResetWork: DispatchWorkItem?
    private var recentlyAddedURLs: Set<URL> = []
    private var internalDragSourceIndex: Int?
    private(set) var isMenuOpen = false
    var isPreviewActive: Bool { controlledPreviewPanel?.isVisible == true }
    var isDropHoverActive: Bool {
        if case .droppable = dropState { return true }
        if case .approaching = dropState { return true }
        return false
    }

    private enum HeaderControl {
        case layoutToggle
        case moreMenu
        case dragAll
    }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var needsPanelToBecomeKey: Bool { false }

    private var metrics: ShelfMetrics {
        ShelfMetrics(
            itemSize: settings.itemSize,
            showThumbnails: settings.showThumbnails,
            showFilenames: settings.showFilenames
        )
    }

    private var files: [URL] { model?.files ?? [] }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, Self.internalReorderType])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL, Self.internalReorderType])
    }

    func refreshContent() {
        let validIndices = IndexSet(selectedIndices.filter { files.indices.contains($0) })
        if validIndices != selectedIndices { selectedIndices = validIndices }
        scrollOffset = min(max(0, scrollOffset), maximumScrollOffset())
        if !previewedURLs.isEmpty {
            let existing = previewedURLs.filter { files.contains($0) && FileManager.default.fileExists(atPath: $0.path) }
            if existing.isEmpty {
                closePreview()
            } else if existing != previewedURLs {
                previewedURLs = existing
                controlledPreviewPanel?.reloadData()
            }
        }
        updateHover(at: hoverPoint)
        needsDisplay = true
    }

    func setApproachingDrag(_ approaching: Bool) {
        guard !isDropHoverActive || !approaching else { return }
        if approaching {
            if dropState == .idle {
                dropState = .approaching
                needsDisplay = true
            }
        } else if dropState == .approaching {
            dropState = .idle
            needsDisplay = true
        }
    }

    func selectAllItems() {
        guard !files.isEmpty else { return }
        selectedIndices = IndexSet(files.indices)
        onUserInteraction?()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                 options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                 owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    // MARK: - Geometry

    private var isDarkAppearance: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private var accentYellow: NSColor {
        NSColor(calibratedRed: 0.96, green: 0.77, blue: 0.24, alpha: 1.0)
    }

    private var headerRect: NSRect {
        NSRect(x: 0, y: 0, width: bounds.width, height: metrics.headerHeight)
    }

    private var layoutToggleRect: NSRect {
        NSRect(x: bounds.width - 58, y: 6, width: 24, height: 24)
    }

    private var moreButtonRect: NSRect {
        NSRect(x: bounds.width - 30, y: 6, width: 24, height: 24)
    }

    private var footerRect: NSRect {
        guard settings.displayMode == .icons, !files.isEmpty else { return .zero }
        return NSRect(x: 0, y: bounds.height - metrics.footerHeight, width: bounds.width, height: metrics.footerHeight)
    }

    private var dragAllPillRect: NSRect {
        guard !footerRect.isEmpty else { return .zero }
        let pillWidth: CGFloat = 124
        return NSRect(
            x: max(10, bounds.width - pillWidth - 10),
            y: footerRect.minY + 5,
            width: min(pillWidth, bounds.width - 20),
            height: 24
        )
    }

    private var dropZoneRect: NSRect {
        let m = metrics
        if files.isEmpty {
            return NSRect(
                x: 12,
                y: m.headerHeight + 10,
                width: max(40, bounds.width - 24),
                height: max(40, bounds.height - m.headerHeight - 22)
            )
        }
        switch settings.displayMode {
        case .list:
            if expansionDirection == .down {
                return NSRect(x: 10, y: m.headerHeight + 6, width: bounds.width - 20, height: m.verticalDropHeight - 10)
            } else {
                return NSRect(x: 10, y: bounds.height - m.verticalDropHeight + 4, width: bounds.width - 20, height: m.verticalDropHeight - 12)
            }
        case .icons:
            let top = m.headerHeight + 8
            let height = max(40, bounds.height - m.headerHeight - m.footerHeight - 16)
            if expansionDirection == .left {
                return NSRect(x: bounds.width - m.horizontalDropWidth + 2, y: top, width: m.horizontalDropWidth - 12, height: height)
            } else {
                return NSRect(x: 10, y: top, width: m.horizontalDropWidth - 12, height: height)
            }
        }
    }

    private var itemsViewportRect: NSRect {
        let m = metrics
        guard !files.isEmpty else { return .zero }
        switch settings.displayMode {
        case .list:
            if expansionDirection == .down {
                let top = dropZoneRect.maxY + 6
                return NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top - 4))
            } else {
                let top = m.headerHeight + 2
                let bottom = dropZoneRect.minY - 4
                return NSRect(x: 0, y: top, width: bounds.width, height: max(0, bottom - top))
            }
        case .icons:
            let top = m.headerHeight + 4
            let height = max(0, bounds.height - m.headerHeight - m.footerHeight - 8)
            if expansionDirection == .left {
                let left: CGFloat = 8
                let right = dropZoneRect.minX - 6
                return NSRect(x: left, y: top, width: max(0, right - left), height: height)
            } else {
                let left = dropZoneRect.maxX + 6
                let right = bounds.width - 8
                return NSRect(x: left, y: top, width: max(0, right - left), height: height)
            }
        }
    }

    private func itemRect(at index: Int) -> NSRect? {
        guard files.indices.contains(index), !itemsViewportRect.isEmpty else { return nil }
        let vp = itemsViewportRect
        switch settings.displayMode {
        case .list:
            let h = metrics.verticalRowHeight
            let y = vp.minY + CGFloat(index) * h - scrollOffset
            return NSRect(x: vp.minX + 6, y: y, width: vp.width - 12, height: h)
        case .icons:
            let w = metrics.horizontalTileWidth
            let x = vp.minX + CGFloat(index) * w - scrollOffset
            return NSRect(x: x, y: vp.minY + 2, width: w, height: vp.height - 4)
        }
    }

    private func itemIndex(at point: NSPoint) -> Int? {
        guard !isCompact, itemsViewportRect.contains(point), !files.isEmpty else { return nil }
        let vp = itemsViewportRect
        let idx: Int
        switch settings.displayMode {
        case .list:
            idx = Int((point.y - vp.minY + scrollOffset) / metrics.verticalRowHeight)
        case .icons:
            idx = Int((point.x - vp.minX + scrollOffset) / metrics.horizontalTileWidth)
        }
        return files.indices.contains(idx) ? idx : nil
    }

    private func maximumScrollOffset() -> CGFloat {
        guard !files.isEmpty, !itemsViewportRect.isEmpty else { return 0 }
        switch settings.displayMode {
        case .list:
            let total = CGFloat(files.count) * metrics.verticalRowHeight
            return max(0, total - itemsViewportRect.height)
        case .icons:
            let total = CGFloat(files.count) * metrics.horizontalTileWidth
            return max(0, total - itemsViewportRect.width)
        }
    }

    private func removeRect(for frame: NSRect) -> NSRect {
        switch settings.displayMode {
        case .list:
            return NSRect(x: frame.maxX - 28, y: frame.midY - 10, width: 20, height: 20)
        case .icons:
            return NSRect(x: frame.maxX - 24, y: frame.minY + 4, width: 20, height: 20)
        }
    }

    /// Resolve the current geometry, rather than retaining an index across mutations.
    func previewURL(at point: NSPoint) -> URL? {
        guard bounds.contains(point),
              let index = itemIndex(at: point),
              let frame = itemRect(at: index),
              frame.contains(point),
              !removeRect(for: frame).insetBy(dx: -5, dy: -5).contains(point) else { return nil }
        let url = files[index]
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - Hover & Focus

    override func mouseEntered(with event: NSEvent) {
        onHoverStateChange?(true)
        if isCompact {
            onRequestExpandFromCompact?()
        }
        mouseMoved(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hoverPoint = nil
        hoveredURL = nil
        hoveredIndex = nil
        hoveredHeaderControl = nil
        toolTip = nil
        needsDisplay = true
        onHoverStateChange?(false)
        releaseHoverFocus()
    }

    private func updateHover(at point: NSPoint?) {
        hoverPoint = point
        if let point, !isCompact {
            if layoutToggleRect.contains(point) {
                hoveredHeaderControl = .layoutToggle
            } else if moreButtonRect.contains(point) {
                hoveredHeaderControl = .moreMenu
            } else if !dragAllPillRect.isEmpty, dragAllPillRect.contains(point) {
                hoveredHeaderControl = .dragAll
            } else {
                hoveredHeaderControl = nil
            }
        } else {
            hoveredHeaderControl = nil
        }

        let newIndex = point.flatMap { itemIndex(at: $0) }
        let url = point.flatMap { previewURL(at: $0) }
        if hoveredURL != url || hoveredIndex != newIndex {
            hoveredURL = url
            hoveredIndex = newIndex
            updateTooltip(for: newIndex)
            needsDisplay = true
        } else if hoveredHeaderControl != nil {
            needsDisplay = true
        }
        guard url != nil, window?.isVisible == true, NSEvent.pressedMouseButtons == 0 else {
            releaseHoverFocus()
            return
        }
    }

    private func updateTooltip(for index: Int?) {
        guard let index, files.indices.contains(index) else {
            toolTip = nil
            return
        }
        let url = files[index]
        var parts = [url.lastPathComponent, url.path]
        if let size = FilePreviewStore.formattedFileSize(for: url) {
            parts.append(size)
        }
        parts.append(L(.previewHelp))
        toolTip = parts.joined(separator: "\n")
    }

    private func acquireFileFocus(activateApp: Bool = false) {
        guard let window else { return }
        if activateApp {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else if !window.isKeyWindow {
            previousKeyWindow = NSApp.keyWindow
            window.makeKey()
        }
        window.makeFirstResponder(self)
    }

    private func releaseHoverFocus() {
        guard window?.isKeyWindow == true, selectedIndices.isEmpty, !isPreviewActive else { return }
        window?.resignKey()
        if previousKeyWindow?.isVisible == true { previousKeyWindow?.makeKey() }
        previousKeyWindow = nil
    }

    // MARK: - Keyboard & Quick Look

    static func isPreviewKey(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.keyCode == 49 && !event.isARepeat &&
            event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "a" {
            selectAllItems()
            return
        }
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "z" {
            if model?.undo() == true { onUserInteraction?() }
            return
        }
        if event.keyCode == 51 || event.keyCode == 117 { // Backspace / Forward Delete
            if !selectedIndices.isEmpty {
                model?.remove(indices: selectedIndices)
                selectedIndices.removeAll()
                onUserInteraction?()
                return
            }
        }
        if Self.isPreviewKey(event), NSEvent.pressedMouseButtons == 0 {
            if let url = preferredPreviewURL() {
                togglePreview(for: url)
                return
            }
        }
        if handleArrowNavigation(event) {
            return
        }
        if event.keyCode == 53 {
            if controlledPreviewPanel?.isVisible == true {
                closePreview()
            } else if !selectedIndices.isEmpty {
                selectedIndices.removeAll()
            }
            return
        }
        if !event.isARepeat {
            super.keyDown(with: event)
        }
    }

    func preferredPreviewURL() -> URL? {
        for idx in selectedIndices.sorted() where files.indices.contains(idx) {
            let url = files[idx]
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return hoverPoint.flatMap { previewURL(at: $0) }
    }

    private func handleArrowNavigation(_ event: NSEvent) -> Bool {
        guard !files.isEmpty else { return false }
        let step: Int
        switch event.keyCode {
        case 126, 123: step = -1 // Up / Left
        case 125, 124: step = 1  // Down / Right
        default: return false
        }
        let current = selectedIndices.first ?? -1
        let next = current < 0 ? 0 : min(max(0, current + step), files.count - 1)
        selectedIndices = [next]
        lastClickedIndex = next
        if controlledPreviewPanel?.isVisible == true,
           let idx = previewedURLs.firstIndex(of: files[next]) {
            controlledPreviewPanel?.currentPreviewItemIndex = idx
        }
        onUserInteraction?()
        return true
    }

    func togglePreview(for url: URL) {
        guard window?.isVisible == true, files.contains(url),
              FileManager.default.fileExists(atPath: url.path),
              NSEvent.pressedMouseButtons == 0 else { return }
        if controlledPreviewPanel?.isVisible == true, previewedURL == url {
            closePreview()
            return
        }
        let previewable = files.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard let startIndex = previewable.firstIndex(of: url) else { return }
        previewedURLs = previewable
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(self)
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.updateController()
        panel.makeKeyAndOrderFront(nil)
        if controlledPreviewPanel !== panel {
            panel.updateController()
        }
        guard controlledPreviewPanel === panel else {
            panel.orderOut(nil)
            previewedURLs = []
            log.error("Quick Look could not acquire the shelf responder")
            NSSound.beep()
            return
        }
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.reloadData()
        panel.currentPreviewItemIndex = startIndex
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        !previewedURLs.isEmpty
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        controlledPreviewPanel = panel
        originalPreviewLevel = panel.level
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
        if let originalPreviewLevel { panel.level = originalPreviewLevel }
        originalPreviewLevel = nil
        controlledPreviewPanel = nil
        previewedURLs = []
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewedURLs.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        previewedURLs.indices.contains(index) ? (previewedURLs[index] as NSURL) : nil
    }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        if event.keyCode == 49, event.isARepeat { return true }
        if Self.isPreviewKey(event) {
            closePreview()
            return true
        }
        if event.keyCode == 53 { closePreview(); return true }
        return false
    }

    private func closePreview() {
        guard let panel = controlledPreviewPanel else { previewedURLs = []; return }
        panel.orderOut(nil)
        previewedURLs = []
        panel.updateController()
        updateHover(at: hoverPoint)
    }

    func endPreviewInteraction() {
        closePreview()
        hoverPoint = nil
        hoveredURL = nil
        hoveredIndex = nil
        releaseHoverFocus()
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        let dark = isDarkAppearance
        let panelRect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let cornerRadius: CGFloat = isCompact ? 14 : 15
        let bgPath = NSBezierPath(roundedRect: panelRect, xRadius: cornerRadius, yRadius: cornerRadius)

        let surfaceFill = dark
            ? NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.21, alpha: 0.72)
            : NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.78)
        surfaceFill.setFill()
        bgPath.fill()

        let borderColor: NSColor
        if case .droppable = dropState {
            accentYellow.withAlphaComponent(dark ? 0.10 : 0.08).setFill()
            bgPath.fill()
            borderColor = accentYellow
            bgPath.lineWidth = 1.8
        } else {
            borderColor = dark
                ? NSColor.white.withAlphaComponent(0.18)
                : NSColor.black.withAlphaComponent(0.14)
            bgPath.lineWidth = 1
        }
        borderColor.setStroke()
        bgPath.stroke()

        if isCompact {
            drawCompactPill(dark: dark)
            return
        }

        drawHeader(dark: dark)

        if files.isEmpty {
            drawDropZone(in: dropZoneRect, isEmpty: true, dark: dark)
            return
        }

        if isDropHoverActive {
            // While dragging external files, turn the entire shelf body below the header
            // into a single large drop target overlay (just like the reference design).
            let fullBody = NSRect(
                x: 10,
                y: metrics.headerHeight + 8,
                width: max(40, bounds.width - 20),
                height: max(40, bounds.height - metrics.headerHeight - 18)
            )
            drawDropZone(in: fullBody, isEmpty: true, dark: dark)
            return
        }

        drawItemsArea(dark: dark)
        drawDropZone(in: dropZoneRect, isEmpty: false, dark: dark)
        if !footerRect.isEmpty {
            drawFooter(dark: dark)
        }
    }

    private func drawCompactPill(dark: Bool) {
        if let icon = ShelfManagementWindow.productIconImage() {
            drawImage(icon, fitting: NSRect(x: 10, y: 7, width: 22, height: 22))
        }
        let badge = L(.countBadge, files.count)
        drawText(badge,
                 in: NSRect(x: 38, y: 9, width: bounds.width - 46, height: 18),
                 size: 13, weight: .semibold, alignment: .left,
                 color: dark ? .white : .labelColor)
    }

    private func drawHeader(dark: Bool) {
        let primaryText = dark ? NSColor.white.withAlphaComponent(0.95) : NSColor.labelColor
        if let icon = ShelfManagementWindow.productIconImage() {
            drawImage(icon, fitting: NSRect(x: 12, y: 8, width: 20, height: 20))
        }
        drawText("DragShelf",
                 in: NSRect(x: 38, y: 9, width: 82, height: 18),
                 size: 13, weight: .semibold, color: primaryText)

        if !files.isEmpty {
            let badgeText = L(.countBadge, files.count)
            let badgeFont = NSFont.systemFont(ofSize: 11, weight: .medium)
            let textSize = (badgeText as NSString).size(withAttributes: [.font: badgeFont])
            let badgeW = max(32, ceil(textSize.width) + 14)
            let badgeRect = NSRect(x: 112, y: 9, width: badgeW, height: 18)
            let pillColor = dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.08)
            pillColor.setFill()
            NSBezierPath(roundedRect: badgeRect, xRadius: 9, yRadius: 9).fill()
            drawText(badgeText,
                     in: NSRect(x: badgeRect.minX, y: badgeRect.minY + 1.5, width: badgeRect.width, height: 16),
                     size: 11, weight: .medium, alignment: .center,
                     color: dark ? NSColor.white.withAlphaComponent(0.9) : .labelColor)
        }

        let toggleSymbol = settings.displayMode == .list ? "square.grid.2x2" : "list.bullet"
        drawHeaderSymbol(toggleSymbol, in: layoutToggleRect,
                         highlighted: hoveredHeaderControl == .layoutToggle, dark: dark)
        drawHeaderSymbol("ellipsis", in: moreButtonRect,
                         highlighted: hoveredHeaderControl == .moreMenu, dark: dark)

        let dividerColor = dark ? NSColor.white.withAlphaComponent(0.12) : NSColor.black.withAlphaComponent(0.10)
        dividerColor.setFill()
        NSRect(x: 10, y: metrics.headerHeight - 1, width: bounds.width - 20, height: 1).fill()
    }

    private func drawHeaderSymbol(_ name: String, in rect: NSRect, highlighted: Bool, dark: Bool) {
        if highlighted {
            let bg = dark ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.08)
            bg.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
        }
        let tint = dark ? NSColor.white.withAlphaComponent(0.85) : NSColor.secondaryLabelColor
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
            .applying(.init(paletteColors: [tint]))
        if let img = NSImage(systemSymbolName: name, accessibilityDescription: name)?
            .withSymbolConfiguration(config) {
            drawImage(img, fitting: rect.insetBy(dx: 4, dy: 4), aspectFill: false)
        }
    }

    private func drawItemsArea(dark: Bool) {
        let vp = itemsViewportRect
        guard !vp.isEmpty else { return }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: vp).addClip()
        for (index, url) in files.enumerated() {
            guard let frame = itemRect(at: index), frame.intersects(vp) else { continue }
            drawItem(url, at: index, in: frame, dark: dark)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawItem(_ url: URL, at index: Int, in frame: NSRect, dark: Bool) {
        let isSelected = selectedIndices.contains(index)
        let isHovered = hoveredIndex == index
        let isRecent = recentlyAddedURLs.contains(url)

        if isSelected {
            accentYellow.withAlphaComponent(dark ? 0.22 : 0.20).setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8).fill()
            accentYellow.withAlphaComponent(0.65).setStroke()
            let stroke = NSBezierPath(roundedRect: frame.insetBy(dx: 2.5, dy: 2.5), xRadius: 8, yRadius: 8)
            stroke.lineWidth = 1
            stroke.stroke()
        } else if isRecent {
            accentYellow.withAlphaComponent(0.14).setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8).fill()
        } else if isHovered {
            (dark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.05)).setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8).fill()
        }

        let image = previews?.image(for: url) ?? NSWorkspace.shared.icon(forFile: url.path)
        let isThumbnail = previews?.isFramedImageThumbnail(for: url) == true
        let exists = FileManager.default.fileExists(atPath: url.path)
        let rawTitle = exists ? url.lastPathComponent : "⚠︎ \(url.lastPathComponent)"
        let titleColor = exists
            ? (dark ? NSColor.white.withAlphaComponent(0.92) : NSColor.labelColor)
            : NSColor.secondaryLabelColor

        switch settings.displayMode {
        case .list:
            var textStartX = frame.minX + 10
            if settings.showThumbnails {
                let thumbH = min(frame.height - 14, 38)
                let thumbW = isThumbnail ? min(thumbH * 1.25, 44) : thumbH
                let thumbRect = NSRect(x: frame.minX + 10, y: frame.midY - thumbH / 2, width: thumbW, height: thumbH)
                drawFileVisual(image, in: thumbRect, framedThumbnail: isThumbnail)
                textStartX = thumbRect.maxX + 12
            }
            if settings.showFilenames {
                let trailingReserve: CGFloat = isHovered ? 32 : 10
                let textRect = NSRect(
                    x: textStartX,
                    y: frame.midY - 9,
                    width: max(36, frame.maxX - textStartX - trailingReserve),
                    height: 18
                )
                drawText(rawTitle, in: textRect, size: 13, weight: .medium, alignment: .left, color: titleColor)
            }
            if index < files.count - 1 {
                let sep = dark ? NSColor.white.withAlphaComponent(0.09) : NSColor.black.withAlphaComponent(0.08)
                sep.setFill()
                NSRect(x: frame.minX + 8, y: frame.maxY - 1, width: frame.width - 16, height: 1).fill()
            }

        case .icons:
            let thumbSide = max(24, metrics.thumbnailSize)
            if settings.showThumbnails {
                let thumbRect = NSRect(
                    x: frame.midX - thumbSide / 2,
                    y: frame.minY + 10,
                    width: thumbSide,
                    height: thumbSide * 0.86
                )
                drawFileVisual(image, in: thumbRect, framedThumbnail: isThumbnail)
            }
            if settings.showFilenames {
                let labelY = settings.showThumbnails ? frame.minY + 10 + thumbSide * 0.86 + 6 : frame.midY - 9
                drawText(rawTitle,
                         in: NSRect(x: frame.minX + 4, y: labelY, width: frame.width - 8, height: 18),
                         size: 11.5, weight: .medium, alignment: .center, color: titleColor)
            }
        }

        if isHovered {
            drawRemoveButton(in: removeRect(for: frame), dark: dark)
        }
    }

    private func drawFileVisual(_ image: NSImage, in rect: NSRect, framedThumbnail: Bool) {
        if framedThumbnail {
            NSGraphicsContext.saveGraphicsState()
            let clip = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            clip.addClip()
            drawImage(image, fitting: rect, aspectFill: true)
            NSGraphicsContext.restoreGraphicsState()
            NSColor.white.withAlphaComponent(0.75).setStroke()
            let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
            border.lineWidth = 1.2
            border.stroke()
        } else {
            drawImage(image, fitting: rect, aspectFill: false)
        }
    }

    private func drawRemoveButton(in rect: NSRect, dark: Bool) {
        let bg = dark ? NSColor.black.withAlphaComponent(0.65) : NSColor.black.withAlphaComponent(0.55)
        bg.setFill()
        NSBezierPath(ovalIn: rect).fill()
        let config = NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
            .applying(.init(paletteColors: [.white]))
        if let img = NSImage(systemSymbolName: "xmark", accessibilityDescription: L(.remove))?
            .withSymbolConfiguration(config) {
            drawImage(img, fitting: rect.insetBy(dx: 5, dy: 5), aspectFill: false)
        }
    }

    private func drawDropZone(in rect: NSRect, isEmpty: Bool, dark: Bool) {
        guard !rect.isEmpty else { return }
        let radius: CGFloat = isEmpty ? 12 : 10
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        switch dropState {
        case .idle:
            (dark ? NSColor.white.withAlphaComponent(0.04) : NSColor.black.withAlphaComponent(0.03)).setFill()
            path.fill()
            path.setLineDash([5, 4], count: 2, phase: 0)
            path.lineWidth = 1.1
            (dark ? NSColor.white.withAlphaComponent(0.28) : NSColor.black.withAlphaComponent(0.22)).setStroke()
            path.stroke()

        case .approaching:
            accentYellow.withAlphaComponent(0.10).setFill()
            path.fill()
            path.setLineDash([5, 4], count: 2, phase: 0)
            path.lineWidth = 1.3
            accentYellow.withAlphaComponent(0.65).setStroke()
            path.stroke()

        case .droppable:
            accentYellow.withAlphaComponent(dark ? 0.22 : 0.18).setFill()
            path.fill()
            path.lineWidth = 1.6
            accentYellow.setStroke()
            path.stroke()

        case .added:
            NSColor.systemGreen.withAlphaComponent(0.18).setFill()
            path.fill()
            path.lineWidth = 1.4
            NSColor.systemGreen.withAlphaComponent(0.85).setStroke()
            path.stroke()

        case .rejected:
            NSColor.systemOrange.withAlphaComponent(0.18).setFill()
            path.fill()
            path.lineWidth = 1.4
            NSColor.systemOrange.withAlphaComponent(0.85).setStroke()
            path.stroke()
        }

        let labelColor = dark ? NSColor.white.withAlphaComponent(0.92) : NSColor.labelColor
        let symbolName: String
        let symbolColor: NSColor
        let title: String

        switch dropState {
        case .idle, .approaching:
            if isEmpty {
                symbolName = "tray.and.arrow.down"
                symbolColor = accentYellow
                title = files.isEmpty ? L(.dropHere) : L(.addHere)
            } else if settings.displayMode == .icons {
                symbolName = "plus"
                symbolColor = accentYellow
                title = L(.addShort)
            } else {
                symbolName = "tray.and.arrow.down"
                symbolColor = accentYellow
                title = L(.addHere)
            }
        case .droppable(let count):
            symbolName = "tray.and.arrow.down.fill"
            symbolColor = accentYellow
            title = count > 1 ? L(.releaseToAddCount, count) : L(.releaseToAdd)
        case .added:
            symbolName = "checkmark.circle.fill"
            symbolColor = .systemGreen
            title = L(.addedSuccess)
        case .rejected:
            symbolName = "exclamationmark.triangle.fill"
            symbolColor = .systemOrange
            title = L(.unsupportedDrop)
        }

        if isEmpty || settings.displayMode == .icons {
            let iconSize: CGFloat = isEmpty ? 30 : 20
            let iconRect = NSRect(x: rect.midX - iconSize / 2, y: rect.midY - iconSize + 2, width: iconSize, height: iconSize)
            drawSymbol(symbolName, color: symbolColor, in: iconRect, pointSize: isEmpty ? 24 : 16)
            drawText(title,
                     in: NSRect(x: rect.minX + 6, y: iconRect.maxY + 6, width: rect.width - 12, height: 18),
                     size: isEmpty ? 13 : 11, weight: .medium, alignment: .center, color: labelColor)
        } else {
            let iconSize: CGFloat = 18
            let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
            let textW = min(rect.width - 44, ceil((title as NSString).size(withAttributes: [.font: font]).width) + 4)
            let totalW = iconSize + 8 + textW
            let startX = rect.midX - totalW / 2
            drawSymbol(symbolName, color: symbolColor,
                       in: NSRect(x: startX, y: rect.midY - iconSize / 2, width: iconSize, height: iconSize),
                       pointSize: 15)
            drawText(title,
                     in: NSRect(x: startX + iconSize + 8, y: rect.midY - 8.5, width: textW, height: 18),
                     size: 12.5, weight: .medium, alignment: .left, color: labelColor)
        }
    }

    private func drawFooter(dark: Bool) {
        let sep = dark ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.08)
        sep.setFill()
        NSRect(x: 10, y: footerRect.minY, width: bounds.width - 20, height: 1).fill()

        let hintColor = dark ? NSColor.white.withAlphaComponent(0.62) : NSColor.secondaryLabelColor
        if dragAllPillRect.minX > 110 {
            drawText(L(.dragToTakeOut),
                     in: NSRect(x: 12, y: footerRect.minY + 9, width: dragAllPillRect.minX - 18, height: 16),
                     size: 11, weight: .regular, alignment: .left, color: hintColor)
        }

        let pill = dragAllPillRect
        let pillBg = hoveredHeaderControl == .dragAll
            ? (dark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.10))
            : (dark ? NSColor.white.withAlphaComponent(0.09) : NSColor.black.withAlphaComponent(0.06))
        pillBg.setFill()
        let pillPath = NSBezierPath(roundedRect: pill, xRadius: 7, yRadius: 7)
        pillPath.fill()
        (dark ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.12)).setStroke()
        pillPath.lineWidth = 0.8
        pillPath.stroke()

        drawSymbol("square.3.layers.3d.top.filled", color: accentYellow,
                   in: NSRect(x: pill.minX + 8, y: pill.midY - 7, width: 14, height: 14),
                   pointSize: 11.5)
        drawText(L(.dragAll),
                 in: NSRect(x: pill.minX + 24, y: pill.midY - 7.5, width: pill.width - 28, height: 16),
                 size: 11, weight: .medium, alignment: .center,
                 color: dark ? NSColor.white.withAlphaComponent(0.92) : .labelColor)
    }

    private func drawSymbol(_ name: String, color: NSColor, in rect: NSRect, pointSize: CGFloat) {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            .applying(.init(paletteColors: [color]))
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: name)?
            .withSymbolConfiguration(config) else { return }
        drawImage(img, fitting: rect, aspectFill: false)
    }

    private func drawImage(_ image: NSImage, fitting rect: NSRect, aspectFill: Bool = false) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = aspectFill
            ? max(rect.width / size.width, rect.height / size.height)
            : min(rect.width / size.width, rect.height / size.height)
        let fitted = NSRect(x: rect.midX - size.width * scale / 2,
                            y: rect.midY - size.height * scale / 2,
                            width: size.width * scale, height: size.height * scale)
        image.draw(in: fitted, from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    }

    private func drawText(_ text: String, in rect: NSRect, size: CGFloat,
                          weight: NSFont.Weight = .regular, alignment: NSTextAlignment = .left,
                          color: NSColor = .labelColor) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        paragraph.alignment = alignment
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }

    // MARK: - Drag Destination

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        releaseHoverFocus()
        onDragHoverStateChange?(true)
        if sender.draggingPasteboard.types?.contains(Self.internalReorderType) == true {
            return .move
        }
        if isCompact {
            onRequestExpandFromCompact?()
        }
        guard sender.draggingPasteboard.types?.contains(.fileURL) == true else {
            showTemporaryDropState(.rejected)
            return []
        }
        let count = draggingFileCount(in: sender)
        dropStateResetWork?.cancel()
        dropState = .droppable(count: count)
        needsDisplay = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.types?.contains(Self.internalReorderType) == true {
            return .move
        }
        return sender.draggingPasteboard.types?.contains(.fileURL) == true ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragHoverStateChange?(false)
        if case .droppable = dropState {
            dropState = .idle
            needsDisplay = true
        }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if sender.draggingPasteboard.types?.contains(Self.internalReorderType) == true {
            return true
        }
        return sender.draggingPasteboard.types?.contains(.fileURL) == true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragHoverStateChange?(false)
        if let rawIndex = sender.draggingPasteboard.string(forType: Self.internalReorderType),
           let sourceIndex = Int(rawIndex) {
            let point = convert(sender.draggingLocation, from: nil)
            if let destIndex = itemIndex(at: point), destIndex != sourceIndex {
                model?.move(from: sourceIndex, to: destIndex)
                selectedIndices = [destIndex]
                onUserInteraction?()
            }
            dropState = .idle
            needsDisplay = true
            return true
        }

        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: options
        ) as? [URL] ?? []
        guard !urls.isEmpty else {
            showTemporaryDropState(.rejected)
            return false
        }
        model?.add(urls)
        recentlyAddedURLs = Set(urls)
        showTemporaryDropState(.added)
        onUserInteraction?()
        log.info("Parked \(urls.count) file URLs")
        return true
    }

    private func draggingFileCount(in sender: NSDraggingInfo) -> Int {
        let items = sender.draggingPasteboard.pasteboardItems ?? []
        let fileCount = items.filter { $0.types.contains(.fileURL) }.count
        return max(1, fileCount)
    }

    private func showTemporaryDropState(_ state: DropVisualState) {
        dropStateResetWork?.cancel()
        dropState = state
        needsDisplay = true
        let work = DispatchWorkItem { [weak self] in
            self?.dropState = .idle
            self?.recentlyAddedURLs.removeAll()
            self?.needsDisplay = true
        }
        dropStateResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    // MARK: - Scrolling & Mouse

    override func scrollWheel(with event: NSEvent) {
        guard !isCompact else { return }
        hoverPoint = convert(event.locationInWindow, from: nil)
        let delta = settings.displayMode == .icons
            ? (abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY)
            : event.scrollingDeltaY
        scrollContent(by: delta)
        onUserInteraction?()
    }

    func scrollContent(by delta: CGFloat) {
        scrollOffset = min(max(0, scrollOffset - delta), maximumScrollOffset())
        updateHover(at: hoverPoint)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onUserInteraction?()
        if isCompact {
            onRequestExpandFromCompact?()
            return
        }
        closePreview()
        let point = convert(event.locationInWindow, from: nil)
        updateHover(at: point)

        // Guard against accidental header clicks while a drag session is active.
        if isDropHoverActive { return }

        if layoutToggleRect.contains(point) {
            let next: ShelfDisplayMode = settings.displayMode == .list ? .icons : .list
            onDisplayModeChange?(next)
            return
        }
        if moreButtonRect.contains(point) {
            showMoreMenu(at: NSPoint(x: moreButtonRect.minX, y: moreButtonRect.maxY + 2))
            return
        }
        if !dragAllPillRect.isEmpty, dragAllPillRect.contains(point), !files.isEmpty {
            isDraggingAllPill = true
            pendingDragIndices = Array(files.indices)
            mouseDownEvent = event
            mouseDownPoint = point
            return
        }

        guard let index = itemIndex(at: point), let frame = itemRect(at: index), frame.contains(point) else {
            if !selectedIndices.isEmpty { selectedIndices.removeAll() }
            return
        }
        if removeRect(for: frame).insetBy(dx: -5, dy: -5).contains(point) {
            model?.remove(at: index)
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            if selectedIndices.contains(index) {
                selectedIndices.remove(index)
            } else {
                selectedIndices.insert(index)
            }
            lastClickedIndex = index
        } else if flags.contains(.shift), let anchor = lastClickedIndex, files.indices.contains(anchor) {
            let lower = min(anchor, index)
            let upper = max(anchor, index)
            selectedIndices = IndexSet(lower...upper)
        } else {
            if !selectedIndices.contains(index) {
                selectedIndices = [index]
            }
            lastClickedIndex = index
        }

        acquireFileFocus(activateApp: false)
        didStartDragSession = false
        isDraggingAllPill = false
        pendingAnchorIndex = index
        pendingDragIndices = selectedIndices.contains(index) ? selectedIndices.sorted() : [index]
        mouseDownEvent = event
        mouseDownPoint = point
    }

    override func mouseDragged(with event: NSEvent) {
        guard !pendingDragIndices.isEmpty, let mouseDownEvent else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - mouseDownPoint.x, point.y - mouseDownPoint.y) >= 4 else { return }
        didStartDragSession = true

        let dragIndices = pendingDragIndices.filter { files.indices.contains($0) }
        let anchorIndex = pendingAnchorIndex
        let draggingAll = isDraggingAllPill
        pendingDragIndices = []
        pendingAnchorIndex = nil
        isDraggingAllPill = false
        self.mouseDownEvent = nil

        let validPairs: [(Int, URL)] = dragIndices.compactMap { idx in
            let url = files[idx]
            return FileManager.default.fileExists(atPath: url.path) ? (idx, url) : nil
        }
        guard !validPairs.isEmpty else { return }

        endPreviewInteraction()

        var items: [NSDraggingItem] = []
        for (idx, url) in validPairs {
            let pbItem = NSPasteboardItem()
            pbItem.setString(url.absoluteString, forType: .fileURL)
            if !draggingAll, validPairs.count == 1, let anchor = anchorIndex {
                pbItem.setString(String(anchor), forType: Self.internalReorderType)
            }
            let dragItem = NSDraggingItem(pasteboardWriter: pbItem)
            let frame = itemRect(at: idx) ?? NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48)
            let thumbFrame = NSRect(x: frame.minX + 8, y: frame.minY + 8, width: 42, height: 42)
            dragItem.setDraggingFrame(thumbFrame,
                                      contents: previews?.image(for: url) ?? NSWorkspace.shared.icon(forFile: url.path))
            items.append(dragItem)
        }
        beginDraggingSession(with: items, event: mouseDownEvent, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        let clickedItemWithoutDrag = !didStartDragSession && !selectedIndices.isEmpty && !pendingDragIndices.isEmpty
        pendingDragIndices = []
        pendingAnchorIndex = nil
        isDraggingAllPill = false
        didStartDragSession = false
        mouseDownEvent = nil
        if clickedItemWithoutDrag {
            // Activate DragShelf on item click (not drag) so Space/Delete/Arrows work immediately.
            acquireFileFocus(activateApp: true)
        }
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func rightMouseDown(with event: NSEvent) {
        guard !isCompact else {
            onRequestExpandFromCompact?()
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard let index = itemIndex(at: point), files.indices.contains(index) else {
            showMoreMenu(at: point)
            return
        }
        if !selectedIndices.contains(index) {
            selectedIndices = [index]
        }
        showContextMenu(for: index, at: point)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy] : .copy
    }

    // MARK: - Menus

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        onUserInteraction?()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        onUserInteraction?()
    }

    private func showMoreMenu(at point: NSPoint) {
        let menu = NSMenu()
        menu.delegate = self

        let verticalItem = NSMenuItem(title: L(.switchToVertical), action: #selector(menuSwitchVertical), keyEquivalent: "")
        verticalItem.target = self
        verticalItem.state = settings.displayMode == .list ? .on : .off
        menu.addItem(verticalItem)

        let horizontalItem = NSMenuItem(title: L(.switchToHorizontal), action: #selector(menuSwitchHorizontal), keyEquivalent: "")
        horizontalItem.target = self
        horizontalItem.state = settings.displayMode == .icons ? .on : .off
        menu.addItem(horizontalItem)

        let positionParent = NSMenuItem(title: L(.placement), action: nil, keyEquivalent: "")
        let positionSubmenu = NSMenu()
        let placementEntries: [(ShelfPlacement, AppText)] = [
            (.leftTop, .leftTop), (.rightTop, .rightTop),
            (.leftBottom, .leftBottom), (.rightBottom, .rightBottom),
            (.nearDrag, .nearDrag),
        ]
        for (idx, entry) in placementEntries.enumerated() {
            let item = NSMenuItem(title: L(entry.1), action: #selector(menuSelectPlacement(_:)), keyEquivalent: "")
            item.target = self
            item.tag = ShelfPlacement.allCases.firstIndex(of: entry.0) ?? idx
            item.state = settings.placement == entry.0 ? .on : .off
            positionSubmenu.addItem(item)
        }
        positionParent.submenu = positionSubmenu
        menu.addItem(positionParent)

        let sizeParent = NSMenuItem(title: L(.itemSize), action: nil, keyEquivalent: "")
        let sizeSubmenu = NSMenu()
        let sizeEntries: [(ShelfItemSize, AppText)] = [(.small, .sizeSmall), (.medium, .sizeMedium), (.large, .sizeLarge)]
        for (idx, entry) in sizeEntries.enumerated() {
            let item = NSMenuItem(title: L(entry.1), action: #selector(menuSelectItemSize(_:)), keyEquivalent: "")
            item.target = self
            item.tag = idx
            item.state = settings.itemSize == entry.0 ? .on : .off
            sizeSubmenu.addItem(item)
        }
        sizeParent.submenu = sizeSubmenu
        menu.addItem(sizeParent)

        menu.addItem(.separator())

        let selectAllItem = NSMenuItem(title: L(.selectAll), action: #selector(menuSelectAll), keyEquivalent: "")
        selectAllItem.target = self
        selectAllItem.isEnabled = !files.isEmpty
        menu.addItem(selectAllItem)

        let undoItem = NSMenuItem(title: L(.undoRemove), action: #selector(menuUndo), keyEquivalent: "")
        undoItem.target = self
        undoItem.isEnabled = model?.canUndo == true
        menu.addItem(undoItem)

        let clearItem = NSMenuItem(title: L(.clearShelf), action: #selector(menuClearAll), keyEquivalent: "")
        clearItem.target = self
        clearItem.isEnabled = !files.isEmpty
        menu.addItem(clearItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: L(.settings), action: #selector(menuOpenSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: L(.aboutApp), action: #selector(menuOpenAbout), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L(.quit), action: #selector(menuQuit), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        let adjusted = adjustedMenuPoint(for: menu, preferred: point)
        menu.popUp(positioning: nil, at: adjusted, in: self)
    }

    private func adjustedMenuPoint(for menu: NSMenu, preferred point: NSPoint) -> NSPoint {
        menu.update()
        let menuHeight = menu.size.height
        guard menuHeight > 0, let window, let screen = window.screen ?? NSScreen.main else { return point }
        let visible = screen.visibleFrame
        let screenPoint = window.convertPoint(toScreen: convert(point, to: nil))
        let spaceBelow = screenPoint.y - visible.minY
        guard spaceBelow < menuHeight + 12 else { return point }
        let desiredScreenY = min(visible.maxY - 12, visible.minY + menuHeight + 12)
        let deltaUp = desiredScreenY - screenPoint.y
        return NSPoint(x: point.x, y: point.y - deltaUp)
    }

    private func showContextMenu(for index: Int, at point: NSPoint) {
        guard files.indices.contains(index) else { return }
        let url = files[index]
        let menu = NSMenu()
        menu.delegate = self

        let headerTitle = FilePreviewStore.formattedFileSize(for: url)
            .map { "\(url.lastPathComponent) (\($0))" } ?? url.lastPathComponent
        let infoItem = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        infoItem.isEnabled = false
        menu.addItem(infoItem)
        menu.addItem(.separator())

        let qlItem = NSMenuItem(title: L(.quickLookPreview), action: #selector(contextQuickLook(_:)), keyEquivalent: "")
        qlItem.target = self
        qlItem.tag = index
        qlItem.isEnabled = FileManager.default.fileExists(atPath: url.path)
        menu.addItem(qlItem)

        let revealItem = NSMenuItem(title: L(.revealInFinder), action: #selector(contextRevealInFinder(_:)), keyEquivalent: "")
        revealItem.target = self
        revealItem.tag = index
        revealItem.isEnabled = FileManager.default.fileExists(atPath: url.path)
        menu.addItem(revealItem)

        let copyPathItem = NSMenuItem(title: L(.copyPath), action: #selector(contextCopyPath(_:)), keyEquivalent: "")
        copyPathItem.target = self
        copyPathItem.tag = index
        menu.addItem(copyPathItem)

        menu.addItem(.separator())

        let removeItem = NSMenuItem(title: L(.remove), action: #selector(contextRemove(_:)), keyEquivalent: "")
        removeItem.target = self
        removeItem.tag = index
        menu.addItem(removeItem)

        if model?.canUndo == true {
            let undoItem = NSMenuItem(title: L(.undoRemove), action: #selector(menuUndo), keyEquivalent: "")
            undoItem.target = self
            menu.addItem(undoItem)
        }

        let adjusted = adjustedMenuPoint(for: menu, preferred: point)
        menu.popUp(positioning: nil, at: adjusted, in: self)
    }

    @objc private func menuSwitchVertical() { onDisplayModeChange?(.list) }
    @objc private func menuSwitchHorizontal() { onDisplayModeChange?(.icons) }
    @objc private func menuSelectPlacement(_ sender: NSMenuItem) {
        let all = ShelfPlacement.allCases
        guard all.indices.contains(sender.tag) else { return }
        onPlacementChange?(all[sender.tag])
    }
    @objc private func menuSelectItemSize(_ sender: NSMenuItem) {
        let all = ShelfItemSize.allCases
        guard all.indices.contains(sender.tag) else { return }
        onItemSizeChange?(all[sender.tag])
    }
    @objc private func menuSelectAll() { selectAllItems() }
    @objc private func menuUndo() { _ = model?.undo() }
    @objc private func menuClearAll() { model?.removeAll(); selectedIndices.removeAll() }
    @objc private func menuOpenSettings() { onOpenManagement?() }
    @objc private func menuOpenAbout() { onOpenAbout?() }
    @objc private func menuQuit() { onQuit?() }

    @objc private func contextQuickLook(_ sender: NSMenuItem) {
        guard files.indices.contains(sender.tag) else { return }
        togglePreview(for: files[sender.tag])
    }
    @objc private func contextRevealInFinder(_ sender: NSMenuItem) {
        guard files.indices.contains(sender.tag) else { return }
        let urls = selectedIndices.count > 1
            ? selectedIndices.sorted().compactMap { files.indices.contains($0) ? files[$0] : nil }
            : [files[sender.tag]]
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }
    @objc private func contextCopyPath(_ sender: NSMenuItem) {
        guard files.indices.contains(sender.tag) else { return }
        let paths = selectedIndices.count > 1
            ? selectedIndices.sorted().compactMap { files.indices.contains($0) ? files[$0].path : nil }.joined(separator: "\n")
            : files[sender.tag].path
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths, forType: .string)
    }
    @objc private func contextRemove(_ sender: NSMenuItem) {
        if selectedIndices.count > 1 {
            model?.remove(indices: selectedIndices)
            selectedIndices.removeAll()
        } else {
            model?.remove(at: sender.tag)
        }
    }
}
