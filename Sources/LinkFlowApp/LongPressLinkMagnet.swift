import AppKit
import ApplicationServices
import LinkFlowCore
import SwiftUI

// MARK: - 辅助功能权限辅助

enum AccessibilityPermissionHelper {
    static var isTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// 触发系统辅助功能授权弹窗，并引导打开「隐私与安全性 → 辅助功能」
    static func requestAuthorizationAndOpenSettings() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - 无障碍附近链接空间吸附 & 划词提取器

struct MagnetExtractResult {
    let urls: [URL]
    let sourceApp: SourceAppInfo
}

enum AXLinkMagnetExtractor {
    private static var manualAXEnabledPIDs = Set<pid_t>()

    /// 明确属于非文本交互按钮/Chrome 控件的 AXRole，长按时不触发吸附以防误触
    private static let ignoredRoles: Set<String> = [
        "AXButton",
        "AXMenuBar",
        "AXMenuBarItem",
        "AXMenu",
        "AXMenuItem",
        "AXScrollBar",
        "AXSlider",
        "AXPopUpButton",
        "AXCheckBox",
        "AXRadioButton",
        "AXToolbar",
        "AXTabGroup",
        "AXDockItem",
        "AXGrowArea",
        "AXSplitter",
        "AXIncrementor",
        "AXDisclosureTriangle",
        "AXColorWell"
    ]

    /// 常见主流浏览器 Bundle ID（划词模式跳过其地址栏，避免选中当前网址时多余弹窗）
    private static let browserBundleIds: Set<String> = [
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
        "com.google.Chrome",
        "com.google.Chrome.canary",
        "com.microsoft.edgemac",
        "com.brave.Browser",
        "company.thebrowser.Browser", // Arc
        "org.mozilla.firefox",
        "app.zen-browser.zen",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "com.quark.desktop"
    ]

    /// 根据 AppKit 屏幕坐标（左下角原点）读取光标下及同行/兄弟节点的附近链接，并按空间距离排序
    static func extractLinksNear(
        cocoaPoint: NSPoint,
        excludedBundleIds: [String]
    ) -> MagnetExtractResult? {
        guard AXIsProcessTrusted() else { return nil }

        let axPoint = cocoaToAXPoint(cocoaPoint)
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.25)
        var elementRef: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(systemWide, Float(axPoint.x), Float(axPoint.y), &elementRef)
        guard status == .success, var element = elementRef else {
            return nil
        }
        AXUIElementSetMessagingTimeout(element, 0.25)

        guard let sourceApp = resolveAllowedSourceApp(for: element, excludedBundleIds: excludedBundleIds, method: "long-press-magnet") else {
            return nil
        }

        // 若是 Chromium / Electron 应用且初次未开启手动无障碍树，尝试安全唤醒一次后重新命中子元素
        if let pid = sourceApp.pid, !manualAXEnabledPIDs.contains(pid), shouldEnableManualAX(for: element) {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, 0.25)
            AXUIElementSetAttributeValue(appElement, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            manualAXEnabledPIDs.insert(pid)
            var refreshed: AXUIElement?
            if AXUIElementCopyElementAtPosition(systemWide, Float(axPoint.x), Float(axPoint.y), &refreshed) == .success,
               let refreshed {
                AXUIElementSetMessagingTimeout(refreshed, 0.25)
                element = refreshed
            }
        }

        if let role = stringAttribute(element, kAXRoleAttribute), ignoredRoles.contains(role) {
            return nil
        }

        var scoredCandidates: [(url: URL, distance: Double)] = []

        // 1. 优先检查 AXLink / AXURL（若光标就在一个已高亮的链接上，直接拿到真实目标 href）
        if let directURL = extractAXURL(from: element) {
            scoredCandidates.append((directURL, 0.0))
        } else if let parent = parentElement(of: element),
                  stringAttribute(parent, kAXRoleAttribute) == "AXLink",
                  let parentURL = extractAXURL(from: parent) {
            scoredCandidates.append((parentURL, 0.0))
        }

        // 2. 高精度文本位置吸附（备忘录、Safari、邮件、预览 PDF、原生文本框，支持跨行链接必中）
        let preciseResults = extractUsingTextRange(startingAt: element, axPoint: axPoint)
        scoredCandidates.append(contentsOf: preciseResults)

        // 3. 相邻兄弟节点空间吸附（解决按在「驱动软件地址：」等前导文本上时，跨节点吸出紧邻右侧的链接）
        if scoredCandidates.isEmpty {
            let siblingResults = extractFromSiblingElements(startingAt: element, axPoint: axPoint)
            scoredCandidates.append(contentsOf: siblingResults)
        }

        // 4. 优雅降级读取小块文本控件 / 消息气泡的 AXValue / AXTitle / AXDescription
        if scoredCandidates.isEmpty {
            let fallbackURLs = extractUsingFallbackTextBlock(startingAt: element)
            for (idx, u) in fallbackURLs.enumerated() {
                scoredCandidates.append((u, 50.0 + Double(idx)))
            }
        }

        return finalizeResult(scoredCandidates: scoredCandidates, sourceApp: sourceApp)
    }

    /// 纯只读无障碍读取当前划词选中的文本并提取网址（绝不模拟 ⌘C、绝不污染系统剪贴板）
    static func extractLinksFromCurrentSelection(
        nearCocoaPoint cocoaPoint: NSPoint,
        excludedBundleIds: [String]
    ) -> MagnetExtractResult? {
        guard AXIsProcessTrusted() else { return nil }

        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, 0.25)

        // 优先从当前焦点元素读取 AXSelectedText
        var focusedRef: CFTypeRef?
        var candidateElements: [AXUIElement] = []
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
           let ref = focusedRef,
           CFGetTypeID(ref) == AXUIElementGetTypeID() {
            let focused = (ref as! AXUIElement)
            AXUIElementSetMessagingTimeout(focused, 0.25)
            candidateElements.append(focused)
        }

        // 兜底：若焦点元素无选区，也尝试读取松手位置下的元素
        let axPoint = cocoaToAXPoint(cocoaPoint)
        var hitRef: AXUIElement?
        if AXUIElementCopyElementAtPosition(systemWide, Float(axPoint.x), Float(axPoint.y), &hitRef) == .success,
           let hit = hitRef {
            AXUIElementSetMessagingTimeout(hit, 0.25)
            candidateElements.append(hit)
        }

