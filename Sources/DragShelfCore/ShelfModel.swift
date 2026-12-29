import Foundation

@MainActor
public final class ShelfModel {
    private static let maxUndoSnapshots = 20

    private let history: ShelfHistoryStore
    public private(set) var files: [URL]
    private var undoStack: [[URL]] = []
    public var didChange: (() -> Void)?

    public init(history: ShelfHistoryStore = ShelfHistoryStore()) {
        self.history = history
        files = history.load()
    }

    public var maximumItems: Int { history.limit }
    public var canUndo: Bool { !undoStack.isEmpty }

    public func add(_ urls: [URL]) {
        let incoming = urls.filter(\.isFileURL)
        guard !incoming.isEmpty else { return }
        pushUndoSnapshot()
        files = ShelfHistoryStore.retainingNewest(files + incoming, limit: history.limit)
        history.save(files)
        didChange?()
    }

    public func remove(at index: Int) {
        guard files.indices.contains(index) else { return }
        pushUndoSnapshot()
        files.remove(at: index)
        history.save(files)
        didChange?()
    }

    public func remove(indices: IndexSet) {
        let valid = indices.filter { files.indices.contains($0) }
        guard !valid.isEmpty else { return }
        pushUndoSnapshot()
        for index in valid.sorted(by: >) {
            files.remove(at: index)
        }
        history.save(files)
        didChange?()
    }

    public func removeAll() {
        guard !files.isEmpty else { return }
        pushUndoSnapshot()
        files.removeAll()
        history.save(files)
        didChange?()
    }

    public func move(from sourceIndex: Int, to destinationIndex: Int) {
        guard files.indices.contains(sourceIndex),
              files.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else { return }
        pushUndoSnapshot()
        let item = files.remove(at: sourceIndex)
        files.insert(item, at: destinationIndex)
        history.save(files)
        didChange?()
    }

    @discardableResult
    public func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        files = ShelfHistoryStore.retainingNewest(previous, limit: history.limit)
        history.save(files)
        didChange?()
        return true
    }

    public func setMaximumItems(_ value: Int) {
        guard value != history.limit else { return }
        files = history.setLimit(value, in: files)
        didChange?()
    }

    private func pushUndoSnapshot() {
        undoStack.append(files)
        if undoStack.count > Self.maxUndoSnapshots {
            undoStack.removeFirst(undoStack.count - Self.maxUndoSnapshots)
        }
    }
}
