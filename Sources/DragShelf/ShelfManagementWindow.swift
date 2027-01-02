import AppKit
import DragShelfCore
import QuickLookUI

@MainActor
final class ShelfManagementWindow: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    struct SystemStatus {
        let inputGranted: Bool
        let detectionText: String
        let loginText: String
        let loginEnabled: Bool
        let loginAvailable: Bool
        let menuBarVisible: Bool
        let dockVisible: Bool
    }

    private let model: ShelfModel
    private let previews: FilePreviewStore
    private var currentSettings: ShelfSettings
    let window: NSWindow
    private let table = ParkedFilesTableView()
    private let tabs = NSTabView(frame: NSRect(x: 0, y: 0, width: 600, height: 700))
    private let languagePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let identityButton = NSButton(frame: .zero)
    private let identitySubtitleLabel = NSTextField(labelWithString: L(.productSubtitle))
    private var localizedLabels: [(NSTextField, AppText)] = []
    private let countLabel = NSTextField(labelWithString: "")
    private let emptyLabel = NSTextField(labelWithString: L(.emptyFiles))

    // Layout & Appearance controls
    private let verticalLayoutRadio = NSButton(radioButtonWithTitle: L(.verticalLayout), target: nil, action: nil)
    private let horizontalLayoutRadio = NSButton(radioButtonWithTitle: L(.horizontalLayout), target: nil, action: nil)
    private let verticalPreview = ShelfLayoutPreviewView(mode: .list)
    private let horizontalPreview = ShelfLayoutPreviewView(mode: .icons)
    private var placementButtons: [ShelfPlacement: NSButton] = [:]
    private let itemSizeControl = NSSegmentedControl(labels: [L(.sizeSmall), L(.sizeMedium), L(.sizeLarge)],
                                                     trackingMode: .selectOne, target: nil, action: nil)
    private let maxSizeControl = NSSegmentedControl(
        labels: ShelfSettings.supportedMaxSizePercents.map { "\($0)%" },
        trackingMode: .selectOne, target: nil, action: nil
    )
    private let transparencySlider = NSSlider(value: 0, minValue: 0, maxValue: 60,
                                              target: nil, action: nil)
    private let showThumbnailsCheckbox = NSButton(checkboxWithTitle: L(.showThumbnails), target: nil, action: nil)
    private let showFilenamesCheckbox = NSButton(checkboxWithTitle: L(.showFilenames), target: nil, action: nil)
    private let autoExpandCheckbox = NSButton(checkboxWithTitle: L(.autoExpand), target: nil, action: nil)
    private let autoShrinkCheckbox = NSButton(checkboxWithTitle: L(.autoShrink), target: nil, action: nil)
    private let animationsCheckbox = NSButton(checkboxWithTitle: L(.enableAnimations), target: nil, action: nil)
    private let compactIdleCheckbox = NSButton(checkboxWithTitle: L(.compactWhenIdle), target: nil, action: nil)
    private let compactDelayControl = NSSegmentedControl(
        labels: ShelfSettings.supportedCompactDelays.map { "\($0)s" },
        trackingMode: .selectOne, target: nil, action: nil
    )
    private let alwaysOnTopCheckbox = NSButton(checkboxWithTitle: L(.alwaysOnTop), target: nil, action: nil)

    private let historyControl = NSSegmentedControl(labels: ShelfHistoryStore.supportedLimits.map { String($0) },
                                                    trackingMode: .selectOne, target: nil, action: nil)
    private let loginCheckbox = NSButton(checkboxWithTitle: L(.enable), target: nil, action: nil)
    private let menuBarCheckbox = NSButton(checkboxWithTitle: L(.show), target: nil, action: nil)
    private let dockCheckbox = NSButton(checkboxWithTitle: L(.show), target: nil, action: nil)
    private let versionLabel = NSTextField(labelWithString: "v\(GitHubUpdater.currentVersionString)")
    private let updateButton = NSButton(title: L(.checkForUpdates), target: nil, action: nil)
    private let updateStatusLabel = NSTextField(wrappingLabelWithString: "")
    private let presenceNote = NSTextField(wrappingLabelWithString: "")
    private let loginStatusLabel = NSTextField(labelWithString: "")
    private let permissionLabel = NSTextField(labelWithString: "")
    private let permissionButton = NSButton(title: L(.openInputSettings), target: nil, action: nil)
    private let permissionHelpButton = NSButton(title: L(.permissionHelpTitle), target: nil, action: nil)
    private let detectionLabel = NSTextField(labelWithString: "")

    var onSettingsChange: ((ShelfSettings) -> Void)?
    var onDisplayModeChange: ((ShelfDisplayMode) -> Void)?
    var onLanguageChange: ((AppLanguage) -> Void)?
    var onPlacementChange: ((ShelfPlacement) -> Void)?
    var onTransparencyChange: ((Double) -> Void)?
    var onHistoryLimitChange: ((Int) -> Void)?
    var onLoginToggle: (() -> Void)?
    var onMenuBarVisibilityChange: ((Bool) -> Void)?
    var onDockVisibilityChange: ((Bool) -> Void)?
    var onOpenInputSettings: (() -> Void)?
    var onCheckForUpdates: (() -> Void)?
    var onOpenAbout: (() -> Void)?
    var systemStatusProvider: (() -> SystemStatus)?

    convenience init(model: ShelfModel, previews: FilePreviewStore, displayMode: ShelfDisplayMode,
                     placement: ShelfPlacement, transparencyPercent: Double) {
        let settings = ShelfSettings(displayMode: displayMode, placement: placement, transparencyPercent: transparencyPercent)
        self.init(model: model, previews: previews, settings: settings)
    }

    init(model: ShelfModel, previews: FilePreviewStore, settings: ShelfSettings) {
        self.model = model
        self.previews = previews
        self.currentSettings = settings
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 760),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = L(.settings)
        window.minSize = NSSize(width: 600, height: 560)
        window.center()
        window.isReleasedWhenClosed = false

        let header = makeProductIdentityHeader()
        header.translatesAutoresizingMaskIntoConstraints = false
        tabs.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        window.contentView = content
        content.addSubview(header)
        content.addSubview(tabs)
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            header.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -16),
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            tabs.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            tabs.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            tabs.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            tabs.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
        ])

        let settingsTab = NSTabViewItem(identifier: "settings")
        settingsTab.label = L(.settings)
        settingsTab.view = makeSettingsView()
        tabs.addTabViewItem(settingsTab)

        let filesTab = NSTabViewItem(identifier: "files")
        filesTab.label = L(.parkedItems)
        filesTab.view = makeFilesView()
        tabs.addTabViewItem(filesTab)
        tabs.selectTabViewItem(settingsTab)

        refresh(settings: settings)
        refreshLanguage()
    }

    private func makeFilesView() -> NSView {
        let content = NSView()
        countLabel.font = .systemFont(ofSize: 13)
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(countLabel)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        column.title = L(.parkedFiles)
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 54
        table.selectionHighlightStyle = .regular
        table.allowsMultipleSelection = true
        table.delegate = self
        table.dataSource = self
        table.previewURLsProvider = { [weak self] in
            self?.model.files.filter { FileManager.default.fileExists(atPath: $0.path) } ?? []
        }
        table.selectedPreviewIndexProvider = { [weak self] urls in
            guard let self else { return nil }
            let row = self.table.selectedRow
            guard self.model.files.indices.contains(row) else { return nil }
            return urls.firstIndex(of: self.model.files[row])
        }
        table.onDeleteSelection = { [weak self] in
            guard let self else { return }
            let rows = self.table.selectedRowIndexes
            guard !rows.isEmpty else { return }
            self.model.remove(indices: rows)
        }

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 580, height: 650))
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(scroll)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            countLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            countLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            countLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            scroll.topAnchor.constraint(equalTo: countLabel.bottomAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
            emptyLabel.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
        return content
    }

    private func makeSettingsView() -> NSView {
        let content = SettingsDocumentView()
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])

        languagePopup.addItems(withTitles: AppLanguage.allCases.map(\.nativeName))
        languagePopup.setAccessibilityIdentifier("appLanguage")
        languagePopup.target = self
        languagePopup.action = #selector(changeLanguage(_:))

        verticalLayoutRadio.target = self
        verticalLayoutRadio.action = #selector(changeLayoutMode(_:))
        verticalLayoutRadio.tag = 0
        verticalLayoutRadio.setAccessibilityIdentifier("layout.vertical")
        horizontalLayoutRadio.target = self
        horizontalLayoutRadio.action = #selector(changeLayoutMode(_:))
        horizontalLayoutRadio.tag = 1
        horizontalLayoutRadio.setAccessibilityIdentifier("layout.horizontal")

        let layoutPicker = makeLayoutPicker()
        let placementControl = makePlacementControl()

        itemSizeControl.target = self
        itemSizeControl.action = #selector(changeItemSize(_:))
        itemSizeControl.setAccessibilityIdentifier("shelfItemSize")

        maxSizeControl.target = self
        maxSizeControl.action = #selector(changeMaxSize(_:))
        maxSizeControl.setAccessibilityIdentifier("shelfMaxSize")

        transparencySlider.target = self
        transparencySlider.action = #selector(changeTransparency(_:))
        transparencySlider.toolTip = L(.transparencyHelp)

        for checkbox in [showThumbnailsCheckbox, showFilenamesCheckbox, autoExpandCheckbox,
                         autoShrinkCheckbox, animationsCheckbox, compactIdleCheckbox, alwaysOnTopCheckbox] {
            checkbox.target = self
            checkbox.action = #selector(changeBehaviorOption(_:))
        }
        compactDelayControl.target = self
        compactDelayControl.action = #selector(changeCompactDelay(_:))

        historyControl.target = self
        historyControl.action = #selector(changeHistoryLimit(_:))
        loginCheckbox.target = self
        loginCheckbox.action = #selector(toggleLogin(_:))
        menuBarCheckbox.target = self
        menuBarCheckbox.action = #selector(changeMenuBarVisibility(_:))
        dockCheckbox.target = self
        dockCheckbox.action = #selector(changeDockVisibility(_:))
        updateButton.target = self
        updateButton.action = #selector(checkForUpdates(_:))
        updateButton.setAccessibilityIdentifier("checkForUpdates")
        versionLabel.textColor = .secondaryLabelColor
        permissionButton.target = self
        permissionButton.action = #selector(openInputSettings(_:))
        permissionHelpButton.target = self
        permissionHelpButton.action = #selector(showPermissionHelp(_:))

        let appearance = addSection(.shelfAppearance, to: stack)
        addRow(.shelfLayout, control: layoutPicker, to: appearance)
        addRow(.placement, control: placementControl, to: appearance)
        addRow(.itemSize, control: itemSizeControl, to: appearance)
        addRow(.maxShelfSize, control: maxSizeControl, to: appearance)
        addRow(.transparency, control: transparencySlider, to: appearance)

        let toggleGrid = makeBehaviorToggles()
        addRow(nil, control: toggleGrid, to: appearance)
        addRow(.compactIdleDelay, control: compactDelayControl, to: appearance)

        let general = addSection(.general, to: stack)
        addRow(.language, control: languagePopup, to: general)
        addRow(.menuBarIcon, control: menuBarCheckbox, to: general)
        addRow(.dockIcon, control: dockCheckbox, to: general)
        addRow(.launchAtLogin, control: loginCheckbox, to: general)
        addNote(loginStatusLabel, to: general)
        let updateControls = NSStackView(views: [updateButton, versionLabel])
        updateControls.orientation = .horizontal
        updateControls.alignment = .centerY
        updateControls.spacing = 10
        addRow(.update, control: updateControls, to: general)
        addNote(updateStatusLabel, to: general)
        addNote(presenceNote, to: general)

        let history = addSection(.history, to: stack)
        addRow(.maximumItems, control: historyControl, to: history)
        let note = NSTextField(wrappingLabelWithString: L(.historyHelp))
        localizedLabels.append((note, .historyHelp))
        addNote(note, to: history)

        let detection = addSection(.dragDetection, to: stack)
        addRow(.currentStatus, control: detectionLabel, to: detection)
        addRow(.inputMonitoring, control: permissionLabel, to: detection)
        let permissionActions = NSStackView(views: [permissionButton, permissionHelpButton])
        permissionActions.spacing = 8
        addRow(nil, control: permissionActions, to: detection)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 580, height: 650))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = content
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        return scroll
    }

    private func makeLayoutPicker() -> NSView {
        verticalPreview.translatesAutoresizingMaskIntoConstraints = false
        horizontalPreview.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            verticalPreview.widthAnchor.constraint(equalToConstant: 120),
            verticalPreview.heightAnchor.constraint(equalToConstant: 64),
            horizontalPreview.widthAnchor.constraint(equalToConstant: 120),
            horizontalPreview.heightAnchor.constraint(equalToConstant: 64),
        ])
        let verticalCol = NSStackView(views: [verticalPreview, verticalLayoutRadio])
        verticalCol.orientation = .vertical
        verticalCol.alignment = .leading
        verticalCol.spacing = 6

        let horizontalCol = NSStackView(views: [horizontalPreview, horizontalLayoutRadio])
        horizontalCol.orientation = .vertical
        horizontalCol.alignment = .leading
        horizontalCol.spacing = 6

        let row = NSStackView(views: [verticalCol, horizontalCol])
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 20
        return row
    }

    private func makeBehaviorToggles() -> NSView {
        let col1 = NSStackView(views: [showThumbnailsCheckbox, autoExpandCheckbox, animationsCheckbox, alwaysOnTopCheckbox])
        col1.orientation = .vertical
        col1.alignment = .leading
        col1.spacing = 6

        let col2 = NSStackView(views: [showFilenamesCheckbox, autoShrinkCheckbox, compactIdleCheckbox])
        col2.orientation = .vertical
        col2.alignment = .leading
        col2.spacing = 6

        let row = NSStackView(views: [col1, col2])
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = 20
        return row
    }

    private func addHeading(_ key: AppText, to stack: NSStackView) {
        let label = NSTextField(labelWithString: L(key))
        localizedLabels.append((label, key))
        label.font = .boldSystemFont(ofSize: 14)
        stack.addArrangedSubview(label)
    }

    private func addSection(_ key: AppText, to parent: NSStackView) -> NSStackView {
        let box = NSBox(frame: NSRect(x: 0, y: 0, width: 540, height: 100))
        box.boxType = .custom
        box.titlePosition = .noTitle
        box.cornerRadius = 8
        box.borderWidth = 1
        box.borderColor = .separatorColor
        box.fillColor = .controlBackgroundColor
        box.setAccessibilityLabel(L(key))
        let section = NSStackView()
        section.orientation = .vertical
        section.alignment = .leading
        section.spacing = 8
        section.translatesAutoresizingMaskIntoConstraints = false
        box.contentView!.addSubview(section)
        parent.addArrangedSubview(box)
        NSLayoutConstraint.activate([
            box.widthAnchor.constraint(equalTo: parent.widthAnchor),
            section.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 12),
            section.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -12),
            section.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
            section.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
        ])
        addHeading(key, to: section)
        box.setAccessibilityElement(false)
        return section
    }

    private func addNote(_ label: NSTextField, to stack: NSStackView) {
        label.textColor = .secondaryLabelColor
        label.font = .systemFont(ofSize: 11)
        stack.addArrangedSubview(label)
        label.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    private func addRow(_ key: AppText?, control: NSView, to stack: NSStackView) {
        let label = NSTextField(labelWithString: key.map { L($0) } ?? "")
        if let key { localizedLabels.append((label, key)) }
        label.alignment = .right
        label.widthAnchor.constraint(equalToConstant: 142).isActive = true
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 14
        row.distribution = .fill
        stack.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }

    func show() {
        refreshFiles()
        refreshSystemStatus()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Change text in place: retain the active tab, controls, and parked-file model.
    func refreshLanguage() {
        window.title = L(.settings)
        identitySubtitleLabel.stringValue = L(.productSubtitle)
        identityButton.setAccessibilityLabel("\(L(.aboutApp)) v\(GitHubUpdater.currentVersionString)")
        tabs.tabViewItems[0].label = L(.settings)
        tabs.tabViewItems[1].label = L(.parkedItems)
        languagePopup.selectItem(at: AppLanguage.allCases.firstIndex(of: AppLanguage.restored(from: .standard)) ?? 0)
        languagePopup.setAccessibilityLabel("Language / 言語")
        for (label, key) in localizedLabels { label.stringValue = L(key) }
        verticalLayoutRadio.title = L(.verticalLayout)
        horizontalLayoutRadio.title = L(.horizontalLayout)
        itemSizeControl.setLabel(L(.sizeSmall), forSegment: 0)
        itemSizeControl.setLabel(L(.sizeMedium), forSegment: 1)
        itemSizeControl.setLabel(L(.sizeLarge), forSegment: 2)
        showThumbnailsCheckbox.title = L(.showThumbnails)
        showFilenamesCheckbox.title = L(.showFilenames)
        autoExpandCheckbox.title = L(.autoExpand)
        autoShrinkCheckbox.title = L(.autoShrink)
        animationsCheckbox.title = L(.enableAnimations)
        compactIdleCheckbox.title = L(.compactWhenIdle)
        alwaysOnTopCheckbox.title = L(.alwaysOnTop)
        for placement in ShelfPlacement.allCases {
            placementButtons[placement]?.title = L(Self.placementTextKey(for: placement))
        }
        historyControl.setAccessibilityLabel(L(.maximumItems))
        loginCheckbox.title = L(.enable)
        menuBarCheckbox.title = L(.show)
        dockCheckbox.title = L(.show)
        updateButton.title = L(.checkForUpdates)
        emptyLabel.stringValue = L(.emptyFiles)
        permissionButton.title = L(.openInputSettings)
        permissionHelpButton.title = L(.permissionHelpTitle)
        transparencySlider.toolTip = L(.transparencyHelp)
        table.tableColumns.first?.title = L(.parkedFiles)
        refreshFiles()
        refreshSystemStatus()
    }

    private func makeProductIdentityHeader() -> NSView {
        let iconView = NSImageView()
        iconView.image = Self.productIconImage()
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 26),
            iconView.heightAnchor.constraint(equalToConstant: 26),
        ])

        let nameLabel = NSTextField(labelWithString: "DragShelf")
        nameLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        nameLabel.textColor = .labelColor

        identitySubtitleLabel.font = .systemFont(ofSize: 11)
        identitySubtitleLabel.textColor = .secondaryLabelColor

        let textStack = NSStackView(views: [nameLabel, identitySubtitleLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1

        let row = NSStackView(views: [iconView, textStack])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false

        identityButton.title = ""
        identityButton.isBordered = false
        identityButton.bezelStyle = .regularSquare
        identityButton.target = self
        identityButton.action = #selector(openAbout(_:))
        identityButton.toolTip = "DragShelf v\(GitHubUpdater.currentVersionString)"
        identityButton.setAccessibilityIdentifier("productIdentityHeader")
        identityButton.setAccessibilityLabel("\(L(.aboutApp)) v\(GitHubUpdater.currentVersionString)")
        identityButton.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(row)
        container.addSubview(identityButton)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            row.topAnchor.constraint(equalTo: container.topAnchor),
            row.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            identityButton.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            identityButton.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            identityButton.topAnchor.constraint(equalTo: container.topAnchor),
            identityButton.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    static func productIconImage() -> NSImage? {
        if let url = Bundle.main.url(forResource: "DragShelf", withExtension: "icns"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApp.applicationIconImage ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    }

    private func makePlacementControl() -> NSView {
        placementButtons.removeAll()
        for (index, placement) in ShelfPlacement.allCases.enumerated() {
            let button = NSButton(radioButtonWithTitle: L(Self.placementTextKey(for: placement)),
                                  target: self, action: #selector(changePlacement(_:)))
            button.tag = index
            button.setAccessibilityIdentifier("placement.\(placement.rawValue)")
            placementButtons[placement] = button
        }
        let topRow = NSStackView(views: [placementButtons[.leftTop]!, placementButtons[.rightTop]!])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 16
        let bottomRow = NSStackView(views: [placementButtons[.leftBottom]!, placementButtons[.rightBottom]!])
        bottomRow.orientation = .horizontal
        bottomRow.alignment = .centerY
        bottomRow.spacing = 16
        let group = NSStackView(views: [topRow, bottomRow, placementButtons[.nearDrag]!])
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = 6
        return group
    }

    private static func placementTextKey(for placement: ShelfPlacement) -> AppText {
        switch placement {
        case .leftBottom: .leftBottom
        case .leftTop: .leftTop
        case .rightBottom: .rightBottom
        case .rightTop: .rightTop
        case .nearDrag: .nearDrag
        }
    }

    func setUpdateStatus(_ text: String, isBusy: Bool) {
        updateStatusLabel.stringValue = text
        updateButton.isEnabled = !isBusy
    }

    func refresh(displayMode: ShelfDisplayMode, placement: ShelfPlacement,
                 transparencyPercent: Double) {
        var next = currentSettings
        next.displayMode = displayMode
        next.placement = placement
        next.transparencyPercent = transparencyPercent
        refresh(settings: next)
    }

    func refresh(settings: ShelfSettings) {
        currentSettings = settings
        verticalLayoutRadio.state = settings.displayMode == .list ? .on : .off
        horizontalLayoutRadio.state = settings.displayMode == .icons ? .on : .off
        verticalPreview.isSelected = settings.displayMode == .list
        horizontalPreview.isSelected = settings.displayMode == .icons

        for (candidate, button) in placementButtons {
            button.state = candidate == settings.placement ? .on : .off
        }
        itemSizeControl.selectedSegment = ShelfItemSize.allCases.firstIndex(of: settings.itemSize) ?? 1
        maxSizeControl.selectedSegment = ShelfSettings.supportedMaxSizePercents.firstIndex(of: settings.maxSizePercent) ?? 2
        transparencySlider.doubleValue = settings.transparencyPercent
        showThumbnailsCheckbox.state = settings.showThumbnails ? .on : .off
        showFilenamesCheckbox.state = settings.showFilenames ? .on : .off
        autoExpandCheckbox.state = settings.autoExpand ? .on : .off
        autoShrinkCheckbox.state = settings.autoShrink ? .on : .off
        animationsCheckbox.state = settings.animationsEnabled ? .on : .off
        compactIdleCheckbox.state = settings.compactWhenIdle ? .on : .off
        compactDelayControl.selectedSegment = ShelfSettings.supportedCompactDelays.firstIndex(of: settings.compactIdleDelaySeconds) ?? 1
        compactDelayControl.isEnabled = settings.compactWhenIdle
        alwaysOnTopCheckbox.state = settings.alwaysOnTop ? .on : .off
        historyControl.selectedSegment = ShelfHistoryStore.supportedLimits.firstIndex(of: model.maximumItems) ?? 2
        refreshFiles()
    }

    func refreshFiles() {
        countLabel.stringValue = model.files.isEmpty
            ? L(.emptyCount)
            : L(.managementCount, model.files.count, model.maximumItems)
        emptyLabel.isHidden = !model.files.isEmpty
        table.reloadData()
        table.refreshPreviewPanelIfVisible()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        table.syncPreviewSelectionIfVisible()
    }

    func refreshSystemStatus() {
        guard let status = systemStatusProvider?() else { return }
        loginCheckbox.state = status.loginEnabled ? .on : .off
        menuBarCheckbox.state = status.menuBarVisible ? .on : .off
        dockCheckbox.state = status.dockVisible ? .on : .off
        menuBarCheckbox.isEnabled = true
        dockCheckbox.isEnabled = true
        presenceNote.stringValue = L(.presenceHelp)
        loginCheckbox.isEnabled = status.loginAvailable
        loginStatusLabel.stringValue = status.loginText
        permissionLabel.stringValue = status.inputGranted ? L(.permissionGranted) : L(.permissionDenied)
        permissionButton.isEnabled = !status.inputGranted
        detectionLabel.stringValue = status.detectionText
    }

    func numberOfRows(in tableView: NSTableView) -> Int { model.files.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?,
                   row: Int) -> NSView? {
        guard model.files.indices.contains(row) else { return nil }
        let url = model.files[row]
        let cell = NSTableCellView(frame: NSRect(x: 0, y: 0, width: table.bounds.width, height: 54))
        let image = NSImageView(frame: NSRect(x: 8, y: 8, width: 38, height: 38))
        image.image = previews.image(for: url)
        image.imageScaling = .scaleProportionallyUpOrDown
        cell.addSubview(image)

        let name = NSTextField(labelWithString: url.lastPathComponent)
        name.frame = NSRect(x: 56, y: 25, width: max(100, table.bounds.width - 108), height: 22)
        name.lineBreakMode = .byTruncatingMiddle
        name.autoresizingMask = [.width]
        name.toolTip = url.path
        cell.addSubview(name)
        if !FileManager.default.fileExists(atPath: url.path) {
            name.textColor = .secondaryLabelColor
            let missing = NSTextField(labelWithString: L(.missingFile))
            missing.textColor = .systemOrange
            missing.font = .systemFont(ofSize: 11)
            missing.frame = NSRect(x: 56, y: 8, width: 230, height: 16)
            cell.addSubview(missing)
        }

        let remove = NSButton(image: NSImage(systemSymbolName: "xmark.circle",
                                             accessibilityDescription: L(.remove))!,
                              target: self, action: #selector(removeFile(_:)))
        remove.frame = NSRect(x: max(115, table.bounds.width - 42), y: 12, width: 28, height: 28)
        remove.autoresizingMask = [.minXMargin]
        remove.isBordered = false
        remove.tag = row
        remove.toolTip = L(.removeHelp)
        cell.addSubview(remove)
        return cell
    }

    private func emitSettingsChange() {
        onSettingsChange?(currentSettings)
    }

    @objc private func removeFile(_ sender: NSButton) { model.remove(at: sender.tag) }
    @objc private func changeLanguage(_ sender: NSPopUpButton) {
        guard AppLanguage.allCases.indices.contains(sender.indexOfSelectedItem) else { return }
        let language = AppLanguage.allCases[sender.indexOfSelectedItem]
        DispatchQueue.main.async { [weak self] in self?.onLanguageChange?(language) }
    }
    @objc private func changeLayoutMode(_ sender: NSButton) {
        let mode: ShelfDisplayMode = sender.tag == 0 ? .list : .icons
        currentSettings.displayMode = mode
        verticalLayoutRadio.state = mode == .list ? .on : .off
        horizontalLayoutRadio.state = mode == .icons ? .on : .off
        verticalPreview.isSelected = mode == .list
        horizontalPreview.isSelected = mode == .icons
        onDisplayModeChange?(mode)
        emitSettingsChange()
    }
    @objc private func changePlacement(_ sender: NSButton) {
        let values = ShelfPlacement.allCases
        guard values.indices.contains(sender.tag) else { return }
        let selected = values[sender.tag]
        currentSettings.placement = selected
        for (candidate, button) in placementButtons {
            button.state = candidate == selected ? .on : .off
        }
        onPlacementChange?(selected)
    }
    @objc private func changeItemSize(_ sender: NSSegmentedControl) {
        let sizes = ShelfItemSize.allCases
        guard sizes.indices.contains(sender.selectedSegment) else { return }
        currentSettings.itemSize = sizes[sender.selectedSegment]
        emitSettingsChange()
    }
    @objc private func changeMaxSize(_ sender: NSSegmentedControl) {
        let percents = ShelfSettings.supportedMaxSizePercents
        guard percents.indices.contains(sender.selectedSegment) else { return }
        currentSettings.maxSizePercent = percents[sender.selectedSegment]
        emitSettingsChange()
    }
    @objc private func changeTransparency(_ sender: NSSlider) {
        currentSettings.transparencyPercent = sender.doubleValue
        onTransparencyChange?(sender.doubleValue)
    }
    @objc private func changeBehaviorOption(_ sender: NSButton) {
        currentSettings.showThumbnails = showThumbnailsCheckbox.state == .on
        currentSettings.showFilenames = showFilenamesCheckbox.state == .on
        currentSettings.autoExpand = autoExpandCheckbox.state == .on
        currentSettings.autoShrink = autoShrinkCheckbox.state == .on
        currentSettings.animationsEnabled = animationsCheckbox.state == .on
        currentSettings.compactWhenIdle = compactIdleCheckbox.state == .on
        currentSettings.alwaysOnTop = alwaysOnTopCheckbox.state == .on
        compactDelayControl.isEnabled = currentSettings.compactWhenIdle
        emitSettingsChange()
    }
    @objc private func changeCompactDelay(_ sender: NSSegmentedControl) {
        let delays = ShelfSettings.supportedCompactDelays
        guard delays.indices.contains(sender.selectedSegment) else { return }
        currentSettings.compactIdleDelaySeconds = delays[sender.selectedSegment]
        emitSettingsChange()
    }
    @objc private func changeHistoryLimit(_ sender: NSSegmentedControl) {
        let limits = ShelfHistoryStore.supportedLimits
        guard limits.indices.contains(sender.selectedSegment) else { return }
        onHistoryLimitChange?(limits[sender.selectedSegment])
    }
    @objc private func toggleLogin(_ sender: NSButton) { onLoginToggle?() }
    @objc private func changeMenuBarVisibility(_ sender: NSButton) {
        onMenuBarVisibilityChange?(sender.state == .on)
    }
    @objc private func changeDockVisibility(_ sender: NSButton) {
        onDockVisibilityChange?(sender.state == .on)
    }
    @objc private func openInputSettings(_ sender: NSButton) { onOpenInputSettings?() }
    @objc private func checkForUpdates(_ sender: NSButton) { onCheckForUpdates?() }
    @objc private func openAbout(_ sender: NSButton) {
        if let onOpenAbout {
            onOpenAbout()
        } else {
            NSApp.orderFrontStandardAboutPanel(options: [
                .applicationName: "DragShelf",
                .applicationIcon: Self.productIconImage() as Any,
            ])
        }
    }
    @objc private func showPermissionHelp(_ sender: NSButton) {
        let alert = NSAlert()
        alert.messageText = L(.inputMonitoring)
        alert.informativeText = L(.inputSettingsHelp) + "\n\n" + L(.permissionHelp)
        alert.beginSheetModal(for: window)
    }
}

private final class SettingsDocumentView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
private final class ParkedFilesTableView: NSTableView,
                                          @preconcurrency QLPreviewPanelDataSource,
                                          @preconcurrency QLPreviewPanelDelegate {
    var previewURLsProvider: (() -> [URL])?
    var selectedPreviewIndexProvider: (([URL]) -> Int?)?
    var onDeleteSelection: (() -> Void)?

    private var previewURLs: [URL] = []
    private weak var controlledPanel: QLPreviewPanel?

    override func keyDown(with event: NSEvent) {
        if ShelfDropView.isPreviewKey(event), NSEvent.pressedMouseButtons == 0 {
            toggleQuickLook()
            return
        }
        if event.keyCode == 51 || event.keyCode == 117 {
            onDeleteSelection?()
            return
        }
        if event.keyCode == 53, controlledPanel?.isVisible == true {
            closeQuickLook()
            return
        }
        super.keyDown(with: event)
    }

    func toggleQuickLook() {
        if controlledPanel?.isVisible == true {
            closeQuickLook()
            return
        }
        let urls = previewURLsProvider?() ?? []
        guard !urls.isEmpty, let startIndex = selectedPreviewIndexProvider?(urls) else { return }
        previewURLs = urls
        window?.makeFirstResponder(self)
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.updateController()
        panel.makeKeyAndOrderFront(nil)
        if controlledPanel !== panel {
            panel.updateController()
        }
        guard controlledPanel === panel else {
            panel.orderOut(nil)
            previewURLs = []
            return
        }
        panel.reloadData()
        panel.currentPreviewItemIndex = startIndex
    }

    func closeQuickLook() {
        guard let panel = controlledPanel else { previewURLs = []; return }
        panel.orderOut(nil)
        previewURLs = []
        panel.updateController()
    }

    func refreshPreviewPanelIfVisible() {
        guard let panel = controlledPanel, panel.isVisible else { return }
        let urls = previewURLsProvider?() ?? []
        if urls.isEmpty {
            closeQuickLook()
            return
        }
        previewURLs = urls
        panel.reloadData()
        syncPreviewSelectionIfVisible()
    }

    func syncPreviewSelectionIfVisible() {
        guard let panel = controlledPanel, panel.isVisible,
              let idx = selectedPreviewIndexProvider?(previewURLs),
              previewURLs.indices.contains(idx) else { return }
        panel.currentPreviewItemIndex = idx
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        !previewURLs.isEmpty
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        controlledPanel = panel
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
        controlledPanel = nil
        previewURLs = []
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURLs.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        previewURLs.indices.contains(index) ? (previewURLs[index] as NSURL) : nil
    }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        if event.keyCode == 49, event.isARepeat { return true }
        if ShelfDropView.isPreviewKey(event) || event.keyCode == 53 {
            closeQuickLook()
            return true
        }
        if event.keyCode == 125 || event.keyCode == 126 {
            super.keyDown(with: event)
            syncPreviewSelectionIfVisible()
            return true
        }
        return false
    }
}

private final class ShelfLayoutPreviewView: NSView {
    let mode: ShelfDisplayMode
    var isSelected = false { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    init(mode: ShelfDisplayMode) {
        self.mode = mode
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        let accent = NSColor(calibratedRed: 0.96, green: 0.77, blue: 0.24, alpha: 1.0)
        let card = bounds.insetBy(dx: 1, dy: 1)
        let bg = NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.22, alpha: 0.95)
        bg.setFill()
        let path = NSBezierPath(roundedRect: card, xRadius: 8, yRadius: 8)
        path.fill()

        (isSelected ? accent : NSColor.white.withAlphaComponent(0.22)).setStroke()
        path.lineWidth = isSelected ? 1.6 : 1
        path.stroke()

        // Mini header dot + bar
        accent.setFill()
        NSBezierPath(roundedRect: NSRect(x: 7, y: 6, width: 6, height: 6), xRadius: 2, yRadius: 2).fill()
        NSColor.white.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: NSRect(x: 16, y: 7, width: 28, height: 4), xRadius: 2, yRadius: 2).fill()

        switch mode {
        case .list:
            // Stacked rows growing upward + golden bottom drop box + upward arrow
            for i in 0..<2 {
                let y = CGFloat(17 + i * 13)
                NSColor.white.withAlphaComponent(0.20).setFill()
                NSBezierPath(roundedRect: NSRect(x: 8, y: y, width: 10, height: 9), xRadius: 2, yRadius: 2).fill()
                NSColor.white.withAlphaComponent(0.42).setFill()
                NSBezierPath(roundedRect: NSRect(x: 22, y: y + 2, width: 52, height: 4), xRadius: 2, yRadius: 2).fill()
            }
            let dropRect = NSRect(x: 8, y: 45, width: 70, height: 12)
            accent.withAlphaComponent(0.22).setFill()
            let dropPath = NSBezierPath(roundedRect: dropRect, xRadius: 4, yRadius: 4)
            dropPath.fill()
            accent.setStroke()
            dropPath.setLineDash([3, 2], count: 2, phase: 0)
            dropPath.lineWidth = 1
            dropPath.stroke()
            drawArrow(from: NSPoint(x: 98, y: 50), to: NSPoint(x: 98, y: 20), color: accent)

        case .icons:
            // Left golden drop box + horizontal tiles + rightward arrow
            let dropRect = NSRect(x: 8, y: 18, width: 20, height: 30)
            accent.withAlphaComponent(0.22).setFill()
            let dropPath = NSBezierPath(roundedRect: dropRect, xRadius: 4, yRadius: 4)
            dropPath.fill()
            accent.setStroke()
            dropPath.setLineDash([3, 2], count: 2, phase: 0)
            dropPath.lineWidth = 1
            dropPath.stroke()

            for i in 0..<3 {
                let x = CGFloat(33 + i * 24)
                NSColor.white.withAlphaComponent(0.24).setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 18, width: 18, height: 18), xRadius: 3, yRadius: 3).fill()
                NSColor.white.withAlphaComponent(0.42).setFill()
                NSBezierPath(roundedRect: NSRect(x: x + 2, y: 40, width: 14, height: 3), xRadius: 1.5, yRadius: 1.5).fill()
            }
            drawArrow(from: NSPoint(x: 34, y: 54), to: NSPoint(x: 106, y: 54), color: accent)
        }
    }

    private func drawArrow(from start: NSPoint, to end: NSPoint, color: NSColor) {
        let line = NSBezierPath()
        line.move(to: start)
        line.line(to: end)
        let angle = atan2(end.y - start.y, end.x - start.x)
        let head: CGFloat = 5
        line.move(to: end)
        line.line(to: NSPoint(x: end.x - head * cos(angle - .pi / 6), y: end.y - head * sin(angle - .pi / 6)))
        line.move(to: end)
        line.line(to: NSPoint(x: end.x - head * cos(angle + .pi / 6), y: end.y - head * sin(angle + .pi / 6)))
        color.setStroke()
        line.lineWidth = 1.4
        line.stroke()
    }
}