        for el in candidateElements {
            guard let sourceApp = resolveAllowedSourceApp(for: el, excludedBundleIds: excludedBundleIds, method: "selection-magnet") else {
                continue
            }

            // 跳过密码框与浏览器地址栏，避免无关打扰
            let role = stringAttribute(el, kAXRoleAttribute) ?? ""
            if role == "AXSecureTextField" { continue }
            if isLikelyBrowserAddressBar(element: el, role: role, bundleId: sourceApp.bundleId) {
                continue
            }

            if let selectedText = stringAttribute(el, kAXSelectedTextAttribute)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !selectedText.isEmpty,
               selectedText.count <= 4000 {
                let urls = ClipboardURLParser.extractAllWebURLs(from: selectedText, limit: 8)
                if !urls.isEmpty {
                    return MagnetExtractResult(urls: urls, sourceApp: sourceApp)
                }
            }
        }

        return nil
    }

    // MARK: - Source App & Guard Checks

    private static func resolveAllowedSourceApp(
        for element: AXUIElement,
        excludedBundleIds: [String],
        method: String
    ) -> SourceAppInfo? {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        guard pid > 0, pid != getpid() else { return nil }

        let runningApp = NSRunningApplication(processIdentifier: pid)
        let bundleId = runningApp?.bundleIdentifier
        if let bundleId {
            let excluded = excludedBundleIds.contains { $0.caseInsensitiveCompare(bundleId) == .orderedSame }
            if excluded {
                return nil
            }
        }

        let appName = runningApp?.localizedName ?? "外部应用"
        return SourceAppInfo(
            bundleId: bundleId,
            name: appName,
            appPath: runningApp?.bundleURL?.path,
            pid: pid,
            processNames: [appName],
            resolutionMethod: method
        )
    }

    private static func isLikelyBrowserAddressBar(element: AXUIElement, role: String, bundleId: String?) -> Bool {
        guard let bundleId, browserBundleIds.contains(bundleId) else { return false }
        guard role == "AXTextField" || role == "AXComboBox" else { return false }
        let subrole = (stringAttribute(element, kAXSubroleAttribute) ?? "").lowercased()
        if subrole == "axsearchfield" { return true }
        let desc = [
            stringAttribute(element, kAXDescriptionAttribute),
            stringAttribute(element, kAXRoleDescriptionAttribute),
            stringAttribute(element, kAXIdentifierAttribute)
        ].compactMap { $0?.lowercased() }.joined(separator: " ")

        let keywords = ["address", "location", "url", "omnibox", "地址", "网址", "搜索"]
        return keywords.contains { desc.contains($0) }
    }

    private static func finalizeResult(
        scoredCandidates: [(url: URL, distance: Double)],
        sourceApp: SourceAppInfo
    ) -> MagnetExtractResult? {
        let sorted = scoredCandidates.sorted { $0.distance < $1.distance }
        var seen = Set<String>()
        var finalURLs: [URL] = []
        for item in sorted {
            let key = item.url.absoluteString
            if seen.insert(key).inserted {
                finalURLs.append(item.url)
                if finalURLs.count >= 8 { break }
            }
        }
        guard !finalURLs.isEmpty else { return nil }
        return MagnetExtractResult(urls: finalURLs, sourceApp: sourceApp)
    }

    // MARK: - Precision Text & Spatial Distance Adsorption

    private static func extractUsingTextRange(
        startingAt element: AXUIElement,
        axPoint: CGPoint
    ) -> [(url: URL, distance: Double)] {
        var current: AXUIElement? = element
        for _ in 0..<3 {
            guard let el = current else { break }
            if let text = stringAttribute(el, kAXValueAttribute), !text.isEmpty {
                if let charIndex = characterIndexAtPoint(element: el, axPoint: axPoint) {
                    return scoreLinksInText(
                        text,
                        aroundCharIndex: charIndex,
                        element: el,
                        axPoint: axPoint
                    )
                }
            }
            current = parentElement(of: el)
        }
        return []
    }

    private static func scoreLinksInText(
        _ fullText: String,
        aroundCharIndex charIndex: Int,
        element: AXUIElement,
        axPoint: CGPoint
    ) -> [(url: URL, distance: Double)] {
        let nsText = fullText as NSString
        let totalLen = nsText.length
        guard totalLen > 0 else { return [] }

        let safeIndex = max(0, min(charIndex, totalLen - 1))
        let currentLineRange = nsText.lineRange(for: NSRange(location: safeIndex, length: 0))

        // 构造局部窗口：当前行 + 上下各最多 1 行（同时总长严格控制在 2400 字符以内，毫秒级完成）
        var sliceStart = currentLineRange.location
        if sliceStart > 0 {
            let prevLine = nsText.lineRange(for: NSRange(location: max(0, sliceStart - 1), length: 0))
            sliceStart = max(prevLine.location, safeIndex - 900)
        }
        var sliceEnd = currentLineRange.location + currentLineRange.length
        if sliceEnd < totalLen {
            let nextLine = nsText.lineRange(for: NSRange(location: min(totalLen - 1, sliceEnd), length: 0))
            sliceEnd = min(nextLine.location + nextLine.length, safeIndex + 900)
        }

        let sliceLength = max(0, min(totalLen - sliceStart, sliceEnd - sliceStart))
        guard sliceLength > 0 else { return [] }
        let sliceText = nsText.substring(with: NSRange(location: sliceStart, length: sliceLength))

        let matches = ClipboardURLParser.extractURLMatches(in: sliceText)
        guard !matches.isEmpty else { return [] }

        var scored: [(url: URL, distance: Double)] = []
        let lineStart = currentLineRange.location
        let lineEnd = currentLineRange.location + currentLineRange.length

        for match in matches {
            let absRange = NSRange(location: sliceStart + match.range.location, length: match.range.length)
            let isOnSameLine = absRange.location < lineEnd && (absRange.location + absRange.length) > lineStart

            // 如果光标字符直接落在该网址区间内（含跨行折断的网址），无条件距离 0.0 必中！
            if safeIndex >= absRange.location && safeIndex <= absRange.location + absRange.length {
                scored.append((match.url, 0.0))
                continue
            }

            if let bounds = boundsForRange(element: element, range: absRange),
               bounds.width > 1, bounds.height > 1,
               !(bounds.origin.x == 0 && bounds.origin.y == 0) {
                let dx = max(bounds.minX - axPoint.x, 0, axPoint.x - bounds.maxX)
                let dy = max(bounds.minY - axPoint.y, 0, axPoint.y - bounds.maxY)

                if dy <= 64 && dx <= 420 {
                    let weighted = hypot(dx, dy * 2.4)
                    scored.append((match.url, weighted))
                    continue
                }
            }

            // 控件不支持 AXBoundsForRange 或折行矩形有偏移时，按字符距离优雅评估
            let charDist: Int
            if safeIndex < absRange.location {
                charDist = absRange.location - safeIndex
            } else if safeIndex > absRange.location + absRange.length {
                charDist = safeIndex - (absRange.location + absRange.length)
            } else {
                charDist = 0
            }

            if isOnSameLine && charDist <= 300 {
                scored.append((match.url, Double(charDist) * 0.8 + 10.0))
            } else if !isOnSameLine && charDist <= 140 {
                scored.append((match.url, Double(charDist) * 2.2 + 90.0))
            }
        }

        return scored
    }

    // MARK: - Sibling Node Spatial Adsorption (Label + Adjacent Link/Text)

    private static func extractFromSiblingElements(
        startingAt element: AXUIElement,
        axPoint: CGPoint
    ) -> [(url: URL, distance: Double)] {
        guard let parent = parentElement(of: element) else { return [] }
        let parentRole = stringAttribute(parent, kAXRoleAttribute) ?? ""
        if parentRole == "AXWindow" || parentRole == "AXApplication" || parentRole == "AXScrollArea" {
            return []
        }

        let children = childrenElements(of: parent, limit: 18)
        guard !children.isEmpty else { return [] }

        var scored: [(url: URL, distance: Double)] = []
        for child in children {
            AXUIElementSetMessagingTimeout(child, 0.15)
            let frame = frameAttribute(child)
            var dist: Double = 40.0
            if let frame, frame.width > 0, frame.height > 0 {
                let dx = max(frame.minX - axPoint.x, 0, axPoint.x - frame.maxX)
                let dy = max(frame.minY - axPoint.y, 0, axPoint.y - frame.maxY)
                guard dy <= 52, dx <= 380 else { continue }
                dist = hypot(dx, dy * 2.5)
            }

            if let axURL = extractAXURL(from: child) {
                scored.append((axURL, dist))
                continue
            }

            let texts = [
                stringAttribute(child, kAXValueAttribute),
                stringAttribute(child, kAXTitleAttribute),
                stringAttribute(child, kAXDescriptionAttribute)
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0.count <= 1200 }

            for text in texts {
                let urls = ClipboardURLParser.extractAllWebURLs(from: text, limit: 4)
                for (i, u) in urls.enumerated() {
                    scored.append((u, dist + Double(i) * 2.0))
                }
            }
        }
        return scored
    }

    // MARK: - Fallback Block Extraction (WeChat / Telegram / Electron Bubbles)

    private static func extractUsingFallbackTextBlock(startingAt element: AXUIElement) -> [URL] {
        var current: AXUIElement? = element
        for depth in 0..<3 {
            guard let el = current else { break }
            let role = stringAttribute(el, kAXRoleAttribute) ?? ""
            if role == "AXWindow" || role == "AXApplication" || role == "AXScrollArea" {
                break
            }

            let elemSize = sizeAttribute(el)
            let isHugeContainer = (role == "AXWebArea" || (elemSize?.height ?? 0) > 460)

            let candidateTexts: [String] = [
                stringAttribute(el, kAXValueAttribute),
                stringAttribute(el, kAXTitleAttribute),
                stringAttribute(el, kAXDescriptionAttribute)
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            for text in candidateTexts {
                let maxAllowedLen = isHugeContainer ? 480 : 2800
                guard text.count <= maxAllowedLen else { continue }
                let urls = ClipboardURLParser.extractAllWebURLs(from: text, limit: 6)
                if !urls.isEmpty {
                    return urls
                }
            }

            if depth >= 1 && isHugeContainer {
                break
            }
            current = parentElement(of: el)
        }
        return []
    }

    // MARK: - Low-Level AX Helpers

    private static func cocoaToAXPoint(_ point: NSPoint) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? NSScreen.main?.frame.height ?? 900
        return CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    private static func shouldEnableManualAX(for element: AXUIElement) -> Bool {
        let role = stringAttribute(element, kAXRoleAttribute) ?? ""
        if role == "AXGroup" || role == "AXWebArea" || role == "AXUnknown" || role.isEmpty {
            return stringAttribute(element, kAXValueAttribute) == nil
        }
        return false
    }

    private static func parentElement(of element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value) == .success,
              let ref = value,
              CFGetTypeID(ref) == AXUIElementGetTypeID()
        else {
            return nil
        }
        return (ref as! AXUIElement)
    }

    private static func childrenElements(of element: AXUIElement, limit: Int) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let array = value as? [AXUIElement]
        else {
            return []
        }
        return Array(array.prefix(limit))
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let str = value as? String
        else {
            return nil
        }
        return str
    }

    private static func positionAttribute(_ element: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &value) == .success,
              let ref = value,
              CFGetTypeID(ref) == AXValueGetTypeID()
        else {
            return nil
        }
        let axVal = ref as! AXValue
        var pt = CGPoint.zero
        return AXValueGetValue(axVal, .cgPoint, &pt) ? pt : nil
    }

    private static func sizeAttribute(_ element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value) == .success,
              let ref = value,
              CFGetTypeID(ref) == AXValueGetTypeID()
        else {
            return nil
        }
        let axVal = ref as! AXValue
        var size = CGSize.zero
        return AXValueGetValue(axVal, .cgSize, &size) ? size : nil
    }

    private static func frameAttribute(_ element: AXUIElement) -> CGRect? {
        guard let origin = positionAttribute(element), let size = sizeAttribute(element) else {
            return nil
        }
        return CGRect(origin: origin, size: size)
    }

    private static func extractAXURL(from element: AXUIElement) -> URL? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &value) == .success,
              let ref = value
        else {
            return nil
        }
        if let url = ref as? URL, isWebURL(url) {
            return url
        }
        if let str = ref as? String, let url = ClipboardURLParser.extractFirstWebURL(from: str) {
            return url
        }
        return nil
    }

    private static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else {
            return false
        }
        return true
    }

    private static func characterIndexAtPoint(element: AXUIElement, axPoint: CGPoint) -> Int? {
        var mutablePoint = axPoint
        guard let pointValue = AXValueCreate(.cgPoint, &mutablePoint) else { return nil }
        var rangeRef: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXRangeForPositionParameterizedAttribute as CFString,
            pointValue,
            &rangeRef
        )
        guard status == .success,
              let ref = rangeRef,
              CFGetTypeID(ref) == AXValueGetTypeID()
        else {
            return nil
        }
        let axRangeVal = ref as! AXValue
        var cfRange = CFRange(location: 0, length: 0)
        guard AXValueGetValue(axRangeVal, .cfRange, &cfRange), cfRange.location >= 0 else {
            return nil
        }
        return cfRange.location
    }

    private static func boundsForRange(element: AXUIElement, range: NSRange) -> CGRect? {
        var cfRange = CFRange(location: range.location, length: max(1, range.length))
        guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var boundsRef: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &boundsRef
        )
        guard status == .success,
              let ref = boundsRef,
              CFGetTypeID(ref) == AXValueGetTypeID()
        else {
            return nil
        }
        let axRectVal = ref as! AXValue
        var rect = CGRect.zero
        guard AXValueGetValue(axRectVal, .cgRect, &rect),
              rect.width > 0 || rect.height > 0
        else {
            return nil
        }
        return rect
    }
}

