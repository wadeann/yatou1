# AI Agent 设计框架

> 目标：给定"要做一款 AI Agent"，输出一份可以直接拿去开架构评审的设计面清单，并说明每条结论是怎么来的。
> 证据等级：**【实现】** 本机源码/设计文档，**【课程】** 课程材料，**【推断】** 归纳未直接验证。

## 0. 文档定位

本文不是"Agent 入门"，而是一份**设计空间地图**：它回答"有哪些维度必须做决定、每个维度的可选方案是什么、成熟实现怎么选、选错的代价是什么"。

适用对象：coding agent / 通用任务 agent / 带工具的系统级 agent。对纯 RAG 问答机器人，第 4、5、6 面仍然适用，第 7、8、10 面可裁剪。

---

## 1. 分析过程

### 1.1 样本选择

选样标准：**同类**（都是"LLM + 工具 + 文件系统 + 长会话"的 agent harness）、**可读**（有源码或一手设计文档）、**彼此独立**（不同团队、不同技术栈），以便区分"通用抽象"和"某家产品口味"。

| 样本 | 形态 | 本机可读材料 | 作用 |
|---|---|---|---|
| omp | 终端 coding agent，TypeScript/Bun，多 provider | `omp://` 下 134 篇随代码维护的设计文档 | 提供**最细的机制描述**：会话模型、压缩、审批、子 agent、TUI |
| OpenClaw | 多通道 agent 网关，Node/TS | `openclaw/src/**` 源码 + `docs/pi.md`、`docs/reference/session-management-compaction.md` | 提供**生产级集成层**：网关、通道、cron、插件、沙箱、模型容灾 |
| CMU 11-768 | 课程 + 作业 | `cmu-11-768-ai-agents/lectures/**`、`assignments/01-harness/**` | 提供**外部维度校验**：教学大纲本身就是一份设计面清单 |
| oh-my-pi 源码 | omp 的实际实现 | `agent/sources/oh-my-pi`（`main` @ `e87e15b3`） | 文档 → 代码落点；发现文档未写的机制 |
| Codex 源码 | Rust CLI + app-server | `agent/sources/codex`（`main` @ `04710249`） | 独立实现证据：World State、沙箱、Guardian、Code Mode |
| opencode 源码 | TS/Bun 本地服务端 | `agent/sources/opencode`（`dev` @ `23ec23f8`） | 独立实现证据：权限格、事件溯源、执行 claim、Code Mode |
| Claude Code 官方仓库 | 仅插件/mod 示例 | `agent/sources/claude-code`（`main` @ `b4b6968d`） | **不含内核源码**；只证明扩展面与权限链契约 |
| Claude Code 2.1.88 还原源码 | 从 npm sourcemap 还原的 TS | `agent/sources/claude-code-leak/restored-src` | 已发布版本的循环、工具、权限、会话、压缩实现；非官方、勿转载 |

> 2026-12-08 补充：四个仓库已下载到 `agent/sources/`（采集方式与提交号见该目录 `README.md`）。因此第 13–18 面的结论有源码级证据。Claude Code 另有 2.1.88 还原源码，但版本与官方契约不一致，使用时须区分（见 3C）。

### 1.2 固定问题集

为了避免"读哪算哪"，对每个样本固定问同样七个问题。这七个问题就是后来 12 个设计面的种子：

1. **控制流**：一次用户输入之后，谁在驱动"模型 → 工具 → 模型"的循环？循环的退出条件和取消语义是什么？
2. **状态**：对话、工具结果、模型切换、审批决定分别存在哪里？重启后靠什么重建？
3. **边界**：模型看到的上下文是从哪几段拼出来的？哪些内容是静态的、哪些每轮变化？
4. **权限**：工具执行前有没有一层策略？策略的输入、优先级、失败默认值是什么？隔离到什么程度？
5. **扩展**：第三方如何加工具、加 hook、加通道、加技能？扩展点有没有稳定的生命周期？
6. **并发**：并行工具调用、后台任务、子 agent、多前端同时操作同一会话，如何不互相踩？
7. **失败**：模型报错、工具报错、上下文溢出、进程崩溃、用户中断，各自的恢复路径是什么？

> 方法论要点：**先问失败路径，再问成功路径**。成功路径各家大同小异，失败路径才暴露架构差异（例如 omp 的 `SessionWriteConflictError` 与 lease、openclaw 的 `FailoverError` 分类、压缩的"无进展保护"）。

### 1.3 横向对齐

把七个问题在三个样本上的答案并排放，做两件事：

- **收敛**：多家独立实现都出现的结构 → 视为稳定抽象，写入框架正文（例：append-only 会话日志 + 叶子指针；工具结果外置；模型能力分级；审批分 read/write/exec 三档）。
- **发散**：只有一家这么做 → 视为产品选择，写成"可选方案 + 代价"（例：omp 的 snapcompact 把历史画成图片；openclaw 把 MCP 委托给外部 `mcporter`）。

### 1.4 完整性校验

用 CMU 11-768 的大纲反向检查 12 个设计面是否漏项。课程目录本身覆盖了：工具使用、上下文管理、技能与记忆、规划与多 agent、coding/GUI/深度研究三类域、SFT、RL、沙箱与凭据、OpenHands/LangGraph、可观测性、人机交互、critic/rerank、树搜索。

比对结果补充了三个初版清单里没有的面：

- **评测与可观测性**（课程第 16 讲 + A1 要求对压缩策略做 A/B）——原清单只有"日志"，不足以支撑"改一版 prompt 有没有变好"。
- **人机交互**（第 19 讲）——"什么时候该问人"是产品级决策，不只是 UI。
- **训练视角**（第 8–12 讲）——即使不做训练，也要知道自己的日志格式能否变成训练数据。

### 1.5 结论形成

三个样本在"架构骨架"上高度一致，差异集中在预算策略与产品外壳。由此得到主结论：

> **Agent = 一个事件循环 + 三本账（上下文预算、会话日志、权限），其余全是外壳。**

"三本账"不是比喻，是三个必须长期维护、且互相约束的状态：

1. **上下文账**：这一轮发给模型的 token 从哪来、占多少、超了砍谁。
2. **会话账**：发生过什么、如何重放、如何分支、崩溃后如何续。
3. **权限账**：谁能做什么、批准过什么、默认拒绝什么。

任何新功能最终都会落进这三本账之一；落不进去的功能通常是外壳（主题、快捷键、通知）。

### 1.6 方法局限

- **Claude Code 有两套证据，且版本不同**：官方仓库（2026-12）只有插件契约；2.1.88 还原源码（2026-03）有内核实现。二者不可混用，详见 3C 与 `research/claude-code-impl.md`。
- 还原源码**不完整**：`query/transitions.ts`、snip/reactive/cachedMicrocompact、contextCollapse 等模块缺失，仅能从调用点反推。
- Codex、opencode、oh-my-pi 已有完整源码快照（`agent/sources/`），第 13–18 面主要依据这三家；但快照无 git 历史，**无法看到设计演进过程**，只能看到结果。
- omp 与 openclaw 同属 `pi` 生态（openclaw 直接集成 `pi-coding-agent`），二者在会话/压缩机制上有共同祖先，**不能当作两个完全独立的证据**；独立性由 Codex/opencode 源码与 CMU 课程材料提供。
- 源码分析是"读实现"而非"跑实现"：文中机制均未执行验证，行号随快照版本漂移。
- 本文描述的是"设计空间"，不是"唯一正确答案"。凡是给出默认值的地方，都同时给了推翻它的条件。

---

## 2. 结论总览

### 2.1 分层

