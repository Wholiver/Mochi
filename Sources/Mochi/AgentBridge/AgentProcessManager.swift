import Foundation
import AppKit

public final class AgentProcessManager: @unchecked Sendable {
  public static let shared = AgentProcessManager()

  private var process: Process?
  private var isStarting = false
  private var isStopping = false
  private let lifecycleLock = NSLock()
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
    lifecycleLock.lock()
    isStopping = false
    if isRunning && !(process?.isRunning ?? false) {
      isRunning = false
    }
    let alreadyActive = isRunning || isStarting
    if !alreadyActive {
      isStarting = true
    }
    lifecycleLock.unlock()
    guard !alreadyActive else { return }

    Task {
      guard let nodePath = self.findNodeExecutable(),
            let scriptPath = self.findGatewayScript() else {
        print("⚠️ Could not locate Node executable or gateway script")
        self.lifecycleLock.lock()
        self.isStarting = false
        self.lifecycleLock.unlock()
        return
      }

      // Kill any previous gateway and descendant PTY/agent processes so restarts begin clean.
      self.reclaimPortIfStale()

      let proc = Process()
      proc.executableURL = URL(fileURLWithPath: nodePath)
      proc.arguments = [scriptPath]

      var env = ProcessInfo.processInfo.environment
      env["PORT"] = "\(self.port)"
      let scriptDir = (scriptPath as NSString).deletingLastPathComponent
      let gatewayNM = (scriptDir as NSString).appendingPathComponent("node_modules")
      let cwd = FileManager.default.currentDirectoryPath
      let devNM = (cwd as NSString).appendingPathComponent("gateway/node_modules")
      let currentNP = env["NODE_PATH"] ?? ""
      env["NODE_PATH"] = "\(gatewayNM):\(devNM):\(currentNP)"
      proc.environment = env

      let home = FileManager.default.homeDirectoryForCurrentUser.path
      let logDir = (home as NSString).appendingPathComponent(".config/mochi")
      try? FileManager.default.createDirectory(atPath: logDir, withIntermediateDirectories: true)
      let logFile = (logDir as NSString).appendingPathComponent("gateway.log")
      FileManager.default.createFile(atPath: logFile, contents: nil)

      if let fileHandle = FileHandle(forWritingAtPath: logFile) {
        proc.standardOutput = fileHandle
        proc.standardError = fileHandle
      }

      do {
        self.lifecycleLock.lock()
        if self.isStopping {
          self.isStarting = false
          self.lifecycleLock.unlock()
          return
        }
        self.lifecycleLock.unlock()

        try proc.run()

        proc.terminationHandler = { [weak self] terminatedProc in
          guard let self else { return }
          self.lifecycleLock.lock()
          if self.process === terminatedProc {
            self.isRunning = false
            self.process = nil
          }
          self.lifecycleLock.unlock()
        }

        self.lifecycleLock.lock()
        if self.isStopping {
          proc.terminate()
          self.isStarting = false
          self.lifecycleLock.unlock()
          return
        }
        self.process = proc
        self.lifecycleLock.unlock()
        print("🚀 Mochi gateway daemon spawned (PID: \(proc.processIdentifier))")

        for _ in 0..<15 {
          try? await Task.sleep(nanoseconds: 200_000_000)
          if await self.checkHealth() {
            self.lifecycleLock.lock()
            if !self.isStopping {
              self.isRunning = true
            }
            self.lifecycleLock.unlock()
            break
          }
        }
      } catch {
        print("❌ Failed to spawn gateway daemon: \(error.localizedDescription)")
      }

      self.lifecycleLock.lock()
      self.isStarting = false
      self.lifecycleLock.unlock()
    }
  }

  @discardableResult
  public func ensureReady(timeoutSeconds: TimeInterval = 8.0) async -> Bool {
    if await checkHealth() {
      lifecycleLock.lock()
      if !isStopping {
        isRunning = true
      }
      lifecycleLock.unlock()
      return true
    }
    lifecycleLock.lock()
    if !(process?.isRunning ?? false) {
      isRunning = false
    }
    let shouldStart = !isStarting
    lifecycleLock.unlock()
    if shouldStart {
      start()
    }
    let deadline = Date().addingTimeInterval(timeoutSeconds)
    while Date() < deadline {
      if await checkHealth() {
        lifecycleLock.lock()
        isRunning = true
        lifecycleLock.unlock()
        return true
      }
      try? await Task.sleep(nanoseconds: 200_000_000)
    }
    return false
  }

  public func stop() {
    lifecycleLock.lock()
    if isStopping {
      lifecycleLock.unlock()
      return
    }
    isStopping = true
    let ownedProc = process
    process = nil
    isRunning = false
    isStarting = false
    lifecycleLock.unlock()

    defer {
      lifecycleLock.lock()
      isStopping = false
      lifecycleLock.unlock()
    }

    var gatewayPids = Set<Int32>()
    if let proc = ownedProc, proc.isRunning {
      gatewayPids.insert(proc.processIdentifier)
    }
    gatewayPids.formUnion(Self.listeningPids(onPort: port))

    guard !gatewayPids.isEmpty else { return }

    // Snapshot all child/descendant agent & PTY processes before the gateway exits
    // so none can survive as orphans reparented to PID 1.
    var allTargets = gatewayPids.union(Self.descendantPids(of: gatewayPids))

    if let proc = ownedProc, proc.isRunning {
      proc.terminate()
    }
    for pid in gatewayPids {
      kill(pid, SIGTERM)
    }

    // Wait briefly for gateway's graceful shutdown to tear down child agents & terminals.
    let deadline = Date().addingTimeInterval(1.5)
    while Date() < deadline {
      if !allTargets.contains(where: { Self.isProcessAlive($0) }) {
        break
      }
      Thread.sleep(forTimeInterval: 0.05)
    }

    // Re-scan descendants in case any child spawned during graceful teardown, then force-kill survivors.
    allTargets.formUnion(Self.descendantPids(of: gatewayPids))
    let survivors = allTargets.filter { Self.isProcessAlive($0) }
    for pid in survivors {
      kill(pid, SIGKILL)
    }

    // Wait briefly for kernel reap so the port and processes are completely gone before returning.
    if !survivors.isEmpty {
      let killDeadline = Date().addingTimeInterval(0.5)
      while Date() < killDeadline {
        if !survivors.contains(where: { Self.isProcessAlive($0) }) {
          break
        }
        Thread.sleep(forTimeInterval: 0.025)
      }
    }
    print("🛑 Mochi gateway and agent processes terminated (\(allTargets.count) PIDs)")
  }

  /// Kill any non-owned listener on our runtime port so a fresh agent+MCP can bind.
  private func reclaimPortIfStale() {
    if Self.killProcessesListeningOnPort(port) {
      // Wait for teardown so the next bind does not hit EADDRINUSE.
      Thread.sleep(forTimeInterval: 1.0)
    }
  }

  private static func isProcessAlive(_ pid: Int32) -> Bool {
    guard pid > 1 else { return false }
    if kill(pid, 0) == 0 { return true }
    return errno == EPERM
  }

  private static func listeningPids(onPort port: Int) -> Set<Int32> {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
    task.arguments = ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-t"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do {
      try task.run()
    } catch {
      return []
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    let text = String(data: data, encoding: .utf8) ?? ""
    return Set(
      text.split(whereSeparator: { $0.isNewline || $0.isWhitespace })
        .compactMap { Int32($0) }
        .filter { $0 > 1 }
    )
  }

  private static func descendantPids(of rootPids: Set<Int32>) -> Set<Int32> {
    guard !rootPids.isEmpty else { return [] }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/ps")
    task.arguments = ["-eo", "pid=,ppid="]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do {
      try task.run()
    } catch {
      return []
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    let text = String(data: data, encoding: .utf8) ?? ""
    return collectDescendantPids(fromPsOutput: text, rootPids: rootPids)
  }

  /// Parses `ps -eo pid=,ppid=` output and returns all descendant PIDs of `rootPids`.
  public static func collectDescendantPids(fromPsOutput text: String, rootPids: Set<Int32>) -> Set<Int32> {
    var childrenByParent: [Int32: [Int32]] = [:]
    for line in text.split(whereSeparator: { $0.isNewline }) {
      let parts = line.split(whereSeparator: { $0.isWhitespace })
      guard parts.count >= 2,
            let pid = Int32(parts[0]),
            let ppid = Int32(parts[1]),
            pid > 1 else { continue }
      childrenByParent[ppid, default: []].append(pid)
    }

    var visited = Set<Int32>()
    var queue = Array(rootPids)
    while !queue.isEmpty {
      let current = queue.removeFirst()
      for child in childrenByParent[current] ?? [] where !rootPids.contains(child) && !visited.contains(child) {
        visited.insert(child)
        queue.append(child)
      }
    }
    return visited
  }

  @discardableResult
  private static func killProcessesListeningOnPort(_ port: Int) -> Bool {
    let pids = listeningPids(onPort: port)
    guard !pids.isEmpty else { return false }
    let allTargets = pids.union(descendantPids(of: pids))
    for pid in pids {
      print("🧹 Reclaiming port \(port) from pid \(pid)")
      kill(pid, SIGTERM)
    }
    usleep(400_000)
    for pid in allTargets where isProcessAlive(pid) {
      kill(pid, SIGKILL)
    }
    return true
  }

  public func checkHealth() async -> Bool {
    guard let url = URL(string: "http://127.0.0.1:\(port)/health") else { return false }
    var request = URLRequest(url: url)
    request.timeoutInterval = 2.0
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

  static func resolveBundledNodeExecutable(bundleURL: URL = Bundle.main.bundleURL) -> String? {
    let candidates = [
      bundleURL.appendingPathComponent("Contents/Resources/node/bin/node").path,
      bundleURL.appendingPathComponent("Contents/Resources/gateway/node").path,
    ]
    for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
      return path
    }
    return nil
  }

  private func findNodeExecutable() -> String? {
    if let bundled = Self.resolveBundledNodeExecutable() {
      return bundled
    }
    if let url = Bundle.main.url(forResource: "node", withExtension: nil, subdirectory: "node/bin"),
       FileManager.default.isExecutableFile(atPath: url.path) {
      return url.path
    }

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

  private func findGatewayScript() -> String? {
    // Prefer the app-bundled gateway first so packaging updates actually take effect.
    let appResources = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/gateway/index.cjs")
    if FileManager.default.fileExists(atPath: appResources.path) {
      return appResources.path
    }

    if let url = Bundle.main.url(forResource: "index", withExtension: "cjs", subdirectory: "gateway") {
      return url.path
    }

    #if SWIFT_PACKAGE
    if let url = Bundle.module.url(forResource: "index", withExtension: "cjs", subdirectory: "gateway") {
      return url.path
    }
    #endif

    let cwd = FileManager.default.currentDirectoryPath
    let candidates = [
      (cwd as NSString).appendingPathComponent("gateway/dist/index.cjs"),
      // Legacy path during migration
      (cwd as NSString).appendingPathComponent("agent/dist/index.cjs"),
    ]
    for path in candidates where FileManager.default.fileExists(atPath: path) {
      return path
    }
    return nil
  }
}
