# FinderSync Extension 在 macOS 14+ 的能力边界、沙盒限制与性能特征

> 关联工单：[01-findersync-capabilities-and-limits.md](../issues/01-findersync-capabilities-and-limits.md)  
> 调研范围：macOS 14 (Sonoma)、macOS 15 (Sequoia) 及 macOS 26 (Tahoe) SDK（含本地 `MacOSX.sdk` 的 `FinderSync.h` 一手头文件验证）

---

## 核心结论摘要

1. **强制沙盒**：即使 **Host App** 采用 Developer ID + Notarization 非沙盒直装，内嵌的 **Finder Extension**（`FIFinderSync` `.appex`）仍被 `pkd`（PlugInKit daemon）**强制要求开启 App Sandbox**，因此扩展自身无法直接执行任意 Shell/AppleScript 或向未授权目录写入文件，必须采用 **Thin UI Proxy（扩展仅负责渲染菜单，实际执行委托给非沙盒 Host App）** 架构。
2. **目录覆盖不跨挂载点**：`directoryURLs` 设为 `/` 仅覆盖根卷，不会穿透 `/Volumes` 下的外接磁盘、DMG 或网络卷，需要结合 `FileManager.mountedVolumeURLs` 与 `NSWorkspace.didMountNotification` / `didUnmountNotification` 动态维护；同时**切勿实现 `requestBadgeIdentifier(for:)`**，以消除全局监控带来的 XPC/CPU 开销。
3. **菜单跨 XPC 裁剪**：`menu(for:)` 同步阻塞 Finder 菜单弹出，必须纯内存毫秒级返回；且 Finder 跨进程拷贝 `NSMenuItem` 时会**丢弃 `representedObject`、`view`、`attributedTitle`、`keyEquivalent` 和 `isAlternate`**，动态路由应基于 `tag` 而非 `representedObject`。
4. **独立托管与多实例**：**Finder Extension** 由 Finder（及系统 Open/Save 面板）独立托管，不依赖 **Host App** 运行；同时可能存在多个并发实例（Finder + 多个应用的打开/保存面板），需保持极低常驻内存（约 10–30 MB）以防触发 Jetsam。
5. **macOS 14/15+ 启用路径碎片化**：macOS 15 Sequoia 将扩展开关迁至「通用 > 登录项与扩展 > 文件提供程序」（15.0/15.1 曾出现 UI 缺失 Bug，15.2+ 恢复），需以 `FIFinderSyncController.isExtensionEnabled` + `showExtensionManagementInterface()` 为主，辅以 URL Scheme 兜底与完整的排障引导。

---

## 1. 沙盒与权限限制

### 1.1 非沙盒 Host App 下，Finder Extension 是否强制沙盒？

**是的，绝对强制。**

- macOS 的 PlugInKit 守护进程（`pkd`）要求所有 Finder Sync App Extension（`.appex`）必须带有 `com.apple.security.app-sandbox = true` 权限声明，无论 **Host App** 是上架 Mac App Store 还是通过 Developer ID 签名公证（Notarized）直接分发。
- 如果 **Finder Extension** 未开启 App Sandbox，`pkd` 会直接拒绝加载并在系统日志输出 `plug-ins must be sandboxed`。
- 另一方面，Developer ID 直装的 **Host App** 可以保持**非沙盒**（启用 Hardened Runtime），从而保留完整的 Shell 执行、AppleScript 自动化、任意磁盘文件创建与外部 App 唤起能力。

### 1.2 沙盒内能力矩阵

