import AppKit
import LinkFlowCore
import SwiftUI

/// 询问模式下的轻量剪贴板变化监听器：
/// 仅在 `alwaysAskWithHUD == true && !isPaused` 时开启，每 0.45s 仅比对整型 `changeCount`（零开销），
/// 检测到新复制的 http/https 链接后自动触发顶部菜单栏灵动浏览器小浮条。
@MainActor
final class ClipboardMonitor {
    private var timer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var ignoredChangeCount: Int?
    private var lastEmittedURL: String?
    private var lastEmittedDate: Date = .distantPast

    var onWebURLCopied: ((URL) -> Void)?

    func setEnabled(_ enabled: Bool) {
        if enabled {
            start()
        } else {
            stop()
        }
    }

    /// 当 LinkFlow 自己向剪贴板写入链接时调用，避免自己触发弹窗
    func markInternalCopy() {
        let current = NSPasteboard.general.changeCount
        ignoredChangeCount = current
        lastChangeCount = current
    }

    private func start() {
        guard timer == nil else { return }
        lastChangeCount = NSPasteboard.general.changeCount
        let t = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollPasteboard()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func pollPasteboard() {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count

        if ignoredChangeCount == count {
            ignoredChangeCount = nil
            return
        }

        guard let raw = pb.string(forType: .string),
              let url = ClipboardURLParser.extractFirstWebURL(from: raw)
        else {
            return
        }

        // 防止 1.5 秒内重复复制同一链接连续闪弹
        let now = Date()
        if lastEmittedURL == url.absoluteString && now.timeIntervalSince(lastEmittedDate) < 1.5 {
            return
        }
        lastEmittedURL = url.absoluteString
        lastEmittedDate = now
        onWebURLCopied?(url)
    }
}

/// 询问模式下贴在顶部菜单栏图标正下方弹出的「灵动毛玻璃小浮条」控制器
@MainActor
final class ClipboardDropBarController {
    private var panel: NonActivatingDropPanel?
    private var dismissTimer: Timer?
    private var progressTimer: Timer?
    private var outsideClickMonitor: Any?
    private let viewModel = ClipboardDropBarViewModel()

    private let autoDismissDuration: TimeInterval = 6.0
    private var remainingTime: TimeInterval = 6.0

