import AppKit
import LinkFlowCore
import SwiftUI

// MARK: - 设置页交互与微动效状态托管（零 @State 宏，零后台待机功耗）

enum SettingsClickMode: String, CaseIterable, Identifiable {
    case smartRoute
    case askWhenUnmatched
    case alwaysAsk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .smartRoute: return "智能分流"
        case .askWhenUnmatched: return "兜底询问"
        case .alwaysAsk: return "每次询问"
        }
    }

    var subtitle: String {
        switch self {
        case .smartRoute: return "命中走规则，其余走默认"
        case .askWhenUnmatched: return "未命中规则时弹出小窗"
        case .alwaysAsk: return "点击任意链接都弹出小窗"
        }
    }

    var accentColor: Color {
        switch self {
        case .smartRoute: return .accentColor
        case .askWhenUnmatched: return .teal
        case .alwaysAsk: return .purple
        }
    }
}

enum SettingsDemoStageKind: Hashable {
    case clickMode(SettingsClickMode)
    case longPress
    case selection
    case clipboard
    case trackingClean
}

@MainActor
final class SettingsUIState: ObservableObject {
    @Published var isTrackingParamsExpanded: Bool = false
    @Published var isDeepLinkExpanded: Bool = false
    @Published var isUpdateExpanded: Bool = false

    @Published var hoveredDemo: SettingsDemoStageKind?

    // 各微动效舞台相位：0 为静态清晰定格帧，1..3 为灵动演绎帧
    @Published var clickModePhase: Int = 0
    @Published var animatingClickMode: SettingsClickMode?
    @Published var longPressPhase: Int = 0
    @Published var selectionPhase: Int = 0
    @Published var clipboardPhase: Int = 0
    @Published var trackingSweepPhase: Int = 0 // 0 静止, 1 扫光, 2 已净化定格

    private var scheduledWorkItems: [DispatchWorkItem] = []
    private var hoverLoopTimer: Timer?

    func setHovered(_ kind: SettingsDemoStageKind, hovering: Bool) {
        if hovering {
            guard hoveredDemo != kind else { return }
            hoveredDemo = kind
            playOnce(kind)
            startHoverLoop(for: kind)
        } else if hoveredDemo == kind {
            hoveredDemo = nil
            stopHoverLoop()
            resetToIdle(kind)
        }
    }

    /// 拨动开关或点选模式卡片时立刻演绎一遍真实效果
    func triggerOnce(_ kind: SettingsDemoStageKind) {
        stopHoverLoop()
        playOnce(kind)
    }

    func stopAllAnimations() {
        stopHoverLoop()
        cancelScheduledItems()
        hoveredDemo = nil
        clickModePhase = 0
        animatingClickMode = nil
        longPressPhase = 0
        selectionPhase = 0
        clipboardPhase = 0
        trackingSweepPhase = 0
    }

    private func startHoverLoop(for kind: SettingsDemoStageKind) {
        stopHoverLoop()
        let timer = Timer.scheduledTimer(withTimeInterval: 2.35, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.hoveredDemo == kind else { return }
                self.playOnce(kind)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverLoopTimer = timer
    }

    private func stopHoverLoop() {
        hoverLoopTimer?.invalidate()
        hoverLoopTimer = nil
    }

    private func cancelScheduledItems() {
        for item in scheduledWorkItems { item.cancel() }
        scheduledWorkItems.removeAll()
    }

    private func schedule(after delay: TimeInterval, _ block: @escaping @MainActor () -> Void) {
        let item = DispatchWorkItem {
            Task { @MainActor in
                block()
            }
        }
        scheduledWorkItems.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func resetToIdle(_ kind: SettingsDemoStageKind) {
        cancelScheduledItems()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
            switch kind {
            case .clickMode:
                clickModePhase = 0
                animatingClickMode = nil
            case .longPress:
                longPressPhase = 0
            case .selection:
                selectionPhase = 0
            case .clipboard:
                clipboardPhase = 0
            case .trackingClean:
                trackingSweepPhase = 0
            }
        }
    }

    private func playOnce(_ kind: SettingsDemoStageKind) {
        cancelScheduledItems()
        switch kind {
        case .clickMode(let mode):
            animatingClickMode = mode
            clickModePhase = 0
            schedule(after: 0.05) { [weak self] in
                withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                    self?.clickModePhase = 1
                }
            }
            schedule(after: 0.52) { [weak self] in
                withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) {
                    self?.clickModePhase = 2
                }
            }
            schedule(after: 1.55) { [weak self] in
                guard let self, self.hoveredDemo != kind else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    self.clickModePhase = 0
                    self.animatingClickMode = nil
                }
            }

