import XCTest
@testable import Mochi

final class MochiTests: XCTestCase {

    // MARK: - Chat / streaming

    @MainActor
    func testChatStreamingBackgroundAndConcurrency() {
        let state = AgentState.shared
        state.finishAllThinking()
        state.clearChat()

        state.addMessage(role: "user", content: "Hello Mochi")
        let sessionA = state.activeSessionId ?? UUID()
        state.startThinking(sessionId: sessionA)
        XCTAssertTrue(state.isThinking)

        state.appendStreamingAssistantMessage(sessionId: sessionA, delta: "First ")
        state.appendStreamingAssistantMessage(sessionId: sessionA, delta: "token")
        XCTAssertEqual(state.chatMessages.last?.content, "First token")

        // Narration segments seal instead of gluing across acting text
        state.sealStreamingAssistantSegment()
        state.appendStreamingAssistantMessage(sessionId: sessionA, delta: "开好了。", isNarration: true)
        state.appendStreamingAssistantMessage(sessionId: sessionA, delta: "完成。", isNarration: false)
        XCTAssertEqual(state.chatMessages.filter { $0.role == "assistant" }.count, 3)

        // Background: leave conversation, stream continues into session A
        state.showSessionList()
        XCTAssertEqual(state.chatPane, .list)
        XCTAssertTrue(state.runningSessionIds.contains(sessionA))
        state.appendStreamingAssistantMessage(sessionId: sessionA, delta: " more")
        state.openSession(sessionA)
        XCTAssertTrue(state.chatMessages.contains(where: { $0.content.hasSuffix(" more") }))

        // Concurrent session B stays running after A finishes
        let sessionB = ChatSession(title: "Session B")
        state.chatSessions.append(sessionB)
        state.startThinking(sessionId: sessionB.id)
        state.finishThinking(sessionId: sessionA)
        XCTAssertFalse(state.isSessionRunning(sessionA))
        XCTAssertTrue(state.isSessionRunning(sessionB.id))
        state.finishThinking(sessionId: sessionB.id)
        XCTAssertFalse(state.isThinking)
    }

    @MainActor
    func testThinkingToolCallsAndMultiPhaseFork() {
        let state = AgentState.shared
        let sid = UUID()
        state.chatSessions.append(ChatSession(id: sid, title: "Multi-Phase", messages: []))
        state.activeSessionId = sid
        state.startThinking(sessionId: sid)
        defer {
            state.finishThinking(sessionId: sid)
            state.chatSessions.removeAll { $0.id == sid }
        }

        guard let idx = state.chatSessions.firstIndex(where: { $0.id == sid }) else {
            return XCTFail("session missing")
        }

        state.updateThinking(sessionId: sid, content: "搜索中", duration: 0.5, isComplete: false)
        state.upsertToolCall(sessionId: sid, callId: "c-1", tool: "grep", summary: "fn", status: "completed", duration: 0.3)
        state.appendStreamingAssistantMessage(sessionId: sid, delta: "找到了。")
        XCTAssertEqual(state.chatSessions[idx].messages.count, 1)

        // New thinking after text must fork a second assistant message
        state.updateThinking(sessionId: sid, content: "重构中", duration: 0.9, isComplete: false)
        XCTAssertEqual(state.chatSessions[idx].messages.count, 2)
        state.upsertToolCall(sessionId: sid, callId: "c-2", tool: "edit", summary: "file", status: "completed", duration: 0.4)
        state.appendStreamingAssistantMessage(sessionId: sid, delta: "改完了。")
        XCTAssertEqual(state.chatSessions[idx].messages[1].content, "改完了。")
        XCTAssertEqual(state.chatSessions[idx].messages[1].toolCalls.count, 1)
    }

    // MARK: - Models / persistence

