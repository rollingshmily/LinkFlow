import Foundation

/// 解析 `linkflow://` 自定义 URL Scheme，便于与 Raycast、快捷指令或浏览器书签联动：
/// - `linkflow://open?url=https%3A%2F%2Fexample.com`（走分流规则）
/// - `linkflow://open?url=...&browser=Safari`（或 `&browser=com.apple.Safari` 直接指定浏览器）
/// - `linkflow://open?url=...&hud=1`（强制弹出毛玻璃 HUD 选择器）
/// - `linkflow://open?url=...&source=Codex`（模拟指定来源应用进行分流）
/// - `linkflow://settings` / `linkflow://rules` / `linkflow://history`（打开主界面对应标签）
public enum LinkFlowDeepLink: Equatable {
    case openURL(
        targetURL: URL,
        explicitBrowser: String?,
        forceHUD: Bool,
        overrideSourceName: String?
    )
    case openWindow(tab: String?)

    public static func parse(_ url: URL) -> LinkFlowDeepLink? {
        guard url.scheme?.lowercased() == "linkflow" else { return nil }

        let host = (url.host ?? "").lowercased()
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        let command = !host.isEmpty ? host : path

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        func queryValue(_ names: String...) -> String? {
            for name in names {
                if let val = queryItems.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.value,
                   !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return val.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return nil
        }

        switch command {
        case "open", "route", "":
            guard let rawTarget = queryValue("url", "u", "target"),
                  let parsedTarget = URL(string: rawTarget),
                  let scheme = parsedTarget.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else {
                return command.isEmpty ? .openWindow(tab: nil) : nil
            }
            let explicitBrowser = queryValue("browser", "b", "app")
            let hudStr = queryValue("hud", "ask")?.lowercased()
            let forceHUD = (hudStr == "1" || hudStr == "true" || hudStr == "yes")
            let sourceName = queryValue("source", "from")
            return .openURL(
                targetURL: parsedTarget,
                explicitBrowser: explicitBrowser,
                forceHUD: forceHUD,
                overrideSourceName: sourceName
            )
        case "settings", "rules", "history", "browsers", "sandbox":
            return .openWindow(tab: command)
        default:
            return .openWindow(tab: nil)
        }
    }
}
