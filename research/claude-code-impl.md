# Claude Code 2.1.88 源码勘察（sourcemap 还原）

材料：`agent/sources/claude-code-leak/restored-src/src`，共 1906 个 ts/tsx。
来源：npm 包 `@anthropic-ai/claude-code@2.1.88` 的 `cli.js.map` → `sourcesContent` 还原；镜像仓库 `Hyper66666/claude-code-sourcemap`（原整理者 ChinaSiro）。采集 2026-12-08。
**性质：未公开源码，非官方仓库，仅用于设计研究；不要复制大段代码、不要转载。**

## 0. 版本与完整性警告

- 还原目标版本 **2.1.88**（包内 `package.json` 可证）。
- 官方 `anthropics/claude-code` 仓库快照是 2026-12，两者的插件契约**不同版本**：官方 `mods/types/claude-code.d.ts` 中的 `$` 动词、五层 hook tier、`door` 等，在 2.1.88 源码中**不存在**。不能把 d.ts 的 API 当作 2.1.88 的实现证据，反之亦然。
- 还原源缺文件：`query/transitions.ts`、`services/compact/{snipCompact,reactiveCompact,cachedMicrocompact}.ts`、`services/contextCollapse/*` 等仅有调用点。凡涉及这些模块的结论标"调用点可见、实现缺失"。
- 行号来自该快照，随版本漂移。

## 1. 模块地图

```text
entrypoints/cli.tsx → main.tsx → screens/REPL.tsx（交互） / cli/print.ts（headless） → query.ts
query.ts                    唯一主循环，AsyncGenerator，while(true) + State
QueryEngine.ts              SDK/ask 封装，持有 messages + AbortController + usage
services/api/claude.ts      SSE 流式采样、thinking/usage 累积、cache_control
services/api/withRetry.ts   重试/fallback（529）
services/tools/             toolExecution / toolOrchestration / StreamingToolExecutor
services/compact/           autoCompact / microCompact / compact / sessionMemoryCompact
context.ts + constants/     system prompt 分段、CLAUDE.md、user/system context
bootstrap/state.ts          进程级单例 STATE；state/AppStateStore.ts 为 UI 状态
utils/sessionStorage.ts     ~/.claude/projects/<cwd>/<sessionId>.jsonl（DAG）
utils/permissions/          规则解析、来源合并、Bash AST 匹配、沙箱适配
utils/hooks.ts + schemas/   27 类 hook 事件
tools/<Name>Tool/           40+ 工具族
```

## 2. 控制循环

- `query()` 是 `AsyncGenerator<StreamEvent|RequestStartEvent|Message|Tombstone|ToolUseSummary, Terminal>`（`query.ts:219-238`）；内部 `queryLoop()` 用 `while(true)` + 可变 `State` 继续（`query.ts:204-216,241-325`）。
- 终止原因是返回值，不是状态枚举：`completed | max_turns | aborted_streaming | aborted_tools | blocking_limit | model_error | hook_stopped | stop_hook_prevented | prompt_too_long` 等（`query.ts:1175,1490,1518,1711`）。
- 中断用 `AbortController` + `reason`：Esc = `user-cancel`，插队 = `interrupt`；循环据此决定是"中断当前轮并注入消息"还是"整体取消"（`Tool.ts:180`、`screens/REPL.tsx:2147,4102`、`query.ts:1046-1049,1501-1504`）。
- 每轮先 `yield stream_request_start`，是否继续由 `needsFollowUp`（本轮是否出现 tool_use）决定（`query.ts:337,1347`）。
- Stop hook 可用 blockingErrors 让循环再跑一轮（`query.ts:1268-1315`）；TOKEN_BUDGET 在达到目标下限前注入 nudge 自动继续（`query.ts:1330-1345`、`query/tokenBudget.ts:41-75`）。

## 3. 工具执行

- 并发分区：`isConcurrencySafe()` 把连续只读调用合成并行批，其余串行；并发上限默认 10（`services/tools/toolOrchestration.ts:8-95`）。并行批的 `contextModifier` 排队、批后顺序应用（`:33-59`）。
- 流式执行：`StreamingToolExecutor` 在模型仍输出 tool_use 时入队执行；安全工具并行、非安全独占；一个 Bash 失败用子 abort controller 杀兄弟进程；fallback/中断时给未完成调用生成 synthetic error result（`StreamingToolExecutor.ts:33-180`）。
- 未配对调用：`yieldMissingToolResultBlocks()` 为每个未配对 tool_use 合成 `is_error` 结果；`strictToolResultPairing` 开关可改为直接报错（`query.ts:125-160`、`bootstrap/state.ts:74-78`）。
- 结果治理：超阈值不是截断，而是**落盘 + 预览**；全局 50k 字符、单条消息聚合 200k，工具可声明更低值（Bash 30k、Edit/Write/Agent/WebFetch/WebSearch 100k、Read 不落盘）（`constants/toolLimits.ts:13,41`、`utils/toolResultStorage.ts:272`、`FileReadTool.ts:339-507`）。
- 执行管线：zod 解析 → `validateInput` → 输入回填 → PreToolUse hooks → 权限决策 → `tool.call` → Post/PostFailure hooks（`services/tools/toolExecution.ts:599`）。