// MARK: - 磁吸浮条交互目标与坐标映射

enum MagnetHitTarget: Hashable {
    case browser(String) // bundleId
    case routeByRule
    case cycleLink
    case togglePrivate
    case copyClean
    case close
}

struct MagnetHitRectPreferenceKey: PreferenceKey {
    static var defaultValue: [MagnetHitTarget: CGRect] = [:]
    static func reduce(value: inout [MagnetHitTarget: CGRect], nextValue: () -> [MagnetHitTarget: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

// MARK: - 长按吸附 & 划词选中被动监听管理器

@MainActor
final class LongPressLinkMagnetManager {
    private let appState: AppState
    private let panelController = MagnetLinkPanelController()

    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var holdTimer: Timer?
    private var selectionCheckTimer: Timer?

    private var isMonitoring: Bool = false
    private var isHoldTimerActive: Bool = false
    private var didStartExternalPress: Bool = false
    private var pressStartPoint: NSPoint = .zero
    private var pressClickCount: Int = 1
    private var maxDragDistanceDuringPress: CGFloat = 0
    private var didTriggerPanelForCurrentPress: Bool = false

    private var lastSelectionSignature: String?
    private var lastSelectionDate: Date = .distantPast

    /// 放宽至 10pt：彻底容忍手指按压微抖，同时与真正拖选文字（通常 > 25pt）清晰分界
    private let maxHoldDriftDistance: CGFloat = 10.0
    private let minSelectionDragDistance: CGFloat = 12.0

    var onActionSucceeded: (() -> Void)?

    init(appState: AppState) {
        self.appState = appState
    }

    func syncEnabledState() {
        let cfg = appState.config.longPressMagnet
        let shouldRun = (cfg.isEnabled || cfg.triggerOnTextSelection) && !appState.config.isPaused
        if shouldRun {
            startMonitoringIfNeeded()
        } else {
            stopMonitoring()
            panelController.dismissImmediately()
        }
    }

    func dismissPanelIfVisible() {
        panelController.dismissAnimated()
    }

    private func startMonitoringIfNeeded() {
        guard !isMonitoring else { return }
        isMonitoring = true

        // 纯只读全局监听：绝对不拦截、不阻塞系统及其他 App 的鼠标事件流
        globalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .scrollWheel, .keyDown]
        ) { [weak self] event in
            Task { @MainActor in
                self?.handleEvent(event, isLocal: false)
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .keyDown]
        ) { [weak self] event in
            Task { @MainActor in
                self?.handleEvent(event, isLocal: true)
            }
            return event
        }
    }

    private func stopMonitoring() {
        cancelPendingHold()
        cancelPendingSelectionCheck()
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        isMonitoring = false
        didStartExternalPress = false
        didTriggerPanelForCurrentPress = false
    }

    private func handleEvent(_ event: NSEvent, isLocal: Bool) {
        switch event.type {
        case .leftMouseDown:
            handleMouseDown(event, isLocal: isLocal)
        case .leftMouseDragged:
            handleMouseDragged()
        case .leftMouseUp:
            handleMouseUp()
        case .rightMouseDown, .scrollWheel:
            cancelPendingHold()
            cancelPendingSelectionCheck()
            didStartExternalPress = false
            if panelController.isShown && !panelController.containsScreenPoint(NSEvent.mouseLocation) {
                panelController.dismissAnimated()
            }
        case .keyDown:
            cancelPendingHold()
            cancelPendingSelectionCheck()
            didStartExternalPress = false
            if event.keyCode == 53 && panelController.isShown {
                panelController.dismissAnimated()
            }
        default:
            break
        }
    }

    private func handleMouseDown(_ event: NSEvent, isLocal: Bool) {
        cancelPendingHold()
        cancelPendingSelectionCheck()
        didStartExternalPress = false
        maxDragDistanceDuringPress = 0
        didTriggerPanelForCurrentPress = false

        let mouseLoc = NSEvent.mouseLocation

        // 若浮条已显示且点在浮条外，关闭浮条
        if panelController.isShown {
            if panelController.containsScreenPoint(mouseLoc) {
                return
            }
            panelController.dismissAnimated()
        }

        guard !isLocal else { return }

        let relevantModifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard relevantModifiers.isEmpty else { return }

        let cfg = appState.config.longPressMagnet
        guard (cfg.isEnabled || cfg.triggerOnTextSelection),
              !appState.config.isPaused,
              AccessibilityPermissionHelper.isTrusted
        else {
            return
        }

        // 跳过系统顶部菜单栏区域
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) {
            if mouseLoc.y >= screen.frame.maxY - 28 {
                return
            }
        }

        didStartExternalPress = true
        pressStartPoint = mouseLoc
        pressClickCount = max(1, event.clickCount)

        // 仅在启用了「长按左键吸附」且为单击起点时启动长按计时
        if cfg.isEnabled && pressClickCount == 1 {
            isHoldTimerActive = true
            let duration = max(0.25, min(1.0, cfg.holdDuration))
            let t = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.fireHoldTrigger()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            holdTimer = t
        }
    }

