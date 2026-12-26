<div align="center">

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/header-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Assets/header-light.png" />
    <img alt="LinkFlow — 让每个链接，自然流向对的地方" src="Assets/header-light.png" width="780" />
  </picture>
</p>

<p align="center">
  <a href="https://github.com/rollingshmily/LinkFlow/releases/latest"><picture><source media="(prefers-color-scheme: dark)" srcset="Assets/cta-download-dark.png" /><source media="(prefers-color-scheme: light)" srcset="Assets/cta-download-light.png" /><img alt="下载 macOS 版" src="Assets/cta-download-light.png" height="50" /></picture></a>&nbsp;&nbsp;<a href="https://github.com/rollingshmily/LinkFlow/releases"><picture><source media="(prefers-color-scheme: dark)" srcset="Assets/cta-meta-dark.png" /><source media="(prefers-color-scheme: light)" srcset="Assets/cta-meta-light.png" /><img alt="v1.4.0 · macOS 13+ · MIT" src="Assets/cta-meta-light.png" height="50" /></picture></a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/hero-stage-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Assets/hero-stage-light.png" />
    <img alt="LinkFlow 主界面与悬浮控制中心" src="Assets/hero-stage-light.png" width="860" />
  </picture>
</p>

<br/>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/bento-magnet-dark.webp" />
    <source media="(prefers-color-scheme: light)" srcset="Assets/bento-magnet-light.webp" />
    <img alt="纯文本长按磁吸与一滑即开" src="Assets/bento-magnet-light.webp" width="860" />
  </picture>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/bento-row2-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Assets/bento-row2-light.png" />
    <img alt="直觉分流规则与顶部多链接浮条" src="Assets/bento-row2-light.png" width="860" />
  </picture>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="Assets/bento-row3-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="Assets/bento-row3-light.png" />
    <img alt="追踪参数自动净洗与交互微动效沙盒" src="Assets/bento-row3-light.png" width="860" />
  </picture>
</p>

<br/>

### 三步就绪，静驻菜单栏

前往 [**Releases**](https://github.com/rollingshmily/LinkFlow/releases/latest) 下载解压至 `/Applications`，首次打开前执行下方命令解除隔离标记，启动后点亮 **默认浏览器** 即可。

</div>

```bash
xattr -cr /Applications/LinkFlow.app
```

<details>
<summary><strong>快捷键、源码编译与 <code>linkflow://</code> 自动化协议</strong></summary>

<br/>

**悬浮窗快捷操控**
- 按住 `Option (⌥)` 点击任意链接随时呼出选择器；`1–9` 数字键秒开、`I` 切换无痕、`C` 净洗复制；右键浏览器图标直选 Chrome / Firefox 多账号 Profile。
- 内置 GitHub Releases 一键自动更新，固定证书签名打包，后续升级无需重复授权辅助功能。

**从源码一键编译**（仅需 macOS CommandLineTools，无需安装完整 Xcode）
```bash
git clone https://github.com/rollingshmily/LinkFlow.git && cd LinkFlow
./scripts/build_app.sh --install
```

**`linkflow://` URL Scheme**（适配 Raycast / 快捷指令 / 脚本联动）
```text
linkflow://open?url=https%3A%2F%2Fexample.com                  # 按分流规则打开
linkflow://open?browser=Safari&url=https%3A%2F%2Fexample.com   # 指定浏览器打开
linkflow://open?hud=1&url=https%3A%2F%2Fexample.com            # 强制呼出悬浮选择器
linkflow://rules  |  linkflow://history  |  linkflow://settings
```

</details>

<br/>

<div align="center">
  <sub>基于 <a href="LICENSE">MIT License</a> 免费开源 · 纯原生 Swift 构建 · 觉得顺手欢迎点亮 <b>Star ⭐</b></sub>
</div>
