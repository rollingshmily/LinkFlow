import AppKit
import SwiftUI

enum AppIconCache {
    private static var cache: [String: NSImage] = [:]

    static func icon(bundleId: String?, appPath: String?, fallbackName: String? = nil) -> NSImage? {
        let key = (bundleId ?? "") + "|" + (appPath ?? "") + "|" + (fallbackName ?? "")
        if let cached = cache[key] {
            return cached
        }

        var resolvedPath = appPath
        if (resolvedPath == nil || !FileManager.default.fileExists(atPath: resolvedPath!)),
           let bundleId, !bundleId.isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            resolvedPath = url.path
        }

        // 若未提供路径或 bundleId，尝试按名称或 bundleId 关键词在运行中/已安装应用里反查真实图标
        if (resolvedPath == nil || !FileManager.default.fileExists(atPath: resolvedPath!)),
           let name = fallbackName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !name.isEmpty {
            if let running = NSWorkspace.shared.runningApplications.first(where: { app in
                if app.localizedName?.lowercased() == name { return true }
                if let bid = app.bundleIdentifier?.lowercased() {
                    return bid.split(separator: ".").map(String.init).contains(name)
                }
                return false
            }), let url = running.bundleURL {
                resolvedPath = url.path
            } else {
                let candidatePath = "/Applications/\(fallbackName ?? "").app"
                if FileManager.default.fileExists(atPath: candidatePath) {
                    resolvedPath = candidatePath
                }
            }
        }

        guard let path = resolvedPath, FileManager.default.fileExists(atPath: path) else {
            return nil
        }

        let image = NSWorkspace.shared.icon(forFile: path)
        cache[key] = image
        return image
    }
}

struct AppIconView: View {
    let bundleId: String?
    let appPath: String?
    let fallbackSymbol: String
    var fallbackName: String? = nil
    var size: CGFloat = 24

    var body: some View {
        if let nsImage = AppIconCache.icon(bundleId: bundleId, appPath: appPath, fallbackName: fallbackName) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            fallbackBadge
        }
    }

    private var fallbackBadge: some View {
        let lower = (fallbackName ?? "").lowercased()
        let isCLIOrCode = lower.contains("codex") || lower.contains("code") || lower.contains("term") || lower.contains("cli") || lower.contains("cursor")
        let symbol = isCLIOrCode ? "terminal.fill" : fallbackSymbol
        let colors: [Color] = isCLIOrCode
            ? [Color(red: 0.16, green: 0.52, blue: 0.98), Color(red: 0.42, green: 0.25, blue: 0.92)]
            : [Color.primary.opacity(0.14), Color.primary.opacity(0.08)]
        let iconTint: Color = isCLIOrCode ? .white : .primary.opacity(0.72)

        return ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .stroke(Color.primary.opacity(isCLIOrCode ? 0.12 : 0.12), lineWidth: 0.8)
                )
            Image(systemName: symbol)
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundColor(iconTint)
        }
        .frame(width: size, height: size)
    }
}

/// 规则左侧专用的极简语义小图标（用于纯域名规则 🔗 或全部应用 ⊞，柔和克制绝不抢真实 App 图标风头）
struct RuleSymbolBadgeView: View {
    let systemName: String
    var tint: Color = .secondary
    var size: CGFloat = 22

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(tint.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                        .stroke(tint.opacity(0.22), lineWidth: 0.8)
                )
            Image(systemName: systemName)
                .font(.system(size: size * 0.50, weight: .semibold))
                .foregroundColor(tint)
        }
        .frame(width: size, height: size)
    }
}

/// 全局通透玻璃态输入框（彻底取代毛玻璃上会发黑的 .roundedBorder / controlBackgroundColor）
struct GlassTextField: View {
    @Environment(\.colorScheme) private var colorScheme
    let placeholder: String
    @Binding var text: String
    var isMonospaced: Bool = false
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(isMonospaced ? .system(size: 12.5, design: .monospaced) : .system(size: 13))
            .onSubmit { onSubmit?() }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(colorScheme == .light ? Color.white.opacity(0.50) : Color.primary.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(colorScheme == .light ? Color.black.opacity(0.11) : Color.primary.opacity(0.14), lineWidth: 1)
            )
    }
}

/// 全局通透玻璃态搜索框
struct GlassSearchField: View {
    @Environment(\.colorScheme) private var colorScheme
    let placeholder: String
    @Binding var text: String
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12.5))
                .foregroundColor(.secondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .onSubmit { onSubmit?() }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(colorScheme == .light ? Color.white.opacity(0.50) : Color.primary.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(colorScheme == .light ? Color.black.opacity(0.11) : Color.primary.opacity(0.14), lineWidth: 1)
        )
    }
}

