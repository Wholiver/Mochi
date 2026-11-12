import SwiftUI

public struct SettingsView: View {
    @ObservedObject var state = AgentState.shared
    @State private var baseURL: String = ""
    @State private var apiKey: String = ""
    @State private var model: String = ""
    @State private var customModelsList: [String] = []
    @State private var shape: String = "hexagon"
    @State private var autoCollapseOnFullScreen: Bool = true

    @State private var isTestingConnection: Bool = false
    @State private var testResult: String? = nil
    @State private var testSuccess: Bool = false

    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.85))

                    Text("助手与模型设置")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.white)

                    Text("PREFERENCES")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }

                Spacer()

                Button {
                    withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.8)) {
                        state.showSettings = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(width: 22, height: 22)
                        .background(Color.white.opacity(0.06))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }

            // Quick Provider Presets
            HStack(spacing: 6) {
                Text("快捷预设:")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.5))

                presetButton(name: "OpenAI", url: "https://api.openai.com/v1", model: "gpt-4o")
                presetButton(name: "DeepSeek", url: "https://api.deepseek.com", model: "deepseek-chat")
                presetButton(name: "硅基流动", url: "https://api.siliconflow.cn/v1", model: "deepseek-ai/DeepSeek-V3")
                presetButton(name: "Ollama本地", url: "http://localhost:11434/v1", model: "qwen2.5-coder")
            }
            .padding(.top, 2)

            Divider()
                .background(Color.white.opacity(0.08))

            // Settings Content Grid
            HStack(alignment: .top, spacing: 14) {
                // Left Column: API & Model
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("API Base URL")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.7))
                        TextField("https://api.openai.com/v1", text: $baseURL)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.1), lineWidth: 0.8))
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("API Key (OpenAI / DeepSeek / 硅基 / 本地)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.7))
                        SecureField("sk-...", text: $apiKey)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.05))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.1), lineWidth: 0.8))
                    }
                }

                // Right Column: Model Name & Character Mascot Shape
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("模型名称 (Model Identifier)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.7))
                            Spacer()
                            if !customModelsList.isEmpty {
                                Text("\(customModelsList.count) 个可用模型")
                                    .font(.system(size: 8))
                                    .foregroundStyle(Color.white.opacity(0.35))
                            }
                        }

                        HStack(spacing: 4) {
                            TextField("gpt-4o", text: $model)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.05))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.1), lineWidth: 0.8))

                            Button {
                                let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty {
                                    state.addCustomModel(trimmed)
                                    if !customModelsList.contains(trimmed) {
                                        customModelsList.insert(trimmed, at: 0)
                                    }
                                }
                            } label: {
                                HStack(spacing: 2) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 8, weight: .bold))
                                    Text("添加")
                                        .font(.system(size: 10, weight: .medium))
                                }
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 6)
                                .frame(height: 24)
                                .background(Color.white.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                            .help("添加至常用模型列表")
                        }

                        if !customModelsList.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    ForEach(customModelsList, id: \.self) { m in
                                        HStack(spacing: 3) {
                                            Text(m)
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(m == model ? Color.white : Color.white.opacity(0.65))
                                            Button {
                                                state.removeCustomModel(m)
                                                customModelsList.removeAll(where: { $0 == m })
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 7, weight: .bold))
                                                    .foregroundStyle(Color.white.opacity(0.4))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(m == model ? Color.white.opacity(0.2) : Color.white.opacity(0.06))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4)
                                                .stroke(m == model ? Color.white.opacity(0.3) : Color.clear, lineWidth: 0.8)
                                        )
                                        .onTapGesture {
                                            model = m
                                        }
                                    }
                                }
                                .padding(.vertical, 1)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("吉祥物核心形态")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.7))
                        Picker("", selection: $shape) {
                            Text("方圆").tag("squircle")
                            Text("六边形").tag("hexagon")
                            Text("三角").tag("triangle")
                            Text("蛋形").tag("egg")
                        }
                        .pickerStyle(.segmented)
                        .controlSize(.small)
                    }

                    Toggle(isOn: $autoCollapseOnFullScreen) {
                        Text("全屏应用时自动收起")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.8))
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .padding(.top, 2)
                }
            }

            if let result = testResult {
                HStack(spacing: 6) {
                    Image(systemName: testSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(testSuccess ? Color.green : Color.orange)
                    Text(result)
                        .font(.system(size: 10))
                        .foregroundStyle(testSuccess ? Color.green.opacity(0.9) : Color.orange.opacity(0.9))
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            Spacer(minLength: 0)

            // Footer
            HStack {
                Button {
                    runConnectionTest()
                } label: {
                    HStack(spacing: 4) {
                        if isTestingConnection {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10))
                        }
                        Text(isTestingConnection ? "测试中..." : "测试连接")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(Color.white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isTestingConnection)

                Spacer()

                Button {
                    let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
                    state.config.llmBaseURL = baseURL
                    state.config.llmApiKey = apiKey
                    state.config.llmModel = trimmedModel
                    state.config.characterShape = shape
                    state.config.autoCollapseOnFullScreen = autoCollapseOnFullScreen
                    state.bloubShape = shape
                    if !trimmedModel.isEmpty {
                        state.addCustomModel(trimmedModel)
                    }
                    state.config.save()
                    withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.8)) {
                        state.showSettings = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                        Text("保存配置")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Color.white)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.08, green: 0.085, blue: 0.11))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
        )
        .onAppear {
            baseURL = state.config.llmBaseURL
            apiKey = state.config.llmApiKey
            model = state.config.llmModel
            shape = state.config.characterShape
            autoCollapseOnFullScreen = state.config.autoCollapseOnFullScreen
            customModelsList = state.config.customModels
            let current = model.trimmingCharacters(in: .whitespacesAndNewlines)
            if !current.isEmpty && !customModelsList.contains(current) {
                customModelsList.insert(current, at: 0)
            }
        }
    }

    private func presetButton(name: String, url: String, model: String) -> some View {
        Button {
            self.baseURL = url
            self.model = model
            self.testResult = nil
            let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !customModelsList.contains(trimmed) {
                customModelsList.insert(trimmed, at: 0)
            }
        } label: {
            Text(name)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.8))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
    }

    private func runConnectionTest() {
        isTestingConnection = true
        testResult = nil

        let testURL = baseURL
        let testKey = apiKey
        let testModel = model

        Task {
            guard let url = URL(string: "http://127.0.0.1:4096/api/test-model") else {
                await MainActor.run {
                    self.isTestingConnection = false
                    self.testSuccess = false
                    self.testResult = "服务 URL 解析错误"
                }
                return
            }

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 12

            let body: [String: Any] = [
                "baseURL": testURL,
                "apiKey": testKey,
                "model": testModel
            ]
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let ok = json["ok"] as? Bool ?? false
                    await MainActor.run {
                        self.isTestingConnection = false
                        self.testSuccess = ok
                        if ok {
                            self.testResult = "连接成功！模型 (\(testModel)) 正常响应"
                        } else {
                            let err = json["error"] as? String ?? "测试未通过"
                            self.testResult = err
                        }
                    }
                } else {
                    await MainActor.run {
                        self.isTestingConnection = false
                        self.testSuccess = false
                        self.testResult = "服务未正常响应，请确认后端进程已启动"
                    }
                }
            } catch {
                await MainActor.run {
                    self.isTestingConnection = false
                    self.testSuccess = false
                    self.testResult = "连接失败: \(error.localizedDescription)"
                }
            }
        }
    }
}
