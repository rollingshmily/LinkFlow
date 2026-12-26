import AppKit
import LinkFlowCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var updateManager: UpdateManager
    @ObservedObject private var uiState: SettingsUIState
    let availableWidth: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    init(appState: AppState, availableWidth: CGFloat = 680) {
        self.appState = appState
        self._updateManager = ObservedObject(wrappedValue: appState.updateManager)
        self._uiState = ObservedObject(wrappedValue: appState.settingsUI)
        self.availableWidth = availableWidth
    }

    private var isCompact: Bool { availableWidth < 540 }
    private var useTwoRowHeader: Bool { availableWidth < 595 }

    private var currentClickMode: SettingsClickMode {
        if appState.config.alwaysAskWithHUD {
            return .alwaysAsk
        }
        if appState.config.showHUDWhenNoRuleMatches {
            return .askWhenUnmatched
        }
        return .smartRoute
    }

    private var isCheckingOrBusy: Bool {
        switch updateManager.phase {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    private var shouldShowUpdateDetail: Bool {
        switch updateManager.phase {
        case .available, .downloading, .installing, .failed: return true
        default: return false
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 顶部标题（极简直给）
                Text("通用与净化")
                    .font(.system(size: 22, weight: .bold))

                // 1. 顶部 2×2 系统就绪与基础控制矩阵（默认浏览器 + 辅助功能 + 开机自启 + 版本与自动更新）
                systemOverviewGrid

                // 仅当有新版本/下载中/失败时才原地丝滑展开更新操作条
                if shouldShowUpdateDetail {
                    updateActionCard
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                // 2. 点击外部链接：3 张可视化动效模式卡 + 极简基础行
                clickBehaviorSection

                // 3. 纯文本与剪贴板：左侧微缩动效画框 + 右侧 Apple Switch 行
                smartCaptureSection

                // 4. 链接追踪参数净化：实景净洗动画 + 三盾徽章 + 折叠参数管理
                trackingCleanSection

                // 5. 联动、配置与关于（极简收口）
                advancedAndBackupSection
            }
            .padding(.horizontal, isCompact ? 14 : 20)
            .padding(.top, 6)
            .padding(.bottom, 22)
            .animation(.spring(response: 0.34, dampingFraction: 0.82), value: shouldShowUpdateDetail)
        }
        .onDisappear {
            appState.stopRecordingClipboardShortcut()
            uiState.stopAllAnimations()
        }
    }

    // MARK: - 1. 顶部紧致单排系统状态条（极窄小窗自动丝滑折行 2×2）

    @ViewBuilder
    private var systemOverviewGrid: some View {
        if useTwoRowHeader {
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    defaultBrowserPill.frame(maxWidth: .infinity)
                    accessibilityPill.frame(maxWidth: .infinity)
                }
                HStack(spacing: 7) {
                    launchAtLoginTile.frame(maxWidth: .infinity)
                    versionAndUpdateTile.frame(maxWidth: .infinity)
                }
            }
        } else {
            HStack(spacing: 7) {
                defaultBrowserPill
                accessibilityPill
                launchAtLoginTile
                Spacer(minLength: 4)
                versionAndUpdateTile
            }
        }
    }

    private var defaultBrowserPill: some View {
        let isDefault = appState.defaultBrowserStatus.isLinkFlowDefault
        return Button {
            if isDefault {
                DefaultBrowserHelper.openSystemDefaultBrowserSettings()
            } else {
                appState.setAsDefaultBrowser()
            }
        } label: {
            compactStatusPill(
                dotColor: isDefault ? .green : .orange,
                title: isDefault ? "默认浏览器" : "设为默认",
                highlightWarning: !isDefault
            )
        }
        .buttonStyle(.plain)
        .help(
            isDefault
                ? "默认浏览器已接管，点击打开系统设置"
                : "当前默认：\(appState.defaultBrowserStatus.currentBrowserName)，点击一键接管"
        )
    }

    private var accessibilityPill: some View {
        let isAXReady = appState.isAccessibilityTrusted
        return Button {
            if isAXReady {
                appState.refreshAccessibilityStatus()
                appState.showBanner("辅助功能权限已就绪")
            } else {
                AccessibilityPermissionHelper.requestAuthorizationAndOpenSettings()
            }
        } label: {
            compactStatusPill(
                dotColor: isAXReady ? .green : .orange,
                title: isAXReady ? "辅助功能" : "授权辅助",
                highlightWarning: !isAXReady
            )
        }
        .buttonStyle(.plain)
        .help(
            isAXReady
                ? "辅助功能权限已就绪（点击刷新状态）"
                : "长按吸附与划词需要辅助功能权限，点击前往授权"
        )
    }

    private func compactStatusPill(dotColor: Color, title: String, highlightWarning: Bool) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
                .shadow(color: dotColor.opacity(0.6), radius: 2.5)
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(highlightWarning ? .orange : .primary.opacity(0.92))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .frame(maxWidth: useTwoRowHeader ? .infinity : nil, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    highlightWarning
                        ? Color.orange.opacity(0.14)
                        : (colorScheme == .light ? Color.white.opacity(0.48) : Color.primary.opacity(0.06))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    highlightWarning
                        ? Color.orange.opacity(0.42)
                        : (colorScheme == .light ? Color.black.opacity(0.08) : Color.primary.opacity(0.11)),
                    lineWidth: 1
                )
        )
    }

    private var launchAtLoginTile: some View {
        HStack(spacing: 6) {
            Image(systemName: "power.circle.fill")
                .font(.system(size: 12))
                .foregroundColor(appState.launchAtLogin ? .accentColor : .secondary)

            Text("开机自启")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.primary.opacity(0.92))
                .lineLimit(1)

            if useTwoRowHeader {
                Spacer(minLength: 4)
            }

            Toggle("", isOn: Binding(
                get: { appState.launchAtLogin },
                set: { appState.toggleLaunchAtLogin($0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .frame(maxWidth: useTwoRowHeader ? .infinity : nil, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(colorScheme == .light ? Color.white.opacity(0.48) : Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(colorScheme == .light ? Color.black.opacity(0.08) : Color.primary.opacity(0.11), lineWidth: 1)
        )
        .help("登录 macOS 时自动在菜单栏后台启动")
    }

    private var versionAndUpdateTile: some View {
        let hasNew: Bool = {
            if case .available = updateManager.phase { return true }
            return false
        }()
        let isUpToDate: Bool = {
            if case .upToDate = updateManager.phase { return true }
            return false
        }()
        let checkLabel: String = {
            switch updateManager.phase {
            case .checking: return "检查中"
            case .upToDate: return "最新版"
            case .available(let rel): return "v\(rel.version)"
            case .downloading(_, let p): return "\(Int(p * 100))%"
            case .installing: return "安装中"
            case .failed: return "重试"
            case .idle: return "检查更新"
            }
        }()

        return HStack(spacing: 6) {
            if case .checking = updateManager.phase {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 11, height: 11)
            } else {
                Image(systemName: hasNew ? "arrow.down.circle.fill" : (isUpToDate ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(hasNew ? .green : (isUpToDate ? .green : .secondary))
            }

            Text("v\(UpdateService.currentAppVersion)")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundColor(.primary.opacity(0.92))
                .lineLimit(1)

            if useTwoRowHeader {
                Spacer(minLength: 2)
            }

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    updateManager.autoCheckEnabled.toggle()
                }
            } label: {
                HStack(spacing: 3) {
                    Circle()
                        .fill(updateManager.autoCheckEnabled ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 5, height: 5)
                    Text("自动")
                        .font(Font.system(size: 10, weight: .medium))
                        .foregroundColor(updateManager.autoCheckEnabled ? Color.primary.opacity(0.84) : Color.secondary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(updateManager.autoCheckEnabled ? Color.green.opacity(0.13) : Color.primary.opacity(0.06))
                )
            }
            .buttonStyle(.plain)
            .help(updateManager.autoCheckEnabled ? "已开启启动静默查更，点击关闭" : "已关闭自动查更，点击开启")

            Button {
                Task {
                    await updateManager.checkForUpdates(userInitiated: true)
                }
            } label: {
                Text(checkLabel)
                    .font(Font.system(size: 10, weight: .semibold))
                    .foregroundColor(hasNew ? Color.white : (isUpToDate ? Color.green : Color.primary.opacity(0.84)))
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(hasNew ? Color.green.opacity(0.88) : Color.primary.opacity(0.08))
                    )
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .disabled(isCheckingOrBusy)
            .help("立即检查 GitHub Releases 新版本")
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .frame(maxWidth: useTwoRowHeader ? .infinity : nil, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(
                    hasNew
                        ? Color.green.opacity(0.13)
                        : (colorScheme == .light ? Color.white.opacity(0.48) : Color.primary.opacity(0.06))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    hasNew
                        ? Color.green.opacity(0.38)
                        : (colorScheme == .light ? Color.black.opacity(0.08) : Color.primary.opacity(0.11)),
                    lineWidth: 1
                )
        )
    }

    // MARK: - 2. 点击外部链接（三张可视化动效模式卡）

    private var clickBehaviorSection: some View {
        glassSectionCard {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader(title: "点击外部链接", icon: "cursorarrow.click.2")

                // 三张并排场景动效卡
                HStack(spacing: 9) {
                    ForEach(SettingsClickMode.allCases) { mode in
                        clickModeCard(mode)
                    }
                }

                hairlineDivider

                // 临时快捷键呼出小窗
                HStack(spacing: 10) {
                    Label("按住快捷键点击时临时呼出小窗", systemImage: "command")
                        .font(.system(size: 12.5))
                        .foregroundColor(.primary.opacity(0.9))
                    Spacer()
                    Picker("", selection: Binding(
                        get: { appState.config.hudModifierKey },
                        set: {
                            appState.config.hudModifierKey = $0
                            appState.saveConfig()
                        }
                    )) {
                        ForEach(HUDModifierKey.allCases) { key in
                            Text(key.displayTitle).tag(key)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 152)
                }
            }
        }
    }

    private func clickModeCard(_ mode: SettingsClickMode) -> some View {
        let isSelected = currentClickMode == mode
        let isHovered = uiState.hoveredDemo == .clickMode(mode)
        let isAnimating = uiState.animatingClickMode == mode

        return Button {
            applyClickMode(mode)
            uiState.triggerOnce(.clickMode(mode))
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ClickModeMiniStage(
                    mode: mode,
                    isSelected: isSelected,
                    phase: isAnimating ? uiState.clickModePhase : 0,
                    isAnimating: isAnimating
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(mode.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(isSelected ? .primary : .primary.opacity(0.85))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundColor(mode.accentColor)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    if !isCompact {
                        Text(mode.subtitle)
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        isSelected
                            ? mode.accentColor.opacity(colorScheme == .light ? 0.10 : 0.15)
                            : (isHovered ? Color.primary.opacity(0.05) : Color.primary.opacity(0.025))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(
                        isSelected
                            ? mode.accentColor.opacity(0.82)
                            : (isHovered ? Color.primary.opacity(0.18) : Color.primary.opacity(0.08)),
                        lineWidth: isSelected ? 1.5 : 0.9
                    )
            )
            .scaleEffect(isSelected ? 1.0 : (isHovered ? 1.01 : 0.995))
            .animation(.spring(response: 0.28, dampingFraction: 0.76), value: isSelected)
            .animation(.easeOut(duration: 0.16), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            uiState.setHovered(.clickMode(mode), hovering: inside)
        }
        .help(mode.subtitle)
    }

    private func applyClickMode(_ mode: SettingsClickMode) {
        switch mode {
        case .smartRoute:
            appState.config.showHUDWhenNoRuleMatches = false
            appState.setRoutingModeAuto()
        case .askWhenUnmatched:
            appState.config.showHUDWhenNoRuleMatches = true
            appState.setRoutingModeAuto()
        case .alwaysAsk:
            appState.setRoutingModeAlwaysAsk()
        }
    }

    // MARK: - 3. 纯文本与剪贴板（左侧微缩动效画框 + 右侧 Apple Switch 行）

    private var smartCaptureSection: some View {
        let magnet = appState.config.longPressMagnet
        let showExclusions = magnet.isEnabled || magnet.triggerOnTextSelection

        return glassSectionCard {
            VStack(alignment: .leading, spacing: 11) {
                sectionHeader(title: "纯文本与剪贴板", icon: "sparkles.rectangle.stack")

                // 行 1：长按左键吸附纯文本
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        LongPressDemoStage(
                            phase: uiState.longPressPhase,
                            isEnabled: magnet.isEnabled
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("长按左键吸附纯文本")
                                .font(.system(size: 13, weight: .semibold))
                            Text("原地按住不动，滑手松开即开")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 6)

                        if magnet.isEnabled && !isCompact {
                            holdDurationPicker
                                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                        }

                        Toggle("", isOn: Binding(
                            get: { appState.config.longPressMagnet.isEnabled },
                            set: { enabled in
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    appState.config.longPressMagnet.isEnabled = enabled
                                }
                                appState.saveConfig()
                                if enabled {
                                    uiState.triggerOnce(.longPress)
                                    if !AccessibilityPermissionHelper.isTrusted {
                                        AccessibilityPermissionHelper.requestAuthorizationAndOpenSettings()
                                    }
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .contentShape(Rectangle())
                    .onHover { inside in
                        uiState.setHovered(.longPress, hovering: inside)
                    }

                    if magnet.isEnabled && isCompact {
                        HStack {
                            Text("触发时长")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)
                            Spacer()
                            holdDurationPicker
                        }
                        .padding(.leading, 74)
                    }
                }

                hairlineDivider

                // 行 2：划词选中即弹（适合未装 OpenClip / PopClip 用户）
                HStack(spacing: 12) {
                    SelectionDemoStage(
                        phase: uiState.selectionPhase,
                        isEnabled: magnet.triggerOnTextSelection
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("划词选中网址弹出")
                                .font(.system(size: 13, weight: .semibold))
                            if !isCompact {
                                Text("无划词工具推荐")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundColor(.secondary)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(Color.primary.opacity(0.06))
                                    .clipShape(Capsule())
                            }
                        }
                        Text("拖选或双击选中即弹，不覆盖剪贴板")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    Toggle("", isOn: Binding(
                        get: { appState.config.longPressMagnet.triggerOnTextSelection },
                        set: { enabled in
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                appState.config.longPressMagnet.triggerOnTextSelection = enabled
                            }
                            appState.saveConfig()
                            if enabled {
                                uiState.triggerOnce(.selection)
                                if !AccessibilityPermissionHelper.isTrusted {
                                    AccessibilityPermissionHelper.requestAuthorizationAndOpenSettings()
                                }
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }
                .contentShape(Rectangle())
                .onHover { inside in
                    uiState.setHovered(.selection, hovering: inside)
                }

                hairlineDivider

                // 行 3：复制链接顶部浮条（始终 / 双击自定义快捷键 / 关闭）
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        ClipboardDropDemoStage(
                            phase: uiState.clipboardPhase,
                            mode: appState.config.clipboardDropBarMode
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text("复制链接顶部浮条")
                                .font(.system(size: 13, weight: .semibold))
                            Text("菜单栏下方滑落多链接浏览器排")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 6)

                        Picker("", selection: Binding(
                            get: { appState.config.clipboardDropBarMode },
                            set: { mode in
                                appState.stopRecordingClipboardShortcut()
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    appState.config.clipboardDropBarMode = mode
                                }
                                appState.saveConfig()
                                if mode != .disabled {
                                    uiState.triggerOnce(.clipboard)
                                }
                            }
                        )) {
                            ForEach(ClipboardDropBarTriggerMode.allCases) { mode in
                                Text(mode.displayTitle).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: isCompact ? 176 : 216)
                    }
                    .contentShape(Rectangle())
                    .onHover { inside in
                        uiState.setHovered(.clipboard, hovering: inside)
                    }

                    // 选中「双击快捷键」时平滑展开紧凑录制条
                    if appState.config.clipboardDropBarMode == .doubleHotkey {
                        HStack(spacing: 8) {
                            Text("快速连按两下")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)

                            Button {
                                if appState.isRecordingClipboardShortcut {
                                    appState.stopRecordingClipboardShortcut()
                                } else {
                                    appState.beginRecordingClipboardShortcut()
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: appState.isRecordingClipboardShortcut ? "record.circle" : "keyboard")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundColor(appState.isRecordingClipboardShortcut ? .accentColor : .secondary)
                                    Text(
                                        appState.isRecordingClipboardShortcut
                                            ? "请按下组合键…（Esc 取消）"
                                            : appState.config.clipboardDropBarShortcut.displayString
                                    )
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(
                                            appState.isRecordingClipboardShortcut
                                                ? Color.accentColor.opacity(0.16)
                                                : Color.primary.opacity(0.07)
                                        )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(
                                            appState.isRecordingClipboardShortcut
                                                ? Color.accentColor
                                                : Color.primary.opacity(0.14),
                                            lineWidth: appState.isRecordingClipboardShortcut ? 1.4 : 0.8
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .help("点击后按下任意带 ⌘ / ⌥ / ⌃ 的组合键即可自定义")

                            if !appState.config.clipboardDropBarShortcut.isDefaultCommandC {
                                Button("恢复 ⌘C") {
                                    appState.stopRecordingClipboardShortcut()
                                    appState.config.clipboardDropBarShortcut = .defaultCommandC
                                    appState.saveConfig()
                                }
                                .controlSize(.small)
                            }

                            Spacer()

                            if !appState.config.clipboardDropBarShortcut.isDefaultCommandC && !appState.isAccessibilityTrusted {
                                Text("需先授权辅助功能")
                                    .font(.caption2)
                                    .foregroundColor(.orange)
                            }
                        }
                        .padding(.leading, 74)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }

                // 排除应用紧凑单行流（开启长按或划词时优雅显现）
                if showExclusions {
                    hairlineDivider
                    excludedAppsStrip
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private var holdDurationPicker: some View {
        Picker("", selection: Binding(
            get: { nearestHoldDurationPreset(appState.config.longPressMagnet.holdDuration) },
            set: { val in
                appState.config.longPressMagnet.holdDuration = val
                appState.saveConfig()
                uiState.triggerOnce(.longPress)
            }
        )) {
            Text("0.35s").tag(0.35)
            Text("0.45s").tag(0.45)
            Text("0.60s").tag(0.60)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 146)
        .help("长按吸附触发时长（0.35s 偏快 / 0.45s 适中 / 0.60s 防误触）")
    }

    private var excludedAppsStrip: some View {
        let visibleExcludedIds = appState.config.longPressMagnet.excludedBundleIds.filter {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
        }

        return HStack(spacing: 8) {
            Text("排除应用")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.secondary)
                .fixedSize()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    if visibleExcludedIds.isEmpty {
                        Text("无")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary.opacity(0.75))
                    } else {
                        ForEach(visibleExcludedIds, id: \.self) { bid in
                            HStack(spacing: 4) {
                                AppIconView(
                                    bundleId: bid,
                                    appPath: NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid)?.path,
                                    fallbackSymbol: "app.dashed",
                                    size: 13
                                )
                                Text(resolveExcludedAppName(bundleId: bid))
                                    .font(.system(size: 11))
                                    .lineLimit(1)
                                Button {
                                    appState.removeMagnetExcludedApp(bundleId: bid)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(Capsule())
                            .help("\(bid)（点击 × 移出排除）")
                        }
                    }
                }
            }

            Button {
                presentExcludeAppPickerMenu()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.primary.opacity(0.8))
                    .frame(width: 22, height: 22)
                    .background(Color.primary.opacity(0.07))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("添加不想触发吸附的应用")

            Button("重置") {
                appState.resetMagnetExcludedApps()
            }
            .font(.system(size: 11))
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .help("恢复默认开发与设计软件排除名单")
        }
    }

    // MARK: - 4. 链接追踪参数净化（实景洗干净动效 + 折叠参数抽屉）

    private var trackingCleanSection: some View {
        let isCleanOn = appState.config.trackingClean.isEnabled

        return glassSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    sectionHeader(title: "链接追踪参数净化", icon: "sparkles")
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { appState.config.trackingClean.isEnabled },
                        set: { enabled in
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                                appState.config.trackingClean.isEnabled = enabled
                            }
                            appState.saveConfig()
                            if enabled {
                                uiState.triggerOnce(.trackingClean)
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                // 实景洗干净对比动画条（悬停自动重演）
                TrackingCleanLiveStage(
                    isEnabled: isCleanOn,
                    sweepPhase: uiState.trackingSweepPhase
                )
                .onHover { inside in
                    if isCleanOn {
                        uiState.setHovered(.trackingClean, hovering: inside)
                    }
                }

                // 3 颗极简保护盾徽章，一眼安心
                HStack(spacing: 6) {
                    shieldBadge("OAuth 登录免伤")
                    shieldBadge("视频进度保留")
                    if !isCompact {
                        shieldBadge("小红书防失效")
                    }
                    Spacer()
                }

                // 原生折叠行：自定义参数管理（平时干净折叠）
                if isCleanOn {
                    hairlineDivider

                    Button {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                            uiState.isTrackingParamsExpanded.toggle()
                        }
                    } label: {
                        HStack {
                            Text("管理净化参数")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.primary.opacity(0.86))
                            Text("\(appState.config.trackingClean.stripQueryParams.count) 项")
                                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(Capsule())
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.secondary)
                                .rotationEffect(.degrees(uiState.isTrackingParamsExpanded ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if uiState.isTrackingParamsExpanded {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                GlassTextField(
                                    placeholder: "新增剥离参数名（如 ref_id）",
                                    text: $appState.newTrackingParam,
                                    onSubmit: { addTrackingParam() }
                                )
                                Button("添加") { addTrackingParam() }
                                    .controlSize(.small)
                                    .disabled(appState.newTrackingParam.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                Button("恢复默认") {
                                    appState.config.trackingClean.stripQueryParams = TrackingCleanConfig.defaultParams
                                    appState.saveConfig()
                                    appState.showBanner("已恢复默认追踪参数列表")
                                }
                                .controlSize(.small)
                            }

                            ScrollView {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 106), spacing: 6)], alignment: .leading, spacing: 6) {
                                    ForEach(appState.config.trackingClean.stripQueryParams, id: \.self) { param in
                                        HStack(spacing: 4) {
                                            Text(param)
                                                .font(.system(size: 11, design: .monospaced))
                                                .lineLimit(1)
                                            Spacer(minLength: 2)
                                            Button {
                                                appState.config.trackingClean.stripQueryParams.removeAll { $0 == param }
                                                appState.saveConfig()
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 8.5, weight: .bold))
                                                    .foregroundColor(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3.5)
                                        .background(Color.primary.opacity(0.06))
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    }
                                }
                                .padding(2)
                            }
                            .frame(maxHeight: 120)
                        }
                        .padding(.top, 2)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
        }
    }

    private func shieldBadge(_ text: String) -> some View {
        HStack(spacing: 3.5) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 9.5))
                .foregroundColor(.green.opacity(0.88))
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.green.opacity(0.08))
        .clipShape(Capsule())
    }

    // MARK: - 5. 联动、配置与关于（极简收口）

    private var advancedAndBackupSection: some View {
        glassSectionCard {
            VStack(alignment: .leading, spacing: 10) {
                // 原生折叠行：linkflow:// 快捷协议书签
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        uiState.isDeepLinkExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "link")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.accentColor)
                            .frame(width: 16)
                        Text("linkflow:// 快捷协议与浏览器书签")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(.primary.opacity(0.9))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.secondary)
                            .rotationEffect(.degrees(uiState.isDeepLinkExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if uiState.isDeepLinkExpanded {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("linkflow://open?browser=Safari&url=<编码网址>")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)

                        HStack(spacing: 8) {
                            Button("复制「送往 Safari」书签") {
                                let bm = "javascript:location.href='linkflow://open?browser=Safari&url='+encodeURIComponent(location.href);"
                                appState.copyToClipboard(bm)
                                appState.showBanner("已复制书签脚本，粘贴为浏览器书签即可一键跳 Safari")
                            }
                            .controlSize(.small)

                            Button("复制「呼出小窗」书签") {
                                let bm = "javascript:location.href='linkflow://open?hud=1&url='+encodeURIComponent(location.href);"
                                appState.copyToClipboard(bm)
                                appState.showBanner("已复制书签脚本，点击即可唤出 LinkFlow 选择器")
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.leading, 24)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                hairlineDivider

                // 紧凑工具按钮行：备份 + GitHub
                HStack(spacing: 8) {
                    Button {
                        appState.exportConfigInteractive()
                    } label: {
                        Label("导出配置", systemImage: "square.and.arrow.up")
                    }
                    .controlSize(.small)

                    Button {
                        appState.importConfigInteractive()
                    } label: {
                        Label("导入配置", systemImage: "square.and.arrow.down")
                    }
                    .controlSize(.small)

                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([appState.configStore.configFileURL])
                    } label: {
                        Label(isCompact ? "目录" : "打开目录", systemImage: "folder")
                    }
                    .controlSize(.small)
                    .help(appState.configStore.configFileURL.path)

                    Spacer()

                    Button {
                        NSWorkspace.shared.open(UpdateService.releasesPageURL)
                    } label: {
                        Label("GitHub", systemImage: "safari")
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - 动态更新操作卡（有新版本/下载中/失败时自动显现）

    @ViewBuilder
    private var updateActionCard: some View {
        glassSectionCard {
            switch updateManager.phase {
            case .available(let release):
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundColor(.green)
                        Text("发现新版本 \(release.name)")
                            .font(.system(size: 13, weight: .semibold))
                        if let bytes = release.assetSize, bytes > 0 {
                            Text(String(format: "· %.2f MB", Double(bytes) / (1024 * 1024)))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("发布页") {
                            NSWorkspace.shared.open(release.htmlURL)
                        }
                        .controlSize(.small)
                        Button("立即更新") {
                            updateManager.startDownloadAndInstall(release)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    if !release.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        ScrollView {
                            Text(release.body)
                                .font(.system(size: 11.5))
                                .foregroundColor(.primary.opacity(0.86))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                        .frame(maxHeight: 96)
                        .padding(9)
                        .background(Color.primary.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }

            case .downloading(let release, let progress):
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("正在下载 \(release.assetName ?? "LinkFlow v\(release.version)")…")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Text("\(Int(progress * 100))%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.secondary)
                        Button("取消") {
                            updateManager.cancelDownload()
                        }
                        .controlSize(.small)
                    }
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                }

            case .installing:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在解压并无缝替换重启 LinkFlow…")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }

            case .failed(let message):
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundColor(.primary.opacity(0.88))
                    Spacer()
                    Button("前往 GitHub") {
                        NSWorkspace.shared.open(UpdateService.releasesPageURL)
                    }
                    .controlSize(.small)
                }

            default:
                EmptyView()
            }
        }
    }

    // MARK: - Helpers & Shared Card Container

    private func sectionHeader(title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.secondary)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.primary.opacity(0.9))
        }
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 0.7)
    }

    private func glassSectionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(colorScheme == .light ? Color.white.opacity(0.46) : Color.primary.opacity(0.055))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(colorScheme == .light ? Color.black.opacity(0.09) : Color.primary.opacity(0.11), lineWidth: 1)
            )
    }

    private func addTrackingParam() {
        let trimmed = appState.newTrackingParam.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !appState.config.trackingClean.stripQueryParams.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            appState.config.trackingClean.stripQueryParams.append(trimmed)
            appState.saveConfig()
        }
        appState.newTrackingParam = ""
    }

    private func nearestHoldDurationPreset(_ value: Double) -> Double {
        let presets = [0.35, 0.45, 0.60]
        return presets.min(by: { abs($0 - value) < abs($1 - value) }) ?? 0.45
    }

    private func resolveExcludedAppName(bundleId: String) -> String {
        if let app = appState.installedApps.first(where: { $0.bundleId?.caseInsensitiveCompare(bundleId) == .orderedSame }) {
            return app.name
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            return BrowserScanner.resolveDisplayName(for: url, bundle: Bundle(url: url))
        }
        let known: [String: String] = [
            "com.apple.Terminal": "终端",
            "com.googlecode.iterm2": "iTerm2",
            "dev.warp.Warp-Stable": "Warp",
            "com.microsoft.VSCode": "VS Code",
            "com.todesktop.230313mzl4w4u92": "Cursor",
            "com.apple.dt.Xcode": "Xcode",
            "com.figma.Desktop": "Figma",
            "com.adobe.Photoshop": "Photoshop"
        ]
        return known[bundleId] ?? bundleId.split(separator: ".").last.map(String.init) ?? bundleId
    }

    private func presentExcludeAppPickerMenu() {
        let excludedSet = Set(appState.config.longPressMagnet.excludedBundleIds.map { $0.lowercased() })
        let candidates = appState.installedApps.filter { app in
            guard let bid = app.bundleId, !bid.isEmpty else { return false }
            return bid.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) != .orderedSame
                && !excludedSet.contains(bid.lowercased())
        }

        let menu = NSMenu()
        if candidates.isEmpty {
            let empty = NSMenuItem(title: "暂无可添加的应用", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for app in candidates {
                guard let bid = app.bundleId else { continue }
                let item = SettingsMenuHelper.item(app.name, bundleId: bid, appPath: app.appPath) {
                    appState.addMagnetExcludedApp(bundleId: bid)
                }
                menu.addItem(item)
            }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

private final class SettingsMenuBox: NSObject {
    let handler: @MainActor () -> Void
    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }
}

@MainActor
private final class SettingsMenuHelper: NSObject {
    static let shared = SettingsMenuHelper()

    static func item(
        _ title: String,
        bundleId: String? = nil,
        appPath: String? = nil,
        action: @escaping @MainActor () -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(invoke(_:)), keyEquivalent: "")
        item.target = shared
        item.representedObject = SettingsMenuBox(action)
        if let bundleId, let icon = AppIconCache.icon(bundleId: bundleId, appPath: appPath) {
            let copy = icon.copy() as? NSImage
            copy?.size = NSSize(width: 16, height: 16)
            item.image = copy
        }
        return item
    }

    @objc private func invoke(_ sender: NSMenuItem) {
        if let box = sender.representedObject as? SettingsMenuBox {
            box.handler()
        }
    }
}