| 能力项 | 沙盒内 Finder Extension 直接执行 | 限制说明与推荐方案 |
| :--- | :--- | :--- |
| **读取/写入剪贴板** (`NSPasteboard.general`) | **支持** | 可直接写入纯文本（如“复制文件路径”），零延迟且无需拉起 **Host App**。 |
| **读写 App Group 共享配置** | **支持** | **Host App** 与 **Finder Extension** 配置相同的 `com.apple.security.application-groups`（Team ID 前缀格式），通过共享容器目录或 `UserDefaults(suiteName:)` 共享 **Menu Layout** 与 **File Template** 元数据。 |
| **在目标目录创建文件（File Template）** | **受限（不可直接写任意路径）** | `selectedItemURLs()` / `targetedURL()` 仅提供路径 URL，不赋予沙盒扩展对任意外部目录的持久写入权限，直接调用 `FileManager.createFile` 会报 `Operation not permitted`。**应转发给非沙盒 Host App 执行。** |
| **执行外部 Shell (`Process` / `NSTask`)** | **禁止/严重受限** | 沙盒内核策略阻断执行任意系统工具与用户 Shell 脚本。**必须由非沙盒 Host App 执行。** |
| **执行 AppleScript (`NSAppleScript` / `ScriptingBridge`)** | **受限且不推荐** | 需要 `com.apple.security.automation.apple-events` 权限与 TCC 授权；在无界面的后台扩展进程中触发自动化弹窗极易失败或被用户忽略。**必须由 Host App 执行。** |
| **唤起外部 App (`NSWorkspace.shared.open`)** | **部分受限** | 仅启动 App 可能可行，但向第三方 App（如 Terminal、VS Code、iTerm2）传递任意磁盘目录/文件参数在沙盒内常受路径权限与 TCC 限制。**推荐统一交给 Host App 执行。** |

> **架构启示**：**Finder Extension** 定位为极薄的 **UI Proxy**——只负责根据 **Selection Context** 渲染 **Menu Layout**；纯剪贴板类 **Built-in Action**（如复制路径）可在扩展内直接完成以追求瞬时响应，其余所有涉及文件系统写操作、**Custom Action**（Shell/AppleScript）及外部 App 唤起的 **Action** 均通过 IPC 交由非沙盒 **Host App** 执行。

---

## 2. 目录监控（`directoryURLs`）

### 2.1 根路径 `/` 的核心限制：不跨文件系统边界

根据 Apple `FIFinderSyncController.directoryURLs` 的设计机制（原为云盘同步客户端设计）：

- `directoryURLs` 的子目录匹配**不会跨越文件系统挂载点（Mount Point）边界**。
- 仅设置 `FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/")]` 只会对系统根卷（Macintosh HD）生效，**不会**覆盖 `/Volumes` 下的外接硬盘、U 盘、挂载的 `.dmg` 以及 SMB/NFS/AFP 网络卷。

### 2.2 动态监听挂载卷

要覆盖所有本地卷、外接磁盘与网络卷，需在扩展初始化时扫描已挂载卷，并监听 `NSWorkspace` 卷挂载通知动态更新 `directoryURLs`：

```swift
func refreshMonitoredVolumes() {
    var urls: Set<URL> = [URL(fileURLWithPath: "/")]
    if let volumes = FileManager.default.mountedVolumeURLs(
        includingResourceValuesForKeys: nil,
        options: .skipHiddenVolumes
    ) {
        urls.formUnion(volumes)
    }
    FIFinderSyncController.default().directoryURLs = urls
}
```

同时注册 `NSWorkspace.shared.notificationCenter` 的 `NSWorkspace.didMountNotification` 与 `NSWorkspace.didUnmountNotification` 实时增删卷路径。

### 2.3 iCloud Drive 与 File Provider（`~/Library/CloudStorage`）

- **iCloud Drive**（位于 `~/Library/Mobile Documents/`）以及基于现代 `NSFileProviderExtension` 的云盘（如 Dropbox、OneDrive、Google Drive 在 `~/Library/CloudStorage/` 下的虚拟域）可能运行在独立的 File Provider / CloudDocs 文件系统边界上。
- 仅依靠 `/` 有时无法可靠触发这些目录下的右键菜单，需在实机上验证 `~/Library/Mobile Documents` 及 `~/Library/CloudStorage` 的实际表现，必要时按需显式加入监控集合或由用户在设置中勾选作用域。
- 系统受保护路径（如 SIP / Signed System Volume 下的部分系统目录）可能被 Finder 忽略扩展注入。

### 2.4 TCC 权限弹窗与性能隐患

