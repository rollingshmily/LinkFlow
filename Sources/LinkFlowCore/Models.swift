import Foundation

public enum LinkFlowConstants {
    public static let bundleIdentifier = "com.linkflow.app"
    public static let appName = "LinkFlow"
    public static let launchAgentLabel = "com.linkflow.app.launcher"
}

// MARK: - Browser & Profile Models

public enum BrowserEngineFamily: String, Codable, Hashable, CaseIterable {
    case safari
    case chromium
    case firefox
    case other
}

public struct BrowserProfile: Identifiable, Codable, Hashable {
    public var id: String { directory }
    public var name: String
    public var directory: String

    public init(name: String, directory: String) {
        self.name = name
        self.directory = directory
    }
}

public struct InstalledBrowser: Identifiable, Codable, Hashable {
    public var id: String { bundleId }
    public var bundleId: String
    public var name: String
    public var appPath: String
    public var engine: BrowserEngineFamily
    public var profiles: [BrowserProfile]
    public var supportsPrivateMode: Bool

    public init(
        bundleId: String,
        name: String,
        appPath: String,
        engine: BrowserEngineFamily,
        profiles: [BrowserProfile] = [],
        supportsPrivateMode: Bool = false
    ) {
        self.bundleId = bundleId
        self.name = name
        self.appPath = appPath
        self.engine = engine
        self.profiles = profiles
        self.supportsPrivateMode = supportsPrivateMode
    }
}

public struct BrowserTarget: Codable, Hashable {
    public var bundleId: String
    public var displayName: String
    public var appPath: String?
    public var profileDirectory: String?
    public var profileName: String?
    public var openInPrivateMode: Bool

    public init(
        bundleId: String,
        displayName: String,
        appPath: String? = nil,
        profileDirectory: String? = nil,
        profileName: String? = nil,
        openInPrivateMode: Bool = false
    ) {
        self.bundleId = bundleId
        self.displayName = displayName
        self.appPath = appPath
        self.profileDirectory = profileDirectory
        self.profileName = profileName
        self.openInPrivateMode = openInPrivateMode
    }

    public var summaryLabel: String {
        var parts = [displayName]
        if let profileName, !profileName.isEmpty {
            parts.append("(\(profileName))")
        }
        if openInPrivateMode {
            parts.append("[无痕]")
        }
        return parts.joined(separator: " ")
    }

    public static let safariFallback = BrowserTarget(
        bundleId: "com.apple.Safari",
        displayName: "Safari",
        appPath: "/Applications/Safari.app"
    )
}

// MARK: - Source Application

public struct SourceAppInfo: Codable, Hashable {
    public var bundleId: String?
    public var name: String
    public var appPath: String?
    public var pid: Int32?
    public var processNames: [String]
    public var resolutionMethod: String

    public init(
        bundleId: String? = nil,
        name: String,
        appPath: String? = nil,
        pid: Int32? = nil,
        processNames: [String] = [],
        resolutionMethod: String = "unknown"
    ) {
        self.bundleId = bundleId
        self.name = name
        self.appPath = appPath
        self.pid = pid
        self.processNames = processNames
        self.resolutionMethod = resolutionMethod
    }

    public static let unknown = SourceAppInfo(
        bundleId: nil,
        name: "未知应用",
        appPath: nil,
        pid: nil,
        processNames: [],
        resolutionMethod: "fallback"
    )
}

public struct SourceAppMatcher: Identifiable, Codable, Hashable {
    public var id: UUID
    public var bundleId: String?
    public var name: String
    public var appPath: String?

    public init(id: UUID = UUID(), bundleId: String? = nil, name: String, appPath: String? = nil) {
        self.id = id
        self.bundleId = bundleId
        self.name = name
        self.appPath = appPath
    }
}

// MARK: - Routing Rules

public enum URLMatchMode: String, Codable, CaseIterable, Identifiable {
    case any = "any"
    case domain = "domain"
    case contains = "contains"
    case wildcard = "wildcard"
    case regex = "regex"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .any: return "全部链接"
        case .domain: return "域名匹配"
        case .contains: return "网址包含"
        case .wildcard: return "通配符 (*)"
        case .regex: return "正则表达式"
        }
    }

    public var placeholder: String {
        switch self {
        case .any: return "无需填写，匹配来自选定应用的所有链接"
        case .domain: return "例如：openai.com, github.com（多个用逗号分隔）"
        case .contains: return "例如：/oauth/, localhost:3000（多个用逗号分隔）"
        case .wildcard: return "例如：*.figma.com/file/*"
        case .regex: return "例如：^https?://(chat|auth)\\.openai\\.com/"
        }
    }
}

