import Foundation

/// GitHub Releases 轻量级原生自动更新引擎（零第三方依赖）
public struct GitHubReleaseInfo: Codable, Hashable {
    public let tagName: String
    public let version: String
    public let name: String
    public let body: String
    public let htmlURL: URL
    public let assetName: String?
    public let assetDownloadURL: URL?
    public let assetSize: Int64?
    public let publishedAt: String?

    public init(
        tagName: String,
        version: String,
        name: String,
        body: String,
        htmlURL: URL,
        assetName: String?,
        assetDownloadURL: URL?,
        assetSize: Int64?,
        publishedAt: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.assetName = assetName
        self.assetDownloadURL = assetDownloadURL
        self.assetSize = assetSize
        self.publishedAt = publishedAt
    }
}

public enum UpdateCheckError: LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case noDownloadableAsset
    case extractionFailed(String)
    case installFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "无法解析 GitHub 更新响应"
        case .httpStatus(let code):
            return "检查更新失败（HTTP \(code)），请检查网络连接"
        case .noDownloadableAsset:
            return "该版本未附带可自动安装的 macOS 压缩包，请前往 GitHub 手动下载"
        case .extractionFailed(let detail):
            return "解压更新包失败：\(detail)"
        case .installFailed(let detail):
            return "安装新版本失败：\(detail)"
        }
    }
}

public enum UpdateService {
    public static let repoOwner = "rollingshmily"
    public static let repoName = "LinkFlow"
    public static let releasesPageURL = URL(string: "https://github.com/\(repoOwner)/\(repoName)/releases")!
    public static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/\(repoOwner)/\(repoName)/releases/latest")!

