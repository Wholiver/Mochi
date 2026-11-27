<!--
感谢你为 Mochi 提交 Pull Request！ / Thank you for contributing to Mochi!
请注意：仓库已启用 PR 格式强制校验 / Note: Strict PR format checks are enforced:
1. PR 标题必须符合 Conventional Commits 规范 / PR title must follow Conventional Commits:
   - feat(ui): support custom notch hotkey / 支持刘海面板快捷键自定义
   - fix(gateway): fix codex stream truncation / 修复 codex adapter 流式输出截断问题
   - docs: update contributing guide / 完善贡献指南与开发说明
2. 请完整填写下方必填章节并勾选自检清单 / Please fill in all required sections and check all checklist items.
-->

## 改动类型 / Type of Change

请至少勾选一项 / Please check at least one:

- [ ] `feat`: 新功能或特性 / New feature
- [ ] `fix`: Bug 修复 / Bug fix
- [ ] `docs`: 文档更新 / Documentation update
- [ ] `refactor`: 代码重构（不改变外部行为） / Code refactoring
- [ ] `perf`: 性能优化 / Performance improvement
- [ ] `test`: 测试补充或修复 / Tests
- [ ] `chore`: 构建脚本、CI、依赖或工程配置维护 / Build, CI, or maintenance

## 改动说明 / Description

<!-- 请简要说明本次 PR 的改动背景、核心方案与影响范围（必填） / Briefly describe the motivation, core changes, and scope (Required) -->

## 关联 Issue / Related Issue

<!-- 如关联了已有 Issue，请使用 Fixes #123 或 Closes #123；若无关联可填写“无”或 "N/A" -->

- 

## 测试与验证 / Testing & Verification

<!-- 请说明你在本地执行的测试与验证命令及结果（必填） / List the local tests & checks you ran and their results (Required) -->

- [ ] `npm run typecheck --prefix gateway`
- [ ] `npm test`
- [ ] 本地启动 `Mochi` 实机验证（如涉及 UI / 交互改动） / Verified locally in `Mochi` app (if UI/UX changed)

## 截图或录屏 / Screenshots or Recordings (Optional)

<!-- 若涉及 Swift UI、刘海交互或样式改动，强烈建议附上前后对比截图或录屏 / Before/after screenshots or recordings are recommended for UI changes -->

## 提交前自检 / Pre-submission Checklist

- [ ] PR 标题符合 Conventional Commits 格式 / PR title follows Conventional Commits (`<type>(<scope>): <subject>`)
- [ ] 改动范围聚焦，未混入无关文件或调试代码 / Changes are focused with no unrelated files or debug code
- [ ] 已在本地通过相关测试与类型检查 / Relevant tests and type checks pass locally
