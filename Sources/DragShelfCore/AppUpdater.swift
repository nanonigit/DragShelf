import CryptoKit
import Foundation

public struct SemanticVersion: Comparable, Equatable, CustomStringConvertible, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V")
            ? String(trimmed.dropFirst())
            : trimmed
        let core = stripped.split(separator: "-", maxSplits: 1).first.map(String.init) ?? stripped
        let parts = core.split(separator: ".")
        guard (2...3).contains(parts.count),
              let major = Int(parts[0]), major >= 0,
              let minor = Int(parts[1]), minor >= 0 else {
            return nil
        }
        let patch: Int
        if parts.count == 3 {
            guard let parsedPatch = Int(parts[2]), parsedPatch >= 0 else { return nil }
            patch = parsedPatch
        } else {
            patch = 0
        }
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public var description: String {
        "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct GitHubRelease: Decodable, Equatable, Sendable {
    public struct Asset: Decodable, Equatable, Sendable {
        public let name: String
        public let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }

        public init(name: String, browserDownloadURL: URL) {
            self.name = name
            self.browserDownloadURL = browserDownloadURL
        }
    }

    public let tagName: String
    public let name: String?
    public let htmlURL: URL
    public let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case htmlURL = "html_url"
        case assets
    }

    public init(tagName: String, name: String?, htmlURL: URL, assets: [Asset]) {
        self.tagName = tagName
        self.name = name
        self.htmlURL = htmlURL
        self.assets = assets
    }
}

public enum UpdateCheckResult: Equatable, Sendable {
    case upToDate(current: SemanticVersion, latest: SemanticVersion)
    case updateAvailable(
        current: SemanticVersion,
        latest: SemanticVersion,
        release: GitHubRelease,
        archiveAsset: GitHubRelease.Asset,
        checksumAsset: GitHubRelease.Asset?
    )
}

public enum AppUpdateError: Error, Equatable {
    case invalidCurrentVersion(String)
    case invalidReleaseVersion(String)
    case missingArchiveAsset(architecture: String)
    case invalidChecksumFile
    case checksumMismatch(expected: String, actual: String)
}

public enum AppUpdatePlanner {
    public static let defaultLatestReleaseAPIURL = URL(
        string: "https://api.github.com/repos/nanonigit/DragShelf/releases/latest"
    )!

    public static func currentArchitecture() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "unknown"
        #endif
    }

    public static func evaluate(
        currentVersion: String,
        release: GitHubRelease,
        architecture: String = currentArchitecture()
    ) throws -> UpdateCheckResult {
        guard let current = SemanticVersion(currentVersion) else {
            throw AppUpdateError.invalidCurrentVersion(currentVersion)
        }
        guard let latest = SemanticVersion(release.tagName) else {
            throw AppUpdateError.invalidReleaseVersion(release.tagName)
        }
        guard latest > current else {
            return .upToDate(current: current, latest: latest)
        }
        guard let selected = selectAssets(from: release, architecture: architecture) else {
            throw AppUpdateError.missingArchiveAsset(architecture: architecture)
        }
        return .updateAvailable(
            current: current,
            latest: latest,
            release: release,
            archiveAsset: selected.archive,
            checksumAsset: selected.checksum
        )
    }

    public static func selectAssets(
        from release: GitHubRelease,
        architecture: String
    ) -> (archive: GitHubRelease.Asset, checksum: GitHubRelease.Asset?)? {
        let archSuffix = "-macos-\(architecture).zip"
        let archive = release.assets.first { $0.name.hasSuffix(archSuffix) }
            ?? release.assets.first { $0.name.hasSuffix("-macos.zip") }
        guard let archive else { return nil }
        let expectedChecksumName = "\(archive.name).sha256"
        let checksum = release.assets.first { $0.name == expectedChecksumName }
        return (archive, checksum)
    }

    public static func parseSHA256(from text: String) -> String? {
        guard let token = text.split(whereSeparator: \.isWhitespace).first else { return nil }
        let normalized = token.lowercased()
        guard normalized.count == 64,
              normalized.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }) else {
            return nil
        }
        return normalized
    }

    public static func sha256Hex(for data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func verifyChecksum(data: Data, checksumText: String) throws {
        guard let expected = parseSHA256(from: checksumText) else {
            throw AppUpdateError.invalidChecksumFile
        }
        let actual = sha256Hex(for: data)
        guard actual == expected else {
            throw AppUpdateError.checksumMismatch(expected: expected, actual: actual)
        }
    }
}
