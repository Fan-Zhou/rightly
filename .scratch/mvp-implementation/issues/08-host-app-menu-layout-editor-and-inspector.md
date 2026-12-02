# 08. 实现 Host App 菜单编排树与常驻 Inspector（含内联脚本测试器）

Status: resolved
Blocked by: 03, 04, 07
Spec: [spec.md](../../finder-context-menu/spec.md)
Prototype: [07-host-app-ui-prototype.html](../../finder-context-menu/prototypes/07-host-app-ui-prototype.html)
Decisions: [04-menu-hierarchy-and-organization-model.md](../../finder-context-menu/issues/04-menu-hierarchy-and-organization-model.md), [06-custom-actions-and-new-file-templates.md](../../finder-context-menu/issues/06-custom-actions-and-new-file-templates.md), [07-settings-and-menu-editor-ux.md](../../finder-context-menu/issues/07-settings-and-menu-editor-ux.md)

## Goal

实现 **Host App** 的核心编辑界面——中栏 **Menu Layout** 树编辑器与右栏常驻 Inspector（含三维 **Selection Context** 配置、**Custom Action** 编辑器与基于 `ActionExecutor` 的内联一键测试器），所有编辑均原子持久化并实时推送至 **Finder Extension**。

## Scope

1. **中栏：Menu Layout 树编辑器**
   - 紧凑原生行布局：图标、显示标题（遵循 `customTitle` vs 默认本地化）、启用开关；若目标 `.app`（终端或 Open With App）当前未找到，显示温和的「应用未找到」徽章提示重选。
   - 悬停辅助操作与新建入口：添加 **Built-in Action**、**Custom Action**、**Menu Group**、分隔线；创建或拖拽 **Menu Group** 时强制执行最多 2 层子菜单嵌套（总计 3 个视觉层级）。
   - 支持拖拽排序/移入分组，同时提供完整键盘编排快捷键：`⌥↑` / `⌥↓` 上下移动、`Space` 切换启用态、`⌘⌫` 删除选中项。
   - 根级启用项超过 8 项时在中栏顶部显示温和软提示（不设硬上限，保留用户完全控制权）。
   - 每次修改经 `ConfigStore` 原子写入 `config.json` 并立即发送 `<AppGroupID>.configDidChange` Darwin Notification（若处于高版本只读态则禁用写操作）。
2. **右栏：常驻 Inspector**
   - **基础属性**：
     - 标题输入框：修改后写入 `customTitle` 锁定自定义文案；提供「恢复默认名称」以清空 `customTitle` 重新跟随系统语言本地化（内置项适用）。
     - 图标选择器：支持 SF Symbols（常用精选 + 搜索）、目标 `.app` 自动图标（终端 / Open With App 适用）或无图标。
   - **Selection Context 三维控件**：
     - 目标类型多选（`空白目录` / `文件` / `文件夹`，附注 macOS Package 按文件匹配）。
     - 选中数量（`任意` / `仅单选` / `仅多选`）。
     - 文件扩展名白名单标签输入（大小写不敏感，提示多选严格全匹配）。
   - **Built-in Action 专属配置**：
     - Copy Path：`Shell 转义（shellEscape）` 开关（默认关闭）。
     - Open in Terminal：4 款官方终端下拉 + 「选择其他应用…」自定义 `.app` 选择器（同时写入 `bundleIdentifier` + `lastKnownPath`）。
     - Open With App：常用已探测编辑器 + 「选择其他应用…」自定义 `.app` 选择器。
     - New File：展示当前启用的 **File Template** 数量与动态菜单形态预览（0 隐藏 / 1 直出 / ≥2 子菜单），附跳转「新建模板」快捷入口。
   - **Custom Action 编辑器与内联一键测试器**：
     - 类型切换：Shell 脚本（默认 `/bin/zsh`，可自定义解释器路径）或 AppleScript（`osascript`）。
     - 等宽字体脚本编辑区 + 可点击插入的 `RIGHTLY_*` 环境变量胶囊（`RIGHTLY_DIR`、`RIGHTLY_FIRST_PATH`、`RIGHTLY_PATHS`、`RIGHTLY_COUNT`）及 `"$@"` / `on run argv` 用法提示。
     - 执行选项：登录 Shell（`-l`）开关（默认关闭）、超时时间设置（默认 30s，支持自定义或禁用）、输出模式选择（`静默` / `系统通知` / `写入剪贴板`）。
     - **内联测试运行器**：用户选择本地测试文件/文件夹，直接调用 `RightlyCore.ActionExecutor`（与 **Action Helper** 完全一致的环境与参数注入）执行，内联展示退出码、耗时（ms）、`stdout` 与 `stderr`。

## Acceptance Criteria

- [ ] 中栏树支持新增/删除/启用切换/拖拽及全键盘编排（`⌥↑`/`⌥↓`、`Space`、`⌘⌫`），严格限制最多 2 层 **Menu Group** 嵌套，根级启用 > 8 项时出现软提示。
- [ ] 右栏 Inspector 可完整编辑所有 5 项 **Built-in Action**、2 类 **Custom Action**、**Menu Group** 与三维 **Selection Context**。
- [ ] 内联测试运行器对带空格/引号的测试路径可真实运行 Shell 与 AppleScript 并准确展示退出码、耗时、stdout、stderr。
- [ ] 任意编辑操作均触发 `ConfigStore` 原子写入与 Darwin Notification。

## Verification

- 编译并运行 **Host App**，测试树编辑、嵌套限制、> 8 项软提示、键盘快捷键、自定义 `.app` 选择及内联运行 Shell / AppleScript 脚本。

## Answer

- 实现提交 `6148310`，集成分支快进至 `8587ac9`。Host App 增加菜单树编辑、常驻 Inspector 和基于 `ActionExecutor` 的内联脚本测试器。菜单修改沿用 `ConfigStore` 的原子写入和 Darwin Notification 通知路径。
- 集成分支通过 39 个自动化测试（33 个 RightlyCore、3 个 Finder Extension、1 个 Action Helper、2 个 Host App）。测试覆盖菜单组嵌套限制、同级排序，以及 Shell 和 AppleScript 对含空格及单引号路径的传递。
- 未签名 Universal 构建成功，使用 `lipo` 确认 Host App、Finder Extension 和 Action Helper 均包含 arm64 与 x86_64，并确认 Host App 已启动。
- 树编辑、拖拽、键盘快捷键、根级软提示、自定义 `.app` 选择和内联测试结果显示仍待在 Host App 中交互验证。使用签名包验证保存后已启用的 Finder Extension 实时刷新菜单，见 [Ticket 12](12-signing-notarized-dmg-and-os-smoke-verification.md)。