```mermaid
graph TD
  U[交互层 CLI/TUI/IDE/IM/ACP] --> G[会话与路由: sessionKey → session]
  G --> L[控制循环: turn 状态机]
  L --> M[模型层: provider / wire format / stream / retry]
  L --> T[工具层: schema → dispatch → 隔离执行 → 结果裁剪]
  L --> C[上下文工程: 组装 / 压缩 / 记忆 / 技能]
  L --> P[权限与沙箱]
  L --> S[会话日志: append-only tree]
  L --> A[子 agent / 后台任务]
  X[扩展: hooks / plugins / skills / MCP] -.-> L
  S --> O[可观测性 / 回放 / 评测]
```

依赖方向是单向的：交互层不直接碰模型；控制循环不直接读文件；上下文工程只读会话账与配置；权限层不依赖模型输出（否则可被 prompt injection 绕过）。

### 2.2 十二个核心设计面 + 六个进阶面

核心面回答"能不能跑起来"；进阶面回答"长任务、规模化、多团队下会不会塌"。进阶面不是每个项目都要做，但一旦命中触发条件，就必须提前设计。

| # | 设计面 | 一句话 | 不做的后果 |
|---|---|---|---|
| 1 | 控制循环 | turn 状态机 + 工具调度 + 取消语义 | 中断行为不可预测，子 agent 与 UI 各发明一套 |
| 2 | 模型层 | provider 抽象 + 方言适配 + 容灾 | 换模型即重写，成本/缓存失控 |
| 3 | 工具层 | schema、执行、隔离、结果治理 | 上下文被工具输出吃光，模型被坏 schema 带偏 |
| 4 | 上下文工程 | 提示分块、技能披露、记忆、压缩 | 长任务必然失忆或爆窗 |
| 5 | 会话与状态 | append-only 事件日志 + 重建 | fork/rewind/续跑/审批恢复全部要打补丁 |
| 6 | 权限与安全 | 能力分级 + 策略优先级 + 沙箱 | 审批形同虚设，一次注入即失守 |
| 7 | 子 agent 与并行 | 派生、工具子集、回传、可观测 | 并行变成互相污染，成本不可归因 |
| 8 | 扩展点 | 生命周期 hooks + 注册面 | 每个需求都改核心，生态起不来 |
| 9 | 技能/知识包 | 目录约定 + 元数据 + 渐进披露 | 提示词膨胀，技能互相覆盖 |
| 10 | 交互层 | 流式、审批 UI、多前端共用事件流 | 每加一个前端复制一套逻辑 |
| 11 | 可观测与评测 | 结构化事件 + 回放 + A/B | 无法回答"这版到底变好没有" |
| 12 | 工程约束 | 写锁、原子性、裁剪下限、跨平台 | 偶发数据损坏、越压越长的压缩 |
| 13 | 上下文增量与缓存工程 | 把"已发送字节"当不变量，变化用 diff/增量 | 每轮整段重发，缓存全灭、成本翻倍 |
| 14 | 执行调度与投机 | 副作用感知的并行、流式参数投机、可恢复 claim | 并行不安全，重启后重复执行或丢执行 |
| 15 | 审批作为复核流水线 | 策略语言 + 权威层级 + 自动复核者 + 升级重试 | 审批退化成"全选允许"，或无法表达组织策略 |
| 16 | 工具编排接口 | Code Mode / 工具检索 / 渐进披露 | 工具过百后 schema 挤爆上下文，轮次成本高 |
| 17 | 目标与记忆服务 | 跨 turn 目标、停滞判定、离线记忆合并 | 长任务靠"再提醒一次"，跨会话从零开始 |
| 18 | 流内护栏与回放净化 | 流式规则中断、拒绝回放清洗 | 错误在生成中途无法阻止，且被回放固化 |

---

## 3. 十二个核心设计面详解

每个面统一用同一模板：**问题 → 必须决定的 → 接口/数据形态 → 参考实现 → 反模式 → 验收标准**。

### 3.1 控制循环

**问题**：从"用户提交一句话"到"任务结束"，中间是一个可能持续数百步、包含并行分支、随时可被中断和插话的过程。需要显式的状态机，而不是递归回调或 `while(true)` 里塞满特判。

**必须决定的**

1. 循环粒度：一步 = 一次模型调用，还是一次"模型调用 + 其全部工具调用"？（推荐：后者，工具批次的原子性影响重放与压缩切点）
2. 停止条件：无工具调用、`finish` 工具、step 上限、token/成本预算、连续无进展计数。至少要有两个（自然结束 + 硬上限）。
3. 取消语义：用户按 Esc 时，是中断当前工具、中断当前 turn、还是取消整个任务？三种都要能表达。
4. 运行中插话：steering（改变当前 turn 方向）与 queue（等当前 turn 结束）是不同语义，必须分开建模。
5. 循环检测：同一工具 + 同一参数连续调用、读写同一文件无状态变化，都要能检测并打断。
6. 错误回灌：工具报错是抛给用户，还是作为 tool result 回给模型让它自愈？默认后者，但要有重试上限。

**接口/数据形态**

```text
TurnState = idle | streaming | awaiting_tool | awaiting_approval | compacting | cancelling | settled
TurnEvent  = turn_started | assistant_delta | tool_call_requested
           | tool_execution_started | tool_result | approval_requested
           | turn_settled { reason: stop | max_steps | cancelled | error | budget }
```

关键约束：**状态迁移只能由事件驱动**，UI/日志/子 agent 都消费同一事件流。这样"暂停/恢复/重放/观测"自然成立。

**参考实现**

- 【实现】`openclaw/src/agents/pi-embedded-runner/run/attempt.ts`：构建工具、提示、会话后调用 `activeSession.prompt()`，循环本体在 `pi-agent-core`。
- 【实现】omp `compaction.md`：把 mid-turn 检查、overflow 恢复、无进展保护挂在循环的安全点上，说明循环必须暴露"安全边界"概念（不能在工具调用中途压缩）。
- 【课程】CMU A1 要求 `run()` 带 step limit 与 finish 检测、工具调用解析与可恢复错误。

**反模式**

- 用递归实现循环 → 栈深度等于 turn 数，压缩/取消无处插入。
- 取消只设一个 `aborted` 布尔 → 工具仍在跑、写了一半文件、会话里留下悬空 tool call。
- 工具批次不原子 → 压缩切点落在 tool call 与 result 之间，重放时上下文非法。

**验收标准**

- 任意时刻按 Esc，会话可 resume，且不出现悬空工具调用。
- 构造"工具永远返回同样结果"的场景，循环在 N 步内自行停止并报告原因。

---

### 3.2 模型层

**问题**：模型是外部依赖，它会换供应商、换方言、限流、失败、返回不合法工具调用。上层不应该感知这些差异。

**必须决定的**

1. 抽象边界：`chat(messages, tools, stream) → stream<TurnEvent>`。**不要**把 provider 的 SDK 类型泄漏到工具层和会话层。
2. 方言归一：工具调用格式（Anthropic `tool_use` / OpenAI `tool_calls` / XML 风格）、系统提示位置、图片编码、思考块、并行工具调用支持度。
3. 流式：增量文本、增量工具参数（参数可能分片到达）、使用量在流末尾才出现。中断时如何处理半截工具参数（丢弃，不执行）。
4. 缓存：prompt cache 的断点位置（通常是"最后一段静态内容"之后）、缓存键（session/账号级）、命中率指标。
5. 模型角色：主模型、廉价模型（标题、摘要、意图分类）、fallback 链。角色要可配置，不应硬编码模型名。
6. 容灾：错误分类（可重试/限流/上下文溢出/鉴权/内容拒绝），重试与降级顺序，降级后是否回到原模型。
7. 凭据：API key/OAuth 的存储、轮转、按账号隔离缓存。

**接口/数据形态**

```text
ModelRef = { provider, model, api }        // api 是方言，不是厂商
ModelRole = default | tiny | fallback | subagent
Completion = { content: Block[], usage: {in,out,cacheRead,cacheWrite,cost}, stopReason }
```

