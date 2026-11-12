import Foundation
import MacControlKit

// Approximate token calculation:
// Standard BPE / byte-pair tokenizers (GPT-4 / Claude) count:
// ~1 token per 3.8 ASCII chars, and ~1 token per 1.5 CJK characters.
func estimateTokenCount(_ text: String) -> Int {
    var asciiCount = 0
    var cjkCount = 0
    for scalar in text.unicodeScalars {
        if scalar.value <= 127 {
            asciiCount += 1
        } else {
            cjkCount += 1
        }
    }
    let tokens = ceil(Double(asciiCount) / 3.8 + Double(cjkCount) / 1.5)
    return max(1, Int(tokens))
}

let args = CommandLine.arguments

if args.count > 1 {
    let command = args[1]
    switch command {
    case "ui-state":
        let refresh = args.contains("--refresh")
        let diff = !args.contains("--full")
        let (dsl, snapshot, duration) = AXTreeDumper.shared.getUIState(refresh: refresh, diff: diff)
        let tokenCount = estimateTokenCount(dsl)
        print("=== Compact AXDSL UI State ===")
        print(dsl)
        print("==============================")
        print("Duration: \(String(format: "%.2f", duration))ms")
        print("Estimated Tokens: \(tokenCount) (Budget: <400 tokens)")
        print("Nodes Count: \(snapshot?.nodes.count ?? 0)")
        exit(0)

    case "ocr":
        var customRect: CGRect? = nil
        if args.count >= 6,
           let x = Double(args[2]), let y = Double(args[3]),
           let w = Double(args[4]), let h = Double(args[5]) {
            customRect = CGRect(x: x, y: y, width: w, height: h)
        }

        let sema = DispatchSemaphore(value: 0)
        Task {
            do {
                let (dsl, nodes, duration) = try await VisionOCRFallback.shared.scanRegion(customRect: customRect)
                print("=== Local Vision OCR Results ===")
                print(dsl)
                print("================================")
                print("Duration: \(String(format: "%.2f", duration))ms")
                print("Recognized Nodes: \(nodes.count)")
                print("Cloud Vision Tokens: 0")
            } catch {
                print("OCR Error: \(error)")
            }
            sema.signal()
        }
        sema.wait()
        exit(0)

    case "windows", "list-windows":
        let windows = AXTreeDumper.shared.listWindows()
        print("=== Detected Desktop Windows (\(windows.count)) ===")
        for (idx, w) in windows.enumerated() {
            let mainTag = w.isMainWindow ? " [MAIN]" : ""
            let minTag = w.isMinimized ? " (minimized)" : ""
            print("[\(idx + 1)] \(w.appName) (PID \(w.appPID)) | \"\(w.windowTitle)\" (\(Int(w.rect.origin.x)),\(Int(w.rect.origin.y)),\(Int(w.rect.width)),\(Int(w.rect.height)))\(mainTag)\(minTag)")
        }
        exit(0)

    case "perm", "permissions", "check-perm":
        let status = ActionExecutor.shared.checkPermissions()
        print(status.details)
        exit(status.accessibilityGranted ? 0 : 1)

    case "bench":
        let targetApp = args.count > 2 ? args[2] : "System Settings"
        print("==================================================")
        print("  MacControl Performance & Token Verification")
        print("==================================================")
        print("1. Launching / Activating '\(targetApp)'...")
        let openRes = ActionExecutor.shared.openApplication(target: targetApp)
        print("   -> \(openRes.detail)")
        usleep(600_000) // 600ms allow window and space transition to settle

        print("\n2. Benchmarking get_ui_state (10 iterations)...")
        var durations: [Double] = []
        var dslPreview = ""
        var lastTokens = 0
        var lastNodeCount = 0

        // Warm up accessibility cache
        for _ in 0..<2 {
            _ = AXTreeDumper.shared.getUIState(refresh: true, diff: false)
            usleep(10_000)
        }

        for _ in 1...10 {
            let (dsl, snap, dur) = AXTreeDumper.shared.getUIState(refresh: true, diff: false)
            durations.append(dur)
            dslPreview = dsl
            lastTokens = estimateTokenCount(dsl)
            lastNodeCount = snap?.nodes.count ?? 0
            usleep(5_000)
        }

        let minDur = durations.min() ?? 0
        let maxDur = durations.max() ?? 0
        let avgDur = durations.reduce(0, +) / Double(durations.count)

        print("   Iterations: 10")
        print("   Average Duration: \(String(format: "%.2f", avgDur))ms")
        print("   Min Duration:     \(String(format: "%.2f", minDur))ms")
        print("   Max Duration:     \(String(format: "%.2f", maxDur))ms")
        print("   Nodes Emitted:    \(lastNodeCount)")
        print("   Token Count:      \(lastTokens) tokens")

        print("\n   Sample Output Preview (First 5 lines):")
        for line in dslPreview.components(separatedBy: "\n").prefix(5) {
            print("     \(line)")
        }

        let timePassed = avgDur < 50.0
        let tokenPassed = lastTokens <= 400

        print("\n3. Verification Checks:")
        print("   [\(timePassed ? "PASS" : "FAIL")] Latency check (< 50ms): \(String(format: "%.2f", avgDur))ms")
        print("   [\(tokenPassed ? "PASS" : "FAIL")] Token budget (< 400 tokens): \(lastTokens) tokens")

        print("\n4. Testing Incremental Diff:")
        let (diffDSL, _, diffDur) = AXTreeDumper.shared.getUIState(refresh: false, diff: true)
        let diffTokens = estimateTokenCount(diffDSL)
        print("   Diff Duration: \(String(format: "%.2f", diffDur))ms | Diff Tokens: \(diffTokens)")
        print("   Diff Preview: \(diffDSL.components(separatedBy: "\n").prefix(3).joined(separator: " "))")

        print("\n5. Testing Action Executor (Tier 0 Bypass & Synthetic click):")
        let batchItem = BatchActionItem(action: "clipboard_set", value: "Benchmark Test Pass")
        let actRes = ActionExecutor.shared.executeAction(batchItem)
        print("   Clipboard Tier 0 execution: \(actRes.success ? "PASS" : "FAIL") in \(String(format: "%.2f", actRes.durationMs))ms")

        print("\n==================================================")
        if timePassed && tokenPassed {
            print("  ALL VERIFICATION CRITERIA SATISFIED! (✓)")
            print("==================================================")
            exit(0)
        } else {
            print("  VERIFICATION FAILED")
            print("==================================================")
            exit(1)
        }

    case "help", "--help", "-h":
        print("""
        Usage: mac-control-mcp [command]

        Commands:
          (none)                Run as standard MCP JSON-RPC stdio server
          ui-state [--refresh]  Dump active window Compact AXDSL UI state
          windows               List all open desktop windows across applications
          perm                  Check macOS Accessibility and Screen Recording permissions
          bench [app_name]      Run automated benchmark (<50ms, <400 tokens)
          ocr [x y w h]         Run local Apple Vision OCR on window/region
        """)
        exit(0)

    default:
        break
    }
}

// MARK: - Standard MCP JSON-RPC Stdio Server Loop

let stdin = FileHandle.standardInput
let stdout = FileHandle.standardOutput

while true {
    guard let lineData = readNextLine(from: stdin), !lineData.isEmpty else {
        break
    }

    if let lineStr = String(data: lineData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
       !lineStr.isEmpty {
        if let response = MCPServer.shared.handleMessage(lineStr) {
            let outData = (response + "\n").data(using: .utf8)!
            stdout.write(outData)
        }
    }
}

func readNextLine(from handle: FileHandle) -> Data? {
    var buffer = Data()
    while true {
        let chunk = handle.readData(ofLength: 1)
        if chunk.isEmpty {
            return buffer.isEmpty ? nil : buffer
        }
        if chunk[0] == 0x0A { // \n
            return buffer
        }
        buffer.append(chunk)
    }
}
