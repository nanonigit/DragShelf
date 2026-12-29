import XCTest
@testable import DragShelfCore

final class AdaptiveShelfTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 40, width: 1440, height: 860)

    func testExpansionDirectionsMatchAllCornerRules() {
        let center = CGPoint(x: 720, y: 450)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .list, placement: .leftBottom, in: screen, pointer: center), .up)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .list, placement: .rightBottom, in: screen, pointer: center), .up)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .list, placement: .leftTop, in: screen, pointer: center), .down)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .list, placement: .rightTop, in: screen, pointer: center), .down)

        XCTAssertEqual(ShelfLayout.expansionDirection(for: .icons, placement: .leftBottom, in: screen, pointer: center), .right)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .icons, placement: .leftTop, in: screen, pointer: center), .right)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .icons, placement: .rightBottom, in: screen, pointer: center), .left)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .icons, placement: .rightTop, in: screen, pointer: center), .left)

        // Near-drag picks side with more available space
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .list, placement: .nearDrag, in: screen, pointer: CGPoint(x: 200, y: 120)), .up)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .list, placement: .nearDrag, in: screen, pointer: CGPoint(x: 200, y: 800)), .down)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .icons, placement: .nearDrag, in: screen, pointer: CGPoint(x: 200, y: 400)), .right)
        XCTAssertEqual(ShelfLayout.expansionDirection(for: .icons, placement: .nearDrag, in: screen, pointer: CGPoint(x: 1300, y: 400)), .left)
    }

    func testVerticalBottomLeftKeepsBottomLeftAnchorFixedWhileExpandingUpward() {
        let settings = ShelfSettings(displayMode: .list, placement: .leftBottom, maxSizePercent: 60)
        let f1 = ShelfLayout.adaptivePanelFrame(in: screen, count: 1, pointer: .zero, settings: settings, isCompact: false)
        let f3 = ShelfLayout.adaptivePanelFrame(in: screen, count: 3, pointer: .zero, settings: settings, isCompact: false)
        let f20 = ShelfLayout.adaptivePanelFrame(in: screen, count: 20, pointer: .zero, settings: settings, isCompact: false)

        XCTAssertEqual(f1.minX, f3.minX)
        XCTAssertEqual(f1.minY, f3.minY)
        XCTAssertEqual(f1.minX, f20.minX)
        XCTAssertEqual(f1.minY, f20.minY)
        XCTAssertGreaterThan(f3.height, f1.height)
        XCTAssertGreaterThan(f20.height, f3.height)
        XCTAssertLessThanOrEqual(f20.height, screen.height * 0.60 + 0.5)
    }

    func testHorizontalBottomLeftExpandsRightAndBottomRightExpandsLeft() {
        let leftSettings = ShelfSettings(displayMode: .icons, placement: .leftBottom, maxSizePercent: 60)
        let l1 = ShelfLayout.adaptivePanelFrame(in: screen, count: 1, pointer: .zero, settings: leftSettings, isCompact: false)
        let l5 = ShelfLayout.adaptivePanelFrame(in: screen, count: 5, pointer: .zero, settings: leftSettings, isCompact: false)
        XCTAssertEqual(l1.minX, l5.minX)
        XCTAssertEqual(l1.minY, l5.minY)
        XCTAssertGreaterThan(l5.width, l1.width)

        let rightSettings = ShelfSettings(displayMode: .icons, placement: .rightBottom, maxSizePercent: 60)
        let r1 = ShelfLayout.adaptivePanelFrame(in: screen, count: 1, pointer: .zero, settings: rightSettings, isCompact: false)
        let r5 = ShelfLayout.adaptivePanelFrame(in: screen, count: 5, pointer: .zero, settings: rightSettings, isCompact: false)
        XCTAssertEqual(r1.maxX, r5.maxX, accuracy: 0.5)
        XCTAssertEqual(r1.minY, r5.minY, accuracy: 0.5)
        XCTAssertLessThan(r5.minX, r1.minX)
    }

    func testTopLeftVerticalExpandsDownwardKeepingTopEdgeFixed() {
        let settings = ShelfSettings(displayMode: .list, placement: .leftTop, maxSizePercent: 60)
        let f1 = ShelfLayout.adaptivePanelFrame(in: screen, count: 1, pointer: .zero, settings: settings, isCompact: false)
        let f4 = ShelfLayout.adaptivePanelFrame(in: screen, count: 4, pointer: .zero, settings: settings, isCompact: false)
        XCTAssertEqual(f1.minX, f4.minX, accuracy: 0.5)
        XCTAssertEqual(f1.maxY, f4.maxY, accuracy: 0.5)
        XCTAssertLessThan(f4.minY, f1.minY)
    }

    func testCompactModeUsesCompactPillSizeAndStaysInsideVisibleFrame() {
        let settings = ShelfSettings(displayMode: .list, placement: .leftBottom, compactWhenIdle: true)
        let compact = ShelfLayout.adaptivePanelFrame(in: screen, count: 5, pointer: .zero, settings: settings, isCompact: true)
        XCTAssertEqual(compact.size, CGSize(width: 118, height: 36))
        XCTAssertTrue(screen.contains(compact))
    }

    func testFreshInstallSettingsDefaultToLeftBottomVerticalAndRoundTrip() {
        let suite = "DragShelf.SettingsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let initial = ShelfSettings.load(from: defaults)
        XCTAssertEqual(initial.displayMode, .list)
        XCTAssertEqual(initial.placement, .leftBottom)
        XCTAssertEqual(initial.itemSize, .medium)
        XCTAssertEqual(initial.maxSizePercent, 60)

        var custom = initial
        custom.displayMode = .icons
        custom.placement = .rightBottom
        custom.itemSize = .large
        custom.maxSizePercent = 75
        custom.compactWhenIdle = true
        custom.compactIdleDelaySeconds = 15
        custom.showThumbnails = false
        custom.alwaysOnTop = false
        custom.save(to: defaults)

        XCTAssertEqual(ShelfSettings.load(from: defaults), custom)
    }

    @MainActor
    func testModelReorderMultiRemoveClearAndUndo() {
        let suite = "DragShelf.ModelUndoTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ShelfModel(history: ShelfHistoryStore(defaults: defaults))
        let a = URL(fileURLWithPath: "/tmp/a.txt")
        let b = URL(fileURLWithPath: "/tmp/b.txt")
        let c = URL(fileURLWithPath: "/tmp/c.txt")

        model.add([a, b, c])
        XCTAssertEqual(model.files, [a, b, c])

        model.move(from: 0, to: 2)
        XCTAssertEqual(model.files, [b, c, a])
        XCTAssertTrue(model.undo())
        XCTAssertEqual(model.files, [a, b, c])

        model.remove(indices: IndexSet([0, 2]))
        XCTAssertEqual(model.files, [b])
        XCTAssertTrue(model.undo())
        XCTAssertEqual(model.files, [a, b, c])

        model.removeAll()
        XCTAssertTrue(model.files.isEmpty)
        XCTAssertTrue(model.undo())
        XCTAssertEqual(model.files, [a, b, c])
    }
}
