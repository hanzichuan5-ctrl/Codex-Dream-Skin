# Windows 本地主题工作流

## 目录

1. 输入与输出
2. 素材分类
3. 实现顺序
4. 视觉与交互边界
5. 测试与交付

## 输入与输出

默认输入目录为 `incoming-assets/`。默认主题工程结构：

```text
local-themes/<theme-id>/
├── theme.json
├── backgrounds/
├── decorations/
├── previews/
├── sources/
└── NOTES.md
```

`sources/` 保存原始照片和目标稿；`previews/` 保存确认过的效果图；`backgrounds/` 与 `decorations/` 只保存运行素材。仓库的 `.gitignore` 必须排除私人主题内容。

## 素材分类

- 目标概念稿：用于确认构图，不得直接导入为背景。
- 原始照片：保留原文件，不覆盖、不降质。
- 主横幅：无侧栏、输入框、卡片、按钮和可读文案。
- 装饰素材：不得覆盖原生可点击区域，必须设置 `pointer-events: none`。
- 文案与按钮：优先用 DOM 和 CSS 绘制，确保清晰、响应式和可访问。

个人拍摄不等同于拥有画面中角色或展陈美术的再分发权。私人、非商业主题仍必须保持在本地主题库，不进入公共预设。

## 实现顺序

1. 为主题生成稳定的小写短横线 ID。
2. 创建目录并归档原始素材。
3. 制作无 UI 主横幅，推荐 3:1，至少覆盖目标设备宽度。
4. 写入 schema 2 `theme.json`，启用 `layout.mode = "hero"`。
5. 运行安装器同步本地主题，或调用 `Sync-DreamSkinLocalThemeLibrary`。
6. 从托盘切换主题并重新应用。
7. 首页验证完整横幅、建议卡和输入框；任务页验证紧凑横幅、滚动内容和输入框。
8. 验证浅色、深色和窄窗口。
9. 导出部署包与完整工程包，并在临时状态目录中重新导入。

## 视觉与交互边界

- 首页完整横幅不得吞掉建议卡或输入框。
- 任务页横幅高度保持在主内容区约 20%～25%，不得覆盖标题栏和任务内容。
- “开始探索”只滚动并聚焦原生输入框。
- 所有注入装饰默认 `aria-hidden="true"` 与 `pointer-events: none`；只有明确的主题按钮允许交互。
- 自动跟随 Codex 外观时，不要用主题类反向影响原生深浅色检测。
- 避免依赖单一哈希类名；优先复用现有语义选择器和容错检测。

## 测试与交付

运行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\windows\tests\run-tests.ps1
```

实机运行安装、启动和验证脚本，检查首页与普通任务页。导出文件使用：

- `<theme-id>.dreamskin.zip`：部署包，仅运行素材。
- `<theme-id>-project.dreamskin.zip`：完整工程包，包含原始素材和预览。
