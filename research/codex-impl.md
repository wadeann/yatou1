# Codex CLI 实现勘察

快照：`agent/sources/codex`，`main` @ `04710249`（2026-12-08）。许可证 Apache-2.0。
路径均相对 `agent/sources/codex/`。行号来自快照，升级后可能漂移。

## 1. 仓库地图

- `codex-rs/` 是 Rust workspace（150+ crate），Cargo 为主、Bazel 为辅；`codex-cli/bin/codex.js` 只是 npm 启动垫片，负责下载/转交原生二进制。
- 单二进制 multitool：`codex-rs/cli/src/main.rs:143` 的 `Subcommand`（interactive / exec / review / app-server / mcp / plugin / sandbox / exec-server / execpolicy…）；`arg0/` 按 `argv[0]` 变身 `codex-linux-sandbox`、`--codex-run-as-apply-patch`。
- 分层：`core`（业务与策略）、`protocol`（事件/模型类型）、`app-server*`（宿主协议）、`exec-server*`（远程执行）、`tools`/`codex-api`/`model-provider`、`rollout`/`history`/`state`/`thread-store`、`sandboxing`/`linux-sandbox`/`windows-sandbox*`、`tui`、`ext/*`（扩展 crate）。
- 入口：`tui/src/main.rs`、`exec/src/lib.rs:288`、`app-server/src/main.rs`、`cli/src/main.rs`。TUI 与 exec 不直连 core，而是走 app-server 客户端（`tui/src/lib.rs:344` 的 `InProcessAppServerClient`）。

## 2. 十二面对齐

| 面 | 结论 | 关键文件 | 核心类型/函数 |
|---|---|---|---|
| 1 控制循环 | 有 | `codex-rs/core/src/session/turn.rs:231` `run_turn`、`:556` 主 loop；`core/src/tasks/*`、`core/src/state/turn.rs` | `ActiveTurn`、`TaskKind`、`TurnState`、`TurnStarted/TurnComplete/TurnAborted`、`TurnAbortReason` |
| 2 模型层 | 有 | `codex-api/src/sse/responses.rs`、`codex-api/src/endpoint/responses_websocket.rs`、`core/src/client.rs`、`responses_retry.rs`、`model-provider/`、`models-manager/models.json` | `ResponseEvent`、`ModelClientSession`、`ResponsesStreamRetryState`、`ModelProvider` |
| 3 工具层 | 有 | `core/src/tools/{registry,router,spec_plan,parallel,orchestrator}.rs`、`core/src/tools/handlers/*`、`core/src/tools/runtimes/*`、`utils/output-truncation` | `CoreToolRuntime`、`ToolOrchestrator`、`ToolRouter`、`ToolCallRuntime` |
| 4 上下文工程 | 有，较强 | `core/src/context/world_state/mod.rs`、`core/src/context/*`、`context_manager/history.rs`、`compact*.rs`、`skills.rs`、`agents_md.rs` | `WorldStateUpdate`、`Placement`、`ContextManager`、`CompactedHistoryMetadata`、`HostSkillsSnapshot` |
| 5 会话与状态 | 有 | `history/src/lib.rs:447/695/714`、`rollout/src/*`、`core/src/session/rollout_reconstruction.rs`、`thread-store/` | `RolloutItem`、`RolloutLine{timestamp,ordinal,item}`、`InitialHistory::{New,Cleared,Resumed,Forked}` |
| 6 权限与安全 | 有，多层 | `sandboxing/src/{seatbelt,bwrap,windows,manager}.rs`、`linux-sandbox/`、`execpolicy/`、`core/src/tools/{approvals,sandboxing}.rs`、`network-proxy/` | `SandboxManager`、`SandboxType`、`ApprovalStore`、`with_cached_approval`、Starlark `prefix_rule` |
| 7 子 agent/并行 | 有 | `core/src/agent/*`、`core/src/tools/handlers/multi_agents{,_v2}/*`、`thread_spawn.rs`、`agent-roles/`、`message-board*` | `AgentRegistry`、`SpawnAgentHandler`、`exceeds_thread_spawn_depth_limit`、`AgentRoleConfig` |
| 8 扩展点 | 有 | `hooks/src/lib.rs`、`ext/extension-api/src/*`、`core-plugins/`、`core/src/hook_runtime.rs` | 14 个 hook 事件；`ConfigContributor/ContextContributor/McpServerContributor/ApprovalReviewContributor`、`ExtensionData` |
| 9 技能 | 有 | `skills/src/*`、`ext/skills`、`core/src/mcp_skill_dependencies.rs`、`core/src/agents_md.rs` | `SkillMetadata`、`parse_skill_frontmatter_metadata`、`install_system_skills` |
| 10 交互层 | 有 | `tui/src/*`、`app-server/`、`app-server-protocol/src/protocol/common.rs:530`、`sdk/{typescript,python}` | JSON-RPC v1/v2：`initialize`、`thread/start|resume|read`、`turn/start|interrupt`、`item/*`、服务端反向审批请求 |
| 11 可观测 | 有 | `otel/`、`analytics/src/reducer.rs`、`turn-milestones/`、`turn_timing.rs`、`rollout-trace/`、`cli/src/doctor.rs` | `SessionTelemetry`、事件归约 `reducer`、`MilestoneWatches`、`ToolBatchTiming` |
| 12 工程约束 | 有 | `rollout/src/{writer_lock,compression,state_db}.rs`、`tui/src/session_lock/*`、`app-server-daemon/src/install_lock.rs` | JSONL 追加 + zstd、SQLite 索引、跨平台文件锁、原子安装/迁移 |

