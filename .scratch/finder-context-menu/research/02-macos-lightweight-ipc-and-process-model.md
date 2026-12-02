# 非沙盒 Host/Helper 与沙盒 Finder Extension 轻量进程与 IPC 架构调研

> 适用目标：macOS 14+（Sonoma 及以上），Developer ID 签名 + Notarized DMG 分发的非沙盒 **Host App**，内置沙盒化 **Finder Extension**（FinderSync）。

---

## 执行摘要

在「足够轻量、毫秒级右键菜单渲染、零重型常驻进程」的目标下，推荐采用**读写分离、按需拉起**的双通道架构：

1. **配置读取与热同步（右键弹出路径）**：使用 **App Group 共享容器内的原子替换配置文件（JSON / Binary PropertyList）+ Finder Extension 内存缓存 + Darwin Notification（`<AppGroupID>.configDidChange`）**。右键弹出 `menu(for:)` 时完全在内存中过滤 **Selection Context** 并构建 `NSMenu`，零磁盘 I/O、零跨进程阻塞（< 1 ms）。
2. **动作派发（点击执行路径）**：首选 **`SMAppService.agent(plistName:)` 注册的极简无 GUI LaunchAgent（Helper）+ App Group 命名空间 XPC Mach Service（`NSXPCConnection`）**。不设 `RunAtLoad`，由 `launchd` 按需毫秒级冷启动，配合 `EnableTransactions` / 空闲计时器在无任务时自动退出，实现**空闲 0 MB 常驻内存**与原生大参数传递；且 Mach Service 名称以 `<AppGroupID>.` 为前缀即可原生穿透 App Sandbox，无需临时例外权限。
3. **Host App 定位**：纯按需打开的配置与管理界面（编辑 **Menu Layout**、**Custom Action** 与 **File Template**），平时完全关闭，不常驻菜单栏。

---

## 1. App Group 命名规则与 Provisioning Profile 要求（Developer ID 直装）

### 1.1 两种 App Group 命名格式对比

在 macOS 上，`com.apple.security.application-groups` entitlement 支持两种命名风格，两者在签名与 Provisioning Profile 要求上存在本质区别（参见 Apple 官方文档 *App Groups Entitlement* 与 Apple DTS 工程师 Quinn "The Eskimo!" 的专题贴 *App Groups: macOS vs iOS: Working Towards Harmony*）：

| 维度 | macOS-style（团队前缀） | iOS-style（`group.` 前缀） |
| :--- | :--- | :--- |
| **格式示例** | `$(TeamIdentifierPrefix)com.wayfinder.shared`（展开为 `<TeamID>.com.wayfinder.shared`） | `group.com.wayfinder.shared` |
| **Apple Developer Portal 注册** | 历史上无需注册，系统直接比对二进制签名中的 Team ID | **必须**在 Developer Portal 注册 App Group 并绑定至 App ID |
| **Provisioning Profile 要求** | 历史上无需 `embedded.provisionprofile`（非受限 entitlement）；但现代 Xcode 与 macOS 15+ 趋向统一由 Profile 校验 | **必须**在 **Host App** 与 **Finder Extension** 中各自嵌入 Developer ID Distribution Provisioning Profile（`Contents/embedded.provisionprofile`） |
| **官方当前建议（2025 年 2 月后）** | 仅建议已上线存量 macOS 应用继续沿用（因两种容器间无自动数据迁移机制） | **新项目官方统一推荐**，与 iOS/iPadOS/macOS 生态完全一致，避免 TCC 容器访问弹窗与签名冲突 |

### 1.2 沙盒 Finder Extension 与非沙盒 Host/Helper 互通要点

