import AppKit
import LinkFlowCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class RuleEditorViewModel: ObservableObject, Identifiable {
    let id = UUID()
    let isNew: Bool
    @Published var rule: RoutingRule
    @Published var customAppNameInput: String = ""
    @Published var useCustomTargetApp: Bool
    @Published var appPickerModel: AppPickerViewModel?

    init(initialRule: RoutingRule, isNew: Bool, installedBrowsers: [InstalledBrowser]) {
        self.rule = initialRule
        self.isNew = isNew
        let isKnownBrowser = installedBrowsers.contains { $0.bundleId == initialRule.target.bundleId }
        self.useCustomTargetApp = !isKnownBrowser && !initialRule.target.bundleId.isEmpty
    }
}

@MainActor
final class AppPickerViewModel: ObservableObject, Identifiable {
    let id = UUID()
    @Published var searchText: String = ""
    @Published var selectedMatchers: [SourceAppMatcher]

    init(selectedMatchers: [SourceAppMatcher]) {
        self.selectedMatchers = selectedMatchers
    }
}

struct RulesView: View {
    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    var availableWidth: CGFloat = 720

    private var isCompact: Bool { availableWidth < 560 }
    private var glassCardFill: Color {
        colorScheme == .light ? Color.white.opacity(0.46) : Color.primary.opacity(0.055)
    }
    private var glassCardStroke: Color {
        colorScheme == .light ? Color.black.opacity(0.09) : Color.primary.opacity(0.11)
    }

    private var filteredRules: [RoutingRule] {
        let q = appState.rulesSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.config.rules }
        return appState.config.rules.filter { rule in
            rule.displayTitle.lowercased().contains(q)
                || rule.conditionSummary.lowercased().contains(q)
                || rule.target.summaryLabel.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.horizontal, isCompact ? 16 : 20)
                .padding(.top, 6)
                .padding(.bottom, 12)

            Divider().opacity(0.6)

