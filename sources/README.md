# 源码快照

本目录保存用于设计分析的 agent 实现快照。**只读参考，不参与构建**；不要在这里改代码。
本目录**不纳入 git**（见 `agent/.gitignore`）；仓库只提交清单、拉取脚本与分析文档。

## 快照清单

| 目录 | 上游 | 分支/提交 | 快照日期 | 许可证 | 大小 |
|---|---|---|---|---|---|
| `codex/` | https://github.com/openai/codex | `main` @ `04710249572b1a54fd7a1cf568d53cc34e9c13a3` | 2026-12-08 | Apache-2.0 | 139 MB |
| `opencode/` | https://github.com/anomalyco/opencode（原 `sst/opencode` 301 重定向） | `dev` @ `23ec23f87704439171b7532f7d783fca85ab9861` | 2026-12-08 | MIT | 256 MB |
| `oh-my-pi/` | https://github.com/can1357/oh-my-pi | `main` @ `e87e15b314d0af2f3fe3cb014e8afbfbc1b5e1b6` | 2026-12-08 | MIT | 256 MB |
| `claude-code/` | https://github.com/anthropics/claude-code | `main` @ `b4b6968d147621ec414aabd73675d910913dd1ae` | 2026-12-08 | Anthropic 商业条款（非开源） | 34 MB |
| `claude-code-leak/` | https://github.com/Hyper66666/claude-code-sourcemap（镜像，原整理者 ChinaSiro） | `main`（无提交号记录；包版本 2.1.88） | 2026-12-08 | **无许可证，未公开源码** | 188 MB |

采集方式：`codeload.github.com` 分支 tarball（`git clone` 在本机网络上 TLS 不稳定）。tarball 不含 git 历史，提交号来自 GitHub API 的 `commits/<branch>`。

## 快照内容说明

### codex（OpenAI Codex CLI）

Rust workspace `codex-rs/` + TypeScript CLI 包装 `codex-cli/` + `sdk/`。可直接分析：主循环、工具、沙箱（seatbelt/landlock/bwrap）、审批、app-server 协议、MCP、多 agent 相关 crate（`agent-graph-store`、`agent-message-board-*`、`agent-roles`、`collaboration-mode-templates`）。

### opencode

TypeScript/Bun monorepo，根 `package.json` 版本 `2.4.6`。分析入口：`packages/` 下的 core/server/tui/sdk 等。

### oh-my-pi（omp）

omp 的实际实现仓库，根 `package.json` 名 `omp`，`Cargo.toml` 版本 `19.4.9`。同时包含 `packages/`（TypeScript/Bun）与 `crates/`（原生 Rust core）。这是对 `omp://` 文档的源码级补充：文档描述的机制应能在这里找到对应实现，反之代码中可能存在文档未写的机制。

### claude-code（官方仓库，无内核源码）

**该仓库不包含 Claude Code CLI 源码。** 只含：`README`、`CHANGELOG`、`examples/`（hooks、gateway、settings、mdm）、`plugins/`（插件示例说明）、`Script/`、`mods/`（内建插件与生成式 API 声明）、`.claude/`、GitHub 模板。CLI 本体以闭源二进制分发。

官方仓库的 `mods/types/claude-code.d.ts` 描述的是**较新版本**的插件契约；与 2.1.88 还原源码存在差异，引用时必须区分（见 `agent/research/claude-code-repo.md` 的版本警告）。

### claude-code-leak（2.1.88 还原源码）

- 来源：npm 包 `@anthropic-ai/claude-code@2.1.88` 的 `cli.js.map` → `sourcesContent` 还原；仓库内附 `claude-code-2.1.88.tgz`（30 MB，sha256 前缀 `d836a86d9150ecc594a7025524c50e24`）、`extract-sources.js`、`package/`、`restored-src/`。
- 内容：1906 个 ts/tsx，覆盖率较高但**不完整**：`query/transitions.ts`、snip/reactive/cachedMicrocompact、contextCollapse 等缺失，仅有调用点。
- 性质与限制：**未公开源码、无许可证、非官方仓库**。仅用于本机设计研究；不得转载、再分发或用于产品。分析结论见 `agent/research/claude-code-impl.md`。
- 版本关系：与官方仓库（2026-12）不是同一版本；`$` 动词、五层 hook tier、`door` 分类等在新契约中存在、在 2.1.88 中不存在。

## 使用约定

- 引用格式：`agent/sources/<repo>/<相对路径>:<行号>`，并注明快照提交号（升级快照后行号会漂移）。
- 快照升级流程：重新下载 → 更新上表提交号与日期 → 重跑 `agent/research/*` 中引用的核验 → 修正行号类引用。
- 大文件（字体、测试夹具、二进制）不要复制进文档，只引用路径。
- 重新获取：运行 `bash sources/fetch-sources.sh`（默认只拉三个开源仓库；泄漏快照需显式加 `--with-leak`，并自行承担合规责任）。
