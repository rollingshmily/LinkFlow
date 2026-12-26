import AppKit
import LinkFlowCore
import SwiftUI

struct MainWindowView: View {
    @ObservedObject var appState: AppState
    @ObservedObject private var updateManager: UpdateManager

    init(appState: AppState) {
        self.appState = appState
        self._updateManager = ObservedObject(wrappedValue: appState.updateManager)
    }

    var body: some View {
        GeometryReader { geo in
            let isCompactWindow = geo.size.width < 740
            let sidebarWidth: CGFloat = isCompactWindow ? 162 : 198
            let detailWidth = max(320, geo.size.width - sidebarWidth - 1)

            ZStack {
                // 整窗一整块无缝底层毛玻璃（物理杜绝中间任何 1px 漏缝，锁定 active 失焦永不退色）
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow, state: .active)
                    .ignoresSafeArea()

                HStack(spacing: 0) {
                    // 左侧导航栏（小窗自动微收，给右侧内容留出更多呼吸空间）
                    sidebarColumn(isCompact: isCompactWindow)
                        .frame(width: sidebarWidth)
                        .background(Color.primary.opacity(0.025).ignoresSafeArea())

                    // 细腻玻璃分割线（铺在整块毛玻璃之上，绝不透底）
                    Rectangle()
                        .fill(Color.primary.opacity(0.11))
                        .frame(width: 1)
                        .ignoresSafeArea()

                    // 右侧全区通透毛玻璃主内容区
                    ZStack(alignment: .bottom) {
                        VStack(spacing: 0) {
                            // 顶部保留简洁无字留白便于拖动窗口，与左侧红绿灯区域自然齐平
                            Color.clear
                                .frame(height: 18)

                            if !appState.defaultBrowserStatus.isLinkFlowDefault {
                                defaultBrowserReminderBanner
                            }

                            if updateManager.shouldShowBanner, let release = updateManager.availableRelease {
                                updateAvailableBanner(release: release)
                            }

                            Group {
                                switch appState.selectedTab {
                                case .rules:
                                    RulesView(appState: appState, availableWidth: detailWidth)
                                case .history:
                                    HistoryLogView(appState: appState, availableWidth: detailWidth)
                                case .browsers:
                                    BrowsersView(appState: appState)
                                case .sandbox:
                                    SandboxTestView(appState: appState)
                                case .settings:
                                    SettingsView(appState: appState)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }

                        if let banner = appState.statusBanner {
                            Text(banner)
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(.ultraThickMaterial)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                                .padding(.bottom, 16)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.18).ignoresSafeArea())
                    .animation(.easeInOut(duration: 0.2), value: appState.statusBanner)
                }
            }
        }
        .frame(minWidth: 620, minHeight: 460)
        .ignoresSafeArea(.container, edges: .top)
        .onAppear {
            appState.refreshDefaultBrowserStatus()
        }
    }

    private func sidebarColumn(isCompact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
                .frame(height: 44)

            VStack(spacing: 4) {
                ForEach(SidebarTab.allCases) { tab in
                    sidebarNavButton(tab, isCompact: isCompact)
                }
            }
            .padding(.horizontal, isCompact ? 8 : 10)

            Spacer()

            sidebarStatusFooter(isCompact: isCompact)
        }
    }

    private func sidebarNavButton(_ tab: SidebarTab, isCompact: Bool) -> some View {
        let isSelected = appState.selectedTab == tab
        return Button {
            appState.selectedTab = tab
        } label: {
            HStack(spacing: isCompact ? 7 : 9) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(isSelected ? .white : .primary.opacity(0.82))
                    .frame(width: 20)

                Text(tab.title)
                    .font(.system(size: isCompact ? 12.5 : 13, weight: isSelected ? .semibold : .medium))
                    .foregroundColor(isSelected ? .white : .primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if tab == .rules {
                    badgeCount(appState.config.rules.filter(\.isEnabled).count, isSelected: isSelected)
                } else if tab == .history && !appState.history.isEmpty {
                    badgeCount(appState.history.count, isSelected: isSelected)
                } else if tab == .settings && updateManager.availableRelease != nil {
                    Text("新")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.green.opacity(0.88))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, isCompact ? 8 : 10)
            .padding(.vertical, 7.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.88) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func badgeCount(_ count: Int, isSelected: Bool) -> some View {
        Text("\(count)")
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundColor(isSelected ? .white.opacity(0.9) : .secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(isSelected ? Color.white.opacity(0.18) : Color.primary.opacity(0.07))
            .clipShape(Capsule())
    }

    private func sidebarStatusFooter(isCompact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(height: 1)
            HStack(spacing: 6) {
                Circle()
                    .fill(
                        appState.config.isPaused
                            ? Color.orange
                            : (appState.config.alwaysAskWithHUD
                                ? Color.purple
                                : (appState.defaultBrowserStatus.isLinkFlowDefault ? Color.green : Color.secondary))
                    )
                    .frame(width: 7.5, height: 7.5)
                    .shadow(color: (appState.defaultBrowserStatus.isLinkFlowDefault ? Color.green : Color.clear).opacity(0.55), radius: 3)
                Text(sidebarStatusText(isCompact: isCompact))
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)

                Spacer(minLength: 4)

                Text("LinkFlow")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(.primary.opacity(0.55))
                    .lineLimit(1)
                    .help("LinkFlow v\(UpdateService.currentAppVersion)")
            }
            .padding(.horizontal, isCompact ? 10 : 12)
            .padding(.bottom, 11)
        }
    }

    private func sidebarStatusText(isCompact: Bool) -> String {
        if appState.config.isPaused {
            if let remain = appState.remainingPauseMinutes {
                return "暂停 \(remain)m"
            }
            return "已暂停"
        }
        if appState.config.alwaysAskWithHUD {
            return isCompact ? "询问模式" : "每次询问选择器"
        }
        if appState.defaultBrowserStatus.isLinkFlowDefault {
            return isCompact ? "已接管" : "已接管默认浏览器"
        }
        return isCompact ? "未设默认" : "尚未设为默认"
    }

    private func updateAvailableBanner(release: GitHubReleaseInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundColor(.green)
            Text("发现新版本 LinkFlow v\(release.version)（当前 v\(UpdateService.currentAppVersion)）")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.primary)
                .lineLimit(1)
            Spacer()
            Button("查看并更新") {
                appState.selectedTab = .settings
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button {
                updateManager.dismissCurrentBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .help("暂时隐藏提示")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.green.opacity(0.14))
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Color.green.opacity(0.28)),
            alignment: .bottom
        )
    }

    private var defaultBrowserReminderBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
            Text("LinkFlow 尚未设为系统默认浏览器（当前为 \(appState.defaultBrowserStatus.currentBrowserName)），设置后才能自动拦截并分流链接。")
                .font(.system(size: 12))
                .foregroundColor(.primary)
            Spacer()
            Button("一键设为默认") {
                appState.setAsDefaultBrowser()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Color.orange.opacity(0.16))
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundColor(Color.orange.opacity(0.28)),
            alignment: .bottom
        )
    }
}