            if appState.config.rules.isEmpty {
                emptyStateView
            } else {
                HStack(spacing: 8) {
                    Text("自定义分流规则（\(appState.config.rules.count)）")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.secondary)
                    if !isCompact {
                        Text("·  左选来源应用，右选目标浏览器，即选即生效，支持拖拽排序")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary.opacity(0.75))
                            .lineLimit(1)
                    }
                    Spacer()
                    if appState.config.isPaused {
                        Label("已暂停", systemImage: "pause.circle.fill")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.orange)
                    }
                }
                .padding(.horizontal, isCompact ? 18 : 22)
                .padding(.top, 12)
                .padding(.bottom, 4)

                List {
                    ForEach(filteredRules) { rule in
                        RuleCardRow(
                            appState: appState,
                            rule: rule,
                            isCompact: isCompact,
                            onOpenAdvanced: {
                                appState.refreshEnvironment()
                                appState.activeRuleEditorModel = RuleEditorViewModel(
                                    initialRule: rule,
                                    isNew: false,
                                    installedBrowsers: appState.installedBrowsers
                                )
                            }
                        )
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 5, leading: isCompact ? 16 : 20, bottom: 5, trailing: isCompact ? 16 : 20))
                    }
                    .onMove { source, dest in
                        guard appState.rulesSearchText.isEmpty else { return }
                        appState.moveRules(from: source, to: dest)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .sheet(item: $appState.activeRuleEditorModel) { editorModel in
            RuleEditorSheet(
                appState: appState,
                viewModel: editorModel,
                onSave: { saved in
                    if editorModel.isNew {
                        appState.addRule(saved)
                    } else {
                        appState.updateRule(saved)
                    }
                    appState.activeRuleEditorModel = nil
                },
                onCancel: {
                    appState.activeRuleEditorModel = nil
                }
            )
        }
    }

    private var headerSection: some View {
        VStack(spacing: 14) {
            // 顶部标题与主按钮
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("分流规则")
                        .font(.system(size: 22, weight: .bold))
                    if !isCompact {
                        Text("为不同应用指定默认打开的浏览器，点击即生效")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                Menu {
                    Menu("开发与 AI 工具") {
                        Button("本地调试（localhost / 127.0.0.1）→ Chrome") {
                            appState.addDomainBrowserPreset(domains: "localhost, 127.0.0.1", preferBundleId: "com.google.Chrome")
                        }
                        Button("代码托管（GitHub / GitLab）→ Chrome") {
                            appState.addDomainBrowserPreset(domains: "github.com, gitlab.com", preferBundleId: "com.google.Chrome")
                        }
                        Button("云服务控制台（Cloudflare / Vercel / AWS）→ Chrome") {
                            appState.addDomainBrowserPreset(domains: "cloudflare.com, vercel.com, console.aws.amazon.com", preferBundleId: "com.google.Chrome")
                        }
                        Button("AI 平台（OpenAI / Claude / Gemini）→ Chrome") {
                            appState.addDomainBrowserPreset(domains: "openai.com, chatgpt.com, claude.ai, gemini.google.com", preferBundleId: "com.google.Chrome")
                        }
                    }

                    Menu("常用网站分流") {
                        Button("Apple 与 iCloud 生态 → Safari") {
                            appState.addDomainBrowserPreset(domains: "apple.com, icloud.com", preferBundleId: "com.apple.Safari")
                        }
                        Button("Google 与 YouTube 全家桶 → Chrome") {
                            appState.addDomainBrowserPreset(domains: "google.com, youtube.com, youtu.be, gmail.com", preferBundleId: "com.google.Chrome")
                        }
                        Button("短链接防追踪（t.co / bit.ly / b23.tv）→ 无痕窗口") {
                            appState.addDomainBrowserPreset(domains: "t.co, bit.ly, b23.tv, xhslink.com", preferBundleId: "com.google.Chrome", openInPrivate: true)
                        }
                    }

                    Divider()

                    // 优先直接展示本机已安装的原生客户端预设
                    let installedNativePresets = AppState.nativeAppPresets.filter { appState.installedURL(for: $0) != nil }
                    let uninstalledNativePresets = AppState.nativeAppPresets.filter { appState.installedURL(for: $0) == nil }

                    if !installedNativePresets.isEmpty {
                        Section("直开本机原生客户端") {
                            ForEach(installedNativePresets) { preset in
                                Button(preset.label) {
                                    appState.addPresetRuleForNativeApp(preset)
                                }
                            }
                        }
                    }

                    if !uninstalledNativePresets.isEmpty {
                        Menu("更多原生客户端（未安装）") {
                            ForEach(uninstalledNativePresets) { preset in
                                Button(preset.label) {
                                    appState.addPresetRuleForNativeApp(preset)
                                }
                            }
                        }
                    }

                    Divider()

                    Button("聊天软件链接（微信 / Telegram / QQ）→ 每次询问") {
                        appState.addChatAppsAskPreset()
                    }
                } label: {
                    if isCompact {
                        Image(systemName: "sparkles")
                    } else {
                        Label("常用预设", systemImage: "sparkles")
                    }
                }
                .menuStyle(.borderedButton)
                .fixedSize()
                .help("常用分流场景与原生客户端一键预设")

                Button {
                    appState.addInlineRuleAndPromptSource()
                } label: {
                    Label(isCompact ? "添加" : "添加规则", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }

            // 默认兜底浏览器卡片（小窗下将「全局默认」移至第二行，标题绝不折行且右侧浏览器完整展示）
            HStack(spacing: isCompact ? 10 : 14) {
                AppIconView(
                    bundleId: appState.config.defaultBrowser.bundleId,
                    appPath: appState.config.defaultBrowser.appPath,
                    fallbackSymbol: "globe",
                    size: isCompact ? 34 : 36
                )
                .shadow(color: .black.opacity(0.18), radius: 4, y: 2)

                VStack(alignment: .leading, spacing: 4) {
                    if isCompact {
                        Text("默认兜底浏览器")
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        HStack(spacing: 6) {
                            Text("全局默认")
                                .font(.system(size: 9.5, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.accentColor.opacity(0.88))
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                                .fixedSize(horizontal: true, vertical: false)

                            Text("未命中规则时打开")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    } else {
                        HStack(spacing: 6) {
                            Text("默认兜底浏览器")
                                .font(.system(size: 14, weight: .semibold))
                                .lineLimit(1)
                            Text("全局默认")
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.88))
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                        Text("未命中下方任何规则的链接，默认统一由此浏览器打开")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                // 同款精致下拉按钮选择默认兜底浏览器（含 Profile）
                Button {
                    appState.refreshEnvironment()
                    appState.showDefaultBrowserPopover.toggle()
                } label: {
                    BrowserDropdownPill(
                        action: .openInBrowser,
                        target: appState.config.defaultBrowser,
                        width: isCompact ? 156 : 196,
                        compactIconOnly: false
                    )
                }
                .buttonStyle(.plain)
                .popover(isPresented: $appState.showDefaultBrowserPopover, arrowEdge: .bottom) {
                    TargetBrowserDropdownPopover(
                        appState: appState,
                        currentAction: .openInBrowser,
                        currentTarget: appState.config.defaultBrowser,
                        allowSpecialActions: false,
                        onSelectBrowser: { target in
                            appState.setDefaultBrowser(target)
                            appState.showDefaultBrowserPopover = false
                        },
                        onSelectAction: { _ in
                            appState.showDefaultBrowserPopover = false
                        },
                        onBrowseCustomApp: {
                            appState.showDefaultBrowserPopover = false
                        }
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(glassCardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(glassCardStroke, lineWidth: 1)
            )

            // 搜索框（规则数 > 3 或已输入搜索词时显示）
            if appState.config.rules.count > 3 || !appState.rulesSearchText.isEmpty {
                GlassSearchField(
                    placeholder: "搜索来源应用、网址条件或目标浏览器…",
                    text: $appState.rulesSearchText
                )
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 38))
                .foregroundColor(.secondary)
            Text("还没有分流规则")
                .font(.headline)
            Text("点击右上角「添加规则」，左侧选择应用、右侧下拉选浏览器，一秒配好。")
                .font(.subheadline)
                .foregroundColor(.secondary)
            Button {
                appState.addInlineRuleAndPromptSource()
            } label: {
                Label("立即添加第一条规则", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 现代悬浮卡片规则行：左侧大气呈现应用大图标+名称（点此可切换），右侧精致浏览器下拉按钮 + 操作

private struct RuleCardRow: View {
    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    let rule: RoutingRule
    var isCompact: Bool = false
    let onOpenAdvanced: () -> Void

    private var isUnconfiguredDraft: Bool {
        rule.sourceApps.isEmpty && rule.urlMatchMode == .any && !rule.isEnabled
    }

    private var hasURLCondition: Bool {
        rule.urlMatchMode != .any && !rule.urlPattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 当规则仅通过网址/域名匹配（不限来源应用）时，直接将域名提升到左侧胶囊主角位，彻底消除多余的“任意应用”与刺眼副行
    private var isURLOnlyRule: Bool {
        rule.sourceApps.isEmpty && hasURLCondition
    }

    private var hasExtraFooterTags: Bool {
        let hasCustomNote = !rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let needsURLFooter = hasURLCondition && !isURLOnlyRule
        return needsURLFooter || hasCustomNote || rule.sourceApps.count > 1 || isUnconfiguredDraft
    }

    private var cardBackgroundFill: Color {
        if isUnconfiguredDraft {
            return Color.accentColor.opacity(0.08)
        }
        return colorScheme == .light ? Color.white.opacity(0.46) : Color.primary.opacity(0.055)
    }

    private var cardBorderStroke: Color {
        if isUnconfiguredDraft {
            return Color.accentColor.opacity(0.45)
        }
        return colorScheme == .light ? Color.black.opacity(0.09) : Color.primary.opacity(0.12)
    }

    private var isSourcePopoverPresented: Binding<Bool> {
        Binding(
            get: { appState.activeSourcePopoverRuleId == rule.id },
            set: { presented in
                if presented {
                    appState.refreshEnvironment()
                    appState.sourcePopoverSearchText = ""
                    appState.activeTargetPopoverRuleId = nil
                    appState.activeSourcePopoverRuleId = rule.id
                } else if appState.activeSourcePopoverRuleId == rule.id {
                    appState.activeSourcePopoverRuleId = nil
                }
            }
        )
    }

    private var isTargetPopoverPresented: Binding<Bool> {
        Binding(
            get: { appState.activeTargetPopoverRuleId == rule.id },
            set: { presented in
                if presented {
                    appState.refreshEnvironment()
                    appState.activeSourcePopoverRuleId = nil
                    appState.activeTargetPopoverRuleId = rule.id
                } else if appState.activeTargetPopoverRuleId == rule.id {
                    appState.activeTargetPopoverRuleId = nil
                }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: isCompact ? 8 : 12) {
                // 左侧：与右侧完全对称的高级胶囊下拉按钮（高清图标 + 完整应用名/域名 + 右侧 [⌄]）
                Button {
                    isSourcePopoverPresented.wrappedValue = true
                } label: {
                    SourceAppDropdownPill(
                        rule: rule,
                        isUnconfiguredDraft: isUnconfiguredDraft,
                        isURLOnlyRule: isURLOnlyRule,
                        title: primarySourceTitle
                    )
                }
                .buttonStyle(.plain)
                .help("点击选择或更换来源应用")
                .popover(isPresented: isSourcePopoverPresented, arrowEdge: .bottom) {
                    SourceAppDropdownPopover(
                        appState: appState,
                        rule: rule,
                        onSelectSingle: { matcher in
                            appState.setInlineRuleSourceApp(ruleId: rule.id, matcher: matcher)
                        },
                        onSelectAny: {
                            appState.setInlineRuleSourceApp(ruleId: rule.id, matcher: nil)
                        },
                        onBrowseApp: {
                            appState.activeSourcePopoverRuleId = nil
                            browseAppForInlineSource()
                        },
                        onOpenAdvanced: {
                            appState.activeSourcePopoverRuleId = nil
                            onOpenAdvanced()
                        }
                    )
                }

                // 中间流向指示箭头
                Image(systemName: "arrow.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.secondary.opacity(0.65))

                // 右侧：同款精致胶囊下拉按钮（小窗自动收敛为图标 + ⌄，杜绝截断成 Goo...）
                Button {
                    isTargetPopoverPresented.wrappedValue = true
                } label: {
                    BrowserDropdownPill(
                        action: rule.action,
                        target: rule.target,
                        compactIconOnly: isCompact
                    )
                }
                .buttonStyle(.plain)
                .help("点击切换目标浏览器、账号配置或无痕模式")
                .popover(isPresented: isTargetPopoverPresented, arrowEdge: .bottom) {
                    TargetBrowserDropdownPopover(
                        appState: appState,
                        currentAction: rule.action,
                        currentTarget: rule.target,
                        allowSpecialActions: true,
                        onSelectBrowser: { target in
                            appState.setInlineRuleTarget(ruleId: rule.id, action: .openInBrowser, target: target)
                            appState.activeTargetPopoverRuleId = nil
                        },
                        onSelectAction: { action in
                            appState.setInlineRuleTarget(ruleId: rule.id, action: action, target: nil)
                            appState.activeTargetPopoverRuleId = nil
                        },
                        onBrowseCustomApp: {
                            appState.activeTargetPopoverRuleId = nil
                            browseAppForInlineTarget()
                        }
                    )
                }

                if !isCompact {
                    Spacer(minLength: 4)
                }

                // 右侧功能区：高级条件 · 启用开关 · 删除
                HStack(spacing: isCompact ? 6 : 8) {
                    Button(action: onOpenAdvanced) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 12.5))
                            .foregroundColor(hasURLCondition ? .accentColor : .secondary)
                            .frame(width: isCompact ? 26 : 28, height: isCompact ? 26 : 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(hasURLCondition ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("高级条件（域名 / 正则 / 多选应用 / 备注）")

                    Toggle("", isOn: Binding(
                        get: { rule.isEnabled },
                        set: { _ in appState.toggleRuleEnabled(id: rule.id) }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .help(rule.isEnabled ? "已启用" : "已暂停")

                    Button {
                        appState.deleteRule(id: rule.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundColor(.red.opacity(0.75))
                            .frame(width: isCompact ? 26 : 28, height: isCompact ? 26 : 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.red.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("删除规则")
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            // 仅当有网址过滤、多应用、备注或草稿提示时展示一行干净小标签（平时零冗余文字）
            if hasExtraFooterTags {
                HStack(spacing: 6) {
                    if isUnconfiguredDraft {
                        Text("选择左侧来源应用后将自动启用")
                            .font(.system(size: 11))
                            .foregroundColor(.accentColor)
                    }
                    if rule.sourceApps.count > 1 {
                        Text("包含：\(rule.sourceApps.map(\.name).joined(separator: "、"))")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    if hasURLCondition && !isURLOnlyRule {
                        HStack(spacing: 4) {
                            Image(systemName: "link")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("\(rule.urlMatchMode.displayTitle) · \(rule.urlPattern)")
                                .font(.system(size: 10.5, weight: .medium))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Color.primary.opacity(0.08))
                        .foregroundColor(.primary.opacity(0.82))
                        .overlay(
                            Capsule().stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
                        )
                        .clipShape(Capsule())
                    }
                    let customNote = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !customNote.isEmpty {
                        Text(customNote)
                            .font(.system(size: 10.5))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(Color.primary.opacity(0.06))
                            .foregroundColor(.secondary)
                            .clipShape(Capsule())
                    }
                }
                .padding(.leading, 4)
            }
        }
        .padding(.horizontal, isCompact ? 11 : 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(cardBackgroundFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(cardBorderStroke, lineWidth: 1)
        )
        .opacity(rule.isEnabled || isUnconfiguredDraft ? 1.0 : 0.56)
    }

    private var primarySourceTitle: String {
        if isUnconfiguredDraft {
            return "选择来源应用…"
        }
        if isURLOnlyRule {
            return rule.urlPattern.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if rule.sourceApps.isEmpty {
            return "全部应用"
        }
        if rule.sourceApps.count == 1 {
            return rule.sourceApps[0].name
        }
        return "\(rule.sourceApps[0].name) 等 \(rule.sourceApps.count) 个应用"
    }

    private func browseAppForInlineSource() {
        let panel = NSOpenPanel()
        panel.title = "选择来源应用 (.app)"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            let bundle = Bundle(url: url)
            let bundleId = bundle?.bundleIdentifier
            let name = BrowserScanner.resolveDisplayName(for: url, bundle: bundle)
            appState.setInlineRuleSourceApp(
                ruleId: rule.id,
                matcher: SourceAppMatcher(bundleId: bundleId, name: name, appPath: url.path)
            )
        }
    }

    private func browseAppForInlineTarget() {
        let panel = NSOpenPanel()
        panel.title = "选择目标打开应用 (.app)"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            let bundle = Bundle(url: url)
            guard let bundleId = bundle?.bundleIdentifier,
                  bundleId.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) != .orderedSame
            else {
                return
            }
            let name = BrowserScanner.resolveDisplayName(for: url, bundle: bundle)
            let target = BrowserTarget(bundleId: bundleId, displayName: name, appPath: url.path)
            appState.setInlineRuleTarget(ruleId: rule.id, action: .openInBrowser, target: target)
        }
    }
}

// MARK: - 左侧来源应用精致胶囊按钮（与右侧 BrowserDropdownPill 完全同款对称）

private struct SourceAppDropdownPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let rule: RoutingRule
    let isUnconfiguredDraft: Bool
    let isURLOnlyRule: Bool
    let title: String

    private var pillFill: Color {
        if isUnconfiguredDraft { return Color.accentColor.opacity(0.10) }
        return colorScheme == .light ? Color.white.opacity(0.58) : Color.primary.opacity(0.065)
    }

    private var pillStroke: Color {
        if isUnconfiguredDraft { return Color.accentColor.opacity(0.55) }
        return colorScheme == .light ? Color.black.opacity(0.11) : Color.primary.opacity(0.14)
    }

    var body: some View {
        HStack(spacing: 9) {
            if let first = rule.sourceApps.first {
                AppIconView(
                    bundleId: first.bundleId,
                    appPath: first.appPath,
                    fallbackSymbol: "app.fill",
                    fallbackName: first.name,
                    size: 22
                )
            } else if isUnconfiguredDraft {
                Image(systemName: "plus.app.fill")
                    .font(.system(size: 16))
                    .foregroundColor(.accentColor)
                    .frame(width: 22, height: 22)
            } else if isURLOnlyRule {
                RuleSymbolBadgeView(systemName: "link", tint: .accentColor, size: 22)
            } else {
                RuleSymbolBadgeView(systemName: "square.grid.2x2", tint: .secondary, size: 22)
            }

            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(isUnconfiguredDraft ? .accentColor : .primary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 6)

            ZStack {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(isUnconfiguredDraft ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.075))
                    .frame(width: 18, height: 18)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(isUnconfiguredDraft ? .accentColor : .secondary)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 7)
        .padding(.vertical, 6.5)
        .frame(minWidth: 118, maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(pillFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(pillStroke, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .help(isURLOnlyRule ? "\(rule.urlMatchMode.displayTitle)：\(title)（来自全部应用）" : title)
    }
}

// MARK: - 精致原生质感的目标浏览器下拉按钮（固定视觉，永不被系统吞样式）

private struct BrowserDropdownPill: View {
    @Environment(\.colorScheme) private var colorScheme
    let action: RuleAction
    let target: BrowserTarget
    var width: CGFloat? = nil
    var compactIconOnly: Bool = false

    private var pillFill: Color {
        colorScheme == .light ? Color.white.opacity(0.58) : Color.primary.opacity(0.065)
    }

    private var pillStroke: Color {
        colorScheme == .light ? Color.black.opacity(0.11) : Color.primary.opacity(0.14)
    }

    var body: some View {
        HStack(spacing: compactIconOnly ? 6 : 9) {
            switch action {
            case .openInBrowser:
                AppIconView(
                    bundleId: target.bundleId,
                    appPath: target.appPath,
                    fallbackSymbol: "safari",
                    size: 22
                )
                if !compactIconOnly {
                    Text(target.summaryLabel)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
            case .askWithHUD:
                RuleSymbolBadgeView(systemName: "rectangle.grid.3x2.fill", tint: .purple, size: 22)
                if !compactIconOnly {
                    Text("弹出选择器询问")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.purple)
                        .lineLimit(1)
                }
            case .copyURL:
                RuleSymbolBadgeView(systemName: "doc.on.doc.fill", tint: .teal, size: 22)
                if !compactIconOnly {
                    Text("仅复制链接")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.teal)
                        .lineLimit(1)
                }
            }

            if !compactIconOnly {
                Spacer(minLength: 6)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.primary.opacity(0.075))
                    .frame(width: 18, height: 18)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.leading, compactIconOnly ? 8 : 10)
        .padding(.trailing, 7)
        .padding(.vertical, 6.5)
        .frame(
            minWidth: compactIconOnly ? 62 : (width ?? 155),
            idealWidth: compactIconOnly ? 64 : (width ?? 205),
            maxWidth: compactIconOnly ? 68 : (width ?? 225)
        )
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(pillFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(pillStroke, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .help(action == .openInBrowser ? target.summaryLabel : action.displayTitle)
    }
}

// MARK: - 右侧目标浏览器专属精致下拉面板（带高清图标、Profile 胶囊与无痕入口）

private struct TargetBrowserDropdownPopover: View {
    @ObservedObject var appState: AppState
    let currentAction: RuleAction
    let currentTarget: BrowserTarget
    let allowSpecialActions: Bool
    let onSelectBrowser: (BrowserTarget) -> Void
    let onSelectAction: (RuleAction) -> Void
    let onBrowseCustomApp: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("选择目标浏览器")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(appState.orderedBrowsers) { browser in
                        browserOptionBlock(browser)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            .frame(maxHeight: 280)

            if allowSpecialActions {
                Divider()

                VStack(alignment: .leading, spacing: 2) {
                    specialActionRow(
                        title: "弹出 HUD 选择器询问",
                        subtitle: "点击链接时手动挑选浏览器",
                        symbol: "rectangle.grid.3x2.fill",
                        tint: .purple,
                        isSelected: currentAction == .askWithHUD
                    ) {
                        onSelectAction(.askWithHUD)
                    }

                    specialActionRow(
                        title: "仅复制净化后的链接",
                        subtitle: "不打开浏览器，直接写入剪贴板",
                        symbol: "doc.on.doc.fill",
                        tint: .teal,
                        isSelected: currentAction == .copyURL
                    ) {
                        onSelectAction(.copyURL)
                    }

                    Divider().padding(.vertical, 4)

                    Button(action: onBrowseCustomApp) {
                        HStack(spacing: 8) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                                .frame(width: 22)
                            Text("选择其他原生 App…")
                                .font(.system(size: 12))
                                .foregroundColor(.primary)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)
            }
        }
        .frame(width: 272)
    }

    private func browserOptionBlock(_ browser: InstalledBrowser) -> some View {
        let isMainSelected = currentAction == .openInBrowser
            && currentTarget.bundleId == browser.bundleId
            && currentTarget.profileDirectory == nil
            && !currentTarget.openInPrivateMode

        return VStack(alignment: .leading, spacing: 4) {
            Button {
                onSelectBrowser(
                    BrowserTarget(
                        bundleId: browser.bundleId,
                        displayName: browser.name,
                        appPath: browser.appPath
                    )
                )
            } label: {
                HStack(spacing: 10) {
                    AppIconView(
                        bundleId: browser.bundleId,
                        appPath: browser.appPath,
                        fallbackSymbol: "globe",
                        size: 24
                    )
                    Text(browser.name)
                        .font(.system(size: 13, weight: isMainSelected ? .semibold : .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer()
                    if isMainSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(.accentColor)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isMainSelected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.03))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // 如果有多个 Profile 或支持无痕模式，在下方展示紧凑快捷胶囊
            if browser.profiles.count > 1 || browser.supportsPrivateMode {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        if browser.profiles.count > 1 {
                            ForEach(browser.profiles) { profile in
                                let selectedProfile = currentAction == .openInBrowser
                                    && currentTarget.bundleId == browser.bundleId
                                    && currentTarget.profileDirectory == profile.directory
                                    && !currentTarget.openInPrivateMode
                                Button {
                                    onSelectBrowser(
                                        BrowserTarget(
                                            bundleId: browser.bundleId,
                                            displayName: browser.name,
                                            appPath: browser.appPath,
                                            profileDirectory: profile.directory,
                                            profileName: profile.name,
                                            openInPrivateMode: false
                                        )
                                    )
                                } label: {
                                    Text(profile.name)
                                        .font(.system(size: 10.5, weight: selectedProfile ? .semibold : .regular))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(selectedProfile ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06))
                                        .foregroundColor(selectedProfile ? .accentColor : .secondary)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if browser.supportsPrivateMode {
                            let selectedPrivate = currentAction == .openInBrowser
                                && currentTarget.bundleId == browser.bundleId
                                && currentTarget.openInPrivateMode
                            Button {
                                onSelectBrowser(
                                    BrowserTarget(
                                        bundleId: browser.bundleId,
                                        displayName: browser.name,
                                        appPath: browser.appPath,
                                        profileDirectory: nil,
                                        profileName: nil,
                                        openInPrivateMode: true
                                    )
                                )
                            } label: {
                                Label("无痕窗口", systemImage: "eye.slash")
                                    .font(.system(size: 10.5, weight: selectedPrivate ? .semibold : .regular))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(selectedPrivate ? Color.purple.opacity(0.22) : Color.primary.opacity(0.06))
                                    .foregroundColor(selectedPrivate ? .purple : .secondary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 32)
                    .padding(.bottom, 2)
                }
            }
        }
    }

    private func specialActionRow(
        title: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 13))
                    .foregroundColor(tint)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundColor(.primary)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(tint)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 左侧来源应用下拉面板：带搜索、真实大图标、支持自定义名（如 Codex）

private struct SourceAppDropdownPopover: View {
    @ObservedObject var appState: AppState
    let rule: RoutingRule
    let onSelectSingle: (SourceAppMatcher) -> Void
    let onSelectAny: () -> Void
    let onBrowseApp: () -> Void
    let onOpenAdvanced: () -> Void

    private var query: String {
        appState.sourcePopoverSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredApps: [InstalledAppItem] {
        let q = query.lowercased()
        guard !q.isEmpty else { return appState.installedApps }
        return appState.installedApps.filter {
            $0.name.lowercased().contains(q)
                || ($0.bundleId?.lowercased().contains(q) ?? false)
        }
    }

    private var runningApps: [InstalledAppItem] {
        filteredApps.filter(\.isRunning)
    }

    private var otherApps: [InstalledAppItem] {
        filteredApps.filter { !$0.isRunning }
    }

    private var exactMatchExists: Bool {
        guard !query.isEmpty else { return true }
        return appState.installedApps.contains { $0.name.caseInsensitiveCompare(query) == .orderedSame }
    }

    var body: some View {
        VStack(spacing: 0) {
            GlassSearchField(
                placeholder: "搜索应用，或直接输入如 Codex 回车…",
                text: $appState.sourcePopoverSearchText,
                onSubmit: {
                    if let first = filteredApps.first, exactMatchExists {
                        onSelectSingle(SourceAppMatcher(bundleId: first.bundleId, name: first.name, appPath: first.appPath))
                    } else if !query.isEmpty {
                        onSelectSingle(SourceAppMatcher(bundleId: nil, name: query, appPath: nil))
                    }
                }
            )
            .padding(10)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if !query.isEmpty && !exactMatchExists {
                        Button {
                            onSelectSingle(SourceAppMatcher(bundleId: nil, name: query, appPath: nil))
                        } label: {
                            HStack(spacing: 10) {
                                AppIconView(bundleId: nil, appPath: nil, fallbackSymbol: "app.fill", fallbackName: query, size: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("使用名称 / CLI 进程 “\(query)”")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.primary)
                                    Text("匹配应用名或终端进程链中包含 \(query) 的链接")
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.accentColor.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                    }

                    if !runningApps.isEmpty {
                        sectionHeader("正在运行")
                        ForEach(runningApps) { app in
                            popoverAppButton(app)
                        }
                    }

                    if !otherApps.isEmpty {
                        sectionHeader("全部已安装应用")
                        ForEach(otherApps) { app in
                            popoverAppButton(app)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 300)

            Divider()

            HStack(spacing: 6) {
                Button("任意应用") {
                    onSelectAny()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5))

                Text("·").foregroundColor(.secondary)

                Button("选取 .app…") {
                    onBrowseApp()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5))

                Spacer()

                Button("多选 / 高级…") {
                    onOpenAdvanced()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.accentColor)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .frame(width: 310)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundColor(.secondary)
            .padding(.horizontal, 14)
            .padding(.top, 7)
            .padding(.bottom, 2)
    }

    private func isCurrentSource(_ app: InstalledAppItem) -> Bool {
        guard rule.sourceApps.count == 1, let cur = rule.sourceApps.first else { return false }
        if let b1 = cur.bundleId, let b2 = app.bundleId, !b1.isEmpty {
            return b1.caseInsensitiveCompare(b2) == .orderedSame
        }
        return cur.name.caseInsensitiveCompare(app.name) == .orderedSame
    }

    private func popoverAppButton(_ app: InstalledAppItem) -> some View {
        let selected = isCurrentSource(app)
        return Button {
            onSelectSingle(SourceAppMatcher(bundleId: app.bundleId, name: app.name, appPath: app.appPath))
        } label: {
            HStack(spacing: 10) {
                AppIconView(bundleId: app.bundleId, appPath: app.appPath, fallbackSymbol: "app", size: 24)
                Text(app.name)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                if let bid = app.bundleId,
                   let lastSeg = bid.split(separator: ".").last,
                   lastSeg.caseInsensitiveCompare(app.name) != .orderedSame,
                   lastSeg.caseInsensitiveCompare("mac") != .orderedSame,
                   lastSeg.caseInsensitiveCompare("app") != .orderedSame {
                    Text("(\(lastSeg))")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.accentColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.03))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.vertical, 1)
    }
}

// MARK: - 高级规则编辑弹窗（用于多选 App、域名/正则条件、自定义备注等进阶配置）

struct RuleEditorSheet: View {
    @ObservedObject var appState: AppState
    @ObservedObject var viewModel: RuleEditorViewModel
    let onSave: (RoutingRule) -> Void
    let onCancel: () -> Void

    private var selectedBrowser: InstalledBrowser? {
        appState.installedBrowsers.first { $0.bundleId == viewModel.rule.target.bundleId }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("高级规则条件")
                    .font(.headline)
                Spacer()
                Toggle("启用", isOn: $viewModel.rule.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("来源应用（支持多选）")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button {
                                appState.refreshEnvironment()
                                viewModel.appPickerModel = AppPickerViewModel(selectedMatchers: viewModel.rule.sourceApps)
                            } label: {
                                Label("从已安装应用多选", systemImage: "plus.app")
                            }
                            .controlSize(.small)

                            Button {
                                browseAppBundleForSource()
                            } label: {
                                Label("选取 .app…", systemImage: "folder")
                            }
                            .controlSize(.small)
                        }

                        if viewModel.rule.sourceApps.isEmpty {
                            Text("当前未限定来源应用（将匹配所有应用发出的链接）")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.primary.opacity(0.04))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        } else {
                            FlowChipContainer(items: viewModel.rule.sourceApps) { matcher in
                                HStack(spacing: 6) {
                                    AppIconView(
                                        bundleId: matcher.bundleId,
                                        appPath: matcher.appPath,
                                        fallbackSymbol: "app",
                                        fallbackName: matcher.name,
                                        size: 16
                                    )
                                    Text(matcher.name)
                                        .font(.system(size: 12, weight: .medium))
                                    Button {
                                        viewModel.rule.sourceApps.removeAll { $0.id == matcher.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 12))
                                            .foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.12))
                                .clipShape(Capsule())
                            }
                        }

                        HStack(spacing: 8) {
                            GlassTextField(
                                placeholder: "手动添加应用名 / CLI 进程名（如 Codex、Cursor）",
                                text: $viewModel.customAppNameInput,
                                onSubmit: { addCustomSourceName() }
                            )
                            Button("添加") {
                                addCustomSourceName()
                            }
                            .disabled(viewModel.customAppNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("网址过滤条件（可选）")
                            .font(.subheadline.weight(.semibold))

                        Picker("", selection: $viewModel.rule.urlMatchMode) {
                            ForEach(URLMatchMode.allCases) { mode in
                                Text(mode.displayTitle).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        if viewModel.rule.urlMatchMode != .any {
                            GlassTextField(placeholder: viewModel.rule.urlMatchMode.placeholder, text: $viewModel.rule.urlPattern)
                        } else {
                            Text("匹配所选来源应用发出的所有 http / https 链接。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("命中后的动作")
                            .font(.subheadline.weight(.semibold))

                        Picker("", selection: $viewModel.rule.action) {
                            ForEach(RuleAction.allCases) { action in
                                Text(action.displayTitle).tag(action)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()

                        if viewModel.rule.action == .openInBrowser {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    if !viewModel.useCustomTargetApp {
                                        Picker("目标浏览器", selection: Binding(
                                            get: { viewModel.rule.target.bundleId },
                                            set: { newId in
                                                if let b = appState.installedBrowsers.first(where: { $0.bundleId == newId }) {
                                                    viewModel.rule.target = BrowserTarget(
                                                        bundleId: b.bundleId,
                                                        displayName: b.name,
                                                        appPath: b.appPath,
                                                        profileDirectory: nil,
                                                        profileName: nil,
                                                        openInPrivateMode: b.supportsPrivateMode ? viewModel.rule.target.openInPrivateMode : false
                                                    )
                                                }
                                            }
                                        )) {
                                            ForEach(appState.orderedBrowsers) { browser in
                                                Text(browser.name).tag(browser.bundleId)
                                            }
                                        }
                                        .frame(maxWidth: 280)
                                    } else {
                                        HStack(spacing: 8) {
                                            AppIconView(
                                                bundleId: viewModel.rule.target.bundleId,
                                                appPath: viewModel.rule.target.appPath,
                                                fallbackSymbol: "app.fill",
                                                size: 22
                                            )
                                            Text(viewModel.rule.target.displayName)
                                                .font(.system(size: 13, weight: .medium))
                                            Button("更换应用…") {
                                                browseAppBundleForTarget()
                                            }
                                            .controlSize(.small)
                                        }
                                    }

                                    Spacer()

                                    Button(viewModel.useCustomTargetApp ? "切回浏览器列表" : "选其他原生 App…") {
                                        if viewModel.useCustomTargetApp {
                                            viewModel.useCustomTargetApp = false
                                            if let first = appState.orderedBrowsers.first {
                                                viewModel.rule.target = BrowserTarget(bundleId: first.bundleId, displayName: first.name, appPath: first.appPath)
                                            }
                                        } else {
                                            browseAppBundleForTarget()
                                        }
                                    }
                                    .controlSize(.small)
                                }

                                if !viewModel.useCustomTargetApp, let browser = selectedBrowser {
                                    HStack(spacing: 16) {
                                        if browser.profiles.count > 1 {
                                            Picker("账号配置 (Profile)", selection: Binding(
                                                get: { viewModel.rule.target.profileDirectory ?? "" },
                                                set: { dir in
                                                    if dir.isEmpty {
                                                        viewModel.rule.target.profileDirectory = nil
                                                        viewModel.rule.target.profileName = nil
                                                    } else if let p = browser.profiles.first(where: { $0.directory == dir }) {
                                                        viewModel.rule.target.profileDirectory = p.directory
                                                        viewModel.rule.target.profileName = p.name
                                                    }
                                                }
                                            )) {
                                                Text("不指定（上次活跃配置）").tag("")
                                                ForEach(browser.profiles) { profile in
                                                    Text(profile.name).tag(profile.directory)
                                                }
                                            }
                                            .frame(maxWidth: 300)
                                        }

                                        if browser.supportsPrivateMode {
                                            Toggle("无痕/隐私窗口打开", isOn: $viewModel.rule.target.openInPrivateMode)
                                                .toggleStyle(.checkbox)
                                        }
                                    }
                                }
                            }
                            .padding(12)
                            .background(Color.primary.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("备注（可选，通常留空即可）")
                            .font(.subheadline.weight(.semibold))
                        GlassTextField(placeholder: "仅在需要特别标注用途时填写，留空不占用界面", text: $viewModel.rule.name)
                    }
                }
                .padding(18)
            }

            Divider()

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    onSave(viewModel.rule)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 580, height: 540)
        .sheet(item: $viewModel.appPickerModel) { pickerModel in
            InstalledAppPickerSheet(
                apps: appState.installedApps,
                viewModel: pickerModel,
                onConfirm: { selected in
                    viewModel.rule.sourceApps = selected
                    viewModel.appPickerModel = nil
                },
                onCancel: {
                    viewModel.appPickerModel = nil
                }
            )
        }
    }

    private func addCustomSourceName() {
        let trimmed = viewModel.customAppNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !viewModel.rule.sourceApps.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            if let match = appState.installedApps.first(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                viewModel.rule.sourceApps.append(SourceAppMatcher(bundleId: match.bundleId, name: match.name, appPath: match.appPath))
            } else {
                viewModel.rule.sourceApps.append(SourceAppMatcher(bundleId: nil, name: trimmed, appPath: nil))
            }
        }
        viewModel.customAppNameInput = ""
    }

    private func browseAppBundleForSource() {
        let panel = NSOpenPanel()
        panel.title = "选择来源应用 (.app)"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls {
                let bundle = Bundle(url: url)
                let bundleId = bundle?.bundleIdentifier
                let name = BrowserScanner.resolveDisplayName(for: url, bundle: bundle)
                if !viewModel.rule.sourceApps.contains(where: { $0.bundleId == bundleId && $0.name == name }) {
                    viewModel.rule.sourceApps.append(SourceAppMatcher(bundleId: bundleId, name: name, appPath: url.path))
                }
            }
        }
    }

    private func browseAppBundleForTarget() {
        let panel = NSOpenPanel()
        panel.title = "选择目标打开应用 (.app)"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            let bundle = Bundle(url: url)
            guard let bundleId = bundle?.bundleIdentifier,
                  bundleId.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) != .orderedSame
            else {
                return
            }
            let name = BrowserScanner.resolveDisplayName(for: url, bundle: bundle)
            viewModel.rule.target = BrowserTarget(bundleId: bundleId, displayName: name, appPath: url.path)
            viewModel.useCustomTargetApp = !appState.installedBrowsers.contains { $0.bundleId == bundleId }
        }
    }
}

// MARK: - 已安装应用多选弹窗

private struct InstalledAppPickerSheet: View {
    let apps: [InstalledAppItem]
    @ObservedObject var viewModel: AppPickerViewModel
    let onConfirm: ([SourceAppMatcher]) -> Void
    let onCancel: () -> Void

    private var filteredApps: [InstalledAppItem] {
        let q = viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return apps }
        return apps.filter {
            $0.name.lowercased().contains(q)
                || ($0.bundleId?.lowercased().contains(q) ?? false)
        }
    }

    private var runningApps: [InstalledAppItem] {
        filteredApps.filter(\.isRunning)
    }

    private var otherInstalledApps: [InstalledAppItem] {
        filteredApps.filter { !$0.isRunning }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("多选来源应用")
                    .font(.headline)
                Spacer()
                Text("已选 \(viewModel.selectedMatchers.count) 个")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(14)

            GlassSearchField(placeholder: "搜索应用名或 Bundle ID…", text: $viewModel.searchText)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            Divider()

            List {
                if !runningApps.isEmpty {
                    Section("正在运行") {
                        ForEach(runningApps) { app in
                            appRow(app)
                        }
                    }
                }
                Section("全部已安装应用") {
                    ForEach(otherInstalledApps) { app in
                        appRow(app)
                    }
                }
            }

            Divider()

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("确定") {
                    onConfirm(viewModel.selectedMatchers)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 460, height: 500)
    }

    private func isSelected(_ app: InstalledAppItem) -> Bool {
        viewModel.selectedMatchers.contains { matcher in
            if let b1 = matcher.bundleId, let b2 = app.bundleId, !b1.isEmpty {
                return b1.caseInsensitiveCompare(b2) == .orderedSame
            }
            return matcher.name.caseInsensitiveCompare(app.name) == .orderedSame
        }
    }

    private func toggleSelection(_ app: InstalledAppItem) {
        if isSelected(app) {
            viewModel.selectedMatchers.removeAll { matcher in
                if let b1 = matcher.bundleId, let b2 = app.bundleId, !b1.isEmpty {
                    return b1.caseInsensitiveCompare(b2) == .orderedSame
                }
                return matcher.name.caseInsensitiveCompare(app.name) == .orderedSame
            }
        } else {
            viewModel.selectedMatchers.append(SourceAppMatcher(bundleId: app.bundleId, name: app.name, appPath: app.appPath))
        }
    }

    private func appRow(_ app: InstalledAppItem) -> some View {
        let checked = isSelected(app)
        return Button {
            toggleSelection(app)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(checked ? .accentColor : .secondary)
                AppIconView(bundleId: app.bundleId, appPath: app.appPath, fallbackSymbol: "app", size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                        .font(.system(size: 13))
                        .foregroundColor(.primary)
                    if let bid = app.bundleId {
                        Text(bid)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct FlowChipContainer<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let content: (Item) -> Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items) { item in
                    content(item)
                }
            }
            .padding(.vertical, 2)
        }
    }
}
