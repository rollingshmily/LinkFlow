<p align="center">
  <img src="Assets/icon.png" width="120" height="120" alt="LinkFlow Icon" />
</p>

<h1 align="center">LinkFlow</h1>

<p align="center">
  <strong>轻量、开源、纯原生的 macOS 浏览器智能分流器</strong><br/>
  集 Velja 的图形极简、Finicky 的精准规则、Choosy 的多账号配置与 Browserosaurus 的快捷选择器于一身。
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-007AFF?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Native%20AppKit%20%2B%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift Native" />
  <img src="https://img.shields.io/badge/Size-~3.9MB-34C759?style=flat-square" alt="App Size" />
  <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
</p>

---

## 为什么做 LinkFlow？

macOS 系统只允许设置一个全局默认浏览器，但日常使用中我们往往希望：
- 从 **Codex / ChatGPT / Antigravity / 终端** 打开的链接走 **Safari** 或 **Google Chrome**；
- 从 **微信 / Telegram / Slack** 点开的链接分流到另一个浏览器或指定工作账号 Profile；
- 平时完全静默自动分流，偶尔按住 `Option (⌥)` 点链接时弹出选择器临时挑选浏览器；
- 想要 **Velja 一样好看直观的纯原生图形界面**，同时 **完全免费、开源可控、体积小巧（仅 ~3.9 MB，零 Electron）**。

## 核心特性

* **直觉式双下拉规则管理**
  * 每条规则只需「左边选来源应用 → 右边选目标浏览器」，即选即生效，无需填写繁琐的规则名称；支持拖拽排序调整优先级。
  * 进阶用户可点开右侧高级条件，按**多选应用、域名、关键词、通配符或正则表达式**组合匹配。
* **三重来源应用溯源引擎**
  * 优先解析 macOS Apple Event `senderPID`，通过 `libproc` **向上穿透进程树**（自动还原 Electron Helper 外层主 App，同时保留命令行进程链，精准识别终端里的 CLI 工具），配合前台应用与最近活跃应用兜底。
* **实时跳转记录 + 一键建规则**
  * 完整记录每次外部链接的来源应用、Bundle ID、进程溯源链与分流结果，支持点击「建规则」秒速生成规则。
  * 三档自适应响应式布局，拉成小窗挂在屏幕角落同样优雅清晰。
* **多账号 Profile、无痕模式与原生 App 直开**
  * 自动扫描本机已安装的浏览器，并解析 **Chrome / Edge / Brave / Vivaldi / Arc / Firefox / Zen** 的多 Profile 与无痕窗口。
  * 内置常用预设，一键把 Notion、Telegram、Teams、Figma、Zoom 等链接直接拉起原生桌面端。
* **控制中心风格菜单栏面板 & 询问模式灵动浮条**
  * 点击菜单栏图标呼出 **macOS 控制中心风格通透毛玻璃小面板**：三段式模式大开关（自动 / 询问 / 暂停）、默认浏览器纯图标一击切换排、智能剪贴板链接卡片（支持同行多链接 `1/2` 切换与原地向左弹簧展开全部浏览器）、精简最近 3 条跳转（点击可换浏览器重开或一键改规则）；
  * **多链接灵动剪贴板浮条 & 裸域名自动补全**：自动拆解整段分享文案中的所有网址并智能补全无 `https://` 的裸域名及本地端口（严格排除文件名/代码/邮箱误判）；支持在设置页自由切换「始终弹出（全局接管/询问模式复制即弹）」「连按两下自定义快捷键弹出（默认 `⌘C`，可录制任意组合键）」或「关闭」；
  * **快捷手势 & HUD**：按住 `Option (⌥)` 点链接或将链接拖放至菜单栏图标可秒唤极简纯图标 HUD 选择器；右键菜单栏图标一键暂停/恢复分流。
* **纯文本链接智能吸附（长按左键 & 可选划词触发）**
  * **原地长按左键吸附**：无需费劲拖选未高亮网址——原地按住左键约 `0.45s`，通过纯只读无障碍空间测距自动吸附光标附近（含跨行折断、相邻节点与无空格粘连双链）的链接，伴随轻触觉反馈在指针上方弹出同款极简磨砂玻璃小浮条，支持**「一按、一滑、一松」直开**与原地松手从容点选；
  * **可选划词选中即弹**：未安装 OpenClip / PopClip 等划词软件的用户，可在设置页开启「划词选中网址后自动弹出浮条」——拖选或双击/三击选中含网址的纯文本松手即弹（纯只读无障碍读取，绝不覆盖剪贴板，自动跳过普通文本、密码框与浏览器地址栏）；
  * 内置开发/设计工具排除名单且支持一键开关与时长微调。
