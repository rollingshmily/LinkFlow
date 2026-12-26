import AppKit
import LinkFlowCore
import SwiftUI

/// 轻量剪贴板变化与双击自定义快捷键监听器：
/// - `always`：每次复制含链接文本即滑落顶部灵动浮条（全局接管 / 询问模式均生效）；
/// - `doubleHotkey(shortcut)`：平时单次复制安静不打扰，快速连按两下自定义快捷键（默认 ⌘C）即唤出顶部多链接浮条；
///   - 默认 ⌘C 同时采用 0.10s 高频整型轮询（零权限）+ 纯只读按键双击检测（毫秒级不漏检）；
///   - 其他自定义快捷键通过纯只读全局按键双击触发，直接读取剪贴板（若剪贴板为空则顺带尝试读取当前选中文本）。
@MainActor
final class ClipboardMonitor {
    enum Mode: Equatable {
        case disabled
        case always
        case doubleHotkey(ClipboardDropBarShortcut)
    }

    private var mode: Mode = .disabled
    private var timer: Timer?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var ignoredChangeCount: Int?

    // 用于去重（防短时间重复闪弹）与双击判定
    private var lastEmittedSignature: String?
    private var lastEmittedDate: Date = .distantPast
    private var lastAutoCopySignature: String?
    private var lastAutoCopyDate: Date = .distantPast
    private var lastHotkeyTapDate: Date = .distantPast

    /// 当设置页正在录制新快捷键时置为 true，防止录制过程误触发浮条
    var isPausedForShortcutRecording: Bool = false
    var onWebURLsCopied: (([URL]) -> Void)?

    func setMode(_ newMode: Mode) {
        guard mode != newMode else { return }
        mode = newMode
        stopAll()

        switch newMode {
        case .disabled:
            break
        case .always:
            startPasteboardPolling(interval: 0.25)
        case .doubleHotkey(let shortcut):
            startKeyMonitors()
            if shortcut.isDefaultCommandC {
                // 0.10s 轻量整型轮询，确保即便未授辅助功能权限，极速连按两下 ⌘C 也不漏检
                startPasteboardPolling(interval: 0.10)
            }
        }
    }

    /// 当 LinkFlow 自己向剪贴板写入链接时调用，避免自己触发弹窗
    func markInternalCopy() {
        let current = NSPasteboard.general.changeCount
        ignoredChangeCount = current
        lastChangeCount = current
    }

    private func startPasteboardPolling(interval: TimeInterval) {
        lastChangeCount = NSPasteboard.general.changeCount
        let t = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollPasteboard()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func startKeyMonitors() {
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleKeyDown(event)
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                self?.handleKeyDown(event)
            }
            return event
        }
    }

    private func stopAll() {
        timer?.invalidate()
        timer = nil
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        lastAutoCopySignature = nil
        lastHotkeyTapDate = .distantPast
    }

    private func handleKeyDown(_ event: NSEvent) {
        guard !isPausedForShortcutRecording, !event.isARepeat else { return }
        guard case .doubleHotkey(let shortcut) = mode else { return }

        let mask = ClipboardShortcutHelper.modifierMask(from: event.modifierFlags)
        guard event.keyCode == shortcut.keyCode && mask == shortcut.modifierMask else {
            return
        }

        let now = Date()
        if now.timeIntervalSince(lastHotkeyTapDate) <= 0.58 {
            lastHotkeyTapDate = .distantPast
            // 略微延迟 0.08s，等待第二次 ⌘C 将文本写入剪贴板
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.emitFromCurrentClipboardOrSelection()
            }
        } else {
            lastHotkeyTapDate = now
        }
    }

    private func emitFromCurrentClipboardOrSelection() {
        let pb = NSPasteboard.general
        if let raw = pb.string(forType: .string) {
            let urls = ClipboardURLParser.extractAllWebURLs(from: raw, limit: 8)
            if !urls.isEmpty {
                emitIfNotDuplicate(urls, dedupWindow: 0.9)
                return
            }
        }

        // 若自定义的是非 ⌘C 快捷键且剪贴板当前没有链接，顺带尝试读取无障碍当前选中文本
        if let extracted = AXLinkMagnetExtractor.extractLinksFromCurrentSelection(
            nearCocoaPoint: NSEvent.mouseLocation,
            excludedBundleIds: []
        ) {
            emitIfNotDuplicate(extracted.urls, dedupWindow: 0.9)
        }
    }

    private func pollPasteboard() {
        let pb = NSPasteboard.general
        let count = pb.changeCount
        guard count != lastChangeCount else { return }
        let delta = count - lastChangeCount
        lastChangeCount = count

        if ignoredChangeCount == count {
            ignoredChangeCount = nil
            return
        }

        guard let raw = pb.string(forType: .string) else { return }
        let urls = ClipboardURLParser.extractAllWebURLs(from: raw, limit: 8)
        guard !urls.isEmpty else { return }

        let now = Date()
        let signature = urls.map(\.absoluteString).joined(separator: "\n")

        switch mode {
        case .disabled:
            return

        case .always:
            emitIfNotDuplicate(urls, dedupWindow: 1.4)

        case .doubleHotkey(let shortcut):
            guard shortcut.isDefaultCommandC else { return }
            if (lastAutoCopySignature == signature && now.timeIntervalSince(lastAutoCopyDate) <= 0.90)
                || (delta >= 2 && lastAutoCopySignature == signature) {
                lastAutoCopySignature = nil
                lastAutoCopyDate = .distantPast
                emitIfNotDuplicate(urls, dedupWindow: 0.9)
            } else {
                lastAutoCopySignature = signature
                lastAutoCopyDate = now
            }
        }
    }

    private func emitIfNotDuplicate(_ urls: [URL], dedupWindow: TimeInterval) {
        let now = Date()
        let signature = urls.map(\.absoluteString).joined(separator: "\n")
        if lastEmittedSignature == signature && now.timeIntervalSince(lastEmittedDate) < dedupWindow {
            return
        }
        lastEmittedSignature = signature
        lastEmittedDate = now
        onWebURLsCopied?(urls)
    }
}

