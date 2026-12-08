# opencode 实现勘察

快照：`agent/sources/opencode`，`dev` @ `23ec23f8`（2026-12-08），根 `package.json` 版本 `2.4.6`，MIT。
路径均相对 `agent/sources/opencode/`。

## 1. 仓库地图

- TypeScript、Bun 1.4、turbo、Effect 4（`Layer`/`Context.Service`）、drizzle-orm + `bun:sqlite`；部分包用 Rust（`cli-rs`、`process-daemon`）。
- 入口：`packages/cli/src/index.ts`（CLI/TUI/run/acp）、`packages/tui/src/app.tsx`、`packages/app`（SolidStart Web）、`packages/desktop`（Electron）。
- 分层：`schema` → `protocol` →（`core`、`server`）；`client` 依赖 schema/protocol；`sdk` 组合三者（根 `AGENTS.md`）。
- 关键目录：`packages/core/src`（60+ 领域模块）、`packages/protocol/src/groups/*`、`packages/server/src/handlers/*`、`packages/client/src/{promise,effect,solid}`、`packages/plugin/src`。
- 生成物：`packages/protocol/openapi.json`（1.0MB）、`packages/client/src/*/generated`（`bun run generate` 生成，禁止手改）。

## 2. 十二面对齐

| 面 | 状态 | 关键位置 / 类型 |
|---|---|---|
| 1 控制循环 | 有，刻意无内存 tool loop | `core/src/session/execution.ts`（`SessionExecution`，write-ahead claim、`drain`）、`session/run-coordinator.ts`（同 session 合并、跨 session 并发）、`session/runner/step.ts`（`Outcome` = Completed/Retry/RecoverFull/Compacted/TrimMedia/RequireSignature/OutputLimit）、`session/inbox.ts` |
| 2 模型层 | 有 | `core/src/provider.ts`（按名懒加载 `@opencode/ai/providers/*`，缺失时 `Npm.add`）、`aisdk.ts`、`model-resolver.ts`、`model-retry.ts`、`models-dev.ts`、`session/model-request.ts` |
| 3 工具层 | 有 | `core/src/tool.ts`（`Tool.Service`、`snapshot`、`transform`）、`tool/runtime.ts`、`tool-output.ts`（2000 行/50KiB 截断 + 落盘 7 天）、`tool/plugin/*` |
| 4 上下文工程 | 有 | `session/context.ts`（`select`/`load` 两阶段，指令源按"共享→专属"排序）、`session/instruction-state.ts`（epoch/delta/blob 去重）、`session/compaction.ts` |
| 5 会话与状态 | 有，SQLite 事件溯源 | `session/sql.ts`（`session_v2`/`session_message`/`session_part`/`session_inbox`/`blob`）、`session/projector.ts`、`session/revert.ts`、`snapshot.ts` |
| 6 权限与安全 | 有 | `permission.ts`（`ask`/`assert`/`reply`，Declined/Corrected/Blocked）、`permission/policy.ts`（override/fallback 代数、`reachableEffects`）、`permission/saved.ts`、`managed-policy.ts` |
| 7 子 agent | 有（工具名 `subagent`） | `tool/plugin/subagent.ts`（后台运行、`sessionID` 续聊、深度限制）、`session/execution/subagent-report.ts`、`subagent-job.ts`、`subagent-depth.ts` |
| 8 扩展点 | 有，双 API | `core/src/plugin.ts`、`core/src/plugin/hooks.ts`（6 域：aisdk/session/permission/push/shell/tool）、`packages/plugin/src/{effect,promise,tui,gui}` |
| 9 技能 | 有 | `core/src/skill.ts`、`skill/discovery.ts`、`tool/plugin/skill.ts` |
| 10 交互层 | 有 | `packages/tui`（OpenTUI + Solid）、`packages/app`、`packages/desktop`、`cli/src/acp/*`、`protocol/src/api.ts` + `server/src/routes.ts` |
| 11 可观测/评测 | 有 | Effect span、`core/src/event-logger.ts`、`session/stats.ts`、`session/usage.ts`、`packages/simulation` + simulation 替换层 |
| 12 工程约束 | 有 | `core/src/effect/keyed-mutex.ts`、`kv/lease.ts`（`LeaderLease`）、`database/migration*`、`flag.ts` |

补充：LSP 仅有配置 schema、设置页与 `lsp` 权限项，运行时尚未实现（`file-mutation.ts:191`、`tool/plugin/edit.ts:274` 注释 "after LSP runtime exists"）；formatter 是真实实现（`formatter.ts` + `formatter/builtins.ts`）。

## 3. 框架之外的机制

### 3.1 Code Mode（自研语言解释器）

