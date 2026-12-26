import Foundation

public enum RuleEngine {
    public static func evaluate(
        url: URL,
        sourceApp: SourceAppInfo,
        config: AppConfig
    ) -> RouteEvaluationResult {
        let cleanResult = URLCleaner.clean(url, config: config.trackingClean)
        let effectiveURL = cleanResult.url

        if config.isPaused {
            return RouteEvaluationResult(
                originalURL: url,
                cleanedURL: effectiveURL,
                strippedParamCount: cleanResult.strippedCount,
                sourceApp: sourceApp,
                matchedRule: nil,
                action: .openInBrowser,
                targetBrowser: safeTarget(config.defaultBrowser)
            )
        }

        if config.alwaysAskWithHUD {
            return RouteEvaluationResult(
                originalURL: url,
                cleanedURL: effectiveURL,
                strippedParamCount: cleanResult.strippedCount,
                sourceApp: sourceApp,
                matchedRule: nil,
                action: .askWithHUD,
                targetBrowser: safeTarget(config.defaultBrowser)
            )
        }

        for rule in config.rules where rule.isEnabled {
            if matches(rule: rule, url: effectiveURL, sourceApp: sourceApp) {
                return RouteEvaluationResult(
                    originalURL: url,
                    cleanedURL: effectiveURL,
                    strippedParamCount: cleanResult.strippedCount,
                    sourceApp: sourceApp,
                    matchedRule: rule,
                    action: rule.action,
                    targetBrowser: safeTarget(rule.target)
                )
            }
        }

        let fallbackAction: RuleAction = config.showHUDWhenNoRuleMatches ? .askWithHUD : .openInBrowser
        return RouteEvaluationResult(
            originalURL: url,
            cleanedURL: effectiveURL,
            strippedParamCount: cleanResult.strippedCount,
            sourceApp: sourceApp,
            matchedRule: nil,
            action: fallbackAction,
            targetBrowser: safeTarget(config.defaultBrowser)
        )
    }

    public static func matches(rule: RoutingRule, url: URL, sourceApp: SourceAppInfo) -> Bool {
        if !rule.sourceApps.isEmpty {
            let sourceMatched = rule.sourceApps.contains { matcher in
                matchesSourceApp(matcher: matcher, sourceApp: sourceApp)
            }
            if !sourceMatched {
                return false
            }
        }

        return matchesURL(mode: rule.urlMatchMode, pattern: rule.urlPattern, url: url)
    }

    public static func matchesSourceApp(matcher: SourceAppMatcher, sourceApp: SourceAppInfo) -> Bool {
        // 1. 精确 Bundle ID 匹配（忽略大小写）
        if let expectedBundle = matcher.bundleId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !expectedBundle.isEmpty,
           let actualBundle = sourceApp.bundleId?.trimmingCharacters(in: .whitespacesAndNewlines),
           !actualBundle.isEmpty,
           expectedBundle.caseInsensitiveCompare(actualBundle) == .orderedSame {
            return true
        }

        // 2. 应用路径匹配
        if let expectedPath = matcher.appPath, !expectedPath.isEmpty,
           let actualPath = sourceApp.appPath, !actualPath.isEmpty,
           URL(fileURLWithPath: expectedPath).standardizedFileURL == URL(fileURLWithPath: actualPath).standardizedFileURL {
            return true
        }

        // 3. 名称与进程树名称匹配（支持 Codex CLI、Electron Helper、未安装应用的手动关键词匹配）
        let targetName = normalizeAppName(matcher.name)
        guard !targetName.isEmpty else { return false }

        let actualName = normalizeAppName(sourceApp.name)
        if !actualName.isEmpty && (actualName == targetName || actualName.contains(targetName)) {
            return true
        }

        // 匹配进程树中的任意进程名（例如在终端里跑 codex，processNames 包含 "codex"）
        for proc in sourceApp.processNames {
            let normalizedProc = normalizeAppName(proc)
            if normalizedProc == targetName || normalizedProc.contains(targetName) {
                return true
            }
        }

        // 如果规则只写了应用名没有 bundleId，也尝试比对 bundleId 末段
        if matcher.bundleId == nil, let actualBundle = sourceApp.bundleId?.lowercased() {
            let segments = actualBundle.split(separator: ".").map(String.init)
            if segments.contains(where: { $0 == targetName || $0.contains(targetName) }) {
                return true
            }
        }

        return false
    }

    public static func matchesURL(mode: URLMatchMode, pattern: String, url: URL) -> Bool {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        if mode == .any || trimmed.isEmpty {
            return true
        }

        let tokens = trimmed
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == "，" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if tokens.isEmpty { return true }

        let absoluteLower = url.absoluteString.lowercased()
        let hostLower = (url.host ?? "").lowercased()

        switch mode {
        case .any:
            return true
        case .domain:
            return tokens.contains { rawToken in
                var domain = rawToken.lowercased()
                if let range = domain.range(of: "://") {
                    domain = String(domain[range.upperBound...])
                }
                if let slashIdx = domain.firstIndex(of: "/") {
                    domain = String(domain[..<slashIdx])
                }
                if domain.hasPrefix("*.") {
                    domain = String(domain.dropFirst(2))
                }
                guard !domain.isEmpty else { return false }
                return hostLower == domain || hostLower.hasSuffix("." + domain)
            }
        case .contains:
            return tokens.contains { token in
                absoluteLower.contains(token.lowercased())
            }
        case .wildcard:
            return tokens.contains { token in
                wildcardMatch(pattern: token.lowercased(), text: absoluteLower)
                    || wildcardMatch(pattern: token.lowercased(), text: hostLower)
            }
        case .regex:
            // 正则模式将整段 pattern 视为一个表达式，避免逗号被误切
            guard let regex = try? NSRegularExpression(pattern: trimmed, options: [.caseInsensitive]) else {
                return false
            }
            let str = url.absoluteString
            let range = NSRange(str.startIndex..<str.endIndex, in: str)
            return regex.firstMatch(in: str, options: [], range: range) != nil
        }
    }

    private static func wildcardMatch(pattern: String, text: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: pattern)
            .replacingOccurrences(of: "\\*", with: ".*")
            .replacingOccurrences(of: "\\?", with: ".")
        guard let regex = try? NSRegularExpression(pattern: "^\(escaped)$", options: [.caseInsensitive]) else {
            return false
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    private static func normalizeAppName(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.hasSuffix(".app") {
            s = String(s.dropLast(4))
        }
        return s
    }

    private static func safeTarget(_ target: BrowserTarget) -> BrowserTarget {
        if target.bundleId.caseInsensitiveCompare(LinkFlowConstants.bundleIdentifier) == .orderedSame {
            return .safariFallback
        }
        return target
    }
}
