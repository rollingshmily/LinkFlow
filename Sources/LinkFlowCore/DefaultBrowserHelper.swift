import AppKit
import Foundation

public struct DefaultBrowserStatus: Hashable {
    public let isLinkFlowDefault: Bool
    public let currentBrowserName: String
    public let currentBundleId: String?
}

public enum DefaultBrowserHelper {
    public static func currentStatus() -> DefaultBrowserStatus {
        guard let testURL = URL(string: "https://example.com"),
              let appURL = NSWorkspace.shared.urlForApplication(toOpen: testURL)
        else {
            return DefaultBrowserStatus(isLinkFlowDefault: false, currentBrowserName: "未设置", currentBundleId: nil)
        }

        let bundle = Bundle(url: appURL)
        let bundleId = bundle?.bundleIdentifier
        let name = BrowserScanner.resolveDisplayName(for: appURL, bundle: bundle)
        let isSelf = bundleId?.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) == .orderedSame
        return DefaultBrowserStatus(
            isLinkFlowDefault: isSelf,
            currentBrowserName: name,
            currentBundleId: bundleId
        )
    }

    /// 申请把当前运行中的 LinkFlow.app 设为系统默认 HTTP & HTTPS 浏览器（弹出 macOS 原生确认弹窗）
    public static func requestSetAsDefaultBrowser(completion: @escaping (Result<Void, Error>) -> Void) {
        let appURL = Bundle.main.bundleURL
        guard appURL.pathExtension == "app" else {
            let err = NSError(
                domain: "LinkFlow",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "请先运行打包后的 LinkFlow.app 再设为系统默认浏览器。"]
            )
            completion(.failure(err))
            return
        }

        NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "http") { error1 in
            if let error1 {
                DispatchQueue.main.async { completion(.failure(error1)) }
                return
            }
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpenURLsWithScheme: "https") { error2 in
                DispatchQueue.main.async {
                    if let error2 {
                        completion(.failure(error2))
                    } else {
                        completion(.success(()))
                    }
                }
            }
        }
    }

    /// 打开系统设置 → 桌面与程序坞（默认网页浏览器所在面板）
    public static func openSystemDefaultBrowserSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Launch at Login (LaunchAgent, 稳定兼容独立打包应用)

    private static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents")
            .appendingPathComponent("\(LinkFlowConstants.launchAgentLabel).plist")
    }

    public static func isLaunchAtLoginEnabled() -> Bool {
        FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    public static func setLaunchAtLogin(_ enabled: Bool) throws {
        let fm = FileManager.default
        if !enabled {
            if fm.fileExists(atPath: launchAgentURL.path) {
                try fm.removeItem(at: launchAgentURL)
            }
            return
        }

        let appPath: String
        if Bundle.main.bundleURL.pathExtension == "app" {
            appPath = Bundle.main.bundleURL.path
        } else {
            appPath = "/Applications/LinkFlow.app"
        }

        let dir = launchAgentURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": LinkFlowConstants.launchAgentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", appPath],
            "RunAtLoad": true,
            "KeepAlive": false
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: launchAgentURL, options: .atomic)
    }
}
