# Mochi 贡献指南 (Contributing Guide)

感谢你关注并愿意为 Mochi 贡献力量！无论是提交缺陷报告、改进文档、优化用户体验，还是增加新的 Agent Provider，我们都十分欢迎。

---

## 🛠 本地开发环境准备

开始开发前，请确保你的机器已具备以下环境：

- **操作系统**：macOS 14.0 (Sonoma) 或更高版本（因刘海沉浸交互依赖较新的 AppKit/SwiftUI 特性）
- **开发工具**：Xcode 15+ / Command Line Tools（Swift 5.9+）
- **运行时**：Node.js 18+（推荐 Node.js 20+）及 npm
- **CLI 编码工具**：本机建议安装任一受支持的 CLI Agent（如 `claude`、`codex` 或 `opencode`）用于联调

---

## 📂 核心代码目录结构

- `Sources/Mochi/`：macOS 原生刘海 UI 客户端（Swift / AppKit / SwiftUI），负责悬浮窗口人机交互、热键、动效与流式渲染。
- `gateway/`：本地后台守护网关（TypeScript / Node.js），负责 CLI Agent 进程调度、ACP 协议映射、PTY 会话与 Worktree 隔离。
- `shared/`：前端与网关共享的通讯协议定义与数据模型（`protocol.ts`）。
- `scripts/`：应用打包脚本（`package-app.sh`）与自动化辅助工具。
- `docs/`：架构研究、UX 设计与技术演进报告。

---

## 🔄 开发工作流

### 1. 分支管理

- 从 `master` 或 `main` 分支拉取你的功能分支，命名建议：
  - 新增功能：`feat/your-feature-name`
  - 修复缺陷：`fix/issue-description`
  - 文档改进：`docs/summary`

### 2. 本地调试步骤

```bash
# 构建本地网关
cd gateway
npm install
npm run build
cd ..

# 运行 macOS 客户端
swift run Mochi
```

### 3. 提交信息规范 (Conventional Commits)

提交信息请遵循业界通用的规范格式：

- `feat:` 新增特性或能力
- `fix:` 缺陷修复
- `docs:` 文档增删或修订
- `refactor:` 代码重构（不改变功能逻辑）
- `perf:` 性能调优
- `test:` 新增或调整单元测试

---

## 🧪 验证与测试

在创建 Pull Request 之前，请在本地运行测试套件：

```bash
# 验证 Gateway 单元测试与类型检查
cd gateway && npm run typecheck && npm test

# 验证 Swift 项目编译与单元测试
swift test
```

---

## 📮 提交 Pull Request

1. 保持单个 PR 的变更范围集中且清晰，避免混合无关修改。
2. 详细描述变更的背景、实现方案及本地验证结果。
3. 如果 PR 修复了已有的 Issue，请在正文中引用（如 `Fixes #12`）。
4. 提交后会有项目维护者协助进行代码评审（Code Review）。
