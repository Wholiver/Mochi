# Mochi 工程、设计与交互规范

本规则定义 Mochi (macOS 刘海 AI 中枢) 架构实现、UI/UX 设计及外部 Agent 集成标准。

## 1. 架构原则：开源调研先行，拒绝臆想

- **调研驱动**：在设计新功能、重构架构或修复复杂交互（如刘海适配、多 Agent 会话管理）前，必须优先检索并参考 GitHub 活跃知名开源项目（如开源刘海工具、多 Agent GUI 壳子），严禁凭空臆造方案。
- **复用优先**：优先采用经过社区验证的原生库、系统 API 或成熟组件模式，严禁无故重复造轮子。

## 2. 界面与交互规范 (macOS Native UI/UX)

- **原生组件第一**：界面控件全面采用 Apple 原生标准组件（SwiftUI / AppKit），统一使用 SF Symbols 图标库。严禁使用不协调的自定义拟物或非标控制条。
- **刘海与多设备形态适配**：
  - 严格适配 MacBook 物理刘海区域与弹丸屏（动态避让与边界贴合）。
  - 必须兼容无刘海 MacBook 及外接显示器（外接屏下优雅降级为紧凑顶部状态栏形态）。
  - 全屏应用检测：当检测到前台应用进入全屏状态时，刘海面板必须自动折叠/收起，并暂时挂起 hover 触发区，避免遮挡用户全屏内容。
- **字体与层级纪律**：
  - 字体大小必须与输入框等主交互字号保持视觉一致，**严禁大面积滥用微小字号**。
  - 仅热力图/系统底层极低频元数据区域允许使用小字号（Caption/Footnote）。
- **过程反馈渲染**：
  - 思考流与工具调用采用极简流光眉（Shimmer Eyebrow）+ 抽屉（Drawer）折叠机制，任务完成后默认自动折叠。
  - 明确区分「中间文输出」与「Thinking/Tools 过程」：中间文需在前后两个折叠过程抽屉之间清晰流式展现。

## 3. 多 Agent 协议与会话对齐

- **真实性原则**：模式切换（Mode）与审查权限（Permission/Bypass Level）必须严格联动目标 Agent 的真实底层能力，严禁前端生造虚假的占位选项。
  - 明确隔离「工作模式」（如 Plan、Act/Edit、Build）与「审查权限」（如 Always Allow、Ask、Bypass）。
- **支持矩阵与路径检索**：
  - 废弃 Gemini CLI 支持，全面升级对接 Google Antigravity (`agy`)。
  - 自动检测并对接本机主流 Agent：Claude Code、Codex、Antigravity (`agy`)、OpenCode、Pi、Cursor。
  - 规范通过标准环境变量与默认安装路径（`/usr/local/bin`, `/opt/homebrew/bin`, `~/.local/bin`, `~/.gemini/antigravity-cli/bin` 等）进行探测。
- **会话收割 (Session Harvester)**：从各 Agent 本地数据源自动解析并导入有效活跃会话与标题，确保接续对话时不报错、不丢失上下文。

## 4. 终端与进程生命周期管理

- **终端快捷键隔离**：当内置终端获取输入焦点时，屏蔽全局快捷键（如 Esc），避免用户在命令行输入时误触发刘海收起。
- **进程联级清理**：
  - 软件退出、重启或标签页关闭时，必须彻底清理并杀死所有派生的后台 Agent 进程与终端 Shell 实例，严禁残留僵尸进程占用 CPU/端口。

## 5. 改动后必重启验证纪律

- **每次改完代码或前端资源必须重启软件**：凡是对 `Sources/`、`gateway/`、`shared/` 等客户端或网关源码/资源做了修改，在通过单元测试后，必须主动执行以下流程重新打包并拉起应用，确保桌面端运行的是最新版本：
  1. 清理旧的 `Mochi` 与遗留 `Mochi.app/Contents/Resources/gateway/dist/index.cjs` 进程；
  2. 执行 `./scripts/package-app.sh` 重新编译网关与 Swift 客户端并生成 `./build/Mochi.app`；
  3. 执行 `open ./build/Mochi.app` 拉起新版应用，并确认进程正常启动（参考技能 `.agents/skills/mochi-workflow/SKILL.md`）。