**参考实现**

- 【实现】omp `toolconv/*.md`：逐家方言（anthropic、gemini、deepseek、qwen3、kimi-k2、glm-4.5、harmony、xml…）单独成文，说明"归一化"必须是显式模块而不是 `if provider ===`。
- 【实现】`openclaw/src/config/types.models.ts` 的 `ModelApi` 联合类型；`src/agents/model-auth.ts`、`auth-profiles/`（轮转 + 冷却）、`model-fallback.ts`、`failover-error.ts`。
- 【实现】omp `provider-streaming-internals.md`、`provider-quirks.md`：quirks 单独维护，说明兼容性知识必须可增量沉淀。

**反模式**

- 在工具实现里 `if (model.startsWith("claude"))` → 兼容性知识散落全仓。
- 只看 HTTP 状态码决定是否重试 → 413（payload 过大）被当成限流无限重试。
- 流式工具参数一到就开始执行 → 半截 JSON 或参数缺失。

**验收标准**

- 新增一家 provider 只改模型层（适配器 + 配置），工具与会话零改动。
- 注入 429 / 500 / 上下文溢出 / 内容拒绝四类错误，各自走到预期分支且不重复计费。

---

### 3.3 工具层

**问题**：工具是 agent 的手脚，也是上下文与安全风险的最大来源。工具层同时承担 schema 契约、执行隔离、结果治理三个职责。

**必须决定的**

1. schema 来源：手写 JSON Schema / 从类型生成（TypeBox、zod）/ 从 OpenAPI 生成。生成后是否要做**降级清洗**（部分模型不接受 `oneOf`、`$ref`、`additionalProperties`）。
2. 参数校验与错误反馈：校验失败应返回结构化错误给模型（含期望形状），而不是抛异常终止。
3. 执行模型：进程内函数 / 子进程 / PTY / 容器 / 远程服务。决定因素是需要交互式终端、需要隔离、还是需要长驻服务。
4. 并行：同一 assistant turn 的多个 tool call 是否并行；有副作用的工具是否要串行化（同文件写、同端口）。
5. 结果治理：截断阈值、截断方向（头/尾/头尾）、落盘与引用（`artifact://`）、结构化结果 vs 文本结果、标记"无用结果"（零命中搜索）。
6. 工具选择：工具数量膨胀后如何分组/按任务注入（coding 工具集 vs 消息工具集 vs 只读子 agent 工具集）。
7. 幂等与超时：每个工具默认超时；可取消；写操作是否需要 pre-image（用于回滚/diff 展示）。
8. 工具名与命名空间：插件/MCP 工具如何在 64 字符限制内稳定去重。

**接口/数据形态**

```text
ToolDefinition = {
  name, description,
  parameters: JSONSchema,
  approval: "read" | "write" | "exec" | (args) => Decision,
  execute(args, ctx): Promise<ToolResult>
}
ToolResult = { content, isError?, details?, useless?, truncatedTo? }
```

**参考实现**

- 【实现】`openclaw/src/agents/pi-tools.schema.ts`：`normalizeToolParameters()`、`cleanToolSchemaForGemini()` 证明 schema 清洗是必需层。
- 【实现】`openclaw/src/agents/tools/common.ts`：`AnyAgentTool`、`ToolInputError`、`jsonResult` 是最小工具契约。
- 【实现】omp `session.md`：`tool_execution_start` 自定义 entry + 参数摘要，用于崩溃后识别悬空调用；`compaction.md` 的 `useless` 标记与 `[Output truncated - N tokens]` 占位符。
- 【实现】omp `bash-tool-runtime.md`、`notebook-tool-runtime.md`：执行层按工具类型分运行时。

**反模式**

- 工具描述写成文档散文 → 模型选错工具；描述应包含"何时用/何时不用/参数示例"。
- 结果全量回灌 → 一次 `grep` 吃掉半个窗口。
- 工具失败返回空字符串 → 模型认为成功，继续在错误状态上推进。

**验收标准**

- 任何工具输出 10MB，上下文只增加固定占位符大小，且模型能通过引用取回内容。
- 随机 20% 工具调用注入校验失败，循环仍能收敛（重试或换工具）。

---

### 3.4 上下文工程

**问题**：模型每一轮只能看到有限 token，而任务可能持续数小时。上下文工程决定"这一轮看到什么"，是 agent 质量差异最大的地方。

**必须决定的**

1. 系统提示分块顺序：静态块（角色、工具策略）在前，cwd/项目相关块在后，保证同 agent 不同目录共享缓存前缀。
2. 项目上下文注入：`AGENTS.md`/`CLAUDE.md` 的发现规则（向上查找、`.agent`/`.agents` 别名）、单文件与总字符上限、子 agent 是否继承。
3. 技能披露：常驻的只有 `name + description`，正文按需读取（progressive disclosure）；技能数量上限与匹配质量。
4. 记忆：会话内（压缩摘要）vs 跨会话（用户偏好、项目知识）；写入时机（显式工具 vs 自动提取）；检索方式（全量注入 vs 按需 recall）。
5. 压缩策略：阈值、保留窗口、压缩方法顺序（本地裁剪 → 摘要 → 原生压缩/特殊编码）、压缩失败的退路。
6. 预算核算：按 provider 实际 usage 计，剔除"计费但不重放"的编排 token；工具 schema 本身也占 token。
7. 悬空内容治理：中断留下的半截 assistant 消息、未完成的 tool call，重建上下文时必须剔除或标记。

**接口/数据形态**

```text
ContextBlock = { kind: static | project | memory | skill-index | append, content, cacheable }
buildContext(sessionSnapshot) → { system: ContextBlock[], messages: Message[] }
```

**参考实现**

- 【实现】omp `system-prompt-customization.md`：块数组 + `<project-context>` footer + Anthropic 缓存断点位置，是"提示分块"最清晰的工程说明。
- 【实现】omp `skills.md`：发现规则、`name/description` 元数据、非递归目录约定、覆盖优先级。
- 【实现】omp `compaction.md`：六种触发（手动/溢出/输出截断/阈值/回合中/空闲）、切点规则（**不得切在 toolResult**）、split-turn 双摘要、无进展保护。
- 【实现】`openclaw/src/agents/bootstrap-files.ts`：`AGENTS.md`、`SOUL.md`、`TOOLS.md` 等注入与字符上限；子 agent 只继承部分文件。

**反模式**

- 系统提示每次拼进当前时间/文件列表 → 缓存全灭。
- 压缩时直接删最老的消息 → 丢失任务目标与约束，模型开始重复劳动。
- 把技能正文全部注入 → 提示词几万 token，模型反而忽略指令。
- 压缩阈值用"窗口百分比"但忽略输出预留 → 请求必然被截断。

**验收标准**

- 同一 agent 在两个不同 cwd 启动，静态前缀的缓存命中可观测。
- 连续 200 轮的工具密集任务，不出现"忘记原始目标"（用固定问题在末尾探测）。
- 压缩后 token 数低于阈值 80%，且文件清单/待办/约束仍在摘要中。

---

### 3.5 会话与状态

**问题**：会话既是给模型的历史，也是给用户的历史，还是崩溃恢复、分支实验、评测回放的依据。用"消息数组"存它，后面每个功能都要打补丁。

**必须决定的**