    private func handleMouseDragged() {
        let mouseLoc = NSEvent.mouseLocation

        if didTriggerPanelForCurrentPress && panelController.isShown {
            // 「按住滑选」实时高亮目标图标
            panelController.updateDragHover(at: mouseLoc)
            if (NSEvent.pressedMouseButtons & 1) == 0 {
                handleMouseUp()
            }
            return
        }

        guard didStartExternalPress else { return }
        let dist = hypot(mouseLoc.x - pressStartPoint.x, mouseLoc.y - pressStartPoint.y)
        maxDragDistanceDuringPress = max(maxDragDistanceDuringPress, dist)

        if isHoldTimerActive && dist > maxHoldDriftDistance {
            // 位移超过防抖容差，立即取消长按计时，避免干扰拖选（若用户开启了划词模式，会在松手时接力）
            cancelPendingHold()
        }
    }

    private func handleMouseUp() {
        let wasHoldTriggered = didTriggerPanelForCurrentPress
        let wasExternal = didStartExternalPress
        let clickCount = pressClickCount
        let maxDrag = maxDragDistanceDuringPress
        let releasePoint = NSEvent.mouseLocation

        cancelPendingHold()
        didStartExternalPress = false
        didTriggerPanelForCurrentPress = false

        if wasHoldTriggered && panelController.isShown {
            panelController.finishDragRelease(at: releasePoint, anchorPoint: pressStartPoint)
            return
        }

        // 可选划词模式：拖选位移 >= 12pt 或双击/三击选词松手后，纯只读检测选区是否含网址
        guard wasExternal,
              appState.config.longPressMagnet.triggerOnTextSelection,
              !appState.config.isPaused,
              AccessibilityPermissionHelper.isTrusted,
              (maxDrag >= minSelectionDragDistance || clickCount >= 2)
        else {
            return
        }

        scheduleSelectionExtraction(at: releasePoint)
    }