**未发现**显式的重复/循环检测（无 repetition/stuck 判定）；循环只受 `rollout_budget`、上下文窗口、取消与 `max_retries` 约束。turn 状态不是枚举状态机，而是 `ActiveTurn` 槽位 + 事件流 + `TaskKind`。

## 3. 框架之外的机制

### 3.1 Guardian 自动审批复核

- 问题：把"人工批准"变成可策略路由的自动复核，同时保留证据与追责。
- 位置：`codex-rs/core/src/guardian/{mod,review_session,input_budget,request_budget}.rs`、`codex-rs/ext/guardian-v2`、`codex-rs/ext/guardian-v3`。
- 差异：审批不是布尔菜单，而是 `ApprovalsReviewer` 路由；复核有独立 token/证据预算与超时；**沙箱升级重试必须重新复核**（`core/src/tools/orchestrator.rs`）；`strict_auto_review` 可强制。

### 3.2 跨 agent 树的 Rollout Budget

- 问题：一次会话（含所有子 agent）的共享消耗上限与预警。
- 位置：`codex-rs/core/src/rollout_budget.rs`、`core/src/context/rollout_budget.rs`、`core/src/agent/control/budget.rs`。
- 差异：同时计 token 与"预算单位"，sampling/prefill 权重不同；到阈值把 `<rollout_budget>` 片段注入上下文；耗尽后仍保留已消费 response 的账。

### 3.3 World State：可 diff、可持久化的上下文分节

- 问题：几十类易变上下文（模型/权限/工具/环境/插件/多 agent 模式）不每轮整段重发。
- 位置：`codex-rs/core/src/context/world_state/mod.rs`（`WorldStateSection::render_diff(previous)`、`Placement::{Prefix,Standalone,Mergeable}`、`section_snapshot`）；`core/src/session/rollout_reconstruction.rs` 的 `world_state_baseline`。
- 差异：以变更片段而非固定系统提示组织；快照随 rollout 持久化，resume 时恢复 baseline。

### 3.4 可插拔执行环境 + 沙箱状态外传

- 位置：`core/src/environment_selection.rs`、`exec-server/`、`codex-mcp/src/sandbox_metadata.rs`。
- 差异：MCP 工具调用 `_meta` 携带 `codex/sandbox-state` 与 `codex/sandbox-launcher`，服务端可复用同一策略跑 `codex sandbox`；"缺席不等于可无沙箱回退"。

### 3.5 Code Mode（V8 内编排工具）

- 位置：`codex-rs/code-mode-runtime/`（V8 isolate、cell actor）、`code-mode-protocol`（`exec`/`wait` 工具、`CellId`、执行限额）、`core/src/tools/code_mode/*`。
- 差异：模型写 JS，在 cell 中嵌套调用工具并可 yield/续等；有独立输出截断与进程指标。

