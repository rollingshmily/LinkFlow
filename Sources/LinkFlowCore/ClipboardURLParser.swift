import Foundation

/// 从文本中提取到的单个网址匹配项（带原始文本范围，用于长按鼠标空间距离吸附）
public struct ExtractedURLMatch: Hashable {
    public let url: URL
    public let range: NSRange
    public let rawText: String

    public init(url: URL, range: NSRange, rawText: String) {
        self.url = url
        self.range = range
        self.rawText = rawText
    }
}

/// 从系统剪贴板、拖拽文本或屏幕无障碍纯文本中提取全部合法 http/https URL（支持多链接与无协议头裸域名智能补全）
public enum ClipboardURLParser {
    /// 高置信度裸域名 TLD（无路径也不会与文件名/代码变量混淆）
    private static let tier1BareTLDs: Set<String> = [
        "com", "cn", "net", "org", "edu", "gov",
        "xyz", "top", "vip", "icu", "online", "store",
        "wiki", "blog", "news", "cloud", "tech", "site",
        "live", "info", "biz", "club", "shop", "work"
    ]

    /// 次级 TLD：无 https:// 时需带路径（如 t.me/xxx、notion.so/xxx、b23.tv/xxx）或在知名站点白名单中
    private static let tier2BareTLDs: Set<String> = [
        "io", "ai", "dev", "app", "co", "me", "so", "to", "ly",
        "gg", "tv", "cc", "im", "be", "uk", "jp", "de", "fr",
        "hk", "tw", "sg", "kr", "eu", "ch", "nl", "au", "ca",
        "link", "pro", "page", "design", "codes"
    ]

    /// 知名短域 / 开发者站（即使不带路径也几乎 100% 是网址）
    private static let knownBareHosts: Set<String> = [
        "notion.so", "t.me", "youtu.be", "b23.tv", "x.com",
        "linear.app", "vercel.app", "netlify.app", "figma.com",
        "github.io", "gitlab.io", "v2ex.com", "xhslink.com",
        "bit.ly", "tinyurl.com", "discord.gg", "chat.openai.com",
        "claude.ai", "poe.com", "perplexity.ai", "deepseek.com",
        "huggingface.co", "npmjs.com", "pypi.org", "brew.sh"
    ]

    /// 常见文件扩展名（显式黑名单，绝不误判为裸域名）
    private static let blockedFileExtensions: Set<String> = [
        "swift", "json", "yaml", "yml", "toml", "plist", "xml", "csv",
        "txt", "md", "markdown", "log", "ini", "conf", "cfg", "env",
        "html", "htm", "css", "scss", "less", "js", "jsx", "ts", "tsx", "mjs", "cjs",
        "py", "rb", "go", "rs", "java", "kt", "c", "h", "cpp", "hpp", "m", "mm", "cs", "php",
        "sh", "zsh", "bash", "fish", "bat", "ps1",
        "png", "jpg", "jpeg", "gif", "webp", "svg", "ico", "heic", "pdf",
        "zip", "tar", "gz", "tgz", "rar", "7z", "dmg", "pkg", "ipa", "apk", "exe",
        "mp3", "mp4", "mov", "mkv", "wav", "flac", "avi",
        "doc", "docx", "xls", "xlsx", "ppt", "pptx", "key", "pages", "numbers",
        "lock", "bak", "tmp", "ds_store", "xcodeproj", "xcworkspace", "framework", "dylib", "a", "o"
    ]

