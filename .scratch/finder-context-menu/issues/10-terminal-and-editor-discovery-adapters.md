# 确定本机终端与编辑器的自动发现与适配清单

Type: grilling
Status: resolved

## Question

基于 [确定 MVP 内置动作清单与上下文匹配规则](03-mvp-action-catalog-and-context-rules.md)（在终端打开 / 用指定 App 打开）与 [设计右键菜单的层级结构、编排方式与展示上限](04-menu-hierarchy-and-organization-model.md)（首次初始化自动探测主流编辑器），确定 MVP 的终端与编辑器发现及拉起策略：

1. **MVP 官方适配终端清单与拉起机制**：首批内置支持哪些主流终端（如系统 Terminal、iTerm2、Ghostty、Warp、Kitty、WezTerm、Alacritty）？各终端打开指定目录的可靠调用方式与降级方案是什么？
2. **首次初始化自动探测编辑器清单**：探测哪些主流编辑器（如 VS Code、Cursor、Zed、Xcode、Sublime Text、WebStorm 等）以及通过 Bundle ID + LaunchServices（`NSWorkspace.urlsForApplications`）探测的优先级与默认展示上限？
3. **用户自定义终端 / App 兜底**：当用户使用的终端或编辑器不在内置清单中，或已配置的 App 被卸载/移动时，如何选择任意 `.app` 及处理失效状态？

## Answer

### 1. MVP 官方适配终端清单与拉起策略（共 4 款）
通过静态 Bundle ID 经 LaunchServices（`NSWorkspace.shared.urlForApplication(withBundleIdentifier:)`）毫秒级探测，零目录遍历：
1. **Ghostty**（`com.mitchellh.ghostty`）
2. **cmux**（`com.cmuxterm.app`）
3. **Warp**（`dev.warp.Warp-Stable`）
4. **Terminal.app**（`com.apple.Terminal`，系统兜底）

- **拉起方式**：优先采用原生 `NSWorkspace.shared.open([dirURL], withApplicationAt:)` 打开目标目录（不触发 Automation / AppleEvents TCC 弹窗）；如某款终端（例如 `cmux`）需要专用 CLI/目录参数才能在新窗口/会话中定位目录，由 **Action Helper** 走对应 bundle 参数拉起（实现阶段实测确认，依然避免触发 Automation 权限弹窗）。
- **首次预选优先级**：`Ghostty > cmux > Warp > Terminal`（未安装前三者时兜底系统 Terminal，用户随时可在设置中切换或自选其他 `.app`）。

### 2. 首次初始化自动探测编辑器清单与上限
仅通过静态 Bundle ID 经 LaunchServices 探测，**不纳入 Cursor 与 Zed**，首批清单按优先级如下：
1. **OpenIDEA**（`ai.l0ng.openidea`）
2. **VS Code**（`com.microsoft.VSCode`）
3. **Sublime Text**（`com.sublimetext.4` / `com.sublimetext.3`）
4. **Xcode**（`com.apple.dt.Xcode`）
5. **JetBrains 主力 IDE**（IntelliJ IDEA / WebStorm / PyCharm / GoLand）

- **默认生成上限**：首次初始化最多自动生成 **3 个**「用 \<App\> 打开」入口（沿用 [菜单层级决策](04-menu-hierarchy-and-organization-model.md)：探测到 1 个时置顶一级，2–3 个时自动收进 `用编辑器打开 ▸` **Menu Group**，未探测到则不生成）。

### 3. 自定义 `.app` 兜底与失效容错
- **任意 `.app` 支持**：「在终端打开」与「用指定 App 打开」均提供「选择其他应用…」选取任意 `.app`，配置中同时保存 `bundleIdentifier`（主标识）与 `lastKnownPath`（兜底路径）。
- **解析容错**：执行时优先用 `bundleIdentifier` 经 LaunchServices 动态解析最新路径（移动或升级 App 后不失效），找不到再回退 `lastKnownPath`。
- **失效提示**：**Host App** 中标注「应用未找到」提示重选；**Finder Extension** 右键弹出阶段不做存在性检查（保 < 1 ms），点击已卸载 App 时由 **Action Helper** 发非阻塞系统通知提示重新配置。
