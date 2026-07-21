# Windows 本地主题工作流

## 目录

1. 输入与输出
2. 素材分类
3. 实现顺序
4. 视觉与交互边界
5. 测试与交付

## 输入与输出

`local-themes/` 是唯一维护源。新输入必须直接归档到对应主题工程，不再维护第二套素材目录。默认结构：

```text
local-themes/<theme-id>/
├── theme.json
├── .dreamskin-project.json
├── PROJECT.md
├── backgrounds/       # 仅已验收终稿
├── candidates/        # v001、v002……不可覆盖
├── decorations/
├── previews/          # <version>-home 与 <version>-task
└── sources/
    ├── reference/     # 用户提供的目标效果图
    ├── materials/     # 原始人物、背景和装饰素材
    └── editable/      # 蒙版与分层稿
```

创建工程时记录 `sources/` 文件的 SHA-256；后续不得覆盖。目标效果图即使带有应用界面也只能作为参考。候选图通过首页和任务页预览后，才复制到 `backgrounds/approved-vXXX.*` 并由 `theme.json.image` 引用。仓库的 `.gitignore` 必须排除私人主题内容。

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
3. 制作无 UI 候选图并通过 `theme-project-manager.ps1 -Action AddCandidate` 追加版本。
4. 用候选图做临时实机检查；首页验证建议卡和输入框，任务页验证滚动内容和输入框。
5. 保存首页与任务页截图，通过 `-Action ApproveCandidate` 晋级；该步骤生成 schema 2 `theme.json` 和已验收背景。
6. 默认使用 `layout.mode = "native"`；只有明确需要横幅结构时才启用 `layout.mode = "hero"`。
7. 同步本地主题并从托盘切换；再验证浅色、深色和窄窗口。
8. 导出部署包与完整工程包，并在临时状态目录中重新导入。草稿或验收后被修改的工程必须拒绝部署导出。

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