    private func scheduleSelectionExtraction(at releasePoint: NSPoint) {
        cancelPendingSelectionCheck()
        let t = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.fireSelectionTrigger(at: releasePoint)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        selectionCheckTimer = t
    }

    private func fireSelectionTrigger(at releasePoint: NSPoint) {
        selectionCheckTimer = nil
        guard appState.config.longPressMagnet.triggerOnTextSelection,
              !appState.config.isPaused,
              !panelController.isShown
        else {
            return
        }

        guard let extracted = AXLinkMagnetExtractor.extractLinksFromCurrentSelection(
            nearCocoaPoint: releasePoint,
            excludedBundleIds: appState.config.longPressMagnet.excludedBundleIds
        ) else {
            return
        }

        let signature = extracted.urls.map(\.absoluteString).joined(separator: "\n")
        let now = Date()
        if lastSelectionSignature == signature && now.timeIntervalSince(lastSelectionDate) < 0.7 {
            return
        }
        lastSelectionSignature = signature
        lastSelectionDate = now

        presentPanel(extracted: extracted, near: releasePoint, startInHoldDragMode: false)
    }

    private func cancelPendingHold() {
        holdTimer?.invalidate()
        holdTimer = nil
        isHoldTimerActive = false
    }

    private func cancelPendingSelectionCheck() {
        selectionCheckTimer?.invalidate()
        selectionCheckTimer = nil
    }

    private func fireHoldTrigger() {
        holdTimer = nil
        guard isHoldTimerActive else { return }
        isHoldTimerActive = false

        // 二次确认左键仍处于按住状态且未漂移
        guard (NSEvent.pressedMouseButtons & 1) != 0 else { return }
        let currentLoc = NSEvent.mouseLocation
        guard hypot(currentLoc.x - pressStartPoint.x, currentLoc.y - pressStartPoint.y) <= maxHoldDriftDistance else {
            return
        }

        guard let extracted = AXLinkMagnetExtractor.extractLinksNear(
            cocoaPoint: pressStartPoint,
            excludedBundleIds: appState.config.longPressMagnet.excludedBundleIds
        ) else {
            return
        }

        didTriggerPanelForCurrentPress = true
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        presentPanel(extracted: extracted, near: pressStartPoint, startInHoldDragMode: true)
    }

    private func presentPanel(
        extracted: MagnetExtractResult,
        near anchorPoint: NSPoint,
        startInHoldDragMode: Bool
    ) {
        panelController.show(
            urls: extracted.urls,
            sourceApp: extracted.sourceApp,
            browsers: appState.visibleHUDBrowsers,
            trackingConfig: appState.config.trackingClean,
            near: anchorPoint,
            startInHoldDragMode: startInHoldDragMode,
            onOpenInBrowser: { [weak self] url, target in
                self?.appState.openURLDirectly(url, in: target, sourceApp: extracted.sourceApp)
                self?.onActionSucceeded?()
            },
            onOpenByRule: { [weak self] url in
                self?.appState.routeURL(url, sourceApp: extracted.sourceApp, modifierFlags: [])
                self?.onActionSucceeded?()
            },
            onCopyClean: { [weak self] cleanedURL in
                self?.appState.copyToClipboard(cleanedURL.absoluteString)
                self?.onActionSucceeded?()
            }
        )
    }
}

// MARK: - 光标上方毛玻璃磁吸浮条控制器

@MainActor
final class MagnetLinkPanelController {
    private var panel: NonActivatingDropPanel?
    private var progressTimer: Timer?
    private let viewModel = MagnetLinkPanelViewModel()

    private let autoDismissDuration: TimeInterval = 6.0
    private var remainingTime: TimeInterval = 6.0
    private var isInHoldDragMode: Bool = false

    private var onOpenInBrowser: ((URL, BrowserTarget) -> Void)?
    private var onOpenByRule: ((URL) -> Void)?
    private var onCopyClean: ((URL) -> Void)?

    var isShown: Bool {
        panel?.isVisible ?? false
    }

    func containsScreenPoint(_ point: NSPoint) -> Bool {
        guard let frame = panel?.frame else { return false }
        return frame.insetBy(dx: -4, dy: -4).contains(point)
    }

