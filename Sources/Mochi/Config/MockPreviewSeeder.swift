import SwiftUI

/// Local zero-token preview helper that seeds realistic multi-agent UI states
/// (Ask, Permission, Plan, Subagent breadcrumbs/tools, Message Queue, Diffs, Tool Icons).
@MainActor
public enum MockPreviewSeeder {

    public static func ensureDemoSession() -> UUID {
        let state = AgentState.shared
        let demoTitle = "演示：多 Agent 协作重构"
        if let existing = state.chatSessions.first(where: { $0.title == demoTitle }) {
            state.activeSessionId = existing.id
            state.chatPane = .thread
            return existing.id
        }
        let sid = UUID()
        let session = ChatSession(
            id: sid,
            title: demoTitle,
            messages: [],
            updatedAt: Date(),
            providerId: "claude-code",
            cwd: state.config.workspacePath
        )
        state.chatSessions.insert(session, at: 0)
        state.activeSessionId = sid
        state.chatPane = .thread
        return sid
    }

    public static func seedFullShowcase() {
        let state = AgentState.shared
        let sid = ensureDemoSession()
        state.selectedSubagentId = nil

        let subExploreId = "call-sub-explore"
        let subReviewId = "call-sub-review"

        let userMsg = ChatMessage(
            role: "user",
            content: "帮我重构登录鉴权模块，先排查现有路由和中间件，再给出计划并修改。",
            checkpointId: "demo-cp-1"
        )

        let assistantMsg = ChatMessage(
            role: "assistant",
            content: "我已经拆分子 Agent 并行排查了鉴权链路与现有测试，并整理出了重构计划和局部代码预览。请先在下方确认子 Agent 提出的问题。",
            thinking: ThinkingProcess(
                content: "用户希望重构登录鉴权模块。需要先并行派发 Explore 子 Agent 搜索 auth 中间件与 session 存储，再派发 Reviewer 检查现有边界条件，最后汇总 Plan 等待确认。",
                duration: 3.4,
                isComplete: true
            ),
            toolCalls: [
                ToolCallItem(id: "t-glob", tool: "Glob", summary: "src/**/auth*.ts", status: "completed", duration: 0.3, output: "src/middleware/auth.ts\nsrc/routes/login.ts\nsrc/utils/jwt.ts"),
                ToolCallItem(id: "t-grep", tool: "Grep", summary: "verifyToken in src/", status: "completed", duration: 0.4, output: "12 matches across 4 files"),
                ToolCallItem(id: "t-read", tool: "Read", summary: "src/middleware/auth.ts", status: "completed", duration: 0.2, output: "export async function requireAuth(req, res, next) { ... }"),
                ToolCallItem(id: "t-bash", tool: "bash", summary: "npm test -- auth.spec.ts", status: "completed", duration: 1.8, output: "PASS tests/auth.spec.ts (8/8 passed)"),
                ToolCallItem(id: "t-web", tool: "WebFetch", summary: "https://oauth.net/2/", status: "completed", duration: 0.9, output: "200 OK · RFC 6749 OAuth 2.0"),
                ToolCallItem(id: "t-git", tool: "git_diff", summary: "git status --short", status: "completed", duration: 0.2, output: "M src/middleware/auth.ts"),
                ToolCallItem(id: "t-mcp", tool: "mcp/github/get_issue", summary: "issue #142 token rotation", status: "completed", duration: 0.6, output: "Refresh token rotation requirement"),
                ToolCallItem(id: "t-todo", tool: "TodoWrite", summary: "5 项实施步骤", status: "completed", duration: 0.1),
                ToolCallItem(id: "t-edit", tool: "Edit", summary: "src/middleware/auth.ts", status: "completed", duration: 0.3),
                ToolCallItem(id: "t-del", tool: "Delete", summary: "src/legacy/old_session.ts", status: "failed", duration: 0.2, output: "Protected file requires confirmation"),
                ToolCallItem(
                    id: subExploreId,
                    tool: "Task",
                    summary: "排查 Token 刷新与多端会话冲突",
                    status: "running",
                    duration: 2.6,
                    subagentName: "Explore"
                ),
                ToolCallItem(
                    id: subReviewId,
                    tool: "Agent",
                    summary: "审计 CSRF 与 Cookie SameSite 配置",
                    status: "completed",
                    duration: 4.1,
                    output: "已输出 2 条安全加固建议",
                    subagentName: "Reviewer"
                ),
            ],
            workDuration: 6.2
        )

        if let idx = state.chatSessions.firstIndex(where: { $0.id == sid }) {
            state.chatSessions[idx].messages = [userMsg, assistantMsg]
        }

        // Seed Subagent 1: Explore (running)
        state.subagentTranscripts[sid] = [
            subExploreId: SubagentTranscript(
                id: subExploreId,
                name: "Explore",
                status: "running",
                messages: [
                    ChatMessage(
                        role: "assistant",
                        content: "正在检查 `refreshToken` 并发刷新逻辑，发现多标签页同时请求时可能触发旧 token 被吊销的问题，已向用户发起确认。",
                        thinking: ThinkingProcess(content: "追踪 refresh_tokens 表与 Redis 锁逻辑…", duration: 1.2, isComplete: true),
                        toolCalls: [
                            ToolCallItem(id: "sub1-grep", tool: "Grep", summary: "refreshToken", status: "completed", duration: 0.4, output: "Found 5 call sites"),
                            ToolCallItem(id: "sub1-read", tool: "Read", summary: "src/services/tokenStore.ts", status: "completed", duration: 0.3, output: "Redis key ttl = 7d"),
                            ToolCallItem(id: "sub1-bash", tool: "bash", summary: "rg -n 'rotateRefresh' src/", status: "running", duration: 0.0),
                        ]
                    )
                ]
            ),
            subReviewId: SubagentTranscript(
                id: subReviewId,
                name: "Reviewer",
                status: "completed",
                messages: [
                    ChatMessage(
                        role: "assistant",
                        content: "已完成安全审计：\n1. 建议将 `SameSite` 从 `Lax` 收紧到生产环境可控配置。\n2. `requireAuth` 缺少时钟偏移容错（建议允许 30s leeway）。",
                        toolCalls: [
                            ToolCallItem(id: "sub2-read", tool: "Read", summary: "src/config/cookie.ts", status: "completed", duration: 0.2),
                            ToolCallItem(id: "sub2-search", tool: "Search", summary: "SameSite", status: "completed", duration: 0.3),
                        ],
                        workDuration: 4.1
                    )
                ]
            ),
        ]

        // Seed Plan / Todo
        state.sessionPlans[sid] = SessionPlanState(
            title: "鉴权模块重构计划",
            explanation: "分 5 步完成无感刷新与并发锁改造，保持现有 API 兼容。",
            content: "1. 抽离 TokenStore 接口\n2. 增加 Redis 刷新并发锁（3s 幂等窗口）\n3. 更新 requireAuth 错误码\n4. 补充并发集成测试",
            steps: [
                PlanStepEntry(id: "p1", content: "梳理现有 auth.ts 与 jwt.ts 调用链", status: "completed"),
                PlanStepEntry(id: "p2", content: "完成 Cookie 与 CSRF 安全审计", status: "completed"),
                PlanStepEntry(id: "p3", content: "确认多端并发刷新策略（等待用户选择）", status: "in_progress"),
                PlanStepEntry(id: "p4", content: "实现 TokenStore 并发幂等锁并更新中间件", status: "pending"),
                PlanStepEntry(id: "p5", content: "运行全量鉴权单测与 E2E 验证", status: "pending"),
            ],
            isComplete: false
        )

        // Seed Diff Hunks
        state.activeDiffs = [
            NativeDiffHunkFile(
                filePath: "src/middleware/auth.ts",
                additions: 4,
                deletions: 2,
                lines: [
                    NativeDiffLine(type: "context", oldLine: 18, newLine: 18, content: "export async function requireAuth(req: Request) {"),
                    NativeDiffLine(type: "del", oldLine: 19, newLine: nil, content: "  const token = req.headers.authorization;"),
                    NativeDiffLine(type: "add", oldLine: nil, newLine: 19, content: "  const token = extractBearerToken(req.headers.authorization);"),
                    NativeDiffLine(type: "add", oldLine: nil, newLine: 20, content: "  if (!token) throw new AuthError('MISSING_TOKEN', 401);"),
                    NativeDiffLine(type: "del", oldLine: 20, newLine: nil, content: "  return verifyJwt(token);"),
                    NativeDiffLine(type: "add", oldLine: nil, newLine: 21, content: "  return verifyJwt(token, { clockToleranceSec: 30 });"),
                    NativeDiffLine(type: "add", oldLine: nil, newLine: 22, content: "}"),
                ],
                patch: ""
            ),
            NativeDiffHunkFile(
                filePath: "src/services/tokenStore.ts",
                additions: 3,
                deletions: 0,
                lines: [
                    NativeDiffLine(type: "add", oldLine: nil, newLine: 42, content: "export async function rotateWithGraceWindow(id: string) {"),
                    NativeDiffLine(type: "add", oldLine: nil, newLine: 43, content: "  return redis.set(`grace:${id}`, '1', 'EX', 5, 'NX');"),
                    NativeDiffLine(type: "add", oldLine: nil, newLine: 44, content: "}"),
                ],
                patch: ""
            ),
        ]

        // Seed Message Queue
        state.queuedPrompts = [
            QueuedPromptItem(sessionId: sid, text: "改完后顺便跑一下 pnpm lint 和 typecheck"),
            QueuedPromptItem(sessionId: sid, text: "最后帮我总结改动文件的回滚方案"),
        ]

        // Seed reversible checkpoint for preview
        state.recordCheckpoint(
            sessionId: sid,
            checkpointId: "demo-cp-1",
            turnIndex: 1,
            canRevertFiles: true,
            providerId: "claude-code"
        )

        // Seed Ask prompt from Subagent
        triggerAskMock(fromSubagent: true)
    }

