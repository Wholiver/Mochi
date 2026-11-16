import Foundation
import AppKit

@MainActor
public final class AgentClient: NSObject, ObservableObject {
  public static let shared = AgentClient()

  private let serverURL = "http://127.0.0.1:4096"
  private var currentTask: Task<Void, Never>?
  private var pendingCancelTask: Task<Void, Never>?
  private var activeSessionId: String?
  private var attemptedTitleSessionIds: Set<UUID> = []
  private var titleRefinementTask: Task<Void, Never>?

  private override init() {
    super.init()
  }

  public func sendPrompt(
    prompt: String,
    attachments: [URL] = [],
    sessionId: UUID? = nil,
    model: String? = nil
  ) {
    let state = AgentState.shared
    let sessionUUID = sessionId ?? (state.activeSessionId ?? UUID())
    if state.activeSessionId == nil {
      state.activeSessionId = sessionUUID
    }
    let sid = sessionUUID.uuidString
    self.activeSessionId = sid

    let promptText = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    var attachmentPayloads: [[String: Any]] = []
    var imagePayloads: [[String: String]] = []
    var otherFilePaths: [String] = []
    var allAttachmentPaths: [String] = []

    for (idx, url) in attachments.enumerated() {
      let path = url.path
      let fileName = url.lastPathComponent
      let capsuleIndex = idx + 1
      if !allAttachmentPaths.contains(path) {
        allAttachmentPaths.append(path)
      }

      let isSecurityScoped = url.startAccessingSecurityScopedResource()
      defer {
        if isSecurityScoped { url.stopAccessingSecurityScopedResource() }
      }

      let ext = url.pathExtension.lowercased()
      let directImageExts = ["png", "jpg", "jpeg", "webp", "gif"]
      if directImageExts.contains(ext) {
        if let data = try? Data(contentsOf: url) {
          let mime: String
          switch ext {
          case "png": mime = "image/png"
          case "webp": mime = "image/webp"
          case "gif": mime = "image/gif"
          default: mime = "image/jpeg"
          }
          let base64 = data.base64EncodedString()
          attachmentPayloads.append([
            "index": capsuleIndex,
            "name": fileName,
            "path": path,
            "type": "image",
            "mimeType": mime,
            "data": base64
          ])
          imagePayloads.append([
            "data": base64,
            "mimeType": mime,
            "name": fileName,
            "path": path
          ])
        } else {
          attachmentPayloads.append([
            "index": capsuleIndex,
            "name": fileName,
            "path": path,
            "type": "file"
          ])
          otherFilePaths.append(path)
        }
      } else if ["heic", "tiff", "bmp"].contains(ext) {
        if let image = NSImage(contentsOf: url),
           let tiffData = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiffData),
           let pngData = rep.representation(using: .png, properties: [:]) {
          let base64 = pngData.base64EncodedString()
          attachmentPayloads.append([
            "index": capsuleIndex,
            "name": fileName,
            "path": path,
            "type": "image",
            "mimeType": "image/png",
            "data": base64
          ])
          imagePayloads.append([
            "data": base64,
            "mimeType": "image/png",
            "name": fileName,
            "path": path
          ])
        } else {
          attachmentPayloads.append([
            "index": capsuleIndex,
            "name": fileName,
            "path": path,
            "type": "file"
          ])
          otherFilePaths.append(path)
        }
      } else {
        var contentStr: String? = nil
        let textExts = ["txt", "md", "swift", "ts", "js", "json", "py", "sh", "bash", "zsh", "html", "css", "c", "cpp", "rs", "go", "sql", "xml", "yaml", "yml"]
        if textExts.contains(ext),
           let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let size = attrs[.size] as? Int, size < 16_384,
           let text = try? String(contentsOf: url, encoding: .utf8) {
          contentStr = text
        }

        var payload: [String: Any] = [
          "index": capsuleIndex,
          "name": fileName,
          "path": path,
          "type": "file"
        ]
        if let contentStr {
          payload["content"] = contentStr
        }
        attachmentPayloads.append(payload)
        otherFilePaths.append(path)
      }
    }

