<!--
感谢你为 Mochi 提交 Pull Request！
请注意：仓库已启用 PR 格式强制校验：
1. PR 标题必须符合 Conventional Commits 规范，例如：
   - feat(ui): 支持刘海面板快捷键自定义
   - fix(gateway): 修复 codex adapter 流式输出截断问题
   - docs: 完善贡献指南与开发说明
2. 请完整填写下方必填章节并勾选自检清单，否则 CI 校验将无法通过。
-->

## 改动类型

请至少勾选一项：

- [ ] `feat`: 新功能或特性
- [ ] `fix`: Bug 修复
- [ ] `docs`: 文档更新
- [ ] `refactor`: 代码重构（不改变外部行为）
- [ ] `perf`: 性能优化
- [ ] `test`: 测试补充或修复
- [ ] `chore`: 构建脚本、CI、依赖或工程配置维护

## 改动说明

<!-- 请简要说明本次 PR 的改动背景、核心方案与影响范围（必填） -->

## 关联 Issue

<!-- 如关联了已有 Issue，请使用 Fixes #123 或 Closes #123；若无关联可填写“无” -->

- 

## 测试与验证

<!-- 请说明你在本地执行的测试与验证命令及结果（必填） -->

- [ ] `npm run typecheck --prefix gateway`
- [ ] `npm test`
- [ ] 本地启动 `Mochi` 实机验证（如涉及 UI / 交互改动）

## 截图或录屏（可选）

<!-- 若涉及 Swift UI、刘海交互或样式改动，强烈建议附上前后对比截图或录屏 -->

## 提交前自检

- [ ] PR 标题符合 Conventional Commits 格式（`<type>(<scope>): <subject>`）
- [ ] 改动范围聚焦，未混入无关文件或调试代码
- [ ] 已在本地通过相关测试与类型检查
