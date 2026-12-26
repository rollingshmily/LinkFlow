import Foundation
import LinkFlowCore

private var passedCount = 0
private var failedCount = 0

private func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if condition() {
        passedCount += 1
    } else {
        failedCount += 1
        fputs("❌ FAIL [\(file):\(line)] \(message)\n", stderr)
    }
}

private func run(_ name: String, _ block: () throws -> Void) {
    do {
        try block()
        print("✅ \(name)")
    } catch {
        failedCount += 1
        fputs("❌ ERROR in \(name): \(error)\n", stderr)
    }
}

@main
enum LinkFlowSelfTestMain {
    static func main() {
        let safari = BrowserTarget(bundleId: "com.apple.Safari", displayName: "Safari", appPath: "/Applications/Safari.app")
        let chrome = BrowserTarget(bundleId: "com.google.Chrome", displayName: "Google Chrome", appPath: "/Applications/Google Chrome.app")

        run("来源应用分流（Codex 桌面 / Codex CLI 进程链 → Safari，其他 → Chrome）") {
            let codexRule = RoutingRule(
                name: "Codex → Safari",
                sourceApps: [SourceAppMatcher(bundleId: nil, name: "Codex")],
                urlMatchMode: .any,
                urlPattern: "",
                action: .openInBrowser,
                target: safari
            )
            let config = AppConfig(defaultBrowser: chrome, rules: [codexRule])

            let codexDesktop = SourceAppInfo(bundleId: "com.openai.codex", name: "Codex", appPath: "/Applications/Codex.app")
            let res1 = RuleEngine.evaluate(url: URL(string: "https://platform.openai.com/docs")!, sourceApp: codexDesktop, config: config)
            expect(res1.targetBrowser.bundleId == "com.apple.Safari", "Codex desktop should route to Safari")
            expect(res1.matchedRule?.name == "Codex → Safari", "Should match Codex rule")

            let codexCLI = SourceAppInfo(
                bundleId: "com.googlecode.iterm2",
                name: "iTerm2",
                processNames: ["open", "codex", "zsh", "iTerm2"]
            )
            let res2 = RuleEngine.evaluate(url: URL(string: "https://auth.openai.com/authorize")!, sourceApp: codexCLI, config: config)
            expect(res2.targetBrowser.bundleId == "com.apple.Safari", "Codex CLI in terminal process chain should route to Safari")

            let slack = SourceAppInfo(bundleId: "com.tinyspeck.slackmacgap", name: "Slack")
            let res3 = RuleEngine.evaluate(url: URL(string: "https://github.com/apple/swift")!, sourceApp: slack, config: config)
            expect(res3.targetBrowser.bundleId == "com.google.Chrome", "Slack should fallback to Chrome")
            expect(res3.matchedRule == nil, "Slack should not match Codex rule")
        }

        run("规则优先级与域名/通配符/正则匹配") {
            let workRule = RoutingRule(name: "GitHub 走 Chrome", urlMatchMode: .domain, urlPattern: "github.com, gitlab.com", action: .openInBrowser, target: chrome)
            let regexRule = RoutingRule(name: "本地开发走 Safari", urlMatchMode: .regex, urlPattern: "^https?://localhost:[0-9]+/", action: .openInBrowser, target: safari)
            let wildcardRule = RoutingRule(name: "Figma 询问", urlMatchMode: .wildcard, urlPattern: "*figma.com/file/*", action: .askWithHUD, target: chrome)
            let config = AppConfig(defaultBrowser: safari, rules: [workRule, regexRule, wildcardRule])

            let r1 = RuleEngine.evaluate(url: URL(string: "https://api.github.com/repos")!, sourceApp: .unknown, config: config)
            expect(r1.targetBrowser.bundleId == "com.google.Chrome", "Subdomain api.github.com should match github.com")

            let r2 = RuleEngine.evaluate(url: URL(string: "http://localhost:3000/dashboard")!, sourceApp: .unknown, config: config)
            expect(r2.targetBrowser.bundleId == "com.apple.Safari" && r2.matchedRule?.name == "本地开发走 Safari", "Regex localhost should match Safari")

            let r3 = RuleEngine.evaluate(url: URL(string: "https://www.figma.com/file/abc123/design")!, sourceApp: .unknown, config: config)
            expect(r3.action == .askWithHUD, "Wildcard Figma rule should trigger HUD")
        }

        run("URL 追踪参数净化与功能参数保护") {
            let cleanConfig = TrackingCleanConfig(isEnabled: true)

            let dirty1 = URL(string: "https://example.com/post?id=42&utm_source=twitter&fbclid=xyz&spm_id_from=333.1007")!
            let cleaned1 = URLCleaner.clean(dirty1, config: cleanConfig)
            expect(cleaned1.strippedCount == 3, "Should strip 3 tracking params, got \(cleaned1.strippedCount)")
            expect(cleaned1.url.absoluteString == "https://example.com/post?id=42", "Cleaned URL mismatch: \(cleaned1.url.absoluteString)")

            let dirtyYT = URL(string: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=43s&si=track123")!
            let cleanedYT = URLCleaner.clean(dirtyYT, config: cleanConfig)
            expect(cleanedYT.strippedCount == 1, "YouTube should strip only si")
            expect(cleanedYT.url.absoluteString.contains("t=43s"), "YouTube timestamp t must be preserved")

            let dirtyXHS = URL(string: "https://www.xiaohongshu.com/explore/123?xsec_token=abc&utm_source=share")!
            let cleanedXHS = URLCleaner.clean(dirtyXHS, config: cleanConfig)
            expect(cleanedXHS.strippedCount == 1, "Xiaohongshu should strip only utm_source")
            expect(cleanedXHS.url.absoluteString.contains("xsec_token=abc"), "Xiaohongshu xsec_token must be preserved")

            // OAuth / 授权登录链接自动免净化保护
            let oauthURL = URL(string: "https://mcp.cloudflare.com/authorize?client_id=abc&redirect_uri=https%3A%2F%2Fantigravity.google.com%2Foauth%2Fcallback&state=xyz&utm_source=login&si=keepme")!
            let cleanedOAuth = URLCleaner.clean(oauthURL, config: cleanConfig)
            expect(cleanedOAuth.strippedCount == 0, "OAuth URL must not strip any parameter")
            expect(cleanedOAuth.url == oauthURL, "OAuth URL must remain untouched")
        }

        run("linkflow:// 自定义协议解析") {
            let dl1 = LinkFlowDeepLink.parse(URL(string: "linkflow://open?browser=Safari&url=https%3A%2F%2Fgithub.com%2Fapple")!)
            if case .openURL(let targetURL, let explicitBrowser, let forceHUD, let sourceName) = dl1 {
                expect(targetURL.absoluteString == "https://github.com/apple", "DeepLink target URL mismatch")
                expect(explicitBrowser == "Safari", "DeepLink browser mismatch")
                expect(forceHUD == false && sourceName == nil, "DeepLink flags mismatch")
            } else {
                expect(false, "Expected .openURL deep link")
            }

            let dl2 = LinkFlowDeepLink.parse(URL(string: "linkflow://open?hud=1&source=Codex&url=https%3A%2F%2Fopenai.com")!)
            if case .openURL(_, _, let forceHUD, let sourceName) = dl2 {
                expect(forceHUD == true && sourceName == "Codex", "DeepLink HUD & source mismatch")
            } else {
                expect(false, "Expected .openURL with HUD")
            }

            let dl3 = LinkFlowDeepLink.parse(URL(string: "linkflow://settings")!)
            expect(dl3 == .openWindow(tab: "settings"), "Expected openWindow(settings)")
        }

        run("语义化版本号比较（自动更新判定）") {
            expect(UpdateService.isNewerVersion("v1.0.2", than: "1.0.1") == true, "1.0.2 > 1.0.1")
            expect(UpdateService.isNewerVersion("1.1.0", than: "1.0.9") == true, "1.1.0 > 1.0.9")
            expect(UpdateService.isNewerVersion("v1.0.1", than: "1.0.1") == false, "1.0.1 == 1.0.1")
            expect(UpdateService.isNewerVersion("1.0.0", than: "1.0.1") == false, "1.0.0 < 1.0.1")
        }

        run("剪贴板链接提取与询问模式 / 旧配置向后兼容") {
            let direct = ClipboardURLParser.extractFirstWebURL(from: "  https://github.com/rollingshmily/LinkFlow  ")
            expect(direct?.absoluteString == "https://github.com/rollingshmily/LinkFlow", "Should parse direct URL")

            let sharedText = ClipboardURLParser.extractFirstWebURL(from: "快来看看这个好用的开源项目 https://example.com/demo?utm_source=wx 太香了")
            expect(sharedText?.host == "example.com", "Should extract URL embedded in share text")

            let plainText = ClipboardURLParser.extractFirstWebURL(from: "这是一段没有链接的普通文本")
            expect(plainText == nil, "Plain text should return nil")

            // 询问模式应忽略普通规则并直接返回 .askWithHUD
            let askConfig = AppConfig(defaultBrowser: chrome, rules: [RoutingRule(name: "", target: safari)], alwaysAskWithHUD: true)
            let askEval = RuleEngine.evaluate(url: URL(string: "https://apple.com")!, sourceApp: .unknown, config: askConfig)
            expect(askEval.action == .askWithHUD, "alwaysAskWithHUD should force .askWithHUD")

            // 旧版 config.json 缺少 alwaysAskWithHUD 字段时应无损解码
            let legacyJSON = """
            {"schemaVersion":1,"defaultBrowser":{"bundleId":"com.apple.Safari","displayName":"Safari","openInPrivateMode":false},"rules":[],"isPaused":false,"hudModifierKey":"option","showHUDWhenNoRuleMatches":false,"hiddenBrowserBundleIds":[],"browserOrderBundleIds":[],"trackingClean":{"isEnabled":true,"stripQueryParams":["utm_source"]},"showMenuBarNotifications":false,"maxHistoryCount":200}
            """.data(using: .utf8)!
            let decodedLegacy = try JSONDecoder().decode(AppConfig.self, from: legacyJSON)
            expect(decodedLegacy.alwaysAskWithHUD == false, "Legacy JSON should decode with alwaysAskWithHUD = false")
        }

        run("防循环自跳转保护") {
            let selfTarget = BrowserTarget(bundleId: LinkFlowConstants.bundleIdentifier, displayName: "LinkFlow")
            let config = AppConfig(defaultBrowser: selfTarget, rules: [])
            let res = RuleEngine.evaluate(url: URL(string: "https://apple.com")!, sourceApp: .unknown, config: config)
            expect(res.targetBrowser.bundleId == "com.apple.Safari", "Self-target must fallback to Safari")
        }

        run("ConfigStore 持久化读写闭环") {
            let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("linkflow-test-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: tempDir) }
            let store = ConfigStore(baseDirectoryURL: tempDir)
            let rule = RoutingRule(
                name: "WeChat → Chrome Work",
                sourceApps: [SourceAppMatcher(bundleId: "com.tencent.xinWeChat", name: "WeChat")],
                urlMatchMode: .contains,
                urlPattern: "docs",
                action: .openInBrowser,
                target: BrowserTarget(bundleId: "com.google.Chrome", displayName: "Google Chrome", profileDirectory: "Profile 1", profileName: "工作账号")
            )
            let original = AppConfig(defaultBrowser: safari, rules: [rule])
            try store.saveConfig(original)
            let reloaded = store.loadConfig(installedBrowsers: [])
            expect(reloaded == original, "Reloaded config should match saved config")
        }

        run("真实环境扫描浏览器、Profile 与进程溯源") {
            let browsers = BrowserScanner.scanInstalledBrowsers()
            expect(!browsers.isEmpty, "Should detect at least one browser on this Mac")
            print("   扫描到浏览器 (\(browsers.count) 款)：")
            for b in browsers {
                let profileSummary = b.profiles.isEmpty ? "无多配置" : "Profiles: " + b.profiles.map(\.name).joined(separator: ", ")
                print("   - \(b.name) [\(b.bundleId)] (\(profileSummary))")
            }

            let resolver = SourceAppResolver()
            let selfResolved = resolver.resolvePID(getpid())
            expect(selfResolved != nil, "SourceAppResolver should trace current process tree")
            if let s = selfResolved {
                print("   当前进程溯源结果：\(s.name) [method=\(s.resolutionMethod), chain=\(s.processNames.prefix(4).joined(separator: " -> "))]")
            }
        }

        print("\n自测总结：\(passedCount) 项通过，\(failedCount) 项失败")
        if failedCount > 0 {
            exit(1)
        }
    }
}
