import AppKit
import LinkFlowCore
import SwiftUI

/// 控制中心风格的无边框通透毛玻璃菜单栏浮窗控制器
@MainActor
final class StatusBarPopoverController {
    private var panel: KeyableHUDPanel?
    private var outsideClickMonitor: Any?
    private var keyMonitor: Any?
    private let viewModel = StatusBarPopoverViewModel()

    var isShown: Bool {
        panel?.isVisible ?? false
    }

    var onVisibilityChanged: ((Bool) -> Void)?

    func toggle(
        relativeTo button: NSStatusBarButton,
        appState: AppState,
        onOpenMainWindow: @escaping (SidebarTab?) -> Void,
        onCheckUpdate: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        if isShown {
            dismiss()
        } else {
            show(
                relativeTo: button,
                appState: appState,
                onOpenMainWindow: onOpenMainWindow,
                onCheckUpdate: onCheckUpdate,
                onQuit: onQuit
            )
        }
    }

    func show(
        relativeTo button: NSStatusBarButton,
        appState: AppState,
        onOpenMainWindow: @escaping (SidebarTab?) -> Void,
        onCheckUpdate: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        dismiss()

        appState.refreshDefaultBrowserStatus()
        viewModel.clipboardURLs = ClipboardURLParser.extractAllWebURLs(
            from: NSPasteboard.general.string(forType: .string),
            limit: 8
        )
        viewModel.clipboardIndex = 0
        viewModel.expandedHistoryId = nil
        viewModel.historyOpenInPrivate = false
        viewModel.isClipboardExpanded = false
        viewModel.clipboardOpenInPrivate = false

        let contentView = StatusBarControlCenterView(
            appState: appState,
            viewModel: viewModel,
            onDismiss: { [weak self] in self?.dismiss() },
            onOpenMainWindow: { [weak self] tab in
                self?.dismiss()
                onOpenMainWindow(tab)
            },
            onCheckUpdate: { [weak self] in
                self?.dismiss()
                onCheckUpdate()
            },
            onQuit: { [weak self] in
                self?.dismiss()
                onQuit()
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        let width: CGFloat = 312
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: 10)
        let fittingHeight = max(210, min(560, hosting.fittingSize.height))

        let popoverPanel = KeyableHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: fittingHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        popoverPanel.level = .statusBar
        popoverPanel.isOpaque = false
        popoverPanel.backgroundColor = .clear
        popoverPanel.hasShadow = true
        popoverPanel.isMovable = false
        popoverPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        popoverPanel.contentView = hosting

        positionPanel(popoverPanel, below: button)
        popoverPanel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.panel = popoverPanel
        onVisibilityChanged?(true)

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.dismiss()
            }
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                self?.dismiss()
                return nil
            }
            return event
        }
    }

    func dismiss() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if panel != nil {
            panel?.orderOut(nil)
            panel = nil
            onVisibilityChanged?(false)
        }
    }

    private func positionPanel(_ panel: NSPanel, below button: NSStatusBarButton) {
        guard let buttonWindow = button.window else {
            panel.center()
            return
        }
        let buttonRectInWindow = button.convert(button.bounds, to: nil)
        let buttonRectOnScreen = buttonWindow.convertToScreen(buttonRectInWindow)
        let screen = buttonWindow.screen ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let size = panel.frame.size
        var originX = buttonRectOnScreen.midX - size.width / 2
        originX = max(visibleFrame.minX + 10, min(originX, visibleFrame.maxX - size.width - 10))
        let originY = buttonRectOnScreen.minY - size.height - 6

        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }
}

@MainActor
final class StatusBarPopoverViewModel: ObservableObject {
    @Published var clipboardURLs: [URL] = []
    @Published var clipboardIndex: Int = 0
    @Published var expandedHistoryId: UUID?
    @Published var historyOpenInPrivate: Bool = false
    @Published var isClipboardExpanded: Bool = false
    @Published var clipboardOpenInPrivate: Bool = false

    var activeClipboardURL: URL? {
        guard !clipboardURLs.isEmpty, clipboardIndex >= 0, clipboardIndex < clipboardURLs.count else { return nil }
        return clipboardURLs[clipboardIndex]
    }

