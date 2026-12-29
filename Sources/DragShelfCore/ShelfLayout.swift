import CoreGraphics

public enum ShelfDisplayMode: String, CaseIterable, Sendable {
    case list
    case icons
}

public enum ShelfPlacement: String, CaseIterable, Sendable {
    case leftBottom
    case leftTop
    case rightBottom
    case rightTop
    case nearDrag
}

public enum ShelfExpansionDirection: Equatable, Sendable {
    case up
    case down
    case right
    case left
}

public struct ShelfMetrics: Equatable, Sendable {
    public let headerHeight: CGFloat
    public let footerHeight: CGFloat
    public let verticalWidth: CGFloat
    public let verticalRowHeight: CGFloat
    public let verticalDropHeight: CGFloat
    public let verticalEmptyDropHeight: CGFloat
    public let horizontalTileWidth: CGFloat
    public let horizontalDropWidth: CGFloat
    public let horizontalContentHeight: CGFloat
    public let horizontalEmptySize: CGSize
    public let thumbnailSize: CGFloat
    public let compactSize: CGSize

    public init(itemSize: ShelfItemSize, showThumbnails: Bool, showFilenames: Bool) {
        self.headerHeight = 36
        self.footerHeight = 34
        self.compactSize = CGSize(width: 118, height: 36)
        self.verticalDropHeight = 56
        self.verticalEmptyDropHeight = 148
        self.horizontalDropWidth = 76
        self.horizontalEmptySize = CGSize(width: 276, height: 196)

        switch itemSize {
        case .small:
            self.verticalWidth = 256
            self.verticalRowHeight = 44
            self.horizontalTileWidth = 84
            self.thumbnailSize = showThumbnails ? 48 : 0
        case .medium:
            self.verticalWidth = 284
            self.verticalRowHeight = 52
            self.horizontalTileWidth = 96
            self.thumbnailSize = showThumbnails ? 56 : 0
        case .large:
            self.verticalWidth = 316
            self.verticalRowHeight = 58
            self.horizontalTileWidth = 110
            self.thumbnailSize = showThumbnails ? 64 : 0
        }

        let thumbH = showThumbnails ? self.thumbnailSize : 20
        let nameH: CGFloat = showFilenames ? 28 : 4
        self.horizontalContentHeight = thumbH + nameH + 22
    }
}

public struct ShelfLayout {
    public static let width: CGFloat = 160
    public static let headerHeight: CGFloat = 42
    public static let maximumHeight: CGFloat = 430
    public static let edgeInset: CGFloat = 12

    public let mode: ShelfDisplayMode
    public let count: Int

    public init(mode: ShelfDisplayMode, count: Int) {
        self.mode = mode
        self.count = max(0, count)
    }

    public var contentHeight: CGFloat {
        switch mode {
        case .list: CGFloat(count) * 48
        case .icons: CGFloat(count) * 148
        }
    }

    public var panelHeight: CGFloat {
        min(Self.maximumHeight, max(112, Self.headerHeight + contentHeight + 8))
    }

    public func maximumScrollOffset(panelHeight: CGFloat) -> CGFloat {
        max(0, contentHeight - (panelHeight - Self.headerHeight - 8))
    }

    public func itemFrame(at index: Int, scrollOffset: CGFloat = 0) -> CGRect? {
        guard (0..<count).contains(index) else { return nil }
        switch mode {
        case .list:
            return CGRect(x: 6, y: Self.headerHeight + CGFloat(index) * 48 - scrollOffset,
                          width: Self.width - 12, height: 48)
        case .icons:
            return CGRect(x: 6,
                          y: Self.headerHeight + CGFloat(index) * 148 - scrollOffset,
                          width: 148, height: 148)
        }
    }

    public func index(at point: CGPoint, scrollOffset: CGFloat = 0) -> Int? {
        guard point.y >= Self.headerHeight else { return nil }
        let contentY = point.y - Self.headerHeight + scrollOffset
        guard contentY >= 0 else { return nil }
        let index: Int
        switch mode {
        case .list:
            index = Int(contentY / 48)
        case .icons:
            guard point.x >= 6 && point.x < Self.width - 6 else { return nil }
            index = Int(contentY / 148)
        }
        return (0..<count).contains(index) ? index : nil
    }

    public static func expansionDirection(
        for mode: ShelfDisplayMode,
        placement: ShelfPlacement,
        in visibleFrame: CGRect,
        pointer: CGPoint
    ) -> ShelfExpansionDirection {
        switch mode {
        case .list:
            switch placement {
            case .leftBottom, .rightBottom: return .up
            case .leftTop, .rightTop: return .down
            case .nearDrag:
                let spaceAbove = visibleFrame.maxY - pointer.y
                let spaceBelow = pointer.y - visibleFrame.minY
                return spaceAbove >= spaceBelow ? .up : .down
            }
        case .icons:
            switch placement {
            case .leftBottom, .leftTop: return .right
            case .rightBottom, .rightTop: return .left
            case .nearDrag:
                let spaceRight = visibleFrame.maxX - pointer.x
                let spaceLeft = pointer.x - visibleFrame.minX
                return spaceRight >= spaceLeft ? .right : .left
            }
        }
    }