## 4. 权限与沙箱

- 模式：`default | acceptEdits | bypassPermissions | dontAsk | plan`，ant 构建另有 `auto`（`types/permissions.ts:18-33`）。
- 规则 DSL：`Tool` 或 `Tool(content)`；Bash 的 `npm install:*` 为旧前缀语法；旧名 `Task→Agent` 有别名映射（`permissionRuleParser.ts:24-150`）。
- 来源与合并：user→project→local→flag→policy 顺序覆盖；`allowManagedPermissionRulesOnly` 时只读 policy（`permissions.ts:106`、`utils/settings/constants.ts:6`）。policy 内部 `remote > MDM > managed-settings.json > HKCU`（`utils/settings/settings.ts:660-800`）。
- 判定顺序：工具 deny → 工具 ask（沙箱自动允许可跳过）→ 工具 `checkPermissions` → 内容 deny → 内容 ask → safetyCheck → 模式 → 工具 allow → 否则 ask；`dontAsk` 把 ask 变 deny，`auto` 走分类器，headless/子 agent 无 hook 结果则自动拒绝（`permissions.ts:1071,1244`）。
- Bash 权限：tree-sitter AST 拆分命令，复合命令不套用前缀规则，去 env 前缀，重定向单独校验（`BashTool/bashPermissions.ts:1663`）。
- 沙箱：`sandbox.filesystem.{allow,denyRead,denyWrite}`、`sandbox.network.{allowedDomains,deniedDomains,allowUnixSockets,proxy}` 转成运行时配置；`dangerouslyDisableSandbox` 仅在策略允许时生效（`utils/sandbox/sandbox-adapter.ts:172`、`BashTool/shouldUseSandbox.ts`）。

## 5. Hooks 与扩展

- 27 个事件：PreToolUse、PostToolUse、PostToolUseFailure、Notification、UserPromptSubmit、SessionStart/End、Stop、StopFailure、SubagentStart/Stop、PreCompact/PostCompact、PermissionRequest、PermissionDenied、Setup、TeammateIdle、TaskCreated/Completed、Elicitation/ElicitationResult、ConfigChange、WorktreeCreate/Remove、InstructionsLoaded、CwdChanged、FileChanged（`entrypoints/sdk/coreTypes.ts:25-53`）。
- hook 类型：`command`（shell/powershell）、`prompt`（小模型判定）、`agent`（agentic verifier，默认 60s）、`http`（POST，headers 需 allowedEnvVars），另有不可持久化的 callback/function（`schemas/hooks.ts:15-210`、`types/hooks.ts:150`）。
- 语义：匹配的 hooks 并行执行；默认超时 10 分钟，SessionEnd 1.5s；退出码 0 成功 / 2 blocking（stderr 反馈模型）/ 其他 non-blocking；超时或 abort 记 cancelled（`utils/hooks.ts:2142,2473,2648`）。
- 插件：manifest 支持 commands/agents/skills/hooks/outputStyles/mcpServers/lspServers；插件 hooks 注册进全局 state，支持热重载与原子替换（`utils/plugins/schemas.ts`、`loadPluginHooks.ts`）。

## 6. 子 agent 与任务

