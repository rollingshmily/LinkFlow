import LinkFlowCore
import SwiftUI

struct HistoryLogView: View {
    @ObservedObject var appState: AppState
    var availableWidth: CGFloat = 720

    private static let fullTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()

    private static let shortTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private var isCompact: Bool { availableWidth < 560 }
    private var isWide: Bool { availableWidth >= 720 }

    private var filteredLogs: [RouteLogEntry] {
        let q = appState.historySearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.history }
        return appState.history.filter { entry in
            entry.sourceApp.name.lowercased().contains(q)
                || (entry.sourceApp.bundleId?.lowercased().contains(q) ?? false)
                || entry.finalURL.lowercased().contains(q)
                || entry.targetLabel.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("实时跳转记录")
                            .font(.system(size: 22, weight: .bold))
                        if !isCompact {
                            Text("记录每次外部链接的来源应用与分流结果，随时一键生成规则")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button(role: .destructive) {
                        appState.clearHistory()
                    } label: {
                        if isCompact {
                            Image(systemName: "trash")
                        } else {
                            Label("清空记录", systemImage: "trash")
                        }
                    }
                    .help("清空全部跳转记录")
                    .disabled(appState.history.isEmpty)
                }

                GlassSearchField(
                    placeholder: isCompact ? "搜索应用或网址…" : "搜索来源应用、Bundle ID 或网址…",
                    text: $appState.historySearchText
                )
            }
            .padding(.horizontal, isCompact ? 16 : 20)
            .padding(.top, 6)
            .padding(.bottom, 12)

            Divider().opacity(0.55)

            if filteredLogs.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 36))
                        .foregroundColor(.secondary)
                    Text(appState.history.isEmpty ? "暂无拦截记录" : "没有匹配的记录")
                        .font(.headline)
                    Text("将 LinkFlow 设为默认浏览器后，在任意软件里点一个链接，记录会立刻出现在这里。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    Spacer()
                }
                .padding(.horizontal, 20)
            } else {
                List(filteredLogs) { entry in
                    HistoryLogCard(
                        entry: entry,
                        availableWidth: availableWidth,
                        fullTimeText: Self.fullTimeFormatter.string(from: entry.timestamp),
                        shortTimeText: Self.shortTimeFormatter.string(from: entry.timestamp),
                        onCreateRule: {
                            appState.startQuickRule(from: entry)
                        },
                        onCopyURL: {
                            appState.copyToClipboard(entry.finalURL)
                            appState.showBanner("已复制链接")
                        },
                        onReopen: {
                            if let url = URL(string: entry.finalURL) {
                                appState.routeURL(url, sourceApp: entry.sourceApp, modifierFlags: [])
                            }
                        }
                    )
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 5, leading: isCompact ? 16 : 20, bottom: 5, trailing: isCompact ? 16 : 20))
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }
}

