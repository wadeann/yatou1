# Claude Code 官方仓库勘察

快照：`agent/sources/claude-code`，`main` @ `b4b6968d`（2026-12-08）。许可证：Anthropic 商业条款（非开源）。
路径均相对 `agent/sources/claude-code/`。

## 0. 结论先行

**该仓库不含 Claude Code CLI 主程序源码**：没有 `package.json`、`src/`、`bin/`；CLI 以预编译二进制分发，npm 安装已弃用。

仓库中唯一可分析的实现是 `mods/`：7 个 TypeScript 内建插件（mod），以及一份约 25,848 行的生成式插件 API 声明 `mods/types/claude-code.d.ts`。

因此本仓库能证明的是**扩展面/插件运行时契约**；控制循环、模型调用、工具执行等核心实现只能从事件契约反推，均属"契约可见、实现未验证"。

> **版本警告（2026-12-08 补充）**：本仓库 `mods/types/claude-code.d.ts` 描述的是较新版本的插件 API。与 2.1.88 还原源码（`research/claude-code-impl.md`）对照，`$` 动词、五层 hook tier、`door` 分类、`AgentSpec.autoCompactWindow` 等在 2.1.88 中**不存在**。因此：
> - 讨论"扩展面演进方向"时用本文件；
> - 讨论"已发布版本如何实现"时必须用 `research/claude-code-impl.md`；
> - 两者不可混用为同一版本证据。

## 1. 仓库地图

- 语言/构建：TypeScript（`mods/tsconfig.json`，`noEmit`，ES2023）；无根构建系统，无 `package.json`；另有 PowerShell/Bash/Python 辅助脚本。
- 入口：无运行入口；插件入口为 `mods/*/hooks/register.ts` 的 `register(on, options)`。
- 模块：`mods/`（唯一实现）、`examples/`（配置样例）、`plugins/`（仅 README）、`.claude-plugin/marketplace.json`（指向外部仓库）、`scripts/`（GitHub issue 自动化）、`Script/`（devcontainer 启动器）、`.github/`、`CHANGELOG.md`（13,071 行）。
- `mods/` 内 7 个插件：`agents-md`、`diff`、`easel`、`hipaa-default`、`privacy`、`sec-default`、`telemetry`。

## 2. 十二面（契约视角）

| 面 | 可观察内容 | 位置 |
|---|---|---|
| 1 控制循环 | 无实现。契约有 `turn.start/step/complete/abort`、`session.stop/state`、`AgentStatus`；插话语义见 CHANGELOG 的 `consent`、`wait:false` | `mods/types/claude-code.d.ts:820-980`、`:6937-6958`；CHANGELOG:863 |
| 2 模型层 | 无实现。`$.model.complete/stream` 支持 `from` 复用缓存前缀；多 provider 由独立 `gateway` 子命令承担（upstreams 顺序故障转移、模型目录） | `examples/gateway/aws/gateway.yaml.example:75-110`；CHANGELOG:12 |
| 3 工具层 | 契约完整：`RegisteredToolSpec`、`tool.describe/offer/list/register`、`tool.call/check/judge/run`，结果含 `result/context/content/isEnd/deny` | `:14515`、`:5838-5911`、`:7008-7022`；`mods/agents-md/hooks/register.ts:230-300` |
| 4 上下文工程 | 强契约：`prompt.section/context/compose/attachment/mention/submit`，分段带 `scope`（shared/session）排序；`session.compact`；`instructionFiles` 含 `memory_type`、`load_reason` | `:6145-6278`、`:6806`、`:8443-8444` |
| 5 会话与状态 | 契约：`session.append/load/compact/measure/send/receive/attach/detach`；`session.append` 有 **door** 分类（attachment/hook-context/compaction/tool-message/note/queue） | `:6767-6782`；`mods/sec-default/hooks/register.ts:70-88`；CHANGELOG:4108 |
| 6 权限与安全 | 真实实现：`sec-default`（组织策略压过用户插件）、`hipaa-default`、`privacy`（内容级 DLP）；配置面有 `allowManagedPermissionRulesOnly`、`allowManagedHooksOnly`、`strictKnownMarketplaces`、沙箱 `filesystem/network/credentials` | `examples/settings/settings-strict.json`、`examples/settings/settings-hipaa.json:65-130` |
| 7 子 agent | 契约最完整：`AgentSpec` 含 `tools/disallowedTools/model/effort/permissionMode/mcpServers/hooks/maxTurns/autoCompactWindow/skills/initialPrompt/memory/background/omitClaudeMd/isolation(worktree|remote)`；事件 `agent.offer/spawn/report/call/register` | `:822-925`、`:930-963` |
| 8 扩展点 | `plugin.json` + `hooks/hooks.json`（`modules:["./register.ts"]`）+ `userConfig`；`engines["claude-code"]` 版本门；`dependencies/provides/types` 契约组合 | `:10084-10088`；`mods/README.md` |
| 9 技能 | 仅契约：`skill.prompt`、`AgentSpec.skills` 预载；无技能包实现 | — |
| 10 交互层 | 契约极重：`ui.render/resolve/press/input/select/key/pointer/scroll/focus/tip/offer`、`ui.open/place/blit/notify`；多客户端 `session.attach/detach`；`classic.*` 兼容旧 settings hooks | `:5911-6082`、`:1864-1886` |
| 11 可观测 | `mods/telemetry` 是真实实现（批量发送、按 tier 拒绝非官方来源）；`session.measure/usage`；评测只有 `claude plugin test` 夹具 | `mods/telemetry/hooks/register.ts:20-123` |
| 12 工程约束 | 无 JIT；hook 预算（`HookBudget`，等待 `next`/`$` 不计时）；`copyHash` 完整性校验与 tier 降级；跨平台 MDM/devcontainer | `:7859`、`:9818-9824`、`:20620-20640` |

