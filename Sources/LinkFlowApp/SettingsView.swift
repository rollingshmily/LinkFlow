import AppKit
import LinkFlowCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var updateManager: UpdateManager
    @Environment(\.colorScheme) private var colorScheme

    init(appState: AppState) {
        self.appState = appState
        self._updateManager = ObservedObject(wrappedValue: appState.updateManager)
    }

    private static let checkTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("通用与净化")
                        .font(.system(size: 22, weight: .bold))
                    Text("配置系统接管、自动更新、HUD 快捷选择器以及网址追踪参数净化")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }

                // 1. 默认浏览器状态卡片
                settingsCard(title: "系统默认浏览器接管", icon: "safari") {
                    HStack(spacing: 12) {
                        Image(systemName: appState.defaultBrowserStatus.isLinkFlowDefault ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 24))
                            .foregroundColor(appState.defaultBrowserStatus.isLinkFlowDefault ? .green : .orange)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(
                                appState.defaultBrowserStatus.isLinkFlowDefault
                                    ? "LinkFlow 已成为系统默认浏览器"
                                    : "当前系统默认浏览器：\(appState.defaultBrowserStatus.currentBrowserName)"
                            )
                            .font(.system(size: 13, weight: .semibold))
                            Text("只有将 LinkFlow 设为默认浏览器，macOS 才会把外部软件点击的链接交给它按规则分流。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        if !appState.defaultBrowserStatus.isLinkFlowDefault {
                            Button("一键设为默认") {
                                appState.setAsDefaultBrowser()
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        Button("打开系统设置") {
                            DefaultBrowserHelper.openSystemDefaultBrowserSettings()
                        }
                    }
                }

                // 2. 软件版本与自动更新卡片
                settingsCard(title: "软件版本与更新", icon: "arrow.triangle.2.circlepath") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text("当前版本：v\(UpdateService.currentAppVersion)")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    updateStatusPill
                                }
                                Text("自动检测 GitHub Releases 新版本，支持一键下载并无感替换重启。")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            Button {
                                NSWorkspace.shared.open(UpdateService.releasesPageURL)
                            } label: {
                                Label("GitHub", systemImage: "safari")
                            }

                            Button {
                                Task {
                                    await updateManager.checkForUpdates(userInitiated: true)
                                }
                            } label: {
                                Label("检查更新", systemImage: "arrow.clockwise")
                            }
                            .disabled(isCheckingOrBusy)
                        }

                        Toggle("启动时自动静默检查新版本", isOn: $updateManager.autoCheckEnabled)

                        // 动态更新操作与更新日志区域
                        updateActionArea
                    }
                }

                // 3. 启动与 HUD 快捷选择器
                settingsCard(title: "运行与快捷选择器（HUD）", icon: "rectangle.grid.3x2") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("登录 macOS 时自动在菜单栏后台启动", isOn: Binding(
                            get: { appState.launchAtLogin },
                            set: { appState.toggleLaunchAtLogin($0) }
                        ))

                        Toggle("每次点击外部链接都弹出 HUD 选择器（询问模式）", isOn: Binding(
                            get: { appState.config.alwaysAskWithHUD },
                            set: { enabled in
                                if enabled {
                                    appState.setRoutingModeAlwaysAsk()
                                } else {
                                    appState.setRoutingModeAuto()
                                }
                            }
                        ))

                        Toggle("当链接未命中任何规则时，弹出 HUD 选择器手动挑选", isOn: Binding(
                            get: { appState.config.showHUDWhenNoRuleMatches },
                            set: {
                                appState.config.showHUDWhenNoRuleMatches = $0
                                appState.saveConfig()
                            }
                        ))

                        HStack {
                            Text("按住以下快捷键点击链接时，强制弹出 HUD 选择器：")
                                .font(.system(size: 13))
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
                            .frame(width: 170)
                        }

                        Divider().opacity(0.4)

                        // 复制链接顶部灵动浮条开关（始终弹出 / 双击自定义快捷键 / 关闭）
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("复制链接时弹出顶部灵动浮条")
                                        .font(.system(size: 13))
                                    Text("检测到剪贴板含网址时，在菜单栏下方滑落多链接浏览器浮条（全局接管与询问模式均生效）")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { appState.config.clipboardDropBarMode },
                                    set: { mode in
                                        appState.stopRecordingClipboardShortcut()
                                        appState.config.clipboardDropBarMode = mode
                                        appState.saveConfig()
                                    }
                                )) {
                                    ForEach(ClipboardDropBarTriggerMode.allCases) { mode in
                                        Text(mode.displayTitle).tag(mode)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 240)
                            }

                            if appState.config.clipboardDropBarMode == .doubleHotkey {
                                HStack(spacing: 10) {
                                    Text("触发方式：快速连按两下")
                                        .font(.system(size: 12))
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
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundColor(appState.isRecordingClipboardShortcut ? .accentColor : .secondary)
                                            Text(
                                                appState.isRecordingClipboardShortcut
                                                    ? "请按下组合键…（Esc 取消）"
                                                    : appState.config.clipboardDropBarShortcut.displayString
                                            )
                                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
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
                                        Text("自定义非 ⌘C 快捷键需开启下方辅助功能权限")
                                            .font(.caption2)
                                            .foregroundColor(.orange)
                                    }
                                }
                            }
                        }
                    }
                }

                // 4. 纯文本链接智能吸附（长按左键 & 可选划词触发）
                settingsCard(title: "纯文本链接智能吸附", icon: "link.circle") {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("长按鼠标左键原地吸附附近未高亮链接", isOn: Binding(
                                get: { appState.config.longPressMagnet.isEnabled },
                                set: { enabled in
                                    appState.config.longPressMagnet.isEnabled = enabled
                                    appState.saveConfig()
                                    if enabled && !AccessibilityPermissionHelper.isTrusted {
                                        AccessibilityPermissionHelper.requestAuthorizationAndOpenSettings()
                                    }
                                }
                            ))
                            Text("原地按住不动即可吸附光标附近链接（支持跨行、粘连双链与同行多链接），可顺势滑到浏览器图标松手秒开；拖选时自动退让，不与 OpenClip / PopClip 冲突。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("划词选中网址后自动弹出浮条（未装 OpenClip / PopClip 时推荐）", isOn: Binding(
                                get: { appState.config.longPressMagnet.triggerOnTextSelection },
                                set: { enabled in
                                    appState.config.longPressMagnet.triggerOnTextSelection = enabled
                                    appState.saveConfig()
                                    if enabled && !AccessibilityPermissionHelper.isTrusted {
                                        AccessibilityPermissionHelper.requestAuthorizationAndOpenSettings()
                                    }
                                }
                            ))
                            Text("拖选或双击/三击选中含网址的纯文本后松手即弹，纯只读无障碍读取绝不覆盖剪贴板；选中普通文字或浏览器地址栏时 100% 静默。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        // 辅助功能权限状态条
                        HStack(spacing: 10) {
                            Circle()
                                .fill(appState.isAccessibilityTrusted ? Color.green : Color.orange)
                                .frame(width: 8, height: 8)
                            Text(
                                appState.isAccessibilityTrusted
                                    ? "辅助功能权限已就绪（纯只读查询，不拦截鼠标事件）"
                                    : "需要「辅助功能」权限读取光标下或选中链接（若更新后未生效，重拨开关即可）"
                            )
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(appState.isAccessibilityTrusted ? .primary.opacity(0.85) : .orange)

                            Spacer()

                            if !appState.isAccessibilityTrusted {
                                Button("前往授权") {
                                    AccessibilityPermissionHelper.requestAuthorizationAndOpenSettings()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }

                            Button("刷新状态") {
                                appState.refreshAccessibilityStatus()
                            }
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(appState.isAccessibilityTrusted ? Color.green.opacity(0.08) : Color.orange.opacity(0.11))
                        )

                        if appState.config.longPressMagnet.isEnabled {
                            // 触发时长调节
                            HStack(spacing: 12) {
                                Text("长按触发时长")
                                    .font(.system(size: 12.5))
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { nearestHoldDurationPreset(appState.config.longPressMagnet.holdDuration) },
                                    set: { val in
                                        appState.config.longPressMagnet.holdDuration = val
                                        appState.saveConfig()
                                    }
                                )) {
                                    Text("偏快 (0.35s)").tag(0.35)
                                    Text("适中 (0.45s)").tag(0.45)
                                    Text("防误触 (0.60s)").tag(0.60)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .frame(width: 250)
                            }
                        }

                        if appState.config.longPressMagnet.isEnabled || appState.config.longPressMagnet.triggerOnTextSelection {
                            // 排除应用名单（对长按与划词共同生效）
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("排除应用名单（在这些应用中自动静默不触发）")
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Button {
                                        presentExcludeAppPickerMenu()
                                    } label: {
                                        Label("添加应用", systemImage: "plus")
                                    }
                                    .controlSize(.small)

                                    Button("恢复默认") {
                                        appState.resetMagnetExcludedApps()
                                    }
                                    .controlSize(.small)
                                }

                                let visibleExcludedIds = appState.config.longPressMagnet.excludedBundleIds.filter {
                                    NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
                                }
                                if visibleExcludedIds.isEmpty {
                                    Text("当前本机暂无已排除的已安装应用，可点击右上角「+ 添加应用」。")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                } else {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 6)], alignment: .leading, spacing: 6) {
                                        ForEach(visibleExcludedIds, id: \.self) { bid in
                                            let displayName = resolveExcludedAppName(bundleId: bid)
                                            HStack(spacing: 5) {
                                                AppIconView(
                                                    bundleId: bid,
                                                    appPath: NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid)?.path,
                                                    fallbackSymbol: "app.dashed",
                                                    size: 14
                                                )
                                                Text(displayName)
                                                    .font(.system(size: 11.5))
                                                    .lineLimit(1)
                                                Spacer(minLength: 2)
                                                Button {
                                                    appState.removeMagnetExcludedApp(bundleId: bid)
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 9, weight: .bold))
                                                        .foregroundColor(.secondary)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.primary.opacity(0.06))
                                            .clipShape(RoundedRectangle(cornerRadius: 6))
                                            .help(bid)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 5. 链接追踪参数净化
                settingsCard(title: "链接追踪参数净化（OAuth 认证链接自动保护）", icon: "sparkles") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("自动剥离网址中的追踪参数（如 utm_*、fbclid、spm_id_from、vd_source 等）", isOn: Binding(
                            get: { appState.config.trackingClean.isEnabled },
                            set: {
                                appState.config.trackingClean.isEnabled = $0
                                appState.saveConfig()
                            }
                        ))

                        Text("已内置双重保护：① 所有 OAuth / 登录回调链接（如 /oauth、/authorize、redirect_uri 等）自动原样透传；② 自动保留 YouTube 的 v/t/list、B 站的 p/t 及小红书的 xsec_token。")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        if appState.config.trackingClean.isEnabled {
                            HStack(spacing: 8) {
                                GlassTextField(
                                    placeholder: "新增自定义剥离参数名（如 ref_id）",
                                    text: $appState.newTrackingParam,
                                    onSubmit: { addTrackingParam() }
                                )
                                Button("添加参数") { addTrackingParam() }
                                    .disabled(appState.newTrackingParam.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                Button("恢复默认列表") {
                                    appState.config.trackingClean.stripQueryParams = TrackingCleanConfig.defaultParams
                                    appState.saveConfig()
                                    appState.showBanner("已恢复默认追踪参数列表")
                                }
                            }

                            ScrollView {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], alignment: .leading, spacing: 6) {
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
                                                    .font(.system(size: 9, weight: .bold))
                                                    .foregroundColor(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.primary.opacity(0.06))
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                    }
                                }
                                .padding(4)
                            }
                            .frame(maxHeight: 130)
                        }
                    }
                }

                // 5. 自定义协议与联动
                settingsCard(title: "linkflow:// 快捷协议联动", icon: "link") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("可配合 Raycast、快捷指令或浏览器书签栏一键跨浏览器发送当前页面：")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Text("linkflow://open?browser=Safari&url=<编码后的网址>")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundColor(.primary.opacity(0.88))
                            .textSelection(.enabled)

                        HStack(spacing: 10) {
                            Button("复制「发送到 Safari」浏览器书签脚本") {
                                let bm = "javascript:location.href='linkflow://open?browser=Safari&url='+encodeURIComponent(location.href);"
                                appState.copyToClipboard(bm)
                                appState.showBanner("已复制书签脚本，粘贴为 Chrome 书签网址即可一键跳 Safari")
                            }
                            Button("复制「弹出选择器」书签脚本") {
                                let bm = "javascript:location.href='linkflow://open?hud=1&url='+encodeURIComponent(location.href);"
                                appState.copyToClipboard(bm)
                                appState.showBanner("已复制书签脚本，点击即可唤出 LinkFlow 选择器")
                            }
                        }
                    }
                }

                // 6. 配置文件管理
                settingsCard(title: "本地配置与备份", icon: "doc.text") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(appState.configStore.configFileURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)

                        HStack(spacing: 10) {
                            Button("在 Finder 中显示") {
                                NSWorkspace.shared.activateFileViewerSelecting([appState.configStore.configFileURL])
                            }
                            Button("导出配置 JSON…") {
                                appState.exportConfigInteractive()
                            }
                            Button("导入配置 JSON…") {
                                appState.importConfigInteractive()
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 20)
        }
        .onDisappear {
            appState.stopRecordingClipboardShortcut()
        }
    }

    private var isCheckingOrBusy: Bool {
        switch updateManager.phase {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    @ViewBuilder
    private var updateStatusPill: some View {
        switch updateManager.phase {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("正在检查…")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }
        case .upToDate(let date):
            Text("已是最新版 · \(Self.checkTimeFormatter.string(from: date))")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(.green)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.green.opacity(0.15))
                .clipShape(Capsule())
        case .available(let release):
            Text("有新版本 v\(release.version)")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.green.opacity(0.85))
                .clipShape(Capsule())
        case .downloading(_, let progress):
            Text("下载中 \(Int(progress * 100))%")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.85))
                .clipShape(Capsule())
        case .installing:
            Text("正在安装并重启…")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.orange.opacity(0.85))
                .clipShape(Capsule())
        case .failed:
            Text("检查/更新失败")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.red.opacity(0.8))
                .clipShape(Capsule())
        }
    }

    @ViewBuilder
    private var updateActionArea: some View {
        switch updateManager.phase {
        case .available(let release):
            VStack(alignment: .leading, spacing: 10) {
                Divider().opacity(0.5)
                HStack {
                    Text("发现新版本：\(release.name)")
                        .font(.system(size: 13, weight: .semibold))
                    if let bytes = release.assetSize, bytes > 0 {
                        Text(String(format: "·  %.2f MB", Double(bytes) / (1024 * 1024)))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("前往发布页") {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    Button("立即下载并自动更新") {
                        updateManager.startDownloadAndInstall(release)
                    }
                    .buttonStyle(.borderedProminent)
                }

                if !release.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ScrollView {
                        Text(release.body)
                            .font(.system(size: 11.5))
                            .foregroundColor(.primary.opacity(0.86))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 110)
                    .padding(10)
                    .background(Color.primary.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }

        case .downloading(let release, let progress):
            VStack(alignment: .leading, spacing: 8) {
                Divider().opacity(0.5)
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
                Text("正在解压更新包、清除隔离标记并无缝重启 LinkFlow，请稍候…")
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
                Button("前往 GitHub 下载") {
                    NSWorkspace.shared.open(UpdateService.releasesPageURL)
                }
                .controlSize(.small)
            }
            .padding(10)
            .background(Color.orange.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 8))

        default:
            EmptyView()
        }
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

    private func settingsCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colorScheme == .light ? Color.white.opacity(0.46) : Color.primary.opacity(0.055))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(colorScheme == .light ? Color.black.opacity(0.09) : Color.primary.opacity(0.11), lineWidth: 1)
        )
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
