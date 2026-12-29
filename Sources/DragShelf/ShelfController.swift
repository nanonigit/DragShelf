import AppKit
import DragShelfCore
import OSLog
import QuartzCore

@MainActor
final class ShelfController {
    private let log = Logger(subsystem: "dev.local.DragShelf", category: "Shelf")
    let model = ShelfModel()
    private let previews = FilePreviewStore()
    private let panel: NSPanel
    private let effectView: NSVisualEffectView
    let dropView: ShelfDropView
    private var management: ShelfManagementWindow?
    private var lastScreen: NSScreen?
    private var lastPointer = NSPoint.zero
    private var isHovered = false
    private var isCompact = false
    private var compactTimer: Timer?
    private var screenObserver: NSObjectProtocol?

    var onLoginToggle: (() -> Void)?
    var onLanguageChange: (() -> Void)?
    var onMenuBarVisibilityChange: ((Bool) -> Void)?
    var onDockVisibilityChange: ((Bool) -> Void)?
    var onOpenInputSettings: (() -> Void)?
    var onCheckForUpdates: (() -> Void)?
    var onOpenAbout: (() -> Void)?
    var onQuit: (() -> Void)?
    var managementStatusProvider: (() -> ShelfManagementWindow.SystemStatus)?
    private var updateStatusText = ""
    private var updateBusy = false

    private(set) var settings: ShelfSettings {
        didSet {
            settings.save(to: .standard)
            dropView.settings = settings
        }
    }

    var displayMode: ShelfDisplayMode { settings.displayMode }
    var placement: ShelfPlacement { settings.placement }
    var transparencyPercent: Double { settings.transparencyPercent }
    var isVisible: Bool { panel.isVisible }
    var managementWindow: NSWindow? { management?.window }

    init() {
        settings = ShelfSettings.load(from: .standard)
        panel = ShelfPanel(
            contentRect: NSRect(x: 0, y: 0, width: 284, height: 184),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        effectView = NSVisualEffectView(frame: panel.contentView!.bounds)
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.autoresizingMask = [.width, .height]
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = 15
        effectView.layer?.masksToBounds = true

        dropView = ShelfDropView(frame: effectView.bounds)
        dropView.autoresizingMask = [.width, .height]
        dropView.model = model
        dropView.previews = previews
        dropView.settings = settings
        dropView.onDisplayModeChange = { [weak self] mode in self?.setDisplayMode(mode) }
        dropView.onPlacementChange = { [weak self] placement in self?.setPlacement(placement) }
        dropView.onItemSizeChange = { [weak self] size in self?.updateSettings { $0.itemSize = size } }
        dropView.onOpenManagement = { [weak self] in self?.openManagement() }
        dropView.onOpenAbout = { [weak self] in self?.onOpenAbout?() }
        dropView.onQuit = { [weak self] in self?.onQuit?() }
        dropView.onUserInteraction = { [weak self] in self?.noteInteraction() }
        dropView.onHoverStateChange = { [weak self] hovering in
            self?.isHovered = hovering
            if hovering {
                self?.expandFromCompactIfNeeded()
                self?.compactTimer?.invalidate()
            } else {
                self?.scheduleCompactIfNeeded()
            }
        }
        dropView.onDragHoverStateChange = { [weak self] active in
            if active {
                self?.expandFromCompactIfNeeded()
                self?.compactTimer?.invalidate()
            } else {
                self?.scheduleCompactIfNeeded()
            }
        }
        dropView.onRequestExpandFromCompact = { [weak self] in
            self?.expandFromCompactIfNeeded()
        }

        effectView.addSubview(dropView)
        panel.contentView = effectView
        panel.delegate = dropView
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.alphaValue = 1 - settings.transparencyPercent / 100
        panel.level = effectivePanelLevel
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

        model.didChange = { [weak self] in self?.refresh(animated: true) }
        previews.didUpdate = { [weak self] in
            self?.dropView.needsDisplay = true
            self?.management?.refreshFiles()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible else { return }
                self.updatePanelFrame(on: self.resolvedScreen(), animated: false)
            }
        }
    }

    deinit {
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        compactTimer?.invalidate()
    }

    private var effectivePanelLevel: NSWindow.Level {
        guard settings.alwaysOnTop else { return .normal }
        return model.files.isEmpty ? .floating : .statusBar
    }