- `AgentDefinition`（`tools/AgentTool/loadAgentsDir.ts:76-132`）字段：`tools/disallowedTools/model/effort/permissionMode/mcpServers/hooks/maxTurns/skills/initialPrompt/memory/background/isolation/omitClaudeMd`，另有 `requiredMcpServers/color`。**没有** per-agent `autoCompactWindow`（只有全局 env）。
- 工具子集：三张表叠加（`constants/tools.ts`）：所有 agent 禁 TaskOutput/PlanMode/AskUserQuestion/TaskStop/递归 Agent；async agent 仅允许读/搜/编辑/Skill/ToolSearch 等；in-process teammate 额外允许任务板与 SendMessage（`agentToolUtils.ts:99-260`）。
- 执行：前台超过 120s 自动转后台；后台返回 `async_launched + outputFile`；`TaskOutput` 阻塞轮询（默认 30s、最大 600s）；`TaskStatus = pending/running/completed/failed/killed`（`Task.ts:15-20`、`AgentTool.tsx:73`）。
- 协调者模式：主线程只保留 Agent/TaskStop/SendMessage/SyntheticOutput，worker 用 async 允许表（`coordinator/coordinatorMode.ts:52`、`utils/toolPool.ts:28`）。
- 团队工具：TeamCreate/TeamDelete、SendMessage、TaskCreate/Get/List/Update/Stop、ScheduleCron、Sleep、RemoteTrigger（`tools/`）。

## 7. 会话、重建与 DAG

- 存储：`~/.claude/projects/<sanitized-cwd>/<sessionId>.jsonl`；每条消息首字段 `parentUuid`，附 `logicalParentUuid/isSidechain/uuid/sessionId/cwd/version/gitBranch`（`utils/sessionStorage.ts:1039-1065`、`types/logs.ts:221-224`）。
- 元数据 entry：`summary/custom-title/tag/ai-title/file-history-snapshot/content-replacement/context-collapse-commit/mode/worktree-state/pr-link`（`types/logs.ts:55-190`）。
- resume：读全部 entry → 找最新非 sidechain 叶子 → 沿 `parentUuid` 回溯；compact boundary 用 `parentUuid=null` 截断链，`preservedSegment` 在内存中重连（`sessionStorage.ts:1839-1920,2069-2093`）。
- fork：保留新 session ID，复制源消息到新 JSONL，content-replacement 单独 seed（`sessionRestore.ts:409-472`）。
- `history.ts` 不是会话历史，是输入框 prompt 历史。

## 8. 上下文与压缩

- system prompt：静态段 + `systemPromptSection(name, compute)` 注册表；默认 memoize，`DANGEROUS_uncached...` 每轮重算；`SYSTEM_PROMPT_DYNAMIC_BOUNDARY` 分隔可全局缓存前缀（`constants/systemPromptSections.ts:15-48`、`constants/prompts.ts:444-578`）。
- CLAUDE.md：`getMemoryFiles()` → `getClaudeMds()`；userContext 以 `<system-reminder>` 前置为 user 消息，systemContext 追加进 system prompt（`context.ts:158-215`、`utils/api.ts:437-480`）。
- 记忆类型：`User|Project|Local|Managed|AutoMem|TeamMem`；`memory_type`/`load_reason` 是 InstructionsLoaded hook 载荷（`utils/memory/types.ts:3-12`、`utils/hooks.ts:4296-4358`）。
- 技能：列表是 `skill_listing` attachment，按 agent 维护已发送集合、增量注入；正文在调用 SkillTool 时才加载（`utils/attachments.ts:2661-2748`、`tools/SkillTool/prompt.ts:18-50`）。
- 压缩阶梯：阈值 = 有效窗口 − 13k，连续失败 3 次熔断；优先 session-memory compaction，否则模型输出 9 段 summary；post-compact 顺序固定为 boundary → summary → kept → attachments → hook results（`services/compact/autoCompact.ts:52,241-300`、`compact.ts:330-337,387`）。
- microcompact：缓存已冷时直接清旧 tool_result；CACHED_MICROCOMPACT 改用 API `cache_edits/cache_reference` 让服务端删 KV（`microCompact.ts:305-505`、`services/api/claude.ts:3063-3190`）。
- 多级恢复阶梯（部分模块缺失）：snip → microcompact → context collapse → session-memory compact → full compact → reactive compact（413）。

## 9. 与既有文档的差异

| 既有表述（来自官方仓库 d.ts） | 2.1.88 源码 | 处理 |
|---|---|---|
| 控制循环有 `turn.start/step/complete/abort` 事件 | 无；AsyncGenerator + `Terminal` 返回值 + AbortController reason | 修正：d.ts 属较新版本契约 |
| 工具方法 `describe/offer/list/register/call/check/judge/run`，结果含 `isEnd/deny` | 实际 `call/description/checkPermissions/validateInput` + `{data,newMessages,contextModifier}` | 修正 |
| 五层 hook tier + `next.to` 单向降权 | 源码不存在；权限来源是 settings 5 层，hooks 是事件模型 | 修正：不得作为 2.1.88 实现引用 |
| 每个 `$` 动词可拦截 / `session.append` 的 door 分类 | 源码不存在（无 `$`、无 door） | 修正 |
| `AgentSpec` 含 `autoCompactWindow` | 类型名 `AgentDefinition`；无 per-agent 该字段，只有全局 env | 修正 |
| `prompt.section` / `session.compact` API | 无同名 API；有等价的 section 注册表与 compact 管线 | 修正 |

