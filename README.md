<div align="center">

<img src="Assets/icon.png" width="104" height="104" alt="LinkFlow App Icon" />

# LinkFlow

**简洁不简单 · 纯原生 macOS 浏览器智能分流器**

*告别千篇一律的全局默认浏览器——不同应用、不同域名、甚至未高亮的纯文本网址，都流向最顺手的浏览器。*

<p>
  <a href="https://github.com/rollingshmily/LinkFlow/releases/latest">
    <img src="https://img.shields.io/github/v/release/rollingshmily/LinkFlow?style=flat-square&color=007AFF&label=Release" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20Apple%20Silicon-1D1D1F?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Native%20AppKit%20%2B%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift Native" />
  <img src="https://img.shields.io/badge/Package-~2.6%20MB-34C759?style=flat-square" alt="Tiny Size" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-7A5AF8?style=flat-square" alt="MIT License" />
  </a>
</p>

<p>
  <a href="#-核心亮点">核心亮点</a> ·
  <a href="#-界面一览">界面一览</a> ·
  <a href="#-纯文本与剪贴板魔法">纯文本魔法</a> ·
  <a href="#-同类工具对比">同类对比</a> ·
  <a href="#-快速安装">快速安装</a> ·
  <a href="#-进阶与架构">进阶架构</a>
</p>

<br/>

<img src="Assets/hero-showcase.png" width="880" alt="LinkFlow 分流规则主界面与极简悬浮选择器" />

</div>

---

## ✨ 核心亮点

集 **Velja** 的直观易用、**Finicky** 的精准规则、**Choosy** 的多账号配置与 **Browserosaurus** 的极速浮窗于一身——**100% 免费开源、纯原生 Swift 编写、零 Electron 负担**。

| | | |
| :--- | :--- | :--- |
| **🎯 左选应用，右选浏览器**<br/>直觉式双下拉卡片，即选即生效，无需给规则起名；支持拖拽调优先级，也支持域名、关键词、通配符与正则组合。 | **🕵️ 三重进程树精准溯源**<br/>基于 Apple Event `senderPID` + `libproc` 向上穿透进程树，精准还原 Electron 外层主 App，连终端里的 CLI 工具（如 Codex）也能识别。 | **🧲 长按吸附纯文本网址**<br/>遇到备忘录、聊天里的未高亮链接？原地按住左键不动 `0.45s`，自动吸附附近链接并弹出浮条，**滑到图标松手秒开**。 |
| **🎛️ 控制中心风格菜单栏**<br/>通透毛玻璃小面板，一键切换「自动 / 询问 / 暂停」，默认浏览器纯图标一击切换，剪贴板与最近跳转均支持**原地向左弹簧展开**。 | **🧼 追踪参数净洗 + 登录保护**<br/>自动剥离 `utm_*`、`fbclid`、`spm_id_from`、`vd_source` 等追踪尾巴；内置 OAuth 回调免伤与 YouTube / B 站 / 小红书参数保护。 | **⚡ 轻量极速 + 自动热更新**<br/>压缩包仅 ~2.6 MB，关闭窗口静驻菜单栏不占 Dock；内置 GitHub Releases 自动更新，固定代码签名证书升级**不掉辅助功能权限**。 |

---

## 🖼️ 界面一览

### 1. Apple 风格单页设置 & 原生交互微动效

把系统接管、辅助功能、开机自启与版本更新收进顶部清爽一排；用可视化模式卡与左侧微缩动画画框替代繁琐说明书——鼠标悬停或拨动开关即可直观预览效果，移开即静止、零待机功耗。

<div align="center">
  <img src="Assets/preview-settings.png" width="840" alt="LinkFlow 通用与净化设置页" />
</div>

<br/>

### 2. 规则测试沙盒 & 实时追踪净化验证

无需改系统设置，输入任意来源应用、CLI 进程链与测试网址，即可实时验证命中的分流规则、目标浏览器、剥离追踪参数数量，并一键预览悬浮选择器或直接真机跳转测试。

<div align="center">
  <img src="Assets/preview-sandbox.png" width="840" alt="LinkFlow 规则测试沙盒" />
</div>

---

## 🧲 纯文本与剪贴板魔法

日常在备忘录、微信、小红书分享文案中经常碰到**未高亮的纯文本网址**，甚至**两条链接无空格粘连在一起**。LinkFlow 提供三套互补且互不打架的打开姿势：

