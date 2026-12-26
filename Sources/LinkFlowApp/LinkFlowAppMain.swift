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

/// 叠加在菜单栏按钮上的透明交互层：左键呼出控制中心式毛玻璃面板、右键秒切暂停/恢复、拖入链接直唤 HUD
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

@MainActor
final class LinkFlowAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var appState: AppState!
    private var statusItem: NSStatusItem!
    private var statusOverlayView: StatusBarOverlayView?
    private var mainWindow: NSWindow?
    private let hudController = HUDPickerController()
    private let popoverController = StatusBarPopoverController()
    private let clipboardMonitor = ClipboardMonitor()
    private let clipboardDropBarController = ClipboardDropBarController()
    private var longPressMagnetManager: LongPressLinkMagnetManager!
    private var receivedURLOnLaunch = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        appState = AppState()
        longPressMagnetManager = LongPressLinkMagnetManager(appState: appState)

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

    func applicationDidBecomeActive(_ notification: Notification) {
        appState.refreshAccessibilityStatus()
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

    // MARK: - Status Bar Setup & Control Center Popover

    private func setupAppStateCallbacks() {
        appState.onRequestShowHUD = { [weak self] evaluation in
            guard let self else { return }
            self.popoverController.dismiss()
            self.clipboardDropBarController.dismissImmediately()
            self.longPressMagnetManager.dismissPanelIfVisible()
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
            self?.syncClipboardMonitorState()
            self?.longPressMagnetManager.syncEnabledState()
        }

        appState.updateManager.onUpdateStateChanged = { [weak self] in
            self?.refreshStatusBarAppearance()
        }

        appState.onRouteSucceeded = { [weak self] in
            self?.pulseStatusBarIcon()
        }

        appState.onInternalClipboardWrite = { [weak self] in
            self?.clipboardMonitor.markInternalCopy()
        }

        popoverController.onVisibilityChanged = { [weak self] visible in
            self?.statusItem.button?.highlight(visible)
            if visible {
                self?.clipboardDropBarController.dismissImmediately()
                self?.longPressMagnetManager.dismissPanelIfVisible()
            }
        }

        longPressMagnetManager.onActionSucceeded = { [weak self] in
            self?.pulseStatusBarIcon()
        }

        clipboardMonitor.onWebURLsCopied = { [weak self] urls in
            guard let self else { return }
            guard !self.popoverController.isShown else { return }
            let clipSource = SourceAppInfo(bundleId: nil, name: "剪贴板", appPath: nil, pid: nil, processNames: [], resolutionMethod: "clipboard-ask")
            self.clipboardDropBarController.show(
                urls: urls,
                browsers: self.appState.visibleHUDBrowsers,
                trackingConfig: self.appState.config.trackingClean,
                relativeTo: self.statusItem.button,
                onSelect: { [weak self] chosenURL, target in
                    self?.appState.openURLDirectly(chosenURL, in: target, sourceApp: clipSource)
                },
                onCleanCopy: { [weak self] cleanedURL in
                    self?.appState.copyToClipboard(cleanedURL.absoluteString)
                    self?.pulseStatusBarIcon()
                }
            )
        }

        syncClipboardMonitorState()
        longPressMagnetManager.syncEnabledState()
    }

    private func syncClipboardMonitorState() {
        clipboardMonitor.isPausedForShortcutRecording = appState.isRecordingClipboardShortcut
        if appState.config.isPaused {
            clipboardMonitor.setMode(.disabled)
            clipboardDropBarController.dismissImmediately()
            return
        }
        switch appState.config.clipboardDropBarMode {
        case .always:
            clipboardMonitor.setMode(.always)
        case .doubleHotkey:
            clipboardMonitor.setMode(.doubleHotkey(appState.config.clipboardDropBarShortcut))
        case .disabled:
            clipboardMonitor.setMode(.disabled)
            clipboardDropBarController.dismissImmediately()
        }
    }

    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "LinkFlow")
            image?.isTemplate = true
            button.image = image
            // 显式置空 toolTip，避免 macOS NSStatusBarButton 坐标漂移在桌面凭空冒出幽灵气泡
            button.toolTip = nil

            let overlay = StatusBarOverlayView(frame: button.bounds)
            overlay.autoresizingMask = [.width, .height]
            overlay.onLeftClick = { [weak self] in
                guard let self, let btn = self.statusItem.button else { return }
                self.popoverController.toggle(
                    relativeTo: btn,
                    appState: self.appState,
                    onOpenMainWindow: { [weak self] tab in
                        self?.showMainWindow(tab: tab)
                    },
                    onCheckUpdate: { [weak self] in
                        self?.showMainWindow(tab: .settings)
                        Task {
                            await self?.appState.updateManager.checkForUpdates(userInitiated: true)
                        }
                    },
                    onQuit: {
                        NSApp.terminate(nil)
                    }
                )
            }
            overlay.onRightClick = { [weak self] in
                guard let self else { return }
                self.popoverController.dismiss()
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
