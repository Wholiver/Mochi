import XCTest
@testable import NotchAgent

final class NotchAgentTests: XCTestCase {

    @MainActor
    func testAgentStateSessionAndStreaming() {
        let state = AgentState.shared
        state.clearChat()

        state.addMessage(role: "user", content: "Hello NotchAgent")
        XCTAssertEqual(state.chatMessages.count, 1)
        XCTAssertEqual(state.chatMessages.first?.role, "user")
        XCTAssertEqual(state.chatMessages.first?.content, "Hello NotchAgent")

        // Test streaming assistant message
        let currentId = state.activeSessionId ?? UUID()
        state.startThinking(sessionId: currentId)
        XCTAssertTrue(state.isThinking)
        XCTAssertEqual(state.bloubState, "thinking")

        state.appendStreamingAssistantMessage(sessionId: currentId, delta: "First token ")
        XCTAssertEqual(state.chatMessages.count, 2)
        XCTAssertEqual(state.chatMessages.last?.content, "First token ")

        state.appendStreamingAssistantMessage(sessionId: currentId, delta: "second token")
        XCTAssertEqual(state.chatMessages.count, 2)
        XCTAssertEqual(state.chatMessages.last?.content, "First token second token")

        state.finishThinking(sessionId: currentId)
        XCTAssertFalse(state.isThinking)
        XCTAssertEqual(state.bloubState, "idle")
    }

    @MainActor
    func testStreamingNarrateSegmentsDoNotGlueAcrossActing() {
        let state = AgentState.shared
        state.clearChat()

        state.addMessage(role: "user", content: "打开 Safari 浏览 chrome")
        let sessionId = state.activeSessionId ?? UUID()
        state.startThinking(sessionId: sessionId)

        state.appendStreamingAssistantMessage(
            sessionId: sessionId,
            delta: "行，我帮你用 Safari 打开。",
            isNarration: true
        )
        state.sealStreamingAssistantSegment()
        state.appendStreamingAssistantMessage(
            sessionId: sessionId,
            delta: "开好了。",
            isNarration: true
        )
        state.appendStreamingAssistantMessage(
            sessionId: sessionId,
            delta: "已经帮你打开 Chrome 官网。",
            isNarration: false
        )

        let assistant = state.chatMessages.filter { $0.role == "assistant" }
        XCTAssertEqual(assistant.count, 3)
        XCTAssertEqual(assistant[0].content, "行，我帮你用 Safari 打开。")
        XCTAssertTrue(assistant[0].isNarration)
        XCTAssertEqual(assistant[1].content, "开好了。")
        XCTAssertTrue(assistant[1].isNarration)
        XCTAssertEqual(assistant[2].content, "已经帮你打开 Chrome 官网。")
        XCTAssertFalse(assistant[2].isNarration)

        state.finishThinking(sessionId: sessionId)
    }

    @MainActor
    func testBackgroundExecutionWhenLeavingConversation() {
        let state = AgentState.shared
        state.clearChat()

        // 1. 发起会话 A 并开始在后台生成
        state.addMessage(role: "user", content: "Task in session A")
        guard let sessionAId = state.activeSessionId else {
            XCTFail("activeSessionId should not be nil")
            return
        }

        state.startThinking(sessionId: sessionAId)
        state.appendStreamingAssistantMessage(sessionId: sessionAId, delta: "A: chunk 1")

        // 2. 用户离开对话界面（返回会话列表）
        state.showSessionList()
        XCTAssertEqual(state.chatPane, .list)
        // 验证后台任务状态依然保持在 runningSessionIds，没有被意外中断
        XCTAssertTrue(state.runningSessionIds.contains(sessionAId))
        XCTAssertTrue(state.isThinking)

        // 3. 此时后端继续推送数据，即使当前视图不在该会话中，数据依然精准写入 session A
        state.appendStreamingAssistantMessage(sessionId: sessionAId, delta: ", chunk 2")

        // 4. 用户重新点击进入 session A
        state.openSession(sessionAId)
        XCTAssertEqual(state.chatPane, .thread)
        let messages = state.chatMessages
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages.last?.content, "A: chunk 1, chunk 2")

