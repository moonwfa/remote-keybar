# RemoteKeyBar（远控快捷键）

> A lightweight, native macOS always-on-top **non-activating** floating shortcut bar built for Chrome Remote Desktop — click `⌘/⌃/⌥/⇧` combos, editing keys, AI chat shortcuts, and smooth scrolling directly on the Mac screen from a Windows PC, another Mac, or an iPhone.

用 Chrome 远程桌面从 Windows PC、另一台 Mac 或 iPhone 控制 macOS 时，组合键（尤其是 `⌘` 键）很难按、滚动翻页也不跟手。**RemoteKeyBar** 直接在 Mac 屏幕上显示一排置顶且**不抢焦点**的快捷键按钮——点一下就能把按键发给当前正在操作的微信、浏览器、Antigravity 或任意软件，不挑远程控制软件，零联网、纯原生 SwiftUI。

<p align="center">
  <img src="assets/preview-dark.png" width="300" alt="大面板深色标准模式（电脑推荐）" />
  &nbsp;&nbsp;
  <img src="assets/preview-light.png" width="340" alt="大面板浅色大按钮模式" />
  &nbsp;&nbsp;
  <img src="assets/preview-single-rail-dark.png" width="76" alt="单竖条模式（小屏紧凑）" />
  &nbsp;&nbsp;
  <img src="assets/preview-dual-left-dark.png" width="76" alt="双竖条左栏（基础常驻）" />
  <img src="assets/preview-dual-right-dark.png" width="76" alt="双竖条右栏（场景功能）" />
</p>

## 功能亮点

- **置顶不抢焦点（`NonActivatingPanel`）**：点按钮时不会抢走当前前台应用的输入光标，粘贴、回车、切窗口直接命中目标软件。
- **粘滞修饰键（`⌘ Cmd` / `⌃ Ctrl` / `⌥ Alt` / `⇧ Shift`）**：
  - 单击一次：单次激活，随后点任意按键或用远程键盘按一键后自动松开（15 秒安全超时自动释放）。
  - 0.6 秒内连点两下：锁定为持续按住状态，再点或点「清除」松开；系统休眠、退出时自动释放防卡键。
- **常驻高频区 + 长按连发**：
  - 编辑区（2×4）：`全选 ⌘A`、`复制 ⌘C`、`粘贴 ⌘V`、`撤销 ⌘Z`、`剪切 ⌘X`、`重做 ⇧⌘Z`、`删除 ⌫`（长按连删）、`回车 ↵`。
  - 翻页区（1×4）：智能 `上翻页` / `下翻页`（自动向当前前台窗口发送滚轮事件，避开面板本身，支持长按连翻）、`到顶 ⌘↑`、`到底 ⌘↓`。
- **3 个分类标签**：
  - **AI与对话**：`新建对话 ⌘N`、`发送 ⌘↵`、`换行 ⇧↵`、`停止 Esc`、**`截屏贴图`**（自动隐藏面板 → 调用系统 `⌃⇧⌘3` 截全屏到剪贴板，免录屏权限 → 恢复面板并自动粘贴进当前对话窗口，GUI 软件如反重力 / Claude / Codex / 微信自动用 `⌘V`，终端 CLI 自动用 `⌃V`）、`终端中断 ⌃C`、`快捷命令 ⌘K`、`页内搜索 ⌘F`、`找文件 ⌘P`、`侧边栏 ⌘B`、`切标签 ⌃Tab`、`纯文本贴 ⌥⇧⌘V`。
  - **窗口与微信**：`切应用 ⌘Tab`、`同软切窗 ⌘\``、`关标签 ⌘W`、`新标签 ⌘T`、`保存 ⌘S`、`刷新 ⌘R`、`截图复制 ⌃⇧⌘4`、`中/英`（直接切换输入法）、`微信`、`反重力`、`下载目录`、`聚焦 ⌘Space`。
  - **导航与单键**：`← ↑ ↓ →`（长按连发）、`PgUp`、`PgDn`、`Home`、`End`、`Tab ⇥`、`向后删 ⌦`、`空格预览 Space`、`全屏 ⌃⌘F`。