    // 匹配带协议头的完整 http/https 链接（遇到空白、引号、中文字符或典型全角标点停止；ICU 使用 \uXXXX 格式）
    private static let explicitURLRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)\bhttps?://[^\s<>\"'\\`\u4E00-\u9FFF\u3000-\u303F\uFF00-\uFFEF]+"#,
        options: []
    )

    // 匹配裸域名 / localhost:port / IPv4:port
    private static let bareURLRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9@._/-])((?:www\.)?(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,12}|localhost:\d{2,5}|(?:\d{1,3}\.){3}\d{1,3}:\d{2,5})(?::\d{2,5})?(?:/[^\s<>\"'\\`\u4E00-\u9FFF\u3000-\u303F\uFF00-\uFFEF]*)?"#,
        options: []
    )

    // 用于在连续无空格的 URL token 内定位后续出现的 http:// 或 https://
    private static let innerSchemeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)https?://"#,
        options: []
    )

    /// 明确不属于“路径直拼代理/归档”的常见常规内容站（即便末尾带 `/` 后紧跟 `https://`，也判定为两条粘连的独立链接）
    private static let nonProxyRootDomains: Set<String> = [
        "github.com", "gitlab.com", "gitee.com",
        "xhslink.com", "xiaohongshu.com",
        "bilibili.com", "b23.tv",
        "youtube.com", "youtu.be",
        "twitter.com", "x.com",
        "zhihu.com", "weibo.com", "douyin.com", "iesdouyin.com",
        "weixin.qq.com", "mp.weixin.qq.com",
        "taobao.com", "tmall.com", "jd.com",
        "notion.so", "notion.site", "reddit.com", "medium.com", "v2ex.com"
    ]

    public static func extractFirstWebURL(from rawText: String?) -> URL? {
        extractAllWebURLs(from: rawText).first
    }

    /// 提取文本中的全部合法网页链接（保序去重，最多返回 12 条）
    public static func extractAllWebURLs(from rawText: String?, limit: Int = 12) -> [URL] {
        guard let rawText else { return [] }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 16384 else { return [] }

        let matches = extractURLMatches(in: trimmed)
        var seen = Set<String>()
        var result: [URL] = []
        for item in matches {
            let key = item.url.absoluteString
            if seen.insert(key).inserted {
                result.append(item.url)
                if result.count >= limit { break }
            }
        }
        return result
    }

    /// 提取文本中的所有网址及其在原文本中的 NSRange（按出现位置升序，不重叠）
    public static func extractURLMatches(in text: String) -> [ExtractedURLMatch] {
        guard !text.isEmpty, text.count <= 16384 else { return [] }
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        var occupiedRanges: [NSRange] = []
        var matches: [ExtractedURLMatch] = []

        // 1. 优先扫描显式 http:// / https:// 链接（最准确，并智能拆分无空格粘连的多个独立链接，同时保留合法跳转嵌套）
        if let regex = explicitURLRegex {
            for m in regex.matches(in: text, options: [], range: fullRange) {
                let rawToken = nsText.substring(with: m.range)
                let splitSegments = splitGluedExplicitURLToken(rawToken, baseLocation: m.range.location)
                for seg in splitSegments {
                    let (cleaned, trimmedLen) = trimTrailingPunctuation(seg.text)
                    let adjustedRange = NSRange(location: seg.location, length: (seg.text as NSString).length - trimmedLen)
                    guard adjustedRange.length > 0, let url = validWebURL(from: cleaned) else { continue }
                    matches.append(ExtractedURLMatch(url: url, range: adjustedRange, rawText: cleaned))
                    occupiedRanges.append(adjustedRange)
                }
            }
        }

        // 2. 补充扫描裸域名、localhost:port 与 IP:port（跳过已被显式 URL 覆盖的区间）
        if let regex = bareURLRegex {
            for m in regex.matches(in: text, options: [], range: fullRange) {
                guard !overlapsAny(m.range, with: occupiedRanges) else { continue }

                // 排除紧跟在 :// 后的残留、以及邮箱地址 user@domain.com 或代码路径片段
                if isPrecededByEmailOrScheme(in: nsText, location: m.range.location) {
                    continue
                }

                let raw = nsText.substring(with: m.range)
                let (cleaned, trimmedLen) = trimTrailingPunctuation(raw)
                let adjustedRange = NSRange(location: m.range.location, length: m.range.length - trimmedLen)
                guard adjustedRange.length > 0,
                      let url = parseBareWebURL(cleaned)
                else {
                    continue
                }

                // 若右侧紧跟 @ 说明是邮箱用户名部分（极罕见如 a.com@b.com）
                let endLoc = adjustedRange.location + adjustedRange.length
                if endLoc < nsText.length, nsText.character(at: endLoc) == 64 { // '@'
                    continue
                }

                matches.append(ExtractedURLMatch(url: url, range: adjustedRange, rawText: cleaned))
                occupiedRanges.append(adjustedRange)
            }
        }

        return matches.sorted { $0.range.location < $1.range.location }
    }

    // MARK: - Glued URL Splitting vs Legitimate Nested Redirects

    /// 区分「两个毫不相干的链接无空格粘在一起」与「合法跳转/代理/OAuth 嵌套 URL」：
    /// - 紧挨 `=`、`?`、`&`、`#`、`,` 后出现的 `https://`（如 `?target=https://...`、`?redirect_uri=https://...`）：合法嵌套，整条保留；
    /// - 紧挨 `/` 后出现的 `https://`：若外层为归档/反代/阅读器/通用短链路径（如 `web.archive.org/web/.../https://...`、`r.jina.ai/https://...`、`ghproxy.../https://...`），整条保留；若外层是明确的非代理内容站（如 `github.com/a/b/https://xhslink.com/...`），切分为两条；
    /// - 紧挨普通字母/数字/连字符后出现的 `https://`（如 `mi-band-deskhttps://xhslink.com/...`）：100% 属于粘连，直接精准切分并保留各自 NSRange。
    private static func splitGluedExplicitURLToken(
        _ token: String,
        baseLocation: Int
    ) -> [(text: String, location: Int)] {
        let nsToken = token as NSString
        guard let regex = innerSchemeRegex else {
            return [(token, baseLocation)]
        }

        let schemeMatches = regex.matches(in: token, options: [], range: NSRange(location: 0, length: nsToken.length))
        guard schemeMatches.count > 1 else {
            return [(token, baseLocation)]
        }

        var splitOffsets: [Int] = [0]
        var currentSegStart = 0

        for idx in 1..<schemeMatches.count {
            let pos = schemeMatches[idx].range.location
            guard pos > currentSegStart else { continue }

            let prefixBeforeInner = nsToken.substring(with: NSRange(location: currentSegStart, length: pos - currentSegStart))
            if !isLegitimateNestedURLPrefix(prefixBeforeInner) {
                splitOffsets.append(pos)
                currentSegStart = pos
            }
        }

        var segments: [(text: String, location: Int)] = []
        for i in 0..<splitOffsets.count {
            let start = splitOffsets[i]
            let end = (i + 1 < splitOffsets.count) ? splitOffsets[i + 1] : nsToken.length
            guard end > start else { continue }
            let segText = nsToken.substring(with: NSRange(location: start, length: end - start))
            segments.append((segText, baseLocation + start))
        }
        return segments
    }

    private static func isLegitimateNestedURLPrefix(_ prefix: String) -> Bool {
        guard let prevChar = prefix.last else { return true }

        // 1. Query / Fragment / 键值对分隔符后紧跟的 http(s)://，属于标准跳转参数（如 ?target=https://...）
        if prevChar == "=" || prevChar == "?" || prevChar == "&" || prevChar == "#" || prevChar == "," {
            return true
        }

        // 2. 斜杠 `/` 后紧跟 http(s)://：区分路径代理/归档站与普通内容站末尾带斜杠误粘连
        if prevChar == "/" {
            guard let outerURL = URL(string: prefix),
                  let host = outerURL.host?.lowercased()
            else {
                return false
            }

            // 已知明确属于普通内容站（非通用路径代理）：如 github.com/user/repo/https://xhslink.com/... -> 应拆分
            let isNonProxyContentSite = nonProxyRootDomains.contains { domain in
                host == domain || host.hasSuffix("." + domain)
            }
            if isNonProxyContentSite {
                return false
            }

            // 其余域名（如 web.archive.org/web/2026/、r.jina.ai/、ghproxy.net/、12ft.io/、自建代理等）保留为完整嵌套链接
            return true
        }

        // 3. 前面是普通字母、数字、-、_ 等（如 mi-band-deskhttps://xhslink.com/... 或 id=123https://...）：判定为误粘连
        return false
    }

    // MARK: - Bare Domain Heuristics & Validation

    private static func parseBareWebURL(_ candidate: String) -> URL? {
        guard !candidate.isEmpty,
              !candidate.contains(where: { $0.isWhitespace || $0.isNewline })
        else {
            return nil
        }

        // 1. localhost:port 或 IPv4:port 默认补全 http://
        let lower = candidate.lowercased()
        if lower.hasPrefix("localhost:") {
            return validWebURL(from: "http://\(candidate)")
        }
        if isValidIPv4WithPort(candidate) {
            return validWebURL(from: "http://\(candidate)")
        }

        // 2. 分离 host[:port] 与 path/query
        let slashIndex = candidate.firstIndex(of: "/")
        let hostAndPort = slashIndex.map { String(candidate[..<$0]) } ?? candidate
        let hasPath = slashIndex != nil
        let hostOnly = hostAndPort.split(separator: ":", maxSplits: 1).first.map(String.init) ?? hostAndPort
        let hostLower = hostOnly.lowercased()

        let labels = hostLower.split(separator: ".").map(String.init)
        guard labels.count >= 2,
              let tld = labels.last,
              labels.allSatisfy({ !$0.isEmpty && $0.count <= 63 })
        else {
            return nil
        }

        // 排除常见文件扩展名（如 main.swift / config.json / LinkFlow.app）
        if blockedFileExtensions.contains(tld) {
            return nil
        }

        // 排除全数字主干（如版本号 1.2.3 或小数）
        if labels.allSatisfy({ $0.allSatisfy(\.isNumber) }) {
            return nil
        }

        // 知名白名单站点直接放行（如 notion.so、t.me、linear.app、b23.tv、github.io）
        let rootTwoLabels = labels.suffix(2).joined(separator: ".")
        let isKnownSite = knownBareHosts.contains(hostLower) || knownBareHosts.contains(rootTwoLabels)
        let hasWWW = labels.first == "www"

        if isKnownSite || hasWWW {
            return validWebURL(from: "https://\(candidate)")
        }

        // 防止驼峰代码表达式（例如 appState.config.site）误判为裸域名：无路径且 host 含大小写混合时拒绝
        let hasMixedCaseInHost = hostOnly.contains(where: \.isUppercase) && hostOnly.contains(where: \.isLowercase)
        if hasMixedCaseInHost && !hasPath {
            return nil
        }

        // Tier 1 高可信顶级域：无路径也放行（如 github.com、example.cn、v2ex.com）
        if tier1BareTLDs.contains(tld) {
            // 二级主干长度至少 2（排除单字母代码如 a.com? 留白名单 x.com 已在上方放行）
            let sld = labels[labels.count - 2]
            guard sld.count >= 2 || hasPath else { return nil }
            return validWebURL(from: "https://\(candidate)")
        }

        // Tier 2 短/开发者顶级域：必须带具体路径（如 foo.io/docs、bar.dev/api）才识别，杜绝文件名/代码误判
        if tier2BareTLDs.contains(tld) {
            guard hasPath else { return nil }
            // 排除典型类 Unix 共享库路径如 libfoo.so/something 不常见但检查前置
            if tld == "so", labels[labels.count - 2].hasPrefix("lib") {
                return nil
            }
            return validWebURL(from: "https://\(candidate)")
        }

        return nil
    }

    private static func isValidIPv4WithPort(_ candidate: String) -> Bool {
        let hostAndPort = candidate.split(separator: "/", maxSplits: 1).first.map(String.init) ?? candidate
        let parts = hostAndPort.split(separator: ":")
        guard parts.count == 2,
              let port = Int(parts[1]),
              (1...65535).contains(port)
        else {
            return false
        }
        let octets = parts[0].split(separator: ".")
        guard octets.count == 4 else { return false }
        return octets.allSatisfy { octet in
            if let num = Int(octet), (0...255).contains(num) { return true }
            return false
        }
    }

    private static func trimTrailingPunctuation(_ raw: String) -> (String, Int) {
        var result = raw
        var trimmed = 0

        let alwaysTrim: Set<Character> = [",", ".", ";", ":", "!", "?", "'", "\"", "`", "。", "，", "；", "：", "！", "？", "、", "》", "」", "』", "】", "）"]
        let pairs: [(open: Character, close: Character)] = [("(", ")"), ("[", "]"), ("{", "}"), ("<", ">")]

        while let last = result.last {
            if alwaysTrim.contains(last) {
                result.removeLast()
                trimmed += 1
                continue
            }
            var trimmedUnmatchedClose = false
            for pair in pairs where last == pair.close {
                let openCount = result.filter { $0 == pair.open }.count
                let closeCount = result.filter { $0 == pair.close }.count
                if closeCount > openCount {
                    result.removeLast()
                    trimmed += 1
                    trimmedUnmatchedClose = true
                }
                break
            }
            if !trimmedUnmatchedClose {
                break
            }
        }
        return (result, trimmed)
    }

    private static func isPrecededByEmailOrScheme(in nsText: NSString, location: Int) -> Bool {
        guard location > 0 else { return false }
        let prevChar = nsText.character(at: location - 1)
        // '@' (64), '/' (47), ':' (58), '.' (46)
        if prevChar == 64 || prevChar == 47 || prevChar == 58 || prevChar == 46 {
            return true
        }
        return false
    }

    private static func overlapsAny(_ range: NSRange, with existing: [NSRange]) -> Bool {
        let start = range.location
        let end = range.location + range.length
        for r in existing {
            let rStart = r.location
            let rEnd = r.location + r.length
            if start < rEnd && end > rStart {
                return true
            }
        }
        return false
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
