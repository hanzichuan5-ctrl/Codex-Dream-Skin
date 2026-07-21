# Theme schema 2

最小示例：

```json
{
  "schemaVersion": 2,
  "id": "example-theme",
  "name": "示例主题",
  "heroTitle": "我们该做什么？",
  "brandSubtitle": "EXAMPLE ZONE",
  "tagline": "整理灵感，开始今天的冒险",
  "quote": "保持好奇，继续探索",
  "image": "backgrounds/approved-v003.png",
  "appearance": "auto",
  "palette": {
    "accent": "#1268ef"
  },
  "art": {
    "focusX": 0.63,
    "focusY": 0.46,
    "safeArea": "left",
    "taskMode": "banner",
    "overlayStrength": {
      "home": 0.24
    }
  },
  "layout": {
    "mode": "hero",
    "homeHero": "full",
    "taskHero": "compact",
    "homeAction": "focus-composer",
    "stickerDensity": "balanced"
  }
}
```

约束：

- `id`：1～64 个小写字母、数字或短横线，首尾必须是字母或数字。
- `image`：主题目录内的相对路径，不得越过主题目录。
- `appearance`：`auto`、`light` 或 `dark`；默认使用 `auto`。
- `focusX` / `focusY`：`0..1`。
- `safeArea`：`auto`、`left`、`right`、`center` 或 `none`。
- `taskMode`：`auto`、`ambient`、`banner` 或 `off`。
- `art.overlayStrength`：可选的主题级遮罩强度对象，`home`、`task`、`sidebar` 均为 `0..1`。数值越小背景越明亮；字段省略时沿用内置明暗模式默认值，不影响旧主题。建议只覆盖确有需要的页面。
- `layout.mode`：日常纯换肤使用 `native`（默认，不改变官方布局）；需要首页/任务页横幅时设为 `hero`。旧版实验主题仍可显式使用 `adaptive`。
- `homeHero`：完整首页横幅使用 `full`。
- `taskHero`：任务页紧凑横幅使用 `compact`。
- `homeAction`：当前只允许 `focus-composer` 或省略。
- 文案字段必须是普通短文本，不得包含 HTML。

图片仍受 Windows 注入器限制：单文件不超过 16 MB，单边不超过 16384 像素，总像素不超过 5000 万。

受管主题工程只能让 `image` 指向 `backgrounds/approved-vXXX.*`。`sources`、`candidates` 和 `previews` 不属于运行素材；部署包不得包含这些目录。
