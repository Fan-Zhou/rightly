# 确定多语言本地化与无障碍支持范围

Type: grilling
Status: resolved

## Question

随着 [原型验证主 App 设置页与菜单编排交互体验](07-settings-and-menu-editor-ux.md) 定型（方案 A 三栏工作台），确定 MVP 的多语言本地化与无障碍（Accessibility）交付基线：

1. **MVP 支持语言**：首批支持哪些界面语言（如简体中文 + 英文双语 `String Catalog / .xcstrings`），默认内置 **Menu Item** 标题是否随系统语言本地化（用户改名后保持用户自定义文案）？
2. **无障碍与键盘导航基线**：在三栏工作台、菜单树拖拽排序与 Finder 扩展菜单中，MVP 需满足哪些 macOS 原生无障碍与键盘操作基线（如 VoiceOver 标签、全键盘焦点/快捷键排序、遵循系统「减弱动态效果」与高对比度）？

## Answer

### 1. 多语言本地化基线
- **支持语言**：MVP 首批支持**简体中文（`zh-Hans`）+ 英文（`en`，开发基准语言）**双语，使用 Xcode 原生 `String Catalog`（`.xcstrings`）统一管理，**Host App** 与 **Finder Extension** 共享本地化资源。
- **语言切换**：默认跟随 macOS 系统语言（不在 App 内做独立语言切换器，用户可通过 macOS「系统设置 > 语言与地区」按应用覆盖）。
- **内置项标题规则**：默认内置 **Menu Item** 标题（如「新建文件 / New File」「复制路径 / Copy Path」）未修改前通过本地化 key 随系统语言切换；用户手动改名后写入自定义标题锁定，不再随系统语言覆盖。

### 2. 无障碍与键盘导航基线
1. **VoiceOver 语义**：所有纯图标按钮（排序、缩进、添加、重启 Finder 等）与状态指示器补齐 `accessibilityLabel`。
2. **全键盘可操作**：三栏工作台支持标准 Tab / 方向键焦点导航；中栏 **Menu Layout** 树除拖拽外，支持键盘快捷键（`⌥↑`/`⌥↓` 调序、`Space` 切换启用、`⌘⌫` 删除）。
3. **系统视觉偏好**：全量使用系统语义色自动适配浅色/深色与高对比度，并遵循系统「减弱动态效果（Reduce Motion）」。
