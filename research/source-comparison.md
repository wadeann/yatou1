# 四个实现的横向对比

输入：`agent/sources/{codex,opencode,oh-my-pi,claude-code}` 快照（提交号见 `agent/sources/README.md`）。
目的：区分"稳定抽象"与"单家产品选择"，并为 `DESIGN-FRAMEWORK.md` 补充第 13–18 面提供证据。

## 0. 证据强度

| 实现 | 源码可得 | 可验证范围 |
|---|---|---|
| codex | 全部（Rust） | 循环、工具、沙箱、审批、会话、协议、扩展 |
| opencode | 全部（TS） | 循环、权限、会话、快照、插件、Code Mode |
| oh-my-pi | 全部（TS + Rust natives） | 循环、上下文、压缩、审批、子 agent、扩展 |
| claude-code | **无**（仅 `mods/` 插件与契约声明） | 扩展面/权限链/审批语义；内核未验证 |

结论中凡涉及 Claude Code 内核的，均只作"契约层证据"。

## 1. 十二面：三家实现的共同点

| 面 | 收敛结论 | 证据 |
|---|---|---|
| 1 循环 | 都是"显式调度器 + 事件流"，不是递归；中断是独立语义 | codex `session/turn.rs`；opencode `session/execution.ts`；omp `agent-loop.ts` |
| 2 模型层 | 方言归一独立成层；容灾分"provider 内重试/凭据"与"会话级 fallback"两层 | codex `responses_retry.rs`；omp `auth-retry.ts`；opencode `model-retry.ts` |
| 3 工具 | 工具结果硬截断 + 全文外置；schema 有运行时清洗/降级 | codex `utils/output-truncation`；omp `SessionTools`；opencode `tool-output.ts` |
| 4 上下文 | 静态前缀与动态内容分离；技能只注入索引 | codex World State；omp append-only；opencode instruction epoch |
| 5 会话 | append-only 日志 + 重建；压缩是日志里的记录而非破坏性改写 | codex rollout；opencode SQLite 投影；omp JSONL 树 |
| 6 权限 | 能力分级 + 策略优先于模式 + 未知默认拒绝 | codex execpolicy/approvals；opencode 权限格；omp 四模式三档 |
| 7 子 agent | 深度限制、独立会话、可续聊、可杀 | 三家都有 |
| 8 扩展 | 生命周期事件 + 注册面；失败不能拖垮 turn | codex hooks 14 事件；omp ~40 事件；opencode 6 域 |
| 9 技能 | `SKILL.md` + frontmatter + 按需读取 | codex `skills/`；omp `extensibility/skills.ts`；opencode `skill.ts` |
| 10 交互 | 内核与前端解耦，协议化（JSON-RPC/OpenAPI/ACP） | codex app-server；opencode protocol+client；omp RPC/ACP |
| 11 可观测 | 结构化事件 + usage + 里程碑计时 | codex `turn-milestones`；omp `telemetry.ts`；opencode `event-logger.ts` |
| 12 工程 | 写锁/lease/CAS、压缩快照、跨平台特判 | codex `writer_lock`；omp `session-storage`；opencode `keyed-mutex` |

## 2. 分歧点（产品选择，不是共识）

| 主题 | codex | opencode | oh-my-pi |
|---|---|---|---|
| 事实源 | JSONL rollout + SQLite 索引 | SQLite 事件溯源 | JSONL 树 + 可选 Redis/SQL |
| 权限执行点 | 沙箱 + execpolicy + 审批缓存 + Guardian 复核 | 权限格（override/fallback） | 三级能力 + 四模式 + 缓存 |
| 上下文组织 | World State 分节 diff | 指令 epoch/delta | append-only 前缀 |
| 压缩 | 摘要 / token-budget 重置 / 服务端 | 摘要 + ceiling 计算 | 策略链（原生/位图/handoff/shake/摘要） |
| 工具编排 | Code Mode（V8）+ 渐进披露 | Code Mode（自研解释器） | effect 调度 + 投机执行 |
| 多前端 | app-server JSON-RPC | OpenAPI + 生成客户端 | RPC/ACP/TUI |

## 3. 三家共有、但 12 面没写清的机制

### 3.1 上下文是"增量状态机"，不是模板拼接

