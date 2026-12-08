# oh-my-pi（omp）实现勘察

快照：`agent/sources/oh-my-pi`，`main` @ `e87e15b3`（2026-12-08），根 `package.json` 名 `omp`，`Cargo.toml` 版本 `19.4.9`，MIT。
路径均相对 `agent/sources/oh-my-pi/`。本文与 `research/omp-agent-architecture.md`（文档侧）互补：文档讲契约，本文讲代码落点。

## 1. 仓库地图

- Bun/TypeScript monorepo（npm workspaces）+ Bazel + Rust workspace。
- 入口：`packages/coding-agent/src/cli.ts` → `cli-commands.ts`；核心运行时 `packages/agent`，模型层 `packages/ai`，主应用 `packages/coding-agent`。
- 依赖方向：`coding-agent → agent → ai → catalog/utils/wire/natives/omptype`；`snapcompact` 依赖 ai/catalog/natives；`tui` 只依赖 natives/utils/wire。
- Rust：`crates/natives` 是唯一 N-API cdylib，向下聚合 shell/vfs/xfs/ast/edit/diff/vcs/iso/predict/voice。
- `docs/` 与 `omp://` 同源（134 篇）。

## 2. 十二面对齐

| 面 | 关键位置 |
|---|---|
| 1 控制循环 | `packages/agent/src/agent-loop.ts` 的 `agentLoop` / `runLoopBody` / `executeToolCalls`；`agent.ts` 的 `Agent`/`AgentState`；`steer/followUp/abort/continue` 分离队列 |
| 2 模型层 | `packages/ai/src/api-registry.ts`（18 个内置 API + 自定义注册）、`stream.ts`、`auth-retry.ts`（刷新→换账号）、`provider-hooks.ts`、`dialect/`、`providers/`、`packages/catalog` |
| 3 工具层 | `packages/coding-agent/src/tools/registry.ts` 的 `createTools`、`session/session-tools.ts` 的 `SessionTools`、`extensibility/extensions/wrapper.ts`（统一审批门） |
| 4 上下文工程 | `system-prompt.ts`（Handlebars + 技能/规则/workspace tree）、`packages/agent/src/append-only-context.ts`、`skill-descriptions.ts`/`skills.ts`、`session/context-notes.ts` |
| 5 会话与状态 | `session/session-manager.ts`、`SessionEntryIndex`、`session/session-entries.ts`（JSONL 事件树 id/parentId，v3）、`buildSessionContext`；存储 `File/Memory/Indexed/Sql/Redis` |
| 6 权限与安全 | `tools/approval.ts`、`approval-cache.ts`、`approval-scope.ts`；四模式 + read/write/exec 三级 + restrictedFolders + 跨会话 SQLite 授权缓存 |
| 7 子 agent | `task/executor.ts`、`task/structured-subagent.ts`、`parallel.ts`、`workpool.ts`、`speculative-launch.ts`、`registry/agent-registry.ts`、`irc/bus.ts` |
| 8 扩展点 | `extensibility/extensions/{loader,runner,wrapper}.ts`，约 40 个 `pi.on` 事件（`types.ts`）；`custom-tools`、`plugins/marketplace` |
| 9 技能 | `extensibility/skills.ts`、`discovery/builtin.ts`、`internal-urls/skill-protocol.ts` |
| 10 交互层 | `packages/tui`（JSX 节点 + TSP/终端双渲染）、`modes/interactive-mode.ts`、RPC/ACP/print/json、`collab` |
| 11 可观测/评测 | `packages/agent/src/telemetry.ts`（OTel GenAI 语义约定）、`run-collector.ts`、`packages/stats`、`metaharness`/`*-bench` |
| 12 工程约束 | `session-storage.ts`（staging + rename、`expectedSize` CAS、文件锁/lease）、`sql-session-storage.ts`、`withLoopPhase` |

## 3. 框架之外的机制

### 3.1 工具 effect 感知的并行调度

- 位置：`packages/agent/src/agent-loop.ts` 的 `resolveToolEffect`、`ctx.toolCall.earlierSettled`。
- 差异：所有 call 同时启动；用 read/write/exec 副作用推导决定后续调用是否等待前序，而不是整批串行或整批并行。

### 3.2 协作式打断

- 位置：`agent-loop.ts` 的 `executeToolCalls` 头部（`interruptible`、`steeringSignal`、`interruptMode:"immediate"|"wait"`）。
- 差异：只有声明可中断的工具能被硬中断；其余收到 steering 信号后自行转后台。插话来源（IRC/aside/background）分级。

### 3.3 投机执行

