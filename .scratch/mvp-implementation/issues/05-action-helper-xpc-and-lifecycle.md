# 05. 实现 Action Helper 按需常驻进程（SMAppService.agent + XPC Mach Service）

Status: resolved
Blocked by: 01, 04
Spec: [spec.md](../../finder-context-menu/spec.md)
ADR: [0001-lightweight-process-and-ipc-architecture.md](../../../docs/adr/0001-lightweight-process-and-ipc-architecture.md)

## Goal

实现非沙盒无头可执行程序 **Action Helper**，由 `launchd` 通过 `SMAppService.agent` 按需拉起，暴露 `<AppGroupID>.action-helper` XPC Mach Service 执行来自 **Finder Extension** 的动作请求，并在空闲 ~30 秒后自动退出至 0 MB 内存。

## Scope

1. **XPC Mach Service 监听与连接管理**
   - 启动 `NSXPCListener(machServiceName: RightlyConstants.xpcMachServiceName)`，严格校验导出接口 `ActionHelperXPCProtocol`。
   - 接收 `ActionExecutionRequest`（JSON 序列化载荷），委托 `RightlyCore.ActionExecutor` 在非沙盒上下文并发安全地执行（新建文件、在终端打开、用指定 App 打开、Shell / AppleScript **Custom Action**），并回传 `ActionExecutionResult`。
   - 实现 `ping(reply:)` 返回当前 **Action Helper** 的 `CFBundleShortVersionString`、`CFBundleVersion` 与 `ProcessInfo.processInfo.processIdentifier`，供 **Host App** 诊断与升级后一致性校验。
2. **真实系统环境适配器（`LiveSystemEnvironment`）**
   - 基于 `NSWorkspace.shared` 实现 LaunchServices 动态查找（`urlForApplication(withBundleIdentifier:)`）、批量打开（`open(_:withApplicationAt:configuration:)`）与新建文件后选中（`activateFileViewerSelecting(_:)`）。
   - 基于 `NSPasteboard.general` 实现剪贴板写入（供 **Custom Action** `clipboard` 输出模式使用）。
   - 基于 `UNUserNotificationCenter` 实现轻量非阻塞系统通知（执行失败、应用缺失、脚本 `notify` 输出模式），且不提前索要通知权限之外的敏感权限。
3. **空闲自动退出（Idle Exit to 0 MB）**
   - 维护活跃请求计数（配合 `os_transaction` 或等价事务追踪），当活跃请求归零后启动 ~30 秒空闲定时器；期间若有新请求到达则取消定时器；超时无新请求时平稳调用 `exit(0)` 释放至 0 MB。
   - 确认嵌入的 LaunchAgent plist 仅配置 `MachServices` 与 `BundleProgram`，**禁止配置 `RunAtLoad = true`**。

## Acceptance Criteria

- [x] **Action Helper** 独立编译为非沙盒无头二进制（不导入 SwiftUI，不拉起 Dock 图标或主窗口）。
- [ ] 可通过 XPC 接收多选大参数载荷（例如数百个文件路径）并完成真实文件创建、终端/App 拉起及 **Custom Action** 执行。
- [x] `ping` 接口正确返回版本与 PID。
- [x] 所有在途请求完成后约 30 秒内进程自动退出，空闲内存为 0 MB；空闲期间有新 XPC 请求时由 `launchd` 自动按需冷启动。

## Verification

- 编译 `RightlyActionHelper` 目标并检查嵌入的 LaunchAgent plist（确认无 `RunAtLoad`、`MachServices` 名称与 `RightlyConstants` 一致）。
- 编写或运行针对空闲退出计时器与请求计数器的单元测试，并验证本地 XPC 环回调用（或 `Rightly.app` 集成冒烟）正常响应与自动退出。

## Answer

- 实现提交 `d4fd234`。无界面、非沙盒的 Action Helper 通过共享 XPC 协议调用 `ActionExecutor`。`ping` 返回版本、构建号与 PID。请求计数归零后启动 30 秒空闲计时，超时退出。
- 集成分支运行 `swift test --package-path Packages/RightlyCore`，29 个测试全部通过。实现环境的未签名 Universal 构建包含 `arm64` 和 `x86_64`。LaunchAgent plist 通过 `plutil -lint`，无 `RunAtLoad`，Mach Service 名称与 `RightlyConstants.xpcMachServiceName` 一致。
- 实现环境通过签名的本地 `launchd` 冒烟测试。符合签名要求的 Host 和 Finder 客户端连接成功，同一签名团队下无关标识符的客户端及 ad hoc 签名客户端被拒绝。Custom Action 收到 500 个路径参数，`ping` 返回版本与 PID，Helper 空闲 30.30 秒后退出，下一次请求冷启动并返回不同 PID。
- 发布冒烟仍需验证正式签名应用的 `SMAppService` 注册、Finder Extension 沙盒内连接、实际通知送达，以及经 Finder XPC 完成的文件创建和终端/App 拉起。集成分支的执行器测试已覆盖真实文件创建及终端/App 打开所用参数。
