<div align="center">

<img src="Assets/icon.png" width="96" height="96" alt="LinkFlow" />

# LinkFlow

**让每个链接，自然流向最合适的地方。**

纯原生 Swift 打造的 macOS 浏览器智能分流器 · 免费开源 · 仅 ~2.6 MB

<p>
  <a href="https://github.com/rollingshmily/LinkFlow/releases/latest">
    <img src="https://img.shields.io/github/v/release/rollingshmily/LinkFlow?style=flat-square&color=007AFF&label=%E4%B8%8B%E8%BD%BD%E6%9C%80%E6%96%B0%E7%89%88" alt="Download Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-13%2B-1D1D1F?style=flat-square&logo=apple&logoColor=white" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Native-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift Native" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-7A5AF8?style=flat-square" alt="MIT License" />
  </a>
</p>

<br/>

<img src="Assets/hero-showcase.png" width="860" alt="LinkFlow 分流规则" />

</div>

<br/>

---

<div align="center">

### 左选应用，右选浏览器。即选即生效。

无需给规则起名，也不必写一行配置代码。拖拽即可调整优先级，点开右侧可进一步按域名、通配符或正则精细分流。

**进程链溯源** — 向上穿透 Electron 与终端进程树，连命令行工具打开的链接也能精准识别。<br/>
**直拉原生客户端** — 内置常用预设，自动识别本机已装的 Telegram、Notion、Figma、飞书等客户端直开。<br/>
**控制中心菜单栏** — 静驻顶部不占 Dock，剪贴板与最近跳转直接**原地向左弹簧展开**，一键换浏览器重开。

</div>

<br/>

---

<div align="center">

### 一枚贴身毛玻璃浮窗，随叫随到

<img src="Assets/preview-hud.png" width="540" alt="LinkFlow 极简悬浮选择器" />

</div>

<br/>

- **长按吸附纯文本** — 备忘录或聊天里未高亮的网址，鼠标原地按住左键 `0.45s` 自动吸出，**手指不松开顺势滑到图标松手即开**；拖选文字时主动退让，互不打扰。
- **划词 & 剪贴板多链** — 可选划词选中即弹（纯只读无障碍，绝不覆盖剪贴板），或复制时从菜单栏下方滑落多链接浮条（支持始终弹出或双击自定义快捷键）。
- **聪明拆链，不伤跳转** — 自动补全无 `https://` 裸域名，精准劈开无空格粘连的两条链接，同时完整保留 `?target=https://...` 等合法嵌套跳转。
- **全键盘 & 多账号** — 按住 `Option (⌥)` 点任意链接随时呼出，`1–9` 秒开、`I` 无痕、`C` 复制；右键浏览器图标直选 Chrome / Firefox 多账号 Profile。

<br/>

---

<div align="center">

### 一眼看懂每个开关，无需读说明书

<img src="Assets/preview-settings.png" width="840" alt="LinkFlow 单页动效设置页" />

</div>

<br/>

- **顶部一排就绪** — 默认浏览器接管、辅助功能、开机自启与版本更新收进清爽单排，状态一目了然。
- **原生微动效预览** — 点击模式卡与左侧微缩画框在悬停或拨动开关时现场演示真实效果，移开即静止、零后台功耗。
- **追踪参数自动净洗** — 剥离 `utm_*`、`fbclid`、`spm_id_from`、`vd_source` 等追踪尾巴，自动避开 OAuth 登录回调并保留视频进度等关键参数。

<br/>

---

<div align="center">

### 先在沙盒里看清结果，再放心交托

<img src="Assets/preview-sandbox.png" width="840" alt="LinkFlow 规则测试沙盒" />

</div>

<br/>

<div align="center">

无需改系统设置，输入任意来源应用、进程名与链接，即时验证规则命中、净化效果与最终去向；<br/>
跳转记录支持三档自适应小窗，遇到陌生来源点一下即可生成新规则。

</div>

<br/>

---

## 快速安装

1. 前往 [**Releases**](https://github.com/rollingshmily/LinkFlow/releases/latest) 下载 `LinkFlow-x.y.z-macOS-arm64.zip`，解压拖入 `/Applications`；
2. 首次打开前在终端执行一行解除隔离标记：
   ```bash
   xattr -cr /Applications/LinkFlow.app
   ```
3. 启动后点击顶部 **`默认浏览器`** 胶囊一键接管；使用长按吸附或划词时按提示开启 **`辅助功能`** 即可。

> 内置 GitHub Releases 一键自动更新，并采用固定代码签名证书打包——后续更新无需重复授权辅助功能。

<br/>

<details>
<summary><strong>进阶：从源码编译 & <code>linkflow://</code> 快捷联动</strong></summary>

#### 从源码一键编译（仅需 macOS CommandLineTools，无需 Xcode）
```bash
git clone https://github.com/rollingshmily/LinkFlow.git
cd LinkFlow
./scripts/build_app.sh --install
```

#### `linkflow://` 快捷协议（配合 Raycast / 快捷指令 / 浏览器书签）
```text
linkflow://open?url=https%3A%2F%2Fexample.com                  # 走分流规则
linkflow://open?browser=Safari&url=https%3A%2F%2Fexample.com   # 指定浏览器打开
linkflow://open?hud=1&url=https%3A%2F%2Fexample.com            # 强制呼出悬浮小窗
linkflow://rules | linkflow://history | linkflow://settings    # 直达对应页面
```

配置文件位于 `~/Library/Application Support/LinkFlow/config.json`。

</details>

<br/>

<div align="center">

基于 [MIT License](LICENSE) 开源 · 用得顺手欢迎点个 **Star ⭐**

</div>