        case .longPress:
            longPressPhase = 0
            schedule(after: 0.05) { [weak self] in
                withAnimation(.easeOut(duration: 0.34)) {
                    self?.longPressPhase = 1
                }
            }
            schedule(after: 0.45) { [weak self] in
                withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                    self?.longPressPhase = 2
                }
            }
            schedule(after: 0.96) { [weak self] in
                withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                    self?.longPressPhase = 3
                }
            }
            schedule(after: 1.85) { [weak self] in
                guard let self, self.hoveredDemo != kind else { return }
                withAnimation(.easeOut(duration: 0.24)) {
                    self.longPressPhase = 0
                }
            }

        case .selection:
            selectionPhase = 0
            schedule(after: 0.05) { [weak self] in
                withAnimation(.easeInOut(duration: 0.42)) {
                    self?.selectionPhase = 1
                }
            }
            schedule(after: 0.50) { [weak self] in
                withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
                    self?.selectionPhase = 2
                }
            }
            schedule(after: 1.65) { [weak self] in
                guard let self, self.hoveredDemo != kind else { return }
                withAnimation(.easeOut(duration: 0.24)) {
                    self.selectionPhase = 0
                }
            }

        case .clipboard:
            clipboardPhase = 0
            schedule(after: 0.05) { [weak self] in
                withAnimation(.easeOut(duration: 0.24)) {
                    self?.clipboardPhase = 1
                }
            }
            schedule(after: 0.34) { [weak self] in
                withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                    self?.clipboardPhase = 2
                }
            }
            schedule(after: 1.65) { [weak self] in
                guard let self, self.hoveredDemo != kind else { return }
                withAnimation(.easeOut(duration: 0.24)) {
                    self.clipboardPhase = 0
                }
            }

        case .trackingClean:
            trackingSweepPhase = 1
            schedule(after: 0.58) { [weak self] in
                withAnimation(.spring(response: 0.42, dampingFraction: 0.80)) {
                    self?.trackingSweepPhase = 2
                }
            }
            schedule(after: 1.90) { [weak self] in
                guard let self, self.hoveredDemo != kind else { return }
                withAnimation(.easeOut(duration: 0.25)) {
                    self.trackingSweepPhase = 0
                }
            }
        }
    }
}

// MARK: - 1. 点击链接模式卡片迷你舞台

struct ClickModeMiniStage: View {
    let mode: SettingsClickMode
    let isSelected: Bool
    let phase: Int
    let isAnimating: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var stageBg: Color {
        colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.05)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(stageBg)

