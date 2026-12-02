# 11. 接入 Sparkle 2 按需自动更新与升级后平滑刷新引导

Status: resolved
Blocked by: 07
Spec: [spec.md](../../finder-context-menu/spec.md)
Decisions: [08-distribution-signing-and-auto-update.md](../../finder-context-menu/issues/08-distribution-signing-and-auto-update.md)

## Goal

在 **Host App** 中集成 **Sparkle 2** 实现原位按需更新（仅打开 **Host App** 时静默检查与手动点击检查，零后台常驻轮询），并在新版本首次启动时自动校验 **Action Helper** 与 **Finder Extension** 一致性，通过非阻塞横幅由用户确认刷新 Finder。

## Scope

1. **Sparkle 2 集成与按需更新配置**
   - 在 `project.yml` 中通过 SwiftPM 引入 `Sparkle`（2.x）并仅链接至 **Host App**（**Finder Extension** 与 **Action Helper** 不引入 Sparkle）。
   - 在 **Host App** `Info.plist` 中配置 `SUFeedURL`（指向 GitHub Releases 托管的 `appcast.xml`）、`SUPublicEDKey`（EdDSA 公钥占位与构建注入机制）及 `SUEnableAutomaticChecks = false`（或禁用后台定时轮询）。
   - 初始化 `SPUStandardUpdaterController`：
     - 仅在 **Host App** 打开时按需触发一次轻量静默检查（`checkForUpdatesInBackground()`，可加节流防频繁请求）。
     - 在菜单栏 `Rightly → 检查更新…` 与「通用与状态」页面提供手动「检查更新」按钮。
2. **升级后平滑刷新检查**
   - 在 `UserDefaults` 记录 `lastLaunchedBundleVersion`；当 **Host App** 检测到以新版本号首次启动时：
     1. 校验 **Action Helper** 的 `SMAppService` 状态并通过 XPC `ping` 比对版本号（旧 Helper 空闲已退出时下次冷启动天然加载新版；若注册异常或版本不匹配，引导一键修复）。
     2. 检测 **Finder Extension** 启用态与版本/路径一致性；若发现扩展可能存在系统缓存未刷新，在 **Host App** 顶部展示温和横幅并提供「刷新 Finder」确认按钮，**严禁在未经用户点击时静默强杀 Finder**。

## Acceptance Criteria

- [x] `Rightly`（Host App）成功集成 Sparkle 2，且 **Finder Extension** 与 **Action Helper** 产物中不包含 Sparkle 框架。
- [ ] 不存在任何后台常驻更新检查进程；关闭 **Host App** 后 0 MB 占用。
- [x] 手动点击「检查更新」可正常请求配置的 `appcast.xml` 并校验 EdDSA 签名（本地静态源）。
- [ ] 模拟版本号递增启动 **Host App** 时，能自动执行 Helper 版本校验并在需要时展示「刷新 Finder」用户确认横幅（绝不自动 `killall Finder`）。

## Verification

- 编译 `Rightly` 并检查三个目标的链接库清单（确保仅 **Host App** 链接 `Sparkle.framework`）。
- 针对升级版本检测逻辑编写单元测试（模拟 `lastLaunchedBundleVersion` 变化与 XPC 版本不匹配场景），并在本地测试静态 `appcast.xml` 响应。

## Answer

- 实现提交 `0264f6a`，集成分支快进至 `16e2122`。Host App 使用 Sparkle 2.10.1，启动时静默检查一次，也可从应用菜单或「通用与状态」手动检查。定时检查已禁用。升级后比较 Helper 回报的版本和构建号，并检查 Finder Extension 注册的路径和版本。需要刷新 Finder 时在工作台显示横幅，经用户确认后执行刷新。
- 实现工作树和集成分支各通过 36 个自动化测试（30 个 RightlyCore、3 个 Finder Extension、1 个 Action Helper、2 个 Host App）。集成分支通过 arm64 和 x86_64 未签名 Universal 构建。使用 `lipo` 和 `otool` 检查三个产物，只有 Host App 链接并内嵌 Sparkle。
- 实现工作树使用临时 EdDSA 密钥和本地静态 `appcast.xml` 验证了启动检查和手动检查。两种检查均接受签名有效的 feed，修改签名后的 XML 会被 Sparkle 拒绝。构建参数与发布流程见 [Sparkle 发布配置](../../../docs/sparkle-updates.md)。
- 生产 feed URL 和 EdDSA 公钥仍待配置。Developer ID 签名包的原位升级、关闭 Host App 后的进程检查，以及升级后的 Helper 恢复和 Finder 刷新横幅仍需在发布环境中验证，见 [Ticket 12](12-signing-notarized-dmg-and-os-smoke-verification.md)。
