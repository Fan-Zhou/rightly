# 01. 扩展 RightlyCore 配置 Schema v2、迁移逻辑与导入安全审查

Status: resolved
Blocked by: none
Spec: [spec.md](../spec.md)

## Goal

在 `RightlyCore` 中引入 **Menu Surface** 概念并将配置 Schema 升级至 `v2`，支持独立的 `sidebarMenuLayout` 与 `settings.enableSidebarMenu` 总开关，同时完整打通默认预设生成、v1 → v2（及 v0 → v2）无损迁移、并发写入合并以及导入安全审查。

## Scope

1. **领域模型与 Schema v2（`RightlyConfig.swift`）**
   - 新增 `MenuSurface` 枚举（`.finderWindow`、`.sidebar`，`String, Codable, CaseIterable, Sendable`）。
   - `RightlyConfig.currentSchemaVersion` 从 `1` 升级为 `2`。
   - `RightlyConfig` 新增 `public var sidebarMenuLayout: [MenuNode]`（默认 `[]`），并提供便捷下标 `subscript(layout surface: MenuSurface) -> [MenuNode]`。
   - `RightlySettings` 新增 `public var enableSidebarMenu: Bool`（默认 `true`）。
2. **默认预设（`AppDiscoveryService.swift`）**
   - `makeDefaultConfig()` / `defaultConfig(terminal:editors:)` 保持 `menuLayout` 不变，新增生成 `sidebarMenuLayout`：
     1. `Open in Terminal`（使用发现/默认终端）
     2. 已安装的编辑器（1 个放顶层，多个收进 `Open in Editor` 分组，最多 3 个，与现有发现逻辑一致）
     3. `Copy Path`
   - 不包含 `New File` 与 `Copy Filename`。
   - 确保 `sidebarMenuLayout` 的默认节点 ID 清晰稳定，不与自身冲突。
3. **配置迁移（`ConfigMigration.swift`）**
   - 新增 `1 -> 2` 迁移步骤：
     - 完整保留原有 `menuLayout`、`fileTemplates`、`settings.monitorNetworkVolumes` 和 `settings.defaultTerminal`。
     - 若缺少 `settings.enableSidebarMenu`，补齐 `true`。
     - 若缺少 `sidebarMenuLayout`，基于配置中的 `settings.defaultTerminal` 与 `AppDiscoveryService` 生成默认边栏预设（可注入 `SystemEnvironment` 以保证测试确定性）。
   - 确保 `v0 -> v1 -> v2` 链式迁移正常工作，且 `ConfigStore.migrate` 自动产出 `config.v1.backup.json`。
4. **持久化合并与导入审查（`ConfigStore.swift`、`ConfigImportReview.swift`）**
   - `ConfigStore.save(_ candidate:replacing original:)` 增加合并 `\.sidebarMenuLayout` 与 `\.settings.enableSidebarMenu`。
   - `ConfigImportReview` 扫描 **两套** 布局（`menuLayout` 与 `sidebarMenuLayout`）中的 Custom Actions，勾选「禁用自定义脚本」时同时禁用两处的所有 Custom Actions。

## Acceptance Criteria

- [x] `RightlyConfig` v2 编解码往返无损，`config[layout: .finderWindow]` 与 `config[layout: .sidebar]` 读写正确。
- [x] `AppDiscoveryService.makeDefaultConfig()` 生成的 `sidebarMenuLayout` 包含 `Open in Terminal`、已发现编辑器和 `Copy Path`，且 `settings.enableSidebarMenu == true`。
- [x] `v0` 与 `v1` 配置文件迁移到 `v2` 时完整保留既有 `menuLayout` 和 `settings`，并正确补齐 `sidebarMenuLayout` 与 `enableSidebarMenu`。
- [x] `ConfigStore.save(_:replacing:)` 可独立并发合并 `menuLayout`、`sidebarMenuLayout` 与 `settings.enableSidebarMenu`。
- [x] `ConfigImportReview` 能检出并禁用 `sidebarMenuLayout` 中的 Custom Actions（含嵌套在 Menu Group 内的项）。
- [x] `swift test --package-path Packages/RightlyCore` 全部通过并包含上述场景的单元测试。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore`。

## Answer

已完成 `RightlyCore` Schema v2 升级、默认边栏预设、无损迁移与导入安全审查：
- `RightlyConfig.swift`：新增 `MenuSurface` 枚举，升级 `currentSchemaVersion = 2`，新增 `sidebarMenuLayout`、`subscript(layout:)` 与 `RightlySettings.enableSidebarMenu`（默认 `true`）。
- `AppDiscoveryService.swift`：保持 `menuLayout` 不变，新增 `sidebarMenuLayout` 默认预设（`Open in Terminal`、已发现编辑器（1 个顶层 / 多个收进 `Open in Editor` 分组，最多 3 个）、`Copy Path`，节点 ID 使用 `sidebar.` 前缀避免冲突）。
- `ConfigMigration.swift`：新增 `1 -> 2` 迁移步骤（支持注入 `SystemEnvironment`），支持 `v0 -> v1 -> v2` 与 `v1 -> v2` 无损迁移并由 `ConfigStore` 自动产出备份文件。
- `ConfigStore.swift` & `ConfigImportReview.swift`：`save(_:replacing:)` 支持合并 `\.sidebarMenuLayout` 与 `\.settings.enableSidebarMenu`；`ConfigImportReview` 同时扫描并可禁用两套布局中的 Custom Actions。
- 验证：`swift test --package-path Packages/RightlyCore` 全部 48 项单元测试通过。
