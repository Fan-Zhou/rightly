# 调研 FinderSync Extension 在 macOS 14+ 的能力边界、沙盒限制与性能特征

Type: research
Status: resolved

## Question

在 macOS 14 (Sonoma) 及更新系统（macOS 15 Sequoia / macOS 26 Tahoe）下，`FIFinderSync` 扩展（**Finder Extension**）的实际能力边界、权限机制与性能特征是什么？

需要基于苹果官方文档及高可信一手资料查清：

1. **沙盒与权限限制**：即使 **Host App** 是非沙盒直装（Developer ID + Notarized），内嵌的 `FinderSync` Extension 是否仍然被 macOS 强制要求开启 App Sandbox？在沙盒内，扩展直接能做什么、不能做什么（如创建文件、读取剪贴板、执行外部 Shell/AppleScript、唤起外部 App）？
2. **目录监控（`directoryURLs`）**：如果希望右键菜单在所有本地目录、外接磁盘、网络卷和 iCloud Drive 生效，将 `directoryURLs` 设为 `/` 或动态监听挂载卷（`NSWorkspace.didMountNotification`）有哪些已知限制、权限弹窗或性能隐患？
3. **菜单构建与上下文（`menu(for:)`）**：
   - 支持哪些 `FIMenuKind`（选中项、目录空白处、侧边栏、工具栏）？
   - 能否可靠获取选中文件列表（`selectedItemURLs()`）与当前目录（`targetedURL()`）？
   - 对嵌套子菜单（`NSMenu`）、图标（SF Symbols / 自定义 `NSImage`）、分隔线、快捷键/修饰键的支持边界是什么？
   - `menu(for:)` 同步构建时对响应延迟有什么限制或超时风险？
4. **进程生命周期与内存开销**：当 **Host App** 未运行或退出时，`FinderSync` Extension 进程是否依然由系统独立托管并响应右键？常驻内存大致在什么量级？
5. **macOS 14/15+ 启用与排障机制**：用户首次安装后需要在系统设置的哪个具体路径启用扩展？代码层面如何可靠检测扩展是否已启用（如 `FIFinderSyncController.isExtensionEnabled`）？如何一键跳转系统对应设置页？有哪些常见的扩展不生效或需重启 Finder 的坑点？

## Answer

完整调研报告见 [01-findersync-capabilities-and-limits.md](../research/01-findersync-capabilities-and-limits.md)。核心事实摘要：

1. **强制沙盒与分工**：即使 **Host App** 为 Developer ID + Notarized 非沙盒直装，内嵌的 **Finder Extension**（`FIFinderSync`）仍被 `pkd` 强制要求开启 App Sandbox（`com.apple.security.app-sandbox = true`）。扩展内仅适合直接做剪贴板读写（`NSPasteboard.general`）与读取 App Group 缓存配置；创建任意目录文件、执行 Shell/AppleScript 及唤起外部 App 均受沙盒/TCC 限制，必须通过 IPC 委托给非沙盒 **Host App** 执行。
2. **目录监控不跨挂载点**：`directoryURLs` 设为 `/` 仅覆盖根卷，不会穿透 `/Volumes` 下的外接磁盘、DMG 和网络卷，需结合 `FileManager.mountedVolumeURLs` 与 `NSWorkspace.didMountNotification` / `didUnmountNotification` 动态维护；iCloud Drive 与 `~/Library/CloudStorage`（File Provider 域）需实测按需显式纳入。为避免性能损耗与 TCC 弹窗，**切勿实现 `requestBadgeIdentifier(for:)`**。
3. **菜单能力与跨 XPC 限制**：支持 `FIMenuKind` 的全部 4 种场景（`.contextualMenuForItems` / `.contextualMenuForContainer` / `.contextualMenuForSidebar` / `.toolbarItemMenu`），`selectedItemURLs()` 与 `targetedURL()` 仅在 `menu(for:)` 及其菜单 action 回调中有效。跨 XPC 渲染支持 `title`、`action`、`image`（SF Symbols 与 16×16 template `NSImage`）、分隔线、嵌套子菜单和 `tag`，但**会丢弃 `representedObject`、`view`、`attributedTitle`、`keyEquivalent` 和 `isAlternate`**；`menu(for:)` 必须纯内存毫秒级同步返回。
4. **独立生命周期与内存**：**Finder Extension** 由 Finder 及各应用的 Open/Save 面板独立托管（可能多实例并发），**Host App** 未运行时仍可响应右键；精简纯 AppKit 扩展常驻内存约 10–30 MB，需严格控制 Dirty Memory 以防触发 Jetsam 强杀。
5. **macOS 14/15+ 启用与排障**：macOS 14 路径为「隐私与安全性 > 扩展 > 已添加的扩展」，macOS 15.2+ 迁至「通用 > 登录项与扩展 > 扩展 > 文件提供程序」（15.0/15.1 存在 UI 开关缺失 Bug）。代码用 `FIFinderSyncController.isExtensionEnabled` 检测（建议在 `applicationDidBecomeActive` 刷新）与 `FIFinderSyncController.showExtensionManagementInterface()` 一键跳转（兜底 `x-apple.systempreferences:com.apple.LoginItems-Settings.extension`），排障需重点防范多副本冲突（`DerivedData`/DMG）与 Finder 缓存未刷新（`pluginkit` / `killall Finder`）。