/// 快捷键修饰键掩码与键名解析辅助
enum ClipboardShortcutHelper {
    static func modifierMask(from flags: NSEvent.ModifierFlags) -> UInt {
        let clean = flags.intersection([.command, .option, .control, .shift])
        var mask: UInt = 0
        if clean.contains(.command) { mask |= 1 }
        if clean.contains(.option) { mask |= 2 }
        if clean.contains(.control) { mask |= 4 }
        if clean.contains(.shift) { mask |= 8 }
        return mask
    }

    static func shortcut(from event: NSEvent) -> ClipboardDropBarShortcut? {
        let mask = modifierMask(from: event.modifierFlags)
        // 要求至少带 ⌘ / ⌥ / ⌃ 之一，防止录成普通字母影响正常打字
        guard (mask & (1 | 2 | 4)) != 0 else { return nil }
        guard let label = keyLabel(for: event.keyCode, fallbackCharacters: event.charactersIgnoringModifiers) else {
            return nil
        }
        return ClipboardDropBarShortcut(keyCode: event.keyCode, modifierMask: mask, keyLabel: label)
    }

    static func keyLabel(for keyCode: UInt16, fallbackCharacters: String?) -> String? {
        let fixedMap: [UInt16: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
            27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
            37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N",
            46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"
        ]
        if let mapped = fixedMap[keyCode] {
            return mapped
        }
        if let ch = fallbackCharacters?.trimmingCharacters(in: .whitespacesAndNewlines),
           ch.count == 1 {
            return ch.uppercased()
        }
        return nil
    }
}