- 位置：`packages/agent/src/speculative-execution.ts`、`packages/coding-agent/src/task/speculative-launch.ts`。
- 差异：参数仍在流式传输时建立 speculation session；`tasks[]` 每闭合一项就提前 spawn 子 agent，最终参数不匹配则 abort。

### 3.4 provider live steering

- 位置：`packages/agent/src/live-steering.ts`。
- 差异：OpenAI Responses `response.steer` 把用户消息放进正在流式的响应；accepted/deferred 分别记账，保证转录与模型所见一致。

### 3.5 压缩是策略链

- 位置：`session/compaction-methods.ts`（`remote → snapcompact → handoff → shake → soft`）、`session/session-maintenance.ts`（触发、投机后台压缩、死局救援）。
- 差异：不是"超限就摘要"，而是按能力与模型逐级回退。

### 3.6 Snapcompact：历史渲染成 PNG 位图

- 位置：`packages/snapcompact`、`session/snapcompact-inline.ts`。
- 差异：纯本地、无 LLM 调用；按 provider lineage 选字模/帧尺寸/计费；每请求可把系统提示/大工具结果换图。

### 3.7 Shake / pruning / branch summary

- 位置：`packages/agent/src/compaction/shake.ts`（机械替换工具文本与大型 fence 为占位符）、`packages/agent/src/compaction/pruning.ts`（按 token 与 prompt-cache 热区决定是否改写）、`packages/agent/src/compaction/branch-summarization.ts`。

### 3.8 prompt-cache 工程

- 位置：`packages/agent/src/append-only-context.ts`（`StablePrefix` + `AppendOnlyLog`）、`SentToolDefinitions` 与 `inactiveTools`（Anthropic `tool_removal` 下仍字节一致重声明）、`pruning.ts` 的 `cacheWarmSuffixTokens`/lookback。
- 差异：把"已发送字节"作为不变量维护，而不是每次重新拼提示。

### 3.9 输出上限拟合

- 位置：`packages/agent/src/output-budget.ts` 的 `fitOutputTokensToContextWindow`。
- 差异：用 provider 最近 usage 锚点 + 本地 tokenizer 余量动态压低 `maxTokens`，避免 prompt+output 超窗。

### 3.10 消息缓存一致性

- 位置：`packages/agent/src/compaction/message-cache.ts`。
- 差异：流式 assistant 未 settle 不缓存；prune/shake 原地改写必须 `invalidateMessageCache`（跨包注册失效器）。

### 3.11 回放净化

- 位置：`packages/agent/src/replay-policy.ts`。
- 差异：丢弃 provider 拒绝类 assistant 消息，去掉"未执行"占位结果里的上游错误文本，防止分类器自我强化拒绝。

### 3.12 TTSR 流式规则

- 位置：`session/ttsr-coordinator.ts` + `capability/rule.ts`。
- 差异：在 assistant 文本/工具参数流中做正则、ast-grep、judge 命中即中断并注入纠正；规则按 agent glob/scope 分桶。

### 3.13 Unexpected-stop 判定与循环防护

- 位置：`session/unexpected-stop-classifier.ts`、`tool-call-loop-guard`。
- 差异：用小模型 judge 判断"承诺行动却停止"，与机械重试分开；循环检测用规范化参数 + 路径感知，跨轮比较。

### 3.14 Prewalk 与 auto-parallel

- 位置：`session/prewalk.ts`、`auto-prewalk/`、`auto-parallel/planner.ts`。
- 差异：规划模型在首次 edit/write 后一次性交接给便宜模型；单 prompt 可拆成并行子任务。

### 3.15 Agent 等待图

- 位置：`registry/agent-awaits.ts`、`irc/bus.ts`。
- 差异：记录"谁被谁/被用户阻塞"，使 `wait` 能判断回复不可能到来；全局邮箱而非请求-响应，parked/killed agent 可被消息唤醒复活。

### 3.16 隔离工作区

- 位置：`task/isolation-runner.ts`、`task/ovnfs.ts`。
- 差异：worktree / APFS-btrfs-ZFS-reflink-overlay / ovnfs CoW checkout 多后端，捕获 patch、嵌套 repo patch、按分支合并。

## 4. 值得借鉴的三处

1. **工具批次调度**：effect + `earlierSettled` + interruptible/协作取消 + speculative stream，兼顾吞吐、正确性与插话延迟。
2. **压缩策略链**：原生压缩、位图 snapcompact、handoff、shake、LLM 摘要可回退，并与 prompt-cache 热区、收尾救援联动。
3. **会话持久化失败语义**：append-only JSONL + 写前 staging/CAS + claim/lease + 冲突采纳/迁移 + blob 外置。
