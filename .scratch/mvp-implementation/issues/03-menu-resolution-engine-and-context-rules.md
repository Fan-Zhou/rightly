# 03. 实现 MenuResolutionEngine 与 Selection Context 匹配及动态裁剪（Seam 1）

Status: resolved
Blocked by: 02
Spec: [spec.md](../../finder-context-menu/spec.md)
Decisions: [03-mvp-action-catalog-and-context-rules.md](../../finder-context-menu/issues/03-mvp-action-catalog-and-context-rules.md), [04-menu-hierarchy-and-organization-model.md](../../finder-context-menu/issues/04-menu-hierarchy-and-organization-model.md)

## Goal

在 `RightlyCore` 中实现 100% 纯内存、零磁盘 I/O 的 `MenuResolutionEngine`，将 `RightlyConfig` 与当前 Finder **Selection Context** 解析为已裁剪、可直接渲染为 `NSMenu` 的菜单树及整数 `tag` 路由表，并配齐 Seam 1 完整单元测试与 P95 < 5 ms 性能基准。

## Scope

1. **`SelectionContext` 纯内存模型**
   - 表示一次 Finder 右键时的上下文：当前容器目录 `containerURL`、选中项列表 `selectedItems`（每项含 `url`、`isDirectory`、`isPackage`、`fileExtension`）。
   - **Package 归类规则**：macOS 包（`.app`、`.xcodeproj`、`.pages` 等 `isPackage == true`）一律按 `file` 而非 `folder` 参与匹配。
2. **三维 **Selection Context** 匹配器**
   - 目标类型（`background` / `file` / `folder`）。
   - 选中数量（`any` / `single` / `multiple`，仅在有选中项时生效）。
   - 文件扩展名白名单（大小写不敏感）。
   - **多选严格全匹配**：多选（含文件与文件夹混选）时，所有选中项必须同时满足目标类型与扩展名白名单，否则判定不匹配。
   - 默认规则校验：
     - 「新建文件」默认 `background + single file`（文件夹与多选默认隐藏）。
     - 「复制路径」默认 `background + file + folder`、`any`。
     - 「复制文件名」默认 `file + folder`、`any`（空白处隐藏）。
     - 「在终端打开」默认 `background + single folder + single file`（多选默认隐藏）。
     - 「用指定 App 打开」默认 `background + file + folder`、`any`。
3. **动态裁剪与层级约束管线**
   - 过滤所有 `isEnabled == false` 及不匹配当前 **Selection Context** 的 **Menu Item**。
   - **「新建文件」动态形态**：根据当前启用的 **File Template** 数量动态展开：≥ 2 个 → 子菜单；1 个 → 单击直出项（直接绑定该模板）；0 个 → 隐藏。
   - 强制执行 **Menu Group** 最多 2 层子菜单嵌套（总计 3 个视觉层级）。
   - 递归隐藏所有有效子项为空的 **Menu Group**；用户创建的 **Menu Group** 仅剩 1 个可见子项时**保持包裹，不自动拆包**。
   - 在每一层级自动折叠连续分隔线，并清除首尾孤立分隔线。
4. **标题解析与 `tag` 路由输出**
   - 输出 `ResolvedMenuSnapshot`：包含可渲染的 `ResolvedMenuNode` 树与 `tag -> ResolvedActionInvocation` 映射表（供 **Finder Extension** 纯用 `NSMenuItem.tag` 路由点击，零 `representedObject` 依赖）。
   - 标题解析：有 `customTitle` 时锁定使用 `customTitle`；否则返回 `localizationKey` 供本地化渲染。

## Acceptance Criteria

- [x] `MenuResolutionEngine.resolve(config:context:)` 为纯函数（无磁盘 I/O、无 IPC、无全局可变状态）。
- [x] Seam 1 单元测试覆盖：
  - 空白目录、单文件、单文件夹、macOS Package（`.app`/`.xcodeproj`）、同类型多选、文件+文件夹混选、大小写扩展名匹配。
  - 5 项 **Built-in Action** 默认上下文可见性。
  - 「新建文件」在 0 / 1 / ≥ 2 个启用模板下的动态形态切换。
  - 空 **Menu Group** 递归隐藏与单子项用户 **Menu Group** 保持包裹。
  - 首尾孤立分隔线清除与连续分隔线折叠（含嵌套子菜单内）。
  - 超过 2 层子菜单嵌套时的层级约束保护。
  - `customTitle` 锁定优先于 `localizationKey`。
  - 性能基准测试：50 项混合布局下 `resolve` P95 < 5 ms（目标 < 1 ms）。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore --filter MenuResolutionEngineTests`，所有功能与性能基准测试通过。

## Answer

- 实现提交 `bad814a`。`MenuResolutionEngine` 根据内存中的配置与 Finder Selection Context 裁剪菜单，并为每个可执行项生成整数 `tag` 和对应的调用参数。
- 上下文匹配涵盖 Package、选中数量及扩展名白名单。菜单解析动态展开启用的文件模板、约束子菜单深度、隐藏空分组并折叠多余分隔线。自定义标题优先于本地化键。
- `swift test --package-path Packages/RightlyCore` 在集成分支通过全部 16 个测试，其中 `MenuResolutionEngineTests` 通过 6 个测试。50 项混合布局的 1,000 次采样实测 P95 为 0.075 ms。