- **TCC 弹窗**：仅把 `/` 写入 `directoryURLs` 是向 Finder 声明“我关注哪些路径的 UI 事件”，**不会**自动递归扫描磁盘，也不会直接触发 Desktop/Documents/Downloads 的 TCC 弹窗——前提是扩展代码自身**不要**在 `beginObservingDirectory(at:)` 等回调中去主动读取这些目录内容。
- **性能隐患与关键优化**：
  - 监控 `/` 意味着用户每次在 Finder 浏览任何文件夹，Finder 都可能通过 XPC 通知扩展。
  - 在 Apple SDK `FinderSync.h` 中，`FIFinderSync` 协议的所有方法均标记为 `@optional`。
  - **关键实践**：对于只提供右键菜单、不需要文件同步角标（Badge）的应用，**不要覆写 `requestBadgeIdentifier(for:)`**（也不要调用 `setBadgeIdentifier(_:for:)`），并将 `beginObservingDirectory(at:)` / `endObservingDirectory(at:)` 留空或仅做 O(1) 轻量状态记录。这样可避免 Finder 为窗口内成百上千个文件频繁发起 Badge XPC 请求，将全局监控的性能开销降至最低。

---

## 3. 菜单构建与上下文（`menu(for:)`）

### 3.1 支持的 `FIMenuKind`

根据 `MacOSX.sdk` 中 `FinderSync.h` 的官方定义，`FIMenuKind` 包含 4 个枚举值：

| 枚举值（Swift） | 原始值 | 触发场景 |
| :--- | :--- | :--- |
| `.contextualMenuForItems` | `0` | 在 Finder 窗口中右键选中单个或多个文件/文件夹 |
| `.contextualMenuForContainer` | `1` | 在 Finder 窗口目录空白处右键 |
| `.contextualMenuForSidebar` | `2` | 在 Finder 左侧边栏条目上右键 |
| `.toolbarItemMenu` | `3` | 点击扩展提供的 Finder 工具栏按钮（即使当前目录不在 `directoryURLs` 内，系统也**总是**调用此类型） |

### 3.2 `selectedItemURLs()` 与 `targetedURL()` 的可靠性边界

根据 `FinderSync.h` 头文件注释（L73-L101）：

- **有效调用窗口**：`FIFinderSyncController.default().targetedURL()` 和 `selectedItemURLs()` **仅**在 `menu(for:)` 同步执行期间，以及由 `menu(for:)` 所构建菜单项的 `action` 回调期间返回有效值；在其他时机调用或目标不在 `directoryURLs` 范围内时均返回 `nil`。
- **各场景下的返回值特征**：
  - `.contextualMenuForItems`：`selectedItemURLs()` 返回被选中的文件/文件夹 URL 数组（支持多选）；`targetedURL()` 返回其所在的父容器目录 URL。
  - `.contextualMenuForContainer`：`targetedURL()` 返回当前右键所在的目录 URL；`selectedItemURLs()` 通常为空数组或 `nil`。
  - `.contextualMenuForSidebar`：`targetedURL()` 返回被右键的侧边栏目标 URL（若该目录在 `directoryURLs` 内）。
  - `.toolbarItemMenu`：若当前窗口目录不在 `directoryURLs` 内，两者均返回 `nil`，代码必须做防空处理。

### 3.3 `NSMenu` / `NSMenuItem` 跨进程渲染支持边界

`menu(for:)` 返回的 `NSMenu` 并不会在扩展进程内直接绘制，而是由 Finder 通过 XPC 提取属性并在 Finder 进程中重建原生菜单。因此并非所有 AppKit `NSMenuItem` 特性都可用：

- **可靠支持**：
  - `title`（纯文本标题）
  - `action`（Selector；`target` 默认路由至 `FIFinderSync` 主类实例）
  - `image`：支持 SF Symbols（`NSImage(systemSymbolName:accessibilityDescription:)`）与自定义 `NSImage`。**建议使用 16×16 pt 的 template image**（`isTemplate = true`），以自动适配深浅色模式及选中高亮态，避免裁剪错位。
  - `isEnabled`、`state`、`indentationLevel`
  - **分隔线**：`NSMenuItem.separator()`
  - **嵌套子菜单（Menu Group）**：通过 `NSMenuItem.submenu` 或 `menu.setSubmenu(_:for:)` 构造多级子菜单（macOS 10.11+ 已稳定支持）。
  - **`tag`（整数标识）**：可安全跨 XPC 传递，是区分动态生成 **Menu Item** 的核心字段。
