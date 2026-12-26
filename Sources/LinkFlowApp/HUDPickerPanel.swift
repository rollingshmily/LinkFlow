import AppKit
import LinkFlowCore
import SwiftUI

/// 极简灵动毛玻璃浏览器选择器（与长按吸附小窗像素级统一视觉）：
/// - 玲珑磨砂胶囊 + 精简网址 + 迷你复制/无痕/关闭按钮 + 纯净浏览器图标排（去掉冗余数字角标）；
/// - 仍完整保留键盘效率：1-9 秒开 / ← → 切换 / 回车打开 / I 切无痕 / C 复制 / ESC 或点外部关闭。
@MainActor
final class HUDPickerController {
    private var panel: KeyableHUDPanel?
    private var clickOutsideMonitor: Any?
    private var keyMonitor: Any?
    private let viewModel = HUDPickerViewModel()

    func show(
        evaluation: RouteEvaluationResult,
        browsers: [InstalledBrowser],
        onSelect: @escaping (BrowserTarget) -> Void,
        onCopy: @escaping () -> Void
    ) {
        dismissImmediately()

        viewModel.evaluation = evaluation
        viewModel.browsers = browsers
        viewModel.keyboardSelectedIndex = nil
        viewModel.hoveredBrowserId = nil
        viewModel.openInPrivate = false
        viewModel.isVisibleAnimated = false

        let rootView = HUDPickerContentView(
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
            onCopy: { [weak self] in
                self?.dismissAnimated {
                    onCopy()
                }
            },
            onClose: { [weak self] in
                self?.dismissAnimated()
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        let visibleCount = max(1, min(9, browsers.count))
        // 与长按吸附小窗保持完全一致的玲珑尺寸（5 个浏览器仅 ~220 × 72）
        let width = max(196, min(372, CGFloat(visibleCount) * 36 + CGFloat(max(0, visibleCount - 1)) * 5 + 20))
        let height: CGFloat = 72

        let hudPanel = KeyableHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.level = .statusBar
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = true
        hudPanel.isMovableByWindowBackground = true
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hudPanel.contentView = hosting

        let (finalOrigin, placedAbove) = computeOriginNearCursor(panelSize: NSSize(width: width, height: height))
        viewModel.placedAboveAnchor = placedAbove
        let startOffsetY: CGFloat = placedAbove ? -8 : 8
        hudPanel.setFrameOrigin(NSPoint(x: finalOrigin.x, y: finalOrigin.y + startOffsetY))
        hudPanel.alphaValue = 0.0

        hudPanel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.panel = hudPanel

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            hudPanel.animator().setFrameOrigin(finalOrigin)
            hudPanel.animator().alphaValue = 1.0
        }
        DispatchQueue.main.async { [weak self] in
            withAnimation(.spring(response: 0.30, dampingFraction: 0.76)) {
                self?.viewModel.isVisibleAnimated = true
            }
        }

        // 点击窗口外部自动关闭
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.dismissAnimated()
            }
        }