* **链接追踪参数自动净化（OAuth 认证自动免净化保护）**
  * 自动剥离 `utm_*`、`fbclid`、`gclid` 以及国内常见的 `spm_id_from`、`vd_source`、`igshid` 等追踪尾巴；
  * 自动识别并跳过所有 OAuth / 登录回调链接（如 `/oauth`、`/authorize`、`/callback`、`redirect_uri` 等），同时内置域名保护（保留 YouTube `v`/`t`、B 站 `p`/`t`、小红书 `xsec_token` 等功能参数，防误删失效）。
* **内置自动检查更新 & 一键热替换升级**
  * 无需手动前往 GitHub 下载安装包：支持启动静默检查与菜单栏/设置页手动检查，发现新版本后直接展示更新日志与下载进度，一键下载、解压、清除隔离标记并无缝替换重启。
* **`linkflow://` 快捷协议联动**
  * 支持 `linkflow://open?browser=Safari&url=<编码网址>`、`linkflow://open?hud=1&url=<编码网址>` 与 `linkflow://settings`，可配合 Raycast、快捷指令或浏览器书签栏一键跨浏览器发送当前页面。
* **全窗口无缝通透毛玻璃 & 规则测试沙盒**
  * 菜单栏常驻、关闭主窗口不占 Dock；主窗口锁定 `active` 通透毛玻璃，切换到其他应用也不退色。
  * 内置规则测试沙盒，无需改系统设置即可模拟验证规则与追踪参数净化效果；支持 JSON 配置导入/导出与开机自启。

---

## 快速安装

### 方式一：直接下载预编译版本（推荐）

1. 前往 [Releases 页面](https://github.com/rollingshmily/LinkFlow/releases) 下载最新的 `LinkFlow-x.y.z-macOS-arm64.zip`；
2. 解压后将 `LinkFlow.app` 拖入 `/Applications`（应用程序）文件夹；
3. 由于本开源项目采用本地 Ad-hoc 签名，首次打开若系统提示“无法验证开发者”，在终端执行一行命令解除隔离标记后即可正常打开：
   ```bash
   xattr -cr /Applications/LinkFlow.app
   ```
4. 打开 LinkFlow，点击顶部提示条 **「一键设为默认」** 并在系统弹窗中确认使用 LinkFlow。

### 方式二：从源码一键编译安装

仅需 macOS 自带的 Swift CommandLineTools（**无需安装完整 Xcode**）：

```bash
git clone https://github.com/rollingshmily/LinkFlow.git
cd LinkFlow
./scripts/build_app.sh --install
```

脚本会自动执行：
1. 运行 `LinkFlowSelfTest` 全部核心引擎自测；
2. Release 模式编译原生二进制；
3. 用 CoreGraphics 自动渲染全尺寸 `AppIcon.icns`；
4. 组装并签名 `LinkFlow.app`，安装到 `/Applications/LinkFlow.app` 并刷新 LaunchServices 注册表。

---

## 项目结构

```text
LinkFlow/
├── Package.swift
├── Resources/
│   └── Info.plist                 # 注册 http/https/html 处理协议与后台菜单栏属性
├── scripts/
│   ├── generate_icon.swift        # 纯 CoreGraphics 生成全分辨率 .icns 图标
│   └── build_app.sh               # 自测、编译、打包、签名与安装一键脚本
└── Sources/
    ├── LinkFlowCore/              # 核心分流与系统交互层（零 UI 依赖）
    │   ├── Models.swift           # 规则、浏览器、日志与配置模型
    │   ├── RuleEngine.swift       # 优先级规则匹配引擎
    │   ├── URLCleaner.swift       # 追踪参数净化与功能参数保护
    │   ├── SourceAppResolver.swift# AppleEvent PID + 进程树穿透溯源引擎
    │   ├── BrowserScanner.swift   # 本机浏览器与多 Profile 自动扫描
    │   ├── BrowserLauncher.swift  # 原生/多 Profile/无痕浏览器拉起器
    │   ├── DefaultBrowserHelper.swift # 系统默认浏览器接管与开机自启
    │   └── ConfigStore.swift      # 本地 JSON 配置与历史记录存储
    ├── LinkFlowApp/               # 纯原生 SwiftUI + AppKit 界面与 HUD 选择器
    └── LinkFlowSelfTest/          # 无 Xcode 依赖的核心引擎自测套件
```

配置文件本地路径：`~/Library/Application Support/LinkFlow/config.json`

## 开源协议

本项目基于 [MIT License](LICENSE) 开源，欢迎 Star、Issue 与 PR！