        // 5. 完成后台任务
        state.finishThinking(sessionId: sessionAId)
        XCTAssertFalse(state.runningSessionIds.contains(sessionAId))
    }

    @MainActor
    func testChatMessageAttachmentsAndRoundtrip() throws {
        let msg = ChatMessage(
            role: "user",
            content: "这是什么",
            attachments: ["/tmp/screenshot.png", "/tmp/code.swift"]
        )
        XCTAssertEqual(msg.attachments.count, 2)
        XCTAssertEqual(msg.attachments[0], "/tmp/screenshot.png")
        XCTAssertEqual(msg.attachments[1], "/tmp/code.swift")

        let encoder = JSONEncoder()
        let data = try encoder.encode(msg)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(ChatMessage.self, from: data)
        XCTAssertEqual(decoded.role, "user")
        XCTAssertEqual(decoded.content, "这是什么")
        XCTAssertEqual(decoded.attachments, ["/tmp/screenshot.png", "/tmp/code.swift"])

        // Backward compatibility: JSON without attachments field
        let legacyJson = """
        {
            "id": "\(UUID().uuidString)",
            "role": "user",
            "content": "legacy message",
            "timestamp": 0,
            "isError": false,
            "isNarration": false
        }
        """.data(using: .utf8)!
        let legacyDecoded = try decoder.decode(ChatMessage.self, from: legacyJson)
        XCTAssertEqual(legacyDecoded.content, "legacy message")
        XCTAssertEqual(legacyDecoded.attachments, [])
    }

    @MainActor
    func testAddMessageWithAttachmentsSeedsTitleAndPreview() {
        let state = AgentState.shared
        state.clearChat()

        // When sending only attachment with empty content
        state.addMessage(
            role: "user",
            content: "",
            attachments: ["/Users/test/Documents/diagram.png"]
        )

        let lastSession = state.chatSessions.first
        XCTAssertNotNil(lastSession)
        XCTAssertEqual(lastSession?.title, "diagram.png")
        XCTAssertEqual(lastSession?.preview, "[附件] diagram.png")

        let lastMsg = state.chatMessages.last
        XCTAssertEqual(lastMsg?.content, "")
        XCTAssertEqual(lastMsg?.attachments, ["/Users/test/Documents/diagram.png"])
    }

    @MainActor
    func testDataPersistenceAcrossRestarts() {
        let state = AgentState.shared
        state.clearChat()
        state.clearTaskHistory()

        // 添加会话数据
        state.addMessage(role: "user", content: "Persist me!")
        state.addMessage(role: "assistant", content: "I am safely persisted.")

        // 添加任务数据
        state.upsertToolTask(callId: "persist_task_1", tool: "bash", command: "ls -la")
        state.finishToolTask(callId: "persist_task_1", result: "file1\nfile2", isError: false)

        // 显式持久化保存
        state.saveAll()

        // 模拟重启：直接从磁盘载入
        let loadedSessions = AgentState.loadSessionsFromDisk()
        let loadedTasks = AgentState.loadTasksFromDisk()

        XCTAssertFalse(loadedSessions.isEmpty)
        let session = loadedSessions.first(where: { $0.id == state.activeSessionId })
        XCTAssertNotNil(session)
        XCTAssertEqual(session?.messages.count, 2)
        XCTAssertEqual(session?.messages[0].content, "Persist me!")
        XCTAssertEqual(session?.messages[1].content, "I am safely persisted.")

        XCTAssertFalse(loadedTasks.isEmpty)
        let task = loadedTasks.first(where: { $0.id == "persist_task_1" })
        XCTAssertNotNil(task)
        XCTAssertEqual(task?.name, "bash")
        XCTAssertEqual(task?.status, "Completed")
    }

    @MainActor
    func testDynamicConversationHeightAndAutoReset() {
        let state = AgentState.shared
        state.beginOrContinueThread()
        XCTAssertEqual(state.chatPane, .thread)

        // 初始自定义高度为 nil (使用默认高度)
        XCTAssertNil(state.conversationCustomHeight)

        // 用户在对话界面调整拉伸高度
        state.conversationCustomHeight = 520
        XCTAssertEqual(state.conversationCustomHeight, 520)

        // 用户离开对话界面（返回会话列表）
        state.showSessionList()
        XCTAssertEqual(state.chatPane, .list)
        // 验证高度自动恢复到默认 (nil)
        XCTAssertNil(state.conversationCustomHeight)

        // 用户再次进入对话界面并调整
        state.beginOrContinueThread()
        state.conversationCustomHeight = 480
        XCTAssertEqual(state.conversationCustomHeight, 480)

        // 用户返回主页 (hub)
        state.showHub()
        XCTAssertEqual(state.chatPane, .hub)
        XCTAssertNil(state.conversationCustomHeight)
    }

    @MainActor
    func testToolTaskAndTodoSync() {
        let state = AgentState.shared
        state.activeTasks.removeAll()
        state.clearTaskHistory()

        // Upsert tool task
        state.upsertToolTask(callId: "call_123", tool: "bash", command: "echo test")
        XCTAssertEqual(state.activeTasks.count, 1)
        XCTAssertEqual(state.activeTasks.first?.name, "bash")
        XCTAssertEqual(state.activeTasks.first?.status, "Running")

        // Finish tool task
        state.finishToolTask(callId: "call_123", result: "test\nsuccess", isError: false)
        XCTAssertEqual(state.activeTasks.first?.status, "Completed")

        // Sync todos
        let todos: [[String: Any]] = [
            ["id": "step-1", "text": "Analyze requirements", "status": "completed"],
            ["id": "step-2", "text": "Write code", "status": "in_progress"],
            ["id": "step-3", "text": "Verify tests", "status": "pending"]
        ]
        state.syncTodos(todos: todos)

        let step1 = state.activeTasks.first(where: { $0.id == "step-1" })
        let step2 = state.activeTasks.first(where: { $0.id == "step-2" })
        let step3 = state.activeTasks.first(where: { $0.id == "step-3" })

        XCTAssertNotNil(step1)
        XCTAssertEqual(step1?.status, "Completed")
        XCTAssertNotNil(step2)
        XCTAssertEqual(step2?.status, "Running")
        XCTAssertNotNil(step3)
        XCTAssertEqual(step3?.status, "Pending")
    }

    func testSafetyConfirmationModel() {
        var confirmed = false
        var rejected = false

        let confirmation = SafetyConfirmation(
            command: "rm -rf /tmp/test",
            reason: "High-risk command detected",
            onConfirm: { confirmed = true },
            onReject: { rejected = true }
        )

        XCTAssertEqual(confirmation.command, "rm -rf /tmp/test")
        XCTAssertEqual(confirmation.reason, "High-risk command detected")

        confirmation.onConfirm()
        XCTAssertTrue(confirmed)
        XCTAssertFalse(rejected)

        confirmation.onReject()
        XCTAssertTrue(rejected)
    }

    @MainActor
    func testDynamicModelOptionsAndCustomModels() {
        let state = AgentState.shared

        // 1. Set a custom model like gemini-3.8-flash-low
        state.config.llmModel = "gemini-3.8-flash-low"
        state.addCustomModel("claude-3-5-sonnet")

        let options = state.availableModelOptions
        XCTAssertFalse(options.isEmpty)

        // First option should be the active model
        XCTAssertEqual(options.first?.id, "gemini-3.8-flash-low")
        XCTAssertEqual(options.first?.tag, "当前")

        // Custom model claude-3-5-sonnet should be included
        let claudeOption = options.first(where: { $0.id == "claude-3-5-sonnet" })
        XCTAssertNotNil(claudeOption)
        XCTAssertEqual(claudeOption?.tag, "Anthropic")

        // Built-in presets should still be available without duplicate
        XCTAssertNotNil(options.first(where: { $0.id == "gpt-4o" }))
        XCTAssertNotNil(options.first(where: { $0.id == "deepseek-chat" }))

        // Test removing custom model
        state.removeCustomModel("claude-3-5-sonnet")
        XCTAssertNil(state.availableModelOptions.first(where: { $0.id == "claude-3-5-sonnet" }))
    }

    func testAppConfigCodableBackwardCompatibility() throws {
        // Old JSON without customModels
        let oldJson = """
        {
            "llmBaseURL": "http://127.0.0.1:1145/v1",
            "llmApiKey": "sk-123456",
            "llmModel": "gemini-3.8-flash-low",
            "characterShape": "hexagon",
            "characterColor": "#0f172a",
            "globalHotkey": "⌥Space",
            "autoExpandOnHover": true
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(AppConfig.self, from: oldJson)
        XCTAssertEqual(decoded.llmModel, "gemini-3.8-flash-low")
        XCTAssertEqual(decoded.characterShape, "hexagon")
        XCTAssertFalse(decoded.customModels.isEmpty)
        XCTAssertTrue(decoded.autoCollapseOnFullScreen)
    }

    // MARK: - 全屏自动收起与输入状态保护测试

    @MainActor
    func testFullScreenDetectorStateTransitions() {
        let detector = FullScreenDetector.shared
        var enteredFullScreenCount = 0
        detector.onEnteredFullScreen = {
            enteredFullScreenCount += 1
        }

        // 1. 初始为非全屏
        detector.simulateStateTransition(isFullScreen: false, pid: 100)
        XCTAssertEqual(enteredFullScreenCount, 0, "非全屏状态不应触发进入全屏事件")

        // 2. 模拟进入全屏软件（从非全屏 -> 全屏）
        detector.simulateStateTransition(isFullScreen: true, pid: 100)
        XCTAssertEqual(enteredFullScreenCount, 1, "从非全屏进入全屏必须触发进入全屏事件")

        // 3. 用户在全屏软件中操作/鼠标放上去展开刘海，再次检测全屏状态（全屏未变，PID未变，Space未变）
        detector.simulateStateTransition(isFullScreen: true, pid: 100)
        XCTAssertEqual(enteredFullScreenCount, 1, "已在全屏内时不应重复触发进入全屏事件（确保鼠标放上去展开后不会被误关）")

        // 4. 模拟切换至另一个全屏软件（PID 变更为 200）
        detector.simulateStateTransition(isFullScreen: true, pid: 200)
        XCTAssertEqual(enteredFullScreenCount, 2, "切换到另一个全屏软件时应当触发进入全屏事件")

        // 5. 模拟 Space 切换到了全屏 Space
        detector.simulateStateTransition(isFullScreen: true, pid: 200, spaceChanged: true)
        XCTAssertEqual(enteredFullScreenCount, 3, "Space 切换至全屏 Space 应当触发进入全屏事件")

        // 6. 模拟退出全屏
        detector.simulateStateTransition(isFullScreen: false, pid: 200)
        XCTAssertEqual(enteredFullScreenCount, 3, "退出全屏不应触发进入全屏事件")
    }

    @MainActor
    func testAutoCollapseOnFullScreenWhenNotInputting() {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared

        state.config.autoCollapseOnFullScreen = true
        state.isExpanded = true
        state.isInputActive = false

        // 触发进入全屏处理
        manager.handleEnteredFullScreen()

        XCTAssertFalse(state.isExpanded, "非输入状态下进入全屏必须自动收起为缩小形态")
    }

    @MainActor
    func testKeepExpandedOnFullScreenWhenInputActive() {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared

        state.config.autoCollapseOnFullScreen = true
        state.isExpanded = true
        // 模拟用户正在输入（输入框有焦点或有未发送文本）
        state.isInputActive = true

        // 触发进入全屏处理
        manager.handleEnteredFullScreen()

        XCTAssertTrue(state.isExpanded, "除非在输入状态下：输入状态中进入全屏必须保持展开，不能打断用户打字")
    }

    @MainActor
    func testDoNotCollapseWhenFeatureDisabled() {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared

        state.config.autoCollapseOnFullScreen = false
        state.isExpanded = true
        state.isInputActive = false

        manager.handleEnteredFullScreen()

        XCTAssertTrue(state.isExpanded, "若用户关闭全屏自动收起配置，则不执行收起")
    }

    @MainActor
    func testNotchWindowConstrainFrameRectPreservesTopPosition() {
        let initialRect = NSRect(x: 100, y: 500, width: 700, height: 362)
        let window = NotchWindow(contentRect: initialRect)
        // 验证 constrainFrameRect 不会被 AppKit 默认限制到 visibleFrame（菜单栏下方）
        let constrained = window.constrainFrameRect(initialRect, to: NSScreen.main)
        XCTAssertEqual(constrained, initialRect, "NotchWindow 必须保持 frameRect 不被 AppKit 强行推离顶部")
    }

    @MainActor
    func testNotchWindowPositionAnchoringToTop() {
        guard let screen = NSScreen.notchScreen else { return }
        let screenFrame = screen.frame

        // 测试动态高度变化（例如 362pt 和 720pt）下，窗口顶部是否永远吸附在 screenFrame 顶端
        let window = NotchWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 362))
        NotchWindowManager.shared.positionWindow(window, on: screen)

        let expectedX = screenFrame.origin.x + (screenFrame.width - 700) / 2
        let expectedY362 = screenFrame.origin.y + screenFrame.height - 362

        XCTAssertEqual(window.frame.origin.x, expectedX, accuracy: 0.5)
        XCTAssertEqual(window.frame.origin.y, expectedY362, accuracy: 0.5)
        // 顶部必须严格与屏幕顶边一致
        XCTAssertEqual(window.frame.maxY, screenFrame.maxY, accuracy: 0.5)

        // 模拟展开/拉伸到 500pt 高度
        window.setFrame(NSRect(x: expectedX, y: screenFrame.origin.y + screenFrame.height - 500, width: 700, height: 500), display: false)
        NotchWindowManager.shared.positionWindow(window, on: screen)
        XCTAssertEqual(window.frame.maxY, screenFrame.maxY, accuracy: 0.5, "展开后窗口顶部也必须始终吸附屏幕顶端")
    }

    // MARK: - 鼠标离开与外部点击收起行为测试

    @MainActor
    func testPointInsideNotchGeometry() {
        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = true
        hostingView.openWidth = 640
        hostingView.openHeight = 312

        // Notch bounds: center X is 350, notch width is 640 -> X from 30 to 670.
        // Y from 1000 - 312 = 688 to 1000.
        // With 8pt slop: X in [22, 678], Y in [680, 1008].
        let insidePoint = NSPoint(x: 350, y: 800)
        let outsideBottomPoint = NSPoint(x: 350, y: 500)
        let outsideFarLeftPoint = NSPoint(x: 10, y: 800)
        let outsideFarRightPoint = NSPoint(x: 690, y: 800)

        XCTAssertTrue(hostingView.isPointInsideNotch(windowPoint: insidePoint), "刘海中央点必须判定在刘海范围内")
        XCTAssertFalse(hostingView.isPointInsideNotch(windowPoint: outsideBottomPoint), "刘海下方区域必须判定在刘海范围外")
        XCTAssertFalse(hostingView.isPointInsideNotch(windowPoint: outsideFarLeftPoint), "刘海左侧区域必须判定在刘海范围外")
        XCTAssertFalse(hostingView.isPointInsideNotch(windowPoint: outsideFarRightPoint), "刘海右侧区域必须判定在刘海范围外")
    }

    @MainActor
    func testMouseLeaveProtectionWhenInputActive() async {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared

        if manager.hostingView == nil {
            manager.setup()
        }

        state.isExpanded = true
        state.isInputActive = true // 输入框激活

        // 模拟鼠标移至刘海外部点 (0, 0)
        manager.handleMouseMoved(at: NSPoint(x: 0, y: 0))

        // 等待超过 350ms 防抖
        try? await Task.sleep(for: .milliseconds(400))

        XCTAssertTrue(state.isExpanded, "如果输入框激活，鼠标离开软件范围后不要收起")
    }

    @MainActor
    func testMouseLeaveCollapseWhenInputInactive() async {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared

        if manager.hostingView == nil {
            manager.setup()
        }

        state.isExpanded = true
        state.isInputActive = false // 输入框未激活
        state.clearAttachedFiles()
        state.config.autoExpandOnHover = true

        // 模拟鼠标移至刘海外部点 (0, 0)
        manager.handleMouseMoved(at: NSPoint(x: 0, y: 0))

        // 等待防抖后自动收起
        try? await Task.sleep(for: .milliseconds(450))

        XCTAssertFalse(state.isExpanded, "输入框未激活时，鼠标离开软件范围应当自动收起")
    }

    @MainActor
    func testClickOutsideCollapsesEvenWhenInputActive() {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared

        if manager.hostingView == nil {
            manager.setup()
        }

        state.isExpanded = true
        state.isInputActive = true // 模拟输入框激活

        // 模拟用户点击其他地方 (0, 0)
        manager.handleClickOutside(at: NSPoint(x: 0, y: 0))

        XCTAssertFalse(state.isExpanded, "除非用户点其他地方：点击其他地方时即使输入框激活也必须收起")
        XCTAssertFalse(state.isInputActive, "点击其他地方收起时，输入框激活状态必须重置为 false")
    }

    @MainActor
    func testClickInsideNotchDoesNotCollapse() {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared

        if manager.hostingView == nil {
            manager.setup()
        }

        state.isExpanded = true
        state.isInputActive = false

        guard let screen = NSScreen.notchScreen else { return }
        // 点击屏幕顶边中央（必然在刘海内）
        let insidePoint = NSPoint(x: screen.frame.midX, y: screen.frame.maxY - 10)

        manager.handleClickOutside(at: insidePoint)

        XCTAssertTrue(state.isExpanded, "点击刘海内部区域时不应收起")
    }

    // MARK: - 拖拽文件到刘海区域自动展开与添加到输入框测试

    @MainActor
    func testDragFileToNotchAreaExpandsNotch() {
        let state = AgentState.shared
        state.isExpanded = false
        state.isDraggingFileOverNotch = false
        state.clearAttachedFiles()

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false
        hostingView.openWidth = 640
        hostingView.openHeight = 312

        // 创建携带文件 URL 的剪贴板
        let pboard = NSPasteboard(name: NSPasteboard.Name("test-drag-\(UUID().uuidString)"))
        pboard.clearContents()
        let fileURL = URL(fileURLWithPath: "/tmp/example.swift")
        pboard.writeObjects([fileURL as NSURL])

        // 位于刘海中心（X=350, Y=985，处于顶边闭合刘海范围内）
        let insidePoint = NSPoint(x: 350, y: 985)
        let mockInfo = MockDraggingInfo(pasteboard: pboard, location: insidePoint)

        let op = hostingView.draggingEntered(mockInfo)

        XCTAssertEqual(op, .copy, "拖拽文件进入刘海区域时必须返回 .copy 操作")
        XCTAssertTrue(state.isExpanded, "拖拽文件进入刘海区域时必须自动展开刘海")
        XCTAssertTrue(hostingView.wasExpandedByDrag, "应当标记是由拖拽动作触发的展开")
        XCTAssertTrue(state.isDraggingFileOverNotch, "应当标记当前正在刘海上空拖拽文件")
    }

    @MainActor
    func testDragNonFileToNotchAreaDoesNotExpand() {
        let state = AgentState.shared
        state.isExpanded = false
        state.isDraggingFileOverNotch = false

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false

        // 剪贴板仅有纯文本，不包含文件
        let pboard = NSPasteboard(name: NSPasteboard.Name("test-drag-text-\(UUID().uuidString)"))
        pboard.clearContents()
        pboard.setString("hello world", forType: .string)

        let insidePoint = NSPoint(x: 350, y: 985)
        let mockInfo = MockDraggingInfo(pasteboard: pboard, location: insidePoint)

        let op = hostingView.draggingEntered(mockInfo)

        XCTAssertNotEqual(op, .copy, "拖拽非文件类型不应返回 .copy")
        XCTAssertFalse(state.isExpanded, "拖拽非文件内容不应触发刘海展开")
    }

    @MainActor
    func testDragFileOutsideNotchAreaDoesNotExpand() {
        let state = AgentState.shared
        state.isExpanded = false
        state.isDraggingFileOverNotch = false

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false

        let pboard = NSPasteboard(name: NSPasteboard.Name("test-drag-outside-\(UUID().uuidString)"))
        pboard.clearContents()
        pboard.writeObjects([URL(fileURLWithPath: "/tmp/doc.pdf") as NSURL])

        // 位于刘海下方外部区域 (X=350, Y=500)
        let outsidePoint = NSPoint(x: 350, y: 500)
        let mockInfo = MockDraggingInfo(pasteboard: pboard, location: outsidePoint)

        let op = hostingView.draggingEntered(mockInfo)

        XCTAssertNotEqual(op, .copy, "在刘海几何区域外拖拽不应返回 .copy")
        XCTAssertFalse(state.isExpanded, "在刘海外部拖拽文件不应触发展开")
    }

    @MainActor
    func testPerformDropAddsFilesToInputBoxAndFocusesInput() {
        let state = AgentState.shared
        state.isExpanded = false
        state.clearAttachedFiles()
        state.isInputActive = false
        state.shouldFocusInput = false

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false
        hostingView.openWidth = 640
        hostingView.openHeight = 312

        let pboard = NSPasteboard(name: NSPasteboard.Name("test-drop-\(UUID().uuidString)"))
        pboard.clearContents()
        let file1 = URL(fileURLWithPath: "/tmp/code1.swift")
        let file2 = URL(fileURLWithPath: "/tmp/code2.txt")
        pboard.writeObjects([file1 as NSURL, file2 as NSURL])

        let insidePoint = NSPoint(x: 350, y: 985)
        let mockInfo = MockDraggingInfo(pasteboard: pboard, location: insidePoint)

        let success = hostingView.performDragOperation(mockInfo)

        XCTAssertTrue(success, "放置文件必须返回 true")
        XCTAssertEqual(state.attachedFiles.count, 2, "拖拽放置的2个文件必须全部添加到输入框附件中")
        XCTAssertTrue(state.attachedFiles.contains(where: { $0.lastPathComponent == "code1.swift" }))
        XCTAssertTrue(state.attachedFiles.contains(where: { $0.lastPathComponent == "code2.txt" }))
        XCTAssertTrue(state.isInputActive, "添加文件到输入框后必须将输入状态置为激活")
        XCTAssertTrue(state.shouldFocusInput, "添加文件到输入框后必须请求输入框获焦")
        XCTAssertTrue(state.isExpanded, "添加文件后刘海必须保持展开状态")
        XCTAssertFalse(state.isDraggingFileOverNotch, "完成放置后拖拽标志应被清除")
    }

    @MainActor
    func testDragFileExitWithoutDroppingCollapsesNotch() async {
        let state = AgentState.shared
        state.isExpanded = false
        state.clearAttachedFiles()
        state.isInputActive = false

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false
        hostingView.openWidth = 640
        hostingView.openHeight = 312

        let pboard = NSPasteboard(name: NSPasteboard.Name("test-drag-exit-\(UUID().uuidString)"))
        pboard.clearContents()
        pboard.writeObjects([URL(fileURLWithPath: "/tmp/scratch.md") as NSURL])

        let mockInfo = MockDraggingInfo(pasteboard: pboard, location: NSPoint(x: 350, y: 985))

        // 1. 拖入刘海，自动展开
        _ = hostingView.draggingEntered(mockInfo)
        XCTAssertTrue(state.isExpanded, "拖入后应当已展开")
        XCTAssertTrue(hostingView.wasExpandedByDrag)

        // 2. 模拟离开刘海（用户中途放弃放置）
        hostingView.draggingExited(mockInfo)
        XCTAssertFalse(state.isDraggingFileOverNotch)

        // 3. 等待防抖时间（400ms）后
        try? await Task.sleep(for: .milliseconds(450))

        XCTAssertFalse(state.isExpanded, "若用户拖走文件未放置且无输入内容，防抖后应自动收回刘海")
    }

    @MainActor
    func testMouseLeaveProtectionWithAttachedFiles() async {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared

        if manager.hostingView == nil {
            manager.setup()
        }

        state.isExpanded = true
        state.isInputActive = false
        state.config.autoExpandOnHover = true
        // 模拟输入框中已有附件文件
        state.attachedFiles = [URL(fileURLWithPath: "/tmp/project.zip")]

        // 模拟鼠标移出软件区域
        manager.handleMouseMoved(at: NSPoint(x: 0, y: 0))

        try? await Task.sleep(for: .milliseconds(400))

        XCTAssertTrue(state.isExpanded, "输入框中存在附件时，判定为处于输入状态，鼠标离开不能收起")
    }

    // MARK: - 灵敏度与全屏拖拽界面测试

    @MainActor
    func testDragSensitivityBroadCatchZone() {
        let state = AgentState.shared
        state.isExpanded = false
        state.isDraggingFileOverNotch = false
        state.draggingFileNames = []

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false
        hostingView.openWidth = 640
        hostingView.openHeight = 312

        let pboard = NSPasteboard(name: NSPasteboard.Name("test-broad-zone-\(UUID().uuidString)"))
        pboard.clearContents()
        pboard.writeObjects([URL(fileURLWithPath: "/tmp/sample.swift") as NSURL])

        // 位于宽泛灵敏度区域内：X=180 (偏离中心170pt), Y=920 (距顶部80pt，原44pt旧矩形外)
        let generousPoint = NSPoint(x: 180, y: 920)
        let mockInfo = MockDraggingInfo(pasteboard: pboard, location: generousPoint)

        XCTAssertTrue(hostingView.isPointInsideDragCatchZone(windowPoint: generousPoint), "宽泛捕捉区域必须包含顶部80pt、X=180的拖拽点")
        XCTAssertTrue(hostingView.isLocationInsideDragZone(mockInfo), "isLocationInsideDragZone 必须判定为在拖拽灵敏区域内")

        let op = hostingView.draggingEntered(mockInfo)
        XCTAssertEqual(op, .copy, "宽泛区域内拖入文件必须返回 .copy 接收拖拽")
        XCTAssertTrue(state.isExpanded, "文件拖入宽泛灵敏区必须立即自动展开刘海")
        XCTAssertTrue(state.isDraggingFileOverNotch, "进入拖拽区后必须置位 isDraggingFileOverNotch 以展示全屏拖拽界面")

        // 清理拖拽状态
        hostingView.draggingExited(mockInfo)
        XCTAssertFalse(state.isDraggingFileOverNotch)
    }

    @MainActor
    func testDragPopulatesAndClearsDraggingFileNames() {
        let state = AgentState.shared
        state.isExpanded = false
        state.isDraggingFileOverNotch = false
        state.draggingFileNames = []
        state.clearAttachedFiles()

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false
        hostingView.openWidth = 640
        hostingView.openHeight = 312

        let pboard = NSPasteboard(name: NSPasteboard.Name("test-names-\(UUID().uuidString)"))
        pboard.clearContents()
        let file1 = URL(fileURLWithPath: "/tmp/design_spec.pdf")
        let file2 = URL(fileURLWithPath: "/tmp/screenshot.png")
        pboard.writeObjects([file1 as NSURL, file2 as NSURL])

        let mockInfo = MockDraggingInfo(pasteboard: pboard, location: NSPoint(x: 350, y: 980))

        // 1. 拖入时实时解析文件名用于全屏拖拽界面预览
        _ = hostingView.draggingEntered(mockInfo)
        XCTAssertEqual(state.draggingFileNames, ["design_spec.pdf", "screenshot.png"], "拖入过程中必须解析文件名供拖拽悬浮界面展示")
        XCTAssertTrue(state.isDraggingFileOverNotch, "拖入过程中处于拖拽悬浮界面展示状态")

        // 2. 放置文件后，清除拖拽临时文件名，文件进入 attachedFiles
        let success = hostingView.performDragOperation(mockInfo)
        XCTAssertTrue(success)
        XCTAssertTrue(state.draggingFileNames.isEmpty, "放置完成后拖拽预览文件名应被清空")
        XCTAssertFalse(state.isDraggingFileOverNotch, "放置完成后拖拽悬浮状态必须结束")
        XCTAssertEqual(state.attachedFiles.count, 2, "附件文件必须添加到输入框")
    }

    @MainActor
    func testDragExitClearsDraggingFileNamesImmediately() {
        let state = AgentState.shared
        state.isExpanded = false
        state.isDraggingFileOverNotch = false
        state.draggingFileNames = []

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false

        let pboard = NSPasteboard(name: NSPasteboard.Name("test-exit-clear-\(UUID().uuidString)"))
        pboard.clearContents()
        pboard.writeObjects([URL(fileURLWithPath: "/tmp/test.txt") as NSURL])

        let mockInfo = MockDraggingInfo(pasteboard: pboard, location: NSPoint(x: 350, y: 980))

        _ = hostingView.draggingEntered(mockInfo)
        XCTAssertFalse(state.draggingFileNames.isEmpty)
        XCTAssertTrue(state.isDraggingFileOverNotch)

        // 离开拖拽区域
        hostingView.draggingExited(mockInfo)
        XCTAssertTrue(state.draggingFileNames.isEmpty, "拖拽移出后必须立即清空预览文件名")
        XCTAssertFalse(state.isDraggingFileOverNotch, "拖拽移出后必须立即退出全屏拖拽界面")
    }
}

// MARK: - Test Mock Helper for NSDraggingInfo

final class MockDraggingInfo: NSObject, NSDraggingInfo {
    var draggingDestinationWindow: NSWindow?
    var draggingSourceOperationMask: NSDragOperation = .copy
    var draggingLocation: NSPoint = .zero
    var draggedImageLocation: NSPoint = .zero
    var draggedImage: NSImage? = nil
    var draggingPasteboard: NSPasteboard
    var draggingSource: Any? = nil
    var draggingSequenceNumber: Int = 1
    var animatesToDestination: Bool = false
    var numberOfValidItemsForDrop: Int = 1
    var draggingFormation: NSDraggingFormation = .default
    var springLoadingHighlight: NSSpringLoadingHighlight = .none

    init(pasteboard: NSPasteboard, location: NSPoint = .zero) {
        self.draggingPasteboard = pasteboard
        self.draggingLocation = location
        super.init()
    }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }
    func resetSpringLoading() {}
    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions = [],
        for view: NSView?,
        classes classArray: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey : Any] = [:],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}
