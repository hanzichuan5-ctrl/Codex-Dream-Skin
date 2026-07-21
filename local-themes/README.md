# 本地私人主题库

这里主要存放本机主题工程。默认情况下，除本说明和标准模板外，主题素材都会被 `.gitignore` 排除；明确作为跨电脑共享示例的主题可以在 `.gitignore` 中单独放行，例如 `gojo-blue-crystal`。

`local-themes` 是唯一需要人工维护、也是生成工具读取的主题工程总库。每套主题使用独立目录：

```text
local-themes/
└── <theme-id>/
    ├── theme.json
    ├── .dreamskin-project.json  # 草稿、候选、验收状态与素材哈希
    ├── PROJECT.md               # 设计目标与维护说明
    ├── backgrounds/    # 仅存放通过验收的运行背景
    ├── candidates/     # v001、v002……候选图，禁止覆盖旧版本
    ├── decorations/    # 可选透明装饰素材
    ├── previews/       # 每个候选版本的首页和任务页实际截图
    └── sources/
        ├── reference/  # 用户提供的目标效果图，只作设计参考
        ├── materials/  # 用户提供的人物、背景和装饰原图
        └── editable/   # 蒙版、分层稿等可继续编辑的文件
```

主题 ID 只使用小写英文字母、数字和短横线。`sources` 中的文件在创建工程时记录 SHA-256，后续不得覆盖。带有 ChatGPT 界面的效果图只能放在 `sources/reference`，不能当成运行背景。

新生成图片使用 `windows/scripts/theme-project-manager.ps1 -Action AddCandidate` 追加为候选版本。只有同时提供首页与任务页预览并执行 `-Action ApproveCandidate` 后，工具才会创建 `backgrounds/approved-vXXX.*`，并让 `theme.json` 指向该文件。未验收工程不能导出部署包。

Windows 安装器会校验本地主题后复制到 `%LOCALAPPDATA%\CodexDreamSkin\themes`。托盘菜单负责切换、导入和导出主题；部署包只包含运行所需文件，完整工程包还会包含 `sources/`、`previews/` 和维护说明。

`dist`、EXE 解压目录和 `%LOCALAPPDATA%\CodexDreamSkin` 都是生成物或运行副本，不应作为素材来源，也不要在这些位置手工维护主题。
