# Wayfinder Map: macOS 轻量级 Finder 右键管理工具

Label: `wayfinder:map`

## Destination

产出一份可直接交给开发执行的 **MVP 产品规格与技术架构决策（含核心术语表 [GLOSSARY.md](../../GLOSSARY.md)）**，目标是一款面向 macOS 14+ 的纯原生 Swift 轻量级 Finder 右键增强与管理工具（非沙盒直装 Notarized DMG，极低内存与毫秒级响应，具备高频内置动作、自定义动作与菜单编排能力）。

## Notes

- **领域与核心定位**：macOS Finder（访达）右键上下文菜单增强与管理；只管理本 App 自身提供的右键动作与编排，不干预系统原生及其他第三方 App 注入的菜单项。
- **技术基线**：纯原生 Swift（AppKit / Foundation 为核心，设置界面可用 SwiftUI 或 AppKit），支持 macOS 14 (Sonoma) 及以上，Universal Binary（Apple Silicon 优先），非沙盒直装（Developer ID + Notarized DMG）。
- **性能原则**：轻量级、高性能是核心卖点——避免重型常驻主进程，确保 Finder 右键弹出毫秒级响应、常驻内存控制在十几 MB 以内。
- **产品形态**：MVP 为无账号、无付费墙的纯净本地工具。
- **每个会话需参考的资料与技能**：
  - 领域术语表：[GLOSSARY.md](../../GLOSSARY.md)（随决策推进实时更新）。
  - 决策类 ticket 默认结合 `grilling` 与 `domain-modeling`；技术调研用 `research`；交互形态验证用 `prototype`。
- **Tracker 说明**：当前使用本地 Markdown Tracker（`.scratch/finder-context-menu/issues/`）。

## Decisions so far

<!-- the index: one line per closed ticket, enough to judge relevance, then zoom the link for the detail the ticket holds -->

