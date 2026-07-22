# Dream Skin Agent Instructions

## 项目定位

Dream Skin 是 Codex 主题管理系统。

目标：

- 通过 `.dreamskin.zip` 分发主题
- 用户通过 Dream Skin 主题管理器导入和应用
- 普通主题制作不需要修改管理器引擎

## 当前架构

主题层：

- 图片素材
- `theme.json`
- overlay 配置
- `.dreamskin.zip`

引擎层：

- `Dream Skin 主题管理器.exe`
- `renderer-inject.js`
- CSS 注入逻辑

## 修改原则

### 制作新主题

默认只修改：

- `local-themes/`
- `theme.json`
- 素材图片
- 主题包

不要修改：

- EXE
- `renderer-inject.js`
- engine

除非确认是引擎问题。

### 需要更新引擎的情况

例如：

- 页面识别错误
- CSS 注入失败
- 新 Codex UI 结构不兼容
- 新功能需求

## 当前已完成

五条悟主题：

- `gojo-blue-crystal`
- v003 已批准
- 首页 overlay 修复完成
- 已验证可通过主题包导入

## 后续主题制作流程

用户提供：

- 原始素材
- 效果参考图

Agent 负责：

1. 分析参考图
2. 制作壁纸
3. 调整 UI 可读区域
4. 生成 `theme.json`
5. 打包 `.dreamskin.zip`

用户侧：

- 打开 `Dream Skin 主题管理器.exe`
- 导入主题包
- 应用

无需重新安装 EXE。

## 禁止事项

- 不随意重建 engine
- 不覆盖用户已有主题
- 不 reset git
- 不删除历史版本素材