- **共享容器路径**：通过 `FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:)` 获取，落盘在 `~/Library/Group Containers/<AppGroupID>/`。
- **非沙盒进程也应声明 App Group**：虽然非沙盒 **Host App** 或 Helper 在传统文件系统权限下能直接访问 `~/Library/Group Containers/`，但从 macOS 14/15 起，系统 TCC（Transparency, Consent, and Control）加强了对 App Group 容器的归属校验——若非沙盒二进制未在 `.entitlements` 中声明相同的 `com.apple.security.application-groups`（并具备一致的 Team ID 签名），访问共享容器时可能触发 *"App would like to access data from other apps"* 的 TCC 弹窗或权限错误。
- **实操建议**：Wayfinder 作为全新 macOS 14+ Developer ID 项目，建议统一采用 **iOS-style（`group.<reverse-dns>`）** 并在 Developer Portal 为 **Host App**、**Finder Extension**、**Helper** 配置 Developer ID Provisioning Profile；若未来需要支持开源社区无 Apple Developer 账号的本地自编译构建，可通过 Xcode `.xcconfig` 在 Debug/Local 模式下切换至 `$(TeamIdentifierPrefix)` 风格。

---

## 2. 配置读取与热同步（菜单弹出路径）

Finder 弹出右键菜单时会同步调用 **Finder Extension** 的 `FIFinderSync.menu(for:)`。该路径对延迟极其敏感，必须保证毫秒级返回且绝不阻塞主线程。

### 2.1 三种同步方案对比

| 方案 | 弹出延迟 | 数据结构适配 | 热同步可靠性 | 沙盒/非沙盒坑点 | 结论 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **App Group 配置文件 + 内存缓存 + Darwin Notification** | **< 1 ms**（纯内存读取） | 极佳：原生支持树状 **Menu Layout**、**Selection Context** 规则与 **File Template** 元数据 | 极高：原子写入 + 进程间信号触发异步重载 | 无路径分歧；注意不要只用 `DispatchSource` 监听单文件 vnode | **强烈推荐** |
| **`UserDefaults(suiteName:)`** | 低（`cfprefsd` 缓存），但首次或跨进程刷新有同步开销 | 较差：扁平 KV 结构，存复杂树状配置仍需手动编码为 `Data` | 一般：依赖 `cfprefsd` 异步同步，无跨进程推送回调，需轮询或配合通知 | **高危坑点**：非沙盒进程传入自定义 `suiteName` 默认写 `~/Library/Preferences/<suite>.plist`，而沙盒进程写 `~/Library/Group Containers/<AppGroupID>/Library/Preferences/<AppGroupID>.plist`；必须确保 `suiteName` 精确等于已授权 App Group ID 且双方均带 entitlement | 不推荐作为主配置载体 |
| **每次右键 IPC 查询** | 高（进程唤醒 + 序列化往返，冷启动时可达数十至数百 ms） | 一般 | 实时 | 若执行端繁忙或崩溃，直接导致 Finder 右键菜单卡顿或超时丢失 | **明确否决** |

### 2.2 推荐配置同步实现细节

1. **写入端（Host App）**：
   - 将 **Menu Layout** 序列化为紧凑的 JSON 或 Binary PropertyList（后者在 Foundation 中解码更快），写入共享容器内的 `config/menu-layout.json`。
   - **必须使用原子写入**（`Data.write(to: url, options: .atomic)`），防止 **Finder Extension** 读到写了一半的损坏文件。
   - 写入成功后，通过 `CFNotificationCenterGetDarwinNotifyCenter()`（或 `<notify.h>` 的 `notify_post`）发送轻量级 Darwin 通知，名称采用 `<AppGroupID>.configDidChange`（无 payload，符合沙盒规则）。
2. **读取端（Finder Extension）**：
   - 进程初始化时将配置文件加载并解码为不可变内存快照（struct 树）。
   - 注册 Darwin Notification 监听；收到变更信号后在后台队列重新读取文件并原子替换内存快照（同时比对文件内容 hash 或 `mtime` 防抖）。
   - **避坑提示**：若使用 `DispatchSource.makeFileSystemObjectSource` 监听配置文件，因 `.atomic` 写入本质是写临时文件再 `rename()` 覆盖，原文件 vnode 会收到 `.delete`/`.rename` 事件而失效；因此**首选 Darwin Notification**，若辅以文件系统监听则应监听**父目录**而非单个文件。

