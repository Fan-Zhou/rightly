# Rightly 右键增强功能发散与可行性调研报告

> 关联方向：Finder 右键菜单与效率工作流演进（功能发散 / Ideation）  
> 调研基线：Rightly Schema v2（已含 Finder 窗口 + 侧边栏双 Menu Surface）· macOS 14 (Sonoma) / 15 (Sequoia) / 26 (Tahoe) SDK 一手头文件与 Apple 官方文档

---

## 1. 现状基线与产品 DNA 约束

在发散新功能之前，先锚定 Rightly 当前已经实现的能力、前期规划中暂缓的条目，以及不可妥协的架构红线，确保所有新点子都长在 Rightly 的核心优势上，而不是把它变成另一个臃肿的常驻工具箱。

### 1.1 已有能力与前期延后项清单（避免重复推荐）

| 分类 | 当前状态 | 仓库依据 |
| :--- | :--- | :--- |
| **Menu Surface** | 已实现 **Finder 窗口**（`.contextualMenuForItems` / `.contextualMenuForContainer`）与 **侧边栏**（`.contextualMenuForSidebar`）独立布局（Schema v2） | [FinderMenu.swift](../../../RightlyFinderExtension/FinderMenu.swift)、[RightlyConfig.swift](../../../Packages/RightlyCore/Sources/RightlyCore/RightlyConfig.swift)、[finder-sidebar-menu/spec.md](../../finder-sidebar-menu/spec.md) |
| **Built-in Actions（5 项）** | `newFile`（静态 File Templates，原子落盘 + 自动重名递增 + 自动选中）、`copyPath(shellEscape:)`（Zero-IPC）、`copyFilename`（Zero-IPC）、`openInTerminal`（Ghostty / cmux / Warp / Terminal / 自定义）、`openWithApp`（OpenIDEA / VS Code / Sublime / Xcode / JetBrains / 自定义） | [MenuNode.swift](../../../Packages/RightlyCore/Sources/RightlyCore/MenuNode.swift)、[ActionExecutor.swift](../../../Packages/RightlyCore/Sources/RightlyCore/ActionExecutor.swift) |
| **Custom Actions（2 类）** | Shell 脚本（自定义解释器、可选 `-l`、超时进程组强杀、`silent`/`notify`/`clipboard` 输出）、AppleScript（`osascript`）；支持内联测试运行器 | [ActionExecutor.swift](../../../Packages/RightlyCore/Sources/RightlyCore/ActionExecutor.swift)、[spec.md](../spec.md) |
| **Selection Context** | 目标类型（`background`/`file`/`folder`，Package 按文件处理）、选中数量（`any`/`single`/`multiple`）、大小写不敏感扩展名白名单（多选严格全匹配） | [SelectionContext.swift](../../../Packages/RightlyCore/Sources/RightlyCore/SelectionContext.swift) |
| **MVP 明确延后项（归类为「现有能力延伸」）** | 直接删除跳过废纸篓、切换隐藏文件、收藏目录快捷移动/跳转、在终端窗口中可见运行脚本、File Template 动态变量（如 `{{date}}`）、Finder 工具栏按钮（`.toolbarItemMenu`）、磁盘 I/O 型上下文规则（文件大小 / Git 仓库 / 深度 UTI） | [spec.md#Out of Scope](../spec.md) |

### 1.2 Rightly 的六条产品 DNA 红线

依据 [README.zh-CN.md](../../../README.zh-CN.md)、[ADR-0001](../../../docs/adr/0001-lightweight-process-and-ipc-architecture.md) 与 [01-findersync-capabilities-and-limits.md](01-findersync-capabilities-and-limits.md)：

1. **0 MB 静默内存**：Host App 关窗即退出，无菜单栏常驻图标；Action Helper（`SMAppService.agent`）空闲 30 秒自动退出。**任何新功能都不能以「引入常驻守护进程」为代价。**
2. **右键弹出 < 1 ms**：`menu(for:)` 是 Finder 同步阻塞点，必须 100% 纯内存渲染，零同步磁盘 I/O、零同步 IPC。
3. **沙盒边界清醒**：Finder Extension 被 `pkd` 强制沙盒化，只能操作纯 URL 字符串与 `NSPasteboard`；**凡涉及读取文件内容、读取磁盘元数据（xattr/大小/像素/Git）、写文件、调用系统框架处理文件，均须经 XPC 交给非沙盒的 Action Helper 执行。**
4. **原生零膨胀（DMG ≤ 10 MB）**：严禁打包 Electron、Python 运行时、`ffmpeg`、`imagemagick` 等重型第三方二进制；优先压榨 macOS 14+ 原生系统框架（`Vision`、`ImageIO`、`PDFKit`、`CoreImage`、`AVFoundation`、`FoundationModels` 等）。
5. **最小权限原则**：不前置索要 Full Disk Access 或 Accessibility；利用系统级按需 TCC 授权与原子文件操作。
6. **克制与可组合**：高频刚需且依赖原生 API 的能力做进 Built-in Action；长尾/极客/外部 CLI 能力优先通过升级 Custom Action 生态（Action Pack）承载，避免菜单和代码库膨胀。

---

## 2. 七大维度功能发散

> 标注说明：**【现有能力延伸】** 表示在 Rightly 既有架构或 MVP 延后项上的直接深化；**【全新方向】** 表示开辟的新场景或新范式。

---

### 维度 A：零 IPC / 极速剪贴板与元数据动作

> **关键沙盒边界提示**：在沙盒化的 Finder Extension 进程内，`selectedItemURLs()` 仅提供 `URL` 对象本身。任何**纯基于路径/URL 字符串**的转换均可做到 **0 IPC（< 1 ms）**；而任何需要**读取文件字节或扩展元数据**的动作（如读取文件内容、Base64、SHA256、图片分辨率）在沙盒内会触发 `Operation not permitted`，必须走 Action Helper（~10–30 ms 冷启，仍接近瞬时体验）。

| 候选功能 | 类别 | 核心场景与体验细节 | 技术实现与一手 API |
| :--- | :--- | :--- | :--- |
| **A1. 多格式路径/链接复制** | 【现有能力延伸】 | 在现有 `copyPath` 基础上扩展格式枚举：POSIX 路径、Shell 单引号转义、**`file://` Percent-Encoded URL**（拖入笔记/邮件/网页）、**`~` 缩写路径**（`~/Projects/app`）、**Markdown 链接**（`[name](file:///...)` 或相对链接）、**仅主文件名（不含扩展名）**、多选逗号/空格/JSON 数组拼接。 | **Zero-IPC**（Finder Extension 内 `URL.absoluteString` / 字符串变换 + `NSPasteboard.general`）。零权限、零延迟。 |
| **A2. 复制文件内容 / Base64 / Data URI** | 【全新方向】 | 前端/全栈高频刚需：选中 `.svg`/`.png`/`.json`/`.txt` 右键「复制为文本内容」或「复制为 Data URI（`data:image/png;base64,...`）」直接贴进 CSS/HTML/AI 对话框；对大文件设体积保护阈值（如 > 5 MB 提示确认或截断）。 | Action Helper：`Data(contentsOf:)` + `UTType(filenameExtension:)?.preferredMIMEType` + `base64EncodedString()` → `NSPasteboard`。 |
| **A3. 复制图片像素到剪贴板** | 【全新方向】 | macOS Finder 默认 `⌘C` 复制的是文件引用而非位图内容，粘贴到微信、Slack、飞书或某些网页编辑器时常变成附件而非图片。右键「复制图片内容」直接把位图（PNG/TIFF）写入剪贴板。 | Action Helper：`NSImage(contentsOf:)` 或 `ImageIO` 解码后写入 `NSPasteboard.general`（`.png` / `.tiff` 类型）。 |
| **A4. 一键查看/复制文件校验和与元数据** | 【全新方向】 | 选中文件右键「复制 SHA-256 / MD5」（下载校验、发布 Release 高频）或「速览文件摘要」（弹窗/通知显示：精确字节数、图片像素宽高与色彩空间、音视频时长与编码、SHA-256 前缀并一键复制）。参考 [iRightMouse](https://www.irightmouse.com/) 的哈希校验场景，但用原生加密库毫秒级完成。 | Action Helper：`CryptoKit`（`SHA256` 流式分块读取，不爆内存）+ `CGImageSourceCopyPropertiesAtIndex`（零解码读图片宽高/EXIF）+ `AVURLAsset`（读媒体时长）。 |
| **A5. 复制为 Markdown 图片/代码块** | 【全新方向】 | 选中代码文件右键「复制为 Markdown 代码块」——自动按扩展名补全 ```` ```swift ```` 围栏并附带文件路径注释头，直接粘进 PR、Issue 或 LLM 提示词！选中图片右键「复制为 Markdown 图片标签」。 | Action Helper 读取文本并包装围栏；零外部依赖，极度契合开发者日常。 |

---

### 维度 B：文件与文件系统黑科技（压榨 APFS 与 Darwin 原生能力）

macOS 底层基于 APFS 和 BSD/Darwin，隐藏着大量 Finder 原生 UI 未暴露的高效操作：

| 候选功能 | 类别 | 核心场景与体验细节 | 技术实现与一手 API |
| :--- | :--- | :--- | :--- |
| **B1. APFS 零拷贝瞬时克隆（Zero-Copy Clone）** | 【全新方向】 | 复制一个 5 GB 的项目目录或数据集做实验，Finder 常规操作有时触发跨卷或慢速拷贝。右键「APFS 瞬时克隆」利用 Copy-on-Write 机制 **毫秒级完成、几乎不占额外磁盘空间**，并自动按 `Name (Clone)` 命名。 | Action Helper：直接调用 Darwin `clonefile(src, dst, CLONE_NOFOLLOW)`（`<sys/clonefile.h>`，macOS 10.12+ 原生 API，已验证本地 SDK 存在）。失败时（如非 APFS 卷）优雅降级或提示。 |
| **B2. 解除隔离属性（移除 `com.apple.quarantine`）** | 【全新方向】 | macOS 开发者与极客的头号痛点：从 GitHub Releases 下载未签名 CLI 或开源 App 时遭遇「已损坏，无法打开」。右键「解除隔离（允许运行）」一键清除 `com.apple.quarantine`（支持对 `.app` 递归清理）。 | Action Helper：`<sys/xattr.h>` 的 `removexattr(path, "com.apple.quarantine", 0)`（已验证本地 SDK），目录/Bundle 递归遍历清理。 |
| **B3. 快捷权限与文件标志位切换** | 【现有能力延伸】 | 右键一键：**设为可执行（`chmod +x`）**（脚本/二进制刚需）、**隐藏/取消隐藏**（`chflags hidden` / `URLResourceValues.isHidden`，注意对 `.` 开头文件系统不允许清除 hidden 标志，需提示）、**锁定/解锁**（`URLResourceValues.isUserImmutable`，防止误删重要资产）。 | Action Helper：`Darwin.chmod`、`URL.setResourceValues(_:)`（`isHiddenKey`、`isUserImmutableKey`）。 |
| **B4. 快捷创建符号链接 / 硬链接（Symlink / Hardlink）** | 【全新方向】 | Finder 原生「制作替身（Make Alias）」生成的是 Finder 专有二进制文件，终端与编译器不认。右键「创建符号链接到…」或「复制为符号链接路径 + 在目标目录粘贴为软链接」（两段式无常驻剪贴板/App Group 状态）。 | Action Helper：`FileManager.default.createSymbolicLink(at:withDestinationURL:)` / `linkItem(at:to:)`。 |
| **B5. Finder Tags 快捷打标 / 清除标签** | 【全新方向】 | 选中一批文件一键打上预设语义标签（如 `待审`、`已归档`、`重要`）或一键清空所有标签，无需点开「显示简介」或二级系统菜单。 | Action Helper：`URLResourceKey.tagNamesKey` 读写 `[String]` 数组（Foundation 原生读写支持）。 |
| **B6. iCloud 本地化下载 / 释放空间** | 【全新方向】 | 选中云端项目/大文件，右键一键「立即下载到本地」或「仅保留云端副本（释放磁盘空间）」，尤其适合批量操作整个目录。 | Action Helper：`FileManager.default.startDownloadingUbiquitousItem(at:)` 与 `evictUbiquitousItem(at:)`（Foundation 原生 API）。 |
| **B7. 批量重命名 & 一键拆包/归档** | 【全新方向】 | **拆包文件夹（Flatten / Unpack）**：把选中文件夹里的内容全部提到当前目录并移走空文件夹（解压套娃压缩包后的神器）；**打包选中项到新文件夹**（按日期/公共前缀自动命名）；**正则/序号批量重命名**（配合轻量瞬态输入弹窗，见维度 F）。 | Action Helper：`FileManager` 原子移动 + 冲突递增处理。 |
| **B8. 彻底删除（跳过废纸篓）** | 【现有能力延伸】 | MVP 延后项。针对大体积构建产物（`DerivedData`、虚拟机镜像、大视频）直接释放空间。**安全设计**：内置二次确认弹窗或仅针对指定模式启用，防止误删。 | Action Helper：`FileManager.default.removeItem(at:)` + 轻量确认对话框。 |

---

### 维度 C：媒体、文档与本地无依赖处理（零体积膨胀的「原生瑞士军刀」）

同类工具如 [Permute](https://software.charliemonroe.net/permute/) 或各类右键压缩工具往往需要几十到上百 MB 安装包（内嵌 `ffmpeg` / `ImageMagick`）。**macOS 14+ 自带极其强大的硬件加速原生框架**，Rightly 可以在 **增加 < 200 KB 二进制体积** 的前提下，直接提供以下离线、零依赖、GPU/ANE 加速的杀手级功能：

| 候选功能 | 类别 | 核心场景与体验细节 | 原生框架与一手 API（0 外部依赖） |
| :--- | :--- | :--- | :--- |
| **C1. 图片一键格式转换 & 压缩 & 缩放** | 【全新方向】 | 选中 HEIC / PNG / TIFF / WebP 图片，右键「转换为 JPG / PNG / HEIC」「压缩至 80%」「等比缩放至 1920px / 50%」，支持批量多选并行处理。 | `ImageIO`（`CGImageSource` + `CGImageDestination`，支持 `kCGImageDestinationLossyCompressionQuality` 与 `kCGImageSourceThumbnailMaxPixelSize` 硬件加速降采样）。 |
| **C2. 一键清除图片隐私元数据（Strip EXIF / GPS）** | 【全新方向】 | 发图到社交平台/公开仓库前，一键抹除 GPS 经纬度、拍摄设备、拍摄时间等隐私 EXIF/IPTC 信息，生成干净副本或原地覆盖（保留色彩配置 ICC Profile 与方向）。 | `ImageIO`：通过 `CGImageDestinationCopyImageSource` 配合 `kCGImageMetadataShouldExcludeGPS` 或重编码剥离 Exif/GPS 字典，无需重压缩损失画质（对 JPEG 可无损元数据剥离）。 |
| **C3. 本地 Vision OCR 提取文字直接进剪贴板** | 【全新方向】 | 选中截图、扫描件图片甚至多页 PDF，右键「识别文字（OCR）」→ 1 秒内把高精度中英文文字直接写入剪贴板并发通知。完全离线、零隐私泄露、支持 Apple Neural Engine 加速。 | `Vision` 框架：`VNRecognizeTextRequest`（`recognitionLevel = .accurate`，`automaticallyDetectsLanguage = true` macOS 14+）+ `PDFKit` 逐页渲染。 |
| **C4. 一键本地 AI 抠图去背景（Subject Lifting）** | 【全新方向】 | **眼前一亮的原生黑科技！** 选中任意含人物/商品/物体的图片，右键「一键去背景（导出透明 PNG）」，无需联网、无需 Photoshop、安装包 0 体积增长！ | `Vision` 框架：**`VNGenerateForegroundInstanceMaskRequest`**（macOS 14 Sonoma 原生引入，已验证本地 SDK 头文件存在）+ `CoreImage` 遮罩合成 + `ImageIO` 导出透明 PNG。 |
| **C5. 二维码识别与生成** | 【全新方向】 | 选中含二维码的截图右键「解析二维码并复制链接」；或在空白处/文件右键「将剪贴板链接生成二维码 PNG」（或将选中文件 URL 生成局域网访问码）。 | 解码：`Vision` `VNDetectBarcodesRequest`；生成：`CoreImage` `CIFilter.qrCodeGenerator()`。 |
| **C6. PDF 瑞士军刀（合并 / 拆分 / 转图片 / 加密 / 扁平化）** | 【全新方向】 | 选中多个 PDF（或图片+PDF）右键「合并为一个 PDF」；选中单个 PDF 右键「按页拆分为图片（PNG/JPG）」「提取纯文本到剪贴板」「设置密码保护」。 | `PDFKit`：`PDFDocument`、`PDFPage`、`insert(_:at:)`、`write(to:withOptions:)`（支持 `.userPasswordOption` / `.ownerPasswordOption`）。 |
| **C7. 音视频轻量处理（提取音频 / 快速转码 / 生成 GIF）** | 【全新方向】 | 选中 `.mov`/`.mp4` 录屏，右键「提取音频（M4A）」「压缩为适合分享的小体积 MP4」「转为 GIF 动图（用于 GitHub PR / 文档演示）」。 | `AVFoundation`（`AVAssetExportSession` 提取音频/转码、`AVAssetImageGenerator` 抽帧）+ `ImageIO`（`CGImageDestination` 合成动画 GIF `UTType.gif`）。 |
| **C8. 一键生成 Favicon / App Icon 套装** | 【全新方向】 | 设计师/独立开发者选中一张 1024×1024 PNG，右键一键在同目录生成 `favicon.ico` + `apple-touch-icon.png` 或 macOS/iOS 所需的全套尺寸图标目录。 | `ImageIO` + `CoreGraphics` 高质量重采样，纯 Swift 实现零依赖。 |

---

### 维度 D：开发者与 Git 工作流深度集成

Rightly 的核心早期用户高度集中在 macOS 开发者群体（从已内置 Ghostty/cmux/Warp/OpenIDEA 可见一斑）。如果右键能感知 `.git` 与项目工程上下文，能带来极高的爽感：

| 候选功能 | 类别 | 核心场景与体验细节 | 技术实现与架构考量 |
| :--- | :--- | :--- | :--- |
| **D1. 复制 Git 仓库相对路径 & 一键打开 GitHub/GitLab 网页** | 【全新方向】 | 选中仓库内任意文件，右键「复制仓库相对路径」（如 `Packages/RightlyCore/Sources/MenuNode.swift`）或「在 GitHub/GitLab 中打开」（自动解析 `.git/config` 的 remote URL、当前分支/commit SHA，直接拼出 `https://github.com/owner/repo/blob/<branch>/<relpath>` 并用默认浏览器打开，或复制 Permalink）。 | Action Helper：向上查找 `.git` 目录，直接解析 `.git/HEAD` 与 `.git/config`（或调用轻量 `git rev-parse` / `git remote get-url origin`），通过 `NSWorkspace.shared.open(_:)` 打开网页。 |
| **D2. 一键创建 / 管理 `git worktree`** | 【全新方向】 | 当下 AI Coding Agent 并行开发高频刚需！在 Git 仓库目录右键「新建 Git Worktree…」→ 弹出极简输入框输入分支名 → 自动在同级目录创建独立 worktree 并直接在终端或编辑器中打开。 | Action Helper + 瞬态 Mini-Prompt：`git worktree add ../<repo>-<branch> -b <branch>` + 复用已有 `openInTerminal` / `openWithApp`。 |
| **D3. 一键清理项目缓存与构建产物** | 【全新方向】 | 选中工程目录或磁盘文件夹，右键「清理项目垃圾」：可配置清理 `.DS_Store`、`node_modules`、`target`、`.build`、`__pycache__`、`DerivedData` 等，并在通知中回报「已释放 1.8 GB 空间」。 | Action Helper：原生 Swift `FileManager` 遍历匹配 + 统计释放字节数；内置安全白名单防止误删源码。 |
| **D4. 一键启动临时静态 HTTP 文件服务器** | 【全新方向】 | 前端调试/局域网传文件神器：在任意目录右键「在此启动临时 HTTP 服务」→ 自动选空闲端口启动轻量服务，将 `http://127.0.0.1:<port>` 与局域网 IP 写入剪贴板（并在通知中提供停止入口或 15 分钟自动回收，避免破坏零常驻原则）。 | Action Helper（使用 macOS 原生 `Network.framework` `NWListener` 或拉起临时子进程），带明确自动超时退出机制。 |
| **D5. 数据格式一键美化 / 压缩 / 互转（JSON / YAML / Plist / Base64）** | 【全新方向】 | 选中 `.json` 右键「格式化美化（Pretty Print）」或「压缩为单行」；选中 `.plist`（尤其是二进制 bplist）右键「转为可读 XML / JSON」；或选中 `.env`/`.json` 校验语法合法性。 | Action Helper：`JSONSerialization`、`PropertyListSerialization`（原生支持 binary/xml plist 互转），零外部依赖。 |
| **D6. 终端可见运行模式（Run in Terminal）** | 【现有能力延伸】 | MVP 延后项。现有 Custom Action 是后台静默执行；增加一个开关「在默认终端中可见运行」，即可让右键一键触发 `npm run dev`、`docker compose up`、`pytest`、`ssh` 等交互式或长耗时开发命令。 | Action Helper：复用已适配的 Ghostty / cmux / Warp / Terminal 适配器，传入执行命令或临时 command 脚本。 |

---

### 维度 E：AI & 语义化工作流（本地隐私优先 + 云端可选）

macOS 26 (Tahoe) 正式带来了原生的 **`FoundationModels` 框架**（已验证存在于本机 `MacOSX.sdk`），让「零体积、零 API Key、零网络延迟、100% 本地隐私」的右键 AI 成为现实；同时在 macOS 14/15 上也可优雅衔接本地 Ollama / 自定义 OpenAI-compatible Endpoint 或外部 AI 客户端（Claude / ChatGPT / Raycast）：

| 候选功能 | 类别 | 核心场景与体验细节 | 技术实现与一手 API |
| :--- | :--- | :--- | :--- |
| **E1. AI 智能重命名（拯救杂乱截图与发票）** | 【全新方向】 | **最具传播力的杀手级亮点！** 选中 `截屏 2026-12-03 16.30.12.png` 或 `scan_0042.pdf`，右键「AI 智能重命名」：先用本地 `Vision` OCR / `PDFKit` 提取文字与关键实体，再交给本地 `FoundationModels`（使用 `@Generable` 强类型结构化输出 `SuggestedFilename`）或用户配置的 LLM，自动重命名为 `2026-12-03-高铁电子发票-北京至上海.pdf`（支持预览确认或直接重命名）。 | macOS 26+：`Vision` + `FoundationModels`（`SystemLanguageModel.default` + `LanguageModelSession` + `@Generable` 结构化输出）；macOS 14/15：可选接 Ollama / 自定义 LLM Endpoint。 |
| **E2. 一键总结文档 / 解释代码（写入剪贴板或浮窗）** | 【全新方向】 | 选中长 PDF、Markdown 报告、日志或源码文件，右键「AI 速读总结」或「解释这段代码 / 找潜在 Bug」，通过本地模型或配置的 API 生成精炼要点，直接弹出轻量结果卡片（支持一键复制）或写入剪贴板。 | Action Helper：`PDFKit` / 文本读取 + `FoundationModels`（或 HTTP API），大文件自动截断/分块。 |
| **E3. OCR + 一键送往 AI 助手（零配置联动）** | 【全新方向】 | 不想在 Rightly 里配置任何模型或 API Key？选中截图/PDF/代码文件，右键「提取内容并复制为 AI 提示词」或直接通过 URL Scheme / 剪贴板桥接送到 Claude Desktop、ChatGPT、Raycast AI、Cursor。 | Action Helper：`Vision` OCR / 文本读取 + 模板包装 + `NSWorkspace` / 剪贴板。完全不依赖 macOS 26，macOS 14+ 立即可用。 |
| **E4. AI 自动归类杂乱目录（Smart Organize）** | 【全新方向】 | 面对几百个文件的「下载」或「桌面」目录，右键空白处「AI 整理此目录」：读取文件名/类型/修改日期（不上传文件内容），由模型生成分组建议（如 `发票与票据/`、`安装包/`、`截图/`、`文档/`），弹出**变更预览清单**确认后一键原子移动并支持撤销日志。 | Action Helper + 瞬态预览 Sheet（借鉴 [Hazel](https://www.noodlesoft.com/) 的整理爽感，但按需触发、零常驻监听、无需手写繁琐规则）。 |
| **E5. Prompt 驱动的动态模板文件生成** | 【现有能力延伸】 | 在现有 `File Templates` 基础上，右键「AI 生成文件…」→ 弹出一行输入框（如「生成一个带 Swift 6 strict concurrency 的 Package.swift」）→ 直接在当前目录生成文件并选中。 | Action Helper + 瞬态 Mini-Prompt + `FoundationModels` / LLM。 |

---

### 维度 F：右键菜单体验与交互范式突破

除了「增加更多具体动作」，Rightly 作为**右键菜单平台**本身，还有巨大的交互范式升级空间：

| 候选功能 | 类别 | 核心场景与体验细节 | 技术实现与系统约束核查 |
| :--- | :--- | :--- | :--- |
| **F1. 动态模板变量（Dynamic File Templates）** | 【现有能力延伸】 | MVP 延后项。允许 File Template 的**文件名**和**文本内容**包含变量，如 `{{date:YYYY-MM-DD}}-{{prompt:标题}}.md`、`{{clipboard}}`、`{{dir_name}}`、`{{uuid}}`。写日报、ADR、会议纪要一气呵成。 | Action Helper 在 `copyTemplate` 阶段对文本模板做安全占位符替换；二进制模板继续走 `fcopyfile` 原样拷贝。 |
| **F2. 瞬态 Mini-Prompt / HUD（用完即毁的极简交互）** | 【全新方向】 | **突破「右键只能无参盲执行」的天花板！** 很多高频动作只差「一个用户输入」（如新建文件自定义文件名、批量重命名输入正则、新建 `git worktree` 输入分支名、AI 输入临时指令）。右键触发后，在鼠标/屏幕中央弹出一个类似 Spotlight 的极简单行浮窗，回车执行、Esc 取消，**关闭即销毁进程，严格维持 0 MB 常驻**。 | 在 `ActionHelper` 检测到需要 UI 输入时，按需拉起独立轻量 `.accessory` UI 进程（或 Host App 的 `--prompt` 瞬态模式），输入完成后回传结果并立即 `exit(0)`，不污染 Action Helper 的无头冷启性能。 |
| **F3. Finder 工具栏按钮（`.toolbarItemMenu`）** | 【现有能力延伸】 | 依据本地 `FinderSync.h`（L151、L216–228）验证：实现 `toolbarItemName`、`toolbarItemImage`、`toolbarItemToolTip` 并在 `menu(for:)` 响应 `.toolbarItemMenu`，可在 Finder 顶部工具栏挂载一个 Rightly 快捷下拉按钮。**核心价值**：Apple 明确文档说明，即使当前目录不在 `directoryURLs` 范围内（如某些受限或特殊视图），工具栏菜单**总是**会被调用，可作为独立第三 `MenuSurface`（`.toolbar`）。 | Finder Extension 纯内存渲染，与现有 `.finderWindow` / `.sidebar` 架构天然同构；支持用户自由配置工具栏专属精简菜单。 |
| **F4. 动态上下文子菜单（收藏目录快捷移动/复制）** | 【现有能力延伸】 | MVP 延后项（参考 [iRightMouse](https://www.irightmouse.com/) 的「发送到」与 [Context Menu](https://langui.net/)）。配置一组常用目录（如 `~/Downloads`、`~/Projects`、归档盘），右键选中文件时动态展开「移动到 → / 复制到 →」子菜单，一步归位，免去开双窗口拖拽。 | 收藏目录列表存入 `config.json`（纯内存快照，不破坏 < 1 ms 渲染）；执行交由 Action Helper 的 `FileManager.moveItem` / `copyItem`（含同名冲突保护）。 |
| **F5. 下一代 `SelectionContext` 规则引擎** | 【现有能力延伸】 | 现有规则仅支持目标类型 + 数量 + 扩展名。可在**保持零磁盘 I/O（< 1 ms）**的前提下扩展：<br>1. **`UTType` 语义层级匹配**：如直接选「所有图片（`public.image`）」「所有源码（`public.source-code`）」「所有压缩包（`public.archive`）」，通过 `UTType(filenameExtension:)?.conforms(to:)` 预计算缓存匹配，告别手写 15 个扩展名！<br>2. **文件名/路径正则匹配**：纯内存匹配文件名（如 `^Dockerfile`、`\.test\.ts$`）或父路径（如仅在 `~/Projects/*` 下显示开发工具组）。<br>3. **审慎评估目录特征探针**（如是否含 `.git` / `package.json`）：严禁在 `menu(for:)` 同步遍历磁盘！若要做，只能通过 `beginObservingDirectory(at:)` 异步探测 + 轻量 LRU 缓存实现（且沙盒内无法读未授权目录内容，故**仅限通过路径模式或 Action 执行期判断**，详见下方风险分析）。 | `UniformTypeIdentifiers` 框架 `UTType.conforms(to:)` 配合 `FinderMenuSnapshot` 预热缓存（与现有 `isPackage` 缓存机制完全一致！）；正则对象在快照加载时预编译 `Regex`。 |
| **F6. 动作流水线（Action Pipeline / Macro）** | 【全新方向】 | 允许用户在 Host App 中把多个 Built-in / Custom Action 串联成一条右键命令。例如：「**发图前一键处理**」= `压缩缩放至 1920px` → `清除 EXIF/GPS` → `复制图片到剪贴板`；或「**截图转笔记**」= `Vision OCR` → `AI 整理为 Markdown` → `写入剪贴板`。 | `RightlyCore` 新增 `pipeline(steps:)` 编排模型，Action Helper 顺序传递上一步的输出 URL / 文本给下一步。 |
| **F7. 社区 Action Pack（配方商店 / 一键导入包）** | 【全新方向】 | 现有 JSON 导入导出是「全量替换整个配置」，不适合分享单个好用的动作。引入轻量 `.rightlypack`（纯 JSON 片段 + 可选模板文件），允许社区分享「前端开发包」「设计师修图包」「学术 PDF 包」「Git Worktree 套件」，导入时**增量合并**而非覆盖，并沿用现有的 Custom Action 默认禁用安全审查机制。 | 复用并扩展现有 `ConfigImportReview`，将导入粒度从整份配置细化到单个 `MenuNode` / `MenuGroup`。 |
| **F8. 关于 `FinderSync` 徽章（Badges）的冷静评估** | 【架构红线警示】 | 虽然 `FIFinderSyncController` 提供 `setBadgeImage` / `requestBadgeIdentifier(for:)`（如给 Git 仓库或已暂存文件打角标），但正如 [01-findersync-capabilities-and-limits.md](01-findersync-capabilities-and-limits.md) 所述，一旦覆写 `requestBadgeIdentifier(for:)`，监控 `/` 会导致 Finder 为每个可见文件频繁触发 XPC 请求，带来显著 CPU/电量与 Jetsam 风险。**结论：不建议作为通用功能开启**；仅在极端特定场景（如仅对显式加入「暂存区」的极少数 URL 主动调用 `setBadgeIdentifier` 且不实现全局回调）下才可考虑验证。 | `FinderSync.h` L52–71, L210。 |

---

### 维度 G：系统协作与跨端流转

| 候选功能 | 类别 | 核心场景与体验细节 | 技术实现与一手 API |
| :--- | :--- | :--- | :--- |
| **G1. 原生 macOS Shortcuts（快捷指令）深度桥接** | 【全新方向】 | macOS 用户已有大量现成的 Apple Shortcuts（同步到备忘录、上传图床、发给飞书/Notion、调用第三方 App Intent）。Rightly 在 Host App 中通过 `/usr/bin/shortcuts list` 读取用户已有快捷指令列表，一键绑定为 Finder 右键项，点击时把选中文件路径作为输入喂给对应快捷指令！ | Action Helper：直接调用 macOS 内置 `/usr/bin/shortcuts run "<Name>" -i <file1> ...`（已在本机验证 `/usr/bin/shortcuts` 可用）。**瞬间为 Rightly 接入整个 Apple Shortcuts 生态，零维护成本！** |
| **G2. 零常驻版「跨目录暂存区 / Shelf」** | 【全新方向】 | **对标 [Dropover](https://dropoverapp.com/) 但坚持 0 MB 常驻！** 用户在目录 A 右键「加入 Rightly 暂存区」、去目录 B 再右键「加入暂存区」——实际只是把路径列表追加到 App Group 的轻量 `shelf.json` 并发送 Darwin Notification 刷新菜单快照！此时任意目录右键菜单中动态出现「暂存区（已收 5 项）▸」子菜单，支持：**全部移动到此处 / 复制到此处 / 打包为 ZIP / AirDrop 分享 / 清空暂存区**。全程无悬浮窗、0 MB 驻留！ | Finder Extension 内存快照 + App Group `shelf.json` + Action Helper 批量执行。极度契合 Rightly 的轻量化哲学！ |
| **G3. 快捷系统分享（AirDrop / 邮件 / 备忘录）** | 【全新方向】 | 把高频分享目标（尤其是 **AirDrop**）直接提到顶级右键菜单，省去滑入系统「共享 ▸」二级菜单的繁琐操作。 | Action Helper 按需拉起轻量 `.accessory` UI 上下文调用 `NSSharingService(named: .sendViaAirDrop)` / `composeEmail` 执行 `perform(withItems: urls)`，完成后退出。 |
| **G4. 局域网「扫码传手机」（瞬态 HTTP + 二维码）** | 【全新方向】 | 给 Android 手机、Windows 同事或 iPad 快速传一个大文件，AirDrop 不通、微信限大小。右键「生成局域网扫码下载」→ 启动临时 `NWListener` 单文件下载服务 + 用 `CoreImage` 弹出一个极简二维码浮窗，手机扫码直下，下载完成或关闭浮窗即销毁服务。 | Action Helper + `Network.framework` + `CIQRCodeGenerator` + 瞬态浮窗。零云端中转、全速局域网直传、用完即毁。 |

---

## 3. 全景落地评估矩阵

> 架构归属图例：
> - **Zero-IPC**：直接在沙盒内 `Finder Extension` 完成（< 1 ms）
> - **Action Helper**：经 XPC 唤醒无头 `Action Helper` 执行（~10–30 ms，空闲 30s 退出）
> - **Transient UI**：按需拉起瞬态 `.accessory` 浮窗/面板，关闭即 `exit(0)`（维持 0 MB 常驻）
> - **Core / Schema**：配置模型、`SelectionContext` 或 Host App 编辑器能力升级

| 编号 | 功能方向 | 架构归属 | DNA 契合度 | 技术风险与系统限制（一手依据） | 优先级 |
| :--- | :--- | :--- | :---: | :--- | :---: |
| **A1** | 多格式路径/URL/Markdown 复制 | Zero-IPC | ⭐⭐⭐⭐⭐ | 无风险；纯字符串操作，0 权限 0 延迟 | **P0 必做** |
| **F5** | `UTType` 层级 + 文件名正则上下文规则 | Core / FinderSync | ⭐⭐⭐⭐⭐ | 须预热 `UTType` 缓存与预编译正则，严禁 `menu(for:)` 磁盘 I/O | **P0 必做** |
| **F1** | File Template 动态变量（`{{date}}`/`{{clipboard}}`） | Action Helper | ⭐⭐⭐⭐⭐ | 仅对文本模板做替换，二进制模板保持 `fcopyfile` 原子拷贝 | **P0 必做** |
| **G1** | macOS Shortcuts（快捷指令）原生桥接 | Action Helper | ⭐⭐⭐⭐⭐ | 依赖 `/usr/bin/shortcuts`，复杂快捷指令首次可能触发系统 TCC 确认 | **P0 必做** |
| **F7** | 增量式社区 Action Pack（`.rightlypack`） | Core / Host App | ⭐⭐⭐⭐⭐ | 复用 `ConfigImportReview`，导入脚本默认禁用防供应链风险 | **P0 必做** |
| **B2** | 一键解除 `com.apple.quarantine` + `chmod +x` | Action Helper | ⭐⭐⭐⭐⭐ | `removexattr` 原生稳定；受 SIP 保护目录会返回 `EPERM`，通知提示即可 | **P0 必做** |
| **C1–C2** | `ImageIO` 图片转格式 / 压缩 / 去 EXIF 隐私 | Action Helper | ⭐⭐⭐⭐⭐ | 0 外部依赖；批量大图需控并发数防内存峰值 | **P1 差异化** |
| **C3–C4** | `Vision` 本地 OCR + 一键 AI 抠图去背景 | Action Helper | ⭐⭐⭐⭐⭐ | `VNGenerateForegroundInstanceMaskRequest` 需 macOS 14+（完全吻合 Rightly 最低系统要求！） | **P1 差异化** |
| **C6** | `PDFKit` 合并 / 拆分 / 转图片 / 加密 | Action Helper | ⭐⭐⭐⭐⭐ | 纯原生零体积；超大 PDF 逐页渲染需 `autoreleasepool` 控内存 | **P1 差异化** |
| **F3** | Finder 工具栏按钮（`.toolbarItemMenu`） | FinderSync / Core | ⭐⭐⭐⭐⭐ | `FinderSync.h` 原生支持，须处理 `targetedURL == nil` 防空边界 | **P1 差异化** |
| **F4** | 收藏目录快捷「移动到 / 复制到」 | Core / Action Helper | ⭐⭐⭐⭐⭐ | 纯内存渲染，跨卷移动注意原子性与同名冲突处理 | **P1 差异化** |
| **D1** | 复制 Git 相对路径 & 一键打开 GitHub/GitLab | Action Helper | ⭐⭐⭐⭐⭐ | 需兼容 GitHub/GitLab/SSH/HTTPS remote URL 解析与 submodule `.git` 文件 | **P1 差异化** |
| **A2–A5** | 复制文件内容 / Base64 / 图片位图 / SHA-256 / 代码块 | Action Helper | ⭐⭐⭐⭐☆ | 受沙盒限制不能做 Zero-IPC，须走 XPC；大文件须加体积上限保护 | **P1 差异化** |
| **B1** | APFS 零拷贝瞬时克隆（`clonefile`） | Action Helper | ⭐⭐⭐⭐⭐ | 仅限同一 APFS 卷内生效，跨卷或 exFAT 返回 `EXDEV`/`ENOTSUP` 需友好降级 | **P1 差异化** |
| **B4–B7** | 软链接、Finder Tags、iCloud 下载/释放、拆包 | Action Helper | ⭐⭐⭐⭐☆ | `evictUbiquitousItem` 仅对 iCloud 项有效；隐藏 `.` 文件不可通过 `isHiddenKey` 取消 | **P1 差异化** |
| **D6** | Custom Action 在终端窗口中可见运行 | Action Helper | ⭐⭐⭐⭐☆ | 不同终端传命令参数语法略有差异，需按已适配终端分别封装 | **P1 差异化** |
| **G2** | 零常驻「跨目录暂存区（Shelf）」 | FinderSync + Helper | ⭐⭐⭐⭐⭐ | 利用 App Group `shelf.json` + Darwin Notification，动态菜单需注意多实例并发读写锁 | **P1 差异化** |
| **F2** | 瞬态 Mini-Prompt / HUD（用完即毁） | Transient UI | ⭐⭐⭐⭐☆ | 需谨慎设计焦点抢占与快速退出机制，避免拖慢无头 Action Helper 冷启 | **P2 探索脑洞** |
| **E1–E4** | 本地 `FoundationModels` AI 智能重命名 / 总结 / 整理 | Action Helper + Transient UI | ⭐⭐⭐⭐☆ | `FoundationModels` 要求 macOS 26+ 且开启 Apple Intelligence；需做好 `availability` 降级与自定义 Endpoint 兼容 | **P2 探索脑洞** |
| **D2** | 一键 `git worktree` 创建与打开 | Action Helper + Transient UI | ⭐⭐⭐⭐☆ | 依赖用户输入分支名（需 F2 瞬态输入框）与本地 `git` CLI | **P2 探索脑洞** |
| **F6** | 动作流水线（Action Pipeline / Macro） | Core / Action Helper | ⭐⭐⭐⭐☆ | 需设计清晰的数据契约（文件 URL 列表 ↔ 文本），避免 UI 复杂度过高 | **P2 探索脑洞** |
| **C7** | `AVFoundation` 提取音频 / 转 GIF / 压缩 | Action Helper | ⭐⭐⭐☆☆ | 长视频转码耗时长，需进度通知与取消机制，避免被误认卡死 | **P2 探索脑洞** |
| **G4** | 局域网「扫码传手机」（瞬态 HTTP + QR） | Helper + Transient UI | ⭐⭐⭐☆☆ | 需处理 macOS 本地网络权限（macOS 15 Local Network Privacy）与超时自动关停 | **P2 探索脑洞** |
| **G3** | `NSSharingService` 快捷 AirDrop | Transient UI | ⭐⭐⭐☆☆ | Headless LaunchAgent 直接弹 AirDrop 面板可能遇到窗口层级问题，需 `.accessory` UI 承载 | **P2 探索脑洞** |
| **F8** | 全局 Finder 徽章（`requestBadgeIdentifier`） | FinderSync | ⭐☆☆☆☆ | **不推荐**：监控 `/` 时会引发海量 XPC 请求，破坏轻量化与电池续航 | **暂不建议** |

---

## 4. 分层演进路线图与产品架构建议

要让 Rightly 既「强大到让人惊叹」又「永远保持 < 10 MB 和 0 MB 常驻」，最关键的策略是**严格区分三层能力载体**：

### 第一层：做进核心的「平台级扩展」（提升上限，四两拨千斤）
1. **升级 `SelectionContext`**：引入 `UTType` 语义层级匹配（图片/视频/音频/PDF/代码/压缩包）+ 文件名/路径正则匹配（纯内存预计算，不牺牲 < 1 ms）。
2. **引入 `.rightlypack` 增量分享包**：让 Rightly 从「个人工具」进化为「可分享的效率生态」，80% 的长尾极客需求（清理 `node_modules`、Docker、JSON 格式化、特定 CLI 封装）都可以用官方预置或社区 Action Pack 解决，**无需把核心代码库写重**。
3. **接入 `/usr/bin/shortcuts` 与第三个 Surface（`.toolbarItemMenu`）**：用极小工程量同时补齐 Apple 生态自动化与工具栏入口。
4. **规划「瞬态 UI 通道（Transient UI）」**：为未来的 AI 重命名预览、正则批量重命名、自定义文件名输入、扫码传文件提供统一的「按需拉起 → 交互 → 立即 `exit(0)`」基础设施。

### 第二层：做进原生 Built-in Actions 的「杀手级差异化功能」（压榨 macOS 原生框架，零依赖）
- **第一阶段（v1.1 务实高频）**：
  - 扩展 `Copy Path` 格式（`file://`、`~` 路径、Markdown 链接、无扩展名文件名）— Zero-IPC
  - `File Templates` 动态变量（`{{date}}`、`{{clipboard}}`）
  - 收藏目录「移动到 / 复制到」
  - 系统小黑科技套装：解除隔离（`com.apple.quarantine`）、`chmod +x`、APFS 零拷贝克隆、创建符号链接
  - Custom Action「在终端中可见运行」
- **第二阶段（v1.2 原生多媒体与效率王牌）**：
  - **本地 Vision 套件**：本地 OCR 复制文字、**一键本地 AI 抠图去背景**（`VNGenerateForegroundInstanceMaskRequest`）、二维码解析
  - **本地 ImageIO 套件**：批量格式转换/压缩/缩略图、一键剥离 EXIF/GPS 隐私
  - **本地 PDFKit 套件**：多文件合并 PDF、PDF 转图片、提取文本
  - **零常驻「跨目录暂存区（Shelf）」**
- **第三阶段（v2.0 语义化与交互跃迁）**：
  - 瞬态 Mini-Prompt / 预览浮窗基础设施
  - **AI 原生工作流**：macOS 26 `FoundationModels` 本地隐私推理（智能重命名截图/发票、文档速读、目录智能整理预览）+ 自定义 LLM Endpoint 兼容
  - 动作流水线（Pipeline）与局域网扫码直传

### 第三层：官方精选 Action Pack（零二进制膨胀，即装即用）
将依赖外部开发工具链或偏垂类的动作做成官方维护的 `.rightlypack` 配方库（用户按需一键导入）：
- **Git 开发者包**：复制仓库相对路径、在 GitHub/GitLab 打开、快速 `git status`、创建 `git worktree`
- **前端/全栈清理包**：一键清理 `node_modules` / `.DS_Store` / `.build` / `DerivedData`、启动临时静态服务
- **文本与数据格式包**：JSON/YAML/Plist 美化互转、复制为 Markdown 代码块、计算 SHA-256

---

## 5. 参考来源（Primary Sources）

### 仓库内一手文档与源码
1. [README.zh-CN.md](../../../README.zh-CN.md) — Rightly 性能指标、三进程架构与已实现功能清单
2. [GLOSSARY.md](../../../GLOSSARY.md) — 领域术语定义
3. [docs/adr/0001-lightweight-process-and-ipc-architecture.md](../../../docs/adr/0001-lightweight-process-and-ipc-architecture.md) — 轻量三进程与读写分离 IPC 决策
4. [01-findersync-capabilities-and-limits.md](01-findersync-capabilities-and-limits.md) — FinderSync 沙盒、跨 XPC 裁剪与性能边界调研
5. [finder-context-menu/spec.md](../spec.md) & [finder-sidebar-menu/spec.md](../../finder-sidebar-menu/spec.md) — MVP 与侧边栏右键菜单规格
6. 核心源码：[MenuNode.swift](../../../Packages/RightlyCore/Sources/RightlyCore/MenuNode.swift)、[ActionExecutor.swift](../../../Packages/RightlyCore/Sources/RightlyCore/ActionExecutor.swift)、[SelectionContext.swift](../../../Packages/RightlyCore/Sources/RightlyCore/SelectionContext.swift)、[FinderSync.swift](../../../RightlyFinderExtension/FinderSync.swift)、[FinderMenu.swift](../../../RightlyFinderExtension/FinderMenu.swift)、[RightlyActionHelper/main.swift](../../../RightlyActionHelper/main.swift)

### Apple 官方框架与本机 SDK 一手头文件
7. 本机 SDK 头文件验证（`/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`）：
   - `System/Library/Frameworks/FinderSync.framework/Headers/FinderSync.h`（`FIMenuKind`、`toolbarItemName`/`Image`/`ToolTip`、`requestBadgeIdentifierForURL:`）
   - `usr/include/sys/clonefile.h`（`clonefile` / `clonefileat` / `CLONE_NOFOLLOW`）
   - `usr/include/sys/xattr.h`（`getxattr` / `setxattr` / `removexattr` / `listxattr`）
   - `System/Library/Frameworks/Vision.framework/Headers/`（`VNRecognizeTextRequest.h`、`VNGenerateForegroundInstanceMaskRequest.h`、`VNDetectBarcodesRequest.h`、`VNDetectDocumentSegmentationRequest.h`）
   - `System/Library/Frameworks/FoundationModels.framework`（macOS 26 Tahoe 原生本地语言模型框架）
8. Apple Developer Documentation — [FinderSync (`FIFinderSyncProtocol`)](https://developer.apple.com/documentation/findersync/fifindersyncprotocol)
9. Apple Developer Documentation — [Foundation Models (`SystemLanguageModel` / `LanguageModelSession`)](https://developer.apple.com/documentation/foundationmodels)
10. Apple Developer Documentation — [Vision (`VNRecognizeTextRequest` / `VNGenerateForegroundInstanceMaskRequest`)](https://developer.apple.com/documentation/vision)
11. Apple Developer Documentation — [ImageIO (`CGImageDestination`)](https://developer.apple.com/documentation/imageio/cgimagedestination) & [PDFKit (`PDFDocument`)](https://developer.apple.com/documentation/pdfkit/pdfdocument)
12. Apple Developer Documentation — [AVFoundation (`AVAssetExportSession`)](https://developer.apple.com/documentation/avfoundation/avassetexportsession) & [Core Image (`CIQRCodeGenerator`)](https://developer.apple.com/documentation/coreimage/ciqrcodegenerator)
13. Apple Developer Documentation — [FileManager Ubiquitous Items (`evictUbiquitousItem` / `startDownloadingUbiquitousItem`)](https://developer.apple.com/documentation/foundation/filemanager) & [URLResourceKey (`tagNamesKey` / `isHiddenKey` / `isUserImmutableKey`)](https://developer.apple.com/documentation/foundation/urlresourcekey)
14. Apple Developer Documentation — [UniformTypeIdentifiers (`UTType.conforms(to:)`)](https://developer.apple.com/documentation/uniformtypeidentifiers/uttype) & [AppKit (`NSSharingService`)](https://developer.apple.com/documentation/appkit/nssharingservice)
15. macOS 内置 CLI 实测验证：`/usr/bin/shortcuts`（`shortcuts run` / `shortcuts list`）

### 同类 macOS 效率工具场景参考
16. [OpenInTerminal (GitHub: Ji4n1ng/OpenInTerminal)](https://github.com/Ji4n1ng/OpenInTerminal) — Finder 工具栏与右键打开终端/编辑器模式
17. [iRightMouse](https://www.irightmouse.com/) — 传统 Finder 右键增强（新建文件、哈希校验、发送到常用目录、剪切板增强）
18. [Context Menu (Langui)](https://langui.net/) — 自定义右键脚本与常用目录操作
19. [Dropover](https://dropoverapp.com/) — 跨目录文件收集「暂存区（Shelf）」交互范式
20. [Hazel (Noodlesoft)](https://www.noodlesoft.com/) — 规则驱动的目录自动化整理理念
21. [Permute (Charlie Monroe)](https://software.charliemonroe.net/permute/) — 轻量级本地媒体格式转换场景
22. [Raycast](https://www.raycast.com/) — 社区扩展生态与瞬态命令输入交互范式