public enum RuleAction: String, Codable, CaseIterable, Identifiable {
    case openInBrowser = "openInBrowser"
    case askWithHUD = "askWithHUD"
    case copyURL = "copyURL"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .openInBrowser: return "指定浏览器打开"
        case .askWithHUD: return "弹出选择器询问"
        case .copyURL: return "仅复制链接"
        }
    }
}

public struct RoutingRule: Identifiable, Codable, Hashable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var sourceApps: [SourceAppMatcher]
    public var urlMatchMode: URLMatchMode
    public var urlPattern: String
    public var action: RuleAction
    public var target: BrowserTarget

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        sourceApps: [SourceAppMatcher] = [],
        urlMatchMode: URLMatchMode = .any,
        urlPattern: String = "",
        action: RuleAction = .openInBrowser,
        target: BrowserTarget = .safariFallback
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.sourceApps = sourceApps
        self.urlMatchMode = urlMatchMode
        self.urlPattern = urlPattern
        self.action = action
        self.target = target
    }

    public var displayTitle: String {
        let custom = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty {
            return custom
        }
        let lhs: String
        if !sourceApps.isEmpty {
            if sourceApps.count == 1 {
                lhs = sourceApps[0].name
            } else {
                lhs = "\(sourceApps[0].name) 等 \(sourceApps.count) 个应用"
            }
        } else if urlMatchMode != .any && !urlPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lhs = urlPattern
        } else {
            lhs = "任意应用"
        }

        let rhs: String
        switch action {
        case .openInBrowser: rhs = target.summaryLabel
        case .askWithHUD: rhs = "弹出选择器"
        case .copyURL: rhs = "复制链接"
        }
        return "\(lhs) → \(rhs)"
    }

    public var conditionSummary: String {
        var parts: [String] = []
        if !sourceApps.isEmpty {
            let names = sourceApps.map(\.name).joined(separator: "、")
            parts.append("来源：\(names)")
        } else {
            parts.append("来源：任意应用")
        }

        if urlMatchMode != .any && !urlPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("\(urlMatchMode.displayTitle)：\(urlPattern)")
        }
        return parts.joined(separator: "  ·  ")
    }
}

// MARK: - HUD Trigger & URL Cleaning Config

public enum HUDModifierKey: String, Codable, CaseIterable, Identifiable {
    case option = "option"
    case command = "command"
    case control = "control"
    case shift = "shift"
    case fn = "fn"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .option: return "Option (⌥)"
        case .command: return "Command (⌘)"
        case .control: return "Control (⌃)"
        case .shift: return "Shift (⇧)"
        case .fn: return "Fn (🌐)"
        case .disabled: return "关闭快捷键触发"
        }
    }
}

public struct TrackingCleanConfig: Codable, Hashable {
    public var isEnabled: Bool
    public var stripQueryParams: [String]

    public init(
        isEnabled: Bool = true,
        stripQueryParams: [String] = TrackingCleanConfig.defaultParams
    ) {
        self.isEnabled = isEnabled
        self.stripQueryParams = stripQueryParams
    }

    public static let defaultParams: [String] = [
        // 通用 / 海外广告与分析（已排除 s/t/ts 等容易与业务冲突的极短参数）
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id", "utm_name",
        "fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid", "yclid", "twclid",
        "mc_cid", "mc_eid", "_ga", "_gl", "_hsenc", "_hsmi", "hsCtaTracking",
        "igshid", "igsh", "si", "feature", "ref_src", "ref_url",
        // 国内常见追踪尾巴 (B站/小红书/知乎/淘宝/微博等)
        "spm_id_from", "from_spmid", "vd_source", "is_story_h5", "share_source",
        "share_medium", "share_plat", "share_session_id", "share_tag", "bbid",
        "xhsshare", "appuid", "apptime",
        "utm_oi", "utm_psn", "spm"
    ]
}

public enum ClipboardDropBarTriggerMode: String, Codable, CaseIterable, Identifiable {
    case always = "always"
    case doubleHotkey = "doubleHotkey"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .always: return "始终弹出"
        case .doubleHotkey: return "双击快捷键"
        case .disabled: return "关闭"
        }
    }
}

