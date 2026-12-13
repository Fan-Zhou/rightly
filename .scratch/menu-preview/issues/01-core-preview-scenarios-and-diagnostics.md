# 01. RightlyCore 预览场景合成与菜单诊断解析

Status: resolved
Blocked by: none
Spec: [spec.md](../spec.md)

## Goal

在 `RightlyCore` 中提供纯内存、可单测的右键菜单预览能力：支持将 6 种 `Finder Window` 预览场景（含可选文件扩展名）及 `Sidebar` 场景合成为标准 `SelectionContext`，并在严格复用 `MenuResolutionEngine.resolve(config:context:surface:)` 的前提下，同步返回被过滤/隐藏的 **Menu Item** 及其结构化原因。

## Scope

1. **预览场景模型（`Packages/RightlyCore/Sources/RightlyCore/MenuPreview.swift`）**
   - 新增 `MenuPreviewScenario: String, CaseIterable, Equatable, Sendable`：
     - `.background`：空白处（`selectedItems: []`）
     - `.singleFile`：单个文件（1 个 `isDirectory: false, isPackage: false`）
     - `.multipleFiles`：多个文件（2 个 `isDirectory: false, isPackage: false`）
     - `.singleFolder`：单个文件夹（1 个 `isDirectory: true, isPackage: false`）
     - `.multipleFolders`：多选文件夹（2 个 `isDirectory: true, isPackage: false`）
     - `.mixedSelection`：混合多选（1 个文件 + 1 个文件夹）
   - 提供 `var supportsFileExtension: Bool`（仅 `.singleFile` 与 `.multipleFiles` 返回 `true`）。
   - 提供 `func selectionContext(fileExtension: String = "") -> SelectionContext`，使用 `SelectionContextRule.normalizeFileExtension(_:)` 规范化用户输入的扩展名（去除前导 `.`、去首尾空白、转小写；空字符串表示无扩展名文件）。
   - 提供静态辅助方法构造 Sidebar 预览用的 `SelectionContext`（例如 `SelectionContext.sidebarPreview()`，指向一个合成文件夹 URL）。

2. **隐藏项诊断模型与预览解析（`MenuPreview.swift` / `MenuResolutionEngine.swift`）**
   - 新增结构化原因枚举：
     - `SelectionContextMismatch: Equatable, Sendable`：`.targetKind`、`.selectionCount`、`.fileExtension`
     - `HiddenMenuItemReason: Equatable, Sendable`：
       - `.sidebarMenuDisabled`
       - `.disabled`
       - `.selectionContextMismatch(SelectionContextMismatch)`
       - `.noEnabledFileTemplates`
       - `.submenuDepthExceeded`
       - `.emptyGroup`
   - 新增 `HiddenMenuItem: Equatable, Identifiable, Sendable`，包含 `menuItemID: String`、`title: ResolvedMenuTitle`、`groupPath: [ResolvedMenuTitle]`、`reason: HiddenMenuItemReason`。
   - 新增 `MenuPreviewResult: Equatable, Sendable`，包含：
     - `snapshot: ResolvedMenuSnapshot`（必须直接由 `MenuResolutionEngine.resolve(config:context:surface:)` 生成，确保与 **Finder Extension** 100% 一致）
     - `hiddenItems: [HiddenMenuItem]`（按配置顺序记录未出现在 `snapshot` 中的非分隔线节点及其原因；当 **Menu Group** 自身因 `disabled` / `selectionContextMismatch` / `submenuDepthExceeded` 被隐藏时记录该分组本身，不重复刷屏其子项；当 **Menu Group** 因所有子项被过滤而成为空分组时，记录子项各自的隐藏原因与分组的 `.emptyGroup`）。
   - 在 `MenuResolutionEngine` 上新增 `public static func preview(config: RightlyConfig, context: SelectionContext, surface: MenuSurface = .finderWindow) -> MenuPreviewResult`。

3. **单元测试（`Packages/RightlyCore/Tests/RightlyCoreTests/MenuPreviewTests.swift`）**
   - 覆盖 6 种 `MenuPreviewScenario` 合成的 `SelectionContext` 以及扩展名规范化（`".SWIFT"` → `"swift"`、`" md "` → `"md"`、`""` → `""`）。
   - 断言 `MenuResolutionEngine.preview(...)` 的 `snapshot` 与 `MenuResolutionEngine.resolve(...)` 完全相等。
   - 逐一覆盖 `HiddenMenuItemReason` 的全部 6 种情况（包含 `SelectionContextMismatch` 的 targetKind / selectionCount / fileExtension 三种子原因）。

## Acceptance Criteria

- [x] `MenuPreviewScenario` 完整覆盖 6 种场景，且 `.singleFile` / `.multipleFiles` 正确应用规范化后的扩展名。
- [x] `MenuResolutionEngine.preview(config:context:surface:)` 返回的 `snapshot` 在所有场景与 **Menu Surface** 下均与 `resolve(config:context:surface:)` 完全一致。
- [x] 所有 6 类 `HiddenMenuItemReason`（含 `SelectionContextMismatch` 3 种细分子原因）均有准确归因与单元测试覆盖。
- [x] `swift test --package-path Packages/RightlyCore` 全部通过，无警告或回归。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore`。