---

## 3. 动作派发 IPC（Finder Extension → 非沙盒执行者）

用户点击某个 **Menu Item** 后，**Finder Extension** 需要将 `actionID` 及当前 **Selection Context**（目标目录 URL、多选文件 URL 列表等）发送给非沙盒执行者，以完成 Shell/AppleScript 执行、任意路径新建文件或唤起外部终端/IDE。

### 3.1 方案 A：`SMAppService` LaunchAgent + XPC Mach Service（`NSXPCConnection`）

- **工作原理**：
  - 将一个极简、无 GUI 依赖（不链接 AppKit/SwiftUI，仅依赖 Foundation）的 Swift Helper 可执行文件打包进 `Wayfinder.app/Contents/MacOS/WayfinderHelper`，并在 `Contents/Library/LaunchAgents/<label>.plist` 中通过 **`BundleProgram`** 指向该可执行文件。
  - 在 plist 中声明 `MachServices`，**不设置 `RunAtLoad = true`**，并配置 `EnableTransactions = true`（以及 `LimitLoadToSessionType = Aqua`，确保运行在用户图形会话中，可调用 `NSWorkspace` 启动外部应用及触发 Automation TCC 授权）。
  - **Host App** 首次引导时调用 `SMAppService.agent(plistName:).register()` 完成注册。
  - 用户点击右键 **Menu Item** 时，**Finder Extension** 通过 `NSXPCConnection(machServiceName:options:)` 连接，`launchd` 捕获 Mach 消息并**按需冷启动** Helper；任务执行期间由 XPC 自动事务或手动 `xpc_transaction_begin()` / `xpc_transaction_end()` 保活，任务结束空闲后由 `launchd` 回收或 Helper 自行 `exit(0)`。
- **沙盒穿透（关键能力）**：
  - 根据 Apple 官方 *App Groups Entitlement* 文档，同属一个 App Group 的沙盒进程与非沙盒进程之间，只要 Mach Service 名称遵循 **`<AppGroupID>.<unique-name>`**（例如 `group.com.wayfinder.shared.executor`），App Sandbox 会**自动放行 `mach-lookup` 与 `mach-register`**，**无需**添加 `com.apple.security.temporary-exception.mach-lookup.global-name`。
  - （补充：在 Developer ID 非上架场景下，`com.apple.security.temporary-exception.mach-lookup.global-name` 同样在技术上可用，但优先使用 App Group 前缀命名更规范、权限面最小。）
- **性能与资源**：
  - **冷启动延迟**：无 GUI 的纯 Swift/Foundation 二进制由 `launchd` 拉起通常仅 **~10–30 ms**，用户完全无感；连续操作时进程尚在空闲窗口内，延迟 < 1 ms。
  - **空闲内存**：**0 MB**（空闲即退出）。
  - **大参数传递**：XPC 原生支持二进制编码与大块数据传输，一次传递数百上千个文件路径毫无压力，无长度限制。
- **Login Items 通知行为**：
  - 调用 `SMAppService.agent(plistName:).register()` 后，macOS 背景任务管理（BTM）会弹出系统通知 **「已添加后台项目（Background Items Added）」**，并在「系统设置 → 通用 → 登录项与扩展 → 允许在后台运行」中显示 Wayfinder。
  - 若用户在系统设置中手动关闭该开关，后续 XPC 连接会失败（`NSCocoaErrorDomain` / `No such process`）；需通过 `service.status` 检测状态并在 **Host App** 中给出清晰恢复引导。

### 3.2 方案 B：常驻极简菜单栏 Host App + `DistributedNotificationCenter` / XPC / Unix Domain Socket

