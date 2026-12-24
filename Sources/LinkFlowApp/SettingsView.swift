import AppKit
import LinkFlowCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("通用与净化")
                        .font(.system(size: 22, weight: .bold))
                    Text("配置系统接管、开机启动、HUD 快捷选择器以及网址追踪参数自动净化")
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

                // 2. 启动与 HUD 快捷选择器
                settingsCard(title: "运行与快捷选择器（HUD）", icon: "rectangle.grid.3x2") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("登录 macOS 时自动在菜单栏后台启动", isOn: Binding(
                            get: { appState.launchAtLogin },
                            set: { appState.toggleLaunchAtLogin($0) }
                        ))

                        Toggle("暂时暂停分流（全部链接直接走默认兜底浏览器）", isOn: Binding(
                            get: { appState.config.isPaused },
                            set: {
                                appState.config.isPaused = $0
                                appState.saveConfig()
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
                    }
                }

                // 3. 链接追踪参数净化
                settingsCard(title: "链接追踪参数净化（类似 Velja / ClearURLs）", icon: "sparkles") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("自动剥离网址中的追踪参数（如 utm_*、fbclid、spm_id_from、vd_source 等）", isOn: Binding(
                            get: { appState.config.trackingClean.isEnabled },
                            set: {
                                appState.config.trackingClean.isEnabled = $0
                                appState.saveConfig()
                            }
                        ))

                        Text("已内置域名保护机制：自动保留 YouTube 的 v/t/list、B 站的 p/t 及小红书的 xsec_token，防止误删导致页面失效。")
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

                // 4. 配置文件管理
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

    private func settingsCard<Content: View>(title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.headline)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.055))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.11), lineWidth: 1)
        )
    }
}