1. 存储模型：append-only 事件日志（推荐）vs 可变快照。事件日志天然支持分支、重放、增量修复。
2. 树还是线：每条 entry 带 `id/parentId` + 可变叶子指针 → 免费获得 fork/rewind/分支摘要。
3. entry 分类：普通消息、工具执行标记、模型切换、思考等级、压缩记录、分支摘要、模式切换、扩展私有状态、标题变更。**扩展私有状态必须命名空间化**，否则与核心生命周期记录冲突。
4. 重建算法：从叶子沿 `parentId` 回溯 → 求各维度最新状态（模型、模式、权限）→ 选最近的压缩/reset 边界 → 转成模型消息。
5. 持久化保证：何时落盘（每轮结束？流式结束？）、原子写、并发写锁、损坏容忍（跳过坏行 vs 拒绝加载）。
6. 大对象外置：图片、超大工具输出、附件 → 内容寻址 blob，会话里只留引用。
7. 生命周期操作：resume、fork、export、share、rewind、rename、delete；操作之间的一致性。
8. 迁移：格式版本号 + 加载时迁移 + 迁移后整文件重写。

**接口/数据形态**

```text
SessionEntry = { type, id, parentId, timestamp, ... }
type ∈ message | model_change | thinking_level_change | compaction
     | branch_summary | reset_boundary | custom | custom_message | label | ...
SessionHeader = { type:"session", version, id, cwd, title, parentSession? }
```

**参考实现**

- 【实现】omp `session.md`：完整给出 header 字段、entry 联合类型、`buildSessionContext()` 算法、并发写 lease、blob 外置、版本迁移。这是本文档库中最值得逐字阅读的一篇。
- 【实现】`openclaw/src/config/sessions/store.ts`、`src/agents/session-transcript-repair.ts`、`session-write-lock.ts`：网关侧的会话索引 + 转录修复 + 写锁。
- 【课程】CMU 第 15 讲（LangGraph）强调"持久化状态 + 可恢复的中断工作流"，与事件日志同构。

**反模式**

- 会话 = `messages: []`，工具结果和用户消息混在一起 → 无法区分"模型看到的"和"用户看到的"。
- 每次保存整份 JSON 覆盖 → 崩溃丢全量、并发互相覆盖。
- 扩展把状态写进核心 entry 类型 → 升级时解析失败。

**验收标准**

- 进程在工具执行中被 kill -9，重启后能识别悬空调用并给出可继续的状态。
- 从任意历史 entry 分叉出新会话，新会话的模型上下文与原分支在该点一致。
- 两个进程同时打开同一会话，不发生静默覆盖（要么锁，要么明确分叉到兄弟文件）。

---

### 3.6 权限与安全

**问题**：agent 会执行任意命令、读写任意文件、访问网络。权限层要在"不打断正常流程"和"防止灾难"之间取得平衡，并且必须假设模型输出可被注入内容操纵。

**必须决定的**

1. 能力分级：至少 `read / write / exec` 三档；未知工具默认按最高档（fail-closed）。
2. 策略来源与优先级：工具自带策略（含参数相关规则）> 用户按工具策略 > 会话模式默认。deny 永远优先，且不可被"记住批准"覆盖。
3. 审批粒度：一次 / 本工具本会话 / 本文件 / 本目录 / 永久（跨会话）。授予要绑定能力档（写授权包含读，反之不成立）。
4. 审批 UI 与无 UI 环境：交互式对话框、RPC/ACP 的选择式、headless 下"需要 prompt 即失败"。
5. 沙箱：进程级（容器、只读根、网络禁用、capDrop）vs 工作区映射（ro/rw）vs 无隔离。**审批不是沙箱**。
6. 注入防御：工具结果、网页、文件内容一律视为不可信；不可信内容不得提升权限；危险动作要求"在风险点确认具体目标与参数"。
7. 凭据：agent 进程能读到哪些密钥；是否按工具/按会话隔离；日志脱敏。
8. 子 agent 的权限继承：子 agent 无 UI，通常自动批准普通档，父级审批即授权边界；`prompt` 在无头子 agent 中应直接拒绝而非挂起。

**参考实现**

- 【实现】omp `approval-mode.md`：三档能力、`always-ask / always-ask-cached / write / yolo` 四模式、解析顺序（工具 deny → 用户 deny → 模式默认）、critical 命令强制 override、子 agent 的 `yolo` + policy 仍生效。
- 【实现】`openclaw/src/infra/exec-approvals.ts`：`ExecSecurity(deny|allowlist|full)` × `ExecAsk(off|on-miss|always)`，是"安全等级 × 询问时机"二维模型的经典写法。
- 【实现】`openclaw/src/agents/sandbox/*`：容器默认只读根、`network:none`、`capDrop:ALL`、工作区 `none|ro|rw`。

**反模式**

- 只有"允许/拒绝"没有能力档 → 读文件也要弹窗，用户最终全选允许。
- 把"本会话允许 bash"实现为全局标志 → 提权不可撤销。
- 用正则黑名单当沙箱 → 绕过方式无穷。
- 审批弹窗在命令执行后才出现 → 已造成副作用。

**验收标准**

- 在 `always-ask` 模式下，`rm -rf` 类命令即使被"本会话允许 bash"也必须再次确认。
- 无 UI 环境下遇到必须 prompt 的调用，返回明确错误而不是静默允许。
- 沙箱内执行 `curl` 出网失败，且错误对模型可读。

---

### 3.7 子 agent 与并行

**问题**：单 agent 串行执行在"探索/实现/验证"这类可并行任务上太慢；但并行引入结果污染、成本不可归因、审批边界模糊。

**必须决定的**

1. 派生方式：工具调用内同步派生（阻塞父级）vs 后台 detached（父级继续）vs 任务池（DAG 波次）。
2. 隔离级别：共享 cwd / 独立 worktree / 独立容器；子 agent 的会话文件位置。
3. 工具子集：只读 scout、可写 worker、专用 reviewer；模型与思考等级覆盖。
4. 结果回传：最终产物（`agent://id`）、增量进度、消息通道（steering/follow-up）；完成时是否主动通知父级。
5. 生命周期：可暂停/复活/杀死；杀死后转录保留可重建；孤儿回收。
6. 成本归因：每子 agent 的 token/费用单列，父级汇总。
7. 并发上限与队列：超过上限是排队还是拒绝。
8. 冲突：多个子 agent 写同一文件时的协调（分工而非共享写）。

**参考实现**

- 【实现】omp `agent-hub.md`：roster（running/idle/parked/aborted）、inspector（当前工具、上下文占用、血缘）、steer/revive/kill、持久化子 agent 的发现。
- 【实现】`openclaw/src/agents/subagent-registry.ts`、`subagent-spawn.ts`、`subagent-announce.ts`：注册表 + 深度检查 + 完成推送。
- 【课程】CMU 第 5/18 讲：多 agent 协调的收益必须对照推理成本衡量。

**反模式**

- 子 agent 继承全部工具与审批权限 → 一次 prompt injection 提权。
- 父级只等最终文本 → 中途失败后无法定位丢失的工作。
- 无并发上限 → 一次 fan-out 把限流打满。

**验收标准**

- 杀死一个运行中的子 agent，其已产出文件与转录可读，父级收到明确失败。
- N 个并行子 agent 的总成本可逐项列出并求和。

---

### 3.8 扩展点

**问题**：核心不应为每个集成需求改代码。扩展点设计的关键不是"能加东西"，而是"生命周期稳定、失败可隔离"。

**必须决定的**

1. hook 清单：会话开始/结束、每轮开始/结束、工具调用前/后、压缩前/后、审批前、消息发送前。每个 hook 是"可观察"还是"可改写/可否决"。
2. 注册面：工具、provider、命令、UI 面板、通道、后台服务。
3. 隔离与失败策略：扩展抛异常是否中断 turn；超时；能否访问会话写接口。
4. 加载顺序与优先级：同名覆盖规则、启用/禁用、版本兼容。
5. 权限：扩展本身是否需要声明能力（读文件、网络）。
6. 分发：本地目录、包管理器、市场、签名。

**参考实现**

