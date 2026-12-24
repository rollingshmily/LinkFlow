import AppKit
import LinkFlowCore
import SwiftUI

/// 致敬 Velja + Browserosaurus 的毛玻璃 HUD 浏览器选择器：
/// 按住修饰键点击链接或规则要求询问时弹出，支持数字 1-9 / 左右方向键 / 回车 / ⌘C / ESC 秒速操作
@MainActor
final class HUDPickerController {
    private var panel: KeyableHUDPanel?
    private var clickOutsideMonitor: Any?
    private var keyMonitor: Any?
    private var currentEvaluation: RouteEvaluationResult?
    private var currentBrowsers: [InstalledBrowser] = []
    private let viewModel = HUDPickerViewModel()

    func show(
        evaluation: RouteEvaluationResult,
        browsers: [InstalledBrowser],
        onSelect: @escaping (BrowserTarget) -> Void,
        onCopy: @escaping () -> Void
    ) {
        dismiss()

        currentEvaluation = evaluation
        currentBrowsers = browsers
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
            },
            onCancel: { [weak self] in
                self?.dismiss()
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        let fittingSize = hosting.fittingSize
        let width = max(460, min(760, fittingSize.width))
        let height = max(185, fittingSize.height)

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

        // 全局点击外部关闭
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                self?.dismiss()
            }
        }

        // 本地键盘导航（1-9 秒选 / 左右方向键 / 回车 / C 复制 / ESC 退出）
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
                    if chars == "c" && (event.modifierFlags.contains(.command) || event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty) {
                        self.dismiss()
                        onCopy()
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
        var originY = mouse.y - size.height / 2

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
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let eval = viewModel.evaluation {
                // 顶部：来源应用与网址摘要
                HStack(spacing: 10) {
                    AppIconView(
                        bundleId: eval.sourceApp.bundleId,
                        appPath: eval.sourceApp.appPath,
                        fallbackSymbol: "app.dashed",
                        size: 26
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("来自 \(eval.sourceApp.name)")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.primary)
                            if eval.strippedParamCount > 0 {
                                Text("已净化 \(eval.strippedParamCount) 个追踪参数")
                                    .font(.system(size: 10, weight: .medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.16))
                                    .foregroundColor(.green)
                                    .clipShape(Capsule())
                            }
                        }
                        Text(eval.cleanedURL.absoluteString)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Button(action: onCancel) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            // 中间：浏览器卡片水平列表
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(viewModel.browsers.enumerated()), id: \.element.id) { index, browser in
                        HUDBrowserTile(
                            index: index,
                            browser: browser,
                            isSelected: viewModel.selectedIndex == index,
                            openInPrivate: viewModel.openInPrivate && browser.supportsPrivateMode,
                            onSelect: { profile in
                                onSelectBrowser(browser, profile, viewModel.openInPrivate && browser.supportsPrivateMode)
                            },
                            onHover: { hovering in
                                if hovering { viewModel.selectedIndex = index }
                            }
                        )
                    }
                }
                .padding(.vertical, 2)
            }

            // 底部快捷工具栏
            HStack(spacing: 12) {
                Toggle(isOn: $viewModel.openInPrivate) {
                    Label("无痕模式（Chrome/Firefox）", systemImage: "eye.slash")
                        .font(.system(size: 11))
                }
                .toggleStyle(.checkbox)

                Spacer()

                Text("按 1–\(min(9, viewModel.browsers.count)) 秒开 · C 复制 · ESC 取消")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)

                Button(action: onCopy) {
                    Label("复制链接", systemImage: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(16)
        .background(
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }
}

private struct HUDBrowserTile: View {
    let index: Int
    let browser: InstalledBrowser
    let isSelected: Bool
    let openInPrivate: Bool
    let onSelect: (BrowserProfile?) -> Void
    let onHover: (Bool) -> Void

    var body: some View {
        VStack(spacing: 6) {
            Button(action: { onSelect(nil) }) {
                VStack(spacing: 6) {
                    ZStack(alignment: .topTrailing) {
                        AppIconView(
                            bundleId: browser.bundleId,
                            appPath: browser.appPath,
                            fallbackSymbol: "globe",
                            size: 42
                        )
                        if index < 9 {
                            Text("\(index + 1)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundColor(isSelected ? .white : .secondary)
                                .frame(width: 17, height: 17)
                                .background(isSelected ? Color.accentColor : Color.secondary.opacity(0.2))
                                .clipShape(Circle())
                                .offset(x: 6, y: -4)
                        }
                    }

                    Text(browser.name)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: 82)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.04))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
                )
            }
            .buttonStyle(.plain)
            .onHover(perform: onHover)

            if browser.profiles.count > 1 {
                Menu {
                    ForEach(browser.profiles) { profile in
                        Button(profile.name) {
                            onSelect(profile)
                        }
                    }
                } label: {
                    Text("选配置 ▾")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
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
