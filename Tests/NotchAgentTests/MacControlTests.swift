import XCTest
import CoreGraphics
@testable import MacControlKit

final class MacControlTests: XCTestCase {

    func testUIElementNodeToDSL() {
        let node1 = UIElementNode(
            id: "@1",
            role: "btn",
            title: "后退",
            states: ["disabled"],
            rect: CGRect(x: 10, y: 20, width: 30, height: 40)
        )
        XCTAssertEqual(node1.toDSL(), "@1 btn \"后退\" (disabled)")

        let node2 = UIElementNode(
            id: "@2",
            role: "txt",
            title: "搜索或输入网站名称",
            value: "https://apple.com",
            states: ["focused"]
        )
        XCTAssertEqual(node2.toDSL(), "@2 txt \"搜索或输入网站名称\" [val: \"https://apple.com\"] (focused)")
    }

    func testStatePerceptionSnapshotAndDiff() {
        let node1 = UIElementNode(id: "@1", role: "btn", title: "OK")
        let node2 = UIElementNode(id: "@2", role: "txt", title: "Search", value: "init")

        let snap1 = StatePerceptionSnapshot(
            appName: "TestApp",
            appPID: 1234,
            windowTitle: "MainWin",
            windowRect: CGRect(x: 0, y: 0, width: 800, height: 600),
            nodes: [node1, node2]
        )

        let dsl1 = snap1.toDSL()
        XCTAssertTrue(dsl1.contains("[App: TestApp | Win: MainWin (0,0,800,600)]"))
        XCTAssertTrue(dsl1.contains("@1 btn \"OK\""))
        XCTAssertTrue(dsl1.contains("@2 txt \"Search\" [val: \"init\"]"))

        // Diff with unchanged snapshot
        let diffNoChange = snap1.diff(against: snap1)
        XCTAssertTrue(diffNoChange.contains("DIFF: NO_CHANGES"))

        // Diff with changed node
        let node2Changed = UIElementNode(id: "@2", role: "txt", title: "Search", value: "updated")
        let node3New = UIElementNode(id: "@3", role: "btn", title: "Cancel")
        let snap2 = StatePerceptionSnapshot(
            appName: "TestApp",
            appPID: 1234,
            windowTitle: "MainWin",
            windowRect: CGRect(x: 0, y: 0, width: 800, height: 600),
            nodes: [node1, node2Changed, node3New]
        )

        let diffChanged = snap2.diff(against: snap1)
        XCTAssertTrue(diffChanged.contains("[CHANGED] @2 txt \"Search\" [val: \"updated\"]"))
        XCTAssertTrue(diffChanged.contains("[ADDED] @3 btn \"Cancel\""))
    }

    func testEphemeralRegistry() {
        let reg = EphemeralRegistry.shared
        reg.clear()

        let node = UIElementNode(id: "@42", role: "btn", title: "Submit")
        let snap = StatePerceptionSnapshot(
            appName: "App",
            appPID: 100,
            windowTitle: "Win",
            windowRect: .zero,
            nodes: [node]
        )

        reg.reset(with: snap)
        XCTAssertEqual(reg.get(id: "@42")?.title, "Submit")
        XCTAssertNil(reg.get(id: "@999"))

        // OCR registration
        let ocrNode = UIElementNode(
            id: "@ocr_1",
            role: "text",
            title: "Settings",
            isOCR: true,
            ocrCenter: CGPoint(x: 100, y: 200)
        )
        reg.registerOCR(nodes: [ocrNode])
        XCTAssertEqual(reg.get(id: "@ocr_1")?.ocrCenter?.x, 100)
    }

    func testHotkeyManagerParsing() {
        XCTAssertEqual(HotkeyManager.parseKeyCode("enter"), 0x24)
        XCTAssertEqual(HotkeyManager.parseKeyCode("return"), 0x24)
        XCTAssertEqual(HotkeyManager.parseKeyCode("tab"), 0x30)
        XCTAssertEqual(HotkeyManager.parseKeyCode("space"), 0x31)
        XCTAssertEqual(HotkeyManager.parseKeyCode("esc"), 0x35)
        XCTAssertEqual(HotkeyManager.parseKeyCode("escape"), 0x35)
        XCTAssertEqual(HotkeyManager.parseKeyCode("k"), 0x28)
        XCTAssertEqual(HotkeyManager.parseKeyCode("p"), 0x23)
        XCTAssertEqual(HotkeyManager.parseKeyCode("capslock"), 0x39)
        XCTAssertEqual(HotkeyManager.parseKeyCode("del"), 0x33)
    }

    func testShiftedKeyAndExtendedParsing() {
        let (code1, shift1) = HotkeyManager.parseKeyWithShift("!")!
        XCTAssertEqual(code1, 0x12) // key '1'
        XCTAssertTrue(shift1)

        let (code2, shift2) = HotkeyManager.parseKeyWithShift("+")!
        XCTAssertEqual(code2, 0x18) // key '='
        XCTAssertTrue(shift2)

        let (code3, shift3) = HotkeyManager.parseKeyWithShift("?")!
        XCTAssertEqual(code3, 0x2C) // key '/'
        XCTAssertTrue(shift3)

        let (code4, shift4) = HotkeyManager.parseKeyWithShift("a")!
        XCTAssertEqual(code4, 0x00)
        XCTAssertFalse(shift4)
    }

