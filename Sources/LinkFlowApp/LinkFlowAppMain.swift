import AppKit
import LinkFlowCore
import SwiftUI

@main
enum LinkFlowEntryPoint {
    static func main() {
        let app = NSApplication.shared
        let delegate = LinkFlowAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

/// 叠加在菜单栏按钮上的透明交互层：同时支持左键按需弹最新菜单、右键秒切暂停/恢复、以及拖入链接直唤 HUD
final class StatusBarOverlayView: NSView {
    var onLeftClick: (() -> Void)?
    var onRightClick: (() -> Void)?
    var onURLDropped: ((URL) -> Void)?
    var onDragHighlightChanged: ((Bool) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.URL, .string])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.URL, .string])
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onRightClick?()
        } else {
            onLeftClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if extractDraggedURL(from: sender.draggingPasteboard) != nil {
            onDragHighlightChanged?(true)
            return .copy
        }
        return []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragHighlightChanged?(false)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onDragHighlightChanged?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDragHighlightChanged?(false)
        guard let url = extractDraggedURL(from: sender.draggingPasteboard) else {
            return false
        }
        onURLDropped?(url)
        return true
    }

    private func extractDraggedURL(from pasteboard: NSPasteboard) -> URL? {
        if let urlStr = pasteboard.string(forType: .URL),
           let url = ClipboardURLParser.extractFirstWebURL(from: urlStr) {
            return url
        }
        if let str = pasteboard.string(forType: .string),
           let url = ClipboardURLParser.extractFirstWebURL(from: str) {
            return url
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] {
            for u in urls {
                if let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                    return u
                }
            }
        }
        return nil
    }
}

/// 菜单回调载荷封装
private final class MenuActionPayload: NSObject {
    let handler: @MainActor () -> Void
    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }
}

