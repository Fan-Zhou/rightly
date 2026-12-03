<div align="center">

# Rightly

轻量、纯原生的 macOS Finder 右键菜单自定义工具。

[下载安装](https://github.com/Fan-Zhou/rightly/releases) · [架构设计](#架构设计) · [源码构建](#开发与构建) · [English](README.md)

</div>

<br />

<p align="center">
  <img src="docs/assets/finder-demo.svg" alt="Rightly 智能上下文 Finder 右键菜单演示" width="100%" />
</p>

## 为什么选择 Rightly

大多数访达右键工具需要常驻菜单栏进程（占用 25–50 MB 内存），或在每次触发动作时冷启动 GUI 主程序。Rightly 按「零常驻开销」设计：

| 指标 | Rightly | 实现方式 |
| :--- | :--- | :--- |
| **静默内存** | **0 MB** | Host App 关闭窗口即退出，无菜单栏图标；Action Helper 空闲 30 秒自动退出。 |
| **右键渲染** | **< 1 ms** | `FinderSync` 仅读取内存快照（`FinderMenuSnapshot`），零磁盘 I/O、零 IPC。 |
| **动作冷启** | **~10–30 ms** | 通过 `SMAppService.agent` XPC Mach Service 按需拉起（对比 URL Scheme 冷启 GUI 需 150–400 ms）。 |
| **剪贴板动作** | **0 IPC** | 拷贝路径、拷贝文件名直接在扩展进程内完成，不唤醒任何后台进程。 |
| **安装包体积** | **< 10 MB** | 纯 Swift / SwiftUI / AppKit 通用二进制（Apple Silicon + Intel），仅 1 个外部依赖（[Sparkle](https://sparkle-project.org/)）。 |

## 架构设计

Rightly 将运行时职责拆分为三个最小组件，通过读写分离的 IPC 协同工作（详见 [ADR-0001](docs/adr/0001-lightweight-process-and-ipc-architecture.md)）：

<p align="center">
  <img src="docs/assets/architecture.svg" alt="Rightly 三进程按需架构图" width="100%" />
</p>

1. **Host App（`Rightly.app`）** — 非驻留的 SwiftUI 配置界面，用于编排 Menu Layout、管理 File Templates 与诊断状态，关闭窗口即退出。
2. **Finder Extension（`FinderSync`）** — 沙盒内运行，通过 App Group + Darwin Notification 同步配置；纯内存渲染右键菜单，并零 IPC 执行剪贴板操作。
3. **Action Helper（`SMAppService.agent`）** — 非沙盒按需进程（不设置 `RunAtLoad`）。通过 `SecCode` 校验调用方 Team ID 与 Bundle ID 后执行文件、应用拉起与脚本动作，空闲 30 秒自动退出回落至 0 MB。

## 主要功能

- **智能上下文过滤（`Selection Context`）** — 按目标类型（空白处 / 文件 / 文件夹）、选中数量（任意 / 单选 / 多选）与扩展名控制每个菜单项或分组的显隐；自动识别 macOS Package（如 `.app`、`.xcodeproj`）并按文件处理。
- **内置动作**
  - **新建文件** — 基于可复用 File Templates 创建文件，采用 `fcopyfile` + `renamex_np(RENAME_EXCL)` 原子落盘与自动重名递增，创建后自动在 Finder 中选中。
  - **在终端中打开** — 自动探测 Ghostty、cmux、Warp、Terminal.app，也支持指定任意终端。
  - **在编辑器 / 应用中打开** — 自动探测 OpenIDEA、VS Code、Sublime Text、Xcode、IntelliJ IDEA、WebStorm、PyCharm、GoLand，支持任意 `.app`。
  - **拷贝路径 / 拷贝文件名** — 支持普通路径与 Shell 单引号转义路径，多选按行拼接，Zero-IPC 瞬时完成。
- **自定义脚本（Shell & AppleScript）** — 支持任意解释器（`/bin/zsh`、`/bin/bash`、`python3`、`/usr/bin/osascript`），独立进程组隔离与超时清理，内置测试运行器，支持 `silent` / `notify` / `clipboard` 三种输出模式。
- **全存储卷支持** — 覆盖本地磁盘、iCloud Drive、`CloudStorage` 云盘、热插拔外置磁盘，以及按需开启的网络卷。
- **原生体验** — 多级子菜单、分隔线、SF Symbols 与原生应用图标、带 Schema 版本校验与损坏备份恢复的 JSON 导入导出、Sparkle EdDSA 签名更新、中英双语界面。

<details>
<summary><strong>自定义脚本环境变量与示例</strong></summary>

脚本默认以当前 Finder 目录为工作目录（`cwd`），所有选中路径会作为位置参数 `"$@"` 传入，同时提供以下环境变量：

| 变量名 | 说明 |
| :--- | :--- |
| `RIGHTLY_DIR` | 当前 Finder 目录路径 |
| `RIGHTLY_FIRST_PATH` | 第一个选中项路径（空白处右键为空） |
| `RIGHTLY_PATHS` | 所有选中项路径（换行符分隔） |
| `RIGHTLY_COUNT` | 选中项数量 |

```zsh
# 示例：将选中文件压缩至当前目录
zip -rq "${RIGHTLY_DIR}/Archive.zip" "$@"
```

</details>

## 安装

需要 **macOS 14.0 (Sonoma)** 及以上版本（支持 Apple Silicon 与 Intel）。

### 直接下载 DMG

1. 前往 [GitHub Releases](https://github.com/Fan-Zhou/rightly/releases) 下载 `Rightly-<version>.dmg`。
2. 将 **Rightly.app** 拖入 `/Applications` 并打开一次。
3. 按窗口内引导在「系统设置 → 隐私与安全性 → 扩展 → 访达」中启用 **Rightly**，并允许一次性注册按需运行的 Action Helper 登录项。
4. 配置完成后直接关闭窗口即可，菜单立即生效且不驻留后台。

### Homebrew

仓库内置 Cask 配方模板 [`Casks/rightly.rb`](Casks/rightly.rb)：

```bash
brew install --cask <owner>/<tap>/rightly
brew uninstall --cask --zap rightly   # 彻底卸载并清理 App Group 配置
```

> **权限与隐私：** 所有配置均保存在本地 App Group 容器中，无任何遥测上报；仅需访达扩展与按需登录项两项系统权限。

## 开发与构建

需要 Xcode 16+ 与 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。

```bash
make generate                 # 生成 Rightly.xcodeproj
make test                     # 运行 RightlyCore 单元测试
make smoke                    # 无签名通用架构冒烟构建
Scripts/release.sh --dry-run  # 构建未签名 Universal DMG（含 10 MB 体积检查）
```

## 相关文档

- [GLOSSARY.md](GLOSSARY.md) — 项目领域术语表
- [docs/adr/0001-lightweight-process-and-ipc-architecture.md](docs/adr/0001-lightweight-process-and-ipc-architecture.md) — 三进程与读写分离 IPC 架构决策
- [docs/sparkle-updates.md](docs/sparkle-updates.md) — 签名、公证与 Sparkle 发布指南