    private func resolvedScreen() -> NSScreen? {
        if let lastScreen, NSScreen.screens.contains(lastScreen) {
            return lastScreen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    func show(near point: NSPoint) {
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? resolvedScreen()
        lastScreen = screen
        lastPointer = point
        expandFromCompactIfNeeded(animated: false)
        panel.level = effectivePanelLevel
        updatePanelFrame(on: screen, animated: false)
        panel.orderFrontRegardless()
        scheduleCompactIfNeeded()
        log.info("Shelf shown at x=\(self.panel.frame.minX) y=\(self.panel.frame.minY) width=\(self.panel.frame.width) height=\(self.panel.frame.height)")
    }

    func setApproachingDrag(_ approaching: Bool) {
        dropView.setApproachingDrag(approaching)
        if approaching {
            expandFromCompactIfNeeded()
            compactTimer?.invalidate()
        } else {
            scheduleCompactIfNeeded()
        }
    }

    func hide() {
        compactTimer?.invalidate()
        dropView.endPreviewInteraction()
        panel.orderOut(nil)
    }

    func hideIfEmpty() {
        if model.files.isEmpty { hide() }
    }

    func showRestoredItemsIfNeeded() {
        if !model.files.isEmpty { show(near: NSEvent.mouseLocation) }
    }

    func setDisplayMode(_ mode: ShelfDisplayMode) {
        updateSettings { $0.displayMode = mode }
    }

    func setPlacement(_ value: ShelfPlacement) {
        if settings.placement != value {
            settings.placement = value
        }
        updatePanelFrame(on: resolvedScreen(), animated: true)
        management?.refresh(settings: settings)
    }

    func setTransparency(_ percent: Double) {
        updateSettings { $0.transparencyPercent = min(60, max(0, percent)) }
    }

    func updateSettings(_ mutate: (inout ShelfSettings) -> Void) {
        var next = settings
        mutate(&next)
        settings = next
        panel.alphaValue = 1 - settings.transparencyPercent / 100
        panel.level = effectivePanelLevel
        if !settings.compactWhenIdle {
            isCompact = false
            dropView.isCompact = false
            compactTimer?.invalidate()
        } else {
            scheduleCompactIfNeeded()
        }
        if panel.isVisible {
            updatePanelFrame(on: resolvedScreen(), animated: true)
        }
        management?.refresh(settings: settings)
    }

    func openManagement() {
        if management == nil {
            let newManagement = ShelfManagementWindow(model: model, previews: previews, settings: settings)
            newManagement.onSettingsChange = { [weak self] updated in
                self?.updateSettings { $0 = updated }
            }
            newManagement.onDisplayModeChange = { [weak self] in self?.setDisplayMode($0) }
            newManagement.onLanguageChange = { [weak self] in self?.setLanguage($0) }
            newManagement.onPlacementChange = { [weak self] in self?.setPlacement($0) }
            newManagement.onTransparencyChange = { [weak self] in self?.setTransparency($0) }
            newManagement.onHistoryLimitChange = { [weak self] in self?.model.setMaximumItems($0) }
            newManagement.onLoginToggle = { [weak self] in self?.onLoginToggle?() }
            newManagement.onMenuBarVisibilityChange = { [weak self] in self?.onMenuBarVisibilityChange?($0) }
            newManagement.onDockVisibilityChange = { [weak self] in self?.onDockVisibilityChange?($0) }
            newManagement.onOpenInputSettings = { [weak self] in self?.onOpenInputSettings?() }
            newManagement.onCheckForUpdates = { [weak self] in self?.onCheckForUpdates?() }
            newManagement.onOpenAbout = { [weak self] in self?.onOpenAbout?() }
            newManagement.systemStatusProvider = managementStatusProvider
            newManagement.setUpdateStatus(updateStatusText, isBusy: updateBusy)
            management = newManagement
        }
        management?.refresh(settings: settings)
        management?.show()
    }

    func setUpdateStatus(_ text: String, isBusy: Bool) {
        updateStatusText = text
        updateBusy = isBusy
        management?.setUpdateStatus(text, isBusy: isBusy)
    }

    func setLanguage(_ language: AppLanguage) {
        language.save(to: .standard)
        management?.refreshLanguage()
        dropView.needsDisplay = true
        onLanguageChange?()
    }

    func refreshManagementSystemStatus() {
        management?.refreshSystemStatus()
    }

    private func refresh(animated: Bool) {
        previews.retainOnly(model.files)
        panel.level = effectivePanelLevel
        management?.refresh(settings: settings)
        if model.files.isEmpty {
            isCompact = false
            dropView.isCompact = false
            hide()
            return
        }
        updatePanelFrame(on: resolvedScreen(), animated: animated)
        panel.orderFrontRegardless()
        scheduleCompactIfNeeded()
    }

    private func noteInteraction() {
        expandFromCompactIfNeeded()
        scheduleCompactIfNeeded()
    }

    private func expandFromCompactIfNeeded(animated: Bool = true) {
        guard isCompact else { return }
        isCompact = false
        dropView.isCompact = false
        effectView.layer?.cornerRadius = 15
        if panel.isVisible {
            updatePanelFrame(on: resolvedScreen(), animated: animated)
        }
    }

    func setCompactForTesting(_ compact: Bool) {
        isCompact = compact && !model.files.isEmpty
        dropView.isCompact = isCompact
        effectView.layer?.cornerRadius = isCompact ? 14 : 15
        if panel.isVisible {
            updatePanelFrame(on: resolvedScreen(), animated: false)
        }
    }

    private func scheduleCompactIfNeeded() {
        compactTimer?.invalidate()
        guard settings.compactWhenIdle, !model.files.isEmpty, panel.isVisible else { return }
        let delay = TimeInterval(settings.compactIdleDelaySeconds)
        compactTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self,
                      self.settings.compactWhenIdle,
                      !self.model.files.isEmpty,
                      !self.isHovered,
                      !self.dropView.isMenuOpen,
                      !self.dropView.isPreviewActive,
                      !self.dropView.isDropHoverActive else { return }
                self.isCompact = true
                self.dropView.isCompact = true
                self.effectView.layer?.cornerRadius = 14
                self.updatePanelFrame(on: self.resolvedScreen(), animated: true)
            }
        }
    }

    private func updatePanelFrame(on screen: NSScreen?, animated: Bool) {
        guard let screen else { return }
        let visible = screen.visibleFrame
        dropView.expansionDirection = ShelfLayout.expansionDirection(
            for: settings.displayMode,
            placement: settings.placement,
            in: visible,
            pointer: lastPointer
        )
        let target = ShelfLayout.adaptivePanelFrame(
            in: visible,
            count: model.files.count,
            pointer: lastPointer,
            settings: settings,
            isCompact: isCompact,
            previousFrame: panel.isVisible ? panel.frame : nil
        )
        if panel.frame.origin != target.origin {
            dropView.endPreviewInteraction()
        }
        let shouldAnimate = animated
            && panel.isVisible
            && settings.animationsEnabled
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !dropView.isDropHoverActive

        if shouldAnimate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(target, display: true)
            }
        } else {
            panel.setFrame(target, display: true)
        }
        dropView.refreshContent()
    }
}
