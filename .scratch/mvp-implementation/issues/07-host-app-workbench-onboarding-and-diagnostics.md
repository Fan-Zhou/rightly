# 07. 实现 Host App 三栏工作台骨架、极简引导与通用/状态诊断页

Status: resolved
Blocked by: 01, 02, 05
Spec: [spec.md](../../finder-context-menu/spec.md)
Prototype: [07-host-app-ui-prototype.html](../../finder-context-menu/prototypes/07-host-app-ui-prototype.html)
Decisions: [05-runtime-architecture-and-performance-budget.md](../../finder-context-menu/issues/05-runtime-architecture-and-performance-budget.md), [07-settings-and-menu-editor-ux.md](../../finder-context-menu/issues/07-settings-and-menu-editor-ux.md)

## Goal

构建非驻留的 **Host App**（关闭窗口即完全退出至 0 MB，无菜单栏常驻），实现经原型验证的 **方案 A（三栏原生 macOS 工作台）** 外壳、2 步极简首次引导卡片以及「通用与状态」诊断/配置导入导出页面。

## Scope

1. **非驻留应用生命周期**
   - 实现 `NSApplicationDelegate.applicationShouldTerminateAfterLastWindowClosed(_:) -> true`，确保关闭主窗口即彻底退出（0 MB 后台占用），不提供菜单栏图标或驻留模式。
   - 不提前请求 Full Disk Access；所有敏感目录访问或 AppleScript 自动化由 macOS TCC 按需弹窗。
2. **三栏工作台骨架（方案 A）**
   - 左侧精简导航栏：`菜单编排`（Menu Layout）、`新建模板`（File Templates）、`通用与状态`（General & Status），底部固定简洁的「关闭即退出 · 零后台常驻」说明。
   - 标题栏常驻 **Finder Extension** 实时状态胶囊（已启用 / 未启用，点击可跳转系统设置或诊断页）。
   - 顶部非阻塞状态横幅槽位：
     - 从 DMG 或 `~/Downloads` 启动时的温和迁移至 `/Applications` 提示。
     - `ConfigStore` 检测到配置损坏回退时的恢复提示（附损坏备份文件路径）。
     - `ConfigStore` 检测到高版本 `schemaVersion` 时的只读保护提示。
   - 视图切换：`菜单编排` 展示中栏树 + 右栏常驻 Inspector（Ticket 08 实现）；`新建模板`（Ticket 09 实现）与 `通用与状态` 横跨合并后的详情区。
3. **2 步极简引导卡片（Onboarding）**
   - 未就绪时在顶部或欢迎态展示清晰 2 步引导：
     - **Step 1：Action Helper 就绪**：自动调用 `SMAppService.agent(plistName:).register()` 并通过 XPC `ping` 验证连通性，展示状态与一键重试。
     - **Step 2：启用 Finder Extension**：通过 `FIFinderSyncController.isExtensionEnabled` 检测并在 `NSApplication.didBecomeActiveNotification` 自动刷新；提供一键 `FIFinderSyncController.showExtensionManagementInterface()` 按钮与 macOS 14 / macOS 15 路径说明（含 macOS 15.0/15.1 系统设置项偶发隐藏的排查提示）。
   - 两步全部就绪后给出明确提示：「配置已就绪，现在可以放心关闭此窗口，右键菜单随时生效」。
4. **「通用与状态」（General & Status）详情页**
   - **实时健康状态**：展示 **Finder Extension** 启用态、**Action Helper** `SMAppService` 状态与 XPC `ping` 版本/PID。
   - **多副本冲突检测**：通过 `NSWorkspace.shared.urlsForApplications(withBundleIdentifier:)` 扫描是否存在多个 `Rightly.app` 副本，存在时列出路径并给出清理提示。
   - **手动刷新 Finder**：提供显式的「重启 Finder」按钮（仅用户主动点击后执行，附温和说明，绝不静默强杀）。
   - **全局设置**：网络卷监控开关（`settings.monitorNetworkVolumes`，默认关闭，切换后保存并发送 Darwin Notification）、默认终端选择器（4 款官方终端 + 「选择其他应用…」任意 `.app` 选择器）。
   - **配置导出与导入**：
     - 一键导出纯 `config.json`（`NSSavePanel`）。
     - 一键整份替换导入（`NSOpenPanel`）：调用 `ConfigStore` 预检查；若包含任意 **Custom Action**，弹出强制安全确认弹窗，完整列出所有脚本名称与来源风险提示，默认勾选「导入后先禁用这些自定义脚本，待审查后再手动开启」；导入前自动备份当前配置并在导入后发送 Darwin Notification。

## Acceptance Criteria

- [ ] 关闭 **Host App** 窗口后进程立即完全退出，无驻留菜单栏项。
- [ ] 三栏工作台导航切换流畅，布局与 [07-host-app-ui-prototype.html](../../finder-context-menu/prototypes/07-host-app-ui-prototype.html) 方案 A 保持一致。
- [ ] Onboarding 2 步状态随 `applicationDidBecomeActive` 自动刷新；DMG/Downloads 启动检测与高版本/损坏横幅逻辑正确。
- [ ] 导出/导入全流程可用，且导入含 **Custom Action** 的 JSON 时必定弹出安全审查弹窗并默认禁用脚本。

## Verification

- 编译并运行 `Rightly`（Host App），手工验证窗口关闭即退出、导航切换、DMG/损坏横幅、导入含脚本 JSON 的安全弹窗行为与状态刷新。

## Answer

- 实现提交 `239c7a6`，集成分支快进至 `6d84e64`。Host App 实现三栏工作台、两步引导、标题栏 Finder Extension 状态、安装位置和配置状态横幅，以及诊断与配置导入导出。菜单编辑和模板管理分别由 Ticket 08 与 Ticket 09 完成。
- 实现工作树在 macOS 上启动了 Host App，共通过 34 个自动化测试（30 个 RightlyCore、3 个 Finder Extension、1 个 Action Helper）。集成分支另行通过 `make smoke` 的 arm64 和 x86_64 未签名构建，以及 `make test` 的全部 30 个 RightlyCore 测试。
- 交互验收仍需验证关闭窗口后进程退出、三栏导航与原型一致、切回应用后刷新引导和诊断状态、从 DMG 或 Downloads 启动及配置损坏或超前版本时显示正确横幅，以及通过文件面板导出、导入含 Custom Action 的配置时显示审查弹窗并默认禁用脚本。签名环境中的 Finder Extension 启用和 Action Helper 注册及 XPC 连通性仍需真机验证。