/// 贴在顶部菜单栏图标正下方弹出的「灵动毛玻璃小浮条」控制器（支持多链接切换）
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
        urls: [URL],
        browsers: [InstalledBrowser],
        trackingConfig: TrackingCleanConfig,
        relativeTo button: NSStatusBarButton?,
        onSelect: @escaping (URL, BrowserTarget) -> Void,
        onCleanCopy: @escaping (URL) -> Void
    ) {
        guard !urls.isEmpty else { return }
        stopTimers()
        removeMonitors()

        viewModel.configure(urls: urls, browsers: browsers, trackingConfig: trackingConfig)
        viewModel.openInPrivate = false
        viewModel.hoveredBrowserId = nil
        viewModel.isHoveringBar = false
        viewModel.progress = 1.0
        viewModel.isVisibleAnimated = false
        remainingTime = autoDismissDuration

        let contentView = ClipboardDropBarView(
            viewModel: viewModel,
            onSelectBrowser: { [weak self] browser, profile, forcePrivate in
                guard let self, let activeURL = self.viewModel.currentOriginalURL else { return }
                let usePrivate = (forcePrivate || self.viewModel.openInPrivate) && browser.supportsPrivateMode
                let target = BrowserTarget(
                    bundleId: browser.bundleId,
                    displayName: browser.name,
                    appPath: browser.appPath,
                    profileDirectory: profile?.directory,
                    profileName: profile?.name,
                    openInPrivateMode: usePrivate
                )
                self.dismissAnimated {
                    onSelect(activeURL, target)
                }
            },
            onCycleLink: { [weak self] in
                self?.viewModel.cycleNextURL()
                self?.remainingTime = self?.autoDismissDuration ?? 6.0
                self?.viewModel.progress = 1.0
            },
            onCleanCopy: { [weak self] in
                guard let self, let targetURL = self.viewModel.currentCleanedURL ?? self.viewModel.currentOriginalURL else { return }
                self.dismissAnimated {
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
        let minW: CGFloat = urls.count > 1 ? 228 : 176
        let width = max(minW, min(368, CGFloat(visibleCount) * 36 + CGFloat(max(0, visibleCount - 1)) * 5 + 18))
        let height: CGFloat = 72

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
        dropPanel.setFrameOrigin(NSPoint(x: finalOrigin.x, y: finalOrigin.y + 10))
        dropPanel.alphaValue = 0.0
        dropPanel.orderFrontRegardless()
        self.panel = dropPanel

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
    @Published var urls: [URL] = []
    @Published var currentIndex: Int = 0
    @Published var currentCleanedURL: URL?
    @Published var strippedCount: Int = 0
    @Published var browsers: [InstalledBrowser] = []
    @Published var openInPrivate: Bool = false
    @Published var hoveredBrowserId: String?
    @Published var isHoveringBar: Bool = false
    @Published var progress: Double = 1.0
    @Published var isVisibleAnimated: Bool = false

    private var trackingConfig: TrackingCleanConfig = TrackingCleanConfig()

    var currentOriginalURL: URL? {
        guard !urls.isEmpty, currentIndex >= 0, currentIndex < urls.count else { return nil }
        return urls[currentIndex]
    }

    func configure(urls: [URL], browsers: [InstalledBrowser], trackingConfig: TrackingCleanConfig) {
        self.urls = urls
        self.currentIndex = 0
        self.browsers = browsers
        self.trackingConfig = trackingConfig
        refreshCleanedCurrent()
    }

    func cycleNextURL() {
        guard urls.count > 1 else { return }
        currentIndex = (currentIndex + 1) % urls.count
        refreshCleanedCurrent()
    }

    private func refreshCleanedCurrent() {
        guard let url = currentOriginalURL else {
            currentCleanedURL = nil
            strippedCount = 0
            return
        }
        let cleanRes = URLCleaner.clean(url, config: trackingConfig)
        currentCleanedURL = cleanRes.url
        strippedCount = cleanRes.strippedCount
    }
}

struct ClipboardDropBarView: View {
    @ObservedObject var viewModel: ClipboardDropBarViewModel
    @Environment(\.colorScheme) private var colorScheme

    let onSelectBrowser: (InstalledBrowser, BrowserProfile?, Bool) -> Void
    let onCycleLink: () -> Void
    let onCleanCopy: () -> Void
    let onClose: () -> Void
    let onHoverBarChanged: (Bool) -> Void

    private var hasPrivateBrowser: Bool {
        viewModel.browsers.contains(where: \.supportsPrivateMode)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                // 极简精巧首行（多链接时附 1/2 极简切换胶囊）
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 9.5))
                        .foregroundColor(.purple)

                    if let url = viewModel.currentCleanedURL ?? viewModel.currentOriginalURL {
                        Text(compactURL(url))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(.primary.opacity(0.86))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(url.absoluteString)
                    }

                    if viewModel.urls.count > 1 {
                        Button(action: onCycleLink) {
                            HStack(spacing: 2) {
                                Text("\(viewModel.currentIndex + 1)/\(viewModel.urls.count)")
                                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 7.5, weight: .bold))
                            }
                            .foregroundColor(.purple)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.purple.opacity(0.14))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .help("检测到 \(viewModel.urls.count) 条链接，点击切换下一条")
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
