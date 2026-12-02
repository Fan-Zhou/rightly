# 敲定构建签名、公证分发与自动更新方案

Type: grilling
Status: resolved

## Question

基于 [敲定运行时进程架构、权限引导与性能预算](05-runtime-architecture-and-performance-budget.md) 确定的三目标（**Host App** + 沙盒 **Finder Extension** + `SMAppService.agent` **Action Helper**）、`group.<reverse-dns>` App Group 签名与 ≤ 10 MB Notarized DMG 预算，确定 MVP 的构建、公证分发与自动更新策略：

1. **分发渠道与形态**：MVP 首发支持哪些渠道（GitHub Releases Notarized DMG / Homebrew Cask），DMG 打包与公证（`notarytool` + `stapler`）流程如何标准化？
2. **自动更新机制**：是否接入 Sparkle 2（支持无常驻 App 的按需检查更新），还是 MVP 仅在打开 **Host App** 时做轻量版本检查（GitHub Releases API）并引导下载？
3. **更新后扩展与 Helper 平滑升级**：新版本覆盖安装后，如何处理 `SMAppService.agent` 重新注册与 **Finder Extension** 刷新，避免旧版进程残留？

## Answer

### 1. 分发渠道与打包公证流水线
- **首发渠道**：以 **GitHub Releases（Universal Binary Notarized DMG）** 为主，同步提供自维护 **Homebrew Tap Cask**（待版本稳定后再向官方 `homebrew-cask` 提交）。
- **签名与公证标准**：**Host App**、沙盒 **Finder Extension** 与非沙盒 **Action Helper** 三目标统一开启 Hardened Runtime + Developer ID Application 签名，并各自嵌入匹配 `group.<reverse-dns>` 的 Developer ID Provisioning Profile；由脚本/CI 标准化执行 `xcodebuild archive` → 打包 DMG → `xcrun notarytool submit --wait` → `xcrun stapler staple`。

### 2. 自动更新机制（Sparkle 2 按需原位更新）
- MVP 直接接入 **Sparkle 2**（基于 GitHub Releases 托管的静态 `appcast.xml` + EdDSA 签名校验），避免用户反复下载 DMG 造成 `FinderSync` 多副本冲突。
- 仅在用户**打开 Host App 时按需静默检查**及设置页手动点击「检查更新」时触发，不引入后台常驻轮询进程。

### 3. 升级后的平滑刷新策略
- **Host App** 首次以新版本号启动时：
  1. 自动校验 **Action Helper** 注册状态（因旧 Helper 空闲已退出，下次 XPC 冷启动天然加载新版；若 `SMAppService` 状态异常则引导恢复）。
  2. 检测 **Finder Extension** 状态与路径一致性；若发现扩展未刷新，在界面顶部横幅提供「一键刷新 Finder」按钮由用户确认触发，**绝不静默强杀 Finder**。