    func show(
        urls: [URL],
        sourceApp: SourceAppInfo,
        browsers: [InstalledBrowser],
        trackingConfig: TrackingCleanConfig,
        near anchorPoint: NSPoint,
        startInHoldDragMode: Bool = true,
        onOpenInBrowser: @escaping (URL, BrowserTarget) -> Void,
        onOpenByRule: @escaping (URL) -> Void,
        onCopyClean: @escaping (URL) -> Void
    ) {
        stopTimers()

        self.onOpenInBrowser = onOpenInBrowser
        self.onOpenByRule = onOpenByRule
        self.onCopyClean = onCopyClean
        self.isInHoldDragMode = startInHoldDragMode
        self.remainingTime = autoDismissDuration

        viewModel.configure(urls: urls, browsers: browsers, trackingConfig: trackingConfig, sourceName: sourceApp.name)
        viewModel.dragHighlightedTarget = nil
        viewModel.isHoveringBar = false
        viewModel.progress = 1.0
        viewModel.isVisibleAnimated = false
        viewModel.hitRects = [:]

        let contentView = MagnetLinkPanelView(
            viewModel: viewModel,
            onSelectBrowser: { [weak self] browser, profile, forcePrivate in
                guard let self, let url = self.viewModel.currentOriginalURL else { return }
                let usePrivate = (forcePrivate || self.viewModel.openInPrivate) && browser.supportsPrivateMode
                let target = BrowserTarget(
                    bundleId: browser.bundleId,
                    displayName: browser.name,
                    appPath: browser.appPath,
                    profileDirectory: profile?.directory,
                    profileName: profile?.name,
                    openInPrivateMode: usePrivate
                )
                self.dismissAnimated {
                    onOpenInBrowser(url, target)
                }
            },
            onOpenByRule: { [weak self] in
                guard let self, let url = self.viewModel.currentOriginalURL else { return }
                self.dismissAnimated {
                    onOpenByRule(url)
                }
            },
            onCycleLink: { [weak self] in
                self?.viewModel.cycleNextURL()
                self?.remainingTime = self?.autoDismissDuration ?? 6.0
                self?.viewModel.progress = 1.0
            },
            onCopyClean: { [weak self] in
                guard let self, let url = self.viewModel.currentCleanedURL ?? self.viewModel.currentOriginalURL else { return }
                self.dismissAnimated {
                    onCopyClean(url)
                }
            },
            onClose: { [weak self] in
                self?.dismissAnimated()
            },
            onHoverBarChanged: { [weak self] hovering in
                self?.viewModel.isHoveringBar = hovering
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        let visibleCount = max(1, min(8, browsers.count))
        let minWidth: CGFloat = urls.count > 1 ? 236 : 196
        let width = max(minWidth, min(372, CGFloat(visibleCount) * 36 + CGFloat(max(0, visibleCount - 1)) * 5 + 22))
        let height: CGFloat = 74

        panel?.orderOut(nil)

        let dropPanel = NonActivatingDropPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        dropPanel.level = .statusBar
        dropPanel.isOpaque = false
        dropPanel.backgroundColor = .clear
        dropPanel.hasShadow = true
        dropPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        dropPanel.contentView = hosting

        let (finalOrigin, placedAbove) = computeOrigin(panelSize: NSSize(width: width, height: height), anchor: anchorPoint)
        viewModel.placedAboveAnchor = placedAbove

        let startOffsetY: CGFloat = placedAbove ? -8 : 8
        dropPanel.setFrameOrigin(NSPoint(x: finalOrigin.x, y: finalOrigin.y + startOffsetY))
        dropPanel.alphaValue = 0.0
        dropPanel.orderFrontRegardless()
        self.panel = dropPanel

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            dropPanel.animator().setFrameOrigin(finalOrigin)
            dropPanel.animator().alphaValue = 1.0
        }
        DispatchQueue.main.async { [weak self] in
            withAnimation(.spring(response: 0.30, dampingFraction: 0.76)) {
                self?.viewModel.isVisibleAnimated = true
            }
        }

        if !startInHoldDragMode {
            startAutoDismissCountdown()
        }
    }

    /// 鼠标按住不松拖动时，实时更新被滑中的目标（并给予轻触觉反馈）
    func updateDragHover(at screenPoint: NSPoint) {
        guard isInHoldDragMode else { return }
        let hit = hitTarget(at: screenPoint)
        if hit != viewModel.dragHighlightedTarget {
            viewModel.dragHighlightedTarget = hit
            if hit != nil {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        }
    }

    /// 鼠标松手时结算：滑到目标上直接执行，原地松手则留存浮条倒计时供从容点击
    func finishDragRelease(at screenPoint: NSPoint, anchorPoint: NSPoint) {
        isInHoldDragMode = false
        let hit = hitTarget(at: screenPoint) ?? viewModel.dragHighlightedTarget
        viewModel.dragHighlightedTarget = nil

        if let hit {
            executeHitTarget(hit)
            return
        }

        let distFromAnchor = hypot(screenPoint.x - anchorPoint.x, screenPoint.y - anchorPoint.y)
        if distFromAnchor <= 64 || containsScreenPoint(screenPoint) {
            startAutoDismissCountdown()
        } else {
            dismissAnimated()
        }
    }

    private func executeHitTarget(_ target: MagnetHitTarget) {
        switch target {
        case .browser(let bundleId):
            guard let url = viewModel.currentOriginalURL,
                  let browser = viewModel.browsers.first(where: { $0.bundleId == bundleId })
            else {
                dismissAnimated()
                return
            }
            let usePrivate = viewModel.openInPrivate && browser.supportsPrivateMode
            let browserTarget = BrowserTarget(
                bundleId: browser.bundleId,
                displayName: browser.name,
                appPath: browser.appPath,
                openInPrivateMode: usePrivate
            )
            let action = onOpenInBrowser
            dismissAnimated {
                action?(url, browserTarget)
            }

        case .routeByRule:
            guard let url = viewModel.currentOriginalURL else {
                dismissAnimated()
                return
            }
            let action = onOpenByRule
            dismissAnimated {
                action?(url)
            }

        case .cycleLink:
            viewModel.cycleNextURL()
            remainingTime = autoDismissDuration
            viewModel.progress = 1.0
            startAutoDismissCountdown()

        case .togglePrivate:
            viewModel.openInPrivate.toggle()
            remainingTime = autoDismissDuration
            viewModel.progress = 1.0
            startAutoDismissCountdown()

        case .copyClean:
            guard let url = viewModel.currentCleanedURL ?? viewModel.currentOriginalURL else {
                dismissAnimated()
                return
            }
            let action = onCopyClean
            dismissAnimated {
                action?(url)
            }

        case .close:
            dismissAnimated()
        }
    }

    private func hitTarget(at screenPoint: NSPoint) -> MagnetHitTarget? {
        guard let panel, panel.frame.contains(screenPoint) else { return nil }
        let localInAppKit = NSPoint(x: screenPoint.x - panel.frame.origin.x, y: screenPoint.y - panel.frame.origin.y)
        let pointInSwiftUI = CGPoint(x: localInAppKit.x, y: panel.frame.height - localInAppKit.y)

        for (target, rect) in viewModel.hitRects {
            if rect.insetBy(dx: -2, dy: -2).contains(pointInSwiftUI) {
                return target
            }
        }
        return nil
    }

    func dismissImmediately() {
        stopTimers()
        isInHoldDragMode = false
        panel?.orderOut(nil)
        panel = nil
    }

    func dismissAnimated(completion: (() -> Void)? = nil) {
        stopTimers()
        isInHoldDragMode = false
        guard let currentPanel = panel else {
            completion?()
            return
        }
        panel = nil

        withAnimation(.easeIn(duration: 0.14)) {
            viewModel.isVisibleAnimated = false
        }
        let dy: CGFloat = viewModel.placedAboveAnchor ? -6 : 6
        let targetOrigin = NSPoint(x: currentPanel.frame.origin.x, y: currentPanel.frame.origin.y + dy)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            currentPanel.animator().setFrameOrigin(targetOrigin)
            currentPanel.animator().alphaValue = 0.0
        }, completionHandler: {
            Task { @MainActor in
                currentPanel.orderOut(nil)
                completion?()
            }
        })
    }