- **跨 XPC 被忽略或丢失（避坑重点）**：
  - **`representedObject`**：跨进程拷贝时**会丢失**，切勿用于携带 **Action** ID 或配置对象；应改为用 `tag` 索引内存中的 `[Int: ActionID]` 映射表。
  - **`view`（自定义 `NSView`）**：被忽略，Finder 无法在右键菜单中挂载外部进程的自定义视图。
  - **`attributedTitle`**：被忽略或退化为纯文本，无法自定义字体颜色/富文本样式。
  - **`keyEquivalent` / `keyEquivalentModifierMask`**：在 Finder 右键上下文菜单中通常被忽略，无法通过扩展注入快捷键。
  - **`isAlternate`（按住 Option 切换备用菜单项）**：在跨进程 `FinderSync` 菜单中通常被忽略或表现不可靠，不应将其作为核心交互依赖。

### 3.4 `menu(for:)` 同步构建延迟与超时风险

- `menu(for:)` 是 Finder 右键弹出时的**同步 XPC 阻塞点**。
- 若在 `menu(for:)` 内进行磁盘 I/O（如读取未缓存的配置文件、遍历目录）、同步 XPC 查询 **Host App** 或复杂计算，轻则导致 Finder 右键卡顿掉帧，重则触发系统超时机制——Finder 会直接丢弃扩展菜单，甚至断开扩展连接（`Connection to plugin was interrupted`）。
- **最佳实践**：将解析好的 **Menu Layout** 缓存在扩展进程内存中（通过检查 App Group 配置文件的 `mtime` 或订阅配置变更通知触发异步重载），确保 `menu(for:)` 仅做纯内存的 **Selection Context** 过滤与 `NSMenu` 组装，耗时控制在 **1–5 ms** 以内。

---

## 4. 进程生命周期与内存开销

### 4.1 独立于 Host App 的生命周期

- **Finder Extension** 的宿主进程是 **Finder**（以及系统中调用 Open/Save 面板的任意应用），而非 Wayfinder 的 **Host App**。
- 当 **Host App** 未启动或被用户退出时，只要扩展在系统设置中处于启用状态，用户在 Finder 中浏览监控目录或右键点击时，PlugInKit（`pkd`）仍会自动拉起并托管 `.appex` 进程正常展示右键菜单。
- **多实例并发特性**：`FinderSync.h`（L176-L179）明确指出，系统除了为 Finder 创建一个扩展实例外，还会为**每一个打开 Open/Save 对话框的进程**创建额外的扩展实例。因此扩展不能假定全局单实例，所有持久化状态读写必须考虑并发安全。

### 4.2 常驻内存量级与 Jetsam 约束

- 一个仅依赖 `Foundation` + `AppKit` + `FinderSync` 的精简原生 **Finder Extension**，常驻内存（RSS / Dirty Memory）通常在 **10–30 MB** 量级。
- macOS 对 App Extension 施加比普通 App 更严格的 **Jetsam 每进程内存上限**（`per-process-limit`）。若扩展内引入重型框架（如 WebKit、大量未缩放图标缓存或泄露路径字典），Dirty Memory 上升会触发内核 Jetsam 静默强杀，表现为右键菜单突然消失且日志出现 `JetsamEvent` 或 `Connection to plugin was interrupted`。
- **控制手段**：扩展 target 仅链接最小必要框架，自定义图标在写入缓存前统一缩放到 16×16 / 32×32（@2x），不在扩展内存中保留大对象或历史文件列表。

---

## 5. macOS 14 / 15+ 启用与排障机制

### 5.1 系统设置启用路径演进

| macOS 版本 | 用户手动启用路径 | 备注 |
| :--- | :--- | :--- |
| **macOS 14 (Sonoma)** | `系统设置 > 隐私与安全性 > 扩展 > 已添加的扩展`（或 `扩展 > Finder 扩展`） | 经典路径，勾选对应扩展即可生效 |
| **macOS 15.0 – 15.1 (Sequoia 早期)** | **系统 Bug：图形界面开关一度缺失** | Apple 重构设置面板时遗漏了 Finder Sync 开关，用户需依赖终端 `pluginkit` 或 App 触发 |
| **macOS 15.2+ (Sequoia) / macOS 26 (Tahoe)** | `系统设置 > 通用 > 登录项与扩展 > 扩展 > 文件提供程序`（点击右侧 `i` 图标开启开关） | Apple 恢复入口并归入「登录项与扩展」下的「文件提供程序（File Providers）」分组 |