        // 键盘快捷导航：1-9 秒选 / ← → 切换 / 回车确认 / I 切换无痕 / C 复制 / ESC 关闭
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel != nil else { return event }
            switch event.keyCode {
            case 53: // Esc
                self.dismissAnimated()
                return nil
            case 36, 76: // Return / Enter
                let idx = self.viewModel.keyboardSelectedIndex ?? 0
                if self.viewModel.browsers.indices.contains(idx) {
                    let b = self.viewModel.browsers[idx]
                    let target = BrowserTarget(
                        bundleId: b.bundleId,
                        displayName: b.name,
                        appPath: b.appPath,
                        openInPrivateMode: self.viewModel.openInPrivate && b.supportsPrivateMode
                    )
                    self.dismissAnimated {
                        onSelect(target)
                    }
                }
                return nil
            case 123: // Left arrow
                if !self.viewModel.browsers.isEmpty {
                    let cur = self.viewModel.keyboardSelectedIndex ?? 0
                    self.viewModel.keyboardSelectedIndex = (cur - 1 + self.viewModel.browsers.count) % self.viewModel.browsers.count
                }
                return nil
            case 124: // Right arrow
                if !self.viewModel.browsers.isEmpty {
                    let cur = self.viewModel.keyboardSelectedIndex ?? -1
                    self.viewModel.keyboardSelectedIndex = (cur + 1) % self.viewModel.browsers.count
                }
                return nil
            default:
                if let chars = event.charactersIgnoringModifiers?.lowercased() {
                    let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                    if chars == "c" && (mods.contains(.command) || mods.isEmpty) {
                        self.dismissAnimated {
                            onCopy()
                        }
                        return nil
                    }
                    if (chars == "i" || chars == "p") && mods.isEmpty {
                        self.viewModel.openInPrivate.toggle()
                        return nil
                    }
                    if let num = Int(chars), num >= 1, num <= self.viewModel.browsers.count {
                        let b = self.viewModel.browsers[num - 1]
                        let target = BrowserTarget(
                            bundleId: b.bundleId,
                            displayName: b.name,
                            appPath: b.appPath,
                            openInPrivateMode: self.viewModel.openInPrivate && b.supportsPrivateMode
                        )
                        self.dismissAnimated {
                            onSelect(target)
                        }
                        return nil
                    }
                }
                return event
            }
        }
    }

    func dismissImmediately() {
        removeMonitors()
        panel?.orderOut(nil)
        panel = nil
    }

    func dismissAnimated(completion: (() -> Void)? = nil) {
        removeMonitors()
        guard let currentPanel = panel else {
            completion?()
            return
        }
        panel = nil

        withAnimation(.easeIn(duration: 0.14)) {
            viewModel.isVisibleAnimated = false
        }
        let dy: CGFloat = viewModel.placedAboveAnchor ? -6 : 6
        let targetOrigin = NSPoint(x: currentPanel.frame.origin.x, y: currentPanel.frame.origin.y + dy)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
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

    private func removeMonitors() {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
            self.clickOutsideMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func computeOriginNearCursor(panelSize: NSSize) -> (NSPoint, Bool) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = mouse.x - panelSize.width / 2
        x = max(visible.minX + 10, min(x, visible.maxX - panelSize.width - 10))

        // 默认紧贴光标上方 18pt 弹出，顶部空间不足时自动翻到下方
        let preferredAboveY = mouse.y + 18
        if preferredAboveY + panelSize.height + 8 <= visible.maxY {
            return (NSPoint(x: x, y: preferredAboveY), true)
        } else {
            let belowY = max(visible.minY + 10, mouse.y - panelSize.height - 18)
            return (NSPoint(x: x, y: belowY), false)
        }
    }
}

final class KeyableHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class HUDPickerViewModel: ObservableObject {
    @Published var evaluation: RouteEvaluationResult?
    @Published var browsers: [InstalledBrowser] = []
    @Published var keyboardSelectedIndex: Int?
    @Published var hoveredBrowserId: String?
    @Published var openInPrivate: Bool = false
    @Published var isVisibleAnimated: Bool = false
    @Published var placedAboveAnchor: Bool = true
}

struct HUDPickerContentView: View {
    @ObservedObject var viewModel: HUDPickerViewModel
    @Environment(\.colorScheme) private var colorScheme

    let onSelectBrowser: (InstalledBrowser, BrowserProfile?, Bool) -> Void
    let onCopy: () -> Void
    let onClose: () -> Void