- **常驻内存与生命周期硬伤**：
  - 即便采用 `LSUIElement = true` 的极简菜单栏 **Host App**，加载 AppKit/SwiftUI 运行时后常驻内存通常也在 **25–50 MB**，且用户一旦退出菜单栏图标，所有需要非沙盒能力的右键 **Action** 都会直接失效（无法按需拉起）。
- **各 IPC 通道在沙盒下的局限**：
  - **XPC Mach Service**：非 `launchd` 托管的普通 GUI **Host App** 不能通过 `MachServices` 实现按需拉起，也无法直接注册受沙盒认可的全局静态 Mach 服务名。
  - **`DistributedNotificationCenter`**：Apple App Sandbox 明确限制——**沙盒进程发送分布式通知时 `userInfo` 必须为 `nil`**（传字典会被系统拦截或丢弃）。因此它只能作为空信号使用，实际参数仍需写进 App Group 临时文件；且它延迟无界、无法唤醒未运行的进程。
  - **Unix Domain Socket**：App Group 允许在共享容器内创建 Unix Domain Socket，但 macOS `sockaddr_un.sun_path` 存在 **104 字节硬上限**，而 `~/Library/Group Containers/<AppGroupID>/...` 在较长用户名下极易逼近或超过该限制；且同样要求服务端常驻监听。

### 3.3 方案 C：Custom URL Scheme（`NSWorkspace.shared.open`）唤起 Host App

- **工作原理**：
  - **Host App** 在 `Info.plist` 注册自定义 URL Scheme（如 `wayfinder://`）。
  - **Finder Extension** 点击菜单后调用 `NSWorkspace.shared.open(_:configuration:)`，并设置 `NSWorkspace.OpenConfiguration.activates = false` 尽量避免抢占 Finder 焦点。
- **优点**：
  - 无需注册 `SMAppService`，**完全不触发** Login Items /「已添加后台项目」系统通知。
  - 沙盒 **Finder Extension** 原生允许调用 `NSWorkspace.shared.open`，无需额外 entitlement。
  - 平时 **Host App** 可完全退出（空闲 0 MB 内存）。
- **显著缺陷**：
  - **冷启动延迟较高**：每次按需拉起的是完整 GUI **Host App**（需初始化 AppKit/SwiftUI 等），冷启动通常 **150–400 ms**；且容易出现 Dock 图标短暂闪现或焦点切换抖动（即使设置 `activates = false`，在 App 已运行或非 `LSUIElement` 模式下行为仍可能因系统版本而波动）。
  - **大参数传递受限**：URL 长度与转义开销限制了直接传递大量文件路径，必须退化为「先写 App Group 临时请求 JSON，再传 `wayfinder://run?job=<uuid>`」的间接模式。
  - **安全攻击面**：Custom URL Scheme 面向全系统公开，浏览器网页或恶意脚本均可触发 `wayfinder://...`。必须严格禁止通过 URL 直接传入待执行命令，只接受 App Group 内由同团队扩展写入的一次性 Job 文件（或校验调用上下文），否则会引入严重命令注入漏洞。

### 3.4 三种动作派发方案综合对比

| 评估维度 | 方案 A：`SMAppService` LaunchAgent + XPC | 方案 B：常驻菜单栏 Host App + 通知/Socket | 方案 C：Custom URL Scheme 唤起 Host App |
| :--- | :--- | :--- | :--- |
| **沙盒穿透** | **原生支持**（Mach Service 名用 `<AppGroupID>.<suffix>`，免 temporary-exception） | 受限（分布式通知禁 `userInfo`；UDS 受 104B 路径上限；无法静态 Mach 拉起） | 原生支持（`NSWorkspace.shared.open`） |
| **冷启动延迟** | **极快（~10–30 ms，无 GUI Helper）** | 常驻时 < 5 ms；退出后**无法拉起** | 较慢（~150–400 ms，拉起完整 GUI App） |
| **空闲内存占用** | **0 MB**（按需启动，空闲即退） | **25–50 MB+**（必须常驻） | **0 MB**（执行完主动退出） |
| **多选大参数传递** | **原生支持**（XPC 二进制传输，无上限） | 需借道 App Group 临时文件或受 UDS 限制 | 需借道 App Group 临时 Job 文件 |
| **Login Items 通知** | 首次注册触发一次「已添加后台项目」 | 若设开机自启也会触发 | **无任何 Login Items 通知** |
| **安全性与可靠性** | **最高**（双向回执、可校验对端 audit token / 签名 Team ID） | 中等（无回执或易受进程退出影响） | 中等（URL Scheme 全局可调，需防外部注入） |