    public static func triggerAskMock(fromSubagent: Bool = true) {
        let state = AgentState.shared
        _ = ensureDemoSession()
        state.currentSafetyPrompt = SafetyConfirmation(
            kind: "ask",
            tool: "AskUserQuestion",
            command: "多标签页并发刷新 Token 时应采用哪种策略？",
            reason: "需要你确认策略",
            questions: [
                AskQuestionPromptItem(
                    id: "refresh_strategy",
                    header: "并发策略",
                    question: "多标签页同时触发 Refresh Token 时应如何处理？",
                    multiSelect: false,
                    options: [
                        AskQuestionChoiceItem(label: "5 秒宽限窗口（推荐）", description: "旧 Token 在 5 秒内允许重复换取同一组新 Token，避免误踢下线"),
                        AskQuestionChoiceItem(label: "严格单次吊销", description: "检测到并发复用立即吊销整个会话家族，安全性最高"),
                        AskQuestionChoiceItem(label: "仅内存串行化", description: "不改后端协议，仅在前端做单 Flight 去重"),
                    ]
                ),
                AskQuestionPromptItem(
                    id: "extra_checks",
                    header: "附加检查项",
                    question: "本次重构需要同步开启哪些安全校验？（可多选）",
                    multiSelect: true,
                    options: [
                        AskQuestionChoiceItem(label: "校验 Device Fingerprint", description: "绑定 UA 与设备摘要"),
                        AskQuestionChoiceItem(label: "开启 Audit Log", description: "记录每次刷新 IP 与结果"),
                        AskQuestionChoiceItem(label: "强制 HTTPS Cookie", description: "生产环境自动启用 Secure 标志"),
                    ]
                ),
            ],
            subagentId: fromSubagent ? "call-sub-explore" : nil,
            subagentName: fromSubagent ? "Explore" : nil,
            onConfirm: {
                AgentState.shared.currentSafetyPrompt = nil
            },
            onReject: {
                AgentState.shared.currentSafetyPrompt = nil
            },
            onSubmit: { _, _, _, _ in
                AgentState.shared.currentSafetyPrompt = nil
            }
        )
    }