    var agentPrompt = promptText
    if !otherFilePaths.isEmpty && attachmentPayloads.isEmpty {
      let fileNotice = "\n\n附带文件:\n" + otherFilePaths.joined(separator: "\n")
      if agentPrompt.isEmpty {
        agentPrompt = "请处理以下文件:" + fileNotice
      } else {
        agentPrompt += fileNotice
      }
    } else if agentPrompt.isEmpty && !attachmentPayloads.isEmpty {
      agentPrompt = "请查看附带的附件内容。"
    }

    state.addMessage(role: "user", content: promptText, attachments: allAttachmentPaths)
    state.startThinking(sessionId: sessionUUID)
    state.currentNarration = ""

    AgentProcessManager.shared.start()

    let targetSession = state.chatSessions.first(where: { $0.id == sessionUUID })
    let sessionProvider = targetSession?.providerId?.trimmingCharacters(in: .whitespacesAndNewlines)
    let hasResumeId = !(targetSession?.providerSessionId?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    let requestedModel = model?.trimmingCharacters(in: .whitespacesAndNewlines)
    let providerId: String
    if hasResumeId, let sessionProvider, !sessionProvider.isEmpty {
      // Resuming an existing/imported agent session must stay on its owning agent provider.
      providerId = sessionProvider
    } else {
      providerId = requestedModel.flatMap { $0.isEmpty ? nil : $0 }
        ?? sessionProvider.flatMap { $0.isEmpty ? nil : $0 }
        ?? state.config.activeProviderId
    }
    let effectiveCwd: String
    if let sessionCwd = targetSession?.cwd?.trimmingCharacters(in: .whitespacesAndNewlines),
       !sessionCwd.isEmpty {
      effectiveCwd = sessionCwd
    } else {
      effectiveCwd = state.config.workspacePath
      // Pin cwd onto the session so mid-conversation workspace changes cannot rebind it.
      state.pinSessionCwdIfNeeded(sessionUUID, path: effectiveCwd)
    }

    currentTask?.cancel()
    currentTask = Task {
      await self.streamChat(
        prompt: agentPrompt,
        sessionUUID: sessionUUID,
        sessionId: sid,
        images: imagePayloads,
        attachments: attachmentPayloads,
        providerId: providerId,
        cwd: effectiveCwd
      )
    }
  }

  private func streamChat(
    prompt: String,
    sessionUUID: UUID,
    sessionId: String,
    images: [[String: String]],
    attachments: [[String: Any]] = [],
    providerId: String,
    cwd: String
  ) async {
    if let cancelTask = pendingCancelTask {
      await cancelTask.value
      pendingCancelTask = nil
    }
    guard let url = URL(string: "\(serverURL)/api/chat") else { return }

    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 300

    var body: [String: Any] = [
      "prompt": prompt,
      "sessionId": sessionId,
      "providerId": AppConfig.normalizeProviderId(providerId),
      "cwd": cwd,
      "images": images,
      "attachments": attachments,
      "thinkingEffort": AgentState.shared.thinkingEffort,
      "worktreeIsolated": false
    ]
    if let session = AgentState.shared.chatSessions.first(where: { $0.id == sessionUUID }),
       let psid = session.providerSessionId, !psid.isEmpty {
      body["providerSessionId"] = psid
    }
    if let sessionOptions = AgentState.shared.buildExplicitSessionOptionsPayload() {
      body["sessionOptions"] = sessionOptions
    }

    guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
      let state = AgentState.shared
      state.finishThinking(sessionId: sessionUUID)
      state.addMessage(role: "assistant", content: "错误: 请求体序列化失败", isError: true)
      return
    }
    request.httpBody = httpBody