- 【实现】`openclaw/src/plugins/types.ts`：`registerTool / registerChannel / registerProvider / registerHook / registerHttpRoute / registerGatewayMethod / registerCli / registerService` + `PluginHookName` 全表，是"注册面 + 生命周期"的完整示例。
- 【实现】omp `hooks.md`、`extensions.md`、`extension-loading.md`：能力发现（capability providers）与多来源覆盖。
- 【实现】omp `extensions.md` 的 `custom_message` 与 `ttsr_injection`：扩展注入内容必须能进入上下文且可被审计。

**反模式**

- hook 全是"可改写一切" → 扩展之间顺序敏感、无法推理。
- 扩展直接写会话文件 → 绕过锁与不变量。
- 无超时的同步 hook → 一个慢扩展卡死整个 turn。

**验收标准**

- 禁用所有扩展后核心功能完整；单个扩展崩溃不影响 turn 完成。
- 第三方仅通过公开 SDK 就能实现一个新工具 + 一个通道适配器。

---

### 3.9 技能/知识包

**问题**：领域知识（"如何部署本项目""如何用某 API"）不应全部塞进系统提示，也不应每次让模型现场摸索。

**必须决定的**

1. 目录约定与发现范围：项目级 / 用户级 / 插件级；是否递归。
2. 元数据：`name`、`description`（决定匹配质量）、触发条件（globs）、是否常驻、是否允许模型主动调用。
3. 注入方式：索引常驻 + 正文按需读取（推荐）；正文是否可执行脚本。
4. 覆盖与命名空间：同名技能谁赢；被覆盖者是否保留别名。
5. 生命周期：热加载、版本、启用开关。
6. 与工具的区别：技能是"知识/流程"，工具是"能力"；技能内部可以指示模型调用工具，但不应自带隐藏执行逻辑。

**参考实现**

- 【实现】omp `skills.md`：`SKILL.md` 布局、frontmatter 字段、三遍加载（provider → 自定义目录 → 托管）、`skill://` 读取协议。
- 【实现】`openclaw/src/agents/skills/workspace.ts`：`buildWorkspaceSkillsPrompt()`、快照同步。
- 【课程】CMU 第 4 讲：progressive disclosure 与 skill induction。

**反模式**

- 技能正文常驻 → 提示词膨胀。
- `description` 写成一整段介绍 → 检索/匹配失效。
- 技能可静默执行命令 → 审计盲区。

**验收标准**

- 100 个技能时，系统提示只增加可控的索引 token；模型能按描述选中正确技能。

---

### 3.10 交互层

**问题**：同一 agent 内核要服务 TUI、IDE、IM、Web、无头 RPC。交互层不是"画界面"，而是"把事件流翻译成不同协议"。

**必须决定的**

1. 事件协议：统一事件流（turn 开始、增量文本、工具开始/结束、审批请求、压缩进度、错误）；各前端只做渲染。
2. 流式渲染：增量文本、工具参数的实时展示、长输出的折叠/分页。
3. 审批交互：选项集、快捷键、误触保护（弹窗出现后短时间内忽略回车）、"拒绝并说明"（把用户理由作为 steering 回给模型）。
4. 中断：Esc 的层级（清输入 → 中断 turn → 退出），以及中断后的状态呈现。
5. 会话选择：最近列表、按项目分组、标题生成、置顶。
6. 多前端一致性：同一会话被 TUI 与 Web 同时打开时的写冲突与广播。
7. 无头模式：RPC/ACP 的请求-响应语义，审批如何映射为协议消息。

**参考实现**

- 【实现】omp `tui-runtime-internals.md`、`rpc.md`、`session-operations-export-share-fork-resume.md`：事件驱动渲染 + 会话操作面。
- 【实现】`openclaw/src/gateway/server.impl.ts`、`protocol/index.ts`：WS 控制面 + 类型化协议；HTTP 兼容层 `/v1/chat/completions`、`/v1/responses`。
- 【实现】omp `approval-mode.md`：审批弹窗的键位、0.5 秒防误触、"草稿存在时高亮 Deny"。

**反模式**

- 业务逻辑写在 TUI 事件处理里 → 加一个前端就复制一遍。
- 审批只能"同意/拒绝" → 用户想纠正方向时只能拒绝后重新输入。
- 流式直接 append 文本到终端 → 工具输出与模型文本交错，无法回看。

**验收标准**

- 新增一个前端只实现事件渲染与输入，不复制循环/工具/权限逻辑。
- 在 turn 运行中发消息，行为符合既定语义（steer 或 queue），且写入会话历史。

---

### 3.11 可观测与评测

**问题**：agent 的行为是概率性的，没有结构化记录就无法回答"为什么失败""这版是否更好"。

**必须决定的**

1. 事件粒度：每次模型请求/响应、每次工具调用（参数摘要 + 结果摘要 + 耗时）、每次审批、每次压缩（前后 token）、每次重试。
2. 关联 ID：session / turn / tool call / 子 agent，全部可串联。
3. 成本核算：按模型、按 turn、按子 agent；缓存读写分别计价。
4. 异常诊断：崩溃时的 pending 工具、最后的 turn 状态、恢复建议。
5. 回放：从会话日志重建任意一步的模型输入（这是调试 prompt 的唯一可靠方法）。
6. 评测：固定任务集、通过率/成本/步数、上下文策略 A/B、回归门槛。
7. 隐私：日志脱敏、可导出、可删除。

**参考实现**

- 【实现】omp `session.md` 的 `session_exit`（含 pendingToolCalls）与 `model_usage` entry；`exit-diagnostics.md`。
- 【实现】`openclaw/src/agents/pi-embedded-subscribe.ts`：把 `message_* / tool_execution_* / turn_* / auto_compaction_*` 事件转成上层可消费流。
- 【课程】CMU 第 16 讲（observability）与 A1 的 A/B 压缩实验。

**反模式**

- 只有应用日志，没有结构化事件 → 无法聚合统计。
- 记录完整提示词但无版本号 → 无法判断是 prompt 变了还是模型变了。
- 评测只测"最终答案" → 忽略成本与步数，优化方向错误。

**验收标准**

- 任选一个失败会话，10 分钟内能定位到具体 tool call 与当时的模型输入。
- 修改压缩策略后，用同一任务集跑出通过率/成本对比。

---

### 3.12 工程约束（横切）

**问题**：上述设计在 demo 阶段都能跑；决定能否长期维护的是并发、崩溃安全、成本与跨平台细节。

**必须决定的**

1. 写并发：同一会话多进程/多前端写入的策略（文件锁 / lease / 明确分叉）。
2. 原子性：整文件重写用临时文件 + rename；批量 append 要么全成要么回滚。
3. 崩溃语义：写到一半、工具执行中崩溃、压缩中崩溃，各自的恢复动作。
4. 裁剪下限：太小就不裁剪（占位符本身有成本），否则"压缩"会变长。
5. 缓存友好：动态内容不要插在静态内容中间；工具列表变更会使缓存失效，需谨慎。
6. 跨平台：路径编码、符号链接、大小写、PTY、文件锁语义（Linux abstract socket / Windows mutex / macOS flock）。
7. 资源上限：单会话文件大小、blob 清理、日志轮转、后台任务数。
8. 依赖边界：核心不依赖具体 TUI 框架或 provider SDK。

**参考实现**

- 【实现】omp `session.md`：lease 按 session id 而非路径、跨进程冲突时移动到兄弟文件、原子重写 + 大小前置条件。
- 【实现】`openclaw/src/agents/session-write-lock.ts`、`session-transcript-repair.ts`。
- 【实现】omp `compaction.md`：`MIN_PRUNE_TOKENS`、缓存 lookback 约束、无进展保护。

**反模式**

- 用"最后写入者获胜"处理并发 → 静默丢历史。
- 压缩只按比例砍，不检查"砍完是否真的变小"。
- 把工具 schema 放在系统提示中间 → 每次工具增删导致整个前缀缓存失效。

---

## 3A. 六个进阶设计面（源码补充）