- 问题：模型不再只发 JSON tool call，而是写受限程序批量调工具。
- 位置：`packages/codemode/src`、`packages/codemode/README.md`、`core/src/codemode/{tool,repl,snapshots,job}.ts`、`core/src/tool.ts` 的 `codemode` 选项、`tool/model-policy.ts`。
- 差异：基于 psychoscript 的"仅实现支持语法"白名单解释器（无网络/FS/进程），支持 namespace、工具目录搜索、`maxToolCalls`、REPL 快照恢复、`agent()/llm()` 子调用。工具沙箱从"进程隔离"变为"语言子集 + 宿主能力注入"。

### 3.2 事件溯源 + 重启恢复

- 位置：`session/projector.ts`、`bus.ts`（带 `commit` 的 durable publish）、`session/execution.ts` 的 `claimOnCommit`/`store.claim`、`session/execution/restart.ts`（`DEFAULT_MAX_ATTEMPTS=10`）、`session_v2` 的 `resume_attempts/time_suspended`。
- 差异：执行 claim 是数据库里的恢复标记（SIGKILL 后仍生效），shutdown 中断保留 claim 以便重启续跑；恢复是 DB 属性而非退出钩子。

### 3.3 Git tree 快照作为内容寻址 FS

- 位置：`core/src/snapshot.ts`（`Global.data/snapshot/<project>/<hash>` 独立 bare 仓库，`capture/files/diff/restore`）、`session/revert.ts`（stage/clear/commit，逐文件恢复）。
- 差异：回滚单位是文件树而非消息，可跨消息选取，可与 `patch` 工具共享。

### 3.4 指令分层与 prompt cache 维护

- 位置：`session/context.ts` 的 `Instructions.combine` 顺序、`session/instruction-state.ts`（`InstructionEntryTable`/`InstructionBlobTable`/`InstructionStateTable`、`InstructionsUpdated` 增量事件）、`session/instruction-entry.ts`。
- 差异：把"AGENTS.md 变更"做成带 epoch 的增量事件，内容按 hash 去重，明确为 cache 前缀稳定性服务。

### 3.5 投递/steering 词汇表

- 位置：`session/inbox.ts`（`Delivery`、`Promotable`、`Reach`、`retireWakes`、`enqueued_seq` 唯一索引）。
- 差异：把"插话"分成队列、steer（步边界）、control（可取消/可改）、promotion 优先级；持久化 admission 与执行解耦。

### 3.6 Goal 自主循环

- 位置：`core/src/plugin/goal.ts`（`MAX_ROUNDS=50`、`MAX_STALLS=3`、`WAIT_LIMIT=30m`、`judge.txt` 判定 done/continue/blocked/wait）。
- 差异：循环检测只防死循环；这里是带裁判模型与背景工作等待的长期目标机。

### 3.7 Automation（cron/事件触发）

- 位置：`core/src/automation.ts`、`automation/{code,shell,event,sql}.ts`、`kv/lease.ts` 选主。
- 差异：可定时或由事件触发创建子 session 运行，使用 `Permission.Unattended` 在无人值守时结算 ask。

### 3.8 跨机执行（Machine/Workspace）

- 位置：`core/src/machine/{iroh,noise,link,machines,driver}.ts`、`workspace.ts`、`environment/*`。
- 差异：Iroh QUIC + Noise 握手 + 自定义分帧；路径带 `machine:`/`wrk_` 前缀，权限判定需处理跨主机大小写。

### 3.9 权限代数

- 位置：`permission/policy.ts`（`override`/`fallback`、`evaluateAll`（deny>ask>allow 格）、`reachableEffects`、`site()`）。
- 差异：区分"覆盖层"与"仅结算 ask 的回退层"，保证 deny 不会被后加的窄规则撤销；`reachableEffects` 对任意资源做可靠过近似。

### 3.10 工具结果治理与 MCP 池

- `tool-output.ts`（截断 + 保留文件 + 7 天清理）；`artifact.ts`/`blob-store.ts`（大产物上传/本地 provider）。
- `core/src/mcp/pool.ts`（同 key 跨 Location 复用连接，最后一个释放才关闭；legacy 协议不池化）、`mcp/oauth.ts`、`mcp/resilience.ts`。

## 4. 值得借鉴的三处

1. **可推理的权限格**：`override`/`fallback` 两种组合语义 + `reachableEffects` 可靠过近似，比"字符串 glob 最后匹配"更难写出绕过。
2. **崩溃安全的执行 claim**：claim 与 `Execution.Started` 同事务写入，terminal 释放，shutdown 故意保留；重启按 `resume_attempts` 限额续跑并注入 "server restarted" 合成消息。
3. **为缓存而设计的上下文装配**：指令源按共享度排序，变更以 epoch+delta+blob hash 增量写入，token 估算以"最近一次 provider 实测 prompt"为锚点（`estimatePrompt`）。