    var completedNormally = false
    do {
      let (asyncBytes, response) = try await URLSession.shared.bytes(for: request)

      if let httpResp = response as? HTTPURLResponse, httpResp.statusCode != 200 {
        let state = AgentState.shared
        state.finishThinking(sessionId: sessionUUID)
        state.addMessage(role: "assistant", content: "服务返回错误状态码: HTTP \(httpResp.statusCode)", isError: true)
        state.setBloubState("exclaim")
        return
      }

      for try await rawLine in asyncBytes.lines {
        if Task.isCancelled { break }
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { continue }

        if line.hasPrefix("data:") {
          let dataStr = line.replacingOccurrences(of: "data:", with: "").trimmingCharacters(in: .whitespaces)
          if let jsonData = dataStr.data(using: .utf8),
             let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
            let type = json["type"] as? String
            self.handleSSEEvent(json, sessionUUID: sessionUUID)
            if type == "done" || type == "error" {
              completedNormally = true
              // End this turn immediately so the next prompt can start a fresh SSE.
              break
            }
          }
        }
      }
    } catch {
      if !Task.isCancelled {
        let state = AgentState.shared
        state.finishThinking(sessionId: sessionUUID)
        state.addMessage(role: "assistant", content: "通讯连接异常: \(error.localizedDescription)", isError: true)
        state.setBloubState("exclaim")
        return
      }
    }

    // Stream ended without done/error (or after cancel) — never leave the spinner stuck.
    if !completedNormally || AgentState.shared.runningSessionIds.contains(sessionUUID) {
      AgentState.shared.finishThinking(sessionId: sessionUUID)
      AgentState.shared.currentNarration = ""
      if !Task.isCancelled {
        AgentState.shared.setBloubState("idle")
      }
    }
  }

  private func handleSSEEvent(_ event: [String: Any], sessionUUID: UUID) {
    guard let type = event["type"] as? String else { return }
    let state = AgentState.shared

    switch type {
    case "status":
      let status = (event["status"] as? String) ?? ""
      switch status {
      case "thinking":
        if state.runningSessionIds.contains(sessionUUID) {
          state.isThinking = true
          state.setBloubState("thinking")
        }
      case "acting":
        // Seal the current narrate bubble so the next step doesn't glue into one paragraph.
        state.sealStreamingAssistantSegment()
        if state.runningSessionIds.contains(sessionUUID) {
          state.setBloubState("orbit")
        }
      case "waiting_confirm":
        state.setBloubState("alert")
      case "idle":
        break
      default:
        break
      }

    case "thinking":
      let content = (event["content"] as? String) ?? ""
      let duration = (event["duration"] as? Double) ?? 0.0
      let isComplete = (event["isComplete"] as? Bool) ?? false
      state.updateThinking(
        sessionId: sessionUUID,
        content: content,
        duration: duration,
        isComplete: isComplete
      )
      if state.runningSessionIds.contains(sessionUUID) {
        state.isThinking = true
        state.setBloubState("thinking")
      }

    case "tool_call":
      let callId = (event["callId"] as? String) ?? UUID().uuidString
      let tool = (event["tool"] as? String) ?? "Tool"
      let summary = (event["summary"] as? String) ?? ""
      let status = (event["status"] as? String) ?? "running"
      let duration = (event["duration"] as? Double) ?? 0.0
      let output = event["output"] as? String
      state.upsertToolCall(
        sessionId: sessionUUID,
        callId: callId,
        tool: tool,
        summary: summary,
        status: status,
        duration: duration,
        output: output
      )
      if status == "running" && state.runningSessionIds.contains(sessionUUID) {
        state.setBloubState("orbit")
      }

    case "narrate":
      if let delta = event["content"] as? String, !delta.isEmpty {
        state.currentNarration += delta
        state.appendStreamingAssistantMessage(
          sessionId: sessionUUID,
          delta: delta,
          isNarration: false
        )
        state.setBloubState("thinking")
      }

    case "text_delta":
      if let delta = event["content"] as? String, !delta.isEmpty {
        // Final answer uses isNarration=false, so it won't glue onto a prior narrate bubble.
        state.currentNarration = ""
        state.appendStreamingAssistantMessage(
          sessionId: sessionUUID,
          delta: delta,
          isNarration: false
        )
      }

    case "tool_start":
      let tool = (event["tool"] as? String) ?? "Tool"
      let callId = (event["callId"] as? String) ?? UUID().uuidString
      let args = event["args"] as? [String: Any] ?? [:]
      let commandSummary = formatArgsSummary(args)
      state.upsertToolCall(
        sessionId: sessionUUID,
        callId: callId,
        tool: tool,
        summary: commandSummary,
        status: "running",
        duration: 0.0,
        output: nil
      )
      state.setBloubState("orbit")

    case "tool_result":
      let callId = (event["callId"] as? String) ?? ""
      let result = (event["result"] as? String) ?? ""
      let isError = (event["isError"] as? Bool) ?? false
      state.upsertToolCall(
        sessionId: sessionUUID,
        callId: callId,
        tool: "Tool",
        summary: "",
        status: isError ? "failed" : "completed",
        duration: 0.0,
        output: result
      )

    case "needs_confirm":
      let confirmationId = (event["confirmationId"] as? String) ?? ""
      let command = (event["command"] as? String) ?? ""
      let reason = (event["reason"] as? String) ?? "执行高危操作需要授权"
      state.setBloubState("alert")
      state.currentSafetyPrompt = SafetyConfirmation(
        command: command,
        reason: reason,
        onConfirm: { [weak self] in
          Task { @MainActor in
            self?.confirmCommand(confirmationId: confirmationId, approved: true)
            AgentState.shared.currentSafetyPrompt = nil
            AgentState.shared.setBloubState("orbit")
          }
        },
        onReject: { [weak self] in
          Task { @MainActor in
            self?.confirmCommand(confirmationId: confirmationId, approved: false)
            AgentState.shared.currentSafetyPrompt = nil
            AgentState.shared.setBloubState("idle")
          }
        }
      )

    case "todo_sync":
      if let todos = event["todos"] as? [[String: Any]] {
        state.syncTodos(todos: todos)
      }

    case "provider":
      if let providerId = event["providerId"] as? String, !providerId.isEmpty {
        // Keep profile ids intact; only alias legacy names.
        state.config.activeProviderId = AppConfig.normalizeProviderId(providerId)
      }

    case "session_meta":
      let providerId = event["providerId"] as? String
      let providerSessionId = event["providerSessionId"] as? String
      let title = event["title"] as? String
      state.applySessionMeta(
        sessionId: sessionUUID,
        providerId: providerId,
        providerSessionId: providerSessionId,
        title: title
      )

    case "diff_hunk":
      if let hunk = event["hunk"] as? [String: Any],
         let filePath = hunk["filePath"] as? String {
        let additions = (hunk["additions"] as? Int) ?? 0
        let deletions = (hunk["deletions"] as? Int) ?? 0
        let patch = (hunk["patch"] as? String) ?? ""
        var diffLines: [NativeDiffLine] = []
        if let linesRaw = hunk["lines"] as? [[String: Any]] {
          for l in linesRaw {
            diffLines.append(NativeDiffLine(
              type: (l["type"] as? String) ?? "context",
              oldLine: l["oldLine"] as? Int,
              newLine: l["newLine"] as? Int,
              content: (l["content"] as? String) ?? ""
            ))
          }
        }
        let diffObj = NativeDiffHunkFile(filePath: filePath, additions: additions, deletions: deletions, lines: diffLines, patch: patch)
        if !state.activeDiffs.contains(where: { $0.filePath == filePath }) {
          state.activeDiffs.append(diffObj)
        }
      }

    case "done":
      state.finishThinking(sessionId: sessionUUID)
      state.currentNarration = ""
      state.setBloubState("wink")
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
        state.setBloubState("idle")
      }
      let finishedSession = state.chatSessions.first(where: { $0.id == sessionUUID })
      let finishedSummary = finishedSession?.messages.last(where: { $0.role == "assistant" && !$0.isError })?.content ?? ""
      NotificationManager.shared.notifyTaskCompleted(
        sessionId: sessionUUID,
        sessionTitle: finishedSession?.title ?? "新对话",
        summary: finishedSummary
      )
      Task { @MainActor in
        await self.refreshSessionTitleIfNeeded(sessionUUID: sessionUUID)
      }

    case "error":
      let message = (event["message"] as? String) ?? "未知错误"
      state.finishThinking(sessionId: sessionUUID)
      state.addMessage(role: "assistant", content: "执行失败: \(message)", isError: true)
      state.setBloubState("exclaim")
      let failedSession = state.chatSessions.first(where: { $0.id == sessionUUID })
      NotificationManager.shared.notifyTaskCompleted(
        sessionId: sessionUUID,
        sessionTitle: failedSession?.title ?? "新对话",
        summary: message,
        isError: true
      )

    default:
      break
    }
  }

  private static func normalizeForPromptTitleComparison(_ text: String) -> String {
    let collapsed = text
      .replacingOccurrences(of: "\r\n", with: " ")
      .replacingOccurrences(of: "\n", with: " ")
      .split(whereSeparator: { $0.isWhitespace })
      .joined(separator: " ")
    let trimChars = CharacterSet(charactersIn: "\"'「『#").union(.whitespacesAndNewlines)
    let endTrimChars = CharacterSet(charactersIn: "\"'」』.。!！?？…").union(.whitespacesAndNewlines)
    return collapsed
      .trimmingCharacters(in: trimChars)
      .trimmingCharacters(in: endTrimChars)
  }

  private func needsGeneratedTitle(for session: ChatSession) -> Bool {
    if AgentState.isInternalHelperSession(session) {
      return false
    }
    let firstUserPrompt = session.messages.first(where: { $0.role == "user" })?.content
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let title = session.title.trimmingCharacters(in: .whitespacesAndNewlines)

    if firstUserPrompt.isEmpty {
      // Some legacy harvested sessions have empty user content but a truncated raw-prompt title.
      return title.hasSuffix("…") && title.count >= 12
    }

    if title.isEmpty ||
       title == "新对话" ||
       title == "Codex 对话" ||
       title == "Claude Code 对话" ||
       title == "OpenCode 对话" ||
       title.lowercased().hasPrefix("new session") {
      return true
    }

    let rawPromptTitle = AgentState.makeTitle(from: firstUserPrompt)
    if title == rawPromptTitle {
      return true
    }

    let normTitle = Self.normalizeForPromptTitleComparison(title)
    let normPrompt = Self.normalizeForPromptTitleComparison(firstUserPrompt)
    if !normTitle.isEmpty && normPrompt.hasPrefix(normTitle) {
      return true
    }

    return false
  }

  private func enqueueMissingSessionTitles() {
    guard titleRefinementTask == nil else { return }
    let state = AgentState.shared
    let candidates = state.chatSessions
      .filter { session in
        !state.isSessionRunning(session.id) &&
        !attemptedTitleSessionIds.contains(session.id) &&
        needsGeneratedTitle(for: session)
      }
      .map(\.id)
    guard !candidates.isEmpty else { return }

    titleRefinementTask = Task { @MainActor [weak self] in
      defer { self?.titleRefinementTask = nil }
      let maxConcurrency = 4
      var nextIndex = 0

      await withTaskGroup(of: Void.self) { group in
        func addNext() {
          guard let self, !Task.isCancelled, nextIndex < candidates.count else { return }
          let sessionUUID = candidates[nextIndex]
          nextIndex += 1
          group.addTask { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            if !self.attemptedTitleSessionIds.contains(sessionUUID) {
              await self.refreshSessionTitleIfNeeded(sessionUUID: sessionUUID)
            }
          }
        }

        for _ in 0..<min(maxConcurrency, candidates.count) {
          addNext()
        }
        for await _ in group {
          addNext()
        }
      }

      // Re-check once in case new sessions were synced while refining.
      if let self, !Task.isCancelled {
        let hasMore = AgentState.shared.chatSessions.contains { session in
          !AgentState.shared.isSessionRunning(session.id) &&
          !self.attemptedTitleSessionIds.contains(session.id) &&
          self.needsGeneratedTitle(for: session)
        }
        if hasMore {
          self.enqueueMissingSessionTitles()
        }
      }
    }
  }

  private func refreshSessionTitleIfNeeded(sessionUUID: UUID) async {
    attemptedTitleSessionIds.insert(sessionUUID)
    let state = AgentState.shared
    guard let session = state.chatSessions.first(where: { $0.id == sessionUUID }) else { return }
    guard needsGeneratedTitle(for: session) else { return }

    let firstUserPrompt = session.messages.first(where: { $0.role == "user" })?.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let effectivePrompt = firstUserPrompt.isEmpty
      ? session.title.trimmingCharacters(in: .whitespacesAndNewlines)
      : firstUserPrompt
    guard !effectivePrompt.isEmpty else { return }
    let assistantReply = session.messages.last(where: { $0.role == "assistant" && !$0.isError })?.content ?? ""

    let providerId = session.providerId ?? AppConfig.normalizeProviderId(state.config.activeProviderId)
    guard let url = URL(string: "\(serverURL)/api/session/title") else { return }

    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 55

    var payload: [String: Any] = [
      "providerId": providerId,
      "userPrompt": effectivePrompt,
      "assistantReply": assistantReply,
    ]
    if let psid = session.providerSessionId, !psid.isEmpty {
      payload["providerSessionId"] = psid
    }
    request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

    do {
      let (data, response) = try await URLSession.shared.data(for: request)
      guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
      guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let generated = json["title"] as? String,
            !generated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return
      }
      state.applySessionMeta(
        sessionId: sessionUUID,
        providerId: providerId,
        providerSessionId: session.providerSessionId,
        title: generated
      )
    } catch {
      // Non-critical background title refinement; keep fallback title on failure.
    }
  }

  private func formatArgsSummary(_ args: [String: Any]) -> String {
    if let cmd = args["command"] as? String { return cmd }
    if let path = args["path"] as? String { return path }
    if let pattern = args["pattern"] as? String { return pattern }
    if let query = args["query"] as? String { return query }
    if let title = args["title"] as? String { return title }
    return args.description
  }

  public func confirmCommand(confirmationId: String, approved: Bool) {
    guard let url = URL(string: "\(serverURL)/api/confirm") else { return }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let body: [String: Any] = [
      "confirmationId": confirmationId,
      "approved": approved
    ]
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    pendingCancelTask = Task {
      _ = try? await URLSession.shared.data(for: request)
    }
  }

  public func cancelTask(sessionId: UUID? = nil) {
    currentTask?.cancel()
    currentTask = nil

    guard let url = URL(string: "\(serverURL)/api/cancel") else { return }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let sid = sessionId?.uuidString ?? activeSessionId
    if let sid {
      let body: [String: Any] = ["sessionId": sid]
      request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    }

    Task {
      _ = try? await URLSession.shared.data(for: request)
    }

    let state = AgentState.shared
    if let sid = sessionId {
      state.finishThinking(sessionId: sid)
    } else {
      state.finishAllThinking()
    }
    state.currentSafetyPrompt = nil
    state.currentNarration = ""
    for task in state.activeTasks where task.status == "Running" {
      state.markTaskFinished(id: task.id, status: "Terminated")
    }
    state.setBloubState("idle")
  }

  public func fetchHeatmap(weeks: Int = 22) async -> ([ActivityDay], ActivityStats)? {
    guard let url = URL(string: "\(serverURL)/api/telemetry/heatmap?weeks=\(weeks)") else { return nil }
    var req = URLRequest(url: url)
    req.timeoutInterval = 3.0
    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200 else { return nil }
      guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let daysJson = json["days"] as? [[String: Any]],
            let statsJson = json["stats"] as? [String: Any] else { return nil }

      let isoFormatter = DateFormatter()
      isoFormatter.dateFormat = "yyyy-MM-dd"
      isoFormatter.timeZone = TimeZone(secondsFromGMT: 0)

      var activityDays: [ActivityDay] = []
      for dj in daysJson {
        let dateStr = (dj["date"] as? String) ?? (dj["id"] as? String) ?? ""
        let date = isoFormatter.date(from: dateStr) ?? Date()
        let level = (dj["level"] as? Int) ?? 0
        let count = (dj["count"] as? Int) ?? 0
        activityDays.append(ActivityDay(date: date, level: level, count: count))
      }

      let total = (statsJson["total"] as? Int) ?? 0
      let activeDays = (statsJson["activeDays"] as? Int) ?? 0
      let currentStreak = (statsJson["currentStreak"] as? Int) ?? 0
      let bestStreak = (statsJson["bestStreak"] as? Int) ?? 0
      let todayCount = (statsJson["todayCount"] as? Int) ?? 0
      let weekCount = (statsJson["weekCount"] as? Int) ?? 0

      let activityStats = ActivityStats(
        total: total,
        activeDays: activeDays,
        currentStreak: currentStreak,
        bestStreak: bestStreak,
        todayCount: todayCount,
        weekCount: weekCount
      )

      return (activityDays, activityStats)
    } catch {
      return nil
    }
  }

  public func fetchAgents() async -> [String]? {
    let agents = await refreshDiscoveredAgents()
    return agents?.filter(\.isAvailable).map(\.name)
  }

  @discardableResult
  public func refreshDiscoveredAgents(force: Bool = false) async -> [DiscoveredAgentInfo]? {
    let suffix = force ? "?force=true" : ""
    guard let url = URL(string: "\(serverURL)/api/agents\(suffix)") else { return nil }
    var req = URLRequest(url: url)
    // Discovery probes multiple CLIs; first cold scan often exceeds 4s.
    req.timeoutInterval = 25.0
    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200 else { return nil }
      guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let agentsJson = json["agents"] as? [[String: Any]] else { return nil }
      let agents = agentsJson.compactMap { SessionOptionJSONParser.parseAgent($0) }
      let profiles: [AgentProfileInfo] = (json["profiles"] as? [[String: Any]] ?? []).compactMap { raw in
        guard let id = raw["id"] as? String,
              let base = raw["baseAgentId"] as? String,
              let label = raw["label"] as? String else { return nil }
        return AgentProfileInfo(
          id: id,
          baseAgentId: base,
          label: label,
          command: raw["command"] as? String,
          args: raw["args"] as? [String],
          env: raw["env"] as? [String: String]
        )
      }
      let active = json["activeProviderId"] as? String
      await MainActor.run {
        AgentState.shared.applyDiscoveredAgents(agents, activeProviderId: active, profiles: profiles)
      }
      return agents
    } catch {
      return nil
    }
  }

  /// Apply model/effort mid-session via gateway slash / PTY commands.
  public func applySessionOptions(_ options: [String: Any]) async -> Bool {
    guard let sid = activeSessionId ?? AgentState.shared.activeSessionId?.uuidString else { return false }
    guard let url = URL(string: "\(serverURL)/api/session-options") else { return false }
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.timeoutInterval = 8
    req.httpBody = try? JSONSerialization.data(withJSONObject: [
      "sessionId": sid,
      "sessionOptions": options
    ])
    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return false
      }
      return (json["success"] as? Bool) ?? false
    } catch {
      return false
    }
  }

  /// Syncs the selected workspace path to the gateway and refreshes external agent sessions.
  public func syncWorkspacePath(_ path: String) async {
    let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    if let url = URL(string: "\(serverURL)/api/settings") {
      var req = URLRequest(url: url)
      req.httpMethod = "POST"
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.timeoutInterval = 5
      req.httpBody = try? JSONSerialization.data(withJSONObject: ["workspacePath": trimmed])
      _ = try? await URLSession.shared.data(for: req)
    }
    _ = await fetchAndSyncExternalAgentSessions(workspacePath: trimmed)
  }

  /// Automatically fetches and merges conversations detected from external CLI agents (Codex, Claude, OpenCode).
  @discardableResult
  public func fetchAndSyncExternalAgentSessions(workspacePath: String? = nil) async -> Int {
    var comps = URLComponents(string: "\(serverURL)/api/agent-sessions")
    if let targetCwd = workspacePath?.trimmingCharacters(in: .whitespacesAndNewlines), !targetCwd.isEmpty {
      comps?.queryItems = [
        URLQueryItem(name: "workspace", value: targetCwd)
      ]
    }
    guard let url = comps?.url else { return 0 }
    var req = URLRequest(url: url)
    req.timeoutInterval = 25.0
    for attempt in 0..<2 {
      do {
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return 0 }
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawSessions = root["sessions"] as? [[String: Any]] else { return 0 }

        let decoder = JSONDecoder()
        let rawData = try JSONSerialization.data(withJSONObject: rawSessions)
        let detected = (try? decoder.decode([ExternalAgentSessionPayload].self, from: rawData)) ?? []

        var activeIdsByProvider: [String: Set<String>]? = nil
        if let rawActive = root["activeIdsByProvider"] as? [String: [String]] {
          var mapped: [String: Set<String>] = [:]
          for (k, ids) in rawActive {
            let norm = AppConfig.normalizeProviderId(k)
            mapped[norm] = Set(ids)
          }
          activeIdsByProvider = mapped
        }

        guard !detected.isEmpty || activeIdsByProvider != nil else { return 0 }

        let mergedCount = await MainActor.run {
          let count = AgentState.shared.mergeExternalAgentSessions(detected, activeIdsByProvider: activeIdsByProvider)
          self.enqueueMissingSessionTitles()
          return count
        }
        return mergedCount
      } catch {
        if attempt == 0 {
          try? await Task.sleep(nanoseconds: 1_500_000_000)
          continue
        }
        return 0
      }
    }
    return 0
  }
}
