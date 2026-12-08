# CMU 11-768《AI Agents》大纲与作业：作为设计维度校验

采集日期：2026-12-08。来源：`cmu-11-768-ai-agents/`。课程分组见 `lectures/README.md`，日程见 `course/schedule.md`、`course/catalog.json`。第 1–6 讲有讲义 PDF/参考；后续页面含标题、讲者与自学提示。

## 1. 课程结构

### 导论与 Agent 能力
1. *Course Overview: What Is an Agent?* — agent 与单次 LM 调用的区别；ReAct、Toolformer、mini-SWE-agent（`lectures/01-course-overview/README.md`）
2. *Tool Use* — 工具描述、function calling/chat template、JSON Schema、OpenAPI、MCP；CodeAct、XGrammar（`lectures/02-tool-use/README.md`）
3. *Context Management for Long-Context Agents* — attention/KV cache 变体、位置扩展、prompt caching、上下文压缩/ReSum（`lectures/03-context-management/README.md`）
4. *Skills and Memory* — 可复用技能/渐进披露、情节记忆、MemGPT、AWM、ReasoningBank、技能归纳（`lectures/04-skills-and-memory/README.md`）
5. *Planning, Task Decomposition, and Multi-Agent Coordination* — plan mode、least-to-most、Code as Policies、SayCan、Plan-and-Act、RAO、MACU（`lectures/05-planning-and-multi-agent-coordination/README.md`）

### 领域
6. *Coding Agents* — code LM/tokenizer、编辑格式、SWE-agent/Agentless、SWE-bench 系列（`lectures/06-coding-agents/README.md`）
7. *GUI Agents* — 屏幕观察/动作表示、成功检测（`lectures/07-gui-agents/README.md`）
8. *Deep Research Agents* — 来源追踪、冲突主张、多形态答案评估（`lectures/10-deep-research-agents/README.md`）

### 训练方法
9. *Supervised Fine-Tuning* — 什么样的示范有用；数据泄漏（`lectures/08-supervised-fine-tuning/README.md`）
10. *Reinforcement Learning Basics* — 状态/动作/奖励、延迟反馈（`lectures/09-reinforcement-learning-basics/README.md`）
11. *Advanced RL Algorithms* — 算法假设、稳定性 vs 样本效率（`lectures/11-advanced-rl-algorithms/README.md`）
12. *RL Systems* — rollout/training 瓶颈、异步与数据新鲜度（`lectures/12-rl-systems/README.md`）

### 安全 / 框架 / 交互 / 搜索
13. *Sandboxing and Credential Management* — 所需权限、隔离与工具暴露的权衡（`lectures/13-sandboxing-and-credentials/README.md`）
14. *OpenHands* — 状态/工具/环境边界、轨迹复现（`lectures/14-openhands/README.md`）
15. *LangGraph* — 图转移、持久化状态、恢复中断的工作流（`lectures/15-langgraph/README.md`）
16. *Observability and Monitoring* — 可诊断事件、失败到干预的闭环（`lectures/16-observability-and-monitoring/README.md`）
17. *Agents and the Future of Work* — 任务边界、生产力与转移的评审成本（`lectures/17-agents-and-future-of-work/README.md`）
18. *Multi-Agent Interaction* — 协调通信、收益 vs 推理成本（`lectures/18-multi-agent-interaction/README.md`）
19. *Human-Agent Interaction* — 何时问人、协作评估（`lectures/19-human-agent-interaction/README.md`）
20. *Reranking and Critic Models* — 有用的 critic、固定算力下的价值（`lectures/20-reranking-and-critics/README.md`）
21. *Tree Search* — 搜索状态、分支、停止规则（`lectures/21-tree-search/README.md`）
22. Guest: Karthik Narasimhan
23. Guest: Sasha Rush

## 2. A1：Build an Agent Harness

位置：`assignments/01-harness/starter-code/ASSIGNMENT.md`，代码在 `assignments/01-harness/starter-code/src/assignment/agent/{base,code_agent,chess_agent,chess_tools,tools}.py`、`env.py`、`eval/harness.py`。

要求（按框架设计面归类）：

| 要求 | 对应设计面 |
|---|---|
| 实现领域无关的 ReAct `Agent`：`build_prompt`、带 step limit 与 finish 检测的 `run`、工具调用解析与执行、可恢复错误 | 1 控制循环、3 工具层 |
| 终端 `CodeAgent`（`execute`、`send_message`），使用 Modal 沙箱 | 1、6 权限与沙箱 |
| 加载带 YAML frontmatter 的 `SKILL.md`，通过 `invoke_skill` 渐进披露 | 9 技能 |
| 修复 chess 应用并产出 `patch.txt` | 3 工具层（编辑格式） |
| 实现模型生成的 `compact_context`，并与全上下文在 SWE-bench 实例上做 A/B | 4 上下文工程、11 评测 |
| 实现 `ChessAgent` 工具 `play_move`、`simulate_move`、程序化 `run_python` | 2/3 |
| 观察空间 A/B（仅棋盘 vs 棋盘+合法着法，两个模型） | 4、11 |

## 3. 对框架的校验结论

课程大纲与 `DESIGN-FRAMEWORK.md` 的 12 个设计面基本一一对应，并补强了三处：

1. **评测是设计的一部分**：A1 直接把"压缩策略 A/B"作为作业，说明压缩/上下文这类策略不能靠直觉，必须有固定任务集对比。框架第 11 面因此从"日志"升级为"可观测 + 评测"。
2. **人机交互是独立维度**：第 19 讲把"何时问人"当作研究问题。框架将其并入第 10 面，并在第 6 面强调"审批要能拒绝并说明"。
3. **训练视角影响日志格式**：第 8–12 讲表明示范数据、奖励信号、轨迹都来自 agent 运行记录。框架第 5 面因此要求日志能"重放出完整模型输入"，第 11 面要求可导出。

未覆盖但框架保留的：多通道网关（第 10 面）、插件生态（第 8 面）——课程偏研究，产品化维度由 OpenClaw 样本补齐。