- [调研 FinderSync Extension 在 macOS 14+ 的能力边界、沙盒限制与性能特征](issues/01-findersync-capabilities-and-limits.md)：**Finder Extension** 必须作为极薄沙盒 UI Proxy（即使非沙盒直装也被 `pkd` 强制沙盒），仅做内存缓存构造 `NSMenu`（用 `tag` 路由、不实现 `requestBadgeIdentifier(for:)`）及写剪贴板，文件/脚本/App 唤起交由非沙盒端执行；`directoryURLs` 以 `/` 叠加 `NSWorkspace` 挂载卷事件，启用引导用 `FIFinderSyncController.isExtensionEnabled` + `showExtensionManagementInterface()`。
- [调研非沙盒 Host/Helper 与沙盒 FinderSync 之间的轻量进程与 IPC 架构](issues/02-macos-lightweight-ipc-and-process-model.md)：采用「读写分离 + 按需拉起」架构——配置读取走 App Group 容器内原子写入的配置文件 + 扩展内存缓存 + Darwin Notification 热刷新（右键弹出 < 1 ms、零 I/O/IPC）；动作派发首选 `SMAppService.agent` 注册的无 GUI LaunchAgent Helper + `<AppGroupID>.<suffix>` XPC Mach Service（原生穿透沙盒、~10–30 ms 按需冷启动、空闲 0 MB 退出、原生支持大参数），**Host App** 仅在配置时打开。
- [确定 MVP 内置动作清单与上下文匹配规则](issues/03-mvp-action-catalog-and-context-rules.md)：MVP 内置 5 项 **Built-in Action**（新建文件、复制路径、复制文件名、在终端打开、用指定 App 打开），剔除彻底删除/隐藏文件切换/常用目录直达；仅挂载内容区右键（选中项 + 空白处）；**Selection Context** 为纯内存三维规则（目标类型含 Package 归类为文件 + 选中数量 + 扩展名白名单，多选严格全匹配）；新建重名按 `Name 2.ext` 递增并自动选中，执行失败统一走非阻塞系统通知。
- [设计右键菜单的层级结构、编排方式与展示上限](issues/04-menu-hierarchy-and-organization-model.md)：根级采用自由混合模式（混放 **Action** / **Menu Group** / 分隔线，无全局折叠开关，> 8 项软提示无硬上限），最多 2 层 **Menu Group** 嵌套；图标支持 SF Symbols / 目标 App 原生图标 / 无图标；禁用与不匹配项一律隐藏，自动隐藏空分组并折叠首尾/连续分隔线，用户分组单子项不拆包；「新建文件」按启用模板数自动切换子菜单/直出/隐藏；开箱默认呈现 3–5 个根级项。
- [敲定运行时进程架构、权限引导与性能预算](issues/05-runtime-architecture-and-performance-budget.md)：锁定三进程无常驻架构（非沙盒 **Host App** 退出 0 MB + 沙盒 **Finder Extension** 纯内存渲染 + `SMAppService.agent` 按需 **Action Helper** 空闲 0 MB，详见 [ADR 0001](../../docs/adr/0001-lightweight-process-and-ipc-architecture.md)）；双通道读写分离（App Group 文件 + Darwin Notification / `<AppGroupID>.<suffix>` XPC）；硬预算 DMG ≤ 10 MB、右键 P95 ≤ 5 ms、冷启动派发 ≤ 80 ms；默认监控根卷 + 外接盘 + 本地云盘（网络卷开关默认关闭）；采用两步极简引导、零提前索权与内建状态/重启 Finder/多副本检测。
- [设计自定义动作（脚本/App 启动）与新建文件模板机制](issues/06-custom-actions-and-new-file-templates.md)：MVP **Custom Action** 聚焦 Shell 脚本 + AppleScript；采用零注入传参（`cwd` + `"$@"` / `on run argv` + `RIGHTLY_*` 环境变量，不做占位符替换）；默认注入常用 `PATH` + 可选 `-l` 登录 Shell + 30s 超时 + 单次批量执行；支持静默/通知/写剪贴板 3 种输出反馈（终端可见运行留 v1.1）与编辑器内一键测试；**File Template** 采用真实文件原样拷贝、预置 `.txt`/`.md`、纯静态命名 + 重名递增。
- [原型验证主 App 设置页与菜单编排交互体验](issues/07-settings-and-menu-editor-ux.md)：经 A/B/C 三方案交互原型对比（[07-host-app-ui-prototype.html](prototypes/07-host-app-ui-prototype.html)），选定 **方案 A（三栏原生 macOS 工作台）**——左侧精简导航（菜单编排 / 新建模板 / 通用与状态）+ 中栏 **Menu Layout** 树（悬停辅助操作、>8 项软提示）+ 右栏常驻 Inspector（**Selection Context** 三维控件、脚本编辑器、可点击环境变量胶囊与内联一键测试）。
- [敲定构建签名、公证分发与自动更新方案](issues/08-distribution-signing-and-auto-update.md)：首发采用 GitHub Releases（Universal Notarized DMG）+ 自维护 Homebrew Tap Cask；三目标统一 Hardened Runtime + Developer ID + App Group Profile 并经 `notarytool`/`stapler` 标准化公证；接入 **Sparkle 2**（`appcast.xml` + EdDSA）仅在打开 **Host App** 时按需检查更新；升级后自动校验 Helper 并通过横幅引导刷新 Finder，绝不静默强杀 Finder。
- [设计配置存储 Schema、版本迁移与导入/导出方案](issues/09-config-schema-migration-and-import-export.md)：App Group 容器内采用单一原子写入的 `config.json`（`schemaVersion` / `settings` / 内联节点的 `menuLayout` / `fileTemplates`）+ 同容器 `Templates/` 目录；升版前自动备份并按序迁移，拒绝覆写高版本，损坏则重命名留存并降级默认配置；支持纯 JSON 导出与整份替换导入（导入前自动备份，含 **Custom Action** 时弹窗警示且默认先禁用待审查）。
- [确定本机终端与编辑器的自动发现与适配清单](issues/10-terminal-and-editor-discovery-adapters.md)：终端首批官方适配 **Ghostty**（`com.mitchellh.ghostty`）、**cmux**（`com.cmuxterm.app`）、**Warp**（`dev.warp.Warp-Stable`）及兜底 **Terminal**（优先无 TCC 弹窗拉起）；编辑器首批自动探测 **OpenIDEA**（`ai.l0ng.openidea`）、VS Code、Sublime Text、Xcode 与 JetBrains 主力 IDE（不含 Cursor/Zed），首次最多生成 3 项；全部通过 Bundle ID 静态探测，支持任意 `.app` 兜底并以 `bundleIdentifier` + `lastKnownPath` 容错。
- [确定多语言本地化与无障碍支持范围](issues/11-localization-and-accessibility.md)：MVP 支持中英双语（`zh-Hans` + `en`，`.xcstrings` 跟随系统语言，内置项改名前本地化、改名后锁定自定义文案）；满足 VoiceOver 图标标签、三栏工作台全键盘编排（`⌥↑`/`⌥↓`、`Space`、`⌘⌫`）及系统语义色/高对比度/减弱动态效果基线。

## Not yet specified

（所有原迷雾项均已毕业为具体票据，当前无未拆解迷雾。）

## Out of scope

- **全系统任意 App 的全局右键拦截/替换**（如浏览器、编辑器内右键菜单）：MVP 仅聚焦 Finder，保证原生体验、稳定性与极低性能开销。
- **清理、隐藏或重排 macOS 系统原生及其他第三方 App 注入的 Finder 右键菜单项**：涉及系统隔离与私有机制风险，与轻量稳定目标冲突（最多提供跳转系统设置扩展页的快捷入口）。
- **Mac App Store（沙盒版）分发**：沙盒对任意脚本执行与文件系统访问限制过大，MVP 仅做非沙盒直装。
- **账号体系、云同步、付费墙与授权激活码**：MVP 专注核心体验与性能，不引入商业化与账号复杂度。
- **正式产品代码实现**：本 Wayfinder 地图在所有决策与规格清晰后即达成终点，再移交开发实现。
