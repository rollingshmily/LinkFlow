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

    /// OAuth / SSO / 认证授权路径特征（命中的链接完全跳过净化，避免误删任何登录/回调参数）
    private static let authPathIndicators: [String] = [
        "/oauth", "/authorize", "/callback", "/sso", "/saml", "/openid",
        "/auth/", "/login", "/signin", "/sign-in", "/connect/token"
    ]

    /// 标准 OAuth / 认证核心参数名（出现任一即视为认证链接，原样透传）
    private static let authQueryIndicators: Set<String> = [
        "redirect_uri", "code_challenge", "code_challenge_method",
        "response_type", "oauth_token", "samlrequest", "id_token", "nonce"
    ]

    public static func isAuthOrOAuthURL(_ url: URL) -> Bool {
        let pathLower = url.path.lowercased()
        if authPathIndicators.contains(where: { pathLower.contains($0) }) {
            return true
        }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let items = components.queryItems {
            let names = Set(items.map { $0.name.lowercased() })
            if !names.isDisjoint(with: authQueryIndicators) {
                return true
            }
            if names.contains("client_id") && names.contains("state") {
                return true
            }
        }
        return false
    }

    public static func clean(_ url: URL, config: TrackingCleanConfig) -> URLCleanResult {
        guard config.isEnabled,
              !isAuthOrOAuthURL(url),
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