    @MainActor
    func testChatMessageCodableRoundtrip() throws {
        let msg = ChatMessage(
            role: "assistant",
            content: "修复完成",
            attachments: ["/tmp/a.png"],
            thinking: ThinkingProcess(content: "分析", duration: 1.2, isComplete: true),
            toolCalls: [ToolCallItem(id: "c1", tool: "bash", summary: "ls", status: "completed", duration: 0.4, output: "ok")]
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(msg)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let decoded = try decoder.decode(ChatMessage.self, from: data)
        XCTAssertEqual(decoded.attachments, ["/tmp/a.png"])
        XCTAssertEqual(decoded.thinking?.content, "分析")
        XCTAssertEqual(decoded.toolCalls.first?.output, "ok")

        let legacy = """
        {"id":"\(UUID().uuidString)","role":"user","content":"legacy","timestamp":0,"isError":false,"isNarration":false}
        """.data(using: .utf8)!
        let legacyDecoded = try decoder.decode(ChatMessage.self, from: legacy)
        XCTAssertEqual(legacyDecoded.attachments, [])
        XCTAssertNil(legacyDecoded.thinking)
        XCTAssertTrue(legacyDecoded.toolCalls.isEmpty)
    }

    @MainActor
    func testAttachmentsPersistenceAndToolTasks() {
        L10n.overrideLanguage = .zhHans
        defer { L10n.overrideLanguage = nil }

        let state = AgentState.shared
        state.clearChat()
        state.clearTaskHistory()
        state.activeTasks.removeAll()

        state.addMessage(role: "user", content: "", attachments: ["/Users/test/Documents/diagram.png"])
        XCTAssertEqual(state.chatSessions.first?.title, "diagram.png")
        XCTAssertEqual(state.chatSessions.first?.preview, "[附件] diagram.png")

        state.addMessage(role: "user", content: "Persist me!")
        state.addMessage(role: "assistant", content: "Saved.")
        state.upsertToolTask(callId: "persist_task_1", tool: "bash", command: "ls")
        state.finishToolTask(callId: "persist_task_1", result: "ok", isError: false)
        state.saveAll()

        let loadedSessions = AgentState.loadSessionsFromDisk()
        let session = loadedSessions.first(where: { $0.id == state.activeSessionId })
        XCTAssertEqual(session?.messages.last?.content, "Saved.")
        let loadedTasks = AgentState.loadTasksFromDisk()
        XCTAssertEqual(loadedTasks.first(where: { $0.id == "persist_task_1" })?.status, "Completed")

        state.syncTodos(todos: [
            ["id": "step-1", "text": "A", "status": "completed"],
            ["id": "step-2", "text": "B", "status": "in_progress"],
        ])
        XCTAssertEqual(state.activeTasks.first(where: { $0.id == "step-1" })?.status, "Completed")
        XCTAssertEqual(state.activeTasks.first(where: { $0.id == "step-2" })?.status, "Running")
    }

    @MainActor
    func testAppConfigAndModelOptions() throws {
        let oldJson = """
        {"llmBaseURL":"http://127.0.0.1:1145/v1","llmApiKey":"sk-1","llmModel":"gemini-3.8-flash-low","characterShape":"hexagon","characterColor":"#0f172a","globalHotkey":"⌥Space","autoExpandOnHover":true}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(AppConfig.self, from: oldJson)
        XCTAssertEqual(decoded.activeProviderId, "codex")
        XCTAssertTrue(decoded.autoCollapseOnFullScreen)
        XCTAssertTrue(decoded.customModels.isEmpty)

        let state = AgentState.shared
        L10n.overrideLanguage = .zhHans
        defer { L10n.overrideLanguage = nil }
        state.config.activeProviderId = "claude"
        state.config.save()
        let options = state.availableModelOptions
        XCTAssertNotNil(options.first(where: { $0.id == "codex" }))
        XCTAssertNotNil(options.first(where: { $0.id == "claude" || $0.id == "claude-code" }))
        XCTAssertNotNil(options.first(where: { $0.id == "opencode" }))
        XCTAssertEqual(options.first(where: { $0.id == "claude" || $0.id == "claude-code" })?.tag, "当前")
    }

    // MARK: - Fullscreen / window / geometry

    @MainActor
    func testFullScreenDetectorAndCollapseRules() {
        let detector = FullScreenDetector.shared
        var entered = 0
        detector.onEnteredFullScreen = { entered += 1 }

        detector.simulateStateTransition(isFullScreen: false, pid: 100)
        detector.simulateStateTransition(isFullScreen: true, pid: 100)
        detector.simulateStateTransition(isFullScreen: true, pid: 100) // no re-fire
        detector.simulateStateTransition(isFullScreen: true, pid: 200)
        detector.simulateStateTransition(isFullScreen: true, pid: 200, spaceChanged: true)
        detector.simulateStateTransition(isFullScreen: false, pid: 200)
        XCTAssertEqual(entered, 3)

        let state = AgentState.shared
        let manager = NotchWindowManager.shared
        state.config.autoCollapseOnFullScreen = true
        state.isExpanded = true
        state.isInputActive = false
        manager.handleEnteredFullScreen()
        XCTAssertFalse(state.isExpanded)

        state.isExpanded = true
        state.isInputActive = true
        manager.handleEnteredFullScreen()
        XCTAssertTrue(state.isExpanded)

        state.config.autoCollapseOnFullScreen = false
        state.isExpanded = true
        state.isInputActive = false
        manager.handleEnteredFullScreen()
        XCTAssertTrue(state.isExpanded)
    }

    @MainActor
    func testNotchWindowTopAnchoring() {
        let initialRect = NSRect(x: 100, y: 500, width: 700, height: 362)
        let window = NotchWindow(contentRect: initialRect)
        XCTAssertEqual(window.constrainFrameRect(initialRect, to: NSScreen.main), initialRect)

        guard let screen = NSScreen.notchScreen else { return }
        NotchWindowManager.shared.positionWindow(window, on: screen)
        XCTAssertEqual(window.frame.maxY, screen.frame.maxY, accuracy: 0.5)
        window.setFrame(
            NSRect(x: window.frame.origin.x, y: screen.frame.origin.y + screen.frame.height - 500, width: 700, height: 500),
            display: false
        )
        NotchWindowManager.shared.positionWindow(window, on: screen)
        XCTAssertEqual(window.frame.maxY, screen.frame.maxY, accuracy: 0.5)
    }

    @MainActor
    func testNotchGeometryMetricsAndHideBehavior() {
        let nonNotch = NotchScreenMetrics(screenWidth: 1680, safeAreaTop: 0, auxiliaryTopLeftArea: nil, auxiliaryTopRightArea: nil)
        XCTAssertFalse(nonNotch.hasPhysicalNotch)
        XCTAssertEqual(nonNotch.closedWidth, NotchScreenMetrics.defaultClosedWidth)

        let mbp14 = NotchScreenMetrics(
            screenWidth: 1512, safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 664, height: 32),
            auxiliaryTopRightArea: CGRect(x: 848, y: 950, width: 664, height: 32)
        )
        XCTAssertEqual(mbp14.physicalNotchWidth, 192)
        XCTAssertEqual(mbp14.closedHeight, 32)

        let external = NotchScreenMetrics(screenWidth: 2560, safeAreaTop: 0, menuBarHeight: 25, auxiliaryTopLeftArea: nil, auxiliaryTopRightArea: nil)
        XCTAssertEqual(external.closedHeight, 25)

        let asymmetric = NotchScreenMetrics(
            screenWidth: 1512, safeAreaTop: 32,
            auxiliaryTopLeftArea: CGRect(x: 0, y: 950, width: 650, height: 32),
            auxiliaryTopRightArea: CGRect(x: 842, y: 950, width: 670, height: 32)
        )
        XCTAssertEqual(asymmetric.cutoutCenterOffset, -10, accuracy: 0.5)

        let state = AgentState.shared
        let prevMetrics = state.screenMetrics
        let prevFull = state.isFullScreen
        let prevExpanded = state.isExpanded
        let prevDrag = state.isDraggingFileOverNotch
        let prevOptions = state.isOptionsMenuOpen
        let prevSubmenu = state.isModelSubmenuOpen
        defer {
            state.screenMetrics = prevMetrics
            state.isFullScreen = prevFull
            state.isExpanded = prevExpanded
            state.isDraggingFileOverNotch = prevDrag
            state.isOptionsMenuOpen = prevOptions
            state.isModelSubmenuOpen = prevSubmenu
        }

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = true
        hostingView.openWidth = 640
        hostingView.openHeight = 312
        XCTAssertTrue(hostingView.isPointInsideNotch(windowPoint: NSPoint(x: 350, y: 800)))
        XCTAssertFalse(hostingView.isPointInsideNotch(windowPoint: NSPoint(x: 350, y: 500)))

        hostingView.frame = NSRect(x: 0, y: 0, width: 1480, height: 1000)
        hostingView.openWidth = 740
        hostingView.openHeight = 360
        let overflow = NSPoint(x: 1150, y: 1000 - 360 + 120)
        state.isOptionsMenuOpen = true
        state.isModelSubmenuOpen = true
        XCTAssertTrue(hostingView.isPointInsideNotch(windowPoint: overflow))
        XCTAssertTrue(hostingView.isPointInScrollableArea(windowPoint: overflow))

        state.screenMetrics = NotchScreenMetrics(screenWidth: 1920, safeAreaTop: 0, menuBarHeight: 25, auxiliaryTopLeftArea: nil, auxiliaryTopRightArea: nil)
        state.isExpanded = false
        state.isDraggingFileOverNotch = false
        state.isFullScreen = true
        XCTAssertTrue(root.shouldHideClosedNotch)
        XCTAssertEqual(root.effectiveClosedHeight, 0)
        state.screenMetrics = mbp14
        XCTAssertFalse(root.shouldHideClosedNotch)
        XCTAssertEqual(root.effectiveClosedHeight, 32)

        state.screenMetrics = NotchScreenMetrics(screenWidth: 1920, safeAreaTop: 0, menuBarHeight: 25, auxiliaryTopLeftArea: nil, auxiliaryTopRightArea: nil)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 900)
        hostingView.isExpanded = false
        hostingView.isHiddenInFullScreen = true
        XCTAssertFalse(hostingView.isPointInsideNotch(windowPoint: NSPoint(x: 350, y: 880)))
        XCTAssertFalse(hostingView.isPointInsideNotch(windowPoint: NSPoint(x: 350, y: 898)), "无刘海屏全屏隐藏时顶部边缘也不应触发悬停或点击")
    }

    // MARK: - Mouse / click / drag

    @MainActor
    func testMouseLeaveAndClickOutsideBehavior() async {
        let state = AgentState.shared
        let manager = NotchWindowManager.shared
        if manager.hostingView == nil { manager.setup() }

        state.isExpanded = true
        state.isInputActive = true
        state.clearAttachedFiles()
        manager.handleMouseMoved(at: NSPoint(x: 0, y: 0))
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(state.isExpanded, "input active → mouse leave keeps expanded")

        state.isInputActive = false
        state.attachedFiles = [URL(fileURLWithPath: "/tmp/a.zip")]
        manager.handleMouseMoved(at: NSPoint(x: 0, y: 0))
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(state.isExpanded, "attached files → mouse leave keeps expanded")

        state.clearAttachedFiles()
        state.config.autoExpandOnHover = true
        state.isOptionsMenuOpen = false
        state.isModelSubmenuOpen = false
        state.activeRightSubmenu = nil
        state.showSettings = false
        state.showUserCenter = false
        state.showExtensionCenter = false
        state.showGeneralSettings = false
        state.isDraggingNotchHeight = false
        state.isDraggingFileOverNotch = false
        state.currentSafetyPrompt = nil
        state.finishAllThinking()
        state.isExpanded = true
        state.isInputActive = false
        state.isEditorFocused = false
        manager.window?.makeFirstResponder(nil)
        XCTAssertNotNil(manager.hostingView, "hostingView should be initialized")
        XCTAssertFalse(manager.isCurrentlyInInputState(), "should not be in input state")
        manager.handleMouseMoved(at: NSPoint(x: 0, y: 0))
        for _ in 0..<25 where state.isExpanded {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(state.isExpanded, "inactive → mouse leave collapses")

        state.isExpanded = true
        state.isInputActive = true
        manager.handleClickOutside(at: NSPoint(x: 0, y: 0))
        XCTAssertFalse(state.isExpanded)
        XCTAssertFalse(state.isInputActive)

        state.isExpanded = true
        guard let screen = NSScreen.notchScreen else { return }
        manager.handleClickOutside(at: NSPoint(x: screen.frame.midX, y: screen.frame.maxY - 10))
        XCTAssertTrue(state.isExpanded)
    }

    @MainActor
    func testDragAndDropFileFlow() async {
        let state = AgentState.shared
        state.isExpanded = false
        state.isDraggingFileOverNotch = false
        state.draggingFileNames = []
        state.clearAttachedFiles()
        state.isInputActive = false
        state.shouldFocusInput = false

        let root = NotchView()
        let hostingView = NotchHostingView(rootView: root)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 1000)
        hostingView.isExpanded = false
        hostingView.openWidth = 640
        hostingView.openHeight = 312

        // Non-file rejected
        let textBoard = NSPasteboard(name: NSPasteboard.Name("test-drag-text-\(UUID().uuidString)"))
        textBoard.clearContents()
        textBoard.setString("hello", forType: .string)
        XCTAssertNotEqual(
            hostingView.draggingEntered(MockDraggingInfo(pasteboard: textBoard, location: NSPoint(x: 350, y: 985))),
            .copy
        )
        XCTAssertFalse(state.isExpanded)

        // Outside catch zone rejected
        let outsideBoard = NSPasteboard(name: NSPasteboard.Name("test-drag-out-\(UUID().uuidString)"))
        outsideBoard.clearContents()
        outsideBoard.writeObjects([URL(fileURLWithPath: "/tmp/doc.pdf") as NSURL])
        XCTAssertNotEqual(
            hostingView.draggingEntered(MockDraggingInfo(pasteboard: outsideBoard, location: NSPoint(x: 350, y: 500))),
            .copy
        )

        // Broad catch zone expands + populates names
        let fileBoard = NSPasteboard(name: NSPasteboard.Name("test-drag-in-\(UUID().uuidString)"))
        fileBoard.clearContents()
        let f1 = URL(fileURLWithPath: "/tmp/design_spec.pdf")
        let f2 = URL(fileURLWithPath: "/tmp/screenshot.png")
        fileBoard.writeObjects([f1 as NSURL, f2 as NSURL])
        let generous = NSPoint(x: 180, y: 920)
        XCTAssertTrue(hostingView.isPointInsideDragCatchZone(windowPoint: generous))
        let enterInfo = MockDraggingInfo(pasteboard: fileBoard, location: generous)
        XCTAssertEqual(hostingView.draggingEntered(enterInfo), .copy)
        XCTAssertTrue(state.isExpanded)
        XCTAssertEqual(state.draggingFileNames, ["design_spec.pdf", "screenshot.png"])

        // Drop attaches + focuses
        XCTAssertTrue(hostingView.performDragOperation(enterInfo))
        XCTAssertEqual(state.attachedFiles.count, 2)
        XCTAssertTrue(state.isInputActive)
        XCTAssertTrue(state.shouldFocusInput)
        XCTAssertTrue(state.draggingFileNames.isEmpty)
        XCTAssertFalse(state.isDraggingFileOverNotch)

        // Exit without drop collapses after debounce
        state.clearAttachedFiles()
        state.isInputActive = false
        state.isExpanded = false
        hostingView.wasExpandedByDrag = false
        let exitBoard = NSPasteboard(name: NSPasteboard.Name("test-drag-exit-\(UUID().uuidString)"))
        exitBoard.clearContents()
        exitBoard.writeObjects([URL(fileURLWithPath: "/tmp/scratch.md") as NSURL])
        let exitInfo = MockDraggingInfo(pasteboard: exitBoard, location: NSPoint(x: 350, y: 985))
        _ = hostingView.draggingEntered(exitInfo)
        XCTAssertTrue(hostingView.wasExpandedByDrag)
        hostingView.draggingExited(exitInfo)
        XCTAssertTrue(state.draggingFileNames.isEmpty)
        try? await Task.sleep(for: .milliseconds(450))
        XCTAssertFalse(state.isExpanded)
    }

    // MARK: - External sessions / activity / options

    @MainActor
    func testMergeExternalAgentSessionsLifecycle() {
        let state = AgentState.shared
        let original = state.chatSessions
        let originalActive = state.activeSessionId
        defer {
            state.chatSessions = original
            state.activeSessionId = originalActive
        }

        let psid = "merge-lifecycle-\(UUID().uuidString)"
        let initial = ExternalAgentSessionPayload(
            id: psid, providerId: "claude-code", providerSessionId: psid,
            title: "Process Test", cwd: "/tmp/project-a",
            createdAt: 1_700_000_000_000, updatedAt: 1_700_000_010_000,
            messages: [
                ExternalAgentMessagePayload(role: "user", content: "Hello"),
                ExternalAgentMessagePayload(role: "user", content: "Hello"),
                ExternalAgentMessagePayload(role: "assistant", content: "Done"),
            ]
        )
        XCTAssertEqual(state.mergeExternalAgentSessions([initial]), 1)
        XCTAssertEqual(state.chatSessions.first(where: { $0.providerSessionId == psid })?.cwd, "/tmp/project-a")

        let rich = ExternalAgentSessionPayload(
            id: psid, providerId: "claude-code", providerSessionId: psid,
            title: "Process Test", cwd: "/tmp/project-a",
            createdAt: 1_700_000_000_000, updatedAt: 1_700_000_020_000,
            messages: [
                ExternalAgentMessagePayload(role: "user", content: "Hello"),
                ExternalAgentMessagePayload(
                    role: "assistant", content: "Done",
                    thinking: ThinkingProcess(content: "Checking", duration: 1.5, isComplete: true),
                    toolCalls: [ToolCallItem(id: "t1", tool: "Read", summary: "README.md", status: "completed", duration: 0.2, output: "ok")],
                    workDuration: 3.4
                ),
            ]
        )
        state.mergeExternalAgentSessions([rich])
        let upgraded = state.chatSessions.first(where: { $0.providerSessionId == psid })
        XCTAssertEqual(upgraded?.messages[1].thinking?.content, "Checking")
        XCTAssertEqual(upgraded?.messages[1].workDuration, 3.4)

        // Sparser payload must not wipe richer process data
        let sparse = ExternalAgentSessionPayload(
            id: psid, providerId: "claude-code", providerSessionId: psid,
            title: "Process Test", cwd: "/tmp/project-a",
            createdAt: 1_700_000_000_000, updatedAt: 1_700_000_030_000,
            messages: [
                ExternalAgentMessagePayload(role: "user", content: "Hello"),
                ExternalAgentMessagePayload(role: "assistant", content: "Done"),
                ExternalAgentMessagePayload(role: "user", content: "Follow-up"),
            ]
        )
        state.mergeExternalAgentSessions([sparse])
        XCTAssertEqual(state.chatSessions.first(where: { $0.providerSessionId == psid })?.messages[1].thinking?.content, "Checking")

        // Prune archived ids
        let archived = ExternalAgentSessionPayload(
            id: "codex-archived-1", providerId: "codex", providerSessionId: "codex-archived-1",
            title: "Soon Archived", cwd: "/tmp/b",
            createdAt: 1_700_000_000_000, updatedAt: 1_700_000_050_000,
            messages: [ExternalAgentMessagePayload(role: "user", content: "Old")]
        )
        state.mergeExternalAgentSessions([
            ExternalAgentSessionPayload(
                id: "codex-active-1", providerId: "codex", providerSessionId: "codex-active-1",
                title: "Active", cwd: "/tmp/a",
                createdAt: 1_700_000_000_000, updatedAt: 1_700_000_100_000,
                messages: [
                    ExternalAgentMessagePayload(role: "user", content: "Hi"),
                    ExternalAgentMessagePayload(role: "assistant", content: "Yo"),
                ]
            ),
            archived,
        ])
        _ = state.mergeExternalAgentSessions(
            [ExternalAgentSessionPayload(
                id: "codex-active-1", providerId: "codex", providerSessionId: "codex-active-1",
                title: "Active", cwd: "/tmp/a",
                createdAt: 1_700_000_000_000, updatedAt: 1_700_000_100_000,
                messages: [
                    ExternalAgentMessagePayload(role: "user", content: "Hi"),
                    ExternalAgentMessagePayload(role: "assistant", content: "Yo"),
                ]
            )],
            activeIdsByProvider: ["codex": Set(["codex-active-1"])]
        )
        XCTAssertNil(state.chatSessions.first(where: { $0.providerSessionId == "codex-archived-1" }))

        // Internal title-gen sessions are purged
        let junk = ExternalAgentSessionPayload(
            id: "titlegen-junk", providerId: "opencode", providerSessionId: "titlegen-junk",
            title: "New session", cwd: "/tmp",
            createdAt: 1, updatedAt: 1,
            messages: [ExternalAgentMessagePayload(
                role: "user",
                content: "\(AgentState.internalTitleGenPromptPrefix) in the same language as the user."
            )]
        )
        _ = state.mergeExternalAgentSessions([junk])
        XCTAssertFalse(state.chatSessions.contains(where: { $0.providerSessionId == "titlegen-junk" }))
    }

    @MainActor
    func testActivityStoreAggregation() {
        let state = AgentState.shared
        let originalSessions = state.chatSessions
        let originalTasks = state.activeTasks
        defer {
            state.chatSessions = originalSessions
            state.activeTasks = originalTasks
        }

        XCTAssertEqual(ActivityStore.level(for: 0), 0)
        XCTAssertEqual(ActivityStore.level(for: 2), 1)
        XCTAssertEqual(ActivityStore.level(for: 5), 2)
        XCTAssertEqual(ActivityStore.level(for: 6), 3)

        state.chatSessions = []
        state.activeTasks = []
        let emptyDays = ActivityStore.days(weeks: 4, liveBoost: 0)
        XCTAssertEqual(emptyDays.reduce(0) { $0 + $1.count }, 0)

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        guard let yesterday = cal.date(byAdding: .day, value: -1, to: today),
              let twoDaysAgo = cal.date(byAdding: .day, value: -2, to: today) else {
            return XCTFail("date math failed")
        }
        state.chatSessions = [ChatSession(
            id: UUID(), title: "Telemetry",
            messages: [
                ChatMessage(role: "user", content: "1", timestamp: twoDaysAgo),
                ChatMessage(role: "assistant", content: "r", timestamp: twoDaysAgo),
                ChatMessage(role: "user", content: "2", timestamp: yesterday),
                ChatMessage(role: "user", content: "3", timestamp: today),
            ],
            updatedAt: today
        )]
        let stats = ActivityStore.stats(from: ActivityStore.days(weeks: 4, liveBoost: 0))
        XCTAssertEqual(stats.total, 3)
        XCTAssertEqual(stats.currentStreak, 3)

        let grace = ActivityStore.stats(from: [
            ActivityDay(id: ActivityDay.idFormatter.string(from: twoDaysAgo), date: twoDaysAgo, level: 1, count: 2),
            ActivityDay(id: ActivityDay.idFormatter.string(from: yesterday), date: yesterday, level: 2, count: 4),
            ActivityDay(id: ActivityDay.idFormatter.string(from: today), date: today, level: 0, count: 0),
        ])
        XCTAssertEqual(grace.currentStreak, 2)

        state.chatSessions = []
        let boosted = ActivityStore.days(weeks: 2, liveBoost: 4)
        let todayKey = ActivityDay.idFormatter.string(from: today)
        XCTAssertEqual(boosted.first(where: { $0.id == todayKey })?.count, 4)
    }

    @MainActor
    func testSessionOptionsPermissionsAndCatalogSwitch() throws {
        L10n.overrideLanguage = .zhHans
        defer { L10n.overrideLanguage = nil }

        let codexFull = AgentModeOption(id: "danger-full-access", label: "Full Access")
        XCTAssertEqual(codexFull.displayLabel, "完全访问权限")
        XCTAssertTrue(codexFull.isFullAccess)
        XCTAssertEqual(AgentModeOption(id: "__cli_default__", label: "Custom (config.toml)").compactLabel, "自定义")

        let state = AgentState.shared
        let prevApproval = state.selectedAgentApprovalModeId
        let prevMode = state.selectedAgentModeId
        let prevAgents = state.discoveredAgents
        let prevProvider = state.config.activeProviderId
        let prevSessions = state.chatSessions
        let prevActive = state.activeSessionId
        let prevPane = state.chatPane
        defer {
            state.selectedAgentApprovalModeId = prevApproval
            state.selectedAgentModeId = prevMode
            state.discoveredAgents = prevAgents
            state.config.activeProviderId = prevProvider
            state.config.save()
            state.chatSessions = prevSessions
            state.activeSessionId = prevActive
            state.chatPane = prevPane
        }

        state.setExplicitAgentMode("plan")
        state.setExplicitApprovalMode("__cli_default__")
        var payload = state.buildExplicitSessionOptionsPayload()
        XCTAssertEqual(payload?["mode"] as? String, "plan")
        XCTAssertNil(payload?["approvalMode"])
        state.setExplicitApprovalMode("workspace-write")
        payload = state.buildExplicitSessionOptionsPayload()
        XCTAssertEqual(payload?["approvalMode"] as? String, "workspace-write")

        let codexCatalog = AgentSessionOptionCatalog(
            agentId: "codex", supportsExecutionMode: true,
            modes: [AgentModeOption(id: "default", label: "Default", isDefault: true)],
            approvalModes: [AgentModeOption(id: "workspace-write", label: "Ask", isDefault: true)]
        )
        let claudeCatalog = AgentSessionOptionCatalog(
            agentId: "claude-code", supportsExecutionMode: true,
            modes: [AgentModeOption(id: "default", label: "Default", isDefault: true)],
            approvalModes: [AgentModeOption(id: "acceptEdits", label: "Accept Edits", isDefault: true)]
        )
        state.discoveredAgents = [
            DiscoveredAgentInfo(id: "codex", name: "Codex CLI", tag: "OpenAI", isAvailable: true, sessionOptions: codexCatalog),
            DiscoveredAgentInfo(id: "claude-code", name: "Claude Code", tag: "Anthropic", isAvailable: true, sessionOptions: claudeCatalog),
        ]
        state.showHub()
        state.setActiveProvider("claude-code")
        XCTAssertEqual(state.currentApprovalModes.first?.id, "acceptEdits")

        let codexSession = ChatSession(title: "Codex Thread", providerId: "codex")
        state.chatSessions = [codexSession]
        state.openSession(codexSession.id)
        XCTAssertEqual(state.currentSessionCatalog?.agentId, "codex")
        XCTAssertEqual(state.config.activeProviderId, "codex")

        // Per-agent last used model is remembered across agent switches and AppConfig roundtrip
        let prevModelsMap = state.config.lastSelectedModelsByAgent
        let prevModelId = state.selectedAgentModelId
        defer {
            state.config.lastSelectedModelsByAgent = prevModelsMap
            state.selectedAgentModelId = prevModelId
            state.config.save()
        }
        state.setActiveProvider("codex")
        state.setExplicitAgentModel("gpt-5.4")
        state.setActiveProvider("claude-code")
        state.setExplicitAgentModel("claude-sonnet-4-6")
        state.setActiveProvider("codex")
        XCTAssertEqual(state.selectedAgentModelId, "gpt-5.4")
        state.setActiveProvider("claude-code")
        XCTAssertEqual(state.selectedAgentModelId, "claude-sonnet-4-6")

        let encodedConfig = try JSONEncoder().encode(state.config)
        let decodedConfig = try JSONDecoder().decode(AppConfig.self, from: encodedConfig)
        XCTAssertEqual(decodedConfig.lastSelectedModelsByAgent["codex"], "gpt-5.4")
        XCTAssertEqual(decodedConfig.lastSelectedModelsByAgent["claude-code"], "claude-sonnet-4-6")
        XCTAssertEqual(decodedConfig.appLanguage, state.config.appLanguage)
    }

    @MainActor
    func testLocalizationAndLanguageSwitching() throws {
        defer { L10n.overrideLanguage = nil }

        L10n.overrideLanguage = .zhHans
        XCTAssertTrue(L10n.isChinese)
        XCTAssertEqual(L10n.shortCode, "zh")
        XCTAssertEqual(L10n.t("中文", "English"), "中文")
        XCTAssertEqual(AgentModeOption(id: "plan", label: "plan").displayLabel, "规划")
        XCTAssertEqual(NotchTab.chat.label, "主页")
        XCTAssertEqual(
            NotificationManager.buildNotificationContent(sessionTitle: "", summary: "").title,
            "任务已完成"
        )

        L10n.overrideLanguage = .en
        XCTAssertFalse(L10n.isChinese)
        XCTAssertEqual(L10n.shortCode, "en")
        XCTAssertEqual(L10n.t("中文", "English"), "English")
        XCTAssertEqual(AgentModeOption(id: "plan", label: "plan").displayLabel, "Plan")
        XCTAssertEqual(NotchTab.chat.label, "Home")
        XCTAssertEqual(
            NotificationManager.buildNotificationContent(sessionTitle: "", summary: "").title,
            "Task Completed"
        )

        var cfg = AppConfig.default
        cfg.appLanguage = "en"
        let encoded = try JSONEncoder().encode(cfg)
        let decoded = try JSONDecoder().decode(AppConfig.self, from: encoded)
        XCTAssertEqual(decoded.appLanguage, "en")
    }

    @MainActor
    func testNotificationFormatting() {
        L10n.overrideLanguage = .zhHans
        defer { L10n.overrideLanguage = nil }

        let done = NotificationManager.buildNotificationContent(
            sessionTitle: "  修复登录问题\n",
            summary: "已完成 `AuthService` 修复\n并补充了单元测试。"
        )
        XCTAssertEqual(done.title, "任务已完成")
        XCTAssertEqual(done.subtitle, "修复登录问题")
        XCTAssertEqual(done.body, "已完成 AuthService 修复 并补充了单元测试。")

        let long = NotificationManager.buildNotificationContent(sessionTitle: "", summary: String(repeating: "a", count: 150))
        XCTAssertEqual(long.subtitle, "新对话")
        XCTAssertEqual(long.body.count, 121)

        let failed = NotificationManager.buildNotificationContent(sessionTitle: "Build", summary: "", isError: true)
        XCTAssertEqual(failed.title, "任务执行失败")
        XCTAssertEqual(NotificationManager.escapeAppleScriptString("a\"b\\c\nd"), "a\\\"b\\\\c d")

        let termWithProc = NotificationManager.buildTerminalNotificationContent(
            tabTitle: "  前端构建\n",
            processName: "npm"
        )
        XCTAssertEqual(termWithProc.title, "前端构建 · 已完成")
        XCTAssertEqual(termWithProc.subtitle, "")
        XCTAssertEqual(termWithProc.body, "npm 已执行完成，点击查看输出")

        let termDefault = NotificationManager.buildTerminalNotificationContent(
            tabTitle: "",
            processName: ""
        )
        XCTAssertEqual(termDefault.title, "终端任务已完成")
        XCTAssertEqual(termDefault.subtitle, "")
        XCTAssertEqual(termDefault.body, "命令已执行完成，点击返回终端")
    }

    @MainActor
    func testCompactNotchMessageLayoutAndPriority() {
        // 1. Default collapsed layout (no message)
        let idleLayout = CompactNotchLayout.compute(
            baseWidth: 332,
            baseHeight: 32,
            openWidth: 640,
            hasPhysicalNotch: true,
            physicalNotchWidth: 180,
            message: nil
        )
        XCTAssertEqual(idleLayout.width, 332)
        XCTAssertEqual(idleLayout.height, 32)
        XCTAssertFalse(idleLayout.usesExtraRow)

        // 2. Short message without actions widens horizontally first without extra row
        let shortMsg = NotchBannerMessage(
            kind: .terminalDone,
            tone: .success,
            badge: "终端",
            text: "npm 完成"
        )
        let widenedLayout = CompactNotchLayout.compute(
            baseWidth: 332,
            baseHeight: 32,
            openWidth: 640,
            hasPhysicalNotch: true,
            physicalNotchWidth: 180,
            message: shortMsg
        )
        XCTAssertGreaterThanOrEqual(widenedLayout.width, 180 + 96 * 2)
        XCTAssertLessThanOrEqual(widenedLayout.width, 520)
        XCTAssertEqual(widenedLayout.height, 32)
        XCTAssertFalse(widenedLayout.usesExtraRow)

        // 3. Long message or action message widens and drops down at most 1 extra row (+32pt)
        let actionMsg = NotchBannerMessage(
            kind: .confirm,
            tone: .warning,
            badge: "确认",
            text: "git push origin master --force",
            primaryActionTitle: "允许",
            secondaryActionTitle: "拒绝"
        )
        let twoRowLayout = CompactNotchLayout.compute(
            baseWidth: 332,
            baseHeight: 32,
            openWidth: 640,
            hasPhysicalNotch: true,
            physicalNotchWidth: 180,
            message: actionMsg
        )
        XCTAssertEqual(twoRowLayout.width, 520)
        XCTAssertEqual(twoRowLayout.height, 32 + CompactNotchLayout.extraRowHeight)
        XCTAssertTrue(twoRowLayout.usesExtraRow)

        // 4. Priority preemption & expand dismissal
        let state = AgentState.shared
        let prevExpanded = state.isExpanded
        state.isExpanded = false
        state.dismissNotchMessage()

        state.presentNotchMessage(actionMsg)
        XCTAssertEqual(state.activeNotchMessage?.kind, .confirm)

        // Lower-priority terminalDone must not overwrite active confirm unless forceReplace is true
        state.presentNotchMessage(shortMsg)
        XCTAssertEqual(state.activeNotchMessage?.kind, .confirm)

        state.presentNotchMessage(shortMsg, forceReplace: true)
        XCTAssertEqual(state.activeNotchMessage?.kind, .terminalDone)

        state.dismissNotchMessage()
        XCTAssertNil(state.activeNotchMessage)

        // 5. Single-row messages allow hover expand; expanding auto-dismisses and marks as read
        var markedAsRead = false
        let singleRowReadableMsg = NotchBannerMessage(
            kind: .info,
            tone: .neutral,
            badge: "更新",
            text: "发现新版本 v2.1.0",
            onDismissAsRead: { markedAsRead = true }
        )
        state.presentNotchMessage(singleRowReadableMsg)
        XCTAssertFalse(state.isBlockingHoverExpandForNotchMessage)

        state.isExpanded = true
        XCTAssertNil(state.activeNotchMessage)
        XCTAssertTrue(markedAsRead)

        // 6. Action (two-row) messages block hover expand until dismissed
        state.isExpanded = false
        state.presentNotchMessage(actionMsg)
        XCTAssertTrue(state.isBlockingHoverExpandForNotchMessage)
        state.dismissNotchMessage()
        XCTAssertFalse(state.isBlockingHoverExpandForNotchMessage)

        state.isExpanded = prevExpanded
    }

    func testMarkdownBlockParser() {
        let blocks = MarkdownBlockParser.parse("""
        简介段落

        ---

        ### 标题

        | A | B |
        | :--- | ---: |
        | **x** | y |

        > 引用

        - 无序
        1. 有序

        ```swift
        let x = 1
        ```
        """)
        XCTAssertEqual(blocks.count, 8)
        XCTAssertEqual(blocks[0], .paragraph("简介段落"))
        XCTAssertEqual(blocks[1], .thematicBreak)
        XCTAssertEqual(blocks[2], .heading(level: 3, text: "标题"))
        XCTAssertEqual(blocks[4], .blockquote("引用"))
        XCTAssertEqual(blocks[7], .code(language: "swift", code: "let x = 1"))
    }

    func testCollectDescendantPidsFindsFullProcessTree() {
        let psSnapshot = """
          100     1
          200   100
          201   200
          202   201
          203   100
          300     1
          301   300
        """
        let descendants = AgentProcessManager.collectDescendantPids(
            fromPsOutput: psSnapshot,
            rootPids: [100]
        )
        XCTAssertEqual(descendants, Set([200, 201, 202, 203]))
    }

    @MainActor
    func testNonNotchFullScreenSuppressesHoverAndClickTriggers() {
        let state = AgentState.shared
        let prevMetrics = state.screenMetrics
        let prevFullScreen = state.isFullScreen
        let prevExpanded = state.isExpanded
        let prevDragging = state.isDraggingFileOverNotch
        defer {
            state.screenMetrics = prevMetrics
            state.isFullScreen = prevFullScreen
            state.isExpanded = prevExpanded
            state.isDraggingFileOverNotch = prevDragging
        }

        state.screenMetrics = NotchScreenMetrics(
            screenWidth: 1920,
            safeAreaTop: 0,
            menuBarHeight: 25,
            auxiliaryTopLeftArea: nil,
            auxiliaryTopRightArea: nil
        )
        state.isExpanded = false
        state.isDraggingFileOverNotch = false
        state.isFullScreen = true

        let view = NotchView()
        XCTAssertTrue(view.shouldHideClosedNotch)
        XCTAssertEqual(view.effectiveClosedHeight, 0)

        let hostingView = NotchHostingView(rootView: view)
        hostingView.frame = NSRect(x: 0, y: 0, width: 700, height: 900)
        hostingView.isExpanded = false
        hostingView.isHiddenInFullScreen = true

        XCTAssertFalse(hostingView.isPointInsideNotch(windowPoint: NSPoint(x: 350, y: 898)), "全屏隐藏后顶部边缘也不应触发悬停或点击")
        XCTAssertFalse(hostingView.isPointInsideNotch(windowPoint: NSPoint(x: 350, y: 880)))
    }

    func testAccountCenterJSONParser() {
        let raw: [String: Any] = [
            "activeProviderId": "codex",
            "gatewayConnected": true,
            "refreshedAt": "2026-11-17T00:00:00Z",
            "bindings": [
                [
                    "agentId": "codex",
                    "agentName": "Codex CLI",
                    "kind": "local_api",
                    "isAvailable": true,
                    "isBound": true,
                    "planName": "本地 API",
                    "localApi": [
                        "baseUrl": "http://127.0.0.1:11435/v1",
                        "reachable": true,
                        "statusCode": 401,
                        "statusLabel": "需鉴权",
                        "providerLabel": "custom",
                    ],
                    "limits": [
                        ["label": "上下文窗口", "limit": 262144, "unit": "tokens"],
                    ],
                    "details": [
                        ["label": "默认模型", "value": "tierflow"],
                    ],
                    "editable": [
                        "model": "tierflow",
                        "canEditModel": true,
                        "canEditEffort": true,
                        "canEditBaseUrl": false,
                        "canEditApiKey": true,
                        "settings": [
                            [
                                "key": "approval_policy",
                                "label": "审批策略",
                                "kind": "select",
                                "value": "on-request",
                                "choices": [
                                    ["value": "on-request", "label": "按需询问 (on-request)"],
                                ],
                            ],
                        ],
                    ],
                    "lastCheckedAt": "2026-11-17T00:00:00Z",
                ],
                [
                    "agentId": "claude-code",
                    "agentName": "Claude Code",
                    "kind": "subscription",
                    "isAvailable": true,
                    "isBound": true,
                    "planName": "Claude Pro",
                    "emailMasked": "ab***@example.com",
                    "lastCheckedAt": "2026-11-17T00:00:00Z",
                ],
            ],
        ]

        L10n.overrideLanguage = .zhHans
        defer { L10n.overrideLanguage = nil }

        let info = AccountCenterJSONParser.parse(raw)
        XCTAssertEqual(info.activeProviderId, "codex")
        XCTAssertEqual(info.bindings.count, 2)
        XCTAssertEqual(info.activeBinding?.agentId, "codex")
        XCTAssertEqual(info.activeBinding?.kindLabel, "本地 API")
        XCTAssertEqual(info.activeBinding?.localApi?.statusLabel, "需鉴权")
        XCTAssertEqual(info.activeBinding?.limits.first?.limit, 262144)
        XCTAssertEqual(info.activeBinding?.editable?.settings.count, 1)
        XCTAssertEqual(info.activeBinding?.editable?.settings.first?.key, "approval_policy")
        XCTAssertEqual(info.activeBinding?.editable?.settings.first?.value, "on-request")
        XCTAssertEqual(info.boundBindings.count, 2)
    }

    @MainActor
    func testCollapseNotchPreservesOpenPanelsAndHeight() {
        let state = AgentState.shared
        let prevExpanded = state.isExpanded
        let prevSettings = state.showSettings
        let prevUserCenter = state.showUserCenter
        let prevOptions = state.isOptionsMenuOpen
        let prevModelSubmenu = state.isModelSubmenuOpen
        let prevCustomHeight = state.conversationCustomHeight
        let prevAttachedFiles = state.attachedFiles
        defer {
            state.isExpanded = prevExpanded
            state.showSettings = prevSettings
            state.showUserCenter = prevUserCenter
            state.isOptionsMenuOpen = prevOptions
            state.isModelSubmenuOpen = prevModelSubmenu
            state.conversationCustomHeight = prevCustomHeight
            state.attachedFiles = prevAttachedFiles
        }

        state.isExpanded = true
        state.showSettings = true
        state.showUserCenter = true
        state.isOptionsMenuOpen = true
        state.isModelSubmenuOpen = true
        state.conversationCustomHeight = 520
        state.attachedFiles = [URL(fileURLWithPath: "/tmp/example.txt")]

        NotchWindowManager.shared.collapseNotch(unfocusInput: true)

        XCTAssertFalse(state.isExpanded)
        XCTAssertTrue(state.showSettings)
        XCTAssertTrue(state.showUserCenter)
        XCTAssertTrue(state.isOptionsMenuOpen)
        XCTAssertTrue(state.isModelSubmenuOpen)
        XCTAssertEqual(state.conversationCustomHeight, 520)
        XCTAssertEqual(state.attachedFiles.count, 1)
    }

    @MainActor
    func testOnboardingConfigAndState() throws {
        // Legacy JSON without hasCompletedOnboarding should decode as false so new users see the guide.
        let legacyJSON = #"{"activeProviderId":"codex","workspacePath":"/tmp"}"#
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertFalse(decoded.hasCompletedOnboarding)

        var custom = AppConfig.default
        custom.hasCompletedOnboarding = true
        let data = try JSONEncoder().encode(custom)
        let roundTripped = try JSONDecoder().decode(AppConfig.self, from: data)
        XCTAssertTrue(roundTripped.hasCompletedOnboarding)

        let state = AgentState.shared
        let prevShow = state.showOnboarding
        let prevCompleted = state.config.hasCompletedOnboarding
        defer {
            state.showOnboarding = prevShow
            state.config.hasCompletedOnboarding = prevCompleted
        }

        state.reopenOnboarding()
        XCTAssertTrue(state.showOnboarding)
        state.completeOnboarding()
        XCTAssertFalse(state.showOnboarding)
        XCTAssertTrue(state.config.hasCompletedOnboarding)
    }

    @MainActor
    func testAppLifecycleRelaunchScriptBuilder() {
        let appScript = AppLifecycleManager.buildRelaunchShellScript(
            waitingForPid: 4242,
            bundleURL: URL(fileURLWithPath: "/Applications/Mochi.app"),
            executableURL: URL(fileURLWithPath: "/Applications/Mochi.app/Contents/MacOS/Mochi")
        )
        XCTAssertNotNil(appScript)
        XCTAssertTrue(appScript?.contains("/bin/kill -0 4242") == true)
        XCTAssertTrue(appScript?.contains("/usr/bin/open -n '/Applications/Mochi.app'") == true)

        let cliScript = AppLifecycleManager.buildRelaunchShellScript(
            waitingForPid: 9001,
            bundleURL: URL(fileURLWithPath: "/Users/dev/roblox/.build/debug"),
            executableURL: URL(fileURLWithPath: "/Users/dev/roblox/.build/debug/Mochi")
        )
        XCTAssertNotNil(cliScript)
        XCTAssertTrue(cliScript?.contains("/bin/kill -0 9001") == true)
        XCTAssertTrue(cliScript?.contains("'/Users/dev/roblox/.build/debug/Mochi' >/dev/null 2>&1 &") == true)
    }

    func testAgentProcessManagerStopResetsStoppingWhenNoGateway() {
        let manager = AgentProcessManager.shared
        manager.stop()
        // Calling stop() repeatedly when no gateway is running should remain safe and idempotent.
        manager.stop()
        XCTAssertFalse(manager.isRunning)
    }

    func testResolveBundledNodeExecutablePrefersAppBundle() throws {
        let tmpApp = FileManager.default.temporaryDirectory
            .appendingPathComponent("MochiBundledNodeTest-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: tmpApp) }

        XCTAssertNil(AgentProcessManager.resolveBundledNodeExecutable(bundleURL: tmpApp))

        let nodeBin = tmpApp.appendingPathComponent("Contents/Resources/node/bin/node")
        try FileManager.default.createDirectory(
            at: nodeBin.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try "#!/bin/sh\nexit 0\n".write(to: nodeBin, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: nodeBin.path)

        XCTAssertEqual(
            AgentProcessManager.resolveBundledNodeExecutable(bundleURL: tmpApp),
            nodeBin.path
        )
    }

    func testAppUpdateManagerAndVersionManifest() throws {
        XCTAssertEqual(AppUpdateManager.normalizeVersion(" v2.0.1 \n"), "2.0.1")
        XCTAssertEqual(AppUpdateManager.normalizeVersion("V2.0.0"), "2.0.0")
        XCTAssertFalse(AppUpdateManager.isVersionDifferent(local: "2.0.0", remote: "v2.0.0"))
        XCTAssertTrue(AppUpdateManager.isVersionDifferent(local: "2.0.0", remote: "2.0.1"))
        XCTAssertFalse(AppUpdateManager.isVersionDifferent(local: "2.0.0", remote: ""))

        let cnOrder = AppUpdateManager.preferredSourceOrder(
            locale: Locale(identifier: "zh_CN"),
            timeZone: TimeZone(identifier: "Asia/Shanghai")!
        )
        XCTAssertEqual(cnOrder, [.gitee, .github])

        let usOrder = AppUpdateManager.preferredSourceOrder(
            locale: Locale(identifier: "en_US"),
            timeZone: TimeZone(identifier: "America/Los_Angeles")!
        )
        XCTAssertEqual(usOrder, [.github, .gitee])

        let json = """
        {
          "version": "2.0.1",
          "build": "3",
          "releaseNotes": "Bug fixes",
          "releaseNotesZh": "修复问题",
          "downloadUrl": {
            "github": "https://github.com/Wholiver/Mochi/releases/tag/v2.0.1"
          }
        }
        """
        let manifest = try AppUpdateManager.parseManifest(data: Data(json.utf8))
        XCTAssertEqual(manifest.version, "2.0.1")
        XCTAssertEqual(
            AppUpdateManager.resolveDownloadURL(manifest: manifest, source: .gitee).absoluteString,
            "https://github.com/Wholiver/Mochi/releases/tag/v2.0.1"
        )
        XCTAssertEqual(
            AppUpdateManager.resolveDownloadURL(manifest: manifest, source: .github).absoluteString,
            "https://github.com/Wholiver/Mochi/releases/tag/v2.0.1"
        )
    }

    func testAppConfigAutoCheckUpdatesDefault() throws {
        let legacyJSON = """
        {"activeProviderId":"codex"}
        """
        let decoded = try JSONDecoder().decode(AppConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decoded.autoCheckForUpdates)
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
        searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}
}
