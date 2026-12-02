# 敲定运行时进程架构、权限引导与性能预算

Type: grilling
Status: resolved
Blocked by: 01, 02

## Question

基于 [调研 FinderSync Extension 在 macOS 14+ 的能力边界、沙盒限制与性能特征](01-findersync-capabilities-and-limits.md) 和 [调研非沙盒 Host/Helper 与沙盒 FinderSync 之间的轻量进程与 IPC 架构](02-macos-lightweight-ipc-and-process-model.md) 的事实结论，做出最终架构决策：

1. **进程与驻留形态**：采用纯按需冷启动的 Helper（无常驻主进程），还是极简菜单栏常驻 **Host App**（支持一键隐藏菜单栏图标）？
2. **IPC 与配置同步方案**：敲定配置读取、热更新与动作派发的具体技术路线（如需记录架构权衡，沉淀为 ADR）。
3. **性能与体积硬指标**：设定安装包体积、空闲常驻内存、Finder 右键弹出 P95 延迟、动作触发延迟的量化验收预算。
4. **首次引导（Onboarding）与目录监控范围**：确定如何引导用户开启 **Finder Extension** 与必要权限，以及默认监控本地磁盘 / 外接卷 / 网络卷的策略。

## Answer

完整架构权衡已同步沉淀至 [ADR 0001](../../../docs/adr/0001-lightweight-process-and-ipc-architecture.md)，并已在 [GLOSSARY.md](../../../GLOSSARY.md) 中正式引入 **Action Helper** 术语。

### 1. 进程与驻留形态（三进程轻量分工，无常驻主进程）

- **Host App**（非沙盒）：仅用于配置、菜单编辑、引导与诊断；关闭窗口即完全退出（平时 **0 MB**，不占菜单栏图标）。
- **Finder Extension**（沙盒，由 Finder 系统托管）：极薄 UI Proxy，仅做纯内存菜单构造与剪贴板写入。
- **Action Helper**（非沙盒无 GUI LaunchAgent，通过 `SMAppService.agent` 注册，不设 `RunAtLoad`）：仅在点击需非沙盒执行的动作时由 `launchd` 按需冷启动（~10–30 ms），空闲（如 30 秒无新任务）自动退出归零（**0 MB**）。接受首次注册时的一次性系统「已添加后台项目」通知。

### 2. 配置同步与动作派发 IPC 路线（双通道读写分离）

- **签名与 App Group**：三目标统一使用 `group.<reverse-dns>` App Group 与嵌入的 Developer ID Provisioning Profile。
- **配置读取（右键弹出路径）**：**Host App** 原子写入 App Group 共享容器内配置文件 + 发送 `<AppGroupID>.configDidChange` Darwin Notification；**Finder Extension** 维护内存快照并异步刷新，`menu(for:)` 100% 纯内存执行（零 I/O、零 IPC）。
- **动作派发（点击执行路径）**：剪贴板动作（复制路径/文件名）在 **Finder Extension** 内直出（0 IPC）；其余动作通过 `<AppGroupID>.<suffix>` XPC Mach Service（`NSXPCConnection`）发往 **Action Helper**（原生穿透沙盒，无需 `temporary-exception`）。

### 3. 性能与体积硬性验收预算（Apple Silicon / macOS 14+ 基准）

- **安装包体积**：Notarized DMG ≤ **10 MB**。
- **空闲常驻内存**：**Host App** 退出后 **0 MB**，**Action Helper** 空闲后 **0 MB**；**Finder Extension** Dirty Memory ≤ **25 MB**（目标 ≤ 15 MB）。
- **右键菜单弹出延迟（`menu(for:)`）**：P95 ≤ **5 ms**（目标 < 1 ms）。
- **动作触发延迟**：剪贴板类 ≤ **5 ms**；经 XPC 冷启动 **Action Helper** 至开始执行/唤起目标 App 的 P95 ≤ **80 ms**。

### 4. 目录监控范围（`directoryURLs`）

- **默认开启**：根卷 `/` + 动态监听挂载事件纳入**本地外接磁盘/DMG** + 本地云盘目录（iCloud Drive / `~/Library/CloudStorage`）。
- **网络卷（SMB / NFS / AFP）**：默认关闭，在设置页提供一键开关「在网络卷中启用」。
- **硬性禁令**：全工程严禁实现 `requestBadgeIdentifier(for:)`。

### 5. 首次引导（Onboarding）、最小权限与内建排障

- **极简引导**：
  1. 若从只读 DMG 或 `Downloads` 运行，顶部温和提示拖入 `/Applications`（不锁死界面）。
  2. 两步就绪卡片：**Action Helper** 自动注册并检测状态 + **Finder Extension**（`FIFinderSyncController.isExtensionEnabled` + `applicationDidBecomeActive` 刷新 + `showExtensionManagementInterface()` 跳转与 macOS 14/15 路径提示，含 15.0/15.1 已知开关 Bug 说明）。
  3. 全部就绪后自动收起，明确提示「可随时关闭本窗口，右键菜单持续生效」。
- **最小权限策略**：绝不主动索要 Full Disk Access；系统通知权限在引导完成或首次报错需通知时再请求（拒绝后静默降级）；受保护目录与 Automation 权限全部由系统 TCC 在实际执行动作时按需触发。
- **内建状态与排障（设置页）**：实时健康状态指示（Extension + Helper）、一键重启 Finder、多副本冲突检测与清理提示。
