# 01. 搭建 XcodeGen 三目标工程与 RightlyCore SwiftPM 骨架

Status: resolved
Blocked by: none
Spec: [spec.md](../../finder-context-menu/spec.md)
ADR: [0001-lightweight-process-and-ipc-architecture.md](../../../docs/adr/0001-lightweight-process-and-ipc-architecture.md)

## Goal

建立可重复生成、免手写 `.pbxproj` 的纯原生 Swift 工程骨架：通过本地 SwiftPM 包 `RightlyCore` 承载跨进程共享核心逻辑与单元测试，通过 XcodeGen `project.yml` 声明 **Host App**、**Finder Extension** 与 **Action Helper** 三个目标的构建配置、Entitlements 与嵌入关系。

## Scope

1. **SwiftPM 核心包（`Packages/RightlyCore`）**
   - `Package.swift`（macOS 14+，Swift 5.9+/6）：声明 `RightlyCore` library target 与 `RightlyCoreTests` test target（支持 Swift Testing / XCTest）。
   - `RightlyConstants`：集中定义 App Group ID（`group.<reverse-dns>` 占位及可配置常量）、Darwin Notification 名称（`<AppGroupID>.configDidChange`）、XPC Mach Service 名称（`<AppGroupID>.action-helper`）、三目标 Bundle ID 及 LaunchAgent plist 名称。
2. **XcodeGen 三目标工程（`project.yml`）**
   - **`Rightly`（Host App）**：非沙盒 macOS Application（SwiftUI + AppKit，macOS 14.0+，Universal `arm64 x86_64`），开启 Hardened Runtime，配置 App Group entitlement，链接 `RightlyCore`。
   - **`RightlyFinderExtension`（Finder Extension）**：沙盒 `FIFinderSync` App Extension（纯 AppKit，禁止引入 SwiftUI），开启 App Sandbox + App Group entitlement，嵌入 `Rightly.app/Contents/PlugIns/`，链接 `RightlyCore`。
   - **`RightlyActionHelper`（Action Helper）**：非沙盒无头可执行文件（LaunchAgent），开启 Hardened Runtime + App Group entitlement，嵌入 `Rightly.app/Contents/MacOS/`（或 `Contents/Library/LoginItems/`）并在 `Contents/Library/LaunchAgents/` 嵌入对应的 `SMAppService.agent` plist（声明 `MachServices`，**不设置 `RunAtLoad`**），链接 `RightlyCore`。
3. **Entitlements、Info.plist 与本地开发脚本**
   - 为三个目标分别创建清晰的 `.entitlements` 与 `Info.plist` 文件。
   - 提供轻量 `Makefile`（或 `Scripts/dev.sh`）：封装 `xcodegen generate`、`swift test --package-path Packages/RightlyCore` 以及本地无证书/开发签名的 `xcodebuild` 冒烟编译命令。
   - `.gitignore` 忽略生成的 `.xcodeproj` 与 `.build/` 产物，确保 `project.yml` 为单一工程配置真相源。

## Acceptance Criteria

- [x] `swift test --package-path Packages/RightlyCore` 在本机直接通过（含初始冒烟测试）。
- [x] `xcodegen generate` 无警告生成 `Rightly.xcodeproj`，且三个目标的依赖、嵌入路径、App Group 标识与沙盒开关符合 ADR 0001：
  - **Host App**：`com.apple.security.app-sandbox = false`
  - **Finder Extension**：`com.apple.security.app-sandbox = true`，仅依赖 AppKit / Foundation / FinderSync / `RightlyCore`
  - **Action Helper**：`com.apple.security.app-sandbox = false`，LaunchAgent plist 含 `MachServices` 且不含 `RunAtLoad = true`
- [x] `xcodebuild -project Rightly.xcodeproj -scheme Rightly -configuration Debug CODE_SIGNING_ALLOWED=NO build` 可成功编译三个目标并正确打包嵌入目录结构。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore`。
- 运行 `xcodegen generate` 并执行 `xcodebuild ... build`，检查产出的 `Rightly.app` 内部 `Contents/PlugIns/RightlyFinderExtension.appex` 与 `Contents/Library/LaunchAgents/*.plist` 结构正确。

## Answer

- 实现提交 `7384e44`。`make test` 通过 2 个 RightlyCore 测试，XcodeGen 无警告生成工程，三个目标均通过无签名构建。
- `make smoke` 产出同时包含 `arm64` 与 `x86_64` 的三个二进制。已检查 Finder Extension、Action Helper 和 LaunchAgent plist 的嵌入路径，确认 plist 声明 `MachServices` 且无 `RunAtLoad`。临时签名构建也验证了自定义 App Group 已写入签名权限和元数据。
- Xcode 构建报告未链接 AppIntents.framework 并跳过元数据提取，构建成功。