public struct ClipboardDropBarShortcut: Codable, Hashable {
    public var keyCode: UInt16
    /// 位掩码：1 = Command(⌘), 2 = Option(⌥), 4 = Control(⌃), 8 = Shift(⇧)
    public var modifierMask: UInt
    public var keyLabel: String

    public init(keyCode: UInt16, modifierMask: UInt, keyLabel: String) {
        self.keyCode = keyCode
        self.modifierMask = modifierMask
        self.keyLabel = keyLabel
    }

    public static let defaultCommandC = ClipboardDropBarShortcut(keyCode: 8, modifierMask: 1, keyLabel: "C")

    public var isDefaultCommandC: Bool {
        keyCode == 8 && modifierMask == 1
    }

    public var displayString: String {
        var result = ""
        if (modifierMask & 4) != 0 { result += "⌃" }
        if (modifierMask & 2) != 0 { result += "⌥" }
        if (modifierMask & 8) != 0 { result += "⇧" }
        if (modifierMask & 1) != 0 { result += "⌘" }
        result += keyLabel
        return result
    }
}

public struct LongPressMagnetConfig: Codable, Hashable {
    public var isEnabled: Bool
    public var holdDuration: Double
    public var triggerOnTextSelection: Bool
    public var excludedBundleIds: [String]

    public init(
        isEnabled: Bool = true,
        holdDuration: Double = 0.45,
        triggerOnTextSelection: Bool = false,
        excludedBundleIds: [String] = LongPressMagnetConfig.defaultExcludedBundleIds
    ) {
        self.isEnabled = isEnabled
        self.holdDuration = holdDuration
        self.triggerOnTextSelection = triggerOnTextSelection
        self.excludedBundleIds = excludedBundleIds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.holdDuration = try c.decodeIfPresent(Double.self, forKey: .holdDuration) ?? 0.45
        self.triggerOnTextSelection = try c.decodeIfPresent(Bool.self, forKey: .triggerOnTextSelection) ?? false
        self.excludedBundleIds = try c.decodeIfPresent([String].self, forKey: .excludedBundleIds) ?? LongPressMagnetConfig.defaultExcludedBundleIds
    }

    public static let defaultExcludedBundleIds: [String] = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.microsoft.VSCode",
        "com.todesktop.230313mzl4w4u92",
        "com.apple.dt.Xcode",
        "com.figma.Desktop",
        "com.adobe.Photoshop"
    ]
}

// MARK: - App Config & Route Logs

public struct AppConfig: Codable, Hashable {
    public var schemaVersion: Int
    public var defaultBrowser: BrowserTarget
    public var rules: [RoutingRule]
    public var isPaused: Bool
    public var alwaysAskWithHUD: Bool
    public var hudModifierKey: HUDModifierKey
    public var showHUDWhenNoRuleMatches: Bool
    public var hiddenBrowserBundleIds: [String]
    public var browserOrderBundleIds: [String]
    public var trackingClean: TrackingCleanConfig
    public var longPressMagnet: LongPressMagnetConfig
    public var clipboardDropBarMode: ClipboardDropBarTriggerMode
    public var clipboardDropBarShortcut: ClipboardDropBarShortcut
    public var showMenuBarNotifications: Bool
    public var maxHistoryCount: Int

    public init(
        schemaVersion: Int = 1,
        defaultBrowser: BrowserTarget = .safariFallback,
        rules: [RoutingRule] = [],
        isPaused: Bool = false,
        alwaysAskWithHUD: Bool = false,
        hudModifierKey: HUDModifierKey = .option,
        showHUDWhenNoRuleMatches: Bool = false,
        hiddenBrowserBundleIds: [String] = [],
        browserOrderBundleIds: [String] = [],
        trackingClean: TrackingCleanConfig = TrackingCleanConfig(),
        longPressMagnet: LongPressMagnetConfig = LongPressMagnetConfig(),
        clipboardDropBarMode: ClipboardDropBarTriggerMode = .always,
        clipboardDropBarShortcut: ClipboardDropBarShortcut = .defaultCommandC,
        showMenuBarNotifications: Bool = false,
        maxHistoryCount: Int = 200
    ) {
        self.schemaVersion = schemaVersion
        self.defaultBrowser = defaultBrowser
        self.rules = rules
        self.isPaused = isPaused
        self.alwaysAskWithHUD = alwaysAskWithHUD
        self.hudModifierKey = hudModifierKey
        self.showHUDWhenNoRuleMatches = showHUDWhenNoRuleMatches
        self.hiddenBrowserBundleIds = hiddenBrowserBundleIds
        self.browserOrderBundleIds = browserOrderBundleIds
        self.trackingClean = trackingClean
        self.longPressMagnet = longPressMagnet
        self.clipboardDropBarMode = clipboardDropBarMode
        self.clipboardDropBarShortcut = clipboardDropBarShortcut
        self.showMenuBarNotifications = showMenuBarNotifications
        self.maxHistoryCount = maxHistoryCount
    }