    private func startAutoDismissCountdown() {
        stopTimers()
        remainingTime = autoDismissDuration
        viewModel.progress = 1.0
        let tick: TimeInterval = 0.05
        let t = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.viewModel.isHoveringBar { return }
                self.remainingTime -= tick
                self.viewModel.progress = max(0, min(1, self.remainingTime / self.autoDismissDuration))
                if self.remainingTime <= 0 {
                    self.dismissAnimated()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        progressTimer = t
    }

    private func stopTimers() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func computeOrigin(panelSize: NSSize, anchor: NSPoint) -> (NSPoint, Bool) {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = anchor.x - panelSize.width / 2
        x = max(visible.minX + 10, min(x, visible.maxX - panelSize.width - 10))

        let preferredAboveY = anchor.y + 22
        if preferredAboveY + panelSize.height + 8 <= visible.maxY {
            return (NSPoint(x: x, y: preferredAboveY), true)
        } else {
            let belowY = max(visible.minY + 10, anchor.y - panelSize.height - 22)
            return (NSPoint(x: x, y: belowY), false)
        }
    }
}

// MARK: - 磁吸浮条 ViewModel 与 SwiftUI 视图

@MainActor
final class MagnetLinkPanelViewModel: ObservableObject {
    @Published var urls: [URL] = []
    @Published var currentIndex: Int = 0
    @Published var currentCleanedURL: URL?
    @Published var strippedCount: Int = 0
    @Published var browsers: [InstalledBrowser] = []
    @Published var sourceName: String = ""
    @Published var openInPrivate: Bool = false
    @Published var hoveredBrowserId: String?
    @Published var dragHighlightedTarget: MagnetHitTarget?
    @Published var isHoveringBar: Bool = false
    @Published var progress: Double = 1.0
    @Published var isVisibleAnimated: Bool = false
    @Published var placedAboveAnchor: Bool = true

    var hitRects: [MagnetHitTarget: CGRect] = [:]
    private var trackingConfig: TrackingCleanConfig = TrackingCleanConfig()

    var currentOriginalURL: URL? {
        guard !urls.isEmpty, currentIndex >= 0, currentIndex < urls.count else { return nil }
        return urls[currentIndex]
    }

    func configure(urls: [URL], browsers: [InstalledBrowser], trackingConfig: TrackingCleanConfig, sourceName: String) {
        self.urls = urls
        self.currentIndex = 0
        self.browsers = browsers
        self.trackingConfig = trackingConfig
        self.sourceName = sourceName
        self.openInPrivate = false
        self.hoveredBrowserId = nil
        refreshCleanedCurrent()
    }

    func cycleNextURL() {
        guard urls.count > 1 else { return }
        currentIndex = (currentIndex + 1) % urls.count
        refreshCleanedCurrent()
    }

    private func refreshCleanedCurrent() {
        guard let url = currentOriginalURL else {
            currentCleanedURL = nil
            strippedCount = 0
            return
        }
        let res = URLCleaner.clean(url, config: trackingConfig)
        currentCleanedURL = res.url
        strippedCount = res.strippedCount
    }
}

struct MagnetLinkPanelView: View {
    @ObservedObject var viewModel: MagnetLinkPanelViewModel
    @Environment(\.colorScheme) private var colorScheme

    let onSelectBrowser: (InstalledBrowser, BrowserProfile?, Bool) -> Void
    let onOpenByRule: () -> Void
    let onCycleLink: () -> Void
    let onCopyClean: () -> Void
    let onClose: () -> Void
    let onHoverBarChanged: (Bool) -> Void

