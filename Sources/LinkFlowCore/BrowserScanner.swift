import AppKit
import Foundation

public struct InstalledAppItem: Identifiable, Hashable {
    public var id: String { bundleId ?? appPath }
    public var bundleId: String?
    public var name: String
    public var appPath: String
    public var isRunning: Bool

    public init(bundleId: String?, name: String, appPath: String, isRunning: Bool = false) {
        self.bundleId = bundleId
        self.name = name
        self.appPath = appPath
        self.isRunning = isRunning
    }
}

public enum BrowserScanner {
    /// Chromium 家族应用支撑目录映射，用于读取 Local State 中的 Profile 列表
    private static let chromiumUserDataDirs: [String: String] = [
        "com.google.Chrome": "Google/Chrome",
        "com.google.Chrome.beta": "Google/Chrome Beta",
        "com.google.Chrome.canary": "Google/Chrome Canary",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.microsoft.edgemac.Beta": "Microsoft Edge Beta",
        "com.brave.Browser": "BraveSoftware/Brave-Browser",
        "com.brave.Browser.beta": "BraveSoftware/Brave-Browser-Beta",
        "com.vivaldi.Vivaldi": "Vivaldi",
        "org.chromium.Chromium": "Chromium",
        "com.operasoftware.Opera": "com.operasoftware.Opera",
        "company.thebrowser.Browser": "Arc/User Data"
    ]

    private static let firefoxProfileDirs: [String: String] = [
        "org.mozilla.firefox": "Firefox",
        "org.mozilla.firefoxdeveloperedition": "Firefox",
        "org.mozilla.nightly": "Firefox",
        "app.zen-browser.zen": "zen",
        "org.mozilla.floorp": "Floorp"
    ]

    /// 常见浏览器排序优先级（仅作初次展示排序，用户可随时调整）
    private static let preferredOrder: [String] = [
        "com.apple.Safari",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "org.mozilla.firefox",
        "app.zen-browser.zen",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "org.chromium.Chromium"
    ]

    public static func scanInstalledBrowsers() -> [InstalledBrowser] {
        guard let testURL = URL(string: "https://example.com") else { return [] }
        let appURLs = NSWorkspace.shared.urlsForApplications(toOpen: testURL)

        var seenBundleIds: Set<String> = []
        var browsers: [InstalledBrowser] = []

        for appURL in appURLs {
            // 排除藏在隐藏目录（如 .jxbrowser）或嵌套在其他 .app 内部的子引擎
            let pathComps = appURL.pathComponents
            if pathComps.contains(where: { $0.hasPrefix(".") && $0 != "." && $0 != ".." }) {
                continue
            }
            let parentComps = pathComps.dropLast()
            if parentComps.contains(where: { $0.hasSuffix(".app") }) {
                continue
            }

            let bundle = Bundle(url: appURL)
            guard let bundleId = bundle?.bundleIdentifier,
                  !bundleId.isEmpty,
                  bundleId.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) != .orderedSame,
                  !seenBundleIds.contains(bundleId.lowercased())
            else {
                continue
            }

            // 排除非浏览器的系统辅助器或代理应用（如果有明显误报可过滤）
            seenBundleIds.insert(bundleId.lowercased())

            let displayName = resolveDisplayName(for: appURL, bundle: bundle)
            let engine = detectEngine(bundleId: bundleId)
            let profiles = scanProfiles(bundleId: bundleId, engine: engine)
            let supportsPrivate = (engine == .chromium || engine == .firefox)

            browsers.append(
                InstalledBrowser(
                    bundleId: bundleId,
                    name: displayName,
                    appPath: appURL.path,
                    engine: engine,
                    profiles: profiles,
                    supportsPrivateMode: supportsPrivate
                )
            )
        }

        // 确保 Safari 始终在列表中
        if !browsers.contains(where: { $0.bundleId == "com.apple.Safari" }),
           FileManager.default.fileExists(atPath: "/Applications/Safari.app") {
            browsers.append(
                InstalledBrowser(
                    bundleId: "com.apple.Safari",
                    name: "Safari",
                    appPath: "/Applications/Safari.app",
                    engine: .safari,
                    profiles: [],
                    supportsPrivateMode: false
                )
            )
        }

        browsers.sort { lhs, rhs in
            let lIdx = preferredOrder.firstIndex(of: lhs.bundleId) ?? Int.max
            let rIdx = preferredOrder.firstIndex(of: rhs.bundleId) ?? Int.max
            if lIdx != rIdx { return lIdx < rIdx }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }

