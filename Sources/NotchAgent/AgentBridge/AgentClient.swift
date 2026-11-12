import Foundation
import AppKit

@MainActor
public final class AgentClient: NSObject, ObservableObject {
  public static let shared = AgentClient()

  private let serverURL = "http://127.0.0.1:4096"
  private var currentTask: Task<Void, Never>?
  private var activeSessionId: String?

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

    let targetModel = model ?? state.config.llmModel
    let configCopy = [
      "llmBaseURL": state.config.llmBaseURL,
      "llmApiKey": state.config.llmApiKey,
      "llmModel": targetModel
    ]

    currentTask?.cancel()
    currentTask = Task {
      await self.streamChat(
        prompt: agentPrompt,
        sessionUUID: sessionUUID,
        sessionId: sid,
        images: imagePayloads,
        attachments: attachmentPayloads,
        config: configCopy
      )
    }
  }

  private func streamChat(
    prompt: String,
    sessionUUID: UUID,
    sessionId: String,
    images: [[String: String]],
    attachments: [[String: Any]] = [],
    config: [String: String]
  ) async {
    guard let url = URL(string: "\(serverURL)/api/chat") else { return }

    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = 300

    let body: [String: Any] = [
      "prompt": prompt,
      "sessionId": sessionId,
      "images": images,
      "attachments": attachments,
      "config": config
    ]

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

    case "narrate":
      if let delta = event["content"] as? String, !delta.isEmpty {
        state.currentNarration += delta
        state.appendStreamingAssistantMessage(
          sessionId: sessionUUID,
          delta: delta,
          isNarration: true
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
      state.upsertToolTask(callId: callId, tool: tool, command: commandSummary)
      state.setBloubState("orbit")

    case "tool_result":
      let callId = (event["callId"] as? String) ?? ""
      let result = (event["result"] as? String) ?? ""
      let isError = (event["isError"] as? Bool) ?? false
      state.finishToolTask(callId: callId, result: result, isError: isError)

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

    case "done":
      state.finishThinking(sessionId: sessionUUID)
      state.currentNarration = ""
      state.setBloubState("wink")
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
        state.setBloubState("idle")
      }

    case "error":
      let message = (event["message"] as? String) ?? "未知错误"
      state.finishThinking(sessionId: sessionUUID)
      state.addMessage(role: "assistant", content: "执行失败: \(message)", isError: true)
      state.setBloubState("exclaim")

    default:
      break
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
    Task {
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
}
