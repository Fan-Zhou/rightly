# 设计自定义动作（脚本/App 启动）与新建文件模板机制

Type: grilling
Status: resolved
Blocked by: 03, 05

## Question

基于 [确定 MVP 内置动作清单与上下文匹配规则](03-mvp-action-catalog-and-context-rules.md) 与 [敲定运行时进程架构、权限引导与性能预算](05-runtime-architecture-and-performance-budget.md) 的决策，设计两大核心扩展能力：

1. **Custom Action 模型**：
   - MVP 支持哪些类型（Shell 脚本、AppleScript、用指定 App 打开、URL/快捷方式）？
   - 如何安全、清晰地把 **Selection Context**（选中文件路径列表、当前目录、文件名等）传递给脚本（环境变量 vs 参数占位符）？
   - 脚本执行的 `PATH`/登录 Shell 环境、超时控制、静默执行 vs 输出反馈/错误通知如何设计？
2. **File Template 机制**：
   - 新建文件除了空白后缀文件，如何管理预置模板（如 `.md`、`.docx`、`.xlsx` 或自定义模板文件）？
   - 模板存放在哪里、如何让用户方便地添加/编辑/排序模板？

## Answer

### 1. Custom Action 模型

- **支持类型（2 种）**：
  1. **Shell 脚本（Shell Script）**：默认 `/bin/zsh`，允许用户指定解释器（如 `/bin/bash`、`python3`）。
  2. **AppleScript（`osascript`）**：直接运行 AppleScript 联动系统与第三方 macOS 应用。
  - 注：「用指定 App 打开」已作为 **Built-in Action** 支持配置多个独立入口；URL Scheme 与 Apple Shortcuts 均可通过 Shell 脚本一行调用覆盖，MVP 不单独拆出表单类型。
- **Selection Context 安全传参（零注入，不做字符串占位符替换）**：
  - **Shell 脚本**：`cwd` 自动设为当前 Finder 容器目录；位置参数 `"$@"` 传入所有选中项的完整 POSIX 路径（空白处无位置参数）；同时注入标准环境变量 `RIGHTLY_DIR`（当前容器目录）、`RIGHTLY_FIRST_PATH`（首个选中项，空白处为空）、`RIGHTLY_PATHS`（换行符分隔的全部路径）、`RIGHTLY_COUNT`（选中项数量）。
  - **AppleScript**：通过 `on run argv` 接收选中路径列表，并保留上述环境变量供读取。
- **执行环境、超时与调用方式**：
  - **PATH 与登录 Shell**：默认前置注入常用工具路径（`/opt/homebrew/bin:/usr/local/bin:~/.local/bin` + 系统默认 `PATH`）；单动作提供可选开关「以登录 Shell（`-l`）执行」（默认关闭，保障冷启动性能）。
  - **超时保护**：默认单次执行超时 **30 秒**（单动作可调大或关闭），超时自动终止整个进程组，防止阻塞 **Action Helper** 空闲退出。
  - **多选调用方式**：MVP 仅支持**单次批量执行**（一次调用传入全部 `"$@"`），不做逐项循环开关。
- **输出反馈（单动作 3 选 1）**：
  1. **静默（默认）**：成功不打扰；退出码非 0 时发系统通知展示 stderr 首行摘要。
  2. **通知输出**：执行完成后通过系统通知展示 stdout 摘要（失败展示 stderr）。
  3. **复制到剪贴板**：将 stdout 自动写入剪贴板。
  - 注：「在终端窗口中可见运行」模式留给 v1.1（需适配各家第三方终端的命令注入与保持窗口协议）。
- **编辑器内一键测试**：**Host App** 的 **Custom Action** 编辑器支持选取临时测试文件/目录，按与 **Action Helper** 一致的执行环境试跑，并在编辑器下方内联展示 `exit code`、`stdout` 与 `stderr`。

### 2. File Template 机制

- **存储与拷贝模型**：模板以真实文件存放在本地应用模板目录（元数据与排序同步在共享配置中）；新建文件时由 **Action Helper** 原样 `copyItem`，天然支持纯文本、代码及二进制办公文档（`.docx`/`.xlsx` 等），零格式解析代码。
- **开箱预置**：仅预置 2 个极简模板——`纯文本 (.txt)` 与 `Markdown (.md)`，守住安装包 ≤ 10 MB 预算。
- **命名与内容**：MVP 采用**纯静态默认文件名 + 重名自动递增（`Name 2.ext`）+ 原样拷贝**，暂不引入 `{{date}}` 等动态模板变量（留给 v1.1）。
- **用户管理能力**：在 **Host App** 模板页支持按扩展名新建空白/纯文本模板、导入任意现有文件作为模板、重命名、拖拽排序、启用/禁用，以及一键「在 Finder 中打开模板目录」。
