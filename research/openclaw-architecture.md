# OpenClaw 运行时架构地图

采集日期：2026-12-08。来源：`openclaw/` 源码与文档。标注【已核验】的路径已在本机确认存在；其余来自目录遍历与文档描述。

## 0. 先澄清仓库结构

- 运行时在 `openclaw/src/`（npm 包名 `openclaw`）。
- `openclaw/packages/clawdbot/` 与 `packages/moltbot/` 是仅含 `package.json`、`index.js`、`scripts/postinstall.js` 的兼容转发层，**没有运行时逻辑**。
- 架构文档：`openclaw/docs/pi.md`（Pi 集成架构）、`openclaw/docs/reference/session-management-compaction.md`【已核验】。

## 1. 总体数据流

```text
渠道消息 → 归一化 → 解析 sessionKey → runEmbeddedPiAgent()
        → 构造 pi AgentSession → session.prompt()
        → pi 内核执行 LLM/工具循环 → 事件订阅回传
        → 渠道出站适配器发送回复
```

单 Gateway 进程拥有：会话、调度器、渠道连接、插件、控制面。CLI/TUI/Web/原生 App 都是 Gateway 客户端，也可本地内嵌 runner。

## 2. 子系统与落点

| 子系统 | 关键文件 | 核心类型/函数 |
|---|---|---|
| 循环与 turn 编排 | `src/agents/pi-embedded-runner/run.ts`【已核验】、`run/attempt.ts`【已核验】、`src/auto-reply/reply/agent-runner-execution.ts` | `runEmbeddedPiAgent()`、`runEmbeddedAttempt()`、`runAgentTurnWithFallback()` |
| 事件订阅 | `src/agents/pi-embedded-subscribe.ts`【已核验】 | `subscribeEmbeddedPiSession()`，消费 `message_*`、`tool_execution_*`、`turn_*`、`agent_*`、`auto_compaction_*` |
| 模型抽象 | `src/agents/pi-embedded-runner/model.ts`、`src/config/types.models.ts`、`src/agents/model-auth.ts`、`auth-profiles/`、`model-fallback.ts`、`failover-error.ts` | `resolveModel()`、`ModelApi` 联合类型、`runWithModelFallback()`、`FailoverError` |
| 工具注册与 schema | `src/agents/pi-tools.ts`【已核验】、`pi-tools.schema.ts`【已核验】、`openclaw-tools.ts`、`tools/common.ts`、`pi-tool-definition-adapter.ts` | `createOpenClawCodingTools()`、`AnyAgentTool`、`normalizeToolParameters()`、`cleanToolSchemaForGemini()` |
| 工具策略 | `src/agents/tool-policy.ts`【已核验】、`tool-policy-pipeline.ts`、`pi-tools.before-tool-call.ts` | `applyToolPolicyPipeline()`、`resolveEffectiveToolPolicy()`、`runBeforeToolCallHook()` |
| 执行审批 | `src/infra/exec-approvals.ts`【已核验】、`src/agents/bash-tools.exec-approval-request.ts`、`src/gateway/exec-approval-manager.ts` | `ExecSecurity(deny|allowlist|full)`、`ExecAsk(off|on-miss|always)`、`exec.approval.*` |
| 沙箱 | `src/agents/sandbox/*`【已核验】 | `resolveSandboxContext()`、`SandboxConfig`（mode/scope/workspaceAccess），Docker 默认只读根、`network:none`、`capDrop:ALL` |
| 会话索引 | `src/config/sessions/types.ts`、`store.ts`、`paths.ts` | `SessionEntry`、`loadSessionStore()`、`~/.openclaw/agents/<id>/sessions/sessions.json` |
| 转录 | 每会话一个 `sessions/<sessionId>.jsonl`，由 pi `SessionManager` 管理 | `SessionManager.open()`、`repairSessionFileIfNeeded()`、`limitHistoryTurns()` |
| 写入一致性 | `src/agents/session-write-lock.ts`、`session-transcript-repair.ts`、`transcript-policy.ts` | 写锁 + 转录修复 |
| 提示组装 | `src/agents/system-prompt.ts`、`pi-embedded-runner/system-prompt.ts`、`bootstrap-files.ts`、`workspace.ts` | `buildAgentSystemPrompt()`、`buildEmbeddedSystemPrompt()`，注入 `AGENTS.md`/`SOUL.md`/`TOOLS.md`/`IDENTITY.md`/`USER.md`/`MEMORY.md` |
| 压缩 | `pi-embedded-runner/compact.ts`【已核验】、`src/agents/compaction.ts`、`context-window-guard.ts`、`context-pruning/` | `compactEmbeddedPiSessionDirect()`、`generateSummary()`、`reserveTokensFloor` |
| 子 agent | `subagent-spawn.ts`、`subagent-registry.ts`【已核验】、`subagent-announce.ts` | `spawnSubagentDirect()`、`SubagentRunRecord`、完成推送 |
| MCP | 无核心客户端 | `VISION.md` 明确委托外部 `mcporter` CLI；`src/acp/translator.ts` 忽略 ACP `mcpServers` |
| 技能 | `src/agents/skills/*` | `loadWorkspaceSkillEntries()`、`buildWorkspaceSkillsPrompt()`、`syncSkillsToWorkspace()` |
| 插件 | `src/plugins/types.ts`【已核验】、`registry.ts`、`plugin-sdk/index.ts` | `OpenClawPluginApi`、`PluginHookName` |
| 网关 | `src/gateway/server.impl.ts`【已核验】、`protocol/index.ts`、`server-methods-list.ts` | WS 控制面 + HTTP `/v1/chat/completions`、`/v1/responses`、`/tools/invoke` |
| 渠道 | `src/channels/plugins/types.plugin.ts`、`src/{telegram,whatsapp,discord,slack,signal,imessage,web}/` | `ChannelPlugin`、`ChannelManager` |
| 定时/心跳 | `src/cron/service.ts`【已核验】、`src/infra/heartbeat-runner.ts` | `CronSchedule(at|every|cron)`、`startHeartbeatRunner()` |
| 前端 | `src/cli/*`、`src/tui/*`、`ui/`、`apps/{macos,ios,android}`、`src/acp/*` | CLI 命令、pi-tui、Web 控制台、ACP over stdio |

## 3. 对设计框架的贡献

1. **网关式架构**：会话路由（`sessionKey`）与执行分离，使同一会话可被多渠道、多前端复用。对应框架第 10 面。
2. **模型容灾分层**：模型解析、鉴权（轮转+冷却）、fallback、错误分类四个模块分开，是"错误分类驱动恢复"的完整样本。对应第 2 面。
3. **安全二维模型**：`ExecSecurity`（允许什么）× `ExecAsk`（何时问人）比单一"审批开关"更可配置。对应第 6 面。
4. **沙箱与审批分离**：容器级隔离与审批层各自独立配置，证明"审批不是沙箱"是工程共识。对应第 6 面。
5. **通道抽象的字段集**：`ChannelPlugin` 把 config/outbound/gateway/security/threading/messaging/status/agentTools 全部显式化，说明"接一个 IM"远不止收发消息。对应第 10 面。
6. **MCP 的取舍**：核心不做 MCP 客户端而委托外部进程，说明协议集成可以作为扩展而非内核。对应第 8 面。
7. **压缩的工程细节**：`reserveTokensFloor`（默认 20k）、`context-window-guard`、`context-pruning/`、`compaction-safeguard` 扩展，说明压缩必须留输出余量并允许扩展干预。对应第 4 面。
