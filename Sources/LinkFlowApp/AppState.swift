import AppKit
import LinkFlowCore
import SwiftUI

enum SidebarTab: String, CaseIterable, Identifiable {
    case rules = "rules"
    case history = "history"
    case browsers = "browsers"
    case sandbox = "sandbox"
    case settings = "settings"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rules: return "分流规则"
        case .history: return "跳转记录"
        case .browsers: return "浏览器管理"
        case .sandbox: return "规则测试"
        case .settings: return "通用与净化"
        }
    }

    var systemImage: String {
        switch self {
        case .rules: return "arrow.triangle.branch"
        case .history: return "clock.arrow.circlepath"
        case .browsers: return "safari"
        case .sandbox: return "flask"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var selectedTab: SidebarTab = .rules
    @Published var config: AppConfig
    @Published var installedBrowsers: [InstalledBrowser] = []
    @Published var installedApps: [InstalledAppItem] = []
    @Published var history: [RouteLogEntry] = []
    @Published var defaultBrowserStatus: DefaultBrowserStatus
    @Published var launchAtLogin: Bool
    @Published var isAccessibilityTrusted: Bool = AccessibilityPermissionHelper.isTrusted
    @Published var isRecordingClipboardShortcut: Bool = false
    @Published var pauseResumeDate: Date?
    @Published var statusBanner: String?
    @Published var quickCreateRuleDraft: RoutingRule?
    @Published var showQuickRuleSheet: Bool = false

    // 视图局部交互状态（统一托管，避免纯 CommandLineTools 缺少 SwiftUIMacros 插件）
    @Published var rulesSearchText: String = ""
    @Published var editingRule: RoutingRule?
    @Published var isCreatingNewRule: Bool = false
    @Published var historySearchText: String = ""
    @Published var newTrackingParam: String = ""
    @Published var sandboxURLInput: String = "https://platform.openai.com/docs?utm_source=codex&fbclid=demo123"
    @Published var sandboxSelectedAppKey: String = "__manual__"
    @Published var sandboxManualSourceName: String = "Codex"
    @Published var sandboxManualProcessNames: String = "codex"
    @Published var activeRuleEditorModel: RuleEditorViewModel?
    @Published var activeSourcePopoverRuleId: UUID?
    @Published var activeTargetPopoverRuleId: UUID?
    @Published var showDefaultBrowserPopover: Bool = false
    @Published var sourcePopoverSearchText: String = ""

    let configStore: ConfigStore
    let sourceResolver: SourceAppResolver
    let updateManager: UpdateManager
    let settingsUI = SettingsUIState()

    var onRequestShowHUD: ((RouteEvaluationResult) -> Void)?
    var onRequestShowWindow: ((SidebarTab?) -> Void)?
    var onMenuStateChanged: (() -> Void)?
    var onRouteSucceeded: (() -> Void)?
    var onInternalClipboardWrite: (() -> Void)?

    private var recentEventKeys: [(key: String, date: Date)] = []
    private var pauseTimer: Timer?
    private var shortcutRecorderMonitor: Any?

    func beginRecordingClipboardShortcut() {
        stopRecordingClipboardShortcut()
        isRecordingClipboardShortcut = true
        onMenuStateChanged?()

        shortcutRecorderMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Esc 取消录制
                self.stopRecordingClipboardShortcut()
                return nil
            }
            if let recorded = ClipboardShortcutHelper.shortcut(from: event) {
                self.config.clipboardDropBarShortcut = recorded
                self.config.clipboardDropBarMode = .doubleHotkey
                self.stopRecordingClipboardShortcut()
                self.saveConfig()
                self.showBanner("已设置双击快捷键：连按两下 \(recorded.displayString)")
                return nil
            }
            NSSound.beep()
            return nil
        }
    }

    func stopRecordingClipboardShortcut() {
        if let shortcutRecorderMonitor {
            NSEvent.removeMonitor(shortcutRecorderMonitor)
            self.shortcutRecorderMonitor = nil
        }
        if isRecordingClipboardShortcut {
            isRecordingClipboardShortcut = false
            onMenuStateChanged?()
        }
    }

    init(configStore: ConfigStore = ConfigStore()) {
        self.configStore = configStore
        self.sourceResolver = SourceAppResolver()
        self.updateManager = UpdateManager()

        let browsers = BrowserScanner.scanInstalledBrowsers()
        let apps = BrowserScanner.scanInstalledApplications()
        self.installedBrowsers = browsers
        self.installedApps = apps
        var loadedConfig = configStore.loadConfig(installedBrowsers: browsers)
        var migrated = false
        for idx in loadedConfig.rules.indices {
            let n = loadedConfig.rules[idx].name
            if n.contains("→") || n.contains("->") || n.hasSuffix("链接直开客户端") {
                loadedConfig.rules[idx].name = ""
                migrated = true
            }
            // 自动补全缺失的 bundleId / appPath，确保显示真实 macOS 应用图标（如 Codex -> com.openai.codex）
            for sIdx in loadedConfig.rules[idx].sourceApps.indices {
                let matcher = loadedConfig.rules[idx].sourceApps[sIdx]
                if matcher.appPath == nil || !FileManager.default.fileExists(atPath: matcher.appPath ?? "") {
                    let targetKey = matcher.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if let matchedApp = apps.first(where: { app in
                        if let bid = matcher.bundleId, !bid.isEmpty,
                           app.bundleId?.caseInsensitiveCompare(bid) == .orderedSame {
                            return true
                        }
                        if app.name.lowercased() == targetKey {
                            return true
                        }
                        if let appBid = app.bundleId?.lowercased() {
                            let segs = appBid.split(separator: ".").map(String.init)
                            if segs.contains(targetKey) {
                                return true
                            }
                        }
                        return false
                    }) {
                        loadedConfig.rules[idx].sourceApps[sIdx].bundleId = matchedApp.bundleId
                        loadedConfig.rules[idx].sourceApps[sIdx].appPath = matchedApp.appPath
                        migrated = true
                    }
                }
            }
        }
        // 清理早期版本遗留在老 config.json 中的易误伤短参数 / 业务关键参数
        let legacyRiskyParams: Set<String> = ["s", "t", "ts", "xsec_token"]
        let filteredParams = loadedConfig.trackingClean.stripQueryParams.filter {
            !legacyRiskyParams.contains($0.lowercased())
        }
        if filteredParams.count != loadedConfig.trackingClean.stripQueryParams.count {
            loadedConfig.trackingClean.stripQueryParams = filteredParams
            migrated = true
        }
        self.config = loadedConfig
        if migrated {
            try? configStore.saveConfig(loadedConfig)
        }
        self.history = configStore.loadHistory()
        self.defaultBrowserStatus = DefaultBrowserHelper.currentStatus()
        self.launchAtLogin = DefaultBrowserHelper.isLaunchAtLoginEnabled()
    }

    // MARK: - Refresh & System State

    func refreshEnvironment() {
        installedBrowsers = BrowserScanner.scanInstalledBrowsers()
        installedApps = BrowserScanner.scanInstalledApplications()
        defaultBrowserStatus = DefaultBrowserHelper.currentStatus()
        launchAtLogin = DefaultBrowserHelper.isLaunchAtLoginEnabled()
        isAccessibilityTrusted = AccessibilityPermissionHelper.isTrusted
        onMenuStateChanged?()
    }

    func refreshDefaultBrowserStatus() {
        defaultBrowserStatus = DefaultBrowserHelper.currentStatus()
        isAccessibilityTrusted = AccessibilityPermissionHelper.isTrusted
        onMenuStateChanged?()
    }

    func refreshAccessibilityStatus() {
        isAccessibilityTrusted = AccessibilityPermissionHelper.isTrusted
        onMenuStateChanged?()
    }

    func addMagnetExcludedApp(bundleId: String) {
        let trimmed = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !config.longPressMagnet.excludedBundleIds.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            config.longPressMagnet.excludedBundleIds.append(trimmed)
            saveConfig()
        }
    }

    func removeMagnetExcludedApp(bundleId: String) {
        config.longPressMagnet.excludedBundleIds.removeAll { $0.caseInsensitiveCompare(bundleId) == .orderedSame }
        saveConfig()
    }

    func resetMagnetExcludedApps() {
        config.longPressMagnet.excludedBundleIds = LongPressMagnetConfig.defaultExcludedBundleIds
        saveConfig()
        showBanner("已恢复默认排除应用名单")
    }

    func setAsDefaultBrowser() {
        DefaultBrowserHelper.requestSetAsDefaultBrowser { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                self.showBanner("已向系统申请将 LinkFlow 设为默认浏览器")
            case .failure(let error):
                self.showBanner(error.localizedDescription)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                self.refreshDefaultBrowserStatus()
            }
        }
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        do {
            try DefaultBrowserHelper.setLaunchAtLogin(enabled)
            launchAtLogin = enabled
            showBanner(enabled ? "已开启开机自动启动" : "已关闭开机自动启动")
        } catch {
            launchAtLogin = DefaultBrowserHelper.isLaunchAtLoginEnabled()
            showBanner("设置开机自启失败：\(error.localizedDescription)")
        }
    }

    func showBanner(_ message: String) {
        statusBanner = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
            if self?.statusBanner == message {
                self?.statusBanner = nil
            }
        }
    }

    // MARK: - Persistence

    func saveConfig() {
        do {
            try configStore.saveConfig(config)
        } catch {
            showBanner("保存配置失败：\(error.localizedDescription)")
        }
        onMenuStateChanged?()
    }

    // MARK: - Rules CRUD

    func addRule(_ rule: RoutingRule) {
        config.rules.insert(rule, at: 0)
        saveConfig()
    }

    func updateRule(_ rule: RoutingRule) {
        if let idx = config.rules.firstIndex(where: { $0.id == rule.id }) {
            config.rules[idx] = rule
            saveConfig()
        }
    }

    func deleteRule(id: UUID) {
        config.rules.removeAll { $0.id == id }
        saveConfig()
    }

    func moveRules(from source: IndexSet, to destination: Int) {
        config.rules.move(fromOffsets: source, toOffset: destination)
        saveConfig()
    }

    func toggleRuleEnabled(id: UUID) {
        if let idx = config.rules.firstIndex(where: { $0.id == id }) {
            config.rules[idx].isEnabled.toggle()
            saveConfig()
        }
    }

    /// 原地新建一条空白规则并立刻弹出左侧 App 下拉框；在选定来源前先置为未启用避免误拦全部链接
    func addInlineRuleAndPromptSource() {
        refreshEnvironment()
        let alternativeTarget = pickAlternativeBrowser(from: config.defaultBrowser)
        let newRule = RoutingRule(
            name: "",
            isEnabled: false,
            sourceApps: [],
            urlMatchMode: .any,
            urlPattern: "",
            action: .openInBrowser,
            target: alternativeTarget
        )
        config.rules.insert(newRule, at: 0)
        saveConfig()
        sourcePopoverSearchText = ""
        activeSourcePopoverRuleId = newRule.id
    }

    /// 原地更新规则的来源应用（单选切换），若规则之前是未选应用的草稿则自动启用
    func setInlineRuleSourceApp(ruleId: UUID, matcher: SourceAppMatcher?) {
        guard let idx = config.rules.firstIndex(where: { $0.id == ruleId }) else { return }
        let wasEmptyDraft = config.rules[idx].sourceApps.isEmpty
            && config.rules[idx].urlMatchMode == .any
            && !config.rules[idx].isEnabled

        if let matcher {
            config.rules[idx].sourceApps = [matcher]
            if wasEmptyDraft {
                config.rules[idx].isEnabled = true
            }
        } else {
            config.rules[idx].sourceApps = []
        }
        clearStaleAutoGeneratedNameIfNeeded(at: idx)
        saveConfig()
        activeSourcePopoverRuleId = nil
        sourcePopoverSearchText = ""
    }

    /// 原地更新规则的目标浏览器与动作（无需进二级设置页，也不存在规则名过时问题）
    func setInlineRuleTarget(ruleId: UUID, action: RuleAction, target: BrowserTarget? = nil) {
        guard let idx = config.rules.firstIndex(where: { $0.id == ruleId }) else { return }
        config.rules[idx].action = action
        if let target {
            config.rules[idx].target = target
        }
        clearStaleAutoGeneratedNameIfNeeded(at: idx)
        saveConfig()
    }

    private func clearStaleAutoGeneratedNameIfNeeded(at index: Int) {
        let name = config.rules[index].name
        if name.contains("→") || name.contains("->") {
            config.rules[index].name = ""
        }
    }

    private func pickAlternativeBrowser(from currentDefault: BrowserTarget) -> BrowserTarget {
        if currentDefault.bundleId == "com.apple.Safari",
           let chrome = installedBrowsers.first(where: { $0.bundleId == "com.google.Chrome" }) {
            return BrowserTarget(bundleId: chrome.bundleId, displayName: chrome.name, appPath: chrome.appPath)
        }
        if currentDefault.bundleId != "com.apple.Safari",
           let safari = installedBrowsers.first(where: { $0.bundleId == "com.apple.Safari" }) {
            return BrowserTarget(bundleId: safari.bundleId, displayName: safari.name, appPath: safari.appPath)
        }
        if let other = orderedBrowsers.first(where: { $0.bundleId != currentDefault.bundleId }) {
            return BrowserTarget(bundleId: other.bundleId, displayName: other.name, appPath: other.appPath)
        }
        return currentDefault
    }

    func setDefaultBrowser(_ target: BrowserTarget) {
        config.defaultBrowser = target
        saveConfig()
    }

    func togglePaused() {
        if config.isPaused {
            resumeRouting()
        } else {
            pauseRouting(durationMinutes: nil)
        }
    }

    func setRoutingModeAuto() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        pauseResumeDate = nil
        config.isPaused = false
        config.alwaysAskWithHUD = false
        saveConfig()
    }

    func setRoutingModeAlwaysAsk() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        pauseResumeDate = nil
        config.isPaused = false
        config.alwaysAskWithHUD = true
        saveConfig()
    }

    func pauseRouting(durationMinutes: Int?) {
        pauseTimer?.invalidate()
        pauseTimer = nil
        config.isPaused = true
        config.alwaysAskWithHUD = false

        if let minutes = durationMinutes, minutes > 0 {
            let resumeAt = Date().addingTimeInterval(TimeInterval(minutes * 60))
            pauseResumeDate = resumeAt
            pauseTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.resumeRouting()
                }
            }
        } else {
            pauseResumeDate = nil
        }
        saveConfig()
    }

    func resumeRouting() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        pauseResumeDate = nil
        config.isPaused = false
        saveConfig()
    }

    var remainingPauseMinutes: Int? {
        guard config.isPaused, let resumeAt = pauseResumeDate else { return nil }
        let seconds = resumeAt.timeIntervalSinceNow
        guard seconds > 0 else { return nil }
        return max(1, Int(ceil(seconds / 60.0)))
    }

    /// 供菜单栏「最近跳转」一键将某个来源应用指定到目标浏览器（已有匹配单应用规则则原地更新，否则新建置顶）
    func quickAssignRule(for sourceApp: SourceAppInfo, target: BrowserTarget) {
        let existingIdx = config.rules.firstIndex { rule in
            rule.sourceApps.count == 1
                && rule.urlMatchMode == .any
                && RuleEngine.matchesSourceApp(matcher: rule.sourceApps[0], sourceApp: sourceApp)
        }
        if let idx = existingIdx {
            config.rules[idx].isEnabled = true
            config.rules[idx].action = .openInBrowser
            config.rules[idx].target = target
            clearStaleAutoGeneratedNameIfNeeded(at: idx)
            saveConfig()
            showBanner("已更新规则：\(sourceApp.name) → \(target.summaryLabel)")
        } else {
            let matcher = SourceAppMatcher(
                bundleId: sourceApp.bundleId,
                name: sourceApp.name,
                appPath: sourceApp.appPath
            )
            let newRule = RoutingRule(
                name: "",
                isEnabled: true,
                sourceApps: [matcher],
                urlMatchMode: .any,
                urlPattern: "",
                action: .openInBrowser,
                target: target
            )
            addRule(newRule)
            showBanner("已新建规则：\(sourceApp.name) → \(target.summaryLabel)")
        }
    }

    /// 供拖拽到菜单栏图标或剪贴板唤起 HUD 选择器
    func showHUDForManualURL(_ url: URL, sourceLabel: String) {
        let source = SourceAppInfo(
            bundleId: nil,
            name: sourceLabel,
            appPath: nil,
            pid: nil,
            processNames: [],
            resolutionMethod: "menubar"
        )
        let clean = URLCleaner.clean(url, config: config.trackingClean)
        let eval = RouteEvaluationResult(
            originalURL: url,
            cleanedURL: clean.url,
            strippedParamCount: clean.strippedCount,
            sourceApp: source,
            matchedRule: nil,
            action: .askWithHUD,
            targetBrowser: config.defaultBrowser
        )
        onRequestShowHUD?(eval)
    }

    /// 供菜单栏「剪贴板 / 最近跳转」直接用指定浏览器打开
    func openURLDirectly(_ url: URL, in target: BrowserTarget, sourceApp: SourceAppInfo) {
        let clean = URLCleaner.clean(url, config: config.trackingClean)
        let eval = RouteEvaluationResult(
            originalURL: url,
            cleanedURL: clean.url,
            strippedParamCount: clean.strippedCount,
            sourceApp: sourceApp,
            matchedRule: nil,
            action: .openInBrowser,
            targetBrowser: target
        )
        launchAndRecord(evaluation: eval, overrideTarget: target, viaHUD: false)
    }

    func startQuickRule(from log: RouteLogEntry) {
        let matcher = SourceAppMatcher(
            bundleId: log.sourceApp.bundleId,
            name: log.sourceApp.name,
            appPath: log.sourceApp.appPath
        )
        // 默认建议与当前打开不同的常用浏览器（例如刚用 Chrome 打开，默认推荐 Safari）
        let suggestedTarget: BrowserTarget
        if log.targetBundleId == "com.apple.Safari",
           let chrome = installedBrowsers.first(where: { $0.bundleId == "com.google.Chrome" }) {
            suggestedTarget = BrowserTarget(bundleId: chrome.bundleId, displayName: chrome.name, appPath: chrome.appPath)
        } else if let safari = installedBrowsers.first(where: { $0.bundleId == "com.apple.Safari" }) {
            suggestedTarget = BrowserTarget(bundleId: safari.bundleId, displayName: safari.name, appPath: safari.appPath)
        } else {
            suggestedTarget = config.defaultBrowser
        }

        quickCreateRuleDraft = RoutingRule(
            name: "",
            isEnabled: true,
            sourceApps: [matcher],
            urlMatchMode: .any,
            urlPattern: "",
            action: .openInBrowser,
            target: suggestedTarget
        )
        selectedTab = .rules
        addRule(quickCreateRuleDraft!)
        quickCreateRuleDraft = nil
        showBanner("已添加规则：\(log.sourceApp.name) → \(suggestedTarget.displayName)（可在右侧下拉随时改浏览器）")
    }

    // MARK: - Browser Display & Ordering

    var orderedBrowsers: [InstalledBrowser] {
        let order = config.browserOrderBundleIds
        guard !order.isEmpty else {
            return installedBrowsers
        }
        return installedBrowsers.sorted { lhs, rhs in
            let lIdx = order.firstIndex(of: lhs.bundleId) ?? Int.max
            let rIdx = order.firstIndex(of: rhs.bundleId) ?? Int.max
            if lIdx != rIdx { return lIdx < rIdx }
            let origL = installedBrowsers.firstIndex(where: { $0.bundleId == lhs.bundleId }) ?? Int.max
            let origR = installedBrowsers.firstIndex(where: { $0.bundleId == rhs.bundleId }) ?? Int.max
            return origL < origR
        }
    }

    var visibleHUDBrowsers: [InstalledBrowser] {
        let hidden = Set(config.hiddenBrowserBundleIds.map { $0.lowercased() })
        let filtered = orderedBrowsers.filter { !hidden.contains($0.bundleId.lowercased()) }
        return filtered.isEmpty ? orderedBrowsers : filtered
    }

    func isBrowserHidden(_ bundleId: String) -> Bool {
        config.hiddenBrowserBundleIds.contains { $0.caseInsensitiveCompare(bundleId) == .orderedSame }
    }

    func setBrowserHidden(_ bundleId: String, hidden: Bool) {
        config.hiddenBrowserBundleIds.removeAll { $0.caseInsensitiveCompare(bundleId) == .orderedSame }
        if hidden {
            config.hiddenBrowserBundleIds.append(bundleId)
        }
        saveConfig()
    }

    func moveBrowserOrder(from source: IndexSet, to destination: Int) {
        var ids = orderedBrowsers.map(\.bundleId)
        ids.move(fromOffsets: source, toOffset: destination)
        config.browserOrderBundleIds = ids
        saveConfig()
    }

    // MARK: - Core URL Routing Pipeline

    func handleIncomingURL(_ url: URL, appleEvent: NSAppleEventDescriptor?) {
        // 防止 AppleEvent 与 application(_:open:) 在同一次唤起中重复触发
        let now = Date()
        recentEventKeys.removeAll { now.timeIntervalSince($0.date) > 0.6 }
        let dedupKey = url.absoluteString
        if recentEventKeys.contains(where: { $0.key == dedupKey }) {
            return
        }
        recentEventKeys.append((dedupKey, now))

        // 支持 linkflow:// 自定义协议联动（Raycast / 快捷指令 / 浏览器书签）
        if let deepLink = LinkFlowDeepLink.parse(url) {
            handleDeepLink(deepLink, appleEvent: appleEvent)
            return
        }

        let sourceApp = sourceResolver.resolve(from: appleEvent)
        let modifierFlags = NSEvent.modifierFlags
        routeURL(url, sourceApp: sourceApp, modifierFlags: modifierFlags)
    }

    private func handleDeepLink(_ deepLink: LinkFlowDeepLink, appleEvent: NSAppleEventDescriptor?) {
        switch deepLink {
        case .openWindow(let tabName):
            let tab = tabName.flatMap { SidebarTab(rawValue: $0) }
            onRequestShowWindow?(tab)

        case .openURL(let targetURL, let explicitBrowser, let forceHUD, let overrideSourceName):
            let sourceApp: SourceAppInfo
            if let overrideSourceName, !overrideSourceName.isEmpty {
                sourceApp = SourceAppInfo(
                    bundleId: nil,
                    name: overrideSourceName,
                    appPath: nil,
                    pid: nil,
                    processNames: [overrideSourceName],
                    resolutionMethod: "linkflow-scheme"
                )
            } else {
                sourceApp = sourceResolver.resolve(from: appleEvent)
            }

            if let explicitBrowser, !explicitBrowser.isEmpty {
                let cleanResult = URLCleaner.clean(targetURL, config: config.trackingClean)
                let matchedBrowser = installedBrowsers.first { b in
                    b.bundleId.caseInsensitiveCompare(explicitBrowser) == .orderedSame
                        || b.name.localizedCaseInsensitiveContains(explicitBrowser)
                }
                let chosenTarget = matchedBrowser.map {
                    BrowserTarget(bundleId: $0.bundleId, displayName: $0.name, appPath: $0.appPath)
                } ?? config.defaultBrowser
                let eval = RouteEvaluationResult(
                    originalURL: targetURL,
                    cleanedURL: cleanResult.url,
                    strippedParamCount: cleanResult.strippedCount,
                    sourceApp: sourceApp,
                    matchedRule: nil,
                    action: .openInBrowser,
                    targetBrowser: chosenTarget
                )
                launchAndRecord(evaluation: eval, overrideTarget: chosenTarget, viaHUD: false)
                return
            }

            if forceHUD {
                let eval = RuleEngine.evaluate(url: targetURL, sourceApp: sourceApp, config: config)
                onRequestShowHUD?(eval)
                return
            }

            routeURL(targetURL, sourceApp: sourceApp, modifierFlags: NSEvent.modifierFlags)
        }
    }

    func routeURL(_ url: URL, sourceApp: SourceAppInfo, modifierFlags: NSEvent.ModifierFlags) {
        let evaluation = RuleEngine.evaluate(url: url, sourceApp: sourceApp, config: config)
        let forceHUD = isHUDModifierPressed(modifierFlags)

        if forceHUD || evaluation.action == .askWithHUD {
            onRequestShowHUD?(evaluation)
            return
        }

        if evaluation.action == .copyURL {
            copyToClipboard(evaluation.cleanedURL.absoluteString)
            recordLog(
                evaluation: evaluation,
                targetLabel: "已复制链接",
                targetBundleId: nil,
                viaHUD: false
            )
            return
        }

        launchAndRecord(evaluation: evaluation, overrideTarget: nil, viaHUD: false)
    }

    func launchFromHUD(evaluation: RouteEvaluationResult, target: BrowserTarget) {
        launchAndRecord(evaluation: evaluation, overrideTarget: target, viaHUD: true)
    }

    func copyFromHUD(evaluation: RouteEvaluationResult) {
        copyToClipboard(evaluation.cleanedURL.absoluteString)
        recordLog(
            evaluation: evaluation,
            targetLabel: "已复制链接",
            targetBundleId: nil,
            viaHUD: true
        )
    }

    private func launchAndRecord(
        evaluation: RouteEvaluationResult,
        overrideTarget: BrowserTarget?,
        viaHUD: Bool
    ) {
        let chosenTarget = overrideTarget ?? evaluation.targetBrowser
        do {
            try BrowserLauncher.open(url: evaluation.cleanedURL, in: chosenTarget)
            recordLog(
                evaluation: evaluation,
                targetLabel: chosenTarget.summaryLabel,
                targetBundleId: chosenTarget.bundleId,
                viaHUD: viaHUD
            )
            onRouteSucceeded?()
        } catch {
            // 若指定目标不存在，优雅降级到默认兜底浏览器或 Safari
            let fallback = chosenTarget.bundleId == config.defaultBrowser.bundleId
                ? BrowserTarget.safariFallback
                : config.defaultBrowser
            try? BrowserLauncher.open(url: evaluation.cleanedURL, in: fallback)
            recordLog(
                evaluation: evaluation,
                targetLabel: "\(fallback.summaryLabel) (降级)",
                targetBundleId: fallback.bundleId,
                viaHUD: viaHUD
            )
        }
    }

    private func recordLog(
        evaluation: RouteEvaluationResult,
        targetLabel: String,
        targetBundleId: String?,
        viaHUD: Bool
    ) {
        let entry = RouteLogEntry(
            originalURL: evaluation.originalURL.absoluteString,
            finalURL: evaluation.cleanedURL.absoluteString,
            strippedParamCount: evaluation.strippedParamCount,
            sourceApp: evaluation.sourceApp,
            matchedRuleName: evaluation.matchedRule?.displayTitle,
            targetLabel: targetLabel,
            targetBundleId: targetBundleId,
            viaHUD: viaHUD
        )
        history.insert(entry, at: 0)
        if history.count > config.maxHistoryCount {
            history.removeLast(history.count - config.maxHistoryCount)
        }
        configStore.saveHistory(history)
        onMenuStateChanged?()
    }

    func clearHistory() {
        history.removeAll()
        configStore.saveHistory(history)
        onMenuStateChanged?()
    }

    func copyToClipboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        onInternalClipboardWrite?()
    }

    private func isHUDModifierPressed(_ flags: NSEvent.ModifierFlags) -> Bool {
        switch config.hudModifierKey {
        case .option: return flags.contains(.option)
        case .command: return flags.contains(.command)
        case .control: return flags.contains(.control)
        case .shift: return flags.contains(.shift)
        case .fn: return flags.contains(.function)
        case .disabled: return false
        }
    }

    // MARK: - Presets & Import/Export

    struct NativeAppPreset: Identifiable {
        let id: String
        let appName: String
        let bundleIds: [String]
        let domains: String
        let label: String
    }

    static let nativeAppPresets: [NativeAppPreset] = [
        NativeAppPreset(id: "telegram", appName: "Telegram", bundleIds: ["ru.keepcoder.Telegram", "org.telegram.desktop"], domains: "t.me, telegram.me", label: "Telegram（t.me）"),
        NativeAppPreset(id: "notion", appName: "Notion", bundleIds: ["notion.id"], domains: "notion.so, notion.site", label: "Notion（notion.so）"),
        NativeAppPreset(id: "spotify", appName: "Spotify", bundleIds: ["com.spotify.client"], domains: "open.spotify.com", label: "Spotify（音乐链接）"),
        NativeAppPreset(id: "teams", appName: "Microsoft Teams", bundleIds: ["com.microsoft.teams2", "com.microsoft.teams"], domains: "teams.microsoft.com, teams.live.com", label: "Microsoft Teams（会议）"),
        NativeAppPreset(id: "feishu", appName: "飞书", bundleIds: ["com.electron.lark", "com.bytedance.lark"], domains: "feishu.cn, larksuite.com", label: "飞书（文档与会议）"),
        NativeAppPreset(id: "wemeet", appName: "腾讯会议", bundleIds: ["com.tencent.meeting"], domains: "meeting.tencent.com", label: "腾讯会议"),
        NativeAppPreset(id: "figma", appName: "Figma", bundleIds: ["com.figma.Desktop"], domains: "figma.com", label: "Figma（设计稿）"),
        NativeAppPreset(id: "zoom", appName: "Zoom", bundleIds: ["us.zoom.xos"], domains: "zoom.us", label: "Zoom（会议）"),
        NativeAppPreset(id: "discord", appName: "Discord", bundleIds: ["com.hnc.Discord"], domains: "discord.com, discord.gg", label: "Discord（频道与邀请）"),
        NativeAppPreset(id: "slack", appName: "Slack", bundleIds: ["com.tinyspeck.slackmacgap"], domains: "app.slack.com", label: "Slack"),
        NativeAppPreset(id: "linear", appName: "Linear", bundleIds: ["com.linear"], domains: "linear.app", label: "Linear")
    ]

    func installedURL(for preset: NativeAppPreset) -> (bundleId: String, url: URL)? {
        for bid in preset.bundleIds {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                return (bid, url)
            }
        }
        return nil
    }

    func addPresetRuleForNativeApp(_ preset: NativeAppPreset) {
        guard let found = installedURL(for: preset) else {
            showBanner("本机未检测到 \(preset.appName)")
            return
        }
        let target = BrowserTarget(
            bundleId: found.bundleId,
            displayName: preset.appName,
            appPath: found.url.path
        )
        let rule = RoutingRule(
            name: "",
            isEnabled: true,
            sourceApps: [],
            urlMatchMode: .domain,
            urlPattern: preset.domains,
            action: .openInBrowser,
            target: target
        )
        addRule(rule)
        showBanner("已添加规则：\(preset.domains) → \(preset.appName)")
    }

    func addDomainBrowserPreset(
        domains: String,
        urlMode: URLMatchMode = .domain,
        preferBundleId: String,
        openInPrivate: Bool = false
    ) {
        let browser = installedBrowsers.first(where: { $0.bundleId == preferBundleId })
            ?? (openInPrivate ? installedBrowsers.first(where: \.supportsPrivateMode) : nil)
            ?? installedBrowsers.first
        let target: BrowserTarget
        if let browser {
            target = BrowserTarget(
                bundleId: browser.bundleId,
                displayName: browser.name,
                appPath: browser.appPath,
                openInPrivateMode: openInPrivate && browser.supportsPrivateMode
            )
        } else {
            target = config.defaultBrowser
        }
        let rule = RoutingRule(
            name: "",
            isEnabled: true,
            sourceApps: [],
            urlMatchMode: urlMode,
            urlPattern: domains,
            action: .openInBrowser,
            target: target
        )
        addRule(rule)
        showBanner("已添加规则：\(domains) → \(target.summaryLabel)")
    }

    func addChatAppsAskPreset() {
        let chatCandidates: [(bundleId: String, fallbackName: String)] = [
            ("com.tencent.xinWeChat", "微信"),
            ("ru.keepcoder.Telegram", "Telegram"),
            ("com.tencent.qq", "QQ"),
            ("com.electron.lark", "飞书")
        ]
        var matchers: [SourceAppMatcher] = []
        for item in chatCandidates {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.bundleId) {
                let name = BrowserScanner.resolveDisplayName(for: url, bundle: Bundle(url: url))
                matchers.append(SourceAppMatcher(bundleId: item.bundleId, name: name, appPath: url.path))
            }
        }
        guard !matchers.isEmpty else {
            showBanner("未检测到微信 / Telegram / QQ 等聊天客户端")
            return
        }
        let rule = RoutingRule(
            name: "",
            isEnabled: true,
            sourceApps: matchers,
            urlMatchMode: .any,
            urlPattern: "",
            action: .askWithHUD,
            target: config.defaultBrowser
        )
        addRule(rule)
        showBanner("已添加规则：\(matchers.map(\.name).joined(separator: "、")) → 每次询问")
    }

    func exportConfigInteractive() {
        let panel = NSSavePanel()
        panel.title = "导出 LinkFlow 配置"
        panel.nameFieldStringValue = "linkflow-config.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try configStore.exportConfig(config, to: url)
                showBanner("配置已导出至 \(url.lastPathComponent)")
            } catch {
                showBanner("导出失败：\(error.localizedDescription)")
            }
        }
    }

    func importConfigInteractive() {
        let panel = NSOpenPanel()
        panel.title = "导入 LinkFlow 配置"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let imported = try configStore.importConfig(from: url)
                config = imported
                saveConfig()
                showBanner("已成功导入 \(imported.rules.count) 条分流规则")
            } catch {
                showBanner("导入失败：\(error.localizedDescription)")
            }
        }
    }
}