    public static func triggerPermissionMock(fromSubagent: Bool = true) {
        let state = AgentState.shared
        _ = ensureDemoSession()
        state.currentSafetyPrompt = SafetyConfirmation(
            kind: "permission",
            tool: "bash",
            path: "src/middleware/auth.ts",
            diff: "- const ttl = 3600;\n+ const ttl = 900;\n+ await redis.del('legacy_sessions:*');",
            command: "npx prisma migrate deploy --schema=./prisma/auth.prisma",
            reason: "执行数据库迁移脚本涉及生产鉴权表结构变更，需要你的授权",
            options: [
                ConfirmOptionItem(id: "allow_once", label: "仅本次允许", kind: "allow_once"),
                ConfirmOptionItem(id: "allow_session", label: "本会话始终允许", kind: "allow_always"),
                ConfirmOptionItem(id: "reject", label: "拒绝", kind: "reject_once"),
            ],
            subagentId: fromSubagent ? "call-sub-explore" : nil,
            subagentName: fromSubagent ? "Explore" : nil,
            onConfirm: {
                AgentState.shared.currentSafetyPrompt = nil
            },
            onReject: {
                AgentState.shared.currentSafetyPrompt = nil
            },
            onSubmit: { _, _, _, _ in
                AgentState.shared.currentSafetyPrompt = nil
            }
        )
    }

    public static func triggerPlanApprovalMock() {
        let state = AgentState.shared
        let sid = ensureDemoSession()
        let planBodyText = """
        ### 鉴权模块重构计划
        1. 抽离 `TokenStore` 抽象接口，隔离 Redis 与内存测试实现
        2. 在 `rotateWithGraceWindow()` 引入 5s 幂等宽限期，解决多标签页竞态
        3. 更新 `requireAuth` 中间件，统一返回 `AuthError(401)` 并允许 30s 时钟偏移
        4. 删除废弃的 `src/legacy/old_session.ts`，补充并发集成测试
        """
        state.updateSessionPlan(
            sessionId: sid,
            title: "鉴权模块重构计划",
            content: planBodyText,
            isComplete: true
        )
        state.currentSafetyPrompt = SafetyConfirmation(
            kind: "plan",
            tool: "ExitPlanMode",
            command: "批准实施计划",
            reason: "Agent 已完成规划，请审阅后决定是否切换到执行模式",
            planContent: planBodyText,
            onConfirm: {
                AgentState.shared.currentSafetyPrompt = nil
            },
            onReject: {
                AgentState.shared.currentSafetyPrompt = nil
            },
            onSubmit: { _, _, _, _ in
                AgentState.shared.currentSafetyPrompt = nil
            }
        )
    }

    public static func clearDemoState() {
        let state = AgentState.shared
        state.currentSafetyPrompt = nil
        state.queuedPrompts.removeAll()
        state.activeDiffs.removeAll()
        state.selectedSubagentId = nil
    }
}
