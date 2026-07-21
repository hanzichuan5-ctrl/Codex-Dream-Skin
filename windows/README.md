# Codex Dream Skin Windows 版

<p align="center">
  <strong>中文</strong> · <a href="./README.en.md">English</a>
</p>

Codex Dream Skin 通过本机回环 CDP 给官方 Codex Windows 桌面应用加载外部主题。它保留原生侧栏、项目选择、任务内容和输入框，不修改 WindowsApps、`app.asar` 或应用签名。

## 运行要求

- 从 Microsoft Store 安装且已注册到当前用户的官方 `OpenAI.Codex` 应用。
- Node.js 22 或更高版本，`node.exe` 可从 `PATH` 找到。
- Windows PowerShell 5.1 或更高版本。

安装脚本需要在 Codex 完全退出后运行。普通使用不需要管理员权限，也不需要接管 WindowsApps 目录。

## 安装

在 PowerShell 中进入仓库的 `windows` 目录，然后运行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-dream-skin.ps1
```

安装器会校验官方 ChatGPT Store 包和 Node.js，保存可恢复的外观配置，并初始化本地主题仓库。默认还会创建这些快捷方式：

- 桌面和开始菜单中的 `ChatGPT`：使用官方图标，一键启动或重新应用皮肤。
- 开始菜单中的 `ChatGPT Dream Skin - Tray`：打开系统托盘主题控制。
- 开始菜单中的 `ChatGPT Dream Skin - Restore`：恢复官方外观并关闭已保存的 CDP 会话。

旧版桌面 `Codex Dream Skin*` 快捷方式会在确认属于本工具后删除。安装器不会覆盖其他来源的同名 `ChatGPT.lnk`。

安装命令中的 `Bypass` 只作用于这一次由用户明确发起的安装进程。安装器会先校验运行时副本的 SHA-256，再仅对 `%LOCALAPPDATA%\CodexDreamSkin\engine` 中受管的 PowerShell 副本清除下载区标记。日常快捷方式使用 `RemoteSigned`，不会绕过系统或企业组策略。

如需使用自定义端口，可以在安装时传入 `-Port`。端口范围必须是 `1024` 到 `65535`。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-dream-skin.ps1 -Port 9444
```

## 更新

先退出 Dream Skin 托盘并关闭 Codex，再更新仓库（`git pull`，或重新下载最新源码），然后重新运行上面的安装命令。安装器会原子替换受管运行时并重建快捷方式；当前主题、已保存主题和导入图片不会被删除。

### 正在用 Codex 时如何安装

不需要关闭当前任务后再回来回复。请先新开一个普通 PowerShell 窗口，运行下面这条“接力安装”命令；然后回到 Codex，正常关闭它的窗口即可。外部 PowerShell 会最多等待 15 分钟，等 Codex 完全退出后再安装并自动重新打开 Codex。

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\install-after-codex-exits.ps1
```

重新打开 Codex 后，从侧栏回到这个任务就能继续查看效果。接力安装器不会强制关闭 Codex，只会在你自行关闭后开始安装。

## 启动与验证

推荐直接从桌面的 `ChatGPT` 快捷方式启动。它使用官方 ChatGPT 图标，但实际会先运行 Dream Skin 启动器；发现普通 ChatGPT 已经运行时会先询问是否重启。

Dream Skin 会使用 `%LOCALAPPDATA%\CodexDreamSkin\profile` 作为独立缓存目录。这是 Chromium 136 之后启用本机调试所必需的安全边界；它不会修改官方 Codex 安装目录。首次进入该独立配置时，Codex 可能要求重新确认登录。

命令行启动：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\start-dream-skin.ps1 -PromptRestart
```

启动后运行验证脚本：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\verify-dream-skin.ps1 `
  -ScreenshotPath "$env:TEMP\codex-dream-skin.png"
```

验证脚本会自动确认：

- CDP 端点只绑定本机回环地址，并且属于当前官方 Codex 包。
- 当前渲染页已经加载预期版本的皮肤。
- 原生侧栏和输入框仍然存在。
- 皮肤装饰层不会拦截鼠标事件。
- 当前为首页时，首页主题结构已经正确加载。