---

## 4. 结论与推荐架构组合

### 4.1 推荐架构（首选）

为同时满足「毫秒级右键菜单」、「零重型常驻进程」、「可靠执行高权限 **Custom Action** 与多选文件操作」三大目标，推荐如下架构：

```text
┌─────────────────────────────────────────────────────────────────────────┐
│ Host App (非沙盒, 纯按需打开, 不常驻)                                      │
│  - 编辑 Menu Layout / Custom Action / File Template                      │
│  - 原子写入 App Group 配置文件 + 发送 Darwin Notification                 │
│  - 首次引导：开启 Finder Extension + SMAppService.agent.register()        │
└───────────────────────────────┬─────────────────────────────────────────┘
                                │ 写入 menu-layout.json (.atomic)
                                │ + notify_post("<AppGroupID>.configDidChange")
                                ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ App Group 共享容器 (~/Library/Group Containers/<AppGroupID>/)            │
│  - config/menu-layout.json                                               │
│  - templates/ (File Templates)                                           │
└───────────────▲─────────────────────────────────────────────────────────┘
                │ 启动加载 + 收到 Darwin 通知异步刷新内存快照
                │ （右键弹出 menu(for:) 纯内存过滤，0 I/O，0 IPC，< 1 ms）
┌───────────────┴─────────────────────────────────────────────────────────┐
│ Finder Extension (沙盒, FinderSync)                                       │
│  - 仅负责渲染右键菜单与捕获 Selection Context                              │
└───────────────┬─────────────────────────────────────────────────────────┘
                │ 点击 Menu Item → NSXPCConnection("<AppGroupID>.executor")
                │ （App Group 命名空间原生穿透沙盒，支持大参数与执行结果回执）
                ▼
┌─────────────────────────────────────────────────────────────────────────┐
│ WayfinderHelper (非沙盒, SMAppService LaunchAgent, 无 GUI 依赖)           │
│  - BundleProgram: Contents/MacOS/WayfinderHelper                         │
│  - 无 RunAtLoad，由 launchd 按需拉起 (~10–30 ms)                          │
│  - EnableTransactions + 空闲退出（平时 0 MB 内存）                         │
│  - 执行 Shell / AppleScript / 新建文件 / 唤起外部终端与 IDE                 │
└─────────────────────────────────────────────────────────────────────────┘
```

### 4.2 备选折中方案（若强要求零 Login Items 通知）

如果产品体验上将「绝对不弹出系统 *已添加后台项目* 通知」置于最高优先级，可退回 **方案 C（Custom URL Scheme + App Group 临时 Job 文件）**：
- **Finder Extension** 将 `{actionID, targetURL, selectedURLs}` 写入 App Group 内的 `jobs/<uuid>.json`，再调用 `NSWorkspace.shared.open("wayfinder://exec?job=<uuid>", configuration:)`（`activates = false`）。
- **Host App** 以 `NSApplication.ActivationPolicy.accessory`（或后台无窗模式）静默启动执行，完成后退出。
- **代价**：冷启动延迟增加一个量级，且无法获得 XPC 原生双向同步/异步回执与对端 audit token 强校验。

### 4.3 落地关键注意事项

