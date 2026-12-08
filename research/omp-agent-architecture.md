# omp 设计文档 → 设计面映射

采集日期：2026-12-08。来源：本机 `omp://` 文档（134 篇）。文档由代码仓库维护，描述的是实现契约而非营销材料。

## 1. 文档地图（按设计面）

| 设计面 | 文档 | 关键内容 |
|---|---|---|
| 会话与状态 | `session.md` | JSONL + header、`SessionEntry` 联合类型、`buildSessionContext()` 重建算法、blob 外置、并发 lease、版本迁移 |
| 压缩 | `compaction.md` | 六类触发、切点规则、split-turn 双摘要、shake/snapcompact/原生压缩、无进展保护、显示转录与模型上下文分离 |
| 权限 | `approval-mode.md` | read/write/exec 三档、四种模式、解析顺序、critical 命令 override、子 agent 的 yolo 语义 |
| 提示组装 | `system-prompt-customization.md` | 有序 block、`<project-context>` footer、缓存断点、`SYSTEM.md`/`APPEND_SYSTEM.md` 优先级 |
| 技能 | `skills.md` | `SKILL.md` 布局、frontmatter、三遍加载、`skill://` |
| 子 agent | `agent-hub.md`、`tools/task.md` | roster/inspector/steer/revive/kill、`agent://` 与 `history://`、持久化发现 |
| 工具运行时 | `bash-tool-runtime.md`、`notebook-tool-runtime.md`、`python-repl.md`、`computer-use.md` | 按工具类型的执行与隔离 |
| 工具协议 | `mcp-config.md`、`mcp-runtime-lifecycle.md`、`mcp-server-tool-authoring.md` | MCP 生命周期、命名与冲突域 |
| 模型层 | `providers.md`、`provider-quirks.md`、`provider-streaming-internals.md`、`toolconv/*.md`、`adding-a-provider.md` | 方言归一、流式内部、兼容性知识沉淀 |
| 扩展 | `hooks.md`、`extensions.md`、`extension-loading.md`、`skills/authoring-*.md` | 生命周期 hook、能力发现、扩展编写 |
| 交互 | `tui.md`、`tui-core-renderer.md`、`tui-runtime-internals.md`、`rpc.md`、`slash-command-internals.md` | 事件驱动渲染、RPC 协议、命令系统 |
| 可观测 | `session.md`（`session_exit`/`model_usage`）、`tools/checkpoint.md`、`tools/rewind.md` | 崩溃诊断、用量记录、检查点与回退 |
| 上下文实验 | `tools/context-notes.md`、`tools/new-context.md` | 笔记式上下文窗口、按需回读全文历史 |
| 协作 | `collab.md`、`session-tree-plan.md`、`session-operations-export-share-fork-resume.md` | 多端协作、会话树、导出/分享/分叉/恢复 |

## 2. 值得直接借鉴的机制

### 2.1 会话是事件日志，不是消息列表

`session.md` 定义的 `SessionEntry` 联合类型包含：`message`、`model_usage`、`thinking_level_change`、`model_change`、`service_tier_change`、`compaction`、`branch_summary`、`reset_boundary`、`custom`、`custom_message`、`label`、`title_change`、`ttsr_injection`、`credential_pin`、`session_init`、`mode_change`。

设计含义：
- 模型切换、思考等级、模式都是**可重放的记录**，不是进程内变量。
- 扩展状态走 `custom` + `customType` 命名空间；核心保留若干 `customType` 前缀，扩展不得占用。
- 中断留下的悬空工具调用有显式记录（`tool_execution_start` / `session_exit.pendingToolCalls`），resume 时据此插入 `stopReason: "aborted"` 的合成消息。

### 2.2 上下文重建是纯函数

`buildSessionContext(entries, leafId)` 的步骤：确定叶子 → 沿 `parentId` 回溯（带环检测）→ 求各维度最新状态 → 选最近的 reset/compaction 边界 → 转消息 → 剔除悬空调用与不安全的 aborted 轮次。

设计含义：只要日志完整，任意一步的模型输入都可确定性重建；这是调试、评测、fork 的共同基础。

### 2.3 压缩的工程化

- 触发：手动、溢出恢复、输出截断恢复、阈值、回合中阈值、空闲。
- 切点：只允许落在 user/assistant/自定义消息等边界，**硬规则不得切在 toolResult**。
- 方法顺序：本地裁剪（prune/shake）→ LLM 摘要 → 原生压缩；每种方法失败可推进到下一种。
- 保护：压缩后必须真正腾出空间（约 80% 阈值），否则阻断自动继续，避免"压缩循环"。
- 展示与模型上下文分离：TUI 仍按时间线显示历史，只有模型上下文在压缩点重置。

### 2.4 审批是可组合的决策函数

`approval` 可以是固定档位，也可以是 `(args) => Decision`；`Decision` 可带 `policy(allow|deny|prompt)`、`override`、`reason`、`policyKey`。解析顺序：工具 deny → 用户 deny → 模式默认；`override` 在非 yolo 模式下仍需工具显式 allow。未知工具默认 `exec`（fail-closed）。

设计含义：参数相关的安全规则（如 `rm -rf /`）应内聚在工具定义里，而不是散落在调用点。

### 2.5 提示分块与缓存

静态块在前，cwd 相关 footer 在后；缓存断点放在"最后一个静态块之后"。这样同一 agent 在不同目录（例如每个 task 一个 worktree）共享缓存前缀。

### 2.6 子 agent 是一等公民

有注册表、可观测 roster、转录访问协议（`history://`）、消息协议（`write agent://`）、持久化发现（resume 后从 artifact 目录恢复 parked 状态）、revive/kill。子 agent 默认 `yolo`，但用户 deny 仍绝对生效；解析为 `prompt` 的调用在无头环境直接拒绝。

### 2.7 扩展注入必须可审计

`custom_message` 进入模型上下文但保留 `customType`、`display`、`attribution`；`ttsr_injection` 记录注入的规则。设计含义：任何"偷偷塞进上下文"的内容都必须留下可查询的记录。

## 3. 与框架正文的对应

- 第 1 面：`compaction.md` 的安全边界、`session_exit` 的中断语义。
- 第 2 面：`toolconv/*`、`provider-quirks.md`。
- 第 3 面：`session.md` 的 `ToolResultMessage` 与截断/外置规则。
- 第 4 面：`system-prompt-customization.md`、`skills.md`、`compaction.md`。
- 第 5 面：`session.md` 全文。
- 第 6 面：`approval-mode.md` 全文。
- 第 7 面：`agent-hub.md`。
- 第 8 面：`hooks.md`、`extensions.md`。
- 第 9 面：`skills.md`。
- 第 10 面：`tui-runtime-internals.md`、`rpc.md`。
- 第 11 面：`session.md` 的 usage/exit 诊断。
- 第 12 面：`session.md` 的 lease/原子写、`compaction.md` 的最小裁剪阈值。
