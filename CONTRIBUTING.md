# Mochi 贡献指南 (Contributing Guide)

**简体中文** | [English](CONTRIBUTING.en.md)

感谢你关注并愿意为 Mochi 贡献力量！无论是提交 Bug 反馈、完善文档、优化 macOS 刘海交互体验，还是新增或改进 Agent Adapter，我们都非常欢迎。

---

## 🛠 开发环境要求

- **操作系统**：macOS 14.0 (Sonoma) 或更高版本
- **编译工具**：Xcode 15+ 或 Command Line Tools（Swift 5.9+）
- **Node.js**：Node.js 20+（推荐，最低 18+）及 npm
- **CLI Agent**：建议本机安装至少一款受支持的 CLI Agent（如 `claude`、`codex`、`opencode`、`agy`、`cursor-agent` 或 `pi`）以便联调

---

## 📂 代码结构说明

- [`Sources/Mochi/`](Sources/Mochi)：macOS 原生客户端（Swift / AppKit / SwiftUI），包含 `AgentBridge/`、`Config/`、`UI/` 与 `Resources/`。
- [`gateway/src/`](gateway/src)：本地守护网关（TypeScript / Node.js）：
  - `adapters/`：ACP、Claude、Codex、Pi 等协议适配器与输出过滤器
  - `discovery/`：CLI Agent 扫描、账号绑定检测、会话选项与 Slash 命令目录、扩展安装器
  - `multiplexer/`：`node-pty` 与 `streamJson` 输出多路复用
  - `session/`：会话管理、Git Worktree 隔离、Checkpoint 回滚与外部会话采集
  - `telemetry/`：本地活跃度统计
- [`shared/protocol.ts`](shared/protocol.ts)：客户端与 Gateway 共享的数据模型与事件协议定义。
- [`scripts/package-app.sh`](scripts/package-app.sh)：构建并打包独立 `build/Mochi.app` 的脚本。
- [`Tests/MochiTests/`](Tests/MochiTests) 与 [`gateway/tests/`](gateway/tests)：Swift 与 Gateway 的单元测试及 E2E 测试。

---

## 🔄 开发与调试流程

### 1. 分支命名建议

从 `master` 分支创建你的开发分支：

- 新功能：`feat/your-feature-name`
- 问题修复：`fix/issue-description`
- 文档改进：`docs/summary`
- 重构优化：`refactor/scope`

### 2. 本地构建与运行

```bash
# 安装 Gateway 依赖
npm install --prefix gateway

# 一键构建 Gateway 与 Swift 客户端
npm run build:all

# 启动 Swift 原生客户端（开发调试）
swift run Mochi

# 或打包完整 Mochi.app 验证打包链路
npm run package
```

### 3. 提交信息规范 (Conventional Commits)

建议使用清晰的 Conventional Commits 格式：

- `feat:` 新增功能或特性
- `fix:` 缺陷修复
- `docs:` 文档更新
- `refactor:` 代码重构（不改变外部行为）
- `perf:` 性能优化
- `test:` 测试补充或调整
- `chore:` 构建脚本、依赖或工程配置维护

---

## 🧪 提交前验证

提交 Pull Request 前，请在本地运行完整测试与类型检查：

```bash
# 运行 Gateway 测试与 Swift 测试
npm test

# 单独运行 Gateway 类型检查
npm run typecheck --prefix gateway
```

---

## 提交 Issue 与 Pull Request（格式规范）

为保证问题定位与代码审查效率，本仓库对 **Issue** 与 **Pull Request** 均启用了**强制格式规范**：

### 1. 提交 Issue

仓库已禁用空白 Issue（见 [`.github/ISSUE_TEMPLATE/config.yml`](.github/ISSUE_TEMPLATE/config.yml)），提交时请根据场景选择对应表单并完整填写必填项：

- **Bug 反馈**：使用 [`bug_report.yml`](.github/ISSUE_TEMPLATE/bug_report.yml)，提供复现步骤、环境信息与日志。
- **功能建议**：使用 [`feature_request.yml`](.github/ISSUE_TEMPLATE/feature_request.yml)，说明使用场景与期望方案。
- **新增/改进 Agent 适配**：使用 [`agent_adapter.yml`](.github/ISSUE_TEMPLATE/agent_adapter.yml)，提供 CLI 命令与支持协议。

[立即前往提交 Issue](https://github.com/Wholiver/Mochi/issues/new/choose)

### 2. 提交 Pull Request

仓库通过 [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md) 与自动化工作流 [`.github/workflows/pr-lint.yml`](.github/workflows/pr-lint.yml) 强制校验以下内容：

1. **PR 标题**：必须符合 Conventional Commits 格式（`<type>(<scope>): <description>`），例如 `feat(ui): 支持刘海快捷键自定义`。
2. **PR 描述**：必须保留并填写模板中的 `## 改动类型`（至少勾选一项）、`## 改动说明`、`## 测试与验证` 与 `## 提交前自检`（全部勾选）。
3. **修改范围**：保持单个 PR 聚焦，避免混入无关改动；如涉及 UI 交互改动，建议附带截图或录屏；如关联了已有 Issue，请在描述中注明（例如 `Fixes #12`）。

---

## 欢迎加入共建

Mochi 仍在快速演进中，**每一条反馈和每一行代码都非常重要**：

- 遇到任何使用问题、边界 Bug 或 macOS 适配瑕疵？欢迎随时 [提交 Issue](https://github.com/Wholiver/Mochi/issues/new/choose)。
- 哪怕只是修正一处文档错别字、优化一个 SwiftUI 动效、补充一条测试用例，或者为新的 CLI Agent 编写 Adapter，我们都非常期待你的 [Pull Request](https://github.com/Wholiver/Mochi/pulls)。