    private var hasPrivateBrowser: Bool {
        viewModel.browsers.contains(where: \.supportsPrivateMode)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    let isRuleHighlighted = viewModel.dragHighlightedTarget == .routeByRule
                    Button(action: onOpenByRule) {
                        HStack(spacing: 4) {
                            Image(systemName: "link.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundColor(.accentColor)

                            if let url = viewModel.currentCleanedURL ?? viewModel.currentOriginalURL {
                                Text(compactURL(url))
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundColor(isRuleHighlighted ? .accentColor : .primary.opacity(0.88))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .help("\(url.absoluteString)\n点击按默认分流规则打开")
                            }
                        }
                        .padding(.horizontal, 3)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isRuleHighlighted ? Color.accentColor.opacity(0.16) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .reportMagnetHit(.routeByRule)

                    if viewModel.urls.count > 1 {
                        let isCycleHit = viewModel.dragHighlightedTarget == .cycleLink
                        Button(action: onCycleLink) {
                            HStack(spacing: 2) {
                                Text("\(viewModel.currentIndex + 1)/\(viewModel.urls.count)")
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 7.5, weight: .bold))
                            }
                            .foregroundColor(isCycleHit ? .white : .accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(isCycleHit ? Color.accentColor : Color.accentColor.opacity(0.14))
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .help("附近检测到 \(viewModel.urls.count) 条链接，点击切换下一条")
                        .reportMagnetHit(.cycleLink)
                    }

                    Spacer(minLength: 3)

                    HStack(spacing: 3.5) {
                        let isCopyHit = viewModel.dragHighlightedTarget == .copyClean
                        Button(action: onCopyClean) {
                            Image(systemName: viewModel.strippedCount > 0 ? "sparkles" : "doc.on.doc")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundColor(isCopyHit ? .white : (viewModel.strippedCount > 0 ? .green : .secondary))
                                .frame(width: 17, height: 15)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(isCopyHit ? Color.green : (viewModel.strippedCount > 0 ? Color.green.opacity(0.14) : Color.primary.opacity(0.07)))
                                )
                        }
                        .buttonStyle(.plain)
                        .help(viewModel.strippedCount > 0 ? "净化 \(viewModel.strippedCount) 个追踪参数并复制" : "复制链接")
                        .reportMagnetHit(.copyClean)

                        if hasPrivateBrowser {
                            let isPrivateHit = viewModel.dragHighlightedTarget == .togglePrivate
                            Button {
                                viewModel.openInPrivate.toggle()
                            } label: {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 9))
                                    .foregroundColor((viewModel.openInPrivate || isPrivateHit) ? .white : .secondary)
                                    .frame(width: 17, height: 15)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill((viewModel.openInPrivate || isPrivateHit) ? Color.purple.opacity(0.88) : Color.primary.opacity(0.07))
                                    )
                            }
                            .buttonStyle(.plain)
                            .help(viewModel.openInPrivate ? "无痕模式已开启" : "切换无痕打开")
                            .reportMagnetHit(.togglePrivate)
                        }

                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundColor(.secondary)
                                .frame(width: 15, height: 15)
                                .background(Color.primary.opacity(0.06))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("关闭")
                        .reportMagnetHit(.close)
                    }
                    .fixedSize()
                }

                HStack(spacing: 5) {
                    ForEach(viewModel.browsers.prefix(8)) { browser in
                        let isDragHit = viewModel.dragHighlightedTarget == .browser(browser.bundleId)
                        let isHovered = isDragHit || viewModel.hoveredBrowserId == browser.bundleId
                        let isPrivate = viewModel.openInPrivate && browser.supportsPrivateMode

                        Button {
                            onSelectBrowser(browser, nil, false)
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(
                                        isHovered
                                            ? (isPrivate ? Color.purple.opacity(0.24) : Color.accentColor.opacity(0.20))
                                            : (colorScheme == .light ? Color.white.opacity(0.48) : Color.primary.opacity(0.06))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .stroke(
                                                isHovered
                                                    ? (isPrivate ? Color.purple.opacity(0.92) : Color.accentColor.opacity(0.92))
                                                    : Color.primary.opacity(0.07),
                                                lineWidth: isHovered ? 1.5 : 0.7
                                            )
                                    )

                                AppIconView(
                                    bundleId: browser.bundleId,
                                    appPath: browser.appPath,
                                    fallbackSymbol: "globe",
                                    size: 24
                                )
                                .scaleEffect(isHovered ? 1.16 : 1.0)
                                .shadow(color: .black.opacity(isHovered ? 0.24 : 0.10), radius: isHovered ? 4 : 1.5, y: 1)
                            }
                            .frame(width: 36, height: 36)
                            .animation(.spring(response: 0.20, dampingFraction: 0.70), value: isHovered)
                        }
                        .buttonStyle(.plain)
                        .onHover { inside in
                            viewModel.hoveredBrowserId = inside ? browser.bundleId : (viewModel.hoveredBrowserId == browser.bundleId ? nil : viewModel.hoveredBrowserId)
                        }
                        .reportMagnetHit(.browser(browser.bundleId))
                        .help(browser.profiles.count > 1 ? "\(browser.name)（松手直开 · 右键选账号）" : "用 \(browser.name) 打开")
                        .contextMenu {
                            if browser.profiles.count > 1 {
                                ForEach(browser.profiles) { profile in
                                    Button("用配置「\(profile.name)」打开") {
                                        onSelectBrowser(browser, profile, false)
                                    }
                                }
                            }
                            if browser.supportsPrivateMode {
                                Button("用无痕窗口打开") {
                                    onSelectBrowser(browser, nil, true)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 7)
            .padding(.bottom, 6)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.primary.opacity(0.06)
                    LinearGradient(
                        colors: [Color.accentColor.opacity(0.85), Color.purple.opacity(0.75)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: max(0, geo.size.width * viewModel.progress))
                }
            }
            .frame(height: 2)
        }
        .coordinateSpace(name: "magnetPanel")
        .onPreferenceChange(MagnetHitRectPreferenceKey.self) { rects in
            viewModel.hitRects = rects
        }
        .background(
            VisualEffectBlur(material: .popover, blendingMode: .behindWindow, state: .active)
        )
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(colorScheme == .light ? Color.black.opacity(0.12) : Color.white.opacity(0.18), lineWidth: 1)
        )
        .scaleEffect(viewModel.isVisibleAnimated ? 1.0 : 0.90, anchor: viewModel.placedAboveAnchor ? .bottom : .top)
        .onHover { hovering in
            onHoverBarChanged(hovering)
        }
    }

    private func compactURL(_ url: URL) -> String {
        var str = url.absoluteString
        if str.lowercased().hasPrefix("https://") {
            str = String(str.dropFirst("https://".count))
        } else if str.lowercased().hasPrefix("http://") {
            str = String(str.dropFirst("http://".count))
        }
        if str.lowercased().hasPrefix("www.") {
            str = String(str.dropFirst("www.".count))
        }
        if str.hasSuffix("/") { str.removeLast() }
        return str
    }
}

private extension View {
    func reportMagnetHit(_ target: MagnetHitTarget) -> some View {
        background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: MagnetHitRectPreferenceKey.self,
                    value: [target: geo.frame(in: .named("magnetPanel"))]
                )
            }
        )
    }
}
