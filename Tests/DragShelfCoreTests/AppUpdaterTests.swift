import XCTest
@testable import DragShelfCore

final class AppUpdaterTests: XCTestCase {
    func testSemanticVersionParsingAndComparison() {
        XCTAssertEqual(SemanticVersion("v0.2.0"), SemanticVersion(major: 0, minor: 2, patch: 0))
        XCTAssertEqual(SemanticVersion("0.1.6"), SemanticVersion(major: 0, minor: 1, patch: 6))
        XCTAssertEqual(SemanticVersion("1.2"), SemanticVersion(major: 1, minor: 2, patch: 0))
        XCTAssertNil(SemanticVersion("invalid"))
        XCTAssertNil(SemanticVersion(""))

        XCTAssertLessThan(SemanticVersion("0.1.6")!, SemanticVersion("0.2.0")!)
        XCTAssertLessThan(SemanticVersion("0.2.0")!, SemanticVersion("0.10.0")!)
        XCTAssertLessThan(SemanticVersion("0.10.0")!, SemanticVersion("1.0.0")!)
    }

    func testEvaluateDetectsUpdateAndSelectsArchAssetAndChecksum() throws {
        let zipURL = URL(string: "https://github.com/nanonigit/DragShelf/releases/download/v0.2.0/DragShelf-0.2.0-macos-arm64.zip")!
        let shaURL = URL(string: "https://github.com/nanonigit/DragShelf/releases/download/v0.2.0/DragShelf-0.2.0-macos-arm64.zip.sha256")!
        let release = GitHubRelease(
            tagName: "v0.2.0",
            name: "DragShelf v0.2.0",
            htmlURL: URL(string: "https://github.com/nanonigit/DragShelf/releases/tag/v0.2.0")!,
            assets: [
                GitHubRelease.Asset(name: "DragShelf-0.2.0-macos-arm64.zip", browserDownloadURL: zipURL),
                GitHubRelease.Asset(name: "DragShelf-0.2.0-macos-arm64.zip.sha256", browserDownloadURL: shaURL),
            ]
        )

        let result = try AppUpdatePlanner.evaluate(currentVersion: "0.1.6", release: release, architecture: "arm64")
        guard case .updateAvailable(let current, let latest, _, let archive, let checksum) = result else {
            return XCTFail("Expected updateAvailable, got \(result)")
        }
        XCTAssertEqual(current, SemanticVersion(major: 0, minor: 1, patch: 6))
        XCTAssertEqual(latest, SemanticVersion(major: 0, minor: 2, patch: 0))
        XCTAssertEqual(archive.browserDownloadURL, zipURL)
        XCTAssertEqual(checksum?.browserDownloadURL, shaURL)
    }

    func testEvaluateReturnsUpToDateWhenCurrentMatchesOrExceedsLatest() throws {
        let release = GitHubRelease(
            tagName: "v0.2.0",
            name: "DragShelf v0.2.0",
            htmlURL: URL(string: "https://github.com/nanonigit/DragShelf/releases/tag/v0.2.0")!,
            assets: []
        )

        XCTAssertEqual(
            try AppUpdatePlanner.evaluate(currentVersion: "0.2.0", release: release, architecture: "arm64"),
            .upToDate(current: SemanticVersion(major: 0, minor: 2, patch: 0),
                      latest: SemanticVersion(major: 0, minor: 2, patch: 0))
        )
        XCTAssertEqual(
            try AppUpdatePlanner.evaluate(currentVersion: "0.2.1", release: release, architecture: "arm64"),
            .upToDate(current: SemanticVersion(major: 0, minor: 2, patch: 1),
                      latest: SemanticVersion(major: 0, minor: 2, patch: 0))
        )
    }

    func testEvaluateThrowsWhenMatchingArchiveAssetIsMissing() {
        let release = GitHubRelease(
            tagName: "v0.3.0",
            name: "DragShelf v0.3.0",
            htmlURL: URL(string: "https://github.com/nanonigit/DragShelf/releases/tag/v0.3.0")!,
            assets: [
                GitHubRelease.Asset(
                    name: "DragShelf-0.3.0-macos-x86_64.zip",
                    browserDownloadURL: URL(string: "https://example.com/x86_64.zip")!
                ),
            ]
        )

        XCTAssertThrowsError(
            try AppUpdatePlanner.evaluate(currentVersion: "0.2.0", release: release, architecture: "arm64")
        ) { error in
            XCTAssertEqual(error as? AppUpdateError, .missingArchiveAsset(architecture: "arm64"))
        }
    }

    func testVerifyChecksumAcceptsValidAndRejectsInvalid() throws {
        let payload = Data("DragShelf archive bytes".utf8)
        let digest = AppUpdatePlanner.sha256Hex(for: payload)

        XCTAssertNoThrow(try AppUpdatePlanner.verifyChecksum(data: payload, checksumText: "\(digest)  DragShelf.zip\n"))

        XCTAssertThrowsError(try AppUpdatePlanner.verifyChecksum(data: payload, checksumText: "not-a-hash")) { error in
            XCTAssertEqual(error as? AppUpdateError, .invalidChecksumFile)
        }

        let wrongDigest = String(repeating: "0", count: 64)
        XCTAssertThrowsError(try AppUpdatePlanner.verifyChecksum(data: payload, checksumText: "\(wrongDigest)  DragShelf.zip")) { error in
            XCTAssertEqual(error as? AppUpdateError, .checksumMismatch(expected: wrongDigest, actual: digest))
        }
    }
}