以下六面来自对 `agent/sources/{codex,opencode,oh-my-pi}` 源码的第二轮分析：它们不属于"最小可用"，但在长任务、工具规模化、多团队策略下会决定成败。触发条件写在每面开头。

### 3.13 上下文增量与缓存工程

**触发条件**：会话轮次多、工具多、成本敏感；或需要 resume/压缩后仍保持缓存命中。

**问题**：如果每轮都从头拼系统提示与工具列表，prompt cache 永远不命中；如果压缩/裁剪随意改写历史，已缓存的后缀也会失效。成熟实现把"已发送的字节"当成不变量来维护。

**必须决定的**

1. 稳定前缀边界：静态指令 + 工具定义冻结到哪个位置；动态部分只能追加。
2. 变更表达：整段重发、diff 片段、epoch + delta，还是持久化 baseline 快照。
3. 已发送记录：是否保存"上次实际发送的工具定义/指令内容"，用于字节一致地重声明。
4. 裁剪与缓存热区：哪些后缀处于缓存热区，prune/shake 必须避开或接受一次缓存重建。
5. 工具增删：撤回工具后如何保持前缀一致（占位、`inactiveTools`、重新声明）。
6. 压缩后的 baseline：resume 时从哪里恢复"世界状态"，而不是靠模型重新发现。

**接口/数据形态**

```text
WorldStateSection = { placement: prefix | standalone | mergeable, render_diff(prev) }
StablePrefix      = frozen bytes(system + tools)
InstructionState  = { epoch, entries[hash], delta }
```

**参考实现**

- 【实现】Codex `codex-rs/core/src/context/world_state/mod.rs`：`render_diff` + `Placement` + `section_snapshot`；`core/src/session/rollout_reconstruction.rs` 的 `world_state_baseline`。
- 【实现】omp `packages/agent/src/append-only-context.ts`：`StablePrefix` + `AppendOnlyLog`；`SentToolDefinitions` / `inactiveTools`；`packages/agent/src/compaction/pruning.ts` 的 `cacheWarmSuffixTokens`。
- 【实现】opencode `packages/core/src/session/instruction-state.ts`：`InstructionEntryTable`/`InstructionBlobTable` + `InstructionsUpdated` 增量事件。

**反模式**

- 把时间戳、文件列表、随机顺序的 map 放进前缀。
- 压缩时重建一份全新提示，而不是在旧前缀上追加边界记录。
- 工具列表顺序不稳定，导致每次请求都像新对话。

**验收标准**

- 同一 agent 同一目录连续多轮，缓存命中率可观测且稳定。
- resume 后的第一条请求与中断前的前缀字节一致。
- 任意裁剪操作都能说明"是否会影响缓存、影响哪一段"。

---

### 3.14 执行调度与投机

**触发条件**：工具批次多、并行调用常见、执行时间长、需要崩溃后续跑。

**问题**：工具调用不是同质的。读文件可以全并行，写同一文件必须排序；用户中断时，有的工具能立刻停，有的必须等安全点；重启后不能重复执行有副作用的调用。

**必须决定的**

1. 副作用分类：每个工具的 effect（read/write/exec）及参数相关升级（写不同文件可并行）。
2. 并行策略：整批并行、整批串行，还是"全部启动 + 后序等待前序副作用落定"。
3. 可中断性：哪些工具声明 `interruptible`；不可中断的工具收到取消信号后如何转后台。
4. 投机执行：参数流式到达时是否提前启动（工具/子 agent）；最终参数不匹配如何回滚。
5. 执行 claim：执行前写持久化标记，terminal 才释放；崩溃/重启后的续跑与次数上限。
6. 沙箱升级：执行被拒绝后，是否允许换权限重试，以及重试是否重新走审批。

**接口/数据形态**

```text
ToolEffect = read | write | exec           // 可由 (name, args) 决定
ExecutionContext = { earlierSettled, steeringSignal, interruptMode }
ExecutionClaim = { sessionId, turnId, toolCallId, state, attempts }
```

**参考实现**

- 【实现】omp `packages/agent/src/agent-loop.ts` 的 `resolveToolEffect`、`ctx.toolCall.earlierSettled`；`speculative-execution.ts`；`packages/coding-agent/src/task/speculative-launch.ts`。
- 【实现】opencode `packages/core/src/session/execution.ts`（`claimOnCommit`）与 `session/execution/restart.ts`（`resume_attempts`）。
- 【实现】Codex `codex-rs/core/src/tools/orchestrator.rs`：审批 → 选沙箱 → 执行 → denial 识别 → 升级重试。

**反模式**

- 整批并行写同一目录 → 结果不可复现。
- 取消时只置标志位，工具仍在写文件。
- 崩溃后重放整个 turn → 重复执行一次 `git push`。

**验收标准**

- 构造"两个写同一文件"的批次，执行顺序确定且结果可复现。
- 工具执行中 kill -9，重启后不重复已完成的副作用调用。
- 中断延迟有上界（可中断工具立即停，不可中断工具在安全点停）。

---

### 3.15 审批作为复核流水线

**触发条件**：多人/组织使用、需要审计、需要表达"哪些命令永远禁止"、需要自动化审批。

**问题**：单一"允许/拒绝"或"三档 + 模式"只能覆盖个人使用。组织需要策略语言、权威层级、自动复核者，以及"拒绝后如何降级重试"的编排。

**必须决定的**

1. 策略语言：命令前缀规则（Starlark/JSON）、路径规则、参数相关规则；是否支持自测（match/not_match）。
2. 权威层级：内置策略、组织策略、用户策略、插件策略的优先与"只能向更内层降权"的单向规则。
3. 复核者路由：人工、LLM reviewer、自动规则；复核者的输入、预算、超时与证据留存。
4. 缓存键：按工具名、按命令/补丁内容、按文件/目录；哪些批准不可跨会话复用。
5. 升级重试：沙箱拒绝后换权限重试，是否强制重新复核。
6. 无人值守：定时任务/子 agent 中遇到 `prompt` 是拒绝、排队，还是走策略默认。

**接口/数据形态**

```text
Decision = allow | deny | prompt | { review: reviewerId, reason }
Policy   = rules[] ordered by authority tier
ApprovalKey = serialized(command | patch | path)
```

**参考实现**

- 【实现】Codex `codex-rs/execpolicy/`（Starlark `prefix_rule`、`host_executable` 路径约束）、`core/src/guardian/{review_session,request_budget}.rs`、`core/src/tools/sandboxing.rs:56-140`。
- 【实现】opencode `packages/core/src/permission/policy.ts`：`override`/`fallback` 组合、`evaluateAll`（deny>ask>allow）、`reachableEffects`。
- 【契约】Claude Code 官方仓库 `mods/sec-default/hooks/register.ts` 与 `mods/types/claude-code.d.ts:20585-20672`：五层 tier + `next.to` 单向降权 + `origin` 溯源。**注意版本**：该契约对应较新版本；2.1.88 还原源码中不存在 tier/`next.to`，实际是 settings 来源顺序 + hook 事件 + 判定顺序（见 3C 与 `research/claude-code-impl.md`）。
- 【实现】omp `packages/coding-agent/src/tools/approval.ts`、`approval-scope.ts`。

**反模式**

- 组织策略以"额外一条规则"追加在用户规则之后 → 被用户规则覆盖。
- 审批缓存按工具名授予 → 一次 `bash` 批准等于全部命令。
- 沙箱拒绝后自动提权重试且不复核 → 审批形同虚设。

**验收标准**

- 组织 deny 在用户 allow 之后仍然生效。
- 同一命令的批准键与不同命令不可互换；跨会话复用的范围可配置。
- 无 UI 环境下 `prompt` 明确失败，而不是默认允许。

---

### 3.16 工具编排接口

**触发条件**：工具数量超过几十个、单轮需要多次工具调用、schema token 成为显著成本。