- codex：`WorldStateSection::render_diff` + `Placement::{Prefix,Standalone,Mergeable}` + 持久化 baseline。
- omp：`StablePrefix`/`AppendOnlyLog` + `SentToolDefinitions` + `inactiveTools`。
- opencode：`instructions` 的 epoch + delta + blob hash。

共同点：**把"已发送字节"当不变量**；变化以 diff/增量表达；压缩与 pruning 必须避开缓存热区。
→ 新设计面 13。

### 3.2 执行调度比"并行/串行"细

- omp：`resolveToolEffect` + `earlierSettled`；`interruptible` 工具才可硬中断；流式参数投机执行。
- opencode：写前 claim 与 `Execution.Started` 同事务；重启按 `resume_attempts` 续跑。
- codex：`ToolOrchestrator` 统一"审批→选沙箱→执行→识别 denial→升级重试"。

共同点：调度器要知道**副作用**与**可恢复点**。
→ 新设计面 14。

### 3.3 审批是可编程复核流水线

- codex：Starlark execpolicy → 审批缓存/一次性检查点 → Guardian（独立 reviewer 子会话，独立预算/超时）。
- opencode：`override`/`fallback` 组合 + `reachableEffects` 可靠过近似。
- claude-code：五层 tier + `next.to` 单向降权 + `origin` 溯源；每个 `$` 动词都可拦截。
- omp：三档 × 四模式 + critical override + 目录/文件级授权。

共同点：审批有**策略语言、权威层级、复核者、失败默认值**四个维度。
→ 新设计面 15。

### 3.4 工具接口正在从 JSON call 走向"受限程序"

- codex：V8 isolate 的 Code Mode（`exec`/`wait`、`CellId`、yield）。
- opencode：psychoscript 白名单解释器（无网络/FS/进程）+ REPL 快照。
- 两家都有渐进式工具披露（tool search / discoverable tools），因为工具数量已超出可常驻 schema 的规模。

→ 新设计面 16。

### 3.5 长时程需要"目标"与"记忆"两个独立服务

- codex：`ext/goal`（跨 turn 目标 + 预算 + steering）、`memories/read|write` 两阶段离线合并。
- opencode：`plugin/goal.ts`（judge 判定 done/continue/blocked/wait，`MAX_STALLS=3`）。
- omp：`unexpected-stop-classifier` + agent-awaits 图 + mnemopi。

共同点：目标状态、停滞判定、记忆抽取与主循环解耦。
→ 新设计面 17。

### 3.6 运行时护栏在流上，而不只在工具前

- omp：TTSR 在 assistant 文本/工具参数流中命中即中断并注入纠正；replay-policy 净化被拒回放。
- claude-code：hook 可拦截 `$` 级操作；`.catch` 配对与预算冻结。

共同点：护栏需要"流内可中断 + 回放不留毒"。
→ 新设计面 18。

## 4. 对框架的影响

| 新增面 | 触发的原面 | 处理 |
|---|---|---|
| 13 上下文增量与缓存工程 | 4 | 在原第 4 面标注"缓存不变量"，细节放 13 |
| 14 执行调度与投机 | 1、3、7 | 原第 1 面补"副作用调度"，细节放 14 |
| 15 审批作为复核流水线 | 6 | 原第 6 面补"策略语言/复核者"，细节放 15 |
| 16 工具编排接口 | 3、8 | 原第 3 面补"工具数量规模化"，细节放 16 |
| 17 目标与记忆服务 | 4、5 | 原第 4 面补"跨会话"，细节放 17 |
| 18 流内护栏与回放净化 | 1、6、11 | 原第 11 面补"回放可用性"，细节放 18 |

## 5. 未采纳的机制（记录原因）

| 机制 | 来源 | 不采纳原因 |
|---|---|---|
| Snapcompact 位图压缩 | omp | 强依赖视觉模型计费与字模工程，收益未在通用场景复现；作为第 13 面的可选策略记录 |
| 跨机执行（Iroh/exec-server） | opencode/codex | 属于部署形态而非设计骨架；在第 14 面作为"执行器可远程化"一句带过 |
| 实时语音 handoff | codex | 领域特化 |
| 自动并行 planner（auto-parallel） | omp | 与第 7 面重叠，且依赖特定模型能力 |
