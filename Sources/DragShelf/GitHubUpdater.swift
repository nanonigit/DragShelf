import AppKit
import DragShelfCore
import Foundation
import OSLog

@MainActor
final class GitHubUpdater {
    private let log = Logger(subsystem: "dev.local.DragShelf", category: "Updater")
    private var isRunning = false
    private let apiURL: URL
    private let session: URLSession

    var onStatusChange: ((String, Bool) -> Void)?

    init(apiURL: URL = AppUpdatePlanner.defaultLatestReleaseAPIURL, session: URLSession? = nil) {
        self.apiURL = apiURL
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            configuration.urlCache = nil
            self.session = URLSession(configuration: configuration)
        }
    }

    static var currentVersionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    func checkForUpdates(presentingWindow: NSWindow?) {
        guard !isRunning else { return }
        isRunning = true
        onStatusChange?(L(.checkingUpdates), true)

        Task { [weak self] in
            guard let self else { return }
            await self.performCheck(presentingWindow: presentingWindow)
        }
    }

    private func performCheck(presentingWindow: NSWindow?) async {
        defer { isRunning = false }
        let currentVersion = Self.currentVersionString
        do {
            let release = try await fetchLatestRelease(currentVersion: currentVersion)
            let result = try AppUpdatePlanner.evaluate(currentVersion: currentVersion, release: release)
            switch result {
            case .upToDate(let current, _):
                onStatusChange?(L(.updateUpToDate, current.description), false)
            case .updateAvailable(let current, let latest, let release, let archiveAsset, let checksumAsset):
                await handleAvailableUpdate(
                    current: current,
                    latest: latest,
                    release: release,
                    archiveAsset: archiveAsset,
                    checksumAsset: checksumAsset,
                    presentingWindow: presentingWindow
                )
            }
        } catch {
            log.error("Update check failed: \(error.localizedDescription, privacy: .public)")
            onStatusChange?(L(.updateFailed, error.localizedDescription), false)
        }
    }

    private func handleAvailableUpdate(
        current: SemanticVersion,
        latest: SemanticVersion,
        release: GitHubRelease,
        archiveAsset: GitHubRelease.Asset,
        checksumAsset: GitHubRelease.Asset?,
        presentingWindow: NSWindow?
    ) async {
        guard canReplaceCurrentBundle else {
            let confirmed = await confirm(
                title: L(.updateAvailableTitle, latest.description),
                message: L(.updateOpenReleaseMessage, latest.description),
                confirmTitle: L(.openReleasePage),
                window: presentingWindow
            )
            if confirmed {
                NSWorkspace.shared.open(release.htmlURL)
                onStatusChange?(L(.updateOpenReleasePage, latest.description), false)
            } else {
                onStatusChange?("", false)
            }
            return
        }

        let confirmed = await confirm(
            title: L(.updateAvailableTitle, latest.description),
            message: L(.updateAvailableMessage, latest.description, current.description),
            confirmTitle: L(.updateAndRestart),
            window: presentingWindow
        )
        guard confirmed else {
            onStatusChange?("", false)
            return
        }

        do {
            onStatusChange?(L(.downloadingUpdate, latest.description), true)
            let archiveData = try await downloadData(from: archiveAsset.browserDownloadURL)
            let checksumText: String?
            if let checksumAsset {
                let checksumData = try await downloadData(from: checksumAsset.browserDownloadURL)
                checksumText = String(data: checksumData, encoding: .utf8)
            } else {
                checksumText = nil
            }

            onStatusChange?(L(.verifyingUpdate), true)
            if let checksumText {
                try AppUpdatePlanner.verifyChecksum(data: archiveData, checksumText: checksumText)
            }

            let staged = try stageAndVerifyBundle(archiveData: archiveData)
            onStatusChange?(L(.installingUpdate), true)
            try launchReplaceAndRelaunchHelper(stagedApp: staged.appURL, stagingRoot: staged.rootURL)
            NSApp.terminate(nil)
        } catch {
            log.error("Update install failed: \(error.localizedDescription, privacy: .public)")
            onStatusChange?(L(.updateFailed, error.localizedDescription), false)
        }
    }

    private var canReplaceCurrentBundle: Bool {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        guard bundleURL.pathExtension == "app" else { return false }
        let parent = bundleURL.deletingLastPathComponent().path
        return FileManager.default.isWritableFile(atPath: parent)
    }

    private func fetchLatestRelease(currentVersion: String) async throws -> GitHubRelease {
        var request = URLRequest(url: apiURL)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("DragShelf/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "DragShelf.Updater", code: status,
                          userInfo: [NSLocalizedDescriptionKey: "GitHub API HTTP \(status)"])
        }
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        log.info("Fetched latest release: \(release.tagName, privacy: .public) (current: \(currentVersion, privacy: .public))")
        return release
    }

    private func downloadData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("DragShelf/\(Self.currentVersionString)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(domain: "DragShelf.Updater", code: status,
                          userInfo: [NSLocalizedDescriptionKey: "Download HTTP \(status)"])
        }
        return data
    }

    private func stageAndVerifyBundle(archiveData: Data) throws -> (rootURL: URL, appURL: URL) {
        let fm = FileManager.default
        let rootURL = fm.temporaryDirectory.appendingPathComponent("DragShelf-Update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        let zipURL = rootURL.appendingPathComponent("DragShelf.zip")
        let extractURL = rootURL.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: extractURL, withIntermediateDirectories: true)
        try archiveData.write(to: zipURL, options: .atomic)

        try runTool("/usr/bin/ditto", arguments: ["-x", "-k", zipURL.path, extractURL.path])

        let appURL = extractURL.appendingPathComponent("DragShelf.app", isDirectory: true)
        guard fm.fileExists(atPath: appURL.path) else {
            throw NSError(domain: "DragShelf.Updater", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "DragShelf.app not found in archive"])
        }
        try runTool("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", appURL.path])
        return (rootURL, appURL)
    }

    private func runTool(_ path: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let stderr = Pipe()
        process.standardError = stderr
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw NSError(domain: "DragShelf.Updater", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: message?.isEmpty == false ? message! : "\(path) exited \(process.terminationStatus)"])
        }
    }

    private func launchReplaceAndRelaunchHelper(stagedApp: URL, stagingRoot: URL) throws {
        let targetApp = Bundle.main.bundleURL.standardizedFileURL
        let backupApp = stagingRoot.appendingPathComponent("DragShelf-backup.app", isDirectory: true)
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        set -eu
        PID="$1"
        STAGED="$2"
        TARGET="$3"
        BACKUP="$4"
        ROOT="$5"
        while kill -0 "$PID" 2>/dev/null; do
          sleep 0.2
        done
        if [ -e "$TARGET" ]; then
          mv "$TARGET" "$BACKUP"
        fi
        if mv "$STAGED" "$TARGET"; then
          xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
          /usr/bin/open "$TARGET"
          rm -rf "$ROOT"
        else
          if [ -e "$BACKUP" ] && [ ! -e "$TARGET" ]; then
            mv "$BACKUP" "$TARGET"
          fi
          /usr/bin/open "$TARGET"
          exit 1
        fi
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "dragshelf-updater",
                             String(pid), stagedApp.path, targetApp.path, backupApp.path, stagingRoot.path]
        try process.run()
    }

    private func confirm(title: String, message: String, confirmTitle: String, window: NSWindow?) async -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: L(.cancel))
        if let window {
            let response = await alert.beginSheetModal(for: window)
            return response == .alertFirstButtonReturn
        }
        return alert.runModal() == .alertFirstButtonReturn
    }
}