**问题**：每个工具一次 JSON call 的模式在工具多、调用链长时轮次成本高，且 schema 常驻会挤占上下文。成熟实现转向"受限程序编排"和"按需披露工具"。

**必须决定的**

1. 编排形态：JSON tool call、代码模式（模型写受限程序）、两者并存与路由策略。
2. 解释器隔离：语言子集白名单、可用宿主能力（无网络/FS/进程）、调用配额、超时、输出截断。
3. 工具披露：常驻 schema 上限；检索入口（tool search）；deferred 工具的加载与命名。
4. 程序内子调用：能否在代码里调用 `agent()`/`llm()`；如何计费与审批。
5. 状态：REPL/cell 是否跨轮保留；快照与恢复。
6. 失败语义：程序异常如何映射回模型可读错误。

**参考实现**

- 【实现】Codex `codex-rs/code-mode-runtime/`（V8 isolate、cell actor）、`codex-rs/code-mode-protocol`、`core/src/tools/code_mode/*`；`core/src/tools/handlers/tool_search_spec.rs`。
- 【实现】opencode `packages/codemode/`（psychoscript 白名单解释器）、`packages/core/src/codemode/*`、`core/src/tool.ts` 的 `codemode` 选项。
- 【实现】omp `packages/coding-agent/src/tools/registry.ts` 的 `loadMode:"discoverable"` 与 bash 子命令降级。

**反模式**

- 工具上百仍全量常驻 schema。
- 代码模式直接暴露 `process`/`fs`，等于把沙箱拆掉。
- 程序内调用工具绕过审批与配额。

**验收标准**

- 200 个工具时，系统提示中的工具 schema token 有上界。
- 代码模式内的每次工具调用都经过审批/策略与配额。
- 解释器无法读取文件、发起网络或启动进程（除非显式注入）。

---

### 3.17 目标与记忆服务

**触发条件**：任务跨越多个 turn/小时/天；需要"继续上次的工作"；需要从历史中提炼可复用知识。

**问题**：主循环只保证"这一轮收敛"，不保证"目标不丢"。长任务需要独立的目标状态、停滞判定与预算；跨会话需要可审计的记忆写入与合并。

**必须决定的**

1. 目标表示：一段文本、结构化 goal、还是任务图；存在会话里还是独立存储。
2. 停滞判定：机械的"连续 N 轮无工具调用"，还是裁判模型判断 done/continue/blocked/wait。
3. 预算与等待：目标级 token/时间预算；等待后台工作时的上限。
4. 记忆写入：显式工具写入 vs 离线从 rollout 抽取；去重与合并策略；谁有权限写。
5. 记忆读取：常驻注入 vs 检索；与压缩摘要的边界。
6. 保留事实：压缩换窗口时，哪些内容必须带外保留（用户原话、授权证据、验证过的结论）。

**参考实现**

- 【实现】Codex `codex-rs/ext/goal`（`GoalService`、`PreviousGoalSnapshot`）、`memories/{read,write}` + `ext/memories`、`history/src/retained_context.rs`。
- 【实现】opencode `packages/core/src/plugin/goal.ts`（`MAX_ROUNDS=50`、`MAX_STALLS=3`、`judge.txt` 四态）。
- 【实现】omp `packages/coding-agent/src/session/unexpected-stop-classifier.ts`、`registry/agent-awaits.ts`。

**反模式**

- 把目标只写在第一条用户消息里，压缩后丢失。
- 记忆自动写入且不可审计 → 错误知识长期污染。
- 停滞判定只数轮次 → 合理的长时间等待被误杀。

**验收标准**

- 跨天 resume 后，目标、进度、阻塞原因可读且一致。
- 每条记忆可追溯到来源会话与写入原因。
- 压缩后用户原始约束仍能在上下文中找到。

---

### 3.18 流内护栏与回放净化

**触发条件**：需要阻止危险命令/敏感输出；需要防止错误回放污染后续轮次。

**问题**：只在工具执行前检查，拦不住模型在生成中途写出的危险命令或敏感内容；而把失败的轮次原样回放进上下文，会让模型自我强化错误（例如反复触发内容拒绝）。

**必须决定的**

1. 拦截点：assistant 文本流、工具参数流、工具执行前、工具结果后。
2. 规则来源：正则、AST、分类器/judge；规则的作用域（agent/项目/组织）。
3. 命中语义：中断生成、注入纠正消息、仅告警；是否计入统计。
4. 回放净化：哪些 assistant 消息/工具结果不得进入后续上下文（拒绝类、未执行占位、错误文本）。
5. 缓存一致性：原地改写历史后，必须让消息缓存失效。

**参考实现**

- 【实现】omp `packages/coding-agent/src/session/ttsr-coordinator.ts` + `packages/coding-agent/src/capability/rule.ts`（流内正则/ast-grep/judge）；`packages/agent/src/replay-policy.ts`；`packages/agent/src/compaction/message-cache.ts`。
- 【契约】Claude Code 的 `$` 动词拦截与 hook 预算（官方仓库 `mods/types/claude-code.d.ts:10240-10700`）；**2.1.88 源码中无 `$` 动词**，该能力属较新版本契约（见 3C）。
- 【实现】Codex `guardian` 的复核证据留存（与 3.15 联动）。

**反模式**

- 只在工具执行前用正则黑名单。
- 把被 provider 拒绝的 assistant 消息原样回放。
- 改写历史后不失效缓存，导致模型看到旧内容。

**验收标准**

- 构造"模型在参数流中逐步输出危险命令"的场景，在执行前被拦截。
- 连续触发内容拒绝的会话，回放后不再重复触发同一拒绝。
- 任何原地改写都伴随缓存失效与可观测事件。

---

## 3C. Claude Code 2.1.88 源码的补充（与版本校正）

材料：`agent/sources/claude-code-leak/restored-src/src`，由 npm `@anthropic-ai/claude-code@2.1.88` 的 `cli.js.map` 还原。详见 `agent/research/claude-code-impl.md`。

**先校正版本**：官方仓库 `mods/types/claude-code.d.ts` 描述的是**更晚的插件契约**。2.1.88 源码中不存在 `$` 动词、五层 hook tier、`door` 分类、`AgentSpec.autoCompactWindow`。因此：
- 引用"已发布实现"时只使用本节与 `claude-code-impl.md`；
- 引用"扩展面演进方向"时才使用 `claude-code-repo.md`。

它对框架各面的强化（按价值排序）：