1. **XPC 服务端安全校验**：尽管 Mach Service 位于 App Group 命名空间，Helper 的 `NSXPCListenerDelegate.listener(_:shouldAcceptNewConnection:)` 仍应通过 `audit_token`（私有或 `SecCodeCopyGuestWithAttributes`）校验调用方代码签名属于同一 Team ID 且为合法的 **Finder Extension** / **Host App**，防止非沙盒恶意进程冒充调用执行任意 Shell。
2. **Helper 空闲退出策略**：在 `launchd.plist` 中设置 `EnableTransactions = true` 且**不设 `RunAtLoad`**；在执行异步子进程（如用户自定义 Shell 脚本）前后成对调用 `xpc_transaction_begin()` / `xpc_transaction_end()`，并可附加 30 秒空闲定时器主动 `exit(0)`，确保内存迅速归零且不误杀长耗时脚本。
3. **TCC 权限归属清晰**：Helper 作为独立可执行文件执行 AppleScript / Automation 或访问受保护目录（桌面/文稿/下载）时，macOS TCC 弹窗可能显示 Helper 的名称；建议将 `AssociatedBundleIdentifiers` 指向主 **Host App**（或在 Helper Info.plist 中配置规范的 `CFBundleDisplayName` 与图标），确保权限弹窗对用户清晰可信。
4. **SMAppService 状态兜底**：当用户在系统设置中禁用了后台项，**Finder Extension** 发起 XPC 连接失败时，应捕获 `invalidationHandler` 错误，通过轻量方式提示用户打开 **Host App** 重新启用（或直接跳转 `SMAppService.openSystemSettingsLoginItems()`）。
5. **Provisioning Profile 自动化**：Developer ID 打包与公证（Notarization）流程中，确保 **Host App**、**Finder Extension**、Helper 均使用同一 Team ID 签名，且嵌入授权了相同 `com.apple.security.application-groups` 的 Developer ID Provisioning Profile，避免在 macOS 14/15 真机上出现 `client is not entitled` 或 TCC 弹窗循环。

---

## 5. 参考来源（Primary Sources）

1. Apple Developer Documentation — *App Groups Entitlement (`com.apple.security.application-groups`)*（明确说明 App Group 容器、Mach IPC `<group identifier>.<unique name>` 命名规则与 UNIX Domain Socket 约束）：
   https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups
2. Apple Developer Documentation — *SMAppService*（`SMAppService.agent(plistName:)` 注册、状态管理与 Login Items 系统集成）：
   https://developer.apple.com/documentation/servicemanagement/smappservice
3. Apple Developer Documentation — *Updating helper executables from earlier versions of macOS*（`Contents/Library/LaunchAgents/` 与 `BundleProgram` 打包规范）：
   https://developer.apple.com/documentation/servicemanagement/updating-helper-executables-from-earlier-versions-of-macos
4. Apple Developer Documentation — *NSXPCConnection* & *xpc_transaction_begin*（Mach Service 连接与按需启停事务管理）：
   https://developer.apple.com/documentation/foundation/nsxpcconnection
   https://developer.apple.com/documentation/xpc/1505832-xpc_transaction_begin
5. Apple Developer Documentation — *NSWorkspace.OpenConfiguration*（`activates` 属性控制 URL Scheme 后台唤起）：
   https://developer.apple.com/documentation/appkit/nsworkspace/openconfiguration
6. Apple Developer Documentation — *App Sandbox Temporary Exception Entitlements (`com.apple.security.temporary-exception.mach-lookup.global-name`)*：
   https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.temporary-exception.mach-lookup.global-name
7. Apple Developer Forums (Quinn "The Eskimo!", Apple DTS) — *App Groups: macOS vs iOS: Working Towards Harmony*（macOS-style `<TeamID>.` vs iOS-style `group.` 命名演进、Provisioning Profile 校验与新项目建议）：
   https://developer.apple.com/forums/tags/app-groups