### 5.2 代码检测与一键跳转

1. **检测启用状态**：
   ```swift
   let enabled = FIFinderSyncController.isExtensionEnabled
   ```
   - macOS 10.14+ 官方 API（`FinderSync.h` L117）。
   - Apple SDK 明确建议在 **Host App** 切回前台时（`applicationDidBecomeActive`）重新检查，因为用户在系统设置中切换开关后状态同步可能存在短暂延迟。

2. **一键跳转系统设置**：
   ```swift
   // 首选：官方 API（macOS 10.14+）
   FIFinderSyncController.showExtensionManagementInterface()
   ```
   - 兜底方案（针对 macOS 15+ 某些版本 `showExtensionManagementInterface()` 定位不够精准的情况）：可使用 `NSWorkspace.shared.open` 打开 `x-apple.systempreferences:com.apple.LoginItems-Settings.extension`。

### 5.3 常见不生效与排障坑点

1. **首次安装默认关闭且需先启动 Host App**：Launch Services 通常在 **Host App** 首次运行后才注册内嵌的 `.appex`，且系统默认不自动勾选启用，因此 **Host App** 首次引导（Onboarding）必须内置状态检测与一键跳转卡片。
2. **多副本冲突（高频开发/升级坑）**：若磁盘上同时存在 `/Applications`、下载目录、挂载的 `.dmg` 或 Xcode `DerivedData` 中的旧版 App 副本，`pkd` 可能注册或锁定错误路径的 `.appex`，导致新版本菜单不更新或不生效。排障时可通过 `pluginkit -m -v -i <extension-bundle-id>` 检查实际生效路径。
3. **升级或切换开关后 Finder 缓存未刷新**：重新安装或通过 `pluginkit -e use -i <extension-bundle-id>` 启用后，Finder 进程有时不会立即加载新扩展，需要重启 Finder（`killall Finder` 或按住 Option 右键 Dock 栏 Finder 选择「重新开启」）。
4. **签名 / Sandbox / Entitlements 不一致**：扩展缺少 `com.apple.security.app-sandbox = true`、与 **Host App** 签名证书/Team ID 不匹配或 App Group 配置错误，会导致 `pkd` 静默拒绝加载（可在 `Console.app` 过滤进程 `pkd` 定位具体错误）。

---

## 参考来源（Primary Sources）

1. Apple macOS SDK 头文件（本地实测验证）：`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk/System/Library/Frameworks/FinderSync.framework/Headers/FinderSync.h`（Copyright 2014–2026 Apple Inc.）
2. Apple Developer Documentation — [FinderSync Framework](https://developer.apple.com/documentation/findersync)
3. Apple Developer Documentation — [FIFinderSyncController](https://developer.apple.com/documentation/findersync/fifindersynccontroller)（含 `directoryURLs`、`targetedURL()`、`selectedItemURLs()`、`isExtensionEnabled`、`showExtensionManagementInterface()`）
4. Apple Developer Documentation — [FIFinderSyncProtocol](https://developer.apple.com/documentation/findersync/fifindersyncprotocol) & [FIMenuKind](https://developer.apple.com/documentation/findersync/fimenukind)
5. Apple Developer Archive — [App Extension Programming Guide: Finder Sync](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Finder.html)
6. Apple Developer Technical Note — [TN3113: Testing and Debugging XPC Code](https://developer.apple.com/documentation/technotes/tn3113-testing-and-debugging-xpc-code)
7. Apple Developer Forums — Quinn “The Eskimo!” 关于 App Groups、Entitlements 验证与沙盒扩展/非沙盒主应用通信讨论（`developer.apple.com/forums`）
8. macOS 15 Sequoia Finder Sync Extension 开关变更与 15.2 恢复记录（Michael Tsai 博客汇总 & AppTyrant 实测记录）