| 机制 | 强化面 | 实现要点 |
|---|---|---|
| 流式工具执行 | 14 | 模型流未结束即执行 tool_use；按 `isConcurrencySafe` 分区；一个 Bash 失败用 sibling abort 杀同批进程；结果按到达顺序缓冲 |
| 未配对调用的合成结果 | 5 | 中断/异常时给每个 `tool_use` 补 `is_error` 的 `tool_result`，保证记录合法；`strictToolResultPairing` 可改为直接报错 |
| transcript DAG 修复 | 5 | `parentUuid` 回溯 + `logicalParentUuid` + `preservedSegment` 重连 + 剪枝后 relink + 并行 tool_result 孤儿恢复 |
| 结果落盘 + 预览 + 双层预算 | 3 | 全局 50k 字符、单条消息聚合 200k；工具可声明更低上限；超限写文件并返回预览，Read 不落盘以避免循环 |
| 附件式上下文增量 | 13 | 技能列表、deferred tools、agent listing、MCP 指令、被编辑文件均以 attachment 按轮注入，不重写 system prompt |
| 缓存编辑式压缩 | 13、4 | 不删本地消息，改用 API `cache_edits/cache_reference` 请服务端删 KV；仅缓存已冷时退回本地清理 |
| 多级恢复阶梯 | 4 | snip → microcompact → context collapse → session-memory compact → full compact → reactive compact（413） |
| 缓存击穿检测 | 11、13 | 对 system/tool schema/betas/model 做 hash，命中变化时落 diff 文件 |
| 权限规则 DSL + 分类器 | 15 | `Tool`/`Tool(content)`、Bash AST 拆分、复合命令不套前缀、`dontAsk` 把 ask 降为 deny、`auto` 走分类器、拒绝计数 |
| 工具检索 | 16 | `ToolSearch` + `defer_loading`/`alwaysLoad`，工具池按 agent/协调者过滤，名称稳定排序保缓存 |
| token/task budget 续跑 | 17 | 目标 token 下限触发 nudge 自动继续；task_budget 为 API beta，压缩后回填剩余额度 |
| 记忆管线 | 17 | AutoMem/TeamMem、extractMemories、autoDream 夜间蒸馏、secret scanner |
| 技能条件激活 | 9 | `paths:` 命中后才注入；从被读写文件向上发现 `.claude/skills`；列表预算为窗口 1%、单条 250 字符 |
| 插件清单与热重载 | 8 | commands/agents/skills/hooks/outputStyles/mcpServers/lspServers；插件设置作最低基底；`userConfig` 注入环境变量 |
| 编译期 flag + 运行时门控 | 12、11 | `feature()` 内联以配合 DCE；GrowthBook `tengu_*` 运行时开关；env kill switch |
| 远程/桥接安全子集 | 10 | `isBridgeSafeCommand()`：`local-jsx` 一律挡、`prompt` 放行、`local` 白名单；权限请求经 bridge 往返 |
| 模型看门狗与降级 | 2 | 90s 空闲超时、30s stall 记录；流式失败降级为非流式重试（输出上限 64k） |

**对框架的三条修正**

1. "turn 状态机"不是唯一解：Claude Code 用 AsyncGenerator + 终止原因返回值 + `AbortController.reason` 区分"中断本轮"与"取消任务"。状态机是推荐默认，不是必要条件。
2. 压缩不只有"摘要/裁剪"：还有"服务端缓存编辑"与"多级阶梯"，后者把"能否继续"与"是否摘要"解耦。
3. 权限的权威层级可以有两种表达：Codex 的 Guardian/execpolicy、Claude Code 较新契约的 tier 链，或 2.1.88 的"settings 来源顺序 + 判定顺序"。三者都成立，选哪种取决于是否需要"组织策略压过用户插件"。

---

## 4. 演进路线

| 阶段 | 目标 | 必须完成 | 明确不做 |
|---|---|---|---|
| M0 骨架 | 能完成一次真实任务 | provider + 流式；3 个工具；单层循环；会话追加；基础 token 计数 | 压缩、子 agent、插件、TUI |
| M1 可用 | 长任务不崩 | 阈值压缩 + 工具结果外置；会话 resume；exec 审批；错误重试分类；事件日志 | 分支、记忆、技能 |
| M2 可维护 | 可扩展、可评测 | hooks/插件；技能；子 agent；沙箱；评测 harness；成本统计 | 多前端、市场 |
| M3 产品化 | 多入口、可运营 | 网关 + 多前端；权限记忆；可观测面板；跨平台打包 | — |

判断是否该进入下一阶段的信号：
- M0→M1：出现第一次"上下文溢出"或"重启丢进度"。
- M1→M2：出现第二次"同类需求改核心代码"。
- M2→M3：出现第二个前端需求或第二个团队接入。

进阶面不按阶段铺开，按触发条件插入：

| 进阶面 | 最晚引入时机 | 触发信号 |
|---|---|---|
| 13 上下文增量与缓存 | M1 | 缓存命中率不可解释，或每轮成本明显高于 token 数 |
| 14 执行调度与投机 | M1 | 出现"并行写冲突"或重启后重复执行 |
| 15 审批复核流水线 | M2 | 第二个团队接入，或需要表达"永远禁止" |
| 16 工具编排接口 | M2 | 工具数 > 50，或单轮工具调用 > 10 |
| 17 目标与记忆服务 | M2 | 任务跨天，或用户重复交代同一背景 |
| 18 流内护栏与回放净化 | M1 | 出现一次"危险命令只差一步执行"或重复拒绝

---

## 5. 反模式总表

| 反模式 | 本质 | 替代做法 |
|---|---|---|
| 递归实现 agent 循环 | 控制流不可中断 | 显式状态机 + 事件 |
| 会话 = 消息数组 | 丢失事件语义 | append-only entry log + parentId |
| 系统提示字符串拼接 | 缓存失效、注入混乱 | 有序 block + 静态前缀 |
| 工具结果全量入上下文 | 预算被单一工具吃光 | 截断 + 内容寻址外置 |
| 审批代替沙箱 | 安全假象 | 能力分级 + 容器隔离，两者并存 |
| 压缩 = 删最老消息 | 丢目标与约束 | 摘要 + 保留窗口 + 文件清单 |
| 压缩切在 tool result 上 | 重放上下文非法 | 切点只落在 user/assistant 边界 |
| 未知工具默认允许 | 默认不安全 | fail-closed 到最高能力档 |
| 子 agent 继承全部权限 | 提权 | 工具子集 + 父级审批即边界 |
| 扩展可直接写会话 | 破坏不变量 | 只通过 SDK/事件写入 |
| 只测最终答案 | 优化错方向 | 通过率 + 成本 + 步数 + 回放 |
| 无裁剪下限 | 越压越长 | 最小节省阈值 |
| 动态内容插进静态前缀 | 缓存永不命中 | 稳定前缀 + 增量/diff |
| 整批工具盲目并行 | 写冲突、结果不可复现 | effect 分类 + 后序等待副作用 |
| 崩溃后重放整个 turn | 重复副作用 | 执行 claim + 续跑上限 |
| 组织策略追加在用户策略之后 | 被用户规则覆盖 | 权威层级 + 单向降权 |
| 审批缓存按工具名授予 | 一次批准等于全部命令 | 按命令/补丁/路径键授权 |
| 工具全量常驻 schema | 上下文被 schema 挤占 | 工具检索 + 渐进披露 |
| 目标只存在首条消息 | 压缩后丢目标 | 独立 goal 状态 + 保留事实 |
| 把被拒绝的轮次原样回放 | 自我强化错误 | 回放净化策略 |
| 只在工具执行前做黑名单 | 拦不住生成中途 | 流内规则 + 执行前双保险 |
| 把不同版本的契约当同一实现 | 结论不可复现 | 证据标注版本 + 版本对照表 |

---

## 6. 参考索引

| 主题 | 本机材料 |
|---|---|
| 会话格式与重建 | `omp://session.md` |
| 压缩与分支摘要 | `omp://compaction.md` |
| 审批模式与策略解析 | `omp://approval-mode.md` |
| 系统提示分块与缓存 | `omp://system-prompt-customization.md` |
| 技能发现与披露 | `omp://skills.md` |
| 子 agent 观测与控制 | `omp://agent-hub.md` |
| 工具方言归一 | `omp://toolconv/*.md` |
| 网关与协议 | `openclaw/docs/pi.md`、`openclaw/docs/reference/session-management-compaction.md` |
| 运行时源码地图（OpenClaw） | `agent/research/openclaw-architecture.md` |
| 课程维度校验 | `agent/research/cmu-11-768-outline.md` |
| 源码快照清单与提交号 | `agent/sources/README.md` |
| Codex 实现 | `agent/research/codex-impl.md` |
| opencode 实现 | `agent/research/opencode-impl.md` |
| oh-my-pi 实现 | `agent/research/oh-my-pi-impl.md` |
| Claude Code 仓库（无内核源码） | `agent/research/claude-code-repo.md` |
| Claude Code 2.1.88 还原源码勘察 | `agent/research/claude-code-impl.md` |
| 四实现横向对比 | `agent/research/source-comparison.md` |
