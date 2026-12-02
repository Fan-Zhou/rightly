# 调研非沙盒 Host/Helper 与沙盒 FinderSync 之间的轻量进程与 IPC 架构

Type: research
Status: resolved

## Question

在非沙盒直装（Developer ID + Notarized DMG）的 macOS 14+ 应用中，若沙盒化的 **Finder Extension** 负责毫秒级渲染右键菜单，而真正的重操作（如执行用户 Shell/AppleScript、按任意路径新建文件、唤起外部终端/IDE）需要交给非沙盒的 **Host App** 或独立 Helper 执行，哪种进程模型与 IPC 架构最轻量、常驻内存最低且最可靠？

需要基于苹果官方文档及一线 macOS 开发实践对比：

1. **配置读取与热同步（菜单弹出路径，要求毫秒级、零阻塞）**：
   - App Group 共享容器内的配置文件（JSON/PropertyList + 内存缓存 + 文件变更监听）vs `UserDefaults(suiteName:)` vs 每次右键 IPC 查询。
   - 在非沙盒直装场景下，App Group 的命名规则（`$(TeamIdentifierPrefix)group.xxx` vs `group.xxx`）以及是否需要 Provisioning Profile。
2. **动作派发 IPC（Extension → 非沙盒执行者）**：
   - 方案 A：`SMAppService` 注册的 LaunchAgent + XPC Mach Service（`NSXPCConnection`），由 `launchd` 按需冷启动、空闲自动退出。
   - 方案 B：常驻极简菜单栏 **Host App** + `DistributedNotificationCenter` / XPC / Unix Domain Socket。
   - 方案 C：Custom URL Scheme（`NSWorkspace.shared.open`）唤起 **Host App**。
   - 需要对比各方案的：沙盒穿透可行性（如 `com.apple.security.temporary-exception.mach-lookup.global-name` 或 App Group Mach Service）、冷启动延迟、空闲内存占用、大参数传递（如多选几十个文件路径）以及是否会触发后台项（Login Items）通知。
3. **结论建议**：给出最符合「足够轻量级、足够高性能、零重型常驻进程」目标的推荐架构组合与关键注意事项。

## Answer

推荐采用**读写分离、按需拉起、空闲 0 MB 常驻**的双通道轻量架构（完整对比与官方文档引用见 [02-macos-lightweight-ipc-and-process-model.md](../research/02-macos-lightweight-ipc-and-process-model.md)）：

1. **App Group 命名与签名**：全新 macOS 14+ Developer ID 项目统一采用苹果当前推荐的 iOS-style（`group.<reverse-dns>`），并在 **Host App**、**Finder Extension** 及 Helper 中一致声明 `com.apple.security.application-groups` 与嵌入对应的 Developer ID Provisioning Profile（避免 macOS 14/15 容器 TCC 弹窗及路径分歧）。
2. **配置读取与热同步（毫秒级右键菜单路径）**：**Host App** 将 **Menu Layout** 原子写入 App Group 容器内 JSON / Binary PropertyList 文件（`options: .atomic`），并发送 `<AppGroupID>.configDidChange` Darwin Notification；**Finder Extension** 启动时加载并在收到通知后异步刷新内存快照，确保 `menu(for:)` 弹出路径纯内存过滤（< 1 ms，零 I/O、零 IPC）。避免用 `UserDefaults(suiteName:)` 存树状配置，严禁右键弹出时同步 IPC。
3. **动作派发 IPC（点击执行路径）**：首选 **`SMAppService.agent(plistName:)` 注册的极简无 GUI LaunchAgent（Helper）+ XPC Mach Service（`NSXPCConnection`）**。
   - Mach Service 命名采用 `<AppGroupID>.<suffix>` 即可**原生穿透 App Sandbox**（无需 `temporary-exception.mach-lookup.global-name`）。
   - 不设 `RunAtLoad`，由 `launchd` 按需冷启动（~10–30 ms），配合 `EnableTransactions`（`xpc_transaction_begin/end`）或空闲计时器自动退出（空闲 0 MB 内存），原生支持多选大参数与双向回执，但首次注册会触发一次系统「已添加后台项目」通知。
   - 仅当产品强约束「零 Login Items 通知」时，才退回备选的 **Custom URL Scheme + App Group 临时 Job 文件** 方案（需承受 ~150–400 ms GUI 冷启动延迟并严防 URL Scheme 外部注入）。
   - 明确不推荐常驻菜单栏 **Host App**（25–50 MB 常驻内存；沙盒下 `DistributedNotificationCenter` 禁传 `userInfo`；UDS 受 104 字节路径上限）。