    private var hasAnyPrivateBrowser: Bool {
        viewModel.browsers.contains(where: \.supportsPrivateMode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let eval = viewModel.evaluation {
                // 与长按吸附小窗完全统一的极简顶栏
                HStack(spacing: 5) {
                    Image(systemName: "link.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundColor(.accentColor)
                        .help("来自 \(eval.sourceApp.name)")

                    Text(compactURLDisplay(eval.cleanedURL))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundColor(.primary.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help("来自 \(eval.sourceApp.name)\n\(eval.cleanedURL.absoluteString)")

                    Spacer(minLength: 3)

                    HStack(spacing: 3.5) {
                        Button(action: onCopy) {
                            Image(systemName: eval.strippedParamCount > 0 ? "sparkles" : "doc.on.doc")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(eval.strippedParamCount > 0 ? .green : .secondary)
                                .frame(width: 17, height: 15)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(eval.strippedParamCount > 0 ? Color.green.opacity(0.14) : Color.primary.opacity(0.07))
                                )
                        }
                        .buttonStyle(.plain)
                        .help(eval.strippedParamCount > 0 ? "已净化 \(eval.strippedParamCount) 个追踪参数，点击复制（按 C）" : "复制链接（按 C）")

                        if hasAnyPrivateBrowser {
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
                            .help(viewModel.openInPrivate ? "无痕模式已开启（按 I 关闭）" : "切换无痕打开（按 I）")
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
                        .help("关闭（Esc）")
                    }
                    .fixedSize()
                }
            }

            // 玲珑纯净浏览器图标排（去掉数字角标，保留悬停 1.14× 弹簧缩放与 1-9 / 方向键快捷支持）
            HStack(spacing: 5) {
                ForEach(Array(viewModel.browsers.prefix(9).enumerated()), id: \.element.id) { index, browser in
                    let isActive = viewModel.hoveredBrowserId == browser.bundleId || viewModel.keyboardSelectedIndex == index
                    let isPrivate = viewModel.openInPrivate && browser.supportsPrivateMode

                    Button {
                        onSelectBrowser(browser, nil, false)
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(
                                    isActive
                                        ? (isPrivate ? Color.purple.opacity(0.24) : Color.accentColor.opacity(0.20))
                                        : (colorScheme == .light ? Color.white.opacity(0.48) : Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(
                                            isActive
                                                ? (isPrivate ? Color.purple.opacity(0.92) : Color.accentColor.opacity(0.92))
                                                : Color.primary.opacity(0.07),
                                            lineWidth: isActive ? 1.5 : 0.7
                                        )
                                )

                            AppIconView(
                                bundleId: browser.bundleId,
                                appPath: browser.appPath,
                                fallbackSymbol: "globe",
                                size: 24
                            )
                            .scaleEffect(isActive ? 1.14 : 1.0)
                            .shadow(color: .black.opacity(isActive ? 0.24 : 0.10), radius: isActive ? 4 : 1.5, y: 1)
                        }
                        .frame(width: 36, height: 36)
                        .animation(.spring(response: 0.20, dampingFraction: 0.70), value: isActive)
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        viewModel.hoveredBrowserId = inside ? browser.bundleId : (viewModel.hoveredBrowserId == browser.bundleId ? nil : viewModel.hoveredBrowserId)
                        if inside {
                            viewModel.keyboardSelectedIndex = nil
                        }
                    }
                    .help(
                        browser.profiles.count > 1
                            ? "\(browser.name)（按 \(index + 1) · 右键选账号）"
                            : "用 \(browser.name) 打开（按 \(index + 1)）"
                    )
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
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            VisualEffectBlur(material: .popover, blendingMode: .behindWindow, state: .active)
        )
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(colorScheme == .light ? Color.black.opacity(0.12) : Color.white.opacity(0.18), lineWidth: 1)
        )
        .scaleEffect(viewModel.isVisibleAnimated ? 1.0 : 0.90, anchor: viewModel.placedAboveAnchor ? .bottom : .top)
    }

    private func compactURLDisplay(_ url: URL) -> String {
        var str = url.absoluteString
        if str.lowercased().hasPrefix("https://") {
            str = String(str.dropFirst("https://".count))
        } else if str.lowercased().hasPrefix("http://") {
            str = String(str.dropFirst("http://".count))
        }
        if str.lowercased().hasPrefix("www.") {
            str = String(str.dropFirst("www.".count))
        }
        if str.hasSuffix("/") {
            str.removeLast()
        }
        return str
    }
}

struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}