        return browsers
    }

    public static func scanInstalledApplications() -> [InstalledAppItem] {
        let runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
        let runningBundleIds = Set(runningApps.compactMap { $0.bundleIdentifier?.lowercased() })

        var itemsByKey: [String: InstalledAppItem] = [:]

        // 1. 加入正在运行的所有前台常规应用
        for app in runningApps {
            guard let appURL = app.bundleURL else { continue }
            let bundleId = app.bundleIdentifier
            if bundleId?.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) == .orderedSame {
                continue
            }
            let name = app.localizedName ?? resolveDisplayName(for: appURL, bundle: Bundle(url: appURL))
            let key = (bundleId ?? appURL.path).lowercased()
            itemsByKey[key] = InstalledAppItem(
                bundleId: bundleId,
                name: name,
                appPath: appURL.path,
                isRunning: true
            )
        }

        // 2. 扫描常见应用目录
        let searchRoots = [
            "/Applications",
            "/System/Applications",
            "/System/Applications/Utilities",
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
        ]

        let fm = FileManager.default
        for root in searchRoots {
            guard let entries = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for entry in entries {
                guard entry.hasSuffix(".app") else { continue }
                let fullPath = (root as NSString).appendingPathComponent(entry)
                let appURL = URL(fileURLWithPath: fullPath)
                let bundle = Bundle(url: appURL)
                let bundleId = bundle?.bundleIdentifier
                if bundleId?.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) == .orderedSame {
                    continue
                }
                let key = (bundleId ?? fullPath).lowercased()
                let isRunning = bundleId.map { runningBundleIds.contains($0.lowercased()) } ?? false
                if itemsByKey[key] == nil {
                    let name = resolveDisplayName(for: appURL, bundle: bundle)
                    itemsByKey[key] = InstalledAppItem(
                        bundleId: bundleId,
                        name: name,
                        appPath: fullPath,
                        isRunning: isRunning
                    )
                }
            }
        }

        return itemsByKey.values.sorted { lhs, rhs in
            if lhs.isRunning != rhs.isRunning {
                return lhs.isRunning && !rhs.isRunning
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public static func detectEngine(bundleId: String) -> BrowserEngineFamily {
        let lower = bundleId.lowercased()
        if lower == "com.apple.safari" || lower.hasPrefix("com.apple.safari.") {
            return .safari
        }
        if chromiumUserDataDirs.keys.contains(where: { $0.lowercased() == lower })
            || lower.contains("chrome")
            || lower.contains("chromium")
            || lower.contains("brave")
            || lower.contains("edgemac")
            || lower.contains("vivaldi")
            || lower.contains("opera") {
            return .chromium
        }
        if firefoxProfileDirs.keys.contains(where: { $0.lowercased() == lower })
            || lower.contains("firefox")
            || lower.contains("zen-browser")
            || lower.contains("floorp")
            || lower.contains("waterfox") {
            return .firefox
        }
        return .other
    }

    public static func resolveDisplayName(for appURL: URL, bundle: Bundle?) -> String {
        if let display = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
           !display.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return display
        }
        if let name = bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String,
           !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return appURL.deletingPathExtension().lastPathComponent
    }

    // MARK: - Profile Parsers

    private static func scanProfiles(bundleId: String, engine: BrowserEngineFamily) -> [BrowserProfile] {
        switch engine {
        case .chromium:
            return scanChromiumProfiles(bundleId: bundleId)
        case .firefox:
            return scanFirefoxProfiles(bundleId: bundleId)
        case .safari, .other:
            return []
        }
    }

    private static func scanChromiumProfiles(bundleId: String) -> [BrowserProfile] {
        guard let relDir = chromiumUserDataDirs.first(where: { $0.key.caseInsensitiveCompare(bundleId) == .orderedSame })?.value else {
            return []
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let localStateURL = appSupport?
            .appendingPathComponent(relDir)
            .appendingPathComponent("Local State"),
              let data = try? Data(contentsOf: localStateURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profileDict = json["profile"] as? [String: Any],
              let infoCache = profileDict["info_cache"] as? [String: Any]
        else {
            return []
        }

        var profiles: [BrowserProfile] = []
        for (directory, value) in infoCache {
            guard let meta = value as? [String: Any] else { continue }
            let gaiaName = (meta["gaia_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let userName = (meta["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName: String
            if let userName, !userName.isEmpty {
                if let gaiaName, !gaiaName.isEmpty, gaiaName != userName {
                    displayName = "\(userName) (\(gaiaName))"
                } else {
                    displayName = userName
                }
            } else if let gaiaName, !gaiaName.isEmpty {
                displayName = gaiaName
            } else {
                displayName = directory
            }
            profiles.append(BrowserProfile(name: displayName, directory: directory))
        }

        profiles.sort { lhs, rhs in
            if lhs.directory == "Default" { return true }
            if rhs.directory == "Default" { return false }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        return profiles
    }

    private static func scanFirefoxProfiles(bundleId: String) -> [BrowserProfile] {
        guard let relDir = firefoxProfileDirs.first(where: { $0.key.caseInsensitiveCompare(bundleId) == .orderedSame })?.value,
              let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else {
            return []
        }
        let iniURL = appSupport.appendingPathComponent(relDir).appendingPathComponent("profiles.ini")
        guard let content = try? String(contentsOf: iniURL, encoding: .utf8) else { return [] }

        var profiles: [BrowserProfile] = []
        var currentName: String?
        var inProfileSection = false

        for rawLine in content.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("[") && line.hasSuffix("]") {
                if inProfileSection, let name = currentName {
                    profiles.append(BrowserProfile(name: name, directory: name))
                }
                inProfileSection = line.lowercased().hasPrefix("[profile")
                currentName = nil
            } else if inProfileSection, line.hasPrefix("Name=") {
                currentName = String(line.dropFirst("Name=".count))
            }
        }
        if inProfileSection, let name = currentName {
            profiles.append(BrowserProfile(name: name, directory: name))
        }
        return profiles
    }
}
