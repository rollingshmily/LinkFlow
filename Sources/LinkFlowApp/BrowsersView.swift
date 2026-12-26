import LinkFlowCore
import SwiftUI

struct BrowsersView: View {
    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("浏览器管理")
                        .font(.system(size: 22, weight: .bold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自动扫描系统浏览器及 Chrome / Edge / Brave / Firefox 的多 Profile")
                        Text("拖拽可调整 HUD 快捷选择器顺序")
                    }
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    appState.refreshEnvironment()
                    appState.showBanner("已重新扫描到 \(appState.installedBrowsers.count) 款浏览器")
                } label: {
                    Label("重新扫描", systemImage: "arrow.clockwise")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 14)

            Divider().opacity(0.55)

            List {
                ForEach(Array(appState.orderedBrowsers.enumerated()), id: \.element.id) { index, browser in
                    let isDefault = appState.config.defaultBrowser.bundleId == browser.bundleId
                    let isHidden = appState.isBrowserHidden(browser.bundleId)

                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(.secondary)
                            .frame(width: 20)
                            .padding(.top, 8)

                        AppIconView(
                            bundleId: browser.bundleId,
                            appPath: browser.appPath,
                            fallbackSymbol: "globe",
                            size: 34
                        )

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(browser.name)
                                    .font(.system(size: 14, weight: .semibold))
                                if isDefault {
                                    Text("默认兜底")
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.88))
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                                if browser.supportsPrivateMode {
                                    Text("支持无痕")
                                        .font(.system(size: 10, weight: .medium))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.primary.opacity(0.10))
                                        .foregroundColor(.primary.opacity(0.8))
                                        .clipShape(Capsule())
                                }
                            }

                            Text("\(browser.bundleId)  ·  \(browser.appPath)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)

                            if !browser.profiles.isEmpty {
                                HStack(spacing: 6) {
                                    Text("检测到的 Profile：")
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondary)
                                    ForEach(browser.profiles) { profile in
                                        Text(profile.name)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 2)
                                            .background(Color.primary.opacity(0.10))
                                            .foregroundColor(.primary.opacity(0.9))
                                            .clipShape(Capsule())
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 6) {
                            Button(isDefault ? "当前默认" : "设为默认兜底") {
                                appState.setDefaultBrowser(
                                    BrowserTarget(bundleId: browser.bundleId, displayName: browser.name, appPath: browser.appPath)
                                )
                                appState.showBanner("默认兜底浏览器已切换为 \(browser.name)")
                            }
                            .disabled(isDefault)
                            .controlSize(.small)

                            Toggle("在选择器显示", isOn: Binding(
                                get: { !isHidden },
                                set: { show in appState.setBrowserHidden(browser.bundleId, hidden: !show) }
                            ))
                            .toggleStyle(.checkbox)
                            .font(.caption)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(colorScheme == .light ? Color.white.opacity(0.46) : Color.primary.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(colorScheme == .light ? Color.black.opacity(0.09) : Color.primary.opacity(0.10), lineWidth: 1)
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                }
                .onMove { source, destination in
                    appState.moveBrowserOrder(from: source, to: destination)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}
