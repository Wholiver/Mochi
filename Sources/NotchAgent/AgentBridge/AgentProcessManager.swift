import Foundation
import AppKit

public final class AgentProcessManager: @unchecked Sendable {
  public static let shared = AgentProcessManager()

  private var process: Process?
  private var isStarting = false
  public private(set) var isRunning = false
  private let port: Int = 4096

  private init() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(applicationWillTerminate),
      name: NSApplication.willTerminateNotification,
      object: nil
    )
  }

  @objc private func applicationWillTerminate() {
    stop()
  }

  public func start() {
    guard !isRunning, !isStarting else { return }
    isStarting = true

    Task {
      // Never reuse an orphan HTTP listener: it can stay /health=ok after its
      // mac-control-mcp stdio child dies, and every tool then returns "Not connected".
      if self.process?.isRunning != true {
        self.reclaimPortIfStale()
      } else if await checkHealth() {
        print("✅ NotchAgent runtime already owned on port \(self.port)")
        self.isRunning = true
        self.isStarting = false
        return
      }

      guard let nodePath = findNodeExecutable() else {
        print("❌ Node.js not found")
        self.isStarting = false
        return
      }

      guard let scriptPath = findAgentScript() else {
        print("❌ agent/dist/index.cjs not found")
        self.isStarting = false
        return
      }

      print("🚀 Starting agent runtime: \(nodePath) \(scriptPath)")

      let proc = Process()
      proc.executableURL = URL(fileURLWithPath: nodePath)
      proc.arguments = [scriptPath]
      // Kill children when we terminate/kill this process (reduces orphan runtimes).
      proc.qualityOfService = .userInitiated

      var env = ProcessInfo.processInfo.environment
      env["PORT"] = "\(self.port)"
      env["HOST"] = "127.0.0.1"
      env["HOME"] = FileManager.default.homeDirectoryForCurrentUser.path
      // Prefer the app-bundled agent + MCP even if a stale cwd copy exists.
      env["PWD"] = URL(fileURLWithPath: scriptPath).deletingLastPathComponent().path
      proc.currentDirectoryURL = URL(fileURLWithPath: scriptPath).deletingLastPathComponent()
        .deletingLastPathComponent() // Resources/ (or agent/ in dev)

      if let mcp = findMacControlBinary() {
        env["MAC_CONTROL_MCP_PATH"] = mcp
        print("🔌 MAC_CONTROL_MCP_PATH=\(mcp)")
      } else {
        print("⚠️ mac-control-mcp binary not found next to app; agent will search fallbacks")
      }
      proc.environment = env

      let pipe = Pipe()
      proc.standardOutput = pipe
      proc.standardError = pipe
      pipe.fileHandleForReading.readabilityHandler = { handle in
        let data = handle.availableData
        if !data.isEmpty, let line = String(data: data, encoding: .utf8) {
          print("[AgentRuntime] \(line.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
      }

      proc.terminationHandler = { [weak self] p in
        print("🛑 Agent runtime exited (\(p.terminationStatus))")
        DispatchQueue.main.async {
          self?.isRunning = false
          self?.process = nil
        }
      }

      do {
        try proc.run()
        self.process = proc

        var retries = 20
        while retries > 0 {
          try await Task.sleep(nanoseconds: 200_000_000)
          if await self.checkHealth() {
            print("🎉 Agent runtime ready at 127.0.0.1:\(self.port)")
            self.isRunning = true
            break
          }
          retries -= 1
        }
        if !self.isRunning {
          print("⚠️ Agent runtime health check timed out")
        }
      } catch {
        print("❌ Failed to start agent runtime: \(error)")
      }

      self.isStarting = false
    }
  }

  public func stop() {
    guard let proc = process, proc.isRunning else {
      process = nil
      isRunning = false
      reclaimPortIfStale()
      return
    }
    let pid = proc.processIdentifier
    proc.terminate()
    DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) {
      // Also reap any grandchild mac-control-mcp left behind.
      kill(pid, SIGKILL)
      Self.killProcessesListeningOnPort(4096)
    }
    process = nil
    isRunning = false
  }

  /// Kill any non-owned listener on our runtime port so a fresh agent+MCP can bind.
  private func reclaimPortIfStale() {
    Self.killProcessesListeningOnPort(port)
    // Wait for teardown so the next bind does not hit EADDRINUSE.
    Thread.sleep(forTimeInterval: 1.0)
  }

  private static func killProcessesListeningOnPort(_ port: Int) {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    task.arguments = ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = Pipe()
    do {
      try task.run()
      task.waitUntilExit()
    } catch {
      return
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let text = String(data: data, encoding: .utf8) ?? ""
    let pids = text.split(whereSeparator: { $0.isNewline || $0.isWhitespace })
      .compactMap { Int32($0) }
    for pid in Set(pids) where pid > 1 {
      print("🧹 Reclaiming port \(port) from pid \(pid)")
      kill(pid, SIGTERM)
      usleep(400_000)
      kill(pid, SIGKILL)
    }
  }

  public func checkHealth() async -> Bool {
    guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return false }
    var request = URLRequest(url: url)
    request.timeoutInterval = 1.0
    do {
      let (data, response) = try await URLSession.shared.data(for: request)
      if let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200,
         let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
         json["status"] as? String == "ok" {
        return true
      }
    } catch {
      // offline
    }
    return false
  }

  private func findNodeExecutable() -> String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let nvmDir = (home as NSString).appendingPathComponent(".nvm/versions/node")
    if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmDir) {
      for v in versions.sorted().reversed() {
        let candidate = "\(nvmDir)/\(v)/bin/node"
        if FileManager.default.isExecutableFile(atPath: candidate) {
          return candidate
        }
      }
    }
    for path in [
      "/opt/homebrew/bin/node",
      "/usr/local/bin/node",
      "/usr/bin/node",
      "\(home)/.bun/bin/bun",
    ] {
      if FileManager.default.isExecutableFile(atPath: path) { return path }
    }
    let pipe = Pipe()
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/which")
    proc.arguments = ["node"]
    proc.standardOutput = pipe
    try? proc.run()
    proc.waitUntilExit()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    if let resolved = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
       !resolved.isEmpty,
       FileManager.default.isExecutableFile(atPath: resolved) {
      return resolved
    }
    return nil
  }

  private func findAgentScript() -> String? {
    // Prefer the app-bundled runtime first so packaging updates actually take effect.
    let appResources = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/agent/index.cjs")
    if FileManager.default.fileExists(atPath: appResources.path) {
      return appResources.path
    }

    if let url = Bundle.main.url(forResource: "index", withExtension: "cjs", subdirectory: "agent") {
      return url.path
    }

    #if SWIFT_PACKAGE
    if let url = Bundle.module.url(forResource: "index", withExtension: "cjs", subdirectory: "agent") {
      return url.path
    }
    #endif

    let cwd = FileManager.default.currentDirectoryPath
    let devPath = (cwd as NSString).appendingPathComponent("agent/dist/index.cjs")
    if FileManager.default.fileExists(atPath: devPath) { return devPath }
    return nil
  }

  private func findMacControlBinary() -> String? {
    let cwd = FileManager.default.currentDirectoryPath
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let candidates = [
      Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/mac-control-mcp").path,
      (home as NSString).appendingPathComponent(".local/bin/mac-control-mcp"),
      (cwd as NSString).appendingPathComponent(".build/release/mac-control-mcp"),
      (cwd as NSString).appendingPathComponent(".build/debug/mac-control-mcp"),
    ]
    for path in candidates {
      if FileManager.default.isExecutableFile(atPath: path) { return path }
    }
    return nil
  }
}
