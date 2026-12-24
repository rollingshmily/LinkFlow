import AppKit
import Foundation

public enum BrowserLaunchError: LocalizedError {
    case appNotFound(String)
    case selfLoopPrevented
    case launchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .appNotFound(let name):
            return "未找到目标应用：\(name)"
        case .selfLoopPrevented:
            return "已阻止循环跳转到 LinkFlow 自身"
        case .launchFailed(let msg):
            return "打开目标浏览器失败：\(msg)"
        }
    }
}

public enum BrowserLauncher {
    public static func open(url: URL, in target: BrowserTarget) throws {
        if target.bundleId.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) == .orderedSame {
            throw BrowserLaunchError.selfLoopPrevented
        }

        guard let appURL = resolveAppURL(for: target) else {
            throw BrowserLaunchError.appNotFound(target.displayName)
        }

        let engine = BrowserScanner.detectEngine(bundleId: target.bundleId)
        let needsCustomArgs = (target.profileDirectory != nil && !(target.profileDirectory?.isEmpty ?? true))
            || target.openInPrivateMode

        if needsCustomArgs {
            switch engine {
            case .chromium:
                try launchChromium(url: url, appURL: appURL, target: target)
                return
            case .firefox:
                try launchFirefox(url: url, appURL: appURL, target: target)
                return
            case .safari, .other:
                break
            }
        }

        // 标准原生打开方式（无多余进程，不重复多开实例）
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.open([url], withApplicationAt: appURL, configuration: config) { _, error in
            if let error {
                NSLog("[LinkFlow] NSWorkspace open failed: \(error.localizedDescription)")
            }
        }
    }

    private static func resolveAppURL(for target: BrowserTarget) -> URL? {
        if let appPath = target.appPath, FileManager.default.fileExists(atPath: appPath) {
            return URL(fileURLWithPath: appPath)
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target.bundleId) {
            return url
        }
        return nil
    }

    private static func launchChromium(url: URL, appURL: URL, target: BrowserTarget) throws {
        var args: [String] = []
        if let profileDir = target.profileDirectory, !profileDir.isEmpty {
            args.append("--profile-directory=\(profileDir)")
        }
        if target.openInPrivateMode {
            let isEdge = target.bundleId.lowercased().contains("edgemac")
            args.append(isEdge ? "--inprivate" : "--incognito")
        }
        args.append(url.absoluteString)

        if let executableURL = Bundle(url: appURL)?.executableURL,
           FileManager.default.isExecutableFile(atPath: executableURL.path) {
            let process = Process()
            process.executableURL = executableURL
            process.arguments = args
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            activateApp(bundleId: target.bundleId)
        } else {
            try runOpenCLI(appURL: appURL, args: args)
        }
    }

    private static func launchFirefox(url: URL, appURL: URL, target: BrowserTarget) throws {
        var args: [String] = []
        if let profile = target.profileDirectory, !profile.isEmpty {
            args.append(contentsOf: ["-P", profile])
        }
        if target.openInPrivateMode {
            args.append(contentsOf: ["--private-window", url.absoluteString])
        } else {
            args.append(url.absoluteString)
        }

        if let executableURL = Bundle(url: appURL)?.executableURL,
           FileManager.default.isExecutableFile(atPath: executableURL.path) {
            let process = Process()
            process.executableURL = executableURL
            process.arguments = args
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            activateApp(bundleId: target.bundleId)
        } else {
            try runOpenCLI(appURL: appURL, args: args)
        }
    }

    private static func runOpenCLI(appURL: URL, args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", appURL.path, "--args"] + args
        try process.run()
    }

    private static func activateApp(bundleId: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
                .first?
                .activate(options: [.activateIgnoringOtherApps])
        }
    }
}