### 3.6 渐进式工具披露

- 位置：`core/src/tools/handlers/tool_search_spec.rs`、`mcp_tool_exposure.rs`、`spec_plan.rs`（`DiscoverableTool`）、`request_plugin_install`。
- 差异：默认只暴露检索入口，按查询返回 deferred 工具；插件安装本身也是工具。

### 3.7 审批缓存语义与一次性人工检查点

- 位置：`core/src/tools/sandboxing.rs:56-140`（按序列化 key 缓存 `ApprovedForSession`，多 key 全命中才跳过）、`core/src/state/turn.rs` 的 `PendingApproval::validate`。
- 差异：以"命令/补丁键"而非工具名授权；托管 `prompt-user` 规则禁止会话复用；重试沿用缓存避免二次弹窗。

### 3.8 沙箱拒绝 → 升级重试的编排

- 位置：`core/src/tools/orchestrator.rs`、`core/src/tools/sandboxing.rs`（`SandboxAttempt`、`SandboxOverride`）、`unified_exec/stdin_approval.rs`、`tools/network_approval.rs`。
- 差异：统一"审批 → 选沙箱 → 执行 → 识别 denial → 在策略允许下换权限重试"；网络审批可延迟到代理侧域名拦截时触发。

### 3.9 Containment 完整性检查

- 位置：`sandboxing/src/sandbox_integrity/*`、`exec-server/src/sandbox_integrity/runner.rs`。
- 差异：检查"当前策略是否让沙箱自身依赖（bwrap/launcher）可写"，即防自我逃逸；目前是观测/遥测，不阻断。

### 3.10 Rollout 压缩 + SQLite 索引 + 反向扫描

- 位置：`rollout/src/compression.rs`（`.jsonl.zst`、冷文件后台压缩）、`state_db.rs`、`reverse_jsonl_scanner.rs`。
- 差异：JSONL 仍是唯一事实源，SQLite 只做可查询索引/回填；压缩对读取透明。

### 3.11 保留事实与摘要解耦

- 位置：`history/src/retained_context.rs`、`core/src/compact_retained_tool_outputs.rs`、`compact_remote_v2.rs`。
- 差异：压缩换掉模型窗口，但用户原话、已验证问答、授权证据、`retain_across_windows` 工具输出被带外保留。

### 3.12 后台/远端压缩

- 位置：`core/src/session/async_compaction.rs`、`compact_remote_v2.rs`、`compact_token_budget.rs`。
- 差异：压缩可作为并行后台请求（带 history_version 校验），也支持服务端 compaction；token-budget 模式是"重置窗口"而非摘要。

### 3.13 Goal / Memories 长时程机制

- `ext/goal`：跨 turn 持久目标 + token 预算 + steering（`GoalService`、`PreviousGoalSnapshot`）。
- `memories/{read,write}` + `ext/memories`：两阶段离线记忆（rollout 抽取 → 全局合并），由 state DB 认领任务，仅根会话异步跑。

### 3.14 实时语音与 handoff

- 位置：`core/src/realtime_conversation.rs`、`realtime_history/`、`codex-api/src/endpoint/realtime_*`、`tui/src/realtime_call.rs`。
- 差异：语音会话与文本线程可交接（`RealtimeItem::TurnInputAccepted` 回执），不是旁路功能。

## 4. 值得借鉴的三处

1. **World State 分节 diff + 快照恢复**：把上下文当"可比较的状态机"而非拼接模板，既省 token 又让 resume/压缩后的 baseline 可重建。
2. **权限三层叠加**：execpolicy（Starlark 前缀规则，含 `match/not_match` 自测与 `host_executable` 路径约束）→ 审批缓存/一次性人工检查点 → Guardian 自动复核，且升级重试强制重新复核。
3. **沙箱可移植性**：Seatbelt / bubblewrap+seccomp / Windows token + 网络代理统一为 `SandboxManager`，并把策略作为不透明 `sandbox-state` 经 MCP `_meta` 交给外部执行者。