@MainActor
final class LinkFlowAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var appState: AppState!
    private var statusItem: NSStatusItem!
    private var statusOverlayView: StatusBarOverlayView?
    private var mainWindow: NSWindow?
    private let hudController = HUDPickerController()
    private var receivedURLOnLaunch = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        appState = AppState()

        // 尽早注册 AppleEvent 监听，确保冷启动时收到的首个链接不丢失且保留 senderPID
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBarItem()
        setupAppStateCallbacks()

        // 如果不是通过点击链接冷启动的（而是用户手动打开 LinkFlow.app），显示主界面
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            if !self.receivedURLOnLaunch {
                self.showMainWindow()
            }
        }

        // 启动后延迟 3 秒静默检查一次 GitHub 新版本（每 12 小时至多自动查一次）
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.appState.updateManager.checkAutomaticallyIfNeeded()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    /// 兼容某些直接走 NSApplication open URLs 的场景（内部带 0.6s 去重防双开）
    func application(_ application: NSApplication, open urls: [URL]) {
        receivedURLOnLaunch = true
        for url in urls {
            guard isWebURL(url) else { continue }
            appState.handleIncomingURL(url, appleEvent: nil)
        }
    }

    @objc private func handleGetURLEvent(_ event: NSAppleEventDescriptor, withReplyEvent replyEvent: NSAppleEventDescriptor) {
        receivedURLOnLaunch = true
        guard let urlString = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: urlString),
              isWebURL(url)
        else {
            return
        }
        appState.handleIncomingURL(url, appleEvent: event)
    }

    private func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https" || scheme == "linkflow"
    }

    // MARK: - Status Bar Setup & Gestures

    private func setupAppStateCallbacks() {
        appState.onRequestShowHUD = { [weak self] evaluation in
            guard let self else { return }
            self.hudController.show(
                evaluation: evaluation,
                browsers: self.appState.visibleHUDBrowsers,
                onSelect: { target in
                    self.appState.launchFromHUD(evaluation: evaluation, target: target)
                },
                onCopy: {
                    self.appState.copyFromHUD(evaluation: evaluation)
                }
            )
        }

        appState.onRequestShowWindow = { [weak self] tab in
            self?.showMainWindow(tab: tab)
        }

        appState.onMenuStateChanged = { [weak self] in
            self?.refreshStatusBarAppearance()
        }

        appState.updateManager.onUpdateStateChanged = { [weak self] in
            self?.refreshStatusBarAppearance()
        }

        appState.onRouteSucceeded = { [weak self] in
            self?.pulseStatusBarIcon()
        }
    }

    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "LinkFlow")
            image?.isTemplate = true
            button.image = image
            // 显式置空 toolTip，避免触发 macOS NSStatusBarButton 坐标漂移导致桌面凭空飘出幽灵气泡
            button.toolTip = nil

            let overlay = StatusBarOverlayView(frame: button.bounds)
            overlay.autoresizingMask = [.width, .height]
            overlay.onLeftClick = { [weak self] in
                self?.presentDynamicStatusMenu()
            }
            overlay.onRightClick = { [weak self] in
                guard let self else { return }
                self.appState.togglePaused()
                self.pulseStatusBarIcon()
            }
            overlay.onURLDropped = { [weak self] url in
                self?.appState.showHUDForManualURL(url, sourceLabel: "拖入链接")
            }
            overlay.onDragHighlightChanged = { [weak self] highlighted in
                self?.statusItem.button?.highlight(highlighted)
            }
            button.addSubview(overlay)
            self.statusOverlayView = overlay
        }
        refreshStatusBarAppearance()
    }

    private func refreshStatusBarAppearance() {
        statusItem.button?.appearsDisabled = appState.config.isPaused
    }

    /// 每次后台分流成功或右键切换状态时，轻轻脉冲闪动一下菜单栏图标作为克制反馈
    private func pulseStatusBarIcon() {
        guard let button = statusItem.button else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.14
            button.animator().alphaValue = 0.28
        }, completionHandler: {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.22
                button.animator().alphaValue = 1.0
            }
        })
    }

    private func presentDynamicStatusMenu() {
        appState.refreshDefaultBrowserStatus()
        let menu = buildDynamicStatusMenu()
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        // 关闭后立刻解绑，确保下一次左键实时重绘（剪贴板/倒计时）且右键手势始终可用
        statusItem.menu = nil
        statusItem.button?.highlight(false)
    }

    // MARK: - Rich Dynamic Status Menu

    private func buildDynamicStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // 1. 顶部实时运行状态
        let statusTitle: String
        if appState.config.isPaused {
            if let remain = appState.remainingPauseMinutes {
                statusTitle = "⏸ 分流已暂停（剩余约 \(remain) 分钟自动恢复）"
            } else {
                statusTitle = "⏸ 分流已暂停（右键图标可快速恢复）"
            }
        } else if appState.config.alwaysAskWithHUD {
            statusTitle = "◎ 询问模式（每次点击均弹出选择器）"
        } else if appState.defaultBrowserStatus.isLinkFlowDefault {
            statusTitle = "● LinkFlow 运行中（已设为默认浏览器）"
        } else {
            statusTitle = "○ 未设为系统默认浏览器（当前：\(appState.defaultBrowserStatus.currentBrowserName)）"
        }
        let statusHeader = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusHeader.isEnabled = false
        menu.addItem(statusHeader)

        if !appState.defaultBrowserStatus.isLinkFlowDefault {
            menu.addItem(makeActionItem("一键设为系统默认浏览器…", symbol: "checkmark.shield") { [weak self] in
                self?.appState.setAsDefaultBrowser()
            })
        }

        // 2. 智能剪贴板链接感应（仅当剪贴板存在 http/https 链接时自动现身）
        if let clipURL = ClipboardURLParser.extractFirstWebURL(from: NSPasteboard.general.string(forType: .string)) {
            menu.addItem(.separator())
            let host = clipURL.host ?? clipURL.absoluteString
            let clipItem = NSMenuItem(title: "打开剪贴板链接（\(host)）", action: nil, keyEquivalent: "")
            clipItem.image = smallSymbolImage("doc.on.clipboard")
            clipItem.submenu = buildClipboardSubmenu(for: clipURL)
            menu.addItem(clipItem)
        }

        menu.addItem(.separator())

        // 3. 运行模式速切（规则自动 / 每次询问 / 定时暂停 15m / 1h / 一直暂停）
        let modeSummary: String
        if appState.config.isPaused {
            if let remain = appState.remainingPauseMinutes {
                modeSummary = "暂停中（剩 \(remain)m）"
            } else {
                modeSummary = "已暂停"
            }
        } else if appState.config.alwaysAskWithHUD {
            modeSummary = "每次弹出选择器"
        } else {
            modeSummary = "规则自动分流"
        }
        let modeItem = NSMenuItem(title: "运行模式：\(modeSummary)", action: nil, keyEquivalent: "")
        modeItem.image = smallSymbolImage("dial.medium")
        modeItem.submenu = buildRoutingModeSubmenu()
        menu.addItem(modeItem)

        // 4. 默认兜底浏览器速切
        let defaultItem = NSMenuItem(title: "默认兜底：\(appState.config.defaultBrowser.summaryLabel)", action: nil, keyEquivalent: "")
        defaultItem.image = smallAppIcon(bundleId: appState.config.defaultBrowser.bundleId, appPath: appState.config.defaultBrowser.appPath)
            ?? smallSymbolImage("globe")
        defaultItem.submenu = buildDefaultBrowserSubmenu()
        menu.addItem(defaultItem)

        // 5. 快速切换规则子菜单（零开主窗秒改每条规则的目标浏览器与启用开关）
        if !appState.config.rules.isEmpty {
            let quickRulesItem = NSMenuItem(title: "快速切换规则（\(appState.config.rules.count)）", action: nil, keyEquivalent: "")
            quickRulesItem.image = smallSymbolImage("bolt.horizontal")
            quickRulesItem.submenu = buildQuickRulesSubmenu()
            menu.addItem(quickRulesItem)
        }

        // 6. 最近跳转（每条带来源图标，悬停展开：换浏览器重开 / 一键改该应用规则 / 复制）
        if !appState.history.isEmpty {
            menu.addItem(.separator())
            let recentHeader = NSMenuItem(title: "最近跳转（悬停可重开或秒改规则）", action: nil, keyEquivalent: "")
            recentHeader.isEnabled = false
            menu.addItem(recentHeader)

            for entry in appState.history.prefix(5) {
                let shortHost = URL(string: entry.finalURL)?.host ?? entry.finalURL
                let title = "\(entry.sourceApp.name) → \(entry.targetLabel)  (\(shortHost))"
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.image = smallAppIcon(bundleId: entry.sourceApp.bundleId, appPath: entry.sourceApp.appPath)
                    ?? smallSymbolImage("app.dashed")
                item.submenu = buildRecentLogSubmenu(for: entry)
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        // 7. 主界面、测试沙盒、检查更新与退出
        let openWindowItem = makeActionItem("打开 LinkFlow 主界面", keyEquivalent: ",") { [weak self] in
            self?.showMainWindow()
        }
        menu.addItem(openWindowItem)

        let sandboxItem = makeActionItem("规则测试沙盒", keyEquivalent: "t") { [weak self] in
            self?.showMainWindow(tab: .sandbox)
        }
        menu.addItem(sandboxItem)

        let updateTitle: String
        if let rel = appState.updateManager.availableRelease {
            updateTitle = "✨ 发现新版本 v\(rel.version) — 立即更新…"
        } else {
            updateTitle = "检查更新…（当前 v\(UpdateService.currentAppVersion)）"
        }
        let checkUpdateItem = makeActionItem(updateTitle, keyEquivalent: "u") { [weak self] in
            self?.showMainWindow(tab: .settings)
            Task {
                await self?.appState.updateManager.checkForUpdates(userInitiated: true)
            }
        }
        menu.addItem(checkUpdateItem)

        menu.addItem(.separator())

        let hintItem = NSMenuItem(title: "提示：右键图标秒切暂停 · 拖入网址弹选择器", action: nil, keyEquivalent: "")
        hintItem.isEnabled = false
        menu.addItem(hintItem)

        let quitItem = makeActionItem("退出 LinkFlow", keyEquivalent: "q") {
            NSApp.terminate(nil)
        }
        menu.addItem(quitItem)

        return menu
    }

    private func buildClipboardSubmenu(for clipURL: URL) -> NSMenu {
        let submenu = NSMenu()
        let clipSource = SourceAppInfo(bundleId: nil, name: "剪贴板", appPath: nil, pid: nil, processNames: [], resolutionMethod: "clipboard")

        submenu.addItem(makeActionItem("按分流规则自动打开", symbol: "arrow.triangle.branch") { [weak self] in
            self?.appState.routeURL(clipURL, sourceApp: clipSource, modifierFlags: [])
        })
        submenu.addItem(makeActionItem("弹出 HUD 选择器挑选", symbol: "rectangle.grid.3x2") { [weak self] in
            self?.appState.showHUDForManualURL(clipURL, sourceLabel: "剪贴板")
        })

        submenu.addItem(.separator())

        for browser in appState.orderedBrowsers {
            let target = BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
            let item = makeActionItem("用 \(browser.name) 打开") { [weak self] in
                self?.appState.openURLDirectly(clipURL, in: target, sourceApp: clipSource)
            }
            item.image = smallAppIcon(bundleId: browser.bundleId, appPath: browser.appPath)
            submenu.addItem(item)

            if browser.supportsPrivateMode {
                let privTarget = BrowserTarget(
                    bundleId: browser.bundleId,
                    displayName: browser.name,
                    appPath: browser.appPath,
                    openInPrivateMode: true
                )
                let privItem = makeActionItem("用 \(browser.name) 无痕窗口打开", symbol: "eye.slash") { [weak self] in
                    self?.appState.openURLDirectly(clipURL, in: privTarget, sourceApp: clipSource)
                }
                submenu.addItem(privItem)
            }
        }

        submenu.addItem(.separator())

        let cleanRes = URLCleaner.clean(clipURL, config: appState.config.trackingClean)
        if cleanRes.strippedCount > 0 {
            submenu.addItem(makeActionItem("净化 \(cleanRes.strippedCount) 个追踪参数并重新复制", symbol: "sparkles") { [weak self] in
                self?.appState.copyToClipboard(cleanRes.url.absoluteString)
                self?.pulseStatusBarIcon()
            })
        } else {
            submenu.addItem(makeActionItem("复制完整链接", symbol: "doc.on.doc") { [weak self] in
                self?.appState.copyToClipboard(clipURL.absoluteString)
            })
        }

        return submenu
    }

    private func buildRoutingModeSubmenu() -> NSMenu {
        let submenu = NSMenu()

        let autoItem = makeActionItem("规则自动分流（默认）", symbol: "arrow.triangle.branch") { [weak self] in
            self?.appState.setRoutingModeAuto()
        }
        autoItem.state = (!appState.config.isPaused && !appState.config.alwaysAskWithHUD) ? .on : .off
        submenu.addItem(autoItem)

        let askItem = makeActionItem("每次弹出选择器询问", symbol: "rectangle.grid.3x2") { [weak self] in
            self?.appState.setRoutingModeAlwaysAsk()
        }
        askItem.state = (!appState.config.isPaused && appState.config.alwaysAskWithHUD) ? .on : .off
        submenu.addItem(askItem)

        submenu.addItem(.separator())

        let p15 = makeActionItem("暂停分流 15 分钟（自动恢复）", symbol: "timer") { [weak self] in
            self?.appState.pauseRouting(durationMinutes: 15)
        }
        submenu.addItem(p15)

        let p60 = makeActionItem("暂停分流 1 小时（自动恢复）", symbol: "clock") { [weak self] in
            self?.appState.pauseRouting(durationMinutes: 60)
        }
        submenu.addItem(p60)

        let pAlways = makeActionItem("一直暂停（统一走默认兜底浏览器）", symbol: "pause.circle") { [weak self] in
            self?.appState.pauseRouting(durationMinutes: nil)
        }
        pAlways.state = (appState.config.isPaused && appState.pauseResumeDate == nil) ? .on : .off
        submenu.addItem(pAlways)

        return submenu
    }

    private func buildDefaultBrowserSubmenu() -> NSMenu {
        let submenu = NSMenu()
        for browser in appState.orderedBrowsers {
            let item = makeActionItem(browser.name) { [weak self] in
                self?.appState.setDefaultBrowser(
                    BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
                )
            }
            item.state = (browser.bundleId == appState.config.defaultBrowser.bundleId) ? .on : .off
            item.image = smallAppIcon(bundleId: browser.bundleId, appPath: browser.appPath)
            submenu.addItem(item)
        }
        return submenu
    }

    private func buildQuickRulesSubmenu() -> NSMenu {
        let submenu = NSMenu()
        for rule in appState.config.rules {
            let title = rule.isEnabled ? rule.displayTitle : "（已停用）\(rule.displayTitle)"
            let ruleItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            if let first = rule.sourceApps.first {
                ruleItem.image = smallAppIcon(bundleId: first.bundleId, appPath: first.appPath)
                    ?? smallSymbolImage("app.badge")
            } else {
                ruleItem.image = smallSymbolImage("link")
            }

            let detailMenu = NSMenu()
            let toggleItem = makeActionItem(rule.isEnabled ? "停用此规则" : "启用此规则", symbol: rule.isEnabled ? "pause.circle" : "play.circle") { [weak self] in
                self?.appState.toggleRuleEnabled(id: rule.id)
            }
            detailMenu.addItem(toggleItem)
            detailMenu.addItem(.separator())

            for browser in appState.orderedBrowsers {
                let target = BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
                let bItem = makeActionItem("改为 → \(browser.name)") { [weak self] in
                    self?.appState.setInlineRuleTarget(ruleId: rule.id, action: .openInBrowser, target: target)
                }
                bItem.state = (rule.action == .openInBrowser && rule.target.bundleId == browser.bundleId && !rule.target.openInPrivateMode) ? .on : .off
                bItem.image = smallAppIcon(bundleId: browser.bundleId, appPath: browser.appPath)
                detailMenu.addItem(bItem)
            }

            detailMenu.addItem(.separator())

            let hudItem = makeActionItem("改为 → 弹出选择器询问", symbol: "rectangle.grid.3x2") { [weak self] in
                self?.appState.setInlineRuleTarget(ruleId: rule.id, action: .askWithHUD, target: nil)
            }
            hudItem.state = (rule.action == .askWithHUD) ? .on : .off
            detailMenu.addItem(hudItem)

            let copyItem = makeActionItem("改为 → 仅复制链接", symbol: "doc.on.doc") { [weak self] in
                self?.appState.setInlineRuleTarget(ruleId: rule.id, action: .copyURL, target: nil)
            }
            copyItem.state = (rule.action == .copyURL) ? .on : .off
            detailMenu.addItem(copyItem)

            ruleItem.submenu = detailMenu
            submenu.addItem(ruleItem)
        }
        return submenu
    }

    private func buildRecentLogSubmenu(for entry: RouteLogEntry) -> NSMenu {
        let submenu = NSMenu()
        guard let url = URL(string: entry.finalURL) else { return submenu }

        let reopenHeader = NSMenuItem(title: "换浏览器重开", action: nil, keyEquivalent: "")
        reopenHeader.isEnabled = false
        submenu.addItem(reopenHeader)

        for browser in appState.orderedBrowsers {
            let isSame = (browser.bundleId == entry.targetBundleId)
            let label = isSame ? "用 \(browser.name) 再次打开" : "换用 \(browser.name) 打开"
            let target = BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
            let item = makeActionItem(label) { [weak self] in
                self?.appState.openURLDirectly(url, in: target, sourceApp: entry.sourceApp)
            }
            item.image = smallAppIcon(bundleId: browser.bundleId, appPath: browser.appPath)
            submenu.addItem(item)
        }

        submenu.addItem(.separator())

        // 一键将此来源应用的分流规则改为指定浏览器
        let assignMenuItem = NSMenuItem(title: "将「\(entry.sourceApp.name)」规则设为", action: nil, keyEquivalent: "")
        assignMenuItem.image = smallSymbolImage("arrow.triangle.branch")
        let assignSub = NSMenu()
        for browser in appState.orderedBrowsers {
            let target = BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
            let item = makeActionItem(browser.name) { [weak self] in
                self?.appState.quickAssignRule(for: entry.sourceApp, target: target)
            }
            item.image = smallAppIcon(bundleId: browser.bundleId, appPath: browser.appPath)
            assignSub.addItem(item)
        }
        assignMenuItem.submenu = assignSub
        submenu.addItem(assignMenuItem)

        submenu.addItem(.separator())

        submenu.addItem(makeActionItem("复制链接", symbol: "doc.on.doc") { [weak self] in
            self?.appState.copyToClipboard(entry.finalURL)
        })
        submenu.addItem(makeActionItem("在跳转记录中查看", symbol: "clock.arrow.circlepath") { [weak self] in
            self?.showMainWindow(tab: .history)
        })

        return submenu
    }

    // MARK: - Menu Helpers

    private func makeActionItem(
        _ title: String,
        symbol: String? = nil,
        keyEquivalent: String = "",
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(handleMenuPayload(_:)), keyEquivalent: keyEquivalent)
        item.target = self
        item.representedObject = MenuActionPayload(action)
        if let symbol {
            item.image = smallSymbolImage(symbol)
        }
        return item
    }

    @objc private func handleMenuPayload(_ sender: NSMenuItem) {
        if let payload = sender.representedObject as? MenuActionPayload {
            payload.handler()
        }
    }

    private func smallAppIcon(bundleId: String?, appPath: String?) -> NSImage? {
        guard let icon = AppIconCache.icon(bundleId: bundleId, appPath: appPath) else { return nil }
        let copy = icon.copy() as? NSImage
        copy?.size = NSSize(width: 16, height: 16)
        return copy
    }

    private func smallSymbolImage(_ name: String) -> NSImage? {
        let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        img?.isTemplate = true
        return img
    }

    // MARK: - Main Window Management

    func showMainWindow(tab: SidebarTab? = nil) {
        if let tab {
            appState.selectedTab = tab
        }
        appState.refreshDefaultBrowserStatus()

        if mainWindow == nil {
            let contentView = MainWindowView(appState: appState)
            let hosting = NSHostingController(rootView: contentView)
            hosting.sizingOptions = []
            hosting.view.wantsLayer = true
            hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
            let window = NSWindow(contentViewController: hosting)
            window.title = "LinkFlow"
            window.setContentSize(NSSize(width: 880, height: 600))
            window.minSize = NSSize(width: 620, height: 460)
            window.contentMinSize = NSSize(width: 620, height: 460)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.center()
            window.delegate = self
            window.isReleasedWhenClosed = false
            mainWindow = window
        }

        NSApp.setActivationPolicy(.regular)
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(
            width: max(620, frameSize.width),
            height: max(460, frameSize.height)
        )
    }

    func windowWillClose(_ notification: Notification) {
        // 关闭主窗口后恢复为纯菜单栏常驻模式，不占 Dock
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