    func testModifierFlagsParsing() {
        let flags1 = HotkeyManager.parseModifierFlags(["cmd", "shift"])
        XCTAssertTrue(flags1.contains(.maskCommand))
        XCTAssertTrue(flags1.contains(.maskShift))
        XCTAssertFalse(flags1.contains(.maskAlternate))

        let flags2 = HotkeyManager.parseModifierFlags(["opt", "control"])
        XCTAssertTrue(flags2.contains(.maskAlternate))
        XCTAssertTrue(flags2.contains(.maskControl))
    }

    func testEphemeralRegistrySearch() {
        let reg = EphemeralRegistry.shared
        reg.clear()

        let n1 = UIElementNode(id: "@1", role: "btn", title: "Submit Form")
        let n2 = UIElementNode(id: "@2", role: "txt", title: "Email", value: "user@example.com")
        let n3 = UIElementNode(id: "@3", role: "btn", title: "Cancel")
        let snap = StatePerceptionSnapshot(
            appName: "TestApp",
            appPID: 100,
            windowTitle: "Form",
            windowRect: .zero,
            nodes: [n1, n2, n3]
        )
        reg.reset(with: snap)

        let buttons = reg.search(role: "btn")
        XCTAssertEqual(buttons.count, 2)
        XCTAssertEqual(buttons.map { $0.id }, ["@1", "@3"])

        let queryRes = reg.search(query: "example.com")
        XCTAssertEqual(queryRes.count, 1)
        XCTAssertEqual(queryRes.first?.id, "@2")
    }

    func testWindowInfoAndListWindows() {
        let windows = AXTreeDumper.shared.listWindows()
        // Running on macOS during tests should detect active test or system windows
        XCTAssertNotNil(windows)
        for w in windows {
            XCTAssertFalse(w.appName.isEmpty)
            XCTAssertGreaterThan(w.rect.width, 0)
            XCTAssertGreaterThan(w.rect.height, 0)
        }
    }

    func testCheckPermissions() {
        let status = ActionExecutor.shared.checkPermissions()
        XCTAssertNotNil(status.details)
        XCTAssertTrue(status.details.contains("macOS Permissions Diagnostics"))
    }

    func testExtendedActionExecution() {
        // Sleep action
        let sleepRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "sleep", delayMs: 10))
        XCTAssertTrue(sleepRes.success)

        // Mouse hover with custom duration
        let hoverRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "hover", x: 100, y: 100, durationMs: 10))
        XCTAssertTrue(hoverRes.success)

        // Triple click dispatch at coordinate
        let tcRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "triple_click", x: 150, y: 150))
        XCTAssertTrue(tcRes.success)

        // Middle click dispatch at coordinate
        let mcRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "middle_click", x: 150, y: 150))
        XCTAssertTrue(mcRes.success)

        // Mouse down and up
        let downRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "mouse_down", x: 150, y: 150, button: "left"))
        XCTAssertTrue(downRes.success)
        let upRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "mouse_up", x: 150, y: 150, button: "left"))
        XCTAssertTrue(upRes.success)

        // Clear text
        let clearRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "clear_text"))
        XCTAssertTrue(clearRes.success)
    }

    func testTier0ActionExecution() {
        // Test Clipboard
        let setRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "clipboard_set", value: "Unit Test Token"))
        XCTAssertTrue(setRes.success)

        let getRes = ActionExecutor.shared.executeAction(BatchActionItem(action: "clipboard_get"))
        XCTAssertTrue(getRes.success)
        XCTAssertEqual(getRes.detail, "Unit Test Token")

        // Test AppleScript execution (10 + 20)
        let osaRes = ActionExecutor.shared.executeOSA(script: "return 10 + 20")
        XCTAssertTrue(osaRes.success)
        XCTAssertEqual(osaRes.output, "30")
    }

    func testBatchActionExecution() {
        let actions = [
            BatchActionItem(action: "clipboard_set", value: "Step 1"),
            BatchActionItem(action: "clipboard_get")
        ]
        let report = ActionExecutor.shared.executeBatch(actions: actions, includePostState: false)
        XCTAssertEqual(report.totalActions, 2)
        XCTAssertEqual(report.successfulActions, 2)
        XCTAssertTrue(report.verified)
        XCTAssertLessThan(report.totalDurationMs, 200.0)
    }

    func testReadBackVerificationAndPostState() {
        let actions = [
            BatchActionItem(action: "clipboard_set", value: "Verified Token"),
            BatchActionItem(action: "clipboard_get")
        ]
        let report = ActionExecutor.shared.executeBatch(actions: actions, includePostState: true)
        XCTAssertEqual(report.totalActions, 2)
        XCTAssertEqual(report.successfulActions, 2)
        XCTAssertTrue(report.verified)
        XCTAssertNotNil(report.postAppName)
    }
}
