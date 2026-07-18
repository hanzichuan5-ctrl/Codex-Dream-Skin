# 本地私人主题库

这里存放仅供本机使用、不会提交到 Git 的主题工程。除本说明外，目录中的主题素材都已被 `.gitignore` 排除。

每套主题使用独立目录：

```text
local-themes/
└── <theme-id>/
    ├── theme.json
    ├── backgrounds/    # 运行时背景或横幅
    ├── decorations/    # 可选透明装饰素材
    ├── previews/       # 效果预览
    ├── sources/        # 原始照片和设计稿
    └── NOTES.md        # 主题来源、用途和维护说明
```

主题 ID 只使用小写英文字母、数字和短横线。运行时素材与原始素材分开保存，避免把带界面的概念稿误当成背景导入。

Windows 安装器会校验本地主题后复制到 `%LOCALAPPDATA%\CodexDreamSkin\themes`。托盘菜单负责切换、导入和导出主题；部署包只包含运行所需文件，完整工程包还会包含 `sources/`、`previews/` 和维护说明。
