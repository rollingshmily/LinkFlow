import AppKit
import LinkFlowCore
import SwiftUI

/// 极简灵动毛玻璃 HUD 浏览器选择器：
/// 仅显示关键信息（来源小图标 + 精简网址 + 迷你无痕/复制图标 + 纯浏览器大图标列），
/// 支持 1-9 秒开 / 左右方向键 / 回车 / I 切无痕 / C 复制 / ESC 或点外部关闭。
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
        dismiss()

        viewModel.evaluation = evaluation
        viewModel.browsers = browsers
        viewModel.selectedIndex = 0
        viewModel.openInPrivate = false

        let rootView = HUDPickerContentView(
            viewModel: viewModel,
            onSelectBrowser: { [weak self] browser, profile, isPrivate in
                let target = BrowserTarget(
                    bundleId: browser.bundleId,
                    displayName: browser.name,
                    appPath: browser.appPath,
                    profileDirectory: profile?.directory,
                    profileName: profile?.name,
                    openInPrivateMode: isPrivate
                )
                self?.dismiss()
                onSelect(target)
            },
            onCopy: { [weak self] in
                self?.dismiss()
                onCopy()
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        let visibleCount = max(1, min(9, browsers.count))
        // 按实际浏览器图标数量紧致计算浮窗宽度（5 个浏览器仅 ~348px 宽，高度 ~108px）
        let computedWidth = CGFloat(visibleCount) * 58 + CGFloat(max(0, visibleCount - 1)) * 8 + 24
        let width = max(250, min(580, computedWidth))
        let fittingHeight = hosting.fittingSize.height
        let height = max(104, min(130, fittingHeight))

        let hudPanel = KeyableHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.level = .floating
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = true
        hudPanel.isMovableByWindowBackground = true
        hudPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hudPanel.contentView = hosting

        positionPanelNearCursorOrCenter(hudPanel)
        hudPanel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.panel = hudPanel

        // 点击窗口外部自动关闭
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.dismiss()
            }
        }

        // 键盘快捷导航：1-9 秒选 / ← → 切换 / 回车确认 / I 切换无痕 / C 复制 / ESC 关闭
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel != nil else { return event }
            switch event.keyCode {
            case 53: // Esc
                self.dismiss()
                return nil
            case 36, 76: // Return / Enter
                if self.viewModel.browsers.indices.contains(self.viewModel.selectedIndex) {
                    let b = self.viewModel.browsers[self.viewModel.selectedIndex]
                    let target = BrowserTarget(
                        bundleId: b.bundleId,
                        displayName: b.name,
                        appPath: b.appPath,
                        openInPrivateMode: self.viewModel.openInPrivate && b.supportsPrivateMode
                    )
                    self.dismiss()
                    onSelect(target)
                }
                return nil
            case 123: // Left arrow
                if !self.viewModel.browsers.isEmpty {
                    self.viewModel.selectedIndex = (self.viewModel.selectedIndex - 1 + self.viewModel.browsers.count) % self.viewModel.browsers.count
                }
                return nil
            case 124: // Right arrow
                if !self.viewModel.browsers.isEmpty {
                    self.viewModel.selectedIndex = (self.viewModel.selectedIndex + 1) % self.viewModel.browsers.count
                }
                return nil
            default:
                if let chars = event.charactersIgnoringModifiers?.lowercased() {
                    let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                    if chars == "c" && (mods.contains(.command) || mods.isEmpty) {
                        self.dismiss()
                        onCopy()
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
                        self.dismiss()
                        onSelect(target)
                        return nil
                    }
                }
                return event
            }
        }
    }

    func dismiss() {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
            self.clickOutsideMonitor = nil
        }
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        panel?.orderOut(nil)
        panel = nil
    }

    private func positionPanelNearCursorOrCenter(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else {
            panel.center()
            return
        }

        let size = panel.frame.size
        var originX = mouse.x - size.width / 2
        var originY = mouse.y - size.height - 14
        if originY < visibleFrame.minY + 16 {
            originY = mouse.y + 18
        }

        originX = max(visibleFrame.minX + 16, min(originX, visibleFrame.maxX - size.width - 16))
        originY = max(visibleFrame.minY + 16, min(originY, visibleFrame.maxY - size.height - 16))

        panel.setFrameOrigin(NSPoint(x: originX, y: originY))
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
    @Published var selectedIndex: Int = 0
    @Published var openInPrivate: Bool = false
}

struct HUDPickerContentView: View {
    @ObservedObject var viewModel: HUDPickerViewModel
    let onSelectBrowser: (InstalledBrowser, BrowserProfile?, Bool) -> Void
    let onCopy: () -> Void

