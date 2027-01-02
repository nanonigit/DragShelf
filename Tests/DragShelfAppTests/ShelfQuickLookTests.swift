import AppKit
import QuickLookUI
import XCTest
import DragShelfCore
@testable import DragShelf

final class ShelfQuickLookTests: XCTestCase {
    @MainActor
    private func makeView(mode: ShelfDisplayMode = .icons) -> ShelfDropView {
        let suite = "DragShelf.QuickLookTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let model = ShelfModel(history: ShelfHistoryStore(defaults: defaults))
        let file = URL(fileURLWithPath: #filePath)
        model.add([file, file.deletingLastPathComponent()])
        let frame = mode == .list
            ? NSRect(x: 0, y: 0, width: 284, height: 220)
            : NSRect(x: 0, y: 0, width: 320, height: 180)
        let view = ShelfDropView(frame: frame)
        view.model = model
        view.displayMode = mode
        view.expansionDirection = mode == .list ? .up : .right
        return view
    }

    @MainActor
    func testHoverTargetsInBothModesExcludeControlsAndOutside() async {
        let listView = makeView(mode: .list)
        XCTAssertEqual(listView.previewURL(at: NSPoint(x: 60, y: 60)), listView.model?.files[0])
        XCTAssertNil(listView.previewURL(at: NSPoint(x: 20, y: 18))) // header
        XCTAssertNil(listView.previewURL(at: NSPoint(x: 2, y: 60))) // left edge outside row
        XCTAssertNil(listView.previewURL(at: NSPoint(x: 60, y: 230))) // outside bounds
        XCTAssertNil(listView.previewURL(at: NSPoint(x: 262, y: 64))) // remove button

        let iconView = makeView(mode: .icons)
        XCTAssertEqual(iconView.previewURL(at: NSPoint(x: 110, y: 75)), iconView.model?.files[0])
        XCTAssertNil(iconView.previewURL(at: NSPoint(x: 20, y: 18))) // header
        XCTAssertNil(iconView.previewURL(at: NSPoint(x: 30, y: 75))) // left drop strip
        XCTAssertNil(iconView.previewURL(at: NSPoint(x: 110, y: 190))) // outside bounds
    }

    @MainActor
    func testScrollAndMutationResolveCurrentFileInsteadOfStaleIndex() async {
        let view = makeView(mode: .list)
        // Shrink height so 2 items are scrollable, then scroll to item 1.
        view.frame = NSRect(x: 0, y: 0, width: 284, height: 148)
        view.scrollContent(by: -52)
        XCTAssertEqual(view.previewURL(at: NSPoint(x: 60, y: 60)), view.model?.files[1])
        view.model?.remove(at: 0)
        view.refreshContent()
        XCTAssertEqual(view.previewURL(at: NSPoint(x: 60, y: 60)), view.model?.files[0])
    }

    @MainActor
    func testMissingAndEmptyItemsCannotPreview() async {
        let view = makeView(mode: .list)
        view.model?.remove(at: 1)
        view.model?.remove(at: 0)
        XCTAssertNil(view.previewURL(at: NSPoint(x: 60, y: 60)))
        view.model?.add([URL(fileURLWithPath: "/nonexistent/DragShelf-test-\(UUID()).txt")])
        XCTAssertNil(view.previewURL(at: NSPoint(x: 60, y: 60)))
    }

    @MainActor
    func testSelectedFileTakesPriorityForSpaceQuickLook() async {
        let view = makeView(mode: .list)
        view.selectedIndices = [1]
        XCTAssertEqual(view.preferredPreviewURL(), view.model?.files[1])
        view.selectedIndices = [0]
        XCTAssertEqual(view.preferredPreviewURL(), view.model?.files[0])
        view.selectedIndices = []
        XCTAssertNil(view.preferredPreviewURL())
    }

    @MainActor
    func testOnlyPlainNonRepeatingSpaceTriggersPreview() async {
        func key(_ code: UInt16, flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                             timestamp: 0, windowNumber: 0, context: nil,
                             characters: " ", charactersIgnoringModifiers: " ",
                             isARepeat: repeatKey, keyCode: code)!
        }
        XCTAssertTrue(ShelfDropView.isPreviewKey(key(49)))
        XCTAssertTrue(ShelfDropView.isPreviewKey(key(49, flags: .capsLock)))
        for flags: NSEvent.ModifierFlags in [.command, .control, .option, .shift] {
            XCTAssertFalse(ShelfDropView.isPreviewKey(key(49, flags: flags)))
        }
        XCTAssertFalse(ShelfDropView.isPreviewKey(key(49, repeatKey: true)))
        XCTAssertFalse(ShelfDropView.isPreviewKey(key(53)))
    }

    @MainActor
    func testNativePreviewLifecycleAndRemoval() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.regular)
        NSApp.finishLaunching()
        NSApp.activate(ignoringOtherApps: true)
        let view = makeView()
        let window = ShelfPanel(contentRect: view.bounds,
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.delegate = view
        window.orderFrontRegardless()
        window.makeFirstResponder(view)
        window.makeKey()
        try? await Task.sleep(for: .milliseconds(200))
        defer { view.endPreviewInteraction(); window.close() }
        guard window.isKeyWindow else {
            throw XCTSkip("Unhosted XCTest cannot acquire AppKit key focus. Verify preview lifecycle in the installed app; see verification.md.")
        }

        let url = view.model!.files[0]
        view.togglePreview(for: url)
        let panel = QLPreviewPanel.shared()!
        XCTAssertTrue(panel.currentController as AnyObject === view)
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(view.numberOfPreviewItems(in: panel), 1)
        XCTAssertEqual(view.previewPanel(panel, previewItemAt: 0)?.previewItemURL, url)
        view.togglePreview(for: url)
        XCTAssertFalse(panel.isVisible)

        view.togglePreview(for: view.model!.files[1])
        XCTAssertTrue(panel.isVisible)
        view.model?.remove(at: 1)
        view.refreshContent()
        XCTAssertFalse(panel.isVisible)
        XCTAssertNil(panel.dataSource)
    }
}
