import AppKit
import Foundation
import LinkFlowCore

enum UpdatePhase: Equatable {
    case idle
    case checking
    case upToDate(Date)
    case available(GitHubReleaseInfo)
    case downloading(release: GitHubReleaseInfo, progress: Double)
    case installing(release: GitHubReleaseInfo)
    case failed(String)
}

@MainActor
final class UpdateManager: NSObject, ObservableObject {
    @Published var phase: UpdatePhase = .idle
    @Published var autoCheckEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckEnabled, forKey: Self.autoCheckDefaultsKey)
        }
    }
    @Published var dismissedVersion: String?

    var onUpdateStateChanged: (() -> Void)?

    private static let autoCheckDefaultsKey = "LinkFlow.AutoCheckUpdates"
    private static let lastCheckDateKey = "LinkFlow.LastUpdateCheckDate"

    private var activeDownloadTask: URLSessionDownloadTask?
    private var downloadingRelease: GitHubReleaseInfo?
    private lazy var downloadSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    override init() {
        if UserDefaults.standard.object(forKey: Self.autoCheckDefaultsKey) == nil {
            self.autoCheckEnabled = true
        } else {
            self.autoCheckEnabled = UserDefaults.standard.bool(forKey: Self.autoCheckDefaultsKey)
        }
        super.init()
    }

    var availableRelease: GitHubReleaseInfo? {
        switch phase {
        case .available(let info), .downloading(let info, _), .installing(let info):
            return info
        default:
            return nil
        }
    }

    var shouldShowBanner: Bool {
        guard let release = availableRelease else { return false }
        return dismissedVersion != release.version
    }

    func checkAutomaticallyIfNeeded() {
        guard autoCheckEnabled else { return }
        if let last = UserDefaults.standard.object(forKey: Self.lastCheckDateKey) as? Date,
           Date().timeIntervalSince(last) < 12 * 3600 {
            return
        }
        Task {
            await checkForUpdates(userInitiated: false)
        }
    }

    func checkForUpdates(userInitiated: Bool) async {
        if case .downloading = phase { return }
        if case .installing = phase { return }

        if userInitiated {
            dismissedVersion = nil
            phase = .checking
        }

        do {
            let latest = try await UpdateService.fetchLatestRelease()
            UserDefaults.standard.set(Date(), forKey: Self.lastCheckDateKey)

            if UpdateService.isNewerVersion(latest.version, than: UpdateService.currentAppVersion) {
                phase = .available(latest)
            } else {
                phase = .upToDate(Date())
            }
        } catch {
            if userInitiated {
                phase = .failed(error.localizedDescription)
            }
        }
        onUpdateStateChanged?()
    }

    func startDownloadAndInstall(_ release: GitHubReleaseInfo) {
        guard let url = release.assetDownloadURL else {
            phase = .failed(UpdateCheckError.noDownloadableAsset.localizedDescription)
            return
        }
        activeDownloadTask?.cancel()
        downloadingRelease = release
        phase = .downloading(release: release, progress: 0.0)

        var req = URLRequest(url: url)
        req.setValue("LinkFlow/\(UpdateService.currentAppVersion)", forHTTPHeaderField: "User-Agent")
        let task = downloadSession.downloadTask(with: req)
        activeDownloadTask = task
        task.resume()
        onUpdateStateChanged?()
    }

    func cancelDownload() {
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        if let rel = downloadingRelease {
            phase = .available(rel)
        } else {
            phase = .idle
        }
        downloadingRelease = nil
        onUpdateStateChanged?()
    }

    func dismissCurrentBanner() {
        if let release = availableRelease {
            dismissedVersion = release.version
        }
    }
}

extension UpdateManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        Task { @MainActor in
            guard let release = self.downloadingRelease else { return }
            let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : (release.assetSize ?? 0)
            let progress: Double
            if expected > 0 {
                progress = min(1.0, max(0.0, Double(totalBytesWritten) / Double(expected)))
            } else {
                progress = 0.0
            }
            self.phase = .downloading(release: release, progress: progress)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // 必须在回调返回前将临时文件移走，否则系统会立刻删除
        let fm = FileManager.default
        let destZip = fm.temporaryDirectory.appendingPathComponent("LinkFlow-Update-\(UUID().uuidString).zip")
        do {
            try fm.moveItem(at: location, to: destZip)
        } catch {
            Task { @MainActor in
                self.phase = .failed("保存更新包失败：\(error.localizedDescription)")
                self.activeDownloadTask = nil
                self.downloadingRelease = nil
            }
            return
        }

        Task { @MainActor in
            guard let release = self.downloadingRelease else { return }
            self.activeDownloadTask = nil
            self.phase = .installing(release: release)
            self.onUpdateStateChanged?()

            do {
                try UpdateService.prepareAndLaunchSelfUpdate(zipFileURL: destZip)
                // 给 UI 一瞬间反馈后优雅退出，由独立脚本无缝替换并重启新版 LinkFlow
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    NSApp.terminate(nil)
                }
            } catch {
                try? fm.removeItem(at: destZip)
                self.phase = .failed(error.localizedDescription)
                self.downloadingRelease = nil
                self.onUpdateStateChanged?()
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return
        }
        Task { @MainActor in
            self.activeDownloadTask = nil
            self.downloadingRelease = nil
            self.phase = .failed("下载失败：\(error.localizedDescription)")
            self.onUpdateStateChanged?()
        }
    }
}