| 使用场景 | 操作手势 | 实际效果 |
| :--- | :--- | :--- |
| **不想精准拖选未高亮网址** | 鼠标停在链接旁，**原地长按左键 `0.45s`** | 轻触觉反馈并在光标正上方弹出迷你毛玻璃浮条；**手指不松开顺势滑到浏览器图标松手即开**（拖选移动自动退让，绝不与 OpenClip / PopClip 打架） |
| **未安装划词工具的用户** | 设置页开启 **「划词选中网址弹出」** | 拖选或双击/三击选中含网址的纯文本松手即弹；纯只读无障碍读取，**绝不覆盖系统剪贴板**，自动跳过普通文本、密码框与浏览器地址栏 |
| **整段复制多条分享链接** | 复制文本（支持 **始终弹出 / 双击自定义快捷键**） | 顶部菜单栏下方弹簧滑落多链接浏览器浮条，支持 `1/2` 极简切换、无痕切换与净化复制；自动识别无 `https://` 裸域名与内网端口，**精准劈开无空格粘连双链同时完整保留 `?target=https://...` 等合法跳转嵌套** |

> 💡 **更多效率细节**：
> - **按住 `Option (⌥)` 点击任意链接**（或拖入菜单栏图标）：随时呼出与长按同款的极简纯图标悬浮选择器，完整保留 `1–9` 秒开、`← →`、`I` 无痕、`C` 复制与 `Esc` 快捷键；
> - **多账号 Profile & 原生客户端直开**：自动解析 Chrome / Edge / Brave / Vivaldi / Arc / Firefox / Zen 多 Profile（浮条图标右键直选账号）；内置常用预设一键将 `t.me`、`notion.so`、`figma.com`、飞书、腾讯会议等直拉桌面客户端。

---

## ⚖️ 同类工具对比

| 特性 | **LinkFlow** | Velja | Finicky | Browserosaurus |
| :--- | :---: | :---: | :---: | :---: |
| 开源且完全免费 | ✅ MIT | ❌ 闭源（部分付费） | ✅ MIT | ✅ MIT |
| 图形化直觉配置（零写代码） | ✅ 双下拉即选即效 | ✅ | ❌ 需写 JS 配置文件 | 仅弹窗选择 |
| 纯原生 Swift（零 Electron） | ✅ (~2.6 MB) | ✅ | ✅ | ❌ Electron |
| Chrome / Firefox 多账号 Profile | ✅ 自动扫描 | ⚠️ 受限于沙盒 | ✅ 手动配置 | ❌ |
| 终端 CLI 进程链溯源（如 Codex） | ✅ `libproc` 穿透 | ❌ | ❌ | ❌ |
| 长按左键吸附未高亮纯文本链接 | ✅ 含滑手即开 & 划词可选 | ❌ | ❌ | ❌ |
| 粘连双链拆分 & 剪贴板多链接浮条 | ✅ 含自定义双击快捷键 | ❌ | ❌ | ❌ |
| 追踪参数净化 + OAuth 自动免伤 | ✅ 实景预览可定制 | ✅ 基础 | ✅ 需写脚本 | ❌ |
| 内置检查更新 & 一键热替换 | ✅ 固定签名保权限 | App Store | 手动 / Brew | ✅ |

---

## 🚀 快速安装

### 方式一：直接下载预编译版（推荐）