    func show(
        url: URL,
        browsers: [InstalledBrowser],
        trackingConfig: TrackingCleanConfig,
        relativeTo button: NSStatusBarButton?,
        onSelect: @escaping (BrowserTarget) -> Void,
        onCleanCopy: @escaping (URL) -> Void
    ) {
        stopTimers()
        removeMonitors()

        let cleanRes = URLCleaner.clean(url, config: trackingConfig)
        viewModel.originalURL = url
        viewModel.cleanedURL = cleanRes.url
        viewModel.strippedCount = cleanRes.strippedCount
        viewModel.browsers = browsers
        viewModel.openInPrivate = false
        viewModel.hoveredBrowserId = nil
        viewModel.isHoveringBar = false
        viewModel.progress = 1.0
        viewModel.isVisibleAnimated = false
        remainingTime = autoDismissDuration

        let contentView = ClipboardDropBarView(
            viewModel: viewModel,
            onSelectBrowser: { [weak self] browser, profile, forcePrivate in
                let usePrivate = (forcePrivate || (self?.viewModel.openInPrivate ?? false)) && browser.supportsPrivateMode
                let target = BrowserTarget(
                    bundleId: browser.bundleId,
                    displayName: browser.name,
                    appPath: browser.appPath,
                    profileDirectory: profile?.directory,
                    profileName: profile?.name,
                    openInPrivateMode: usePrivate
                )
                self?.dismissAnimated {
                    onSelect(target)
                }
            },
            onCleanCopy: { [weak self] in
                let targetURL = cleanRes.url
                self?.dismissAnimated {
                    onCleanCopy(targetURL)
                }
            },
            onClose: { [weak self] in
                self?.dismissAnimated()
            },
            onHoverBarChanged: { [weak self] hovering in
                self?.viewModel.isHoveringBar = hovering
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        let visibleCount = max(1, min(8, browsers.count))
        // 玲珑小胶囊尺寸：5 个浏览器仅 ~218 × 72
        let width = max(176, min(360, CGFloat(visibleCount) * 36 + CGFloat(max(0, visibleCount - 1)) * 5 + 18))
        let height: CGFloat = 72

        // 若旧 panel 仍在，先直接替换掉保证流畅无闪烁
        panel?.orderOut(nil)

        let dropPanel = NonActivatingDropPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        dropPanel.level = .statusBar
        dropPanel.isOpaque = false
        dropPanel.backgroundColor = .clear
        dropPanel.hasShadow = true
        dropPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        dropPanel.contentView = hosting

        let finalOrigin = targetOrigin(panelSize: NSSize(width: width, height: height), below: button)
        // 起始位置略偏上 10pt + 透明，营造从顶部菜单栏图标下丝滑滑出的灵动观感
        dropPanel.setFrameOrigin(NSPoint(x: finalOrigin.x, y: finalOrigin.y + 10))
        dropPanel.alphaValue = 0.0
        dropPanel.orderFrontRegardless()
        self.panel = dropPanel

        // AppKit 窗口滑落 + SwiftUI 内容弹簧缩放联动
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            dropPanel.animator().setFrameOrigin(finalOrigin)
            dropPanel.animator().alphaValue = 1.0
        }
        DispatchQueue.main.async { [weak self] in
            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                self?.viewModel.isVisibleAnimated = true
            }
        }

        startAutoDismissCountdown()

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.dismissAnimated()
            }
        }
    }

    func dismissImmediately() {
        stopTimers()
        removeMonitors()
        panel?.orderOut(nil)
        panel = nil
    }

    func dismissAnimated(completion: (() -> Void)? = nil) {
        stopTimers()
        removeMonitors()
        guard let currentPanel = panel else {
            completion?()
            return
        }
        panel = nil

        withAnimation(.easeIn(duration: 0.16)) {
            viewModel.isVisibleAnimated = false
        }
        let targetOrigin = NSPoint(x: currentPanel.frame.origin.x, y: currentPanel.frame.origin.y + 8)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            currentPanel.animator().setFrameOrigin(targetOrigin)
            currentPanel.animator().alphaValue = 0.0
        }, completionHandler: {
            Task { @MainActor in
                currentPanel.orderOut(nil)
                completion?()
            }
        })
    }

    private func startAutoDismissCountdown() {
        let tick: TimeInterval = 0.05
        let t = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                // 鼠标停在浮条上时暂停倒计时，不催促用户
                if self.viewModel.isHoveringBar { return }
                self.remainingTime -= tick
                self.viewModel.progress = max(0, min(1, self.remainingTime / self.autoDismissDuration))
                if self.remainingTime <= 0 {
                    self.dismissAnimated()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        progressTimer = t
    }

    private func stopTimers() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func removeMonitors() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    private func targetOrigin(panelSize: NSSize, below button: NSStatusBarButton?) -> NSPoint {
        if let button, let buttonWindow = button.window {
            let rectInWin = button.convert(button.bounds, to: nil)
            let rectOnScreen = buttonWindow.convertToScreen(rectInWin)
            let screen = buttonWindow.screen ?? NSScreen.main
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            var x = rectOnScreen.midX - panelSize.width / 2
            x = max(visible.minX + 10, min(x, visible.maxX - panelSize.width - 10))
            let y = rectOnScreen.minY - panelSize.height - 6
            return NSPoint(x: x, y: y)
        }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: screen.midX - panelSize.width / 2, y: screen.maxY - panelSize.height - 10)
    }
}

/// 不抢夺当前 App 焦点的轻量浮动面板
final class NonActivatingDropPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ClipboardDropBarViewModel: ObservableObject {
    @Published var originalURL: URL?
    @Published var cleanedURL: URL?
    @Published var strippedCount: Int = 0
    @Published var browsers: [InstalledBrowser] = []
    @Published var openInPrivate: Bool = false
    @Published var hoveredBrowserId: String?
    @Published var isHoveringBar: Bool = false
    @Published var progress: Double = 1.0
    @Published var isVisibleAnimated: Bool = false
}

struct ClipboardDropBarView: View {
    @ObservedObject var viewModel: ClipboardDropBarViewModel
    @Environment(\.colorScheme) private var colorScheme

    let onSelectBrowser: (InstalledBrowser, BrowserProfile?, Bool) -> Void
    let onCleanCopy: () -> Void
    let onClose: () -> Void
    let onHoverBarChanged: (Bool) -> Void

