# 03. Host App 双菜单表面编辑器（文件夹内 / 边栏）与本地化

Status: resolved
Blocked by: 01
Spec: [spec.md](../spec.md)

## Goal

在 **Host App** 的 `Menu Layout` 页面中提供「文件夹内 / 边栏」分段切换器与边栏总开关，支持两套 **Menu Layout** 独立编辑，并在编辑边栏项时精简 Inspector 隐藏无意义的 `Selection Context` 区块，补齐中英文本地化。

## Scope

1. **状态模型（`Rightly/HostWorkbenchModel.swift`）**
   - 扩展 `editMenuLayout(for surface: MenuSurface = .finderWindow, _ edit: (inout MenuLayoutEditor) -> Bool) throws -> Bool`，按目标 surface 读取并写回 `candidate[layout: surface]`。
   - 新增或复用配置保存方法支持切换 `settings.enableSidebarMenu`。
2. **工作台与布局编辑器（`Rightly/WorkbenchView.swift`、`Rightly/MenuLayoutView.swift`）**
   - 保持左侧导航栏三项不变（`Menu Layout`、`File Templates`、`General & Status`）。
   - `WorkbenchView` 维护当前选中的 `MenuSurface`（默认 `.finderWindow`）以及各 surface 独立的 `selectedMenuItemID`（切换 surface 时不残留另一布局的选中项）。
   - `MenuLayoutView` 顶部新增分段切换器：**`Finder Window`** | **`Sidebar`**（中文化：`文件夹内` | `边栏`）。
   - 切换到 `Sidebar` 时，在顶部区域展示 **`Enable Sidebar Menu`** 总开关（绑定 `config.settings.enableSidebarMenu`）：
     - 关闭状态下仍允许浏览和编辑边栏菜单树，并显示轻量提示说明当前边栏右键增强已关闭。
   - 树形编辑能力（`+` 添加全套 Built-in Actions / Custom Actions / Menu Group / Separator、拖拽排序与分组嵌套、键盘快捷键、单项开关、删除、顶层超过 8 项提示）完整作用于当前激活的 surface。
   - 拖拽载荷 `MenuItemDrag` 绑定当前 surface/scope，防止跨布局误拖放。
3. **检查器（`Rightly/MenuInspectorView.swift`）**
   - 接收当前 `surface: MenuSurface`，从 `model.config?[layout: surface]` 读写选中节点。
   - 当 `surface == .sidebar` 时，隐藏 `SelectionContextEditor` 区块，保留 Appearance 与 Action 编辑区块。
   - 当 `surface == .finderWindow` 时，行为与现有完全一致。
4. **本地化（`Rightly/Localizable.xcstrings`）**
   - 为新增 UI 文案（`Finder Window` / `Sidebar`、`Enable Sidebar Menu`、边栏关闭提示、边栏空状态提示及无障碍标签）补充英文与简体中文翻译。

## Acceptance Criteria

- [x] 在 `Menu Layout` 顶部可流畅切换 `Finder Window` 与 `Sidebar`，两套布局的增删改排、分组与开关完全独立，互不影响。
- [x] 在 `Sidebar` 切页顶部可一键切换 `Enable Sidebar Menu`，关闭时保留已有配置并可继续编辑，同时给出清晰的状态提示。
- [x] 边栏 `+` 菜单支持添加所有内置动作、自定义动作、菜单分组与分隔符。
- [x] 在 `Sidebar` 切页选中任意菜单项时，右侧 Inspector 正确隐藏 `Selection Context` 区块，Appearance 与 Action 编辑正常工作。
- [x] 英文与简体中文界面文案完整，无未本地化键名泄漏。
- [x] 全工程无签名构建与全部单元测试通过。

## Verification

- 运行 `make smoke`（`xcodegen generate` + 全目标无签名构建）通过。
- 运行 `make test`（`RightlyCoreTests` 49 项）、`RightlyFinderExtensionTests`（6 项）及 `Rightly` scheme 测试（`RightlyActionHelperTests` + `RightlyHostTests`，3 项）全部通过。

## Answer

已完成 Host App 双菜单表面编辑器与中英文本地化：
- `Rightly/HostWorkbenchModel.swift`：扩展 `editMenuLayout(for:_:)` 按 `MenuSurface` 读写 `candidate[layout: surface]`，新增 `setSidebarMenuEnabled(_:)` 持久化 `settings.enableSidebarMenu`。
- `Rightly/WorkbenchView.swift`：保持左侧导航三项不变，维护当前激活的 `MenuSurface` 与各表面独立的 `selectedMenuItemIDs` 选中状态。
- `Rightly/MenuLayoutView.swift`：顶部新增「文件夹内 / 边栏」分段切换器，边栏切页内联展示 `Enable Sidebar Menu` 开关及关闭态保留提示；拖拽载荷 `MenuItemDrag` 增加 `surface` 校验防止跨布局拖放；完整支持两套布局的 `+` 菜单、分组、拖拽、快捷键与单项开关。
- `Rightly/MenuInspectorView.swift`：按 `surface` 读写节点，并在 `.sidebar` 模式下隐藏 `SelectionContextEditor` 区块，保留 Appearance 与 Action 编辑。
- `Rightly/ConfigImportSheet.swift`：导入审查弹窗在两套布局中同时解析 Custom Action 展示名称。
- `Rightly/Localizable.xcstrings`：补齐全部新增文案的英文与简体中文翻译。
- 验证：`make test`、`make smoke`、`RightlyFinderExtensionTests` 与 `Rightly` scheme 测试全部通过。
