# 04. 实现 ActionExecutor 动作执行引擎与 XPC 协议契约（Seam 2）

Status: resolved
Blocked by: 02
Spec: [spec.md](../../finder-context-menu/spec.md)
Decisions: [03-mvp-action-catalog-and-context-rules.md](../../finder-context-menu/issues/03-mvp-action-catalog-and-context-rules.md), [06-custom-actions-and-new-file-templates.md](../../finder-context-menu/issues/06-custom-actions-and-new-file-templates.md), [10-terminal-and-editor-discovery-adapters.md](../../finder-context-menu/issues/10-terminal-and-editor-discovery-adapters.md)

## Goal

在 `RightlyCore` 中实现统一的 `ActionExecutor` 执行引擎与跨进程 XPC 请求/响应契约，使 **Action Helper** 与 **Host App** 内联测试器共用完全一致的执行语义，并配齐 Seam 2 单元测试（真实临时文件系统 + 真实子进程 + 仅替身 `SystemEnvironment`）。

## Scope

1. **XPC 协议与请求/响应契约**
   - 定义 `ActionHelperXPCProtocol`（`@objc` 协议，供 **Finder Extension** / **Host App** 与 **Action Helper** 通信）以及 `Codable` 载荷 `ActionExecutionRequest`（动作快照或 ID、容器目录、`selectedURLs`、可选模板路径）与 `ActionExecutionResult`（成功状态、错误信息、`exitCode`、`durationMs`、`stdout`、`stderr`、`timedOut`）。
   - 定义 `ping(reply:)` 健康检查接口契约（返回版本号与 PID）。
2. **5 项 Built-in Action 执行逻辑**
   - **New File**：解析目标目录（空白处 → 当前目录；单文件 → 该文件父目录），使用 `FileManager.copyItem` 从 `Templates/` 原样拷贝真实文件；重名按 macOS 习惯自动递增（`Name 2.ext`、`Name 3.ext`）；成功后调用 `SystemEnvironment.activateFileViewerSelecting([createdURL])`；遇到只读目录（如 `/System`、只读 DMG）或模板缺失时发非阻塞系统通知并返回结构化错误。
   - **Copy Path**：格式化选中项或当前目录的 POSIX 路径，支持 `shellEscape` 开关（默认 `false`），多选用 `\n` 拼接后写入剪贴板（同步提供纯计算函数供 **Finder Extension** 零 IPC 直接调用）。
   - **Copy Filename**：提取含扩展名的文件名，多选用 `\n` 拼接后写入剪贴板（同上供 **Finder Extension** 零 IPC 直接调用）。
   - **Open in Terminal**：解析目标目录（空白处 → 当前目录；单文件夹 → 该文件夹；单文件 → 父目录）；按 `bundleIdentifier` 优先、`lastKnownPath` 兜底解析应用路径；优先调用无 TCC 弹窗的 `SystemEnvironment.open(urls:withApplicationAt:)`，并为需要专用目录参数的终端（如 `cmux`）预留适配器分发逻辑；应用缺失时发非阻塞系统通知。
   - **Open With App**：通过 `bundleIdentifier` + `lastKnownPath` 解析目标 `.app`，将所有目标 URL 一次性批量传给 `SystemEnvironment.open(urls:withApplicationAt:)`；应用缺失时发非阻塞系统通知。
3. **Custom Action 执行器（Shell & AppleScript）**
   - 支持 Shell（默认 `/bin/zsh`，可自定义解释器）与 AppleScript（`/usr/bin/osascript`）。
   - **零占位符注入传参**：设置 `cwd` 为容器目录；选中路径作为位置参数（`"$@"` / `on run argv`）；注入环境变量 `RIGHTLY_DIR`、`RIGHTLY_FIRST_PATH`、`RIGHTLY_PATHS`（`\n` 分隔）、`RIGHTLY_COUNT`；每次点击始终单次批量调用。
   - 默认在 `PATH` 前置 `/opt/homebrew/bin:/usr/local/bin:~/.local/bin`；支持 per-action `-l` 登录 Shell 开关（默认 `false`）。
   - **进程组超时终止**：默认 30 秒超时（可配置或禁用），子进程独立进程组（`setpgid`），超时后终止整个进程组防止孤儿/僵尸进程。
   - **3 种输出模式**：`silent`（仅非零退出时通知 stderr 摘要）、`notify`（弹出 stdout 摘要系统通知）、`clipboard`（将 stdout 写入剪贴板）。

## Acceptance Criteria

- [x] `ActionExecutor` 可在 **Action Helper** 与 **Host App** 测试运行器中无差别复用。
- [x] Seam 2 单元测试（真实临时目录 + 真实子进程 + 仅 mock `SystemEnvironment`）覆盖：
  - 模板原样拷贝（含二进制字节一致性）、重名 `Name 2.ext` / `Name 3.ext` 递增、只读目录失败通知、创建后触发 `activateFileViewerSelecting`。
  - Copy Path（普通与 `shellEscape = true`、多选 `\n` 拼接）与 Copy Filename。
  - Open in Terminal（空白/单文件夹/单文件父目录）与 Open With App 批量 URL 传参、Bundle ID 优先解析与缺失应用通知。
  - Shell 与 AppleScript 真实子进程执行：验证 `cwd`、`"$@"` / `on run argv`、`RIGHTLY_*` 环境变量，并包含带空格、引号、`$(whoami)` 等特殊字符的文件名（无命令注入）。
  - `PATH` 注入验证、超时后整个进程组（含子进程）被清理并标记 `timedOut = true`。
  - `silent` / `notify` / `clipboard` 三种输出模式断言。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore --filter ActionExecutorTests`，所有真实 FS 与子进程测试稳定通过且无残留子进程。

## Answer

- 实现提交 `6801128`。`RightlyCore` 提供共享 `ActionExecutor`、Codable 请求与响应以及带 `ping` 的 XPC 协议。执行器支持五项内置动作与 Shell、AppleScript 自定义动作。
- 新建文件通过 `fcopyfile` 从已打开的模板文件描述符复制到目标目录内的暂存文件，再以 `renamex_np` 和 `RENAME_EXCL` 原子发布。目标文件系统必须支持 `RENAME_EXCL`，发布失败时返回结构化错误并通知用户。
- `swift test --package-path Packages/RightlyCore` 在集成分支通过全部 26 个测试，其中 10 个为 `ActionExecutorTests`。应用打开行为通过 `SystemEnvironment` 替身验证。真实终端启动、跨进程 XPC 通信以及 Helper 与 Host App 接入由后续运行时票据验证。