    private var hasPrivateBrowser: Bool {
        viewModel.browsers.contains(where: \.supportsPrivateMode)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                // 极简精巧首行
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 9.5))
                        .foregroundColor(.purple)

                    if let url = viewModel.cleanedURL ?? viewModel.originalURL {
                        Text(compactURL(url))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(.primary.opacity(0.86))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(url.absoluteString)
                    }

                    Spacer(minLength: 3)

                    HStack(spacing: 3.5) {
                        if viewModel.strippedCount > 0 {
                            Button(action: onCleanCopy) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundColor(.green)
                                    .frame(width: 17, height: 15)
                                    .background(Color.green.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .help("净化 \(viewModel.strippedCount) 个追踪参数并重新复制")
                        }

                        if hasPrivateBrowser {
                            Button {
                                viewModel.openInPrivate.toggle()
                            } label: {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 9))
                                    .foregroundColor(viewModel.openInPrivate ? .white : .secondary)
                                    .frame(width: 17, height: 15)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(viewModel.openInPrivate ? Color.purple.opacity(0.88) : Color.primary.opacity(0.07))
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(viewModel.openInPrivate ? "无痕模式已开启" : "切换无痕打开")
                        }

                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(.secondary)
                                .frame(width: 15, height: 15)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("关闭")
                    }
                    .fixedSize()
                }

                // 玲珑纯图标浏览器排（悬停带弹簧微放大 + 柔和光晕）
                HStack(spacing: 5) {
                    ForEach(viewModel.browsers.prefix(8)) { browser in
                        let isHovered = viewModel.hoveredBrowserId == browser.bundleId
                        let isPrivate = viewModel.openInPrivate && browser.supportsPrivateMode

                        Button {
                            onSelectBrowser(browser, nil, false)
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(
                                        isHovered
                                            ? (isPrivate ? Color.purple.opacity(0.20) : Color.accentColor.opacity(0.16))
                                            : (colorScheme == .light ? Color.white.opacity(0.45) : Color.primary.opacity(0.06))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .stroke(
                                                isHovered
                                                    ? (isPrivate ? Color.purple.opacity(0.85) : Color.accentColor.opacity(0.85))
                                                    : Color.primary.opacity(0.07),
                                                lineWidth: isHovered ? 1.3 : 0.7
                                            )
                                    )

                                AppIconView(
                                    bundleId: browser.bundleId,
                                    appPath: browser.appPath,
                                    fallbackSymbol: "globe",
                                    size: 24
                                )
                                .scaleEffect(isHovered ? 1.12 : 1.0)
                                .shadow(color: .black.opacity(isHovered ? 0.22 : 0.10), radius: isHovered ? 3.5 : 1.5, y: 1)
                            }
                            .frame(width: 36, height: 36)
                            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isHovered)
                        }
                        .buttonStyle(.plain)
                        .onHover { inside in
                            viewModel.hoveredBrowserId = inside ? browser.bundleId : (viewModel.hoveredBrowserId == browser.bundleId ? nil : viewModel.hoveredBrowserId)
                        }
                        .help(browser.profiles.count > 1 ? "\(browser.name)（右键选账号）" : "用 \(browser.name) 打开")
                        .contextMenu {
                            if browser.profiles.count > 1 {
                                ForEach(browser.profiles) { profile in
                                    Button("用配置「\(profile.name)」打开") {
                                        onSelectBrowser(browser, profile, false)
                                    }
                                }
                            }
                            if browser.supportsPrivateMode {
                                Button("用无痕窗口打开") {
                                    onSelectBrowser(browser, nil, true)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 9)
            .padding(.top, 7)
            .padding(.bottom, 6)

            // 底部 2px 极细自动收起进度微光条
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.primary.opacity(0.06)
                    LinearGradient(
                        colors: [Color.purple.opacity(0.75), Color.accentColor.opacity(0.85)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: max(0, geo.size.width * viewModel.progress))
                }
            }
            .frame(height: 2)
        }
        .background(
            VisualEffectBlur(material: .popover, blendingMode: .behindWindow, state: .active)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(colorScheme == .light ? Color.black.opacity(0.11) : Color.white.opacity(0.16), lineWidth: 1)
        )
        .scaleEffect(viewModel.isVisibleAnimated ? 1.0 : 0.94, anchor: .top)
        .onHover { hovering in
            onHoverBarChanged(hovering)
        }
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
