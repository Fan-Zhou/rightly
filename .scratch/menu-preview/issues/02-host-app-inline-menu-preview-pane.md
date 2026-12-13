# 02. Host App 内嵌右键菜单预览栏与双语本地化

Status: resolved
Blocked by: 01
Spec: [spec.md](../spec.md)

## Goal

在 **Host App** 的 `Menu Layout` 页面中集成可折叠的第三栏 `MenuPreviewView`，通过工具栏开关随时展开/收起，实时反映当前配置与当前 **Menu Surface** 下的右键菜单渲染结果，支持点击预览项或隐藏项联动定位到编辑器，并补齐中英文界面文案。

## Scope

1. **预览视图（`Rightly/MenuPreviewView.swift`）**
   - 接收 `model: HostWorkbenchModel`、`surface: MenuSurface`、`selectedMenuItemID: String?` 与回调 `onSelectMenuItem: (String) -> Void`。
   - **顶部上下文控制区**：
     - 展示当前跟随的 **Menu Surface**（`Finder Window` / `Sidebar`）。
     - 当 `surface == .finderWindow` 时，提供 6 种 `MenuPreviewScenario` 选择器；当选中 `.singleFile` 或 `.multipleFiles` 时，额外显示可选的文件扩展名输入框（如 `swift`、`md`）。
     - 当 `surface == .sidebar` 且 `config.settings.enableSidebarMenu == false` 时，显示侧边栏菜单已关闭的提示条。
   - **拟真 macOS 菜单卡片**：
     - 调用 `MenuResolutionEngine.preview(config:context:surface:)` 获取 `MenuPreviewResult`。
     - 复用 `MenuItemPresentation` 中的本地化标题渲染与图标渲染（SF Symbol / App Icon / 无图标），分隔线渲染为细分割线。
     - **Menu Group** 与多模板 `New File` 节点支持内联展开/收起子菜单（默认展开，保持直观）。
     - 点击任意可执行叶子项（通过 `snapshot.invocationsByTag[tag]?.menuItemID` 取回所属节点 ID，包含 `New File` 的模板子项）调用 `onSelectMenuItem(menuItemID)`，**绝不执行任何真实 Action**；当前与 `selectedMenuItemID` 匹配的项给予轻量高亮反馈。
     - 当 `snapshot.nodes.isEmpty` 时展示清晰的空状态提示。
   - **已隐藏项排查区（默认折叠）**：
     - 当 `!result.hiddenItems.isEmpty` 时，在菜单卡片下方展示默认折叠的 `DisclosureGroup`（标题含隐藏数量）。
     - 展开后逐行显示项名称（嵌套项带父级分组前缀）与本地化隐藏原因；点击某行同样调用 `onSelectMenuItem(item.menuItemID)` 跳转编辑。

2. **工作台集成（`Rightly/WorkbenchView.swift`）**
   - 在 `WorkbenchView` 中通过 `@AppStorage` 持久化预览栏显示状态（默认 `false`）。
   - 仅在 `page == .menu` 时，在工具栏提供 `Preview` 开关按钮（带清晰图标、无障碍标签与快捷键 `⌘⌥P`）。
   - 开启预览时，在 `Menu Layout` 页的 `HSplitView` 中将 `MenuPreviewView` 作为第三栏展示，并调整三栏最小宽度（如 `MenuLayoutView` ≥ 240、`MenuInspectorView` ≥ 260、`MenuPreviewView` ≥ 250 / ideal 280），确保 1000pt 默认窗口与 820pt 最小窗口均布局自然不裁切。
   - 确保 `project.yml`（或 Xcode 工程文件）包含新增的 `Rightly/MenuPreviewView.swift`（若使用 XcodeGen 自动扫描 `Rightly/` 目录则验证生成与编译无误）。

3. **本地化（`Rightly/Localizable.xcstrings`）**
   - 为新增的预览工具栏按钮、6 种场景名称、扩展名输入框提示、空状态提示、隐藏项区标题及全部 `HiddenMenuItemReason` 文案补齐英文（`en`）与简体中文（`zh-Hans`）翻译。

## Acceptance Criteria

- [x] 在 `Menu Layout` 页可通过工具栏按钮或 `⌘⌥P` 展开/收起内嵌预览第三栏，切换到其他导航页时工具栏预览按钮隐藏且不报错。
- [x] 修改 **Menu Layout**（开关、拖拽排序、分组、删除）或 **Inspector**（标题、图标、Selection Context 规则）时，预览卡片与隐藏项列表实时更新。
- [x] 切换左侧 `Finder Window` / `Sidebar` 时预览自动同步；`Finder Window` 下可切换全部 6 种场景并在单/多文件下输入扩展名验证过滤效果。
- [x] 点击预览菜单中的任意动作项（含 `New File` 模板子项）或隐藏项列表中的任意项，均在左侧 **Menu Layout** 选中对应节点并在 `MenuInspectorView` 中打开，且不会触发任何真实文件/剪贴板/脚本操作。
- [x] 隐藏项排查区默认折叠，展开后清晰展示各项未显示原因。
- [x] 英文与简体中文文案完整，无缺失 key。
- [x] `swift test --package-path Packages/RightlyCore` 与 `xcodebuild` 编译 `Rightly` target 均成功通过。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore`。
- 运行 `xcodebuild -project Rightly.xcodeproj -scheme Rightly -configuration Debug build` 验证 Host App 编译通过。