            switch mode {
            case .smartRoute:
                smartRouteScene
            case .askWhenUnmatched:
                unmatchedAskScene
            case .alwaysAsk:
                alwaysAskScene
            }
        }
        .frame(height: 44)
        .clipped()
    }

    private var smartRouteScene: some View {
        let active = isAnimating && phase >= 1
        let arrived = isAnimating && phase >= 2
        return ZStack {
            // 分支连线
            Path { path in
                path.move(to: CGPoint(x: 24, y: 22))
                path.addLine(to: CGPoint(x: 42, y: 22))
                path.addCurve(to: CGPoint(x: 74, y: 12), control1: CGPoint(x: 54, y: 22), control2: CGPoint(x: 56, y: 12))
                path.move(to: CGPoint(x: 42, y: 22))
                path.addCurve(to: CGPoint(x: 74, y: 32), control1: CGPoint(x: 54, y: 22), control2: CGPoint(x: 56, y: 32))
            }
            .stroke(
                isSelected ? Color.accentColor.opacity(0.42) : Color.primary.opacity(0.16),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
            )
            .frame(width: 96, height: 44)

            // 左侧小链接起点
            HStack(spacing: 0) {
                Circle()
                    .fill(Color.accentColor.opacity(isSelected ? 0.92 : 0.55))
                    .frame(width: 14, height: 14)
                    .overlay(
                        Image(systemName: "link")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundColor(.white)
                    )
                    .offset(x: arrived ? 48 : (active ? 20 : 0), y: arrived ? -10 : 0)
                    .opacity(arrived ? 0.0 : 1.0)
                Spacer()
            }
            .frame(width: 96)
            .padding(.leading, 14)

            // 固定起点微图标（当光球飞走时留在原地）
            HStack(spacing: 0) {
                Circle()
                    .fill(Color.accentColor.opacity(isSelected ? 0.22 : 0.12))
                    .frame(width: 14, height: 14)
                    .overlay(
                        Image(systemName: "link")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundColor(isSelected ? .accentColor : .secondary)
                    )
                Spacer()
            }
            .frame(width: 96)
            .padding(.leading, 14)

            // 右侧两个目标浏览器圆点
            VStack(spacing: 8) {
                Circle()
                    .fill(Color.blue.opacity(arrived ? 1.0 : 0.85))
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.8))
                    .scaleEffect(arrived ? 1.28 : 1.0)
                    .shadow(color: .blue.opacity(arrived ? 0.65 : 0.15), radius: arrived ? 5 : 1)

                Circle()
                    .fill(Color.orange.opacity(0.75))
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 0.8))
            }
            .offset(x: 30)
        }
    }

    private var unmatchedAskScene: some View {
        let popupShown = !isAnimating || phase >= 2
        let linkMoved = isAnimating && phase >= 1
        return ZStack {
            HStack(spacing: 8) {
                // 链接经过虚线菱形（未命中）
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color.teal.opacity(isSelected ? 0.22 : 0.12))
                    .frame(width: 16, height: 16)
                    .overlay(
                        Image(systemName: "questionmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(isSelected ? .teal : .secondary)
                    )
                    .scaleEffect(linkMoved && !popupShown ? 1.18 : 1.0)

                Image(systemName: "arrow.right")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.secondary.opacity(0.55))

                // 弹出的迷你小浮条
                miniPopoverPill(accent: .teal, highlightIdx: popupShown ? 1 : -1)
                    .scaleEffect(popupShown ? 1.0 : 0.68)
                    .opacity(popupShown ? 1.0 : 0.25)
            }
        }
    }

    private var alwaysAskScene: some View {
        let pulse = isAnimating && phase == 1
        let popped = !isAnimating || phase >= 2
        return ZStack {
            VStack(spacing: 4) {
                miniPopoverPill(accent: .purple, highlightIdx: popped ? 0 : -1)
                    .scaleEffect(popped ? 1.0 : 0.72, anchor: .bottom)
                    .opacity(popped ? 1.0 : 0.22)
                    .offset(y: popped ? 0 : 4)

                // 底部迷你链接条 + 点击脉冲
                ZStack {
                    Capsule()
                        .fill(Color.purple.opacity(isSelected ? 0.45 : 0.25))
                        .frame(width: 34, height: 3.5)
                    if pulse {
                        Circle()
                            .stroke(Color.purple.opacity(0.7), lineWidth: 1.5)
                            .frame(width: 16, height: 16)
                    }
                }
            }
        }
    }

    private func miniPopoverPill(accent: Color, highlightIdx: Int) -> some View {
        let colors: [Color] = [.blue, .orange, .purple]
        return HStack(spacing: 3.5) {
            ForEach(0..<3, id: \.self) { idx in
                Circle()
                    .fill(colors[idx].opacity(highlightIdx == idx ? 1.0 : 0.78))
                    .frame(width: 9, height: 9)
                    .scaleEffect(highlightIdx == idx ? 1.18 : 1.0)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4.5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(colorScheme == .light ? Color.white.opacity(0.88) : Color.white.opacity(0.14))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(isSelected ? accent.opacity(0.55) : Color.primary.opacity(0.12), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
    }
}

// MARK: - 2. 纯文本 & 剪贴板 左侧微缩动作画框（62 × 40pt）

struct LongPressDemoStage: View {
    let phase: Int // 0 定格黄金帧, 1 按住波纹, 2 弹出浮条, 3 滑上图标高亮
    let isEnabled: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let showRipple = phase == 1 || phase == 0
        let showPill = phase == 0 || phase >= 2
        let slideUp = phase == 3

        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(colorScheme == .light ? Color.black.opacity(0.04) : Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
                )

            // 模拟文档内文字行 + 蓝色未高亮网址
            VStack(alignment: .leading, spacing: 3.5) {
                Spacer()
                HStack(spacing: 3) {
                    Capsule()
                        .fill(Color.primary.opacity(0.18))
                        .frame(width: 11, height: 3)
                    Capsule()
                        .fill(Color.accentColor.opacity(isEnabled ? 0.78 : 0.35))
                        .frame(width: 28, height: 3)
                    Capsule()
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: 7, height: 3)
                }
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 36, height: 2.5)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)

            // 长按扩散光波
            Circle()
                .stroke(Color.accentColor.opacity(phase == 1 ? 0.85 : 0.38), lineWidth: 1.4)
                .frame(width: phase == 1 ? 18 : 11, height: phase == 1 ? 18 : 11)
                .offset(x: 2, y: 8)
                .opacity(showRipple && isEnabled ? 1 : 0)

            // 指针上方弹出的迷你吸附浮条
            HStack(spacing: 3) {
                Circle().fill(Color.blue).frame(width: 6.5, height: 6.5)
                Circle()
                    .fill(Color.orange)
                    .frame(width: 6.5, height: 6.5)
                    .scaleEffect(slideUp ? 1.35 : 1.0)
                    .shadow(color: .orange.opacity(slideUp ? 0.7 : 0), radius: 3)
                Circle().fill(Color.purple).frame(width: 6.5, height: 6.5)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(colorScheme == .light ? Color.white.opacity(0.92) : Color.white.opacity(0.18))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Color.accentColor.opacity(slideUp ? 0.85 : 0.35), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.14), radius: 2.5, y: 1)
            .offset(x: 2, y: showPill ? -7 : 0)
            .scaleEffect(showPill ? 1.0 : 0.55)
            .opacity(showPill ? (isEnabled ? 1.0 : 0.55) : 0)

            // 迷你指针圆点
            Circle()
                .fill(Color.primary.opacity(0.75))
                .frame(width: 4.5, height: 4.5)
                .overlay(Circle().stroke(Color.white, lineWidth: 0.7))
                .offset(x: 2, y: slideUp ? -7 : 8)
                .opacity(isEnabled ? 1 : 0.45)
        }
        .frame(width: 62, height: 40)
        .clipped()
        .opacity(isEnabled ? 1.0 : 0.62)
    }
}