/// 三档动态自适应玻璃卡片（零难看截断）：
/// - 小窗 (< 560)：上行 [应用 → 浏览器纯图标 + HH:mm]；中行 [开头域名+路径末尾省略]；底栏 [简明状态点 + 纯图标 3 按钮]
/// - 中窗 (560..<720)：上行 [应用 → 图标+浏览器名 + 完整时间]；底栏 [命中规则名 + 图标复制/重开 + 文字建规则]
/// - 宽窗 (>= 720)：全部完整展开（含 Bundle ID 与按钮文字）
private struct HistoryLogCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let entry: RouteLogEntry
    let availableWidth: CGFloat
    let fullTimeText: String
    let shortTimeText: String
    let onCreateRule: () -> Void
    let onCopyURL: () -> Void
    let onReopen: () -> Void

    private var isCompact: Bool { availableWidth < 560 }
    private var isWide: Bool { availableWidth >= 720 }

    private var parsedHostAndRest: (host: String, rest: String)? {
        guard let url = URL(string: entry.finalURL),
              let host = url.host, !host.isEmpty
        else { return nil }
        let full = entry.finalURL
        if let range = full.range(of: host) {
            let rest = String(full[range.upperBound...])
            return (host, rest)
        }
        return nil
    }

    private var detailTooltip: String {
        var lines: [String] = [
            "来源：\(entry.sourceApp.name)",
            "目标：\(entry.targetLabel)",
            "时间：\(fullTimeText)"
        ]
        if let ruleName = entry.matchedRuleName, !ruleName.isEmpty {
            lines.append("命中规则：\(ruleName)")
        }
        if let bid = entry.sourceApp.bundleId, !bid.isEmpty {
            lines.append("Bundle ID：\(bid)")
        }
        if !entry.sourceApp.processNames.isEmpty {
            lines.append("进程溯源：\(entry.sourceApp.processNames.joined(separator: " → "))")
        }
        return lines.joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 9 : 10) {
            // 上半区：图标 + 核心流向（顶行）+ 保留开头的全宽网址（次行）
            HStack(alignment: .top, spacing: 11) {
                AppIconView(
                    bundleId: entry.sourceApp.bundleId,
                    appPath: entry.sourceApp.appPath,
                    fallbackSymbol: entry.sourceApp.name == "剪贴板" ? "doc.on.clipboard" : "app.dashed",
                    fallbackName: entry.sourceApp.name,
                    size: isCompact ? 32 : 34
                )
                .shadow(color: .black.opacity(0.16), radius: 3, y: 1.5)
                .padding(.top, 1)

                VStack(alignment: .leading, spacing: 4) {
                    // 第一行：根据窗口宽度动态决定浏览器是否只显图标，永不出现 Goo...
                    HStack(spacing: 8) {
                        Text(entry.sourceApp.name)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .layoutPriority(3)

                        Image(systemName: "arrow.right")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.secondary)

                        targetBadge

                        Spacer(minLength: 6)

                        Text(isCompact ? shortTimeText : fullTimeText)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .help(fullTimeText)
                    }

                    // 第二行：优先显示前面最有意义的域名和路径，尾部自然省略
                    Group {
                        if let parts = parsedHostAndRest {
                            (
                                Text(parts.host)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundColor(.primary.opacity(0.92))
                                + Text(parts.rest)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(.secondary)
                            )
                        } else {
                            Text(entry.finalURL)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundColor(.primary.opacity(0.82))
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
                    .help(entry.finalURL)
                }
            }

            // 极淡玻璃分隔细线
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)

            // 底栏：左侧按宽度渐进展示状态（绝不截断成 规则: ... / com.opena...），右侧按宽度收放按钮文字
            HStack(spacing: 8) {
                leftMetaStatus
                    .help(detailTooltip)

                Spacer(minLength: 6)

                rightActionButtons
            }
        }
        .padding(.horizontal, isCompact ? 12 : 14)
        .padding(.vertical, isCompact ? 10 : 12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(colorScheme == .light ? Color.white.opacity(0.46) : Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(colorScheme == .light ? Color.black.opacity(0.09) : Color.primary.opacity(0.11), lineWidth: 1)
        )
    }

    // 目标浏览器展示：小窗只显精致图标圆徽章，中/宽窗展示图标 + 完整名称
    @ViewBuilder
    private var targetBadge: some View {
        if isCompact, let targetBid = entry.targetBundleId {
            AppIconView(
                bundleId: targetBid,
                appPath: nil,
                fallbackSymbol: "globe",
                size: 18
            )
            .padding(4)
            .background(Color.primary.opacity(0.10))
            .overlay(
                Circle().stroke(Color.primary.opacity(0.14), lineWidth: 0.8)
            )
            .clipShape(Circle())
            .help("已由 \(entry.targetLabel) 打开")
        } else {
            HStack(spacing: 5) {
                if let targetBid = entry.targetBundleId {
                    AppIconView(
                        bundleId: targetBid,
                        appPath: nil,
                        fallbackSymbol: "globe",
                        size: 15
                    )
                }
                Text(entry.targetLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.10))
            .overlay(
                Capsule().stroke(Color.primary.opacity(0.13), lineWidth: 0.8)
            )
            .clipShape(Capsule())
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    // 左侧底栏元信息：按宽度三档渐进展示，永不产生难看省略号
    private var leftMetaStatus: some View {
        HStack(spacing: 7) {
            if let ruleName = entry.matchedRuleName, !ruleName.isEmpty {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.green.opacity(0.88))
                        .frame(width: 6, height: 6)
                    Text(isCompact ? "规则命中" : "规则：\(ruleName)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.primary.opacity(0.85))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.07))
                .clipShape(Capsule())
                .fixedSize(horizontal: true, vertical: false)
            } else if entry.viaHUD {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.purple.opacity(0.9))
                        .frame(width: 6, height: 6)
                    Text(isCompact ? "手动" : "手动选择器")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.primary.opacity(0.85))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.purple.opacity(0.18))
                .clipShape(Capsule())
                .fixedSize(horizontal: true, vertical: false)
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.secondary.opacity(0.7))
                        .frame(width: 6, height: 6)
                    Text(isCompact ? "默认" : "默认兜底")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.06))
                .clipShape(Capsule())
                .fixedSize(horizontal: true, vertical: false)
            }

            if entry.strippedParamCount > 0 {
                Text("-\(entry.strippedParamCount) 追踪")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.green.opacity(0.75))
                    .clipShape(Capsule())
                    .fixedSize(horizontal: true, vertical: false)
            }

            // 仅在宽屏时展开 Bundle ID，中小窗隐藏（悬停可见）
            if isWide, let bid = entry.sourceApp.bundleId, !bid.isEmpty {
                Text(bid)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(.secondary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }

    // 右侧操作按钮：小窗纯图标极简三连，中/宽窗优雅展开文字
    private var rightActionButtons: some View {
        HStack(spacing: 6) {
            Button(action: onCopyURL) {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11))
                    if isWide {
                        Text("复制")
                            .font(.system(size: 11))
                    }
                }
                .foregroundColor(.primary.opacity(0.88))
                .frame(minWidth: 28, minHeight: 24)
                .padding(.horizontal, isWide ? 8 : 0)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                )
            }
            .buttonStyle(.plain)
            .help("复制链接")

            Button(action: onReopen) {
                Image(systemName: "arrow.up.forward.square")
                    .font(.system(size: 11.5))
                    .foregroundColor(.primary.opacity(0.88))
                    .frame(width: 28, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                    )
            }
            .buttonStyle(.plain)
            .help("按当前规则重新打开")

            Button(action: onCreateRule) {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                    if !isCompact {
                        Text("新建")
                            .font(.system(size: 11, weight: .semibold))
                    }
                }
                .foregroundColor(.white)
                .frame(minWidth: 28, minHeight: 24)
                .padding(.horizontal, isCompact ? 0 : 9)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(Color.accentColor.opacity(0.92))
                )
            }
            .buttonStyle(.plain)
            .help("一键为此来源应用新建规则")
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}