随后用生成的截图检查横向溢出和文字对比度，再分别在首页与普通任务页手动检查项目菜单和输入框交互。完整视觉检查项见 [`references/qa-inventory.md`](./references/qa-inventory.md)。

## 更换和保存主题

打开 `ChatGPT Dream Skin - Tray` 后可以：

- 更换 PNG、JPEG 或 WebP 背景图。
- 保存当前主题并从「本地主题」切换。
- 暂停或继续显示皮肤。
- 重新应用主题，或完整恢复 Codex。

导入图片必须是纯背景，不要使用包含窗口、侧栏、输入框、文字或按钮的效果截图。图片上限为 16 MB；宽或高不能超过 16384 像素，总像素不能超过 5000 万。

### EXE 主题管理器的布局模式

`Dream Skin 主题管理器.exe` 默认使用“纯换肤（官方布局）”：只处理背景、颜色、透明度和输入框外观，不移动 ChatGPT 官方的标题、建议卡片或输入框。这个模式更适合日常使用，也更能适应 ChatGPT 后续更新。

“高级布局（主题横幅）”会启用主题首页横幅和任务页横幅。它适合完整主题设计，但由于会依赖 ChatGPT 当前页面结构，软件升级后可能需要同步适配。

### 新建可维护的主题工程

EXE 中的“新建主题工程…”会要求选择一张目标效果图和一个或多个素材文件，并把它们原样归档到已配置的 `local-themes/<主题 ID>/sources`。目标效果图只用于描述最终设计，不会直接安装为背景。新工程处于草稿状态，不会自动关闭 ChatGPT、导入主题或生成部署包。

生成新的无界面背景后，通过主题工程工具追加候选版本：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\theme-project-manager.ps1 `
  -Action AddCandidate `
  -ThemeDirectory "<local-themes\主题 ID>" `
  -CandidateImage "<新生成的背景图>"
```

把候选图实际套入 ChatGPT 并保存首页、普通任务页两张预览后，再晋级：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\theme-project-manager.ps1 `
  -Action ApproveCandidate `
  -ThemeDirectory "<local-themes\主题 ID>" `
  -CandidateVersion v001 `
  -HomePreview "<首页截图>" `
  -TaskPreview "<任务页截图>"
```

晋级步骤会复制已确认背景和预览、记录 SHA-256，并生成或更新 `theme.json`。验收后图片或配置发生变化时，部署导出会失败，必须作为新候选重新确认。

## 私人主题库与跨电脑使用

如果想长期维护多套个人皮肤，请把每套主题放在仓库根目录的 `local-themes/<主题 ID>/`。这个目录默认不提交到 Git，适合存放自己拍摄的照片、概念稿、预览图和运行素材。安装器会自动同步主题，托盘中的「本地主题」可直接切换；修改素材后选择「刷新本地主题库」即可更新。

每套主题通常包含：

```text
local-themes/<theme-id>/
├── theme.json
├── .dreamskin-project.json  # 制作状态、版本和素材哈希
├── PROJECT.md       # 设计目标与维护说明
├── backgrounds/    # 已验收的无 UI 运行背景或人物横幅
├── candidates/     # 不覆盖的 v001、v002……候选图
├── decorations/    # 可选装饰素材
├── previews/       # 首页和任务页实际效果截图
└── sources/
    ├── reference/  # 目标效果图
    ├── materials/  # 人物、背景和装饰原图
    └── editable/   # 蒙版和分层稿
```

托盘的「导出当前主题」提供两种包：

- **部署包**：仅包含运行必需的图片和配置，适合在另一台电脑直接导入使用。
- **完整工程包**：包含原始素材、预览和说明，适合在笔记本与台式机之间迁移后继续编辑。

另一台电脑先安装 Dream Skin，然后从托盘选择「导入主题包」。完整工程包会恢复到该电脑配置的本地主题库；同名主题会在确认后覆盖。

## 恢复与卸载快捷方式

恢复官方外观；如果 Codex 正在运行，确认后关闭并重新打开：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\restore-dream-skin.ps1 `
  -RestoreBaseTheme -PromptRestart
```

