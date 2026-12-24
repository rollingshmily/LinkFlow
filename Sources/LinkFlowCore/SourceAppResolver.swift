import AppKit
import Darwin
import Foundation

/// 三重来源应用溯源引擎：
/// 1. 解析 AppleEvent 的 `keySenderPIDAttr`，通过 libproc 向上穿透 Electron Helper / 终端 CLI 进程链
/// 2. 提取最外层宿主 `.app` Bundle 信息，同时保留完整命令行进程名链（便于识别如 `codex` CLI）
/// 3. 若系统代理发送导致 PID 不可用（如 launchd / lsd / open），回退到前台/最近活跃应用
public final class SourceAppResolver {
    public struct ActiveAppSnapshot {
        public let bundleId: String?
        public let name: String
        public let appPath: String?
        public let pid: pid_t
        public let timestamp: Date
    }

    private var activeAppHistory: [ActiveAppSnapshot] = []
    private var observer: NSObjectProtocol?
    private let lock = NSLock()

    /// 这些进程是系统转发中介，遇到它们时继续沿进程树向上溯源或使用前台兜底
    private static let proxyProcessNames: Set<String> = [
        "launchd", "lsd", "open", "coreservicesuiagent", "universalaccessd",
        "loginwindow", "finder", "usernoted", "notificationcenter"
    ]

