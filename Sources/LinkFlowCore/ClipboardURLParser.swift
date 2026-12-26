import Foundation

/// 从系统剪贴板或拖拽文本中提取首个合法 http/https URL
public enum ClipboardURLParser {
    public static func extractFirstWebURL(from rawText: String?) -> URL? {
        guard let rawText else { return nil }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 8192 else { return nil }

        // 1. 优先尝试整段直接解析（最常见：地址栏直接复制的完整 URL）
        if let direct = validWebURL(from: trimmed) {
            return direct
        }

        // 2. 使用 NSDataDetector 从带前后文案的分享内容（如微信/小红书/B站分享文本）中提取链接
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let nsStr = trimmed as NSString
            let range = NSRange(location: 0, length: nsStr.length)
            let matches = detector.matches(in: trimmed, options: [], range: range)
            for match in matches {
                if let url = match.url, isHTTPOrHTTPS(url) {
                    return url
                }
            }
        }
        return nil
    }

    private static func validWebURL(from string: String) -> URL? {
        guard !string.contains(where: { $0.isWhitespace || $0.isNewline }),
              let url = URL(string: string),
              isHTTPOrHTTPS(url)
        else {
            return nil
        }
        return url
    }

    private static func isHTTPOrHTTPS(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else {
            return false
        }
        return true
    }
}
