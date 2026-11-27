# Mochi Contributing Guide

[简体中文](CONTRIBUTING.md) | **English**

Thank you for your interest in contributing to Mochi! Whether it's reporting a bug, improving documentation, refining macOS notch ergonomics, or adding/improving an Agent Adapter, all contributions are welcome.

---

## Development Requirements

- **OS**: macOS 14.0 (Sonoma) or later
- **Build Tools**: Xcode 15+ or Command Line Tools (Swift 5.9+)
- **Node.js**: Node.js 20+ (recommended; minimum 18+) and npm
- **CLI Agent**: At least one supported CLI Agent installed locally (`claude`, `codex`, `opencode`, `agy`, `cursor-agent`, or `pi`) for end-to-end testing

---

## Repository Structure

- [`Sources/Mochi/`](Sources/Mochi): macOS native client (Swift / AppKit / SwiftUI), including `AgentBridge/`, `Config/`, `UI/`, and `Resources/`.
- [`gateway/src/`](gateway/src): Local daemon gateway (TypeScript / Node.js):
  - `adapters/`: Protocol adapters and output filters for ACP, Claude, Codex, Pi, etc.
  - `discovery/`: CLI Agent discovery, auth checks, session options, slash command catalog, and extension installers.
  - `multiplexer/`: `node-pty` and `streamJson` output multiplexing.
  - `session/`: Session management, Git Worktree isolation, Checkpoint rollbacks, and external session ingestion.
  - `telemetry/`: Local activity metrics.
- [`shared/protocol.ts`](shared/protocol.ts): Shared data models and event protocol definitions.
- [`scripts/package-app.sh`](scripts/package-app.sh): Script to build and package standalone `build/Mochi.app`.
- [`Tests/MochiTests/`](Tests/MochiTests) & [`gateway/tests/`](gateway/tests): Swift and Gateway unit & E2E tests.

---

## Development Workflow

### 1. Branch Naming

Create your development branch from `master`:

- New feature: `feat/your-feature-name`
- Bug fix: `fix/issue-description`
- Documentation: `docs/summary`
- Refactoring: `refactor/scope`

### 2. Local Build & Run

```bash
# Install Gateway dependencies
npm install --prefix gateway

# Build both Gateway and Swift client
npm run build:all

# Launch Swift native client (for development)
swift run Mochi

# Or package standalone Mochi.app
npm run package
```

### 3. Commit Message Convention (Conventional Commits)

Please follow Conventional Commits:

- `feat:` New feature
- `fix:` Bug fix
- `docs:` Documentation update
- `refactor:` Code refactoring (no external behavior change)
- `perf:` Performance improvement
- `test:` Adding or updating tests
- `chore:` Build scripts, dependencies, or tooling maintenance

---

## Pre-Submission Verification

Before opening a Pull Request, run the full test suite and type checks locally:

```bash
# Run Gateway and Swift tests
npm test

# Run Gateway typecheck only
npm run typecheck --prefix gateway
```

---

## Submitting Issues & Pull Requests (Enforced Format)

To keep triage and code review efficient, this repository **enforces** structured formats for both **Issues** and **Pull Requests**:

### 1. Opening an Issue

Blank issues are disabled (see [`.github/ISSUE_TEMPLATE/config.yml`](.github/ISSUE_TEMPLATE/config.yml)). Please pick the appropriate form and fill in all required fields:

- **Bug Report**: [`bug_report.yml`](.github/ISSUE_TEMPLATE/bug_report.yml) — reproduction steps, environment details, and logs.
- **Feature Request**: [`feature_request.yml`](.github/ISSUE_TEMPLATE/feature_request.yml) — use case and proposed solution.
- **Agent Adapter**: [`agent_adapter.yml`](.github/ISSUE_TEMPLATE/agent_adapter.yml) — CLI command, protocols, and expected capabilities.

[Open an Issue](https://github.com/Wholiver/Mochi/issues/new/choose)

### 2. Opening a Pull Request

The repository enforces PR formatting via [`.github/PULL_REQUEST_TEMPLATE.md`](.github/PULL_REQUEST_TEMPLATE.md) and [`.github/workflows/pr-lint.yml`](.github/workflows/pr-lint.yml):

1. **PR Title**: Must follow Conventional Commits (`<type>(<scope>): <description>`), e.g., `feat(ui): support custom notch hotkey`.
2. **PR Description**: Must retain and complete `## 改动类型 / Type of Change` (at least one checked), `## 改动说明 / Description`, `## 测试与验证 / Testing & Verification`, and `## 提交前自检 / Pre-submission Checklist` (all items checked).
3. **Scope**: Keep each PR focused on a single concern. Include before/after screenshots or recordings for UI changes, and link related issues (e.g., `Fixes #12`).

---

## Welcome to Contribute

Mochi is evolving rapidly, and **every piece of feedback and every line of code matters**:

- Encountered a bug, edge case, or macOS compatibility issue? Please [open an Issue](https://github.com/Wholiver/Mochi/issues/new/choose).
- Even a typo fix in docs, a SwiftUI animation tweak, a new test case, or a new CLI Agent adapter is deeply appreciated — we look forward to your [Pull Request](https://github.com/Wholiver/Mochi/pulls)!