struct SelectionDemoStage: View {
    let phase: Int // 0 定格黄金帧, 1 选区扫过, 2 浮条弹出
    let isEnabled: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let highlightFraction: CGFloat = (phase == 0 || phase >= 1) ? 1.0 : 0.0
        let showPill = phase == 0 || phase >= 2

        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(colorScheme == .light ? Color.black.opacity(0.04) : Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
                )

            // 划词高亮底条 + 模拟文本行
            VStack(alignment: .leading, spacing: 3.5) {
                Spacer()
                ZStack(alignment: .leading) {
                    // 选区高亮色块
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(Color.orange.opacity(isEnabled ? 0.34 : 0.16))
                        .frame(width: 34 * highlightFraction, height: 8)
                        .offset(x: 8)

                    HStack(spacing: 3) {
                        Capsule()
                            .fill(Color.primary.opacity(0.16))
                            .frame(width: 7, height: 3)
                        Capsule()
                            .fill(Color.primary.opacity(0.65))
                            .frame(width: 30, height: 3)
                        Capsule()
                            .fill(Color.primary.opacity(0.14))
                            .frame(width: 6, height: 3)
                    }
                }
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 32, height: 2.5)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 5)

            // 上方弹出迷你浮条（关闭态保留淡轮廓，便于一眼认出功能语义）
            HStack(spacing: 3) {
                Circle().fill(isEnabled ? Color.blue : Color.secondary.opacity(0.65)).frame(width: 6.5, height: 6.5)
                Circle().fill(isEnabled ? Color.green : Color.secondary.opacity(0.65)).frame(width: 6.5, height: 6.5)
                Circle().fill(isEnabled ? Color.purple : Color.secondary.opacity(0.65)).frame(width: 6.5, height: 6.5)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(colorScheme == .light ? Color.white.opacity(0.92) : Color.white.opacity(0.18))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(isEnabled ? Color.orange.opacity(0.5) : Color.primary.opacity(0.16), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.14), radius: 2.5, y: 1)
            .offset(x: 2, y: showPill ? -7 : 0)
            .scaleEffect(showPill ? 1.0 : 0.58)
            .opacity(showPill ? (isEnabled ? 1.0 : 0.55) : 0)
        }
        .frame(width: 62, height: 40)
        .clipped()
        .opacity(isEnabled ? 1.0 : 0.62)
    }
}