1. 前往 [**Releases 页面**](https://github.com/rollingshmily/LinkFlow/releases/latest) 下载最新的 `LinkFlow-x.y.z-macOS-arm64.zip`；
2. 解压后将 `LinkFlow.app` 拖入 `/Applications`（应用程序）文件夹；
3. 由于本免费开源项目未使用付费 Apple 公证，**首次打开**前在终端执行一行命令解除隔离标记即可直接运行：
   ```bash
   xattr -cr /Applications/LinkFlow.app
   ```
4. 打开 LinkFlow，点击顶部 **`默认浏览器`** 胶囊一键接管；如需使用「长按吸附 / 划词弹出」，点击顶部 **`辅助功能`** 胶囊授权即可。

> **关于权限持久性**：自 `v1.3.1` 起，正式安装包采用固定代码签名证书签发（不再绑定每次编译变化的 `cdhash`），授权一次辅助功能后，后续通过应用内「检查更新」升级新版无需重复授权。

### 方式二：从源码一键编译安装

仅需 macOS 自带的 Swift CommandLineTools（**无需安装完整 Xcode**）：

```bash
git clone https://github.com/rollingshmily/LinkFlow.git
cd LinkFlow
./scripts/build_app.sh --install
```

脚本会自动跑完 **60 项核心引擎单元测试** → Release 编译 → CoreGraphics 生成全尺寸 `.icns` 图标 → 签名打包 → 安装至 `/Applications/LinkFlow.app` 并刷新 LaunchServices 注册表。

---

## 🧩 进阶与架构

<details>
<summary><strong>🔗 <code>linkflow://</code> 快捷协议与浏览器书签联动</strong></summary>

可与 Raycast、macOS 快捷指令或浏览器书签栏无缝配合：

```text
linkflow://open?url=https%3A%2F%2Fexample.com                       # 走 LinkFlow 分流规则
linkflow://open?browser=Safari&url=https%3A%2F%2Fexample.com        # 强制用 Safari 打开
linkflow://open?hud=1&url=https%3A%2F%2Fexample.com                 # 强制呼出极简悬浮选择器
linkflow://open?source=Codex&url=https%3A%2F%2Fexample.com          # 模拟指定来源应用分流
linkflow://rules | linkflow://history | linkflow://settings         # 直达主窗口对应页面
```

**浏览器书签栏一键「发送到 Safari」脚本**（在设置页可一键复制）：
```javascript
javascript:location.href='linkflow://open?browser=Safari&url='+encodeURIComponent(location.href);
```

</details>

<details>
<summary><strong>📁 项目结构与本地数据路径</strong></summary>

```text
LinkFlow/
├── Package.swift
├── Resources/
│   └── Info.plist                      # 注册 http/https/html/linkflow 协议与菜单栏属性
├── scripts/
│   ├── generate_icon.swift             # 纯 CoreGraphics 生成全分辨率 AppIcon.icns
│   └── build_app.sh                    # 自测、编译、固定证书签名、打包与安装一键脚本
└── Sources/
    ├── LinkFlowCore/                   # 核心分流与系统引擎层（零 UI 依赖）
    │   ├── Models.swift                # 规则、多账号、长按吸附与向后兼容配置模型
    │   ├── RuleEngine.swift            # 优先级匹配、多模式路由与防循环保护
    │   ├── URLCleaner.swift            # 追踪参数净化、OAuth 免伤与功能参数保护
    │   ├── ClipboardURLParser.swift    # 多链接拆解、裸域名补全与粘连双链智能切分
    │   ├── SourceAppResolver.swift     # AppleEvent PID + libproc 进程树穿透溯源
    │   ├── BrowserScanner.swift        # 本机浏览器与 Chromium/Firefox 多 Profile 扫描
    │   ├── BrowserLauncher.swift       # 原生/指定 Profile/无痕窗口拉起器
    │   ├── LinkFlowDeepLink.swift      # linkflow:// 快捷协议解析器
    │   ├── DefaultBrowserHelper.swift  # 系统默认浏览器接管与 LaunchAgent 开机自启
    │   ├── UpdateService.swift         # GitHub Releases 版本校验与热替换升级
    │   └── ConfigStore.swift           # 本地 JSON 原子读写与导入导出
    ├── LinkFlowApp/                    # 纯原生 SwiftUI + AppKit 界面与动效交互层
    │   ├── MainWindowView.swift        # 全窗口无缝通透毛玻璃主界面
    │   ├── RulesView.swift             # 双下拉分流规则卡片与分组常用预设
    │   ├── HistoryLogView.swift        # 三档响应式跳转记录与一键建规则
    │   ├── StatusBarPopoverView.swift  # 控制中心风格菜单栏面板（原地向左弹簧展开）
    │   ├── LongPressLinkMagnet.swift   # 纯只读长按吸附与可选划词弹出引擎
    │   ├── ClipboardDropBar.swift      # 顶部多链接灵动浮条与自定义双击快捷键监听
    │   ├── HUDPickerPanel.swift        # 极简统一毛玻璃悬浮浏览器选择器
    │   ├── SettingsView.swift          # Apple 风格单页极简设置页
    │   └── SettingsAnimations.swift    # 零待机功耗原生 SwiftUI 矢量微动效舞台
    └── LinkFlowSelfTest/               # 60 项无 Xcode 依赖的核心引擎单元测试套件
```

- 配置文件：`~/Library/Application Support/LinkFlow/config.json`
- 跳转记录：`~/Library/Application Support/LinkFlow/history.json`

</details>

---

## 📄 开源协议

本项目基于 [MIT License](LICENSE) 开源。如果 LinkFlow 让你的 Mac 浏览体验更顺手，欢迎点个 **Star ⭐** 或提交 Issue / PR！
