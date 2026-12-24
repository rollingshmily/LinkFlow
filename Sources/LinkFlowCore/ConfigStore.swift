import Foundation

public final class ConfigStore {
    public let baseDirectoryURL: URL
    public let configFileURL: URL
    public let historyFileURL: URL

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(baseDirectoryURL: URL? = nil) {
        if let baseDirectoryURL {
            self.baseDirectoryURL = baseDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.baseDirectoryURL = appSupport.appendingPathComponent(LinkFlowConstants.appName, isDirectory: true)
        }
        self.configFileURL = self.baseDirectoryURL.appendingPathComponent("config.json")
        self.historyFileURL = self.baseDirectoryURL.appendingPathComponent("history.json")

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    public func loadConfig(installedBrowsers: [InstalledBrowser]) -> AppConfig {
        if FileManager.default.fileExists(atPath: configFileURL.path),
           let data = try? Data(contentsOf: configFileURL),
           let config = try? decoder.decode(AppConfig.self, from: data) {
            return config
        }

        // 首次启动：智能选用当前已装浏览器作为默认兜底（优先 Chrome 否则 Safari）
        let preferredDefault = pickInitialDefaultBrowser(from: installedBrowsers)
        let safariTarget = installedBrowsers.first(where: { $0.bundleId == "com.apple.Safari" }).map {
            BrowserTarget(bundleId: $0.bundleId, displayName: $0.name, appPath: $0.appPath)
        } ?? .safariFallback

        // 预置一条示范规则（Codex → Safari，name 留空由左右选择器直观呈现）
        let starterRule = RoutingRule(
            name: "",
            isEnabled: true,
            sourceApps: [SourceAppMatcher(bundleId: nil, name: "Codex", appPath: nil)],
            urlMatchMode: .any,
            urlPattern: "",
            action: .openInBrowser,
            target: safariTarget
        )

        let config = AppConfig(
            defaultBrowser: preferredDefault,
            rules: [starterRule]
        )
        try? saveConfig(config)
        return config
    }

    public func saveConfig(_ config: AppConfig) throws {
        try FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
        let data = try encoder.encode(config)
        try data.write(to: configFileURL, options: .atomic)
    }

    public func loadHistory() -> [RouteLogEntry] {
        guard FileManager.default.fileExists(atPath: historyFileURL.path),
              let data = try? Data(contentsOf: historyFileURL),
              let logs = try? decoder.decode([RouteLogEntry].self, from: data)
        else {
            return []
        }
        return logs
    }

    public func saveHistory(_ history: [RouteLogEntry]) {
        try? FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
        if let data = try? encoder.encode(history) {
            try? data.write(to: historyFileURL, options: .atomic)
        }
    }

    public func exportConfig(_ config: AppConfig, to url: URL) throws {
        let data = try encoder.encode(config)
        try data.write(to: url, options: .atomic)
    }

    public func importConfig(from url: URL) throws -> AppConfig {
        let data = try Data(contentsOf: url)
        return try decoder.decode(AppConfig.self, from: data)
    }

    private func pickInitialDefaultBrowser(from browsers: [InstalledBrowser]) -> BrowserTarget {
        // 如果当前系统默认不是 LinkFlow，则尽量沿用用户原本的默认浏览器作为兜底
        let current = DefaultBrowserHelper.currentStatus()
        if !current.isLinkFlowDefault,
           let curBundle = current.currentBundleId,
           let matched = browsers.first(where: { $0.bundleId == curBundle }) {
            return BrowserTarget(bundleId: matched.bundleId, displayName: matched.name, appPath: matched.appPath)
        }
        if let chrome = browsers.first(where: { $0.bundleId == "com.google.Chrome" }) {
            return BrowserTarget(bundleId: chrome.bundleId, displayName: chrome.name, appPath: chrome.appPath)
        }
        if let first = browsers.first {
            return BrowserTarget(bundleId: first.bundleId, displayName: first.name, appPath: first.appPath)
        }
        return .safariFallback
    }
}