    public static var currentAppVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.1"
    }

    /// 语义化版本号比较：若 remote 比 current 更新则返回 true
    public static func isNewerVersion(_ remote: String, than current: String) -> Bool {
        let rParts = parseVersionComponents(remote)
        let cParts = parseVersionComponents(current)
        let maxLen = max(rParts.count, cParts.count)
        for idx in 0..<maxLen {
            let rv = idx < rParts.count ? rParts[idx] : 0
            let cv = idx < cParts.count ? cParts[idx] : 0
            if rv != cv {
                return rv > cv
            }
        }
        return false
    }

    public static func parseVersionComponents(_ raw: String) -> [Int] {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.lowercased().hasPrefix("v") {
            cleaned = String(cleaned.dropFirst())
        }
        if let dashIdx = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dashIdx])
        }
        return cleaned.split(separator: ".").map { Int($0) ?? 0 }
    }

    public static func fetchLatestRelease() async throws -> GitHubReleaseInfo {
        var request = URLRequest(url: latestReleaseAPIURL)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("LinkFlow/\(currentAppVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateCheckError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateCheckError.httpStatus(http.statusCode)
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String,
              let htmlStr = json["html_url"] as? String,
              let htmlURL = URL(string: htmlStr)
        else {
            throw UpdateCheckError.invalidResponse
        }

        let name = (json["name"] as? String) ?? tagName
        let body = (json["body"] as? String) ?? ""
        let publishedAt = json["published_at"] as? String

        var chosenAssetName: String?
        var chosenAssetURL: URL?
        var chosenAssetSize: Int64?

        if let assets = json["assets"] as? [[String: Any]] {
            // 优先匹配 LinkFlow-*-macOS-*.zip，否则任意 .zip
            let preferred = assets.first(where: { asset in
                guard let n = (asset["name"] as? String)?.lowercased() else { return false }
                return n.hasSuffix(".zip") && (n.contains("macos") || n.contains("arm64") || n.contains("linkflow"))
            }) ?? assets.first(where: { (($0["name"] as? String)?.lowercased().hasSuffix(".zip") ?? false) })

            if let preferred,
               let aName = preferred["name"] as? String,
               let dlStr = preferred["browser_download_url"] as? String,
               let dlURL = URL(string: dlStr) {
                chosenAssetName = aName
                chosenAssetURL = dlURL
                if let sizeNum = preferred["size"] as? NSNumber {
                    chosenAssetSize = sizeNum.int64Value
                }
            }
        }

        let normalizedVersion = tagName.lowercased().hasPrefix("v") ? String(tagName.dropFirst()) : tagName
        return GitHubReleaseInfo(
            tagName: tagName,
            version: normalizedVersion,
            name: name,
            body: body,
            htmlURL: htmlURL,
            assetName: chosenAssetName,
            assetDownloadURL: chosenAssetURL,
            assetSize: chosenAssetSize,
            publishedAt: publishedAt
        )
    }

    /// 准备无缝原地替换重启脚本：解压 zip -> 校验 LinkFlow.app -> 清除隔离标记 -> 等待当前进程退出后覆盖并重启
    public static func prepareAndLaunchSelfUpdate(zipFileURL: URL) throws {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("linkflow-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        // 1. 使用系统 ditto 解压保留权限与签名结构
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zipFileURL.path, stagingDir.path]
        let errPipe = Pipe()
        unzip.standardError = errPipe
        try unzip.run()
        unzip.waitUntilExit()
        if unzip.terminationStatus != 0 {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "ditto exit \(unzip.terminationStatus)"
            throw UpdateCheckError.extractionFailed(errText)
        }

        // 2. 查找解压出的 LinkFlow.app
        guard let extractedApp = findAppBundle(in: stagingDir) else {
            throw UpdateCheckError.extractionFailed("压缩包内未找到 LinkFlow.app")
        }

        // 校验可执行文件存在
        let binaryPath = extractedApp.appendingPathComponent("Contents/MacOS/LinkFlow").path
        guard fm.isExecutableFile(atPath: binaryPath) else {
            throw UpdateCheckError.extractionFailed("更新包中的 LinkFlow 可执行文件不完整")
        }

        // 3. 清除下载带来的 quarantine 隔离属性
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-cr", extractedApp.path]
        try? xattr.run()
        xattr.waitUntilExit()

        // 4. 确定目标安装路径（默认覆盖当前正在运行的 .app，若非 .app 形态则安装到 /Applications/LinkFlow.app）
        let targetAppURL: URL
        if Bundle.main.bundleURL.pathExtension == "app" {
            targetAppURL = Bundle.main.bundleURL
        } else {
            targetAppURL = URL(fileURLWithPath: "/Applications/LinkFlow.app")
        }

        let parentDir = targetAppURL.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parentDir.path) else {
            throw UpdateCheckError.installFailed("目录 \(parentDir.path) 无写入权限，请手动下载更新")
        }

        // 5. 编写独立后台替换脚本并拉起
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let scriptURL = stagingDir.appendingPathComponent("apply_update.sh")
        let escapedTarget = shellEscape(targetAppURL.path)
        let escapedSource = shellEscape(extractedApp.path)
        let escapedStaging = shellEscape(stagingDir.path)
        let escapedZip = shellEscape(zipFileURL.path)

        let script = """
        #!/usr/bin/env bash
        set -euo pipefail
        for _ in {1..40}; do
            if ! kill -0 \(currentPID) 2>/dev/null; then
                break
            fi
            sleep 0.15
        done
        rm -rf \(escapedTarget)
        mv \(escapedSource) \(escapedTarget)
        /usr/bin/xattr -cr \(escapedTarget) 2>/dev/null || true
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f \(escapedTarget) 2>/dev/null || true
        sleep 0.3
        /usr/bin/open -a \(escapedTarget)
        rm -rf \(escapedStaging) \(escapedZip) 2>/dev/null || true
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let runner = Process()
        runner.executableURL = URL(fileURLWithPath: "/bin/bash")
        runner.arguments = [scriptURL.path]
        runner.standardOutput = FileHandle.nullDevice
        runner.standardError = FileHandle.nullDevice
        try runner.run()
    }

    private static func findAppBundle(in root: URL) -> URL? {
        let fm = FileManager.default
        let direct = root.appendingPathComponent("LinkFlow.app")
        if fm.fileExists(atPath: direct.path) {
            return direct
        }
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }
        for case let fileURL as URL in enumerator {
            if fileURL.pathExtension == "app" && fileURL.lastPathComponent.lowercased().contains("linkflow") {
                return fileURL
            }
        }
        return nil
    }

    private static func shellEscape(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