- **三种面板形态 + 独立位置记忆（电脑 / 小屏 / 手机按需切换）**：
  - **大面板（电脑推荐）**：4 列紧凑面板，一屏直达全部常用键，宽 `336pt` / 大按钮 `396pt`。
  - **单竖条（小屏紧凑）**：单列极窄贴边工具条（宽 `76pt` / 大按钮 `98pt`），2×2 修饰键 + `常用 / AI / 窗口 / 导航` 四组各 12 键，默认贴右侧边缘垂直居中，菜单栏可一键靠左/靠右贴边。
  - **双竖条（左右分栏 · 手机推荐）**：左右两条独立非激活置顶栏分居屏幕两侧，中间区域完全无遮挡。左栏常驻 `⌘/⌃/⌥/⇧` + 核心编辑 8 键 + 快捷翻页 4 键；右栏提供 `AI / 窗口 / 导航` 三分组 12 键；点「收起」两条一起收成 1 个小胶囊。
  - 三种形态与双竖条左右栏各自独立记忆屏幕坐标，切换形态互不串台；屏幕较矮时按键列表自动启用滚动兜底，智能翻页自动同时避开所有可见面板。
- **全形态可拖动 + 自动边缘吸附**：大面板顶栏左侧、单/双竖条顶部胶囊抓手以及收起后的小胶囊都支持平滑拖动且不抢焦点；靠近屏幕四边或四角时自动吸附对齐并留出安全边距，左右锚点自动记忆（切换大按钮、收起展开不跑偏）。顶部菜单栏可随时开关「自动边缘吸附」。
- **三端友好**：支持一键切换 **标准 / 大按钮（iPhone 触屏友好）**，也可一键**收起为小胶囊**并拖动到屏幕任意位置。
- **自适应浅/深色 + 菜单栏控制 + 开机自启**：通过 LaunchAgent 随登录启动，顶部菜单栏键盘图标支持显隐、重置位置、释放修饰键与退出。

## 环境要求

- macOS 14.0 或更高版本
- Xcode Command Line Tools（`xcode-select --install`）

## 快速安装

```bash
git clone https://github.com/moonwfa/remote-keybar.git
cd remote-keybar
chmod +x install.sh uninstall.sh
./install.sh
```

脚本会自动编译 `Sources/*.swift`、生成 `~/Applications/RemoteKeyBar.app`、配置 LaunchAgent 开机自启并立即启动。

> **提示（保持权限不失效）**：默认使用 ad-hoc 签名（`-`）。如果你本机有 Apple Development 签名证书，建议传入环境变量签名，这样后续重新编译安装时不必重新勾选「辅助功能」权限：
>
> ```bash
> CODESIGN_IDENTITY="Apple Development: Your Name (TEAMID)" ./install.sh
> ```
>
> 如需自定义 Bundle ID，也可传入 `BUNDLE_ID="com.example.remotekeybar"`。

## 首次使用：开启「辅助功能」权限

模拟发送按键需要 macOS 的「辅助功能」权限：

1. 如果面板顶部显示橙色圆点与「需要开启『辅助功能』权限」提示条，点击蓝色的 **「去开启」** 按钮。
2. 在打开的 **系统设置 → 隐私与安全性 → 辅助功能** 中，打开 **「远控快捷键」** 的开关。
3. 回到桌面，面板顶栏圆点会自动变为绿色并隐藏提示条。

## 自定义按键

所有按键与分类都集中在 [`Sources/ShortcutConfig.swift`](Sources/ShortcutConfig.swift) 中，修改后重新运行 `./install.sh` 即可生效。界面配色、尺寸档位与圆角定义在 [`Sources/DesignTokens.swift`](Sources/DesignTokens.swift)。

## 卸载

```bash
./uninstall.sh
```

会停止进程、移除 LaunchAgent 自启项并删除 `~/Applications/RemoteKeyBar.app`。

## License

[MIT](LICENSE)
