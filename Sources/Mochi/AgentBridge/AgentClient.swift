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
      let fileNotice = L10n.t("\n\n附带文件:\n", "\n\nAttached files:\n") + otherFilePaths.joined(separator: "\n")
      if agentPrompt.isEmpty {
        agentPrompt = L10n.t("请处理以下文件:", "Please handle the following files:") + fileNotice
      } else {
        agentPrompt += fileNotice
      }
    } else if agentPrompt.isEmpty && !attachmentPayloads.isEmpty {
      agentPrompt = L10n.t("请查看附带的附件内容。", "Please review the attached files.")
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
    request.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    // Force a fresh TCP connection for SSE turns so macOS sleep/idle never reuses a stale keep-alive socket.
    request.setValue("close", forHTTPHeaderField: "Connection")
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
    body["sessionOptions"] = AgentState.shared.buildExplicitSessionOptionsPayload() ?? [:]

    guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
      let state = AgentState.shared
      state.finishThinking(sessionId: sessionUUID)
      state.addMessage(role: "assistant", content: L10n.t("错误: 请求体序列化失败", "Error: Failed to serialize request body"), isError: true)
      return
    }
    request.httpBody = httpBody

    var completedNormally = false
    var receivedAnyEvent = false
    for attempt in 0..<2 {
      do {
        let (asyncBytes, response) = try await URLSession.shared.bytes(for: request)

        if let httpResp = response as? HTTPURLResponse, httpResp.statusCode != 200 {
          let state = AgentState.shared
          state.finishThinking(sessionId: sessionUUID)
          state.addMessage(role: "assistant", content: L10n.t("服务返回错误状态码: HTTP \(httpResp.statusCode)", "Server returned error status: HTTP \(httpResp.statusCode)"), isError: true)
          return
        }

        for try await rawLine in asyncBytes.lines {
          if Task.isCancelled { break }
          let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
          if line.isEmpty { continue }

          if line.hasPrefix("data:") {
            let dataStr = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if let jsonData = dataStr.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
              receivedAnyEvent = true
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
        break
      } catch {
        if Task.isCancelled { break }
        let nsError = error as NSError
        let isConnectionLost = nsError.domain == NSURLErrorDomain
          && (nsError.code == NSURLErrorNetworkConnectionLost
              || nsError.code == NSURLErrorCannotConnectToHost
              || nsError.code == NSURLErrorCannotFindHost
              || nsError.code == NSURLErrorTimedOut)
        if attempt == 0 && !receivedAnyEvent && isConnectionLost {
          _ = await AgentProcessManager.shared.ensureReady(timeoutSeconds: 8.0)
          continue
        }
        let state = AgentState.shared
        state.finishThinking(sessionId: sessionUUID)
        state.addMessage(role: "assistant", content: L10n.t("通讯连接异常: \(error.localizedDescription)", "Connection error: \(error.localizedDescription)"), isError: true)
        return
      }
    }

    // Stream ended without done/error (or after cancel) — never leave the spinner stuck.
    if !completedNormally || AgentState.shared.runningSessionIds.contains(sessionUUID) {
      AgentState.shared.finishThinking(sessionId: sessionUUID)
      AgentState.shared.currentNarration = ""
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
        }
      case "acting":
        // Seal the current narrate bubble so the next step doesn't glue into one paragraph.
        state.sealStreamingAssistantSegment()
      case "waiting_confirm":
        break
      case "idle":
        break
      default:
        break
      }

    case "thinking":
      let content = (event["content"] as? String) ?? ""
      let duration = (event["duration"] as? Double) ?? 0.0
      let isComplete = (event["isComplete"] as? Bool) ?? false
      let parentCallId = (event["parentCallId"] as? String) ?? (event["subagentId"] as? String)
      let subagentName = event["subagentName"] as? String
      if let parentCallId, !parentCallId.isEmpty {
        state.appendSubagentThinking(
          sessionId: sessionUUID,
          subagentId: parentCallId,
          subagentName: subagentName,
          content: content,
          duration: duration,
          isComplete: isComplete
        )
      } else {
        state.updateThinking(
          sessionId: sessionUUID,
          content: content,
          duration: duration,
          isComplete: isComplete
        )
      }
      if state.runningSessionIds.contains(sessionUUID) {
        state.isThinking = true
      }

    case "tool_call":
      let callId = (event["callId"] as? String) ?? UUID().uuidString
      let tool = (event["tool"] as? String) ?? "Tool"
      let summary = (event["summary"] as? String) ?? ""
      let status = (event["status"] as? String) ?? "running"
      let duration = (event["duration"] as? Double) ?? 0.0
      let output = event["output"] as? String
      let parentCallId = (event["parentCallId"] as? String) ?? (event["subagentId"] as? String)
      let subagentName = event["subagentName"] as? String
      let subagentModel = event["subagentModel"] as? String
      state.upsertToolCall(
        sessionId: sessionUUID,
        callId: callId,
        tool: tool,
        summary: summary,
        status: status,
        duration: duration,
        output: output,
        parentCallId: parentCallId,
        subagentName: subagentName,
        subagentModel: subagentModel
      )

    case "narrate":
      if let delta = event["content"] as? String, !delta.isEmpty {
        state.currentNarration += delta
        state.appendStreamingAssistantMessage(
          sessionId: sessionUUID,
          delta: delta,
          isNarration: true
        )
      }

    case "text_delta":
      if let delta = event["content"] as? String, !delta.isEmpty {
        let parentCallId = (event["parentCallId"] as? String) ?? (event["subagentId"] as? String)
        let subagentName = event["subagentName"] as? String
        if let parentCallId, !parentCallId.isEmpty {
          state.appendSubagentText(
            sessionId: sessionUUID,
            subagentId: parentCallId,
            subagentName: subagentName,
            delta: delta
          )
        } else {
          // Final answer uses isNarration=false, so it won't glue onto a prior narrate bubble.
          state.currentNarration = ""
          state.appendStreamingAssistantMessage(
            sessionId: sessionUUID,
            delta: delta,
            isNarration: false
          )
        }
      }

    case "tool_start":
      let tool = (event["tool"] as? String) ?? "Tool"
      let callId = (event["callId"] as? String) ?? UUID().uuidString
      let args = event["args"] as? [String: Any] ?? [:]
      let commandSummary = formatArgsSummary(args)
      let parentCallId = (event["parentCallId"] as? String) ?? (event["subagentId"] as? String)
      let subagentName = event["subagentName"] as? String
      state.upsertToolCall(
        sessionId: sessionUUID,
        callId: callId,
        tool: tool,
        summary: commandSummary,
        status: "running",
        duration: 0.0,
        output: nil,
        parentCallId: parentCallId,
        subagentName: subagentName
      )

    case "tool_result":
      let callId = (event["callId"] as? String) ?? ""
      let result = (event["result"] as? String) ?? ""
      let isError = (event["isError"] as? Bool) ?? false
      let parentCallId = (event["parentCallId"] as? String) ?? (event["subagentId"] as? String)
      let subagentName = event["subagentName"] as? String
      state.upsertToolCall(
        sessionId: sessionUUID,
        callId: callId,
        tool: "Tool",
        summary: "",
        status: isError ? "failed" : "completed",
        duration: 0.0,
        output: result,
        parentCallId: parentCallId,
        subagentName: subagentName
      )

    case "needs_confirm":
      let confirmationId = (event["confirmationId"] as? String) ?? ""
      let kind = (event["kind"] as? String) ?? "permission"
      let tool = event["tool"] as? String
      let path = event["path"] as? String
      let diff = event["diff"] as? String
      let command = (event["command"] as? String) ?? ""
      let reason = (event["reason"] as? String) ?? L10n.t("执行操作需要确认", "Confirmation required to proceed")
      let planContent = event["planContent"] as? String
      let subagentId = event["subagentId"] as? String
      let subagentName = event["subagentName"] as? String

      let parsedOptions: [ConfirmOptionItem] = (event["options"] as? [[String: Any]] ?? []).compactMap { opt in
        guard let id = opt["id"] as? String, let label = opt["label"] as? String else { return nil }
        return ConfirmOptionItem(id: id, label: label, kind: opt["kind"] as? String)
      }

      let parsedQuestions: [AskQuestionPromptItem] = (event["questions"] as? [[String: Any]] ?? []).compactMap { q in
        guard let question = q["question"] as? String else { return nil }
        let qId = (q["id"] as? String) ?? question
        let header = q["header"] as? String
        let multi = (q["multiSelect"] as? Bool) ?? false
        let choices: [AskQuestionChoiceItem] = (q["options"] as? [[String: Any]] ?? []).compactMap { c in
          guard let label = c["label"] as? String else { return nil }
          return AskQuestionChoiceItem(label: label, description: c["description"] as? String)
        }
        return AskQuestionPromptItem(id: qId, header: header, question: question, multiSelect: multi, options: choices)
      }

      state.currentSafetyPrompt = SafetyConfirmation(
        kind: kind,
        tool: tool,
        path: path,
        diff: diff,
        command: command,
        reason: reason,
        options: parsedOptions,
        questions: parsedQuestions,
        planContent: planContent,
        subagentId: subagentId,
        subagentName: subagentName,
        onConfirm: { [weak self] in
          Task { @MainActor in
            self?.confirmCommand(confirmationId: confirmationId, approved: true)
            AgentState.shared.currentSafetyPrompt = nil
            AgentState.shared.dismissNotchMessage()
          }
        },
        onReject: { [weak self] in
          Task { @MainActor in
            self?.confirmCommand(confirmationId: confirmationId, approved: false)
            AgentState.shared.currentSafetyPrompt = nil
            AgentState.shared.dismissNotchMessage()
          }
        },
        onSubmit: { [weak self] approved, optionId, answers, feedback in
          Task { @MainActor in
            self?.confirmCommand(
              confirmationId: confirmationId,
              approved: approved,
              optionId: optionId,
              answers: answers,
              feedback: feedback
            )
            AgentState.shared.currentSafetyPrompt = nil
            AgentState.shared.dismissNotchMessage()
          }
        }
      )

      if !state.isExpanded {
        let preview = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let bannerText = preview.isEmpty ? reason : preview
        let isSimpleConfirm = parsedQuestions.isEmpty && planContent == nil
        state.presentNotchMessage(
          NotchBannerMessage(
            kind: .confirm,
            tone: .warning,
            badge: L10n.t("确认", "Confirm"),
            text: bannerText,
            primaryActionTitle: isSimpleConfirm ? L10n.t("允许", "Allow") : L10n.t("去处理", "Review"),
            secondaryActionTitle: isSimpleConfirm ? L10n.t("拒绝", "Deny") : nil,
            autoDismissAfter: nil,
            onPrimaryAction: { [weak self] in
              if isSimpleConfirm {
                self?.confirmCommand(confirmationId: confirmationId, approved: true)
                AgentState.shared.currentSafetyPrompt = nil
                AgentState.shared.dismissNotchMessage()
              } else {
                let s = AgentState.shared
                s.dismissNotchMessage()
                s.isExpanded = true
                if s.chatSessions.contains(where: { $0.id == sessionUUID }) {
                  s.openSession(sessionUUID)
                }
              }
            },
            onSecondaryAction: isSimpleConfirm ? { [weak self] in
              self?.confirmCommand(confirmationId: confirmationId, approved: false)
              AgentState.shared.currentSafetyPrompt = nil
              AgentState.shared.dismissNotchMessage()
            } : nil,
            onBodyTap: {
              let s = AgentState.shared
              s.dismissNotchMessage()
              s.isExpanded = true
              if s.chatSessions.contains(where: { $0.id == sessionUUID }) {
                s.openSession(sessionUUID)
              }
            }
          )
        )
      }

    case "todo_sync":
      if let todos = event["todos"] as? [[String: Any]] {
        state.syncTodos(todos: todos, sessionId: sessionUUID)
      }

    case "plan_update":
      let title = event["title"] as? String
      let explanation = event["explanation"] as? String
      let content = event["content"] as? String
      let isComplete = event["isComplete"] as? Bool
      var stepEntries: [PlanStepEntry]? = nil
      if let rawSteps = event["steps"] as? [[String: Any]] {
        stepEntries = rawSteps.enumerated().compactMap { idx, item in
          let text = (item["content"] as? String) ?? (item["text"] as? String) ?? ""
          guard !text.isEmpty else { return nil }
          let id = (item["id"] as? String) ?? "plan-\(idx)"
          let status = (item["status"] as? String) ?? "pending"
          return PlanStepEntry(id: id, content: text, status: status)
        }
      }
      state.updateSessionPlan(
        sessionId: sessionUUID,
        title: title,
        explanation: explanation,
        content: content,
        steps: stepEntries,
        isComplete: isComplete
      )

    case "provider":
      if let providerId = event["providerId"] as? String, !providerId.isEmpty {
        // Keep profile ids intact; only alias legacy names.
        state.config.activeProviderId = AppConfig.normalizeProviderId(providerId)
      }

    case "mode_changed":
      let newMode = event["mode"] as? String
      state.switchOutOfPlanMode(preferredMode: newMode)

    case "checkpoint":
      if let checkpointId = event["checkpointId"] as? String, !checkpointId.isEmpty {
        let turnIndex = (event["turnIndex"] as? Int) ?? 1
        let canRevertFiles = (event["canRevertFiles"] as? Bool) ?? false
        let providerId = (event["providerId"] as? String) ?? ""
        state.recordCheckpoint(
          sessionId: sessionUUID,
          checkpointId: checkpointId,
          turnIndex: turnIndex,
          canRevertFiles: canRevertFiles,
          providerId: providerId
        )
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
        if let existingIdx = state.activeDiffs.firstIndex(where: { $0.filePath == filePath }) {
          state.activeDiffs[existingIdx] = diffObj
        } else {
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
        sessionTitle: finishedSession?.title ?? L10n.t("新对话", "New Chat"),
        summary: finishedSummary
      )
      if !state.isExpanded {
        let cleanSummary = finishedSummary
          .replacingOccurrences(of: "\r\n", with: " ")
          .replacingOccurrences(of: "\n", with: " ")
          .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = finishedSession?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let bannerText = cleanSummary.isEmpty
          ? (title.isEmpty ? L10n.t("对话任务已完成", "Task completed") : L10n.t("\(title) 已完成", "\(title) completed"))
          : cleanSummary
        state.presentNotchMessage(
          NotchBannerMessage(
            kind: .agentDone,
            tone: .success,
            badge: L10n.t("完成", "Done"),
            text: bannerText,
            autoDismissAfter: 4.5,
            onBodyTap: {
              let s = AgentState.shared
              s.dismissNotchMessage()
              s.isExpanded = true
              if s.chatSessions.contains(where: { $0.id == sessionUUID }) {
                s.openSession(sessionUUID)
              }
            }
          )
        )
      }
      Task { @MainActor in
        await self.refreshSessionTitleIfNeeded(sessionUUID: sessionUUID)
        if let next = AgentState.shared.popNextQueuedPrompt(for: sessionUUID) {
          self.sendPrompt(
            prompt: next.text,
            attachments: next.attachments,
            sessionId: sessionUUID,
            model: finishedSession?.providerId
          )
        }
      }

    case "error":
      let message = (event["message"] as? String) ?? L10n.t("未知错误", "Unknown error")
      state.finishThinking(sessionId: sessionUUID)
      state.addMessage(role: "assistant", content: L10n.t("执行失败: \(message)", "Execution failed: \(message)"), isError: true)
      let failedSession = state.chatSessions.first(where: { $0.id == sessionUUID })
      NotificationManager.shared.notifyTaskCompleted(
        sessionId: sessionUUID,
        sessionTitle: failedSession?.title ?? L10n.t("新对话", "New Chat"),
        summary: message,
        isError: true
      )
      if !state.isExpanded {
        state.presentNotchMessage(
          NotchBannerMessage(
            kind: .error,
            tone: .danger,
            badge: L10n.t("失败", "Failed"),
            text: message,
            autoDismissAfter: 5.5,
            onBodyTap: {
              let s = AgentState.shared
              s.dismissNotchMessage()
              s.isExpanded = true
              if s.chatSessions.contains(where: { $0.id == sessionUUID }) {
                s.openSession(sessionUUID)
              }
            }
          )
        )
      }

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
       title == "New Chat" ||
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
    request.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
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

  public func confirmCommand(
    confirmationId: String,
    approved: Bool,
    optionId: String? = nil,
    answers: [String: Any]? = nil,
    feedback: String? = nil
  ) {
    guard let url = URL(string: "\(serverURL)/api/confirm") else { return }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    var body: [String: Any] = [
      "confirmationId": confirmationId,
      "approved": approved
    ]
    if let optionId, !optionId.isEmpty {
      body["optionId"] = optionId
    }
    if let answers {
      body["answers"] = answers
    }
    if let feedback, !feedback.isEmpty {
      body["feedback"] = feedback
    }
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    pendingCancelTask = Task {
      _ = try? await URLSession.shared.data(for: request)
    }
  }

  public func rollbackCheckpoint(sessionId: UUID, checkpointId: String? = nil) {
    let state = AgentState.shared
    guard !state.isRollingBack else { return }
    guard let url = URL(string: "\(serverURL)/api/rollback") else { return }
    state.isRollingBack = true

    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    var body: [String: Any] = [
      "sessionId": sessionId.uuidString,
      "numTurns": state.numTurnsToRollback(sessionId: sessionId, checkpointId: checkpointId)
    ]
    if let checkpointId, !checkpointId.isEmpty {
      body["checkpointId"] = checkpointId
    }
    request.httpBody = try? JSONSerialization.data(withJSONObject: body)

    Task {
      defer {
        Task { @MainActor in
          AgentState.shared.isRollingBack = false
        }
      }
      do {
        let (data, _) = try await URLSession.shared.data(for: request)
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
          let success = (json["success"] as? Bool) ?? false
          let reverted = (json["revertedFiles"] as? [String]) ?? []
          let message = json["message"] as? String
          await MainActor.run {
            if success {
              let cpId = checkpointId ?? (AgentState.shared.latestRevertibleCheckpoint?.checkpointId ?? "")
              AgentState.shared.applyLocalRollbackResult(
                sessionId: sessionId,
                checkpointId: cpId,
                revertedFiles: reverted
              )
              AgentState.shared.setBloubState("wink")
            } else {
              AgentState.shared.addMessage(
                role: "assistant",
                content: L10n.t("安全回滚未执行: \(message ?? "后端未返回有效快照")", "Safe rollback not executed: \(message ?? "No valid snapshot returned")"),
                isError: true
              )
            }
          }
        }
      } catch {
        await MainActor.run {
          AgentState.shared.addMessage(
            role: "assistant",
            content: L10n.t("安全回滚请求失败: \(error.localizedDescription)", "Safe rollback request failed: \(error.localizedDescription)"),
            isError: true
          )
        }
      }
    }
  }

  public func cancelTask(sessionId: UUID? = nil) {
    currentTask?.cancel()
    currentTask = nil

    guard let url = URL(string: "\(serverURL)/api/cancel") else { return }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    let sid = sessionId?.uuidString ?? activeSessionId
    if let sid {
      let body: [String: Any] = ["sessionId": sid]
      request.httpBody = try? JSONSerialization.data(withJSONObject: body)
    }

    pendingCancelTask?.cancel()
    pendingCancelTask = Task {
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
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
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
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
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
    guard let sid = AgentState.shared.activeSessionId?.uuidString ?? activeSessionId else { return false }
    guard let url = URL(string: "\(serverURL)/api/session-options") else { return false }
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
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

  /// Persist User Center edits into Claude / Codex local config files.
  @discardableResult
  public func updateAccountConfig(
    agentId: String,
    model: String? = nil,
    effort: String? = nil,
    baseUrl: String? = nil,
    apiKey: String? = nil,
    clearApiKey: Bool = false,
    settings: [String: Any]? = nil,
    setActive: Bool = false
  ) async -> (ok: Bool, message: String?) {
    guard let url = URL(string: "\(serverURL)/api/account/config") else {
      return (false, L10n.t("无效地址", "Invalid URL"))
    }
    var body: [String: Any] = ["agentId": agentId, "setActive": setActive]
    if let model { body["model"] = model }
    if let effort { body["effort"] = effort }
    if let baseUrl { body["baseUrl"] = baseUrl }
    if let apiKey, !apiKey.isEmpty { body["apiKey"] = apiKey }
    if clearApiKey { body["clearApiKey"] = true }
    if let settings, !settings.isEmpty { body["settings"] = settings }

    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    // Local config writes only; discovery refresh happens async after success.
    req.timeoutInterval = 15
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)

    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let http = response as? HTTPURLResponse,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return (false, L10n.t("保存失败", "Save failed"))
      }
      let ok = (json["ok"] as? Bool) ?? (http.statusCode == 200)
      let message = json["message"] as? String
      let updatedEditable = (json["editable"] as? [String: Any]).map { AccountCenterJSONParser.parseEditable($0) }
      let active = json["activeProviderId"] as? String
      if updatedEditable != nil || (active?.isEmpty == false) {
        await MainActor.run {
          if let active, !active.isEmpty {
            AgentState.shared.setActiveProvider(active)
          }
          if let updatedEditable {
            AgentState.shared.applyUpdatedEditable(agentId: agentId, editable: updatedEditable)
          }
        }
      }
      if ok {
        // Don't block "保存中…" on Codex live probes / full discovery (~15–20s).
        Task {
          _ = await self.refreshAccountCenter(force: true)
          _ = await self.refreshDiscoveredAgents(force: true)
        }
      }
      return (ok, message)
    } catch {
      return (false, error.localizedDescription)
    }
  }

  /// Test a custom provider endpoint & API key directly from the User Center editor.
  public func testProviderConnection(
    agentId: String,
    providerId: String? = nil,
    baseUrl: String,
    apiKey: String? = nil,
    apiType: String? = nil,
    model: String? = nil
  ) async -> (ok: Bool, message: String) {
    guard let url = URL(string: "\(serverURL)/api/account/test-provider") else {
      return (false, L10n.t("无效地址", "Invalid URL"))
    }
    var body: [String: Any] = [
      "agentId": agentId,
      "baseUrl": baseUrl,
    ]
    if let providerId, !providerId.isEmpty { body["providerId"] = providerId }
    if let apiKey, !apiKey.isEmpty { body["apiKey"] = apiKey }
    if let apiType, !apiType.isEmpty { body["apiType"] = apiType }
    if let model, !model.isEmpty { body["model"] = model }

    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    req.timeoutInterval = 12
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)

    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let http = response as? HTTPURLResponse,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return (false, L10n.t("测试请求失败", "Connection test failed"))
      }
      let ok = (json["ok"] as? Bool) ?? (http.statusCode == 200)
      let message = (json["message"] as? String) ?? (ok ? L10n.t("连接成功", "Connected") : L10n.t("连接失败", "Connection failed"))
      return (ok, message)
    } catch {
      return (false, error.localizedDescription)
    }
  }

  /// Trigger CLI OAuth login / switch_account / logout (OpenCode/Pi also accept provider + method for /connect).
  @discardableResult
  public func performAccountAction(
    agentId: String,
    action: String,
    provider: String? = nil,
    method: String? = nil
  ) async -> (ok: Bool, message: String?) {
    guard let url = URL(string: "\(serverURL)/api/account/action") else {
      return (false, L10n.t("无效地址", "Invalid URL"))
    }
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    req.timeoutInterval = 30
    var body: [String: Any] = [
      "agentId": agentId,
      "action": action
    ]
    if let provider, !provider.isEmpty {
      body["provider"] = provider
    }
    if let method, !method.isEmpty {
      body["method"] = method
    }
    req.httpBody = try? JSONSerialization.data(withJSONObject: body)

    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let http = response as? HTTPURLResponse,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return (false, L10n.t("操作失败", "Operation failed"))
      }
      let ok = (json["ok"] as? Bool) ?? (http.statusCode == 200)
      let message = json["message"] as? String
      if let bindingRaw = json["binding"] as? [String: Any],
         let updatedBinding = AccountCenterJSONParser.parseBinding(bindingRaw) {
        await MainActor.run {
          AgentState.shared.applyUpdatedBinding(updatedBinding)
        }
        Task {
          _ = await self.refreshAccountCenter(force: false, silent: true)
          if ok {
            _ = await self.refreshDiscoveredAgents(force: true)
          }
        }
      } else {
        _ = await refreshAccountCenter(force: true)
        if ok {
          Task { _ = await self.refreshDiscoveredAgents(force: true) }
        }
      }
      return (ok, message)
    } catch {
      return (false, error.localizedDescription)
    }
  }

  /// Poll background CLI installation progress for a given agent.
  public func fetchInstallStatus(
    agentId: String
  ) async -> (status: String, progress: Double, stage: String, message: String?) {
    let encoded = agentId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? agentId
    guard let url = URL(string: "\(serverURL)/api/account/install-status?agentId=\(encoded)") else {
      return ("error", 0, L10n.t("无效地址", "Invalid URL"), nil)
    }
    var req = URLRequest(url: url)
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    req.timeoutInterval = 5
    do {
      let (data, _) = try await URLSession.shared.data(for: req)
      guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return ("idle", 0, "", nil)
      }
      let status = (json["status"] as? String) ?? "idle"
      let progress = (json["progress"] as? Double) ?? 0
      let stage = (json["stage"] as? String) ?? ""
      let message = json["message"] as? String
      return (status, progress, stage, message)
    } catch {
      return ("idle", 0, "", nil)
    }
  }

  /// Fetch Claude / Codex plan, limits, and local API binding details for the User Center.
  @discardableResult
  public func refreshAccountCenter(force: Bool = false, silent: Bool = false) async -> AccountCenterInfo? {
    let suffix = force ? "?force=true" : ""
    guard let url = URL(string: "\(serverURL)/api/account\(suffix)") else { return nil }
    if !silent {
      await MainActor.run {
        AgentState.shared.isAccountCenterLoading = true
      }
    }
    var req = URLRequest(url: url)
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    req.timeoutInterval = 25.0
    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        if !silent {
          await MainActor.run {
            AgentState.shared.isAccountCenterLoading = false
          }
        }
        return nil
      }
      let info = AccountCenterJSONParser.parse(json)
      await MainActor.run {
        AgentState.shared.applyAccountCenter(info)
      }
      return info
    } catch {
      if !silent {
        await MainActor.run {
          AgentState.shared.isAccountCenterLoading = false
        }
      }
      return nil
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
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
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

  /// Fetches platform-specific skills, plugins, and MCP servers for the `/` command menu.
  public func fetchSlashCatalog(agentId: String, cwd: String?, force: Bool = false) async {
    let cleanAgent = AppConfig.normalizeProviderId(agentId)
    let cleanCwd = cwd?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let alreadyLoaded = await MainActor.run {
      !force
        && AgentState.shared.slashCatalogAgentId == cleanAgent
        && AgentState.shared.slashCatalogCwd == cleanCwd
        && !AgentState.shared.slashCatalogItems.isEmpty
    }
    if alreadyLoaded { return }

    await MainActor.run {
      AgentState.shared.isLoadingSlashCatalog = true
    }

    var comps = URLComponents(string: "\(serverURL)/api/slash-catalog")
    var queryItems = [URLQueryItem(name: "agentId", value: cleanAgent)]
    if !cleanCwd.isEmpty {
      queryItems.append(URLQueryItem(name: "cwd", value: cleanCwd))
    }
    comps?.queryItems = queryItems

    guard let url = comps?.url else {
      await MainActor.run {
        AgentState.shared.isLoadingSlashCatalog = false
      }
      return
    }

    var req = URLRequest(url: url)
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    req.timeoutInterval = 8.0

    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
        await MainActor.run {
          AgentState.shared.isLoadingSlashCatalog = false
        }
        return
      }
      let decoded = try JSONDecoder().decode(SlashCatalogResponse.self, from: data)
      await MainActor.run {
        AgentState.shared.slashCatalogItems = decoded.items
        AgentState.shared.slashCatalogAgentId = cleanAgent
        AgentState.shared.slashCatalogCwd = cleanCwd
        AgentState.shared.isLoadingSlashCatalog = false
      }
    } catch {
      await MainActor.run {
        AgentState.shared.isLoadingSlashCatalog = false
      }
    }
  }

  /// Fetches extension capabilities, installed items, and curated/registry catalog for an agent.
  public func fetchExtensionCatalog(
    agentId: String,
    cwd: String?,
    query: String = "",
    category: String = "all",
    cursor: String? = nil,
    skillPage: Int? = nil,
    pluginPage: Int? = nil
  ) async -> ExtensionCatalogResponse? {
    let cleanAgent = AppConfig.normalizeProviderId(agentId)
    let cleanCwd = cwd?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    var comps = URLComponents(string: "\(serverURL)/api/extensions/catalog")
    var queryItems = [
      URLQueryItem(name: "agentId", value: cleanAgent),
      URLQueryItem(name: "category", value: category),
    ]
    if !cleanCwd.isEmpty {
      queryItems.append(URLQueryItem(name: "cwd", value: cleanCwd))
    }
    let cleanQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if !cleanQuery.isEmpty {
      queryItems.append(URLQueryItem(name: "q", value: cleanQuery))
    }
    if let cursor, !cursor.isEmpty {
      queryItems.append(URLQueryItem(name: "cursor", value: cursor))
    }
    if let skillPage {
      queryItems.append(URLQueryItem(name: "skillPage", value: String(skillPage)))
    }
    if let pluginPage {
      queryItems.append(URLQueryItem(name: "pluginPage", value: String(pluginPage)))
    }
    comps?.queryItems = queryItems
    guard let url = comps?.url else { return nil }

    var req = URLRequest(url: url)
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    req.timeoutInterval = 18.0

    do {
      let (data, response) = try await URLSession.shared.data(for: req)
      guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
        return nil
      }
      return try JSONDecoder().decode(ExtensionCatalogResponse.self, from: data)
    } catch {
      return nil
    }
  }

  /// Installs a Skill, Plugin, or MCP server using the target agent's protocol and format.
  public func installExtension(_ payload: ExtensionInstallRequest) async -> ExtensionActionResponse {
    guard let url = URL(string: "\(serverURL)/api/extensions/install") else {
      return ExtensionActionResponse(ok: false, message: L10n.t("无效的网关地址", "Invalid gateway URL"), item: nil)
    }
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    req.timeoutInterval = 50.0

    do {
      req.httpBody = try JSONEncoder().encode(payload)
      let (data, _) = try await URLSession.shared.data(for: req)
      let decoded = try JSONDecoder().decode(ExtensionActionResponse.self, from: data)
      if decoded.ok {
        await fetchSlashCatalog(agentId: payload.agentId, cwd: payload.cwd, force: true)
      }
      return decoded
    } catch {
      return ExtensionActionResponse(ok: false, message: L10n.t("安装请求失败: \(error.localizedDescription)", "Install request failed: \(error.localizedDescription)"), item: nil)
    }
  }

  /// Uninstalls a Skill, Plugin, or MCP server from the target agent.
  public func uninstallExtension(_ payload: ExtensionUninstallRequest) async -> ExtensionActionResponse {
    guard let url = URL(string: "\(serverURL)/api/extensions/uninstall") else {
      return ExtensionActionResponse(ok: false, message: L10n.t("无效的网关地址", "Invalid gateway URL"), item: nil)
    }
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(L10n.shortCode, forHTTPHeaderField: "X-Mochi-Lang")
    req.timeoutInterval = 35.0

    do {
      req.httpBody = try JSONEncoder().encode(payload)
      let (data, _) = try await URLSession.shared.data(for: req)
      let decoded = try JSONDecoder().decode(ExtensionActionResponse.self, from: data)
      if decoded.ok {
        await fetchSlashCatalog(agentId: payload.agentId, cwd: payload.cwd, force: true)
      }
      return decoded
    } catch {
      return ExtensionActionResponse(ok: false, message: L10n.t("卸载请求失败: \(error.localizedDescription)", "Uninstall request failed: \(error.localizedDescription)"), item: nil)
    }
  }
}