    public static func adaptivePanelSize(
        in visibleFrame: CGRect,
        count: Int,
        settings: ShelfSettings,
        isCompact: Bool
    ) -> CGSize {
        let metrics = ShelfMetrics(
            itemSize: settings.itemSize,
            showThumbnails: settings.showThumbnails,
            showFilenames: settings.showFilenames
        )
        if isCompact && count > 0 {
            return metrics.compactSize
        }

        let ratio = CGFloat(settings.maxSizePercent) / 100.0
        let maxHeight = max(200, min(visibleFrame.height - edgeInset * 2, visibleFrame.height * ratio))
        let maxWidth = max(260, min(visibleFrame.width - edgeInset * 2, visibleFrame.width * ratio))

        switch settings.displayMode {
        case .list:
            let width = min(metrics.verticalWidth, visibleFrame.width - edgeInset * 2)
            if count == 0 {
                return CGSize(width: width, height: metrics.headerHeight + metrics.verticalEmptyDropHeight)
            }
            let effectiveCount = settings.autoExpand ? count : min(count, 3)
            let itemsHeight = CGFloat(effectiveCount) * metrics.verticalRowHeight
            let desired = metrics.headerHeight + itemsHeight + metrics.verticalDropHeight + 8
            return CGSize(width: width, height: min(maxHeight, max(metrics.headerHeight + metrics.verticalDropHeight + metrics.verticalRowHeight + 8, desired)))

        case .icons:
            if count == 0 {
                return CGSize(
                    width: min(metrics.horizontalEmptySize.width, maxWidth),
                    height: min(metrics.horizontalEmptySize.height, visibleFrame.height - edgeInset * 2)
                )
            }
            let height = min(
                metrics.headerHeight + metrics.horizontalContentHeight + metrics.footerHeight,
                visibleFrame.height - edgeInset * 2
            )
            let effectiveCount = settings.autoExpand ? count : min(count, 3)
            let itemsWidth = CGFloat(effectiveCount) * metrics.horizontalTileWidth + 16
            let desiredWidth = metrics.horizontalDropWidth + itemsWidth + 12
            return CGSize(width: min(maxWidth, max(240, desiredWidth)), height: height)
        }
    }

    public static func adaptivePanelFrame(
        in visibleFrame: CGRect,
        count: Int,
        pointer: CGPoint,
        settings: ShelfSettings,
        isCompact: Bool,
        previousFrame: CGRect? = nil
    ) -> CGRect {
        var size = adaptivePanelSize(in: visibleFrame, count: count, settings: settings, isCompact: isCompact)
        if !settings.autoShrink, !isCompact, count > 0, let previous = previousFrame {
            switch settings.displayMode {
            case .list:
                let maxH = max(200, min(visibleFrame.height - edgeInset * 2, visibleFrame.height * CGFloat(settings.maxSizePercent) / 100.0))
                size.height = min(maxH, max(size.height, previous.height))
            case .icons:
                let maxW = max(260, min(visibleFrame.width - edgeInset * 2, visibleFrame.width * CGFloat(settings.maxSizePercent) / 100.0))
                size.width = min(maxW, max(size.width, previous.width))
            }
        }
        let origin = Self.origin(in: visibleFrame, panelSize: size, pointer: pointer, placement: settings.placement)
        return CGRect(origin: origin, size: size)
    }

    public static func origin(
        in visibleFrame: CGRect,
        panelSize: CGSize,
        pointer: CGPoint,
        placement: ShelfPlacement
    ) -> CGPoint {
        let inset = Self.edgeInset
        let x: CGFloat
        let y: CGFloat
        switch placement {
        case .leftBottom:
            x = visibleFrame.minX + inset
            y = visibleFrame.minY + inset
        case .leftTop:
            x = visibleFrame.minX + inset
            y = visibleFrame.maxY - panelSize.height - inset
        case .rightBottom:
            x = visibleFrame.maxX - panelSize.width - inset
            y = visibleFrame.minY + inset
        case .rightTop:
            x = visibleFrame.maxX - panelSize.width - inset
            y = visibleFrame.maxY - panelSize.height - inset
        case .nearDrag:
            let preferredX = pointer.x + 24
            x = preferredX + panelSize.width + inset <= visibleFrame.maxX
                ? preferredX : pointer.x - panelSize.width - 24
            let preferredY = pointer.y - panelSize.height / 2
            y = preferredY
        }
        return CGPoint(
            x: min(max(x, visibleFrame.minX + inset), max(visibleFrame.minX + inset, visibleFrame.maxX - panelSize.width - inset)),
            y: min(max(y, visibleFrame.minY + inset), max(visibleFrame.minY + inset, visibleFrame.maxY - panelSize.height - inset))
        )
    }
}
