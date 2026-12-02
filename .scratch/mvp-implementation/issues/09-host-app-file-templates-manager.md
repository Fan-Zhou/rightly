# 09. 实现 Host App 新建文件模板管理器（File Templates）

Status: resolved
Blocked by: 02, 07
Spec: [spec.md](../../finder-context-menu/spec.md)
Decisions: [06-custom-actions-and-new-file-templates.md](../../finder-context-menu/issues/06-custom-actions-and-new-file-templates.md), [09-config-schema-migration-and-import-export.md](../../finder-context-menu/issues/09-config-schema-migration-and-import-export.md)

## Goal

实现 **Host App** 的「新建模板」（File Templates）管理页面，管理存放在 App Group 容器 `Templates/` 目录下的真实模板文件与 `config.json` 中的 `fileTemplates` 有序清单，支持空白文本模板创建、任意二进制/文本文件导入、排序、启停与缺失重绑。

## Scope

1. **模板列表与状态展示**
   - 横跨中栏 + 右栏的完整详情视图，展示 `config.fileTemplates` 有序列表（首次已预置 `.txt` 与 `.md`）。
   - 每行展示文件类型图标、模板显示名、默认文件名（含扩展名）、启用开关；若配置引用的 `relativePath` 在本地 `Templates/` 目录中不存在（例如导入他人纯 JSON 配置后），醒目标记「模板文件缺失」并提供「重新绑定文件…」操作。
2. **模板增删改查与文件操作**
   - **新建空白/文本模板**：输入名称与扩展名（可选初始纯文本内容），在 App Group `Templates/` 目录写入真实文件并追加至 `fileTemplates`。
   - **导入现有文件作为模板**：通过 `NSOpenPanel` 选择任意本地文件（支持 `.docx`、`.xlsx`、`.key` 等二进制文件或代码模板），原样拷贝至 App Group `Templates/` 并注册到 `fileTemplates`。
   - **编辑与排序**：支持修改显示名与默认静态文件名、拖拽及键盘（`⌥↑`/`⌥↓`）调整顺序、`Space` 切换启用态、`⌘⌫` 删除（同步清理 `Templates/` 对应文件或提供确认）。
   - **在 Finder 中打开模板文件夹**：一键调用 `NSWorkspace.shared.open(templatesDirectoryURL)` 方便高级用户直接编辑模板文件内容。
3. **配置同步**
   - 任何增删改排序操作均通过 `ConfigStore` 原子保存并发送 `<AppGroupID>.configDidChange` Darwin Notification，使 **Finder Extension** 中「新建文件」子菜单/直出/隐藏形态即时更新。

## Acceptance Criteria

- [ ] 首次打开即显示预置的 `.txt` 与 `.md` **File Template**，且对应真实文件存在于 `Templates/`。
- [ ] 支持按扩展名创建空白文本模板与导入任意二进制文件（拷贝后字节与原文件完全一致）。
- [ ] 缺失模板文件能被清晰标注并通过重新绑定恢复正常。
- [ ] 所有变更支持键盘快捷键（`⌥↑`/`⌥↓`、`Space`、`⌘⌫`）并原子写入 + 通知 **Finder Extension**。

## Verification

- 编译并运行 **Host App**，依次验证新建 `.py` 模板、导入二进制文件、重命名/排序/启停、删除本地文件触发缺失重绑流程，以及「在 Finder 中打开模板目录」。

## Answer

- 实现提交 `322c88a`，集成分支快进至 `72156e2`。File Templates 页面支持新建空白或文本模板、按字节导入普通文件、改名、拖拽和键盘排序、启停、删除、缺失文件重绑，以及在 Finder 中打开模板目录。`ConfigStore` 原子保存清单并发送 Darwin Notification，保存失败时回滚文件操作。
- 实现工作树和集成分支各通过 45 个自动化测试（39 个 RightlyCore、3 个 Finder Extension、1 个 Action Helper、2 个 Host App），覆盖模板预置、二进制导入、缺失重绑及文件操作回滚。`make smoke` 的未签名 Universal 构建成功，`lipo` 确认 Host App、Finder Extension 和 Action Helper 均包含 arm64 与 x86_64。Host App 已启动，App Group 的 `Templates/` 中已确认存在预置的 `Untitled.txt` 和 `Untitled.md`。
- 导入和重绑支持单文件格式的 `.key` 等二进制文件。macOS 目录型 Package 无法作为模板导入或重绑。
- 文件选择器、模板编辑界面、拖拽、快捷键、缺失状态展示及在 Finder 中打开模板目录仍待交互验证。已启用的 Finder Extension 是否在保存后刷新菜单，需要使用签名包验证，见 [Ticket 12](12-signing-notarized-dmg-and-os-smoke-verification.md)。