    func cycleNextClipboardURL() {
        guard clipboardURLs.count > 1 else { return }
        clipboardIndex = (clipboardIndex + 1) % clipboardURLs.count
    }
}

// MARK: - 控制中心风格毛玻璃主视图

struct StatusBarControlCenterView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var updateManager: UpdateManager
    @ObservedObject var viewModel: StatusBarPopoverViewModel
    @Environment(\.colorScheme) private var colorScheme

    let onDismiss: () -> Void
    let onOpenMainWindow: (SidebarTab?) -> Void
    let onCheckUpdate: () -> Void
    let onQuit: () -> Void

    init(
        appState: AppState,
        viewModel: StatusBarPopoverViewModel,
        onDismiss: @escaping () -> Void,
        onOpenMainWindow: @escaping (SidebarTab?) -> Void,
        onCheckUpdate: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.appState = appState
        self._updateManager = ObservedObject(wrappedValue: appState.updateManager)
        self.viewModel = viewModel
        self.onDismiss = onDismiss
        self.onOpenMainWindow = onOpenMainWindow
        self.onCheckUpdate = onCheckUpdate
        self.onQuit = onQuit
    }

    private var cardFill: Color {
        colorScheme == .light ? Color.white.opacity(0.46) : Color.primary.opacity(0.065)
    }

    private var cardStroke: Color {
        colorScheme == .light ? Color.black.opacity(0.08) : Color.primary.opacity(0.11)
    }

    private var statusDotColor: Color {
        if appState.config.isPaused { return .orange }
        if appState.config.alwaysAskWithHUD { return .purple }
        return appState.defaultBrowserStatus.isLinkFlowDefault ? .green : .secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 1. 顶部极简标题栏
            headerRow

            // 未设为默认浏览器时的极简一键提示
            if !appState.defaultBrowserStatus.isLinkFlowDefault {
                Button {
                    appState.setAsDefaultBrowser()
                    onDismiss()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.orange)
                        Text("尚未设为系统默认浏览器")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(.primary)
                        Spacer()
                        Text("一键启用")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.orange)
                            .clipShape(Capsule())
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.orange.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            // 2. 三段式控制中心模式切换（自动 / 询问 / 暂停）
            modeSegmentedControl

            // 3. 默认兜底浏览器纯图标 Dock 排（一击即换）
            defaultBrowserDockCard

            // 4. 智能剪贴板感应条（仅当剪贴板含网址时现身，支持多链接 1/2 切换与原地向左展开）
            if let clipURL = viewModel.activeClipboardURL {
                clipboardQuickCard(url: clipURL)
            }

            // 5. 最近跳转（精简 3 条，悬停/点击展开轻量行内操作）
            if !appState.history.isEmpty {
                recentHistoryCard
            }
        }
        .padding(13)
        .frame(width: 312)
        .background(
            VisualEffectBlur(material: .popover, blendingMode: .behindWindow, state: .active)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(colorScheme == .light ? Color.black.opacity(0.12) : Color.white.opacity(0.16), lineWidth: 1)
        )
    }

    // MARK: - 1. Header

    private var headerRow: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 8, height: 8)
                .shadow(color: statusDotColor.opacity(0.55), radius: 3)

            Text("LinkFlow")
                .font(.system(size: 14, weight: .bold, design: .rounded))

            if let release = updateManager.availableRelease {
                Button {
                    onOpenMainWindow(.settings)
                } label: {
                    Text("v\(release.version)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green.opacity(0.88))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("发现新版本 v\(release.version)，点击前往更新")
            }

            Spacer()

            // 主界面按钮
            Button {
                onOpenMainWindow(.rules)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary.opacity(0.82))
                    .frame(width: 26, height: 26)
                    .background(cardFill)
                    .overlay(Circle().stroke(cardStroke, lineWidth: 0.8))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("打开 LinkFlow 主界面")

            // 更多菜单按钮（普通 Button 绝对像素居中 + 点击用原生 AppKit NSMenu 弹出，杜绝 SwiftUI Menu 挤歪图标）
            Button {
                presentMoreAppKitMenu()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary.opacity(0.82))
                    .frame(width: 26, height: 26)
                    .background(cardFill)
                    .overlay(Circle().stroke(cardStroke, lineWidth: 0.8))
                    .clipShape(Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("更多选项")
        }
    }

    // MARK: - 2. Three-Way Mode Control

    private var modeSegmentedControl: some View {
        let isAuto = !appState.config.isPaused && !appState.config.alwaysAskWithHUD
        let isAsk = !appState.config.isPaused && appState.config.alwaysAskWithHUD
        let isPaused = appState.config.isPaused
        let pauseTitle: String = {
            if let remain = appState.remainingPauseMinutes {
                return "暂停 \(remain)m"
            }
            return "暂停"
        }()

        return HStack(spacing: 6) {
            modeTile(
                title: "自动",
                symbol: "arrow.triangle.branch",
                isActive: isAuto,
                activeColor: .accentColor
            ) {
                appState.setRoutingModeAuto()
            }

            modeTile(
                title: "询问",
                symbol: "rectangle.grid.3x2.fill",
                isActive: isAsk,
                activeColor: .purple
            ) {
                appState.setRoutingModeAlwaysAsk()
            }

            modeTile(
                title: pauseTitle,
                symbol: "pause.fill",
                isActive: isPaused,
                activeColor: .orange
            ) {
                if isPaused {
                    appState.resumeRouting()
                } else {
                    appState.pauseRouting(durationMinutes: nil)
                }
            }
            .contextMenu {
                Button("暂停 15 分钟（自动恢复）") { appState.pauseRouting(durationMinutes: 15) }
                Button("暂停 1 小时（自动恢复）") { appState.pauseRouting(durationMinutes: 60) }
                Button("一直暂停") { appState.pauseRouting(durationMinutes: nil) }
            }
        }
    }

    private func modeTile(
        title: String,
        symbol: String,
        isActive: Bool,
        activeColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundColor(isActive ? .white : .primary.opacity(0.82))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isActive ? activeColor.opacity(0.92) : cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isActive ? activeColor.opacity(0.25) : cardStroke, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Default Browser Pure-Icon Dock

    private var defaultBrowserDockCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("默认浏览器")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Text(appState.config.defaultBrowser.displayName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.primary.opacity(0.75))
                    .lineLimit(1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(appState.orderedBrowsers) { browser in
                        let isSelected = appState.config.defaultBrowser.bundleId == browser.bundleId
                        Button {
                            appState.setDefaultBrowser(
                                BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
                            )
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                    )
                                AppIconView(
                                    bundleId: browser.bundleId,
                                    appPath: browser.appPath,
                                    fallbackSymbol: "globe",
                                    size: 28
                                )
                            }
                            .frame(width: 46, height: 46)
                        }
                        .buttonStyle(.plain)
                        .help("设为默认兜底：\(browser.name)")
                    }
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(cardStroke, lineWidth: 1)
        )
    }

    // MARK: - 4. Smart Clipboard Quick Bar（原地向左弹簧展开全部浏览器，零跳窗零鼠标长途移动）

    private func clipboardQuickCard(url: URL) -> some View {
        let clipSource = SourceAppInfo(bundleId: nil, name: "剪贴板", appPath: nil, pid: nil, processNames: [], resolutionMethod: "clipboard")
        let cleanRes = URLCleaner.clean(url, config: appState.config.trackingClean)
        let allBrowsers = appState.orderedBrowsers
        let quickBrowsers = Array(allBrowsers.prefix(2))
        let hasPrivateBrowser = allBrowsers.contains(where: \.supportsPrivateMode)

        return HStack(spacing: 6) {
            if !viewModel.isClipboardExpanded {
                // 收起态：剪贴板图标 + 精简网址 +（多链接时 1/2 切换）+ 前 2 个常用浏览器
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.accentColor)

                    Text(compactURL(url))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(url.absoluteString)

                    if viewModel.clipboardURLs.count > 1 {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                viewModel.cycleNextClipboardURL()
                            }
                        } label: {
                            Text("\(viewModel.clipboardIndex + 1)/\(viewModel.clipboardURLs.count)")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.accentColor)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.16))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .help("剪贴板含 \(viewModel.clipboardURLs.count) 条链接，点击切换下一条")
                    }
                }
                .transition(.move(edge: .leading).combined(with: .opacity))

                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    ForEach(quickBrowsers) { browser in
                        clipboardBrowserMiniButton(browser: browser, url: url, source: clipSource, isPrivate: false)
                    }
                }
                .fixedSize()
                .transition(.opacity)
            } else {
                // 展开态：原地向左弹簧滑开全部浏览器图标 + 无痕切换 +（若有追踪参数）净化复制
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(allBrowsers) { browser in
                            let usePrivate = viewModel.clipboardOpenInPrivate && browser.supportsPrivateMode
                            clipboardBrowserMiniButton(browser: browser, url: url, source: clipSource, isPrivate: usePrivate)
                        }

                        if hasPrivateBrowser {
                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                    viewModel.clipboardOpenInPrivate.toggle()
                                }
                            } label: {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(viewModel.clipboardOpenInPrivate ? .white : .secondary)
                                    .frame(width: 26, height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(viewModel.clipboardOpenInPrivate ? Color.purple.opacity(0.88) : Color.primary.opacity(0.07))
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(viewModel.clipboardOpenInPrivate ? "无痕打开已开启" : "切换无痕打开")
                        }

                        if cleanRes.strippedCount > 0 {
                            Button {
                                appState.copyToClipboard(cleanRes.url.absoluteString)
                                onDismiss()
                            } label: {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(.green)
                                    .frame(width: 26, height: 24)
                                    .background(Color.green.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("净化 \(cleanRes.strippedCount) 个追踪参数并重新复制")
                        }
                    }
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity)
                ))
            }

            // 最右侧锚定展开/收起按钮（鼠标零位移原地操控）
            Button {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                    viewModel.isClipboardExpanded.toggle()
                    if !viewModel.isClipboardExpanded {
                        viewModel.clipboardOpenInPrivate = false
                    }
                }
            } label: {
                Image(systemName: viewModel.isClipboardExpanded ? "chevron.right" : "rectangle.grid.3x2")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(viewModel.isClipboardExpanded ? .accentColor : .primary.opacity(0.78))
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(viewModel.isClipboardExpanded ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.07))
                    )
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(viewModel.isClipboardExpanded ? "收起" : "向左展开全部浏览器与无痕选项")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.accentColor.opacity(colorScheme == .light ? 0.10 : 0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.accentColor.opacity(0.24), lineWidth: 1)
        )
        .clipped()
    }

    private func clipboardBrowserMiniButton(
        browser: InstalledBrowser,
        url: URL,
        source: SourceAppInfo,
        isPrivate: Bool
    ) -> some View {
        Button {
            let target = BrowserTarget(
                bundleId: browser.bundleId,
                displayName: browser.name,
                appPath: browser.appPath,
                openInPrivateMode: isPrivate
            )
            appState.openURLDirectly(url, in: target, sourceApp: source)
            onDismiss()
        } label: {
            AppIconView(
                bundleId: browser.bundleId,
                appPath: browser.appPath,
                fallbackSymbol: "globe",
                size: 18
            )
            .frame(width: 26, height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isPrivate ? Color.purple.opacity(0.18) : Color.primary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isPrivate ? Color.purple.opacity(0.75) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(isPrivate ? "用 \(browser.name) 无痕窗口打开" : "用 \(browser.name) 打开剪贴板链接")
    }

    // MARK: - 5. Compact Recent History (Top 3)

    private var recentHistoryCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("最近跳转")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Button {
                    onOpenMainWindow(.history)
                } label: {
                    HStack(spacing: 2) {
                        Text("全部")
                            .font(.system(size: 11, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 4) {
                ForEach(appState.history.prefix(3)) { entry in
                    recentRow(entry)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(cardStroke, lineWidth: 1)
        )
    }

    private func recentRow(_ entry: RouteLogEntry) -> some View {
        let host = URL(string: entry.finalURL)?.host ?? entry.finalURL
        let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let isExpanded = viewModel.expandedHistoryId == entry.id
        let allBrowsers = appState.orderedBrowsers
        let hasPrivateBrowser = allBrowsers.contains(where: \.supportsPrivateMode)
        let parsedURL = URL(string: entry.finalURL)
        let canAssignSourceRule = entry.sourceApp.name != "剪贴板" && entry.sourceApp.name != "拖入链接"

        return HStack(spacing: 5) {
            if !isExpanded {
                // 收起态：点击整行原地向左弹簧滑开全部浏览器重开与复制动作
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                        viewModel.expandedHistoryId = entry.id
                        viewModel.historyOpenInPrivate = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        AppIconView(
                            bundleId: entry.sourceApp.bundleId,
                            appPath: entry.sourceApp.appPath,
                            fallbackSymbol: entry.sourceApp.name == "剪贴板" ? "doc.on.clipboard" : "app.dashed",
                            fallbackName: entry.sourceApp.name,
                            size: 18
                        )

                        Text(cleanHost)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 6)

                        Image(systemName: "arrow.right")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(.secondary.opacity(0.65))

                        if let targetBid = entry.targetBundleId {
                            AppIconView(
                                bundleId: targetBid,
                                appPath: nil,
                                fallbackSymbol: "globe",
                                size: 18
                            )
                        } else {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundColor(.teal)
                                .frame(width: 18, height: 18)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transition(.move(edge: .leading).combined(with: .opacity))
            } else {
                // 展开态：原地向左弹簧滑开全部浏览器图标 + 无痕开关 + 复制链接（零弹窗遮挡）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(allBrowsers) { browser in
                            let isSameTarget = browser.bundleId == entry.targetBundleId
                            let usePrivate = viewModel.historyOpenInPrivate && browser.supportsPrivateMode

                            Button {
                                if let url = parsedURL {
                                    let target = BrowserTarget(
                                        bundleId: browser.bundleId,
                                        displayName: browser.name,
                                        appPath: browser.appPath,
                                        openInPrivateMode: usePrivate
                                    )
                                    appState.openURLDirectly(url, in: target, sourceApp: entry.sourceApp)
                                    onDismiss()
                                }
                            } label: {
                                AppIconView(
                                    bundleId: browser.bundleId,
                                    appPath: browser.appPath,
                                    fallbackSymbol: "globe",
                                    size: 17
                                )
                                .frame(width: 26, height: 24)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(
                                            usePrivate
                                                ? Color.purple.opacity(0.18)
                                                : (isSameTarget ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.07))
                                        )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(
                                            usePrivate
                                                ? Color.purple.opacity(0.75)
                                                : (isSameTarget ? Color.accentColor.opacity(0.65) : Color.clear),
                                            lineWidth: 1
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .help(
                                usePrivate
                                    ? "用 \(browser.name) 无痕窗口重开"
                                    : (isSameTarget ? "用 \(browser.name) 再次打开（右键可设为规则）" : "换用 \(browser.name) 打开（右键可设为规则）")
                            )
                            .contextMenu {
                                if browser.supportsPrivateMode, let url = parsedURL {
                                    Button("用 \(browser.name) 无痕窗口打开") {
                                        let target = BrowserTarget(
                                            bundleId: browser.bundleId,
                                            displayName: browser.name,
                                            appPath: browser.appPath,
                                            openInPrivateMode: true
                                        )
                                        appState.openURLDirectly(url, in: target, sourceApp: entry.sourceApp)
                                        onDismiss()
                                    }
                                }
                                if canAssignSourceRule {
                                    Button("将「\(entry.sourceApp.name)」默认规则设为 \(browser.name)") {
                                        let target = BrowserTarget(
                                            bundleId: browser.bundleId,
                                            displayName: browser.name,
                                            appPath: browser.appPath
                                        )
                                        appState.quickAssignRule(for: entry.sourceApp, target: target)
                                    }
                                }
                            }
                        }

                        if hasPrivateBrowser {
                            Button {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                    viewModel.historyOpenInPrivate.toggle()
                                }
                            } label: {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(viewModel.historyOpenInPrivate ? .white : .secondary)
                                    .frame(width: 25, height: 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(viewModel.historyOpenInPrivate ? Color.purple.opacity(0.88) : Color.primary.opacity(0.07))
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(viewModel.historyOpenInPrivate ? "无痕重开已开启" : "切换无痕重开")
                        }

                        Button {
                            appState.copyToClipboard(entry.finalURL)
                            onDismiss()
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10.5))
                                .foregroundColor(.primary.opacity(0.78))
                                .frame(width: 25, height: 24)
                                .background(Color.primary.opacity(0.07))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("复制链接")
                    }
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .trailing).combined(with: .opacity)
                ))

                // 最右侧锚定收起按钮（与上方剪贴板卡片展开收起手感 100% 一致）
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                        viewModel.expandedHistoryId = nil
                        viewModel.historyOpenInPrivate = false
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(.accentColor)
                        .frame(width: 24, height: 24)
                        .background(Color.accentColor.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help("收起")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isExpanded ? Color.accentColor.opacity(colorScheme == .light ? 0.08 : 0.14) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(isExpanded ? Color.accentColor.opacity(0.24) : Color.clear, lineWidth: 1)
        )
        .clipped()
        .contextMenu {
            if canAssignSourceRule {
                Menu("将「\(entry.sourceApp.name)」规则设为") {
                    ForEach(allBrowsers) { browser in
                        Button(browser.name) {
                            let target = BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
                            appState.quickAssignRule(for: entry.sourceApp, target: target)
                        }
                    }
                }
            }
            Button("复制链接") {
                appState.copyToClipboard(entry.finalURL)
                onDismiss()
            }
        }
        .help("\(entry.sourceApp.name) → \(entry.targetLabel)\n\(entry.finalURL)\n点击原地展开浏览器重开")
    }

    // MARK: - AppKit Native Context Menus (像素级视觉 + 原生菜单零妥协)

    private func presentMoreAppKitMenu() {
        let menu = NSMenu()
        menu.addItem(PopoverMenuHelper.item("暂停分流 15 分钟（自动恢复）", symbol: "timer") {
            appState.pauseRouting(durationMinutes: 15)
        })
        menu.addItem(PopoverMenuHelper.item("暂停分流 1 小时（自动恢复）", symbol: "clock") {
            appState.pauseRouting(durationMinutes: 60)
        })
        menu.addItem(.separator())
        menu.addItem(PopoverMenuHelper.item("规则测试沙盒", symbol: "flask") {
            onOpenMainWindow(.sandbox)
        })
        menu.addItem(PopoverMenuHelper.item("检查更新（当前 v\(UpdateService.currentAppVersion)）", symbol: "arrow.triangle.2.circlepath") {
            onCheckUpdate()
        })
        menu.addItem(.separator())
        menu.addItem(PopoverMenuHelper.item("退出 LinkFlow", symbol: "power") {
            onQuit()
        })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func compactURL(_ url: URL) -> String {
        var str = url.absoluteString
        if str.lowercased().hasPrefix("https://") {
            str = String(str.dropFirst("https://".count))
        } else if str.lowercased().hasPrefix("http://") {
            str = String(str.dropFirst("http://".count))
        }
        if str.lowercased().hasPrefix("www.") {
            str = String(str.dropFirst("www.".count))
        }
        if str.hasSuffix("/") { str.removeLast() }
        return str
    }
}

private final class PopoverMenuBox: NSObject {
    let handler: @MainActor () -> Void
    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }
}

@MainActor
private final class PopoverMenuHelper: NSObject {
    static let shared = PopoverMenuHelper()

    static func item(
        _ title: String,
        symbol: String? = nil,
        bundleId: String? = nil,
        appPath: String? = nil,
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(invoke(_:)), keyEquivalent: "")
        item.target = shared
        item.representedObject = PopoverMenuBox(action)
        if let bundleId, let icon = AppIconCache.icon(bundleId: bundleId, appPath: appPath) {
            let copy = icon.copy() as? NSImage
            copy?.size = NSSize(width: 16, height: 16)
            item.image = copy
        } else if let symbol {
            let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            img?.isTemplate = true
            item.image = img
        }
        return item
    }

    @objc private func invoke(_ sender: NSMenuItem) {
        if let box = sender.representedObject as? PopoverMenuBox {
            box.handler()
        }
    }
}
