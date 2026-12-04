<div align="center">

# Rightly

轻量、零常驻开销的纯原生 **macOS 访达（Finder）右键菜单**自定义工具——支持**右键新建文件**、**在终端/编辑器中打开**、**拷贝路径**及**自定义脚本**，静默内存 **0 MB**。

[![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white)](https://github.com/Fan-Zhou/rightly/releases)
[![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-F05138?logo=swift&logoColor=white)](#架构设计)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Release](https://img.shields.io/github/v/release/Fan-Zhou/rightly)](https://github.com/Fan-Zhou/rightly/releases)

[下载安装](https://github.com/Fan-Zhou/rightly/releases) · [主要功能](#主要功能) · [方案对比](#方案对比) · [架构设计](#架构设计) · [源码构建](#开发与构建) · [English](README.md)

</div>

<br />

<p align="center">
  <img src="docs/assets/finder-demo.svg" alt="Rightly 智能上下文 macOS 访达 Finder 右键菜单演示" width="100%" />
</p>

## 为什么选择 Rightly

大多数 macOS 访达右键工具需要常驻菜单栏进程（占用 25–50 MB 内存），或在每次触发动作时冷启动 GUI 主程序。Rightly 按「零常驻开销」设计：

| 指标 | Rightly | 实现方式 |
| :--- | :--- | :--- |
| **静默内存** | **0 MB** | Host App 关闭窗口即退出，无菜单栏图标；Action Helper 空闲 30 秒自动退出。 |
| **右键渲染** | **< 1 ms** | `FinderSync` 仅读取内存快照（`FinderMenuSnapshot`），零磁盘 I/O、零 IPC。 |
| **动作冷启** | **~10–30 ms** | 通过 `SMAppService.agent` XPC Mach Service 按需拉起（对比 URL Scheme 冷启 GUI 需 150–400 ms）。 |
| **剪贴板动作** | **0 IPC** | 拷贝路径、拷贝文件名直接在扩展进程内完成，不唤醒任何后台进程。 |
| **安装包体积** | **< 10 MB** | 纯 Swift / SwiftUI / AppKit 通用二进制（Apple Silicon + Intel），仅 1 个外部依赖（[Sparkle](https://sparkle-project.org/)）。 |

## 主要功能

将日常所需的访达（Finder）右键增强功能集中在一个轻量开源的 `FinderSync` 扩展中：

- **右键新建文件** — 基于可复用 File Templates 一键新建 Markdown、代码或文档文件，采用 `fcopyfile` + `renamex_np(RENAME_EXCL)` 原子落盘与自动重名递增，创建后自动在 Finder 中选中。
- **在终端中打开** — 右键文件夹、文件或空白处直接打开终端，自动探测 Ghostty、cmux、Warp、Terminal.app，也支持指定任意终端。
- **在编辑器 / 应用中打开** — 自动探测 OpenIDEA、VS Code、Sublime Text、Xcode、IntelliJ IDEA、WebStorm、PyCharm、GoLand，支持任意 `.app`。
- **拷贝路径 / 拷贝文件名** — 支持普通路径与 Shell 单引号转义路径，多选按行拼接，Zero-IPC 瞬时完成。
- **自定义脚本（Shell / Python / AppleScript）** — 支持任意解释器（`/bin/zsh`、`/bin/bash`、`python3`、`/usr/bin/osascript`），独立进程组隔离与超时清理，内置测试运行器，支持 `silent` / `notify` / `clipboard` 三种输出模式。
- **智能上下文过滤（`Selection Context`）** — 按目标类型（空白处 / 文件 / 文件夹）、选中数量（任意 / 单选 / 多选）与扩展名控制每个菜单项或分组的显隐；自动识别 macOS Package（如 `.app`、`.xcodeproj`）并按文件处理。
- **全存储卷支持** — 覆盖本地磁盘、iCloud Drive、`CloudStorage` 云盘、热插拔外置磁盘，以及按需开启的网络卷。
- **原生体验** — 多级子菜单、分隔线、SF Symbols 与原生应用图标、带 Schema 版本校验与损坏备份恢复的 JSON 导入导出、Sparkle EdDSA 签名更新、中英双语界面。

<details>
<summary><strong>自定义脚本环境变量与实用配方</strong></summary>

脚本默认以当前 Finder 目录为工作目录（`cwd`），所有选中路径会作为位置参数 `"$@"` 传入，同时提供以下环境变量：

| 变量名 | 说明 |
| :--- | :--- |
| `RIGHTLY_DIR` | 当前 Finder 目录路径 |
| `RIGHTLY_FIRST_PATH` | 第一个选中项路径（空白处右键为空） |
| `RIGHTLY_PATHS` | 所有选中项路径（换行符分隔） |
| `RIGHTLY_COUNT` | 选中项数量 |

```zsh
# 配方 1：将选中文件压缩至当前目录
zip -rq "${RIGHTLY_DIR}/Archive.zip" "$@"
```

```zsh
# 配方 2：计算选中文件的 SHA-256 哈希并复制（输出模式设为 clipboard）
shasum -a 256 "$RIGHTLY_FIRST_PATH" | awk '{print $1}'
```

欢迎在 [GitHub Discussions](https://github.com/Fan-Zhou/rightly/discussions) 交流与分享更多右键脚本配方。

</details>

## 方案对比

如果你正在寻找**超级右键（iRightMouse）**等常驻工具，或 **NewFileMenu / OpenInTerminal** 等单一功能小工具的轻量开源替代品：

| | 常驻菜单栏右键工具 | 单功能小工具 | Rightly |
| :--- | :--- | :--- | :--- |
| **静默内存** | 常驻 25–50 MB | 每个工具各占 15–30 MB | **0 MB**（无菜单栏常驻进程） |
| **内置能力** | 预设为主 | 单一功能 | **新建文件 + 终端 + 编辑器 + 拷贝路径** |
| **自定义扩展** | 有限或不支持 | 不支持 | **Shell / Python / AppleScript + 上下文规则** |
| **开源与技术栈** | 多为闭源或付费 | 视项目而定 | **纯 SwiftUI + AppKit 原生开发，MIT 开源** |

## 架构设计

Rightly 将运行时职责拆分为三个最小组件，通过读写分离的 IPC 协同工作（详见 [ADR-0001](docs/adr/0001-lightweight-process-and-ipc-architecture.md)）：

<p align="center">
  <img src="docs/assets/architecture.svg" alt="Rightly 三进程按需架构图" width="100%" />
</p>

1. **Host App（`Rightly.app`）** — 非驻留的 SwiftUI 配置界面，用于编排 Menu Layout、管理 File Templates 与诊断状态，关闭窗口即退出。
2. **Finder Extension（`FinderSync`）** — 沙盒内运行，通过 App Group + Darwin Notification 同步配置；纯内存渲染右键菜单，并零 IPC 执行剪贴板操作。
3. **Action Helper（`SMAppService.agent`）** — 非沙盒按需进程（不设置 `RunAtLoad`）。通过 `SecCode` 校验调用方 Team ID 与 Bundle ID 后执行文件、应用拉起与脚本动作，空闲 30 秒自动退出回落至 0 MB。

## 安装

需要 **macOS 14.0 (Sonoma)** 及以上版本（支持 Apple Silicon 与 Intel）。

### 直接下载 DMG

1. 前往 [GitHub Releases](https://github.com/Fan-Zhou/rightly/releases) 下载 `Rightly-<version>.dmg`。
2. 将 **Rightly.app** 拖入 `/Applications` 并打开一次。
3. 按窗口内引导在「系统设置 → 隐私与安全性 → 扩展 → 访达」中启用 **Rightly**，并允许一次性注册按需运行的 Action Helper 登录项。
4. 配置完成后直接关闭窗口即可，菜单立即生效且不驻留后台。

### Homebrew

可通过官方 Tap（[`Fan-Zhou/homebrew-tap`](https://github.com/Fan-Zhou/homebrew-tap)，配方同步于 [`Casks/rightly.rb`](Casks/rightly.rb)）一键安装：

```bash
brew install --cask fan-zhou/tap/rightly
brew uninstall --cask --zap rightly   # 彻底卸载并清理 App Group 配置
```

> **权限与隐私：** 所有配置均保存在本地 App Group 容器中，无任何遥测上报；仅需访达扩展与按需登录项两项系统权限。

## 常见问题

<details>
<summary><strong>为什么在访达右键后没有看到 Rightly 菜单？</strong></summary>

请确认已在 **系统设置 → 隐私与安全性 → 扩展 → 访达**（或新版 macOS 的「已添加的扩展 → 访达」）中勾选 **Rightly**。如果同时安装了其他网盘等 FinderSync 扩展，系统可能限制同一目录的扩展数量，可在扩展设置中调整或重新打开一次访达窗口。

</details>

<details>
<summary><strong>Rightly 会在后台一直运行吗？</strong></summary>

不会。关闭 `Rightly.app` 窗口后主程序会立刻退出；按需拉起的 `Action Helper` 会在执行动作并空闲 30 秒后自动退出，使常驻内存开销保持在 **0 MB**。

</details>

## 开发与构建

需要 Xcode 16+ 与 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。

```bash
make generate                 # 生成 Rightly.xcodeproj
make test                     # 运行 RightlyCore 单元测试
make smoke                    # 无签名通用架构冒烟构建
Scripts/release.sh --dry-run  # 构建未签名 Universal DMG（含 10 MB 体积检查）
```

## 相关文档与社区

- [GLOSSARY.md](GLOSSARY.md) — 项目领域术语表
- [docs/adr/0001-lightweight-process-and-ipc-architecture.md](docs/adr/0001-lightweight-process-and-ipc-architecture.md) — 三进程与读写分离 IPC 架构决策
- [docs/sparkle-updates.md](docs/sparkle-updates.md) — 签名、公证与 Sparkle 发布指南
- [GitHub Discussions](https://github.com/Fan-Zhou/rightly/discussions) — 自定义脚本配方交流与建议
- [MIT License](LICENSE)