**结论：**官方仓库 d.ts 描述的是更晚的插件 API（可能未随 2.1.88 发布），应视为"契约演进方向"，不能当作已发布实现。

## 10. 框架未覆盖或需强化的机制

1. **附件式上下文增量**：skill_listing、deferred_tools_delta、agent_listing_delta、mcp_instructions_delta、edited_text_file 都按轮以 attachment 注入，而不是重写 system prompt（`utils/attachments.ts:531-875,2661`）。强化框架 3.13。
2. **缓存编辑式压缩**：不删本地消息，靠 API `cache_edits/cache_reference` 删服务端 KV（`microCompact.ts:305-373`、`claude.ts:3063-3190`）。强化 3.13/3.4。
3. **多级上下文恢复阶梯**：snip → microcompact → context collapse → session-memory → full → reactive（413 触发）。框架 3.4 只写了"裁剪→摘要→原生"。
4. **流式工具执行**：模型流未结束就执行工具，按并发安全分区，sibling abort，结果按序缓冲（`StreamingToolExecutor.ts:33-180`）。强化 3.14。
5. **未配对调用的合成结果**：中断/异常时为每个 tool_use 造 `is_error` 结果，保证配对合法（`query.ts:125-160`）。强化 3.5。
6. **transcript DAG 修复**：`parentUuid` + `logicalParentUuid` + `preservedSegment` + snip 后 relink + 并行 tool_result 孤儿恢复（`sessionStorage.ts:1839-2130`）。强化 3.5。
7. **工具结果落盘 + 预览 + 分工具/按消息双层预算**（`toolResultStorage.ts:272`、`toolLimits.ts:13,41`）。强化 3.3。
8. **prompt cache 击穿检测**：对 system/tools/betas/model 做 hash 并落 diff 文件（`promptCacheBreakDetection.ts:28-120`）。强化 3.11/3.13。
9. **权限规则 DSL 与分类器**：`Tool(content)`、Bash AST、`dontAsk` 降级、`auto` 分类器、拒绝计数（`permissions.ts:1071,1244`、`denialTracking`）。强化 3.15。
10. **ToolSearch / defer_loading / alwaysLoad**（`tools/ToolSearchTool`、`Tool.ts` 声明字段）。强化 3.16。
11. **token budget / task budget 续跑**（`query/tokenBudget.ts:41-75`；task_budget 为 API beta）。强化 3.17。
12. **记忆管线**：AutoMem/TeamMem、memory snapshot、extractMemories、autoDream 夜间蒸馏、secret scanner（`services/{SessionMemory,extractMemories,autoDream}`、`memdir`）。强化 3.17。
13. **技能条件激活**：`paths:` frontmatter 命中后才激活；从被读写文件向上发现 `.claude/skills`；列表预算为窗口 1%、单条 250 字符（`loadSkillsDir.ts:660+`、`SkillTool/prompt.ts:18-50`）。强化 3.9。
14. **插件清单与热重载**：commands/agents/skills/hooks/outputStyles/mcpServers/lspServers；插件设置作最低基底；`userConfig` 注入 env。强化 3.8。
15. **编译期 feature flag + 运行时门控**：`feature()` 内联 DCE，GrowthBook `tengu_*` 运行时开关，env kill switch（`bun:bundle` 的 `feature()`，199+ 文件命中）。强化 3.12/3.11。
16. **远程/桥接安全子集**：`isBridgeSafeCommand()` 挡住 `local-jsx`、`prompt` 放行、`local` 白名单；权限请求可经 bridge 往返（`commands.ts:672-676`、`remote/RemoteSessionManager.ts`）。强化 3.10。
17. **模型看门狗与降级**：90s 空闲超时、30s stall 记录、流式失败降级为非流式（64k 上限）（`claude.ts:1868-1950,2308-2330,3354`）。强化 3.2。

## 11. 证据级别

- 源码直接可见：第 2–8 节的文件与行号、字段、判定顺序、常量。
- 调用点可见、实现缺失：snip/reactive/cachedMicrocompact/contextCollapse、`query/transitions.ts`。
- 需运行时确认：GrowthBook 实际开关、`auto` 分类器行为、沙箱在目标平台的拦截效果、DCE 后 bundle 内容。
