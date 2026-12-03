# 02. 支持边栏菜单解析与 Finder Extension 左侧边栏右键增强

Status: resolved
Blocked by: 01
Spec: [spec.md](../spec.md)

## Goal

扩展 `MenuResolutionEngine` 与 **Finder Extension**，支持 Finder 左侧边栏右键菜单（`FIMenuKind.contextualMenuForSidebar`），并实现正确的目标解析与零特判的动作执行语义。

## Scope

1. **菜单解析引擎（`Packages/RightlyCore/Sources/RightlyCore/MenuResolutionEngine.swift`）**
   - 扩展 `MenuResolutionEngine.resolve(config:context:surface:)`（默认 `surface: MenuSurface = .finderWindow`）：
     - `.finderWindow`：行为与现有实现完全一致（读取 `config.menuLayout` 并校验 `selectionContext.matches(context)`）。
     - `.sidebar`：
       - 若 `!config.settings.enableSidebarMenu`，直接返回空的 `ResolvedMenuSnapshot`。
       - 读取 `config.sidebarMenuLayout`。
       - **跳过** `properties.selectionContext.matches(context)` 过滤（边栏配置项对所有有效边栏目标生效）。
       - 保留 `isEnabled`、子菜单最大深度限制、`New File` 模板展开/空模板隐藏、空分组裁剪与分隔符折叠逻辑。
2. **图标与标题预渲染快照（`RightlyFinderExtension/FinderMenuSnapshot.swift`）**
   - `FinderMenuSnapshot.init(config:bundle:)` 同时为 `config.menuLayout` 和 `config.sidebarMenuLayout` 预加载本地化标题与光栅化图标，确保边栏菜单渲染同样满足纯内存零阻塞要求。
3. **Finder Extension 边栏支持（`RightlyFinderExtension/FinderMenu.swift`、`RightlyFinderExtension/FinderSync.swift`）**
   - `FinderMenu.supports(_ kind:)` 新增返回 `true` 支持 `.contextualMenuForSidebar`。
   - `FinderSync.menu(for:)`:
     - 当 `menuKind == .contextualMenuForSidebar` 且 `!snapshot.config.settings.enableSidebarMenu` 时直接返回 `nil`。
     - 针对边栏目标 URL（若存在未分类的目录型扩展名，如拖入收藏夹的 package）触发异步 `learnPackageExtensions`。
   - `FinderMenu.selectionContext(_:targetedURL:selectedURLs:snapshot:)`:
     - 针对 `.contextualMenuForSidebar`，**只读取 `targetedURL`**，忽略 `selectedURLs`（避免受主窗口无关选区污染）。
     - 若 `targetedURL` 为 `nil` 或非 `file://` URL（如 Recents、AirDrop、Tags 等虚拟边栏项），返回 `nil`。
     - 若目标为目录且非 package（文件夹、收藏目录、磁盘卷）：构造 `SelectionContext(containerURL: target, selectedItems: [SelectedItem(url: target, isDirectory: true, isPackage: false, fileExtension: target.pathExtension)])`。
     - 若目标为普通文件或 package：构造 `SelectionContext(containerURL: parentURL(target), selectedItems: [SelectedItem(url: target, isDirectory: isDirectory, isPackage: isPackage, fileExtension: target.pathExtension)])`（无法解析父目录时返回 `nil`）。
   - `FinderMenu.build(...)` 按 `kind == .contextualMenuForSidebar ? .sidebar : .finderWindow` 调用 `MenuResolutionEngine.resolve`。

## Acceptance Criteria

- [x] `MenuResolutionEngine.resolve(..., surface: .sidebar)` 在 `enableSidebarMenu == false` 时返回空菜单；开启时忽略节点 `selectionContext` 规则，正常展开 `New File` 模板、裁剪空分组与折叠分隔符。
- [x] `FinderMenu.supports(.contextualMenuForSidebar)` 为 `true`。
- [x] 边栏右键文件夹时生成的 `SelectionContext` 满足 `containerURL == target` 且 `selectedItems == [target]`，且不受 `selectedURLs` 影响（验证 `New File`、`Open in Terminal`、`Copy Path`、`Copy Filename`、`Open With App` 与脚本均直接作用于该文件夹）。
- [x] 边栏右键普通文件或 package 时 `containerURL == parent(target)`、`selectedItems == [target]`。
- [x] 边栏右键虚拟条目（`targetedURL == nil` 或非 `file://` URL）时返回 `nil`。
- [x] `FinderMenuSnapshot` 为 `sidebarMenuLayout` 中的图标与本地化键完成预加载。
- [x] `RightlyCoreTests` 与 `Tests/RightlyFinderExtensionTests/FinderMenuTests.swift` 新增覆盖上述全部场景并通过。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore`。
- 运行 `xcodebuild -project Rightly.xcodeproj -scheme RightlyFinderExtensionTests -configuration Debug CODE_SIGNING_ALLOWED=NO test` 验证 `RightlyFinderExtensionTests` 全部通过。

## Answer

已完成边栏菜单解析与 Finder Extension 左侧边栏右键增强：
- `MenuResolutionEngine.swift`：扩展 `resolve(config:context:surface:)`（默认 `.finderWindow`）；在 `.sidebar` 表面下遵守 `settings.enableSidebarMenu` 开关、读取 `sidebarMenuLayout`、跳过 `selectionContext` 过滤，并保留禁用态、深度上限、`New File` 模板展开、空分组裁剪与分隔符折叠。
- `FinderMenuSnapshot.swift`：同步预加载 `menuLayout` 与 `sidebarMenuLayout` 的本地化标题与光栅化图标，保持纯内存无阻塞渲染。
- `FinderMenu.swift` & `FinderSync.swift`：`supports(_:)` 新增 `.contextualMenuForSidebar`；`FinderSync.menu(for:)` 在边栏开关关闭时直接返回 `nil` 并对边栏目标触发异步 package 扩展名学习；`selectionContext` 仅使用 `targetedURL`（忽略主窗口 `selectedURLs`），虚拟/非 `file://` 目标返回 `nil`，目录以自身为 `containerURL`，普通文件与 package 以父目录为 `containerURL`。
- 验证：`RightlyCoreTests`（49 项）与 `RightlyFinderExtensionTests`（6 项）全部通过。