struct ClipboardDropDemoStage: View {
    let phase: Int // 0 定格黄金帧, 1 复制微光, 2 顶部滑落
    let mode: ClipboardDropBarTriggerMode
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isEnabled = mode != .disabled
        let dropped = phase == 0 || phase >= 2
        let copyFlash = phase == 1

        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(colorScheme == .light ? Color.black.opacity(0.04) : Color.white.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
                )

            // 模拟顶部 macOS 菜单栏
            VStack(spacing: 0) {
                HStack(spacing: 3) {
                    Spacer()
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 6, weight: .bold))
                        .foregroundColor(copyFlash ? .purple : .primary.opacity(0.65))
                    Spacer()
                }
                .frame(height: 10)
                .background(Color.primary.opacity(0.09))
                Spacer()
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            // 顶部滑落小胶囊
            VStack(spacing: 2) {
                HStack(spacing: 3) {
                    Circle().fill(Color.blue).frame(width: 6.5, height: 6.5)
                    Circle().fill(Color.orange).frame(width: 6.5, height: 6.5)
                    Circle().fill(Color.purple).frame(width: 6.5, height: 6.5)
                }
                Capsule()
                    .fill(LinearGradient(colors: [.purple, .blue], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 24, height: 1.5)
            }
            .padding(.horizontal, 5)
            .padding(.top, 3.5)
            .padding(.bottom, 2.5)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(colorScheme == .light ? Color.white.opacity(0.92) : Color.white.opacity(0.18))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(Color.purple.opacity(0.48), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.14), radius: 2.5, y: 1)
            .offset(y: dropped ? 13 : 5)
            .scaleEffect(dropped ? 1.0 : 0.72, anchor: .top)
            .opacity(dropped && isEnabled ? 1 : 0)

            // 复制微闪角标
            if copyFlash && isEnabled {
                Text(mode == .doubleHotkey ? "×2" : "⌘C")
                    .font(.system(size: 7.5, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.purple.opacity(0.9))
                    .clipShape(Capsule())
                    .offset(y: 23)
            }
        }
        .frame(width: 62, height: 40)
        .clipped()
        .opacity(isEnabled ? 1.0 : 0.55)
    }
}

// MARK: - 3. 链接追踪参数实景净洗对比动效条

struct TrackingCleanLiveStage: View {
    let isEnabled: Bool
    let sweepPhase: Int // 0 静止, 1 扫光进行中, 2 已清洗强调
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isSweeping = sweepPhase == 1
        let strippedVisual = isEnabled && !isSweeping

        HStack(spacing: 6) {
            Image(systemName: isEnabled ? "sparkles" : "link")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(isEnabled ? .green : .secondary)

            HStack(spacing: 0) {
                Text("bilibili.com/video/BV1xx")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.primary.opacity(0.9))
                    .lineLimit(1)

                Text("?spm_id_from=333&vd_source=a8f")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(strippedVisual ? .secondary.opacity(0.42) : .red.opacity(0.82))
                    .strikethrough(strippedVisual, color: .red.opacity(0.75))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .opacity(strippedVisual ? 0.65 : 1.0)
            }
            .animation(.easeInOut(duration: 0.35), value: strippedVisual)

            Spacer(minLength: 4)

            Text(isEnabled ? "已净化" : "未净化")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(isEnabled ? .green : .secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    Capsule()
                        .fill(isEnabled ? Color.green.opacity(0.15) : Color.primary.opacity(0.07))
                )
                .scaleEffect(sweepPhase == 2 ? 1.08 : 1.0)
                .animation(.spring(response: 0.3, dampingFraction: 0.65), value: sweepPhase)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(colorScheme == .light ? Color.black.opacity(0.035) : Color.white.opacity(0.05))

                // 净洗柔光横扫
                GeometryReader { geo in
                    LinearGradient(
                        colors: [.clear, Color.green.opacity(0.28), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 72)
                    .offset(x: isSweeping ? geo.size.width + 20 : -90)
                    .animation(.easeInOut(duration: 0.55), value: isSweeping)
                }
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isEnabled ? Color.green.opacity(sweepPhase == 2 ? 0.45 : 0.18) : Color.primary.opacity(0.08),
                    lineWidth: 1
                )
        )
    }
}
