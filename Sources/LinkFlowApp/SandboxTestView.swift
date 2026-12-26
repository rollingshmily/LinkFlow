import LinkFlowCore
import SwiftUI

struct SandboxTestView: View {
    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    private var simulatedSourceApp: SourceAppInfo {
        if appState.sandboxSelectedAppKey == "__manual__" {
            let procs = appState.sandboxManualProcessNames
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return SourceAppInfo(
                bundleId: nil,
                name: appState.sandboxManualSourceName.isEmpty ? "未知应用" : appState.sandboxManualSourceName,
                appPath: nil,
                pid: nil,
                processNames: procs,
                resolutionMethod: "sandbox"
            )
        }
        if let app = appState.installedApps.first(where: { $0.id == appState.sandboxSelectedAppKey }) {
            return SourceAppInfo(
                bundleId: app.bundleId,
                name: app.name,
                appPath: app.appPath,
                pid: nil,
                processNames: [],
                resolutionMethod: "sandbox"
            )
        }
        return .unknown
    }

    private var evaluation: RouteEvaluationResult? {
        guard let url = URL(string: appState.sandboxURLInput.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https"
        else {
            return nil
        }
        return RuleEngine.evaluate(url: url, sourceApp: simulatedSourceApp, config: appState.config)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("规则测试")
                        .font(.system(size: 22, weight: .bold))
                    Text("无需切换系统设置，实时预览任意「来源应用 + 网址」会命中哪条规则、净化效果以及目标浏览器")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }

                // 输入卡片
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("测试网址")
                            .font(.subheadline.weight(.semibold))
                        GlassTextField(placeholder: "输入 http:// 或 https:// 网址", text: $appState.sandboxURLInput, isMonospaced: true)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Text("模拟来源应用")
                                .font(.subheadline.weight(.semibold))
                            Picker("", selection: $appState.sandboxSelectedAppKey) {
                                Text("自定义输入名称 / 进程名").tag("__manual__")
                                Divider()
                                ForEach(appState.installedApps) { app in
                                    Text(app.name).tag(app.id)
                                }
                            }
                            .labelsHidden()
                            .frame(maxWidth: 260)
                            Spacer()
                        }

                        if appState.sandboxSelectedAppKey == "__manual__" {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("应用名称")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary)
                                    GlassTextField(placeholder: "如 Codex / WeChat", text: $appState.sandboxManualSourceName)
                                }
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("附带进程链（可选，逗号分隔）")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary)
                                    GlassTextField(placeholder: "如 codex, zsh", text: $appState.sandboxManualProcessNames)
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(colorScheme == .light ? Color.white.opacity(0.46) : Color.primary.opacity(0.055))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(colorScheme == .light ? Color.black.opacity(0.09) : Color.primary.opacity(0.11), lineWidth: 1)
                )

                // 结果展示卡片
                if let eval = evaluation {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Label("评估结果", systemImage: "checkmark.seal.fill")
                                .font(.headline)
                                .foregroundColor(.green)
                            Spacer()
                            Button {
                                appState.onRequestShowHUD?(eval)
                            } label: {
                                Label("预览 HUD 选择器", systemImage: "rectangle.grid.3x2")
                            }
                            Button {
                                appState.routeURL(eval.originalURL, sourceApp: eval.sourceApp, modifierFlags: [])
                            } label: {
                                Label("真实打开测试", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                        }

                        Divider()

                        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                            GridRow {
                                Text("命中规则")
                                    .foregroundColor(.secondary)
                                if let rule = eval.matchedRule {
                                    Text(rule.displayTitle)
                                        .fontWeight(.semibold)
                                        .foregroundColor(.primary)
                                } else {
                                    Text("无命中规则 → 使用默认兜底策略")
                                        .foregroundColor(.secondary)
                                }
                            }

                            GridRow {
                                Text("执行动作")
                                    .foregroundColor(.secondary)
                                HStack(spacing: 8) {
                                    if eval.action == .openInBrowser {
                                        AppIconView(
                                            bundleId: eval.targetBrowser.bundleId,
                                            appPath: eval.targetBrowser.appPath,
                                            fallbackSymbol: "globe",
                                            size: 20
                                        )
                                        Text(eval.targetBrowser.summaryLabel)
                                            .fontWeight(.semibold)
                                    } else {
                                        Text(eval.action.displayTitle)
                                            .fontWeight(.semibold)
                                    }
                                }
                            }

                            GridRow {
                                Text("最终网址")
                                    .foregroundColor(.secondary)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(eval.cleanedURL.absoluteString)
                                        .font(.system(size: 12, design: .monospaced))
                                        .textSelection(.enabled)
                                    if eval.strippedParamCount > 0 {
                                        Text("已自动剥离 \(eval.strippedParamCount) 个追踪参数")
                                            .font(.caption)
                                            .foregroundColor(.green)
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                    .background(Color.green.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.green.opacity(0.25), lineWidth: 1)
                    )
                } else {
                    Text("请输入合法的 http:// 或 https:// 网址开始测试。")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding(16)
                }

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 20)
        }
    }
}
