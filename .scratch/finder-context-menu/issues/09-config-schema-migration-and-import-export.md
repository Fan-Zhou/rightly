# 设计配置存储 Schema、版本迁移与导入/导出方案

Type: grilling
Status: resolved

## Question

基于已敲定的 [MVP 内置动作清单与上下文匹配规则](03-mvp-action-catalog-and-context-rules.md)、[右键菜单层级结构](04-menu-hierarchy-and-organization-model.md)、[运行时进程与 App Group 架构](05-runtime-architecture-and-performance-budget.md) 与 [自定义动作与新建文件模板机制](06-custom-actions-and-new-file-templates.md)，确定本地配置与迁移方案：

1. **配置文件格式与 Schema**：App Group 共享容器内的配置文件采用 JSON 还是 Binary Plist（或双写）？顶层结构（`schemaVersion`、**Menu Layout** 树、**Action** 定义、**File Template** 清单、全局设置）如何组织以兼顾 **Finder Extension** 毫秒级反序列化与人类可读性？
2. **版本迁移与损坏兜底**：未来升级 Schema 版本时的前向/后向迁移策略，以及配置文件损坏或缺失时的安全降级与自动备份机制。
3. **导入 / 导出与分享**：MVP 是否支持一键导出/导入配置（含脚本与可选模板文件打包，还是纯 JSON 配置）？导入时采用覆盖还是合并，以及对导入脚本的安全提示策略。

## Answer

### 1. 配置文件格式与顶层 Schema
- **存储格式**：App Group 共享容器内采用单一 UTF-8 `config.json`（`.atomic` 原子写入，不维护双写），实际模板文件存放在同容器的 `Templates/` 目录中。
- **顶层 4 块结构**：
  - `schemaVersion`：整数版本号（MVP 为 `1`）。
  - `settings`：全局设置（如网络卷开关、默认终端标识等）。
  - `menuLayout`：有序树节点数组（`action` / `group` / `separator`，含稳定 `id`、启用态、图标、**Selection Context** 与内联动作配置，零悬空引用）。
  - `fileTemplates`：有序 **File Template** 元数据列表（引用 `Templates/` 下相对路径，供 **Finder Extension** 纯内存渲染与 **Action Helper** 原样拷贝）。

### 2. 版本迁移与损坏兜底
- **顺序增量迁移 + 升级前备份**：Schema 升版前自动备份旧文件为 `config.v<N>.backup.json`，按 `v1 → v2` 顺序迁移。
- **高版本降级保护**：读到高于当前 App 支持的 `schemaVersion` 时，拒绝覆写高版本文件并提示升级 App。
- **损坏/缺失兜底**：首次缺失时生成开箱默认配置；JSON 损坏无法解析时重命名为 `config.corrupted.<timestamp>.json` 留存现场，回退至安全默认配置并在 **Host App** 顶部温和提示，确保 **Finder Extension** 永不崩溃。

### 3. 导入 / 导出与外部脚本安全提示
- **导出/导入形态**：MVP 支持纯 `config.json` 一键导出与导入（不打包二进制模板文件；导入引用的模板文件若在本机缺失，标记为缺失态供用户重新绑定）。
- **导入模式**：整份替换，但导入前自动备份当前本地 `config.json`。
- **外部脚本安全保护**：若待导入 JSON 包含任意 **Custom Action**（Shell / AppleScript），确认弹窗明确列出包含的脚本名称并警示来源风险，默认勾选「导入后先禁用这些自定义脚本，待审查后再手动开启」。
