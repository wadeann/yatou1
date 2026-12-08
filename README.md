# AI Agent 设计资料

本目录是对"设计一款 AI Agent 需要设计哪些方面"这一问题的完整资料集：分析过程、结论框架、可执行清单，以及支撑结论的原始调研材料。

## 阅读顺序

| 文件 | 内容 | 适合什么时候读 |
|---|---|---|
| `DESIGN-FRAMEWORK.md` | 主文档：分析方法、结论模型、12 个核心设计面 + 6 个进阶面的详细说明（问题、决策点、接口形态、参考实现、反模式、验收标准） | 第一次通读；做架构评审前 |
| `DESIGN-CHECKLIST.md` | 决策表、MVP 里程碑、评审问题清单、风险登记 | 开工前对齐；每次设计评审 |
| `research/omp-agent-architecture.md` | omp 设计文档 → 设计面的映射与机制摘录 | 查"某个机制成熟实现长什么样" |
| `research/openclaw-architecture.md` | OpenClaw 源码地图（路径已核验） | 查"代码里到底落在哪个模块" |
| `research/cmu-11-768-outline.md` | CMU 11-768 课程大纲与 A1 作业要求 | 校验维度完整性；找评测/训练视角 |
| `research/codex-impl.md` | Codex 源码勘察（循环/沙箱/Guardian/World State/Code Mode） | 查独立实现证据 |
| `research/opencode-impl.md` | opencode 源码勘察（权限格/事件溯源/执行 claim） | 查独立实现证据 |
| `research/oh-my-pi-impl.md` | omp 源码勘察（调度/压缩链/缓存工程） | 文档与代码对照 |
| `research/claude-code-repo.md` | Claude Code 官方仓库勘察（**无内核源码**；契约属较新版本） | 查扩展面/权限链契约 |
| `research/claude-code-impl.md` | Claude Code 2.1.88 还原源码勘察（循环/工具/权限/会话/压缩） | 查已发布版本的真实实现 |
| `research/source-comparison.md` | 四实现横向对比：共识、分歧、未覆盖机制 | 写第 13–18 面前 |
| `sources/` | 源码快照、提交号、拉取脚本（**不纳入 git**） | 需要读实现细节时 |

## 证据等级约定

文中所有断言分三级，引用时保留标记：

- **【实现】**：直接读到的源码或随代码维护的设计文档（`omp://*.md`、`openclaw/src/**`、`agent/sources/{codex,opencode,oh-my-pi}/**`）。Claude Code 的 `mods/` 只算契约级证据，内核实现缺失。
- **【课程】**：课程材料中的明确表述（`cmu-11-768-ai-agents/**`）。
- **【推断】**：基于上述实现与公开行为的归纳，未在源码中直接验证。

## 目录约定

- 主文档中的文件引用一律用相对仓库根路径，便于直接跳转。
- 新增调研材料放 `research/`，一篇材料一个文件，文首注明来源与采集日期。
- 结论变更时同步修改 `DESIGN-FRAMEWORK.md` 与 `DESIGN-CHECKLIST.md`，两份文件不允许互相矛盾。