    private var hasAnyPrivateBrowser: Bool {
        viewModel.browsers.contains(where: \.supportsPrivateMode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let eval = viewModel.evaluation {
                // 极简单行顶栏：来源小图标 + 去协议头精简网址 + 迷你无痕/复制图标按钮
                HStack(spacing: 7) {
                    AppIconView(
                        bundleId: eval.sourceApp.bundleId,
                        appPath: eval.sourceApp.appPath,
                        fallbackSymbol: "link",
                        fallbackName: eval.sourceApp.name,
                        size: 16
                    )
                    .help("来自 \(eval.sourceApp.name)")

                    Text(compactURLDisplay(eval.cleanedURL))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundColor(.primary.opacity(0.85))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(eval.cleanedURL.absoluteString)

                    if eval.strippedParamCount > 0 {
                        Text("-\(eval.strippedParamCount)")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.green.opacity(0.82))
                            .clipShape(Capsule())
                            .help("已自动净化 \(eval.strippedParamCount) 个追踪参数")
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        if hasAnyPrivateBrowser {
                            Button {
                                viewModel.openInPrivate.toggle()
                            } label: {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(viewModel.openInPrivate ? .white : .secondary)
                                    .frame(width: 24, height: 22)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(viewModel.openInPrivate ? Color.purple.opacity(0.88) : Color.primary.opacity(0.08))
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(viewModel.openInPrivate ? "无痕模式已开启（按 I 关闭）" : "切换无痕模式（按 I）")
                        }

                        Button(action: onCopy) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundColor(.primary.opacity(0.78))
                                .frame(width: 24, height: 22)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.primary.opacity(0.08))
                                )
                        }
                        .buttonStyle(.plain)
                        .help("复制链接（按 C）")
                    }
                    .fixedSize()
                }
            }

            // 纯图标浏览器行（高清大图标 + 迷你数字角标，去掉冗余文字，自然秒懂）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(viewModel.browsers.enumerated()), id: \.element.id) { index, browser in
                        HUDBrowserIconTile(
                            index: index,
                            browser: browser,
                            isSelected: viewModel.selectedIndex == index,
                            isPrivateActive: viewModel.openInPrivate && browser.supportsPrivateMode,
                            onSelect: { profile, forcePrivate in
                                let usePrivate = (forcePrivate || viewModel.openInPrivate) && browser.supportsPrivateMode
                                onSelectBrowser(browser, profile, usePrivate)
                            },
                            onHover: { hovering in
                                if hovering { viewModel.selectedIndex = index }
                            }
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow, state: .active)
        )
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(Color.primary.opacity(0.15), lineWidth: 1)
        )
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

private struct HUDBrowserIconTile: View {
    let index: Int
    let browser: InstalledBrowser
    let isSelected: Bool
    let isPrivateActive: Bool
    let onSelect: (BrowserProfile?, Bool) -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        Button(action: { onSelect(nil, false) }) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            isSelected
                                ? (isPrivateActive ? Color.purple.opacity(0.20) : Color.accentColor.opacity(0.18))
                                : Color.primary.opacity(0.05)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(
                                    isSelected
                                        ? (isPrivateActive ? Color.purple.opacity(0.9) : Color.accentColor)
                                        : Color.primary.opacity(0.06),
                                    lineWidth: isSelected ? 1.5 : 0.8
                                )
                        )

                    AppIconView(
                        bundleId: browser.bundleId,
                        appPath: browser.appPath,
                        fallbackSymbol: "globe",
                        size: 36
                    )
                    .shadow(color: .black.opacity(0.16), radius: 3, y: 1.5)
                }
                .frame(width: 58, height: 58)

                if index < 9 {
                    Text("\(index + 1)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundColor(isSelected ? .white : .secondary)
                        .frame(width: 15, height: 15)
                        .background(
                            isSelected
                                ? (isPrivateActive ? Color.purple : Color.accentColor)
                                : Color.primary.opacity(0.12)
                        )
                        .clipShape(Circle())
                        .offset(x: -3, y: 3)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .help(browser.profiles.count > 1 ? "\(browser.name)（右键可选账号配置）" : browser.name)
        .contextMenu {
            if browser.profiles.count > 1 {
                ForEach(browser.profiles) { profile in
                    Button("用配置「\(profile.name)」打开") {
                        onSelect(profile, false)
                    }
                }
            }
            if browser.supportsPrivateMode {
                Button("用无痕窗口打开") {
                    onSelect(nil, true)
                }
            }
        }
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
