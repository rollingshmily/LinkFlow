import Foundation

public struct URLCleanResult: Hashable {
    public let url: URL
    public let strippedCount: Int
    public let strippedKeys: [String]
}

public enum URLCleaner {
    /// 参数对某些域名具有功能意义，避免误删破坏业务（如 YouTube 时间戳 `t`、搜索参数 `s` 等）
    private static let domainProtectedParams: [String: Set<String>] = [
        "youtube.com": ["t", "v", "list", "index"],
        "youtu.be": ["t", "list"],
        "bilibili.com": ["t", "p"],
        "b23.tv": ["t", "p"],
        "google.com": ["q", "tbm"],
        "github.com": ["q", "tab", "t"],
        "x.com": ["q"],
        "twitter.com": ["q"],
        "xiaohongshu.com": ["xsec_token", "xsec_source"] // 小红书部分分享页缺 xsec_token 会 404，保留免踩坑
    ]

    public static func clean(_ url: URL, config: TrackingCleanConfig) -> URLCleanResult {
        guard config.isEnabled,
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems,
              !queryItems.isEmpty
        else {
            return URLCleanResult(url: url, strippedCount: 0, strippedKeys: [])
        }

        let stripSet = Set(config.stripQueryParams.map { $0.lowercased() })
        let host = (components.host ?? "").lowercased()
        let protected = protectedParams(forHost: host)

        var keptItems: [URLQueryItem] = []
        var strippedKeys: [String] = []

        for item in queryItems {
            let keyLower = item.name.lowercased()
            let shouldStrip = (stripSet.contains(keyLower) || keyLower.hasPrefix("utm_")) && !protected.contains(keyLower)
            if shouldStrip {
                strippedKeys.append(item.name)
            } else {
                keptItems.append(item)
            }
        }

        if strippedKeys.isEmpty {
            return URLCleanResult(url: url, strippedCount: 0, strippedKeys: [])
        }

        components.queryItems = keptItems.isEmpty ? nil : keptItems
        let cleaned = components.url ?? url
        return URLCleanResult(url: cleaned, strippedCount: strippedKeys.count, strippedKeys: strippedKeys)
    }

    private static func protectedParams(forHost host: String) -> Set<String> {
        var result: Set<String> = []
        for (domain, params) in domainProtectedParams {
            if host == domain || host.hasSuffix("." + domain) {
                result.formUnion(params)
            }
        }
        return result
    }
}