## 3. 框架之外的机制

| 机制 | 解决什么 | 位置 | 与默认做法差异 |
|---|---|---|---|
| 五层 hook 链 + 显式降权 `next.to` | 组织策略与用户插件同链共存、不可被绕过 | `:20585-20672`；`mods/sec-default/hooks/register.ts:58-70` | hooks 有权威层级：tier = prepend/user/append/builtin/core；`next.to(e,'append')` 只能向更内层跳；`origin.tier/plugin` 可判定来源 |
| 每个 `$` 动词都可拦截（能力式效应系统） | 不只工具调用，`fs.read`、`process.run/spawn`、`settings.read`、`env.get`、`session.identity`、`telemetry.*` 全部是事件 | `OperationEventOf`（`:10240-10700`） | 把宿主 API 变成 hook 面，策略可在系统调用级落地 |
| 配对 `.catch` + 预算失败关闭 | hook 抛错/超时不应静默放行 | `:5806-5808`、`:7859-7862`、`:9818-9824` | 超预算视为"缺席"，由 `.catch` 或下层决定；等待下游时预算冻结，避免级联误杀 |
| `session.append` 的 door 分类 | 区分"谁在改转录" | `:6767-6782`；`sec-default:70-88` | 写入点按来源分门，审计/策略可按 door 精确授权 |
| `claude plugin validate` 静态门禁 | 加载前发现越界（bin/、路径逃逸、未声明 state、gating hook 无 catch、类型错误） | CHANGELOG:262/2530/4683/2490 | 供应链校验做成 API 面静态分析，而非运行时才炸 |
| 热重载对齐 turn 边界 | 插件更新不能撕裂进行中的轮次 | CHANGELOG:1775；`:6960-6970` | reload 在 turn 末生效；`engine.create` 可增删 noun 且禁止替换他人 noun |
| `AgentSpec` 级隔离/记忆 | 子 agent 不只是 prompt + tools | `:822-925` | 含 `memory`、`isolation`、`omitClaudeMd`、`autoCompactWindow`、`initialPrompt`，`agent.report` 可拦截汇报 |
| 网关作为模型层边界 | 企业身份/RBAC/审计/遥测不在 CLI 内 | `examples/gateway/*/gateway.yaml.example` | OIDC + 组→managed settings + 服务端身份戳 + upstream 故障转移 |
| 隐私作为出站内容检查 | 防止把账号邮箱当客户身份发出 | `mods/privacy` | 规则基于"载荷语义 + 脚本文件内容"而非路径 allow/deny |
| 长驻子进程 token API | 编辑器/LSP/监视器类插件 | `$.process.open/send/read/signal`（`:10674-10696`）；CHANGELOG:261 | 比一次性 `process.run` 多句柄与信号 |

## 4. 不可作为实现证据的内容

- `plugins/README.md`、`.claude-plugin/marketplace.json`：只声明插件结构与外部 `git-subdir` 源，无插件代码。
- `examples/settings/*.json`、`examples/mdm/*`：组织配置样例（README 自述 community-maintained），可作 schema 证据，不可作执行逻辑证据。
- `examples/gateway/**`、`Script/*`、`scripts/*`、`.claude/commands/*.md`、`.github/**`：运维/仓库自动化。
- `mods/types/claude-code.d.ts` 是生成声明，**不含工具 schema 表**；核心循环仍未验证。

## 5. CHANGELOG 中的设计演进信号

1. `$.model.complete/stream` 增加 messages/tools 与 `from` 前缀续接 → 插件获得带 prompt cache 的模型调用能力。
2. mod 代码改为无 JIT 执行 → 插件沙箱化/可预测延迟优先于峰值性能。
3. 新增 `$.process.open` 长驻子进程与 `view.isScrolledBack` → 扩展面从请求-响应走向有状态会话。
4. HTTP hooks 需把 host 列入 `sandbox.network.allowedDomains` → hook 自身也受网络策略约束。
5. `prompt.submit` 增加 `consent` 与 `next.origin.isByPerson`，支持 `wait:false` 在下一 step 插入运行中轮次 → 明确"人发起 vs 插件代发"的同意语义。

## 6. 值得借鉴的三处

1. **权限不是开关而是可组合的链**：五层 tier + `next.to` 单向降权 + `origin` 溯源，使"组织策略压过用户插件"在同一 hook 模型中表达。
2. **失败关闭的工程化**：`.catch` 配对、预算冻结、超时即缺席、错误按插件名上报。
3. **Agent 定义即配置**：`AgentSpec` 覆盖记忆、隔离、压缩窗口、技能预载、汇报拦截。
