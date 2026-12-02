# 12. 签名公证打包流水线（Universal DMG + Homebrew Cask）与 macOS 14/15 真机冒烟验收

Status: ready-for-human
Blocked by: 05, 06, 10, 11
Spec: [spec.md](../../finder-context-menu/spec.md)
Decisions: [08-distribution-signing-and-auto-update.md](../../finder-context-menu/issues/08-distribution-signing-and-auto-update.md), [05-runtime-architecture-and-performance-budget.md](../../finder-context-menu/issues/05-runtime-architecture-and-performance-budget.md)

## Goal

固化从 Universal Binary 归档、Developer ID 签名与 Provisioning Profile 嵌入、Notarized DMG 打包（≤ 10 MB）、Sparkle `appcast.xml` 生成、Homebrew Tap Cask 模板到 macOS 14 / 15+ 真机端到端验收的完整发布闭环。

> 注：发布脚本、CI 模板与 Homebrew Cask 模板可由 Agent 先行起草；涉及 Apple Developer ID 证书、Provisioning Profile、`notarytool` 凭据、Sparkle EdDSA 私钥及真实 Finder / 终端 / 编辑器真机冒烟需由人类在签名环境中完成。

## Scope

1. **标准化构建、签名与公证脚本（`Scripts/release.sh`）**
   - `xcodegen generate` → `xcodebuild archive`（Universal `arm64` + `x86_64`，Release 配置）。
   - 验证 **Host App**、**Finder Extension** 与 **Action Helper** 三目标均开启 Hardened Runtime、使用 Developer ID Application 签名，并嵌入匹配 `group.<reverse-dns>` 的 Developer ID Provisioning Profile。
   - 生成分发 DMG 并校验包体积 **≤ 10 MB**。
   - 执行 `xcrun notarytool submit --wait` 与 `xcrun stapler staple`，再用 `spctl -a -vv` 与 `codesign --verify --deep --strict` 校验。
   - 使用 Sparkle `generate_appcast` / `sign_update` 生成带 EdDSA 签名的 `appcast.xml`。
2. **Homebrew Tap Cask 模板**
   - 提供自维护 Tap 的 `Casks/rightly.rb` 模板（指向 GitHub Releases Notarized DMG，附 `sha256`、`depends_on macos: ">= :sonoma"` 与 `zap` 清理规则）。
3. **macOS 14 与 macOS 15+ 真机发布前冒烟清单**
   - [ ] **FinderSync 跨 XPC 渲染与性能**：在空白目录、单文件、单文件夹、macOS Package、多选、外接盘与 iCloud Drive 右键弹出正常；`menu(for:)` P95 ≤ 5 ms（目标 < 1 ms）；**Finder Extension** Dirty Memory ≤ 25 MB（目标 ≤ 15 MB）。
   - [ ] **进程内存与冷启动预算**：关闭 **Host App** 后进程完全退出（0 MB）；**Action Helper** XPC 冷启动派发 P95 ≤ 80 ms，空闲 ~30 秒后自动退出（0 MB）；剪贴板动作响应 ≤ 5 ms。
   - [ ] **引导与诊断**：从 DMG 启动触发迁移警告；移入 `/Applications` 后 2 步 Onboarding 顺畅完成（含 macOS 14 与 macOS 15 系统设置路径核对）。
   - [ ] **真实应用拉起**：实测 Ghostty、cmux（验证目录参数是否免 TCC 弹窗）、Warp、Terminal.app 与 OpenIDEA、VS Code 真实拉起及多选批量打开。
   - [ ] **Sparkle 2 原位更新**：从旧签名包触发原位升级至新版本，验证升级后 Helper 校验与「刷新 Finder」横幅不静默杀 Finder。
   - [ ] **Notarized DMG 体积**：最终公证后 DMG 体积 ≤ 10 MB，可在全新无开发者证书的 macOS 机器上通过 Gatekeeper 校验直接打开。

## Acceptance Criteria

- [ ] `Scripts/release.sh` 可一键产出通过 `notarytool`、`stapler`、`spctl` 与 `codesign` 校验的 Universal Notarized DMG（≤ 10 MB）及有效 `appcast.xml`。
- [ ] `Casks/rightly.rb` 可在本地 `brew install --cask` 正常安装与卸载。
- [ ] 上述 macOS 14 与 macOS 15+ 真机冒烟清单全部勾选通过。

## Verification

- 在签名环境执行 `Scripts/release.sh` 并记录产物体积、签名/公证校验输出与真机性能指标（Dirty Memory、右键延迟、XPC 冷启动延迟）。

## Comments

- 2026-12-02：`671f028` 实现 Universal DMG 发布脚本、Developer ID 签名与公证流程、Sparkle 签名 appcast 和 SHA-256 生成，以及 Homebrew Cask 模板。发布参数、产物和安装验证步骤见 [Sparkle 发布文档](../../../docs/sparkle-updates.md)。
- 集成分支在 macOS 27.2.1、Xcode 27.0 上通过 `bash -n Scripts/release.sh`、`ruby -c Casks/rightly.rb` 和 `Scripts/release.sh --dry-run`。Dry run 验证了归档中 Host App、Finder Extension、Action Helper 和 Sparkle 组件包含 `arm64` 与 `x86_64`，并校验了应用标识、App Group 和 Helper LaunchAgent。生成的 `Rightly-0.1.0-unsigned.dmg` 为 2,514,782 字节，低于 10,000,000 字节上限。归档提示 Host App 和 Action Helper 未设置 App Category。
- 2026-12-03：最终集成提交 `ad065e5` 在 macOS 27.2.1 arm64、Xcode 27.0 上通过 53 个自动化测试（45 个 RightlyCore、5 个 Finder Extension、1 个 Action Helper、2 个 Host App）。`Rightly` scheme 的未签名 Debug 构建成功，并确认构建产物嵌入 Finder Extension、Action Helper 和 Helper LaunchAgent。菜单解析和 AppKit 渲染基准记录于 [Ticket 06](06-finder-extension-appkit-and-ipc.md)。
- Developer ID 签名与 Provisioning Profile、公证与 Gatekeeper、正式 DMG 和 Sparkle 更新、Homebrew 安装卸载，以及 macOS 14 / 15+ 真机冒烟与性能测量待验收。