    public init() {
        recordCurrentFrontmostIfValid()
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            self?.recordActiveApp(app)
        }
    }

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    public func recordCurrentFrontmostIfValid() {
        if let front = NSWorkspace.shared.frontmostApplication {
            recordActiveApp(front)
        }
    }

    private func recordActiveApp(_ app: NSRunningApplication) {
        if app.bundleIdentifier?.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) == .orderedSame {
            return
        }
        guard app.activationPolicy == .regular || app.activationPolicy == .accessory else {
            return
        }
        let name = app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "未知应用"
        let snapshot = ActiveAppSnapshot(
            bundleId: app.bundleIdentifier,
            name: name,
            appPath: app.bundleURL?.path,
            pid: app.processIdentifier,
            timestamp: Date()
        )
        lock.lock()
        activeAppHistory.removeAll { $0.pid == snapshot.pid }
        activeAppHistory.insert(snapshot, at: 0)
        if activeAppHistory.count > 8 {
            activeAppHistory.removeLast(activeAppHistory.count - 8)
        }
        lock.unlock()
    }

    public func resolve(from event: NSAppleEventDescriptor?) -> SourceAppInfo {
        // 第一层：解析 AppleEvent 发送者 PID
        if let event {
            if let pid = extractSenderPID(from: event), pid > 1 {
                if let resolved = resolvePID(pid) {
                    return resolved
                }
            }
        }

        // 第二层：当前前台应用（菜单栏 LSUIElement 应用接收事件时不会抢占焦点，frontmost 通常准确）
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier?.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) != .orderedSame {
            let pid = front.processIdentifier
            let resolvedFromFront = resolvePID(pid, methodOverride: "frontmost-app")
            if let resolvedFromFront {
                return resolvedFromFront
            }
            return SourceAppInfo(
                bundleId: front.bundleIdentifier,
                name: front.localizedName ?? "未知应用",
                appPath: front.bundleURL?.path,
                pid: pid,
                processNames: [],
                resolutionMethod: "frontmost-app"
            )
        }

        // 第三层：最近一次激活的非自身应用
        lock.lock()
        let recent = activeAppHistory.first
        lock.unlock()

        if let recent {
            return SourceAppInfo(
                bundleId: recent.bundleId,
                name: recent.name,
                appPath: recent.appPath,
                pid: recent.pid,
                processNames: [],
                resolutionMethod: "recent-active-app"
            )
        }

        return .unknown
    }

    private func extractSenderPID(from event: NSAppleEventDescriptor) -> pid_t? {
        // keySenderPIDAttr = 'spid' (0x73706964)
        let senderPIDKeyword = AEKeyword(0x73706964)
        if let pidDesc = event.attributeDescriptor(forKeyword: senderPIDKeyword) {
            let pid = pidDesc.int32Value
            if pid > 0 {
                return pid_t(pid)
            }
        }
        return nil
    }

    /// 沿进程树向上溯源，穿透 Helper 子进程与 CLI 进程，定位宿主 .app 并保留命令行进程名链
    public func resolvePID(_ startPID: pid_t, methodOverride: String? = nil) -> SourceAppInfo? {
        var currentPID = startPID
        var visited: Set<pid_t> = []
        var processNames: [String] = []
        var bestBundleURL: URL?
        var bestBundleId: String?
        var bestAppName: String?
        var bestPID: pid_t = startPID

        for _ in 0..<12 {
            guard currentPID > 1, !visited.contains(currentPID) else { break }
            visited.insert(currentPID)

            let procPath = executablePath(for: currentPID)
            let procName = processName(for: currentPID, fallbackPath: procPath)
            if let procName, !procName.isEmpty, !processNames.contains(procName) {
                processNames.append(procName)
            }

            // 1. 尝试从可执行路径提取最外层 .app（自动把 Electron Helper 还原成外层主 App）
            if let procPath, let outerAppURL = outermostAppBundleURL(fromExecutablePath: procPath) {
                let bundle = Bundle(url: outerAppURL)
                let bundleId = bundle?.bundleIdentifier
                if bundleId?.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) != .orderedSame {
                    let displayName = BrowserScanner.resolveDisplayName(for: outerAppURL, bundle: bundle)
                    if !Self.proxyProcessNames.contains(displayName.lowercased()) {
                        bestBundleURL = outerAppURL
                        bestBundleId = bundleId
                        bestAppName = displayName
                        bestPID = currentPID
                        break
                    }
                }
            }

            // 2. 尝试通过 NSRunningApplication 查找
            if let runningApp = NSRunningApplication(processIdentifier: currentPID),
               runningApp.bundleIdentifier?.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) != .orderedSame,
               let appURL = runningApp.bundleURL {
                let outerURL = outermostAppBundleURL(fromExecutablePath: appURL.path) ?? appURL
                let bundle = Bundle(url: outerURL)
                let bundleId = bundle?.bundleIdentifier ?? runningApp.bundleIdentifier
                let displayName = BrowserScanner.resolveDisplayName(for: outerURL, bundle: bundle)
                if !Self.proxyProcessNames.contains(displayName.lowercased()) {
                    bestBundleURL = outerURL
                    bestBundleId = bundleId
                    bestAppName = displayName
                    bestPID = currentPID
                    break
                }
            }

            guard let parent = parentPID(of: currentPID), parent > 1 else { break }
            currentPID = parent
        }

        if let bestAppName {
            return SourceAppInfo(
                bundleId: bestBundleId,
                name: bestAppName,
                appPath: bestBundleURL?.path,
                pid: bestPID,
                processNames: processNames,
                resolutionMethod: methodOverride ?? "apple-event-pid"
            )
        }

        // 若进程链中有非系统代理的命令行程序（例如独立后台脚本/CLI），保留它
        let meaningfulProcs = processNames.filter { !Self.proxyProcessNames.contains($0.lowercased()) }
        if let firstMeaningful = meaningfulProcs.first {
            return SourceAppInfo(
                bundleId: nil,
                name: firstMeaningful,
                appPath: executablePath(for: startPID),
                pid: startPID,
                processNames: processNames,
                resolutionMethod: methodOverride ?? "process-tree"
            )
        }

        return nil
    }

    // MARK: - Low-level libproc helpers

    private func executablePath(for pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(cString: buffer)
    }

    private func bsdInfo(for pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard result == size else { return nil }
        return info
    }

    private func parentPID(of pid: pid_t) -> pid_t? {
        guard let info = bsdInfo(for: pid) else { return nil }
        return pid_t(info.pbi_ppid)
    }

    private func processName(for pid: pid_t, fallbackPath: String?) -> String? {
        if let fallbackPath, !fallbackPath.isEmpty {
            let last = URL(fileURLWithPath: fallbackPath).lastPathComponent
            if !last.isEmpty { return last }
        }
        guard var info = bsdInfo(for: pid) else { return nil }
        let name = withUnsafePointer(to: &info.pbi_name) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN * 2)) { cstr in
                String(cString: cstr)
            }
        }
        return name.isEmpty ? nil : name
    }

    /// 从路径 `/Applications/Codex.app/Contents/Frameworks/Codex Helper.app/...` 提取最外层 `/Applications/Codex.app`
    private func outermostAppBundleURL(fromExecutablePath path: String) -> URL? {
        let components = URL(fileURLWithPath: path).pathComponents
        var prefix: [String] = []
        for comp in components {
            prefix.append(comp)
            if comp.hasSuffix(".app") {
                let appPath = NSString.path(withComponents: prefix)
                return URL(fileURLWithPath: appPath)
            }
        }
        return nil
    }
}
