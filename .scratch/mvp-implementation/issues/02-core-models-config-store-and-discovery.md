# 02. 实现 RightlyCore 领域模型、ConfigStore 与终端/编辑器自动发现

Status: resolved
Blocked by: 01
Spec: [spec.md](../../finder-context-menu/spec.md)
Glossary: [GLOSSARY.md](../../../GLOSSARY.md)
Decisions: [09-config-schema-migration-and-import-export.md](../../finder-context-menu/issues/09-config-schema-migration-and-import-export.md), [10-terminal-and-editor-discovery-adapters.md](../../finder-context-menu/issues/10-terminal-and-editor-discovery-adapters.md)

## Goal

在 `RightlyCore` 中实现严格对齐 `GLOSSARY.md` 的配置与领域模型、`SystemEnvironment` 薄端口协议、基于 LaunchServices 静态 Bundle ID 的终端/编辑器自动发现，以及具备原子写入、顺序迁移、高版本保护、损坏兜底和安全导入/导出的 `ConfigStore`（含 Seam 1A 单元测试）。

## Scope

1. **领域模型（严格遵循 `GLOSSARY.md` 命名）**
   - `RightlyConfig`：`schemaVersion`（MVP 为 `1`）、`settings`（含 `monitorNetworkVolumes: Bool = false`、`defaultTerminal` 等）、`menuLayout: [MenuNode]`、`fileTemplates: [FileTemplate]`。
   - `MenuNode`：内联树节点枚举（`action` / `group` / `separator`），含稳定 `id`、`localizationKey`（默认内置项本地化键）与可选 `customTitle`（用户手动改名后锁定）、`icon: IconSpec`（`none` / `sfSymbol(String)` / `appIcon(AppReference)`）、`isEnabled: Bool`、`selectionContext: SelectionContextRule`。
   - `ActionDefinition`：
     - 5 项 **Built-in Action**：`newFile`、`copyPath(shellEscape: Bool)`、`copyFilename`、`openInTerminal(app: AppReference)`、`openWithApp(app: AppReference)`。
     - 2 项 **Custom Action**：`shellScript(interpreter: String, script: String, useLoginShell: Bool, timeoutSeconds: Int?, outputMode: ActionOutputMode)` 与 `appleScript(script: String, timeoutSeconds: Int?, outputMode: ActionOutputMode)`。
   - `FileTemplate`：`id`、`name`、`extension`、`relativePath`（指向 `Templates/` 下真实文件）、`isEnabled`。
   - `AppReference`：`bundleIdentifier: String`（主标识）与 `lastKnownPath: String?`（兜底路径）。
2. **薄端口协议 `SystemEnvironment`**
   - 抽象 `urlForApplication(bundleIdentifier:)`、`open(urls:withApplicationAt:)`、`activateFileViewerSelecting(_:)`、`writeToPasteboard(_:)`、`postNotification(title:body:)`、`postDarwinNotification(_:)`，供 `AppDiscoveryService` 与后续 `ActionExecutor` 复用并便于单元测试替身注入。
3. **终端与编辑器自动发现（`AppDiscoveryService`）**
   - 终端静态探测优先级：`Ghostty`（`com.mitchellh.ghostty`）> `cmux`（`com.cmuxterm.app`）> `Warp`（`dev.warp.Warp-Stable`）> `Terminal.app`（`com.apple.Terminal`）。
   - 编辑器静态探测优先级（**不含 Cursor 与 Zed**）：`OpenIDEA`（`ai.l0ng.openidea`）> `VS Code`（`com.microsoft.VSCode`）> `Sublime Text`（`com.sublimetext.4` / `.3`）> `Xcode`（`com.apple.dt.Xcode`）> JetBrains 主力 IDE（IntelliJ IDEA / WebStorm / PyCharm / GoLand）。
   - 首次默认配置生成：3–5 个根级项（新建文件、在终端打开、探测到的编辑器最多 3 个——1 个置顶根级、2–3 个收进「用编辑器打开」**Menu Group**、0 个不生成、复制路径、复制文件名），并在 `Templates/` 预置 `.txt` 与 `.md` 真实文件。
4. **`ConfigStore` 持久化、迁移、容错与导入/导出**
   - 单一 UTF-8 `config.json`（`.atomic` 原子写入）+ 同容器 `Templates/` 目录管理。
   - 顺序增量迁移管线（`vN -> vN+1`），迁移前自动备份 `config.v<N>.backup.json`。
   - 高版本降级保护：读到 `schemaVersion > currentVersion` 时返回只读状态并拒绝覆写。
   - 损坏兜底：JSON 解析失败时将原文件重命名为 `config.corrupted.<timestamp>.json`，回退至安全默认配置并返回恢复诊断信息供 **Host App** 展示横幅。
   - 纯 JSON 导出与整份替换导入：导入前自动备份现有 `config.json`；检测导入配置中引用但本地缺失的 **File Template** 文件；检测待导入配置中的所有 **Custom Action** 并支持默认 `disableCustomActions: true` 禁用导入。

## Acceptance Criteria

- [x] 所有公开类型与字段命名严格匹配 `GLOSSARY.md`（无禁用同义词）。
- [x] `ConfigStore` 可在任意临时目录初始化并完成读写、迁移、容错与导入/导出，不依赖硬编码 App Group 路径。
- [x] Seam 1A 单元测试覆盖：
  - 首次初始化默认布局（分别模拟 0 / 1 / 2 / 4 个已安装编辑器与不同终端组合）。
  - 模板目录预置 `.txt`/`.md` 文件。
  - Schema 迁移与 `config.v<N>.backup.json` 备份生成。
  - 高版本 `schemaVersion` 拒绝覆写保护。
  - 损坏 JSON 重命名留存 `config.corrupted.<timestamp>.json` 并安全回退默认配置。
  - 导入前自动备份、缺失模板检测、以及导入含 **Custom Action** 时默认禁用脚本。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore --filter ConfigStoreTests` 与 `AppDiscoveryTests`，全部通过。

## Answer

- 实现提交 `849b245`。RightlyCore 提供配置领域模型、`SystemEnvironment` 及终端与编辑器自动发现。首次加载生成默认菜单布局，并在 `Templates/` 中写入 `.txt` 和 `.md` 文件。
- `ConfigStore` 以原子方式写入 UTF-8 JSON，迁移和导入前保留备份。较新版本进入只读状态，损坏的配置由 Host App 留存原文件并恢复默认值。导入审查报告缺失模板，并默认禁用 Custom Action。
- `swift test --package-path Packages/RightlyCore` 在集成分支通过全部 10 个测试，其中 `ConfigStoreTests` 7 个、`AppDiscoveryTests` 1 个。发现测试覆盖 0、1、2、4 个已安装编辑器和四种终端探测结果。
