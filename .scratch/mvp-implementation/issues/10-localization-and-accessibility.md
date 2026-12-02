# 10. 完善中英双语本地化（.xcstrings）与全量无障碍支持

Status: resolved
Blocked by: 06, 08, 09
Spec: [spec.md](../../finder-context-menu/spec.md)
Decisions: [11-localization-and-accessibility.md](../../finder-context-menu/issues/11-localization-and-accessibility.md)

## Goal

补齐 **Host App**、**Finder Extension** 与 **Action Helper** 通知文案的简体中文（`zh-Hans`）和英文（`en`）双语 `String Catalog`（`.xcstrings`），并完成 **Host App** 三栏工作台的 VoiceOver、全键盘导航、系统语义色、高对比度与减弱动态效果（Reduce Motion）审计修复。

## Scope

1. **中英双语本地化（`zh-Hans` + `en`）**
   - 在 `RightlyCore`（或共享资源包）及三个目标中配置标准 Xcode `String Catalog`（`Localizable.xcstrings`），跟随 macOS 系统语言切换。
   - 覆盖所有界面文案、Onboarding 提示、错误/通知文案及 5 项 **Built-in Action** 与默认 **Menu Group**（如「新建文件 / New File」、「复制路径 / Copy Path」、「复制文件名 / Copy Filename」、「在终端打开 / Open in Terminal」、「用编辑器打开 / Open in Editor」）的 `localizationKey`。
   - 验证「改名前自动本地化、改名后锁定 `customTitle`」语义在 **Host App** 与 **Finder Extension** 中完全一致。
2. **无障碍基线（Accessibility）**
   - **VoiceOver**：为所有纯图标按钮、启用开关、状态胶囊、拖拽/重排控件及树节点补充准确的 `accessibilityLabel`、`accessibilityValue` 与 `accessibilityHint`。
   - **全键盘操作**：核验三栏工作台焦点顺序（`Tab` / `Shift+Tab`）以及 `⌥↑`/`⌥↓` 排序、`Space` 切换启用、`⌘⌫` 删除在 **Menu Layout** 树与 **File Templates** 列表中稳定可用。
   - **视觉与动效适配**：全界面仅使用系统语义色（禁止硬编码亮暗色值），验证 High Contrast 模式下边框/分割线/选中态清晰可辨，并针对 `accessibilityReduceMotion` 禁用非必要过渡动画。

## Acceptance Criteria

- [ ] 以 `-AppleLanguages '(en)'` 与 `-AppleLanguages '(zh-Hans)'` 分别启动 **Host App**，所有可见文案与默认内置项均无缺失翻译或硬编码残留。
- [ ] 手动修改某个内置项标题后切换系统语言，该项保持用户 `customTitle`，未修改的内置项随系统语言切换。
- [ ] 使用 Accessibility Inspector / VoiceOver 核查 **Host App** 所有交互控件均有可读标签，可完全脱离鼠标完成菜单编排与模板管理。
- [ ] 亮色、暗色、高对比度与 Reduce Motion 模式下均无视觉对比度缺陷或异常动画。

## Verification

- 运行 `swift test --package-path Packages/RightlyCore` 校验本地化键映射与 `customTitle` 锁定逻辑。
- 使用 `-AppleLanguages '(en)'` 和 `-AppleLanguages '(zh-Hans)'` 分别启动 **Host App** 并通过 Accessibility Inspector 检查全部主页面。

## Answer

- 实现提交 `76baa3e`，集成分支快进至 `1c76bac`。Host App、Finder Extension、Action Helper 和 RightlyCore 已集成英文与简体中文 String Catalog。Host App 和 Finder Extension 共用默认标题解析规则，保留用户设置的 `customTitle`。
- 菜单编排和模板管理已补充控件标签、状态值和操作提示，以及 `⌥↑`/`⌥↓` 排序、`Space` 切换启用、`⌘⌫` 删除操作。菜单编排使用系统语义色，并在启用 Reduce Motion 时停用滚动定位动画。
- 集成分支通过 47 个自动化测试（40 个 RightlyCore、4 个 Finder Extension、1 个 Action Helper、2 个 Host App），覆盖默认标题随语言切换及 `customTitle` 锁定。集成分支上的 50 节点菜单解析 P95 为 0.082 ms。未签名 Universal 构建成功，确认三个可执行目标均包含 `arm64` 和 `x86_64`，并确认四个组件的构建产物均包含有效的 `en` 和 `zh-Hans` 字符串资源。实现工作树已分别以 `en` 和 `zh-Hans` 启动 Host App。
- 上方手动验收项继续保留。须在可交互桌面上逐页检查双语文案、通过界面改名并切换语言，使用 Accessibility Inspector / VoiceOver 验证朗读与焦点顺序并以纯键盘完成两项工作流，以及检查亮色、暗色、高对比度与 Reduce Motion。已启用的 Finder Extension 需用签名包检查，见 [Ticket 12](12-signing-notarized-dmg-and-os-smoke-verification.md)。
