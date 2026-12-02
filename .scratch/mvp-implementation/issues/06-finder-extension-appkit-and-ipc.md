# 06. 实现 Finder Extension（纯 AppKit 零 SwiftUI、内存渲染与零 IPC 剪贴板）

Status: resolved
Blocked by: 01, 03, 04
Spec: [spec.md](../../finder-context-menu/spec.md)
ADR: [0001-lightweight-process-and-ipc-architecture.md](../../../docs/adr/0001-lightweight-process-and-ipc-architecture.md)
Research: [01-findersync-capabilities-and-limits.md](../../finder-context-menu/research/01-findersync-capabilities-and-limits.md)

## Goal

实现极薄沙盒 `FIFinderSync` 扩展 **Finder Extension**（纯 AppKit、零 SwiftUI 依赖），在内存中缓存配置快照并以 < 1 ms 延迟渲染右键菜单，直写剪贴板类动作，将文件/应用/脚本类动作经 XPC 异步派发给 **Action Helper**。

## Scope

1. **目录监控范围（`directoryURLs`）**
   - 启动时默认监控 `/`、所有本地已挂载外接磁盘/DMG（经 `FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys:options:)` 过滤本地卷）以及本地云盘根目录（iCloud Drive、`~/Library/CloudStorage`）。
   - 监听 `NSWorkspace.didMountNotification` 与 `NSWorkspace.didUnmountNotification` 动态增删挂载卷。
   - 网络卷（SMB / NFS / AFP）受 `config.settings.monitorNetworkVolumes`（默认 `false`）控制，配置变更时动态刷新 `directoryURLs`。
   - **明确禁止实现 `requestBadgeIdentifier(for:)`**，避免 Finder 遍历目录触发无谓内存与 CPU 开销。
2. **读路径热刷新与纯内存缓存**
   - 启动时从 App Group 容器异步加载 `ConfigStore` 快照并预热常用图标缓存（16×16 渲染后的目标 `.app` 图标与 SF Symbols 图像，控制缓存上限以确保 Dirty Memory ≤ 15–25 MB）。
   - 订阅 `<AppGroupID>.configDidChange` Darwin Notification，收到通知后在后台队列重载配置并原子替换内存快照（损坏时沿用 `ConfigStore` 兜底，永不崩溃）。
3. **毫秒级 `menu(for:)` 渲染与 `tag` 路由**
   - 仅响应 `.contextualMenuForItems` 与 `.contextualMenuForContainer`；对 `.contextualMenuForSidebar` 与 `.toolbarItemMenu` 直接返回 `nil`。
   - 从 `FIFinderSyncController.default()` 读取当前 `targetedURL()` 与 `selectedItemURLs()`，根据 URL 的目录标记和预热的扩展名集合构建纯内存 `SelectionContext`，调用 `MenuResolutionEngine.resolve(config:context:)`。未知目录后缀在后台通过 `UTType` 查找，结果供后续菜单使用。识别限制见 [Spec](../../finder-context-menu/spec.md#2-findersync-scope-context-resolution--menu-pruning)。
   - 将解析结果构建为 `NSMenu`（零磁盘 I/O、零 XPC）：
     - 严格仅通过 `NSMenuItem.tag` 绑定点击动作映射表（不使用 `representedObject`、`view`、`attributedTitle`、`keyEquivalent`、`isAlternate` 等跨 XPC 丢失属性）。
     - 按 `IconSpec` 设置 SF Symbol、16×16 缓存的 `.app` 图标或无图标。
4. **写/执行路径分流**
   - **零 IPC 剪贴板动作**：点击「复制路径」或「复制文件名」时，直接调用 `RightlyCore` 格式化逻辑并在进程内写入 `NSPasteboard.general`。
   - **XPC 动作派发**：点击「新建文件」、「在终端打开」、「用指定 App 打开」或任意 **Custom Action** 时，建立到 `<AppGroupID>.action-helper` 的 `NSXPCConnection` 异步派发 `ActionExecutionRequest`，收到回调或出错后及时 `invalidate()` 释放连接。
   - **XPC 传输失败**：通过 `UNUserNotificationCenter` 按需请求权限并尝试发出系统通知。权限或通知投递失败时写入日志。仍需在正式签名应用中验证实际投递。

## Acceptance Criteria

- [x] `RightlyFinderExtension` 目标源码与链接依赖中**零 SwiftUI**，且未实现 `requestBadgeIdentifier(for:)`。
- [x] `menu(for:)` 仅挂载 `.contextualMenuForItems` 与 `.contextualMenuForContainer`，执行路径中无任何文件读取或 XPC 调用。
- [ ] 剪贴板类 **Built-in Action** 在扩展进程内 0 IPC 完成；其余动作通过 XPC 正确传递完整多选 URL 列表与容器目录。
- [ ] 收到 `<AppGroupID>.configDidChange` Darwin Notification 后无需重启 Finder 即可热更新内存中的 **Menu Layout** 与 `directoryURLs`。

## Verification

- 编译 `RightlyFinderExtension` 目标并检查链接产物不含 SwiftUI。
- 校验 `Info.plist` 中 `NSExtensionPointIdentifier = com.apple.FinderSync` 及 entitlements 包含 App Sandbox 与共享 App Group。
- 在具备签名/开发环境的 macOS 上加载扩展验证右键菜单弹出、热刷新与剪贴板写入（完整真机冒烟归入 Ticket 12）。

## Answer

- 实现提交 `8abe5c1`、`0e82eeb`，合入集成分支的提交为 `c6d1643`。菜单从内存快照渲染，通过 `NSMenuItem.tag` 路由。为避免菜单回调读取文件元数据，Package 识别使用 URL 的目录标记与预热的扩展名集合。Darwin 通知触发后台重载配置，在主线程更新快照与 `directoryURLs`。
- 最终集成提交 `ad065e5` 运行 `swift test --package-path Packages/RightlyCore`，45 个测试全部通过。50 节点混合布局、1,000 次采样，菜单解析 P95 为 0.096 ms。
- macOS 27.2.1 arm64 上运行 `xcodebuild` 的 `RightlyFinderExtensionTests` scheme，未签名构建的 5 个测试全部通过。同一 50 节点布局、1,000 次采样，包含解析的 AppKit 菜单构建 P95 为 0.262 ms。测试验证了剪贴板分流、失效菜单标签、Package 分类以及交给共享 XPC 客户端前的完整多选 URL 与容器目录。
- `otool -L` 检查了扩展可执行文件及其 Debug dylib，均无 SwiftUI 依赖。扩展源码及 Objective-C 方法表中无 `requestBadgeIdentifier(for:)` 覆写。构建产物的扩展点为 `com.apple.FinderSync`，entitlements 源文件配置了 App Sandbox 与共享 App Group。
- Ticket 12 发布冒烟仍需在正式签名应用中验证 Finder 菜单挂载、实际剪贴板写入、沙盒 XPC 派发、Darwin 通知后的热刷新以及挂载卷范围更新。