    /// 显式兼容解码：旧版本 config.json 缺少新增字段时平滑使用默认值，绝不丢失用户已有规则
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.defaultBrowser = try c.decodeIfPresent(BrowserTarget.self, forKey: .defaultBrowser) ?? .safariFallback
        self.rules = try c.decodeIfPresent([RoutingRule].self, forKey: .rules) ?? []
        self.isPaused = try c.decodeIfPresent(Bool.self, forKey: .isPaused) ?? false
        self.alwaysAskWithHUD = try c.decodeIfPresent(Bool.self, forKey: .alwaysAskWithHUD) ?? false
        self.hudModifierKey = try c.decodeIfPresent(HUDModifierKey.self, forKey: .hudModifierKey) ?? .option
        self.showHUDWhenNoRuleMatches = try c.decodeIfPresent(Bool.self, forKey: .showHUDWhenNoRuleMatches) ?? false
        self.hiddenBrowserBundleIds = try c.decodeIfPresent([String].self, forKey: .hiddenBrowserBundleIds) ?? []
        self.browserOrderBundleIds = try c.decodeIfPresent([String].self, forKey: .browserOrderBundleIds) ?? []
        self.trackingClean = try c.decodeIfPresent(TrackingCleanConfig.self, forKey: .trackingClean) ?? TrackingCleanConfig()
        self.longPressMagnet = try c.decodeIfPresent(LongPressMagnetConfig.self, forKey: .longPressMagnet) ?? LongPressMagnetConfig()
        self.clipboardDropBarMode = try c.decodeIfPresent(ClipboardDropBarTriggerMode.self, forKey: .clipboardDropBarMode) ?? .always
        self.clipboardDropBarShortcut = try c.decodeIfPresent(ClipboardDropBarShortcut.self, forKey: .clipboardDropBarShortcut) ?? .defaultCommandC
        self.showMenuBarNotifications = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarNotifications) ?? false
        self.maxHistoryCount = try c.decodeIfPresent(Int.self, forKey: .maxHistoryCount) ?? 200
    }
}

public struct RouteEvaluationResult: Hashable {
    public var originalURL: URL
    public var cleanedURL: URL
    public var strippedParamCount: Int
    public var sourceApp: SourceAppInfo
    public var matchedRule: RoutingRule?
    public var action: RuleAction
    public var targetBrowser: BrowserTarget

    public init(
        originalURL: URL,
        cleanedURL: URL,
        strippedParamCount: Int,
        sourceApp: SourceAppInfo,
        matchedRule: RoutingRule?,
        action: RuleAction,
        targetBrowser: BrowserTarget
    ) {
        self.originalURL = originalURL
        self.cleanedURL = cleanedURL
        self.strippedParamCount = strippedParamCount
        self.sourceApp = sourceApp
        self.matchedRule = matchedRule
        self.action = action
        self.targetBrowser = targetBrowser
    }
}

public struct RouteLogEntry: Identifiable, Codable, Hashable {
    public var id: UUID
    public var timestamp: Date
    public var originalURL: String
    public var finalURL: String
    public var strippedParamCount: Int
    public var sourceApp: SourceAppInfo
    public var matchedRuleName: String?
    public var targetLabel: String
    public var targetBundleId: String?
    public var viaHUD: Bool

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        originalURL: String,
        finalURL: String,
        strippedParamCount: Int,
        sourceApp: SourceAppInfo,
        matchedRuleName: String?,
        targetLabel: String,
        targetBundleId: String?,
        viaHUD: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.originalURL = originalURL
        self.finalURL = finalURL
        self.strippedParamCount = strippedParamCount
        self.sourceApp = sourceApp
        self.matchedRuleName = matchedRuleName
        self.targetLabel = targetLabel
        self.targetBundleId = targetBundleId
        self.viaHUD = viaHUD
    }
}
