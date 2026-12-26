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

@MainActor
final class LinkFlowAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var appState: AppState!
    private var statusItem: NSStatusItem!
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

    // MARK: - Status Bar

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
            self?.rebuildStatusMenu()
        }

        appState.updateManager.onUpdateStateChanged = { [weak self] in
            self?.rebuildStatusMenu()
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
        }
        rebuildStatusMenu()
    }

    private func rebuildStatusMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // 标题与状态
        let statusTitle: String
        if appState.config.isPaused {
            statusTitle = "⏸ 分流已暂停（统一走 \(appState.config.defaultBrowser.displayName)）"
        } else if appState.defaultBrowserStatus.isLinkFlowDefault {
            statusTitle = "● LinkFlow 运行中（已设为默认浏览器）"
        } else {
            statusTitle = "○ 未设为系统默认浏览器（当前：\(appState.defaultBrowserStatus.currentBrowserName)）"
        }
        let statusHeader = NSMenuItem(title: statusTitle, action: nil, keyEquivalent: "")
        statusHeader.isEnabled = false
        menu.addItem(statusHeader)

        if !appState.defaultBrowserStatus.isLinkFlowDefault {
            let setDefaultItem = NSMenuItem(title: "一键设为系统默认浏览器…", action: #selector(menuSetAsDefault), keyEquivalent: "")
            setDefaultItem.target = self
            menu.addItem(setDefaultItem)
        }

        menu.addItem(.separator())

        let openWindowItem = NSMenuItem(title: "打开 LinkFlow 主界面", action: #selector(menuOpenMainWindow), keyEquivalent: ",")
        openWindowItem.target = self
        menu.addItem(openWindowItem)

        let sandboxItem = NSMenuItem(title: "规则测试沙盒", action: #selector(menuOpenSandbox), keyEquivalent: "t")
        sandboxItem.target = self
        menu.addItem(sandboxItem)

        let pauseTitle = appState.config.isPaused ? "恢复自动分流" : "暂时暂停分流"
        let pauseItem = NSMenuItem(title: pauseTitle, action: #selector(menuTogglePause), keyEquivalent: "p")
        pauseItem.target = self
        menu.addItem(pauseItem)

        // 快速切换默认兜底浏览器子菜单
        let defaultSubmenuItem = NSMenuItem(title: "默认兜底：\(appState.config.defaultBrowser.displayName)", action: nil, keyEquivalent: "")
        let defaultSubmenu = NSMenu()
        for browser in appState.orderedBrowsers {
            let item = NSMenuItem(title: browser.name, action: #selector(menuSelectDefaultBrowser(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = browser.bundleId
            if browser.bundleId == appState.config.defaultBrowser.bundleId {
                item.state = .on
            }
            if let icon = AppIconCache.icon(bundleId: browser.bundleId, appPath: browser.appPath) {
                let smallIcon = icon.copy() as? NSImage
                smallIcon?.size = NSSize(width: 16, height: 16)
                item.image = smallIcon
            }
            defaultSubmenu.addItem(item)
        }
        defaultSubmenuItem.submenu = defaultSubmenu
        menu.addItem(defaultSubmenuItem)

        // 最近跳转记录（最多显示 5 条）
        if !appState.history.isEmpty {
            menu.addItem(.separator())
            let recentHeader = NSMenuItem(title: "最近跳转", action: nil, keyEquivalent: "")
            recentHeader.isEnabled = false
            menu.addItem(recentHeader)

            for entry in appState.history.prefix(5) {
                let shortHost = URL(string: entry.finalURL)?.host ?? entry.finalURL
                let title = "\(entry.sourceApp.name) → \(entry.targetLabel)  (\(shortHost))"
                let item = NSMenuItem(title: title, action: #selector(menuOpenHistoryTab), keyEquivalent: "")
                item.target = self
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())

        let updateTitle: String
        if let rel = appState.updateManager.availableRelease {
            updateTitle = "✨ 发现新版本 v\(rel.version) — 立即更新…"
        } else {
            updateTitle = "检查更新…（当前 v\(UpdateService.currentAppVersion)）"
        }
        let checkUpdateItem = NSMenuItem(title: updateTitle, action: #selector(menuCheckForUpdates), keyEquivalent: "u")
        checkUpdateItem.target = self
        menu.addItem(checkUpdateItem)

        let quitItem = NSMenuItem(title: "退出 LinkFlow", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu

        // 暂停时菜单栏图标略微半透明提示
        statusItem.button?.appearsDisabled = appState.config.isPaused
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

    // MARK: - Menu Actions

    @objc private func menuOpenMainWindow() {
        showMainWindow()
    }

    @objc private func menuOpenSandbox() {
        showMainWindow(tab: .sandbox)
    }

    @objc private func menuOpenHistoryTab() {
        showMainWindow(tab: .history)
    }

    @objc private func menuSetAsDefault() {
        appState.setAsDefaultBrowser()
    }

    @objc private func menuTogglePause() {
        appState.togglePaused()
    }

    @objc private func menuSelectDefaultBrowser(_ sender: NSMenuItem) {
        guard let bundleId = sender.representedObject as? String,
              let browser = appState.installedBrowsers.first(where: { $0.bundleId == bundleId })
        else { return }
        appState.setDefaultBrowser(
            BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
        )
    }

    @objc private func menuCheckForUpdates() {
        showMainWindow(tab: .settings)
        Task {
            await appState.updateManager.checkForUpdates(userInitiated: true)
        }
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