如需同时删除 Dream Skin 创建的快捷方式，再增加 `-Uninstall`：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\restore-dream-skin.ps1 `
  -RestoreBaseTheme -PromptRestart -Uninstall
```

`-RecoverConfigBackup` 用于明确恢复安装前的完整 `config.toml` 备份。它会先保存当前配置，只应在配置损坏且普通的 `-RestoreBaseTheme` 无法解决时使用。

## 文件与日志位置

| 用途 | 路径 |
|------|------|
| Dream Skin 状态根目录 | `%LOCALAPPDATA%\CodexDreamSkin` |
| 当前主题 | `%LOCALAPPDATA%\CodexDreamSkin\active-theme` |
| 已保存主题 | `%LOCALAPPDATA%\CodexDreamSkin\themes` |
| 导入图片归档 | `%LOCALAPPDATA%\CodexDreamSkin\images` |
| 本地主题库路径记录 | `%LOCALAPPDATA%\CodexDreamSkin\local-theme-library.txt` |
| 会话状态 | `%LOCALAPPDATA%\CodexDreamSkin\state.json` |
| 注入器日志 | `%LOCALAPPDATA%\CodexDreamSkin\injector.log` |
| 注入器错误日志 | `%LOCALAPPDATA%\CodexDreamSkin\injector-error.log` |
| 验证日志 | `%LOCALAPPDATA%\CodexDreamSkin\verify.log` |
| Codex 配置 | `%USERPROFILE%\.codex\config.toml` |

更完整的平台路径说明见 [`../docs/platforms.md`](../docs/platforms.md)。

## 常见问题

### 找不到 Node.js

运行 `node --version`，确认版本为 22 或更高，并重新打开 PowerShell 让新的 `PATH` 生效。

### 找不到官方 Codex 包

运行：

```powershell
Get-AppxPackage -Name OpenAI.Codex
```

脚本只接受已注册的官方 Store 包，不会从任意可执行文件路径启动 Codex。

### 安装器要求关闭 Codex

关闭所有 Codex 窗口后再运行安装器。安装期间必须保持配置和应用状态稳定。

### 杀毒软件报告旧版托盘快捷方式

旧版托盘快捷方式同时使用隐藏 PowerShell 和 `ExecutionPolicy Bypass`，可能触发基于行为特征的 LNK 告警。不要直接加入白名单；更新源码并重新运行安装器，让快捷方式改用 `RemoteSigned`。如果新版仍然报警，请保留隔离状态，并在 Issue 中附上杀毒软件名称、版本、告警名称和快捷方式属性，不要上传密钥或私人数据。

### 端口被占用

没有显式指定 `-Port` 时，启动脚本会从默认端口 `9335` 开始寻找空闲端口。显式端口被其他进程占用时，改用另一个端口，不要关闭身份不明的监听进程。

### 验证找不到 CDP 端点

通过桌面的 `ChatGPT` 快捷方式启动应用，再运行验证脚本。Microsoft Store 提供的普通 ChatGPT 启动方式不会打开 Dream Skin 所需的调试会话。

### Codex 更新后皮肤失效

重新运行安装器和启动快捷方式。脚本会重新发现当前注册的 Store 包，不依赖旧版本的可执行文件路径。

提交问题时请从仓库的 [Issue 提交页](https://github.com/Fei-Away/Codex-Dream-Skin/issues/new/choose) 选择 Bug 模板，附上系统版本、Codex 来源、复现步骤和相关日志片段。请删除密钥、`auth.json`、中转 token 和私人对话内容。

## 安全边界

- CDP 只绑定 `127.0.0.1`。皮肤运行期间不要运行来路不明的本机程序。
- 不修改官方 Codex 安装目录、WindowsApps、`app.asar` 或签名。
- 不写入 API Key、Base URL 或模型供应商配置。
- 恢复脚本只会控制经过包身份、进程路径和会话状态校验的 Codex 进程。

维护者和代理使用的实现约束见 [`SKILL.md`](./SKILL.md)，运行时排错细节见 [`references/runtime-notes.md`](./references/runtime-notes.md)。
