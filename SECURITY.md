# Mochi 安全策略 (Security Policy)

[简体中文](#支持的版本) | [English](#supported-versions)

Mochi 重视开发者的本地代码仓库、凭证与系统安全。本文档说明当前版本的维护范围、安全边界以及漏洞报告方式。

---

## 支持的版本

| 版本 | 支持状态 | 说明 |
| :--- | :--- | :--- |
| `0.0.x` | 积极维护中 | 当前首个公开发布版本分支，接收功能更新与安全修复 |

## 本地安全边界设计

1. **本地回环绑定**：本地 Gateway 服务默认仅监听 `127.0.0.1:4096`（可通过 `PORT` 环境变量调整端口），不对外网开放。
2. **复用本机 CLI 认证**：Mochi 不在云端中转或代管你的 API Key 与账号凭证，所有模型调用均通过本机已授权的 CLI Agent 进程执行。
3. **Git Worktree 隔离与 Checkpoint 回滚**：支持在独立 Worktree 分支中执行 Agent 任务，并通过检查点机制回滚非预期修改。
4. **高危操作交互确认**：涉及文件写入、命令执行等高危工具调用时，通过交互式确认界面（`/api/confirm`）由用户明确授权后执行。

## 报告安全漏洞

如果你在 Mochi 中发现了安全漏洞、命令注入风险、路径遍历或本地提权隐患，请**不要**在公开的 GitHub/Gitee Issue 中直接披露细节。

请通过邮件联系维护者：

- **联系邮箱**：`oliverhuchnerui@gmail.com`
- **邮件主题**：`[Security] Mochi Vulnerability Report`

请在邮件中尽量包含：

- 漏洞描述与潜在影响范围
- 复现步骤或最小 PoC
- 受影响的 Mochi 版本与 macOS 系统版本
- 建议的修复方案或缓解措施（如有）

维护者会在收到报告后的 **48 小时** 内予以回复，并在确认和修复问题后协调披露节奏。

---

## Security Policy (English)

Mochi takes the security of your local repositories, credentials, and system seriously. This document outlines supported versions, local security boundaries, and how to report vulnerabilities.

### Supported Versions

| Version | Status | Notes |
| :--- | :--- | :--- |
| `0.0.x` | Actively Maintained | Current initial release branch receiving feature updates and security fixes |

### Local Security Boundaries

1. **Loopback-Only Binding**: The local Gateway listens only on `127.0.0.1:4096` by default (configurable via `PORT`) and is not exposed to external networks.
2. **Local CLI Auth Reuse**: Mochi never proxies or stores your API keys or account credentials in the cloud; all model calls run through locally authenticated CLI Agent processes.
3. **Git Worktree Isolation & Checkpoints**: Supports running Agent tasks in isolated Git Worktree branches with checkpoint rollbacks for unintended changes.
4. **Interactive Approval for Risky Operations**: File writes and shell commands require explicit user confirmation via the interactive prompt (`/api/confirm`).

### Reporting a Vulnerability

If you discover a security vulnerability, command injection risk, path traversal, or local privilege escalation issue in Mochi, please **do not** disclose details in a public GitHub/Gitee Issue.

Please contact the maintainer via email:

- **Email**: `oliverhuchnerui@gmail.com`
- **Subject**: `[Security] Mochi Vulnerability Report`

Please include:

- Description of the vulnerability and potential impact
- Reproduction steps or minimal PoC
- Affected Mochi version and macOS version
- Suggested fix or mitigation (if any)

The maintainer will respond within **48 hours** and coordinate responsible disclosure once confirmed and patched.
