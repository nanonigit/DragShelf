import AppKit
import QuickLookThumbnailing

@MainActor
final class FilePreviewStore {
    private static let maxCachedThumbnails = 120
    private var thumbnails: [URL: NSImage] = [:]
    private var accessOrder: [URL] = []
    private var requested: Set<URL> = []
    var didUpdate: (() -> Void)?

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "webp", "heic", "heif", "gif", "tiff", "tif", "bmp"]
    private static let thumbnailExtensions: Set<String> = imageExtensions.union(["pdf"])

    func image(for url: URL) -> NSImage {
        if let thumbnail = thumbnails[url] {
            touch(url)
            return thumbnail
        }
        if Self.thumbnailExtensions.contains(url.pathExtension.lowercased()) {
            requestThumbnail(for: url)
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    func isFramedImageThumbnail(for url: URL) -> Bool {
        thumbnails[url] != nil && Self.imageExtensions.contains(url.pathExtension.lowercased())
    }

    static func formattedFileSize(for url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]),
              values.isDirectory != true,
              let size = values.fileSize else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }

    private func requestThumbnail(for url: URL) {
        guard requested.insert(url).inserted else { return }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 140, height: 112),
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: [.thumbnail]
        )
        request.iconMode = false
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let representation else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.store(representation.nsImage, for: url)
                self.didUpdate?()
            }
        }
    }

    private func store(_ image: NSImage, for url: URL) {
        thumbnails[url] = image
        touch(url)
        while accessOrder.count > Self.maxCachedThumbnails {
            let evicted = accessOrder.removeFirst()
            thumbnails.removeValue(forKey: evicted)
            requested.remove(evicted)
        }
    }

    private func touch(_ url: URL) {
        accessOrder.removeAll { $0 == url }
        accessOrder.append(url)
    }

    func retainOnly(_ urls: [URL]) {
        let keep = Set(urls)
        thumbnails = thumbnails.filter { keep.contains($0.key) }
        accessOrder = accessOrder.filter { keep.contains($0) }
        requested = requested.intersection(keep)
    }
}
