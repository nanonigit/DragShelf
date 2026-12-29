import Foundation

public enum ShelfItemSize: String, CaseIterable, Sendable {
    case small
    case medium
    case large
}

public struct ShelfSettings: Equatable, Sendable {
    public static let supportedMaxSizePercents = [30, 50, 60, 75, 90]
    public static let defaultMaxSizePercent = 60
    public static let supportedCompactDelays: [Int] = [5, 8, 15, 30]
    public static let defaultCompactDelay = 8

    public var displayMode: ShelfDisplayMode
    public var placement: ShelfPlacement
    public var itemSize: ShelfItemSize
    public var maxSizePercent: Int
    public var transparencyPercent: Double
    public var showThumbnails: Bool
    public var showFilenames: Bool
    public var autoExpand: Bool
    public var autoShrink: Bool
    public var animationsEnabled: Bool
    public var compactWhenIdle: Bool
    public var compactIdleDelaySeconds: Int
    public var alwaysOnTop: Bool

    public init(
        displayMode: ShelfDisplayMode = .list,
        placement: ShelfPlacement = .leftBottom,
        itemSize: ShelfItemSize = .medium,
        maxSizePercent: Int = Self.defaultMaxSizePercent,
        transparencyPercent: Double = 0,
        showThumbnails: Bool = true,
        showFilenames: Bool = true,
        autoExpand: Bool = true,
        autoShrink: Bool = true,
        animationsEnabled: Bool = true,
        compactWhenIdle: Bool = false,
        compactIdleDelaySeconds: Int = Self.defaultCompactDelay,
        alwaysOnTop: Bool = true
    ) {
        self.displayMode = displayMode
        self.placement = placement
        self.itemSize = itemSize
        self.maxSizePercent = Self.supportedMaxSizePercents.contains(maxSizePercent)
            ? maxSizePercent : Self.defaultMaxSizePercent
        self.transparencyPercent = min(60, max(0, transparencyPercent))
        self.showThumbnails = showThumbnails
        self.showFilenames = showFilenames
        self.autoExpand = autoExpand
        self.autoShrink = autoShrink
        self.animationsEnabled = animationsEnabled
        self.compactWhenIdle = compactWhenIdle
        self.compactIdleDelaySeconds = Self.supportedCompactDelays.contains(compactIdleDelaySeconds)
            ? compactIdleDelaySeconds : Self.defaultCompactDelay
        self.alwaysOnTop = alwaysOnTop
    }

    public static func load(from defaults: UserDefaults = .standard) -> ShelfSettings {
        let displayMode = ShelfDisplayMode(rawValue: defaults.string(forKey: "shelfDisplayMode") ?? "") ?? .list
        let placement = ShelfPlacement(rawValue: defaults.string(forKey: "shelfPlacement") ?? "") ?? .leftBottom
        let itemSize = ShelfItemSize(rawValue: defaults.string(forKey: "shelfItemSize") ?? "") ?? .medium
        let savedMax = defaults.object(forKey: "shelfMaxSizePercent") as? Int ?? defaultMaxSizePercent
        let transparency = min(60, max(0, defaults.double(forKey: "shelfTransparencyPercent")))
        let showThumbnails = defaults.object(forKey: "shelfShowThumbnails") as? Bool ?? true
        let showFilenames = defaults.object(forKey: "shelfShowFilenames") as? Bool ?? true
        let autoExpand = defaults.object(forKey: "shelfAutoExpand") as? Bool ?? true
        let autoShrink = defaults.object(forKey: "shelfAutoShrink") as? Bool ?? true
        let animationsEnabled = defaults.object(forKey: "shelfAnimationsEnabled") as? Bool ?? true
        let compactWhenIdle = defaults.object(forKey: "shelfCompactWhenIdle") as? Bool ?? false
        let compactDelay = defaults.object(forKey: "shelfCompactIdleDelay") as? Int ?? defaultCompactDelay
        let alwaysOnTop = defaults.object(forKey: "shelfAlwaysOnTop") as? Bool ?? true

        return ShelfSettings(
            displayMode: displayMode,
            placement: placement,
            itemSize: itemSize,
            maxSizePercent: savedMax,
            transparencyPercent: transparency,
            showThumbnails: showThumbnails,
            showFilenames: showFilenames,
            autoExpand: autoExpand,
            autoShrink: autoShrink,
            animationsEnabled: animationsEnabled,
            compactWhenIdle: compactWhenIdle,
            compactIdleDelaySeconds: compactDelay,
            alwaysOnTop: alwaysOnTop
        )
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(displayMode.rawValue, forKey: "shelfDisplayMode")
        defaults.set(placement.rawValue, forKey: "shelfPlacement")
        defaults.set(itemSize.rawValue, forKey: "shelfItemSize")
        defaults.set(maxSizePercent, forKey: "shelfMaxSizePercent")
        defaults.set(transparencyPercent, forKey: "shelfTransparencyPercent")
        defaults.set(showThumbnails, forKey: "shelfShowThumbnails")
        defaults.set(showFilenames, forKey: "shelfShowFilenames")
        defaults.set(autoExpand, forKey: "shelfAutoExpand")
        defaults.set(autoShrink, forKey: "shelfAutoShrink")
        defaults.set(animationsEnabled, forKey: "shelfAnimationsEnabled")
        defaults.set(compactWhenIdle, forKey: "shelfCompactWhenIdle")
        defaults.set(compactIdleDelaySeconds, forKey: "shelfCompactIdleDelay")
        defaults.set(alwaysOnTop, forKey: "shelfAlwaysOnTop")
    }
}
