import SwiftUI
import AppKit

public enum SettingsCategory: String, CaseIterable, Identifiable {
    case engines = "engines"
    case protocols = "protocols"
    case security = "security"
    case workspace = "workspace"
    case appearance = "appearance"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .engines: return "CLI 引擎"
        case .protocols: return "ACP / MCP"
        case .security: return "安全沙箱"
        case .workspace: return "工作区"
        case .appearance: return "外观"
        }
    }

    public var icon: String {
        switch self {
        case .engines: return "terminal.fill"
        case .protocols: return "network"
        case .security: return "shield.lefthalf.filled"
        case .workspace: return "folder.fill"
        case .appearance: return "sparkles"
        }
    }
}

public struct SettingsView: View {
    @ObservedObject var state = AgentState.shared
    @State private var selectedTab: SettingsCategory = .engines

    // Form state
    @State private var activeProviderId: String = "codex"
    @State private var workspacePath: String = NSHomeDirectory()
    @State private var shape: String = "squircle"
    @State private var autoCollapseOnFullScreen: Bool = true
    @State private var autoExpandOnHover: Bool = true

    // Security state
    @State private var securityTier: String = "standard" // standard, strict, yolo

    // Diagnostic state
    @State private var isTestingConnection: Bool = false
    @State private var testResult: String? = nil
    @State private var testSuccess: Bool = false
    @State private var providerRows: [[String: Any]] = []
    @State private var newProfileLabel: String = ""

    private var engineOptions: [PromptModelOption] {
        if !state.discoveredAgents.isEmpty {
            return state.discoveredAgents.map { agent in
                PromptModelOption(
                    id: agent.id,
                    name: agent.name,
                    tag: agent.isProfile ? "Profile" : (agent.isAvailable ? agent.tag : "未安装")
                )
            }
        }
        return AppConfig.builtinProviders
    }

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            // Header Bar
            headerBar
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 6)

            // Category Segmented Bar
            categoryTabBar
                .padding(.horizontal, 14)
                .padding(.bottom, 8)

            Divider()
                .background(Color.white.opacity(0.08))

            // Tab Content
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    switch selectedTab {
                    case .engines:
                        enginesTab
                    case .protocols:
                        protocolsTab
                    case .security:
                        securityTab
                    case .workspace:
                        workspaceTab
                    case .appearance:
                        appearanceTab
                    }
                }
                .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()
                .background(Color.white.opacity(0.08))

            // Footer Bar
            footerBar
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.085, green: 0.088, blue: 0.11))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
        )
        .onAppear {
            activeProviderId = AppConfig.normalizeProviderId(state.config.activeProviderId)
            workspacePath = state.config.workspacePath
            shape = state.config.characterShape
            autoCollapseOnFullScreen = state.config.autoCollapseOnFullScreen
            autoExpandOnHover = state.config.autoExpandOnHover
            refreshProviders()
            Task {
                AgentProcessManager.shared.start()
                _ = await AgentClient.shared.refreshDiscoveredAgents(force: true)
            }
        }
    }

    // MARK: - Header
    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.white.opacity(0.85))

            Text("Notch Agent 控制中心")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.white)

            Text("CONFIG")
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.45))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 3))

            Spacer()

            Button {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                    state.showSettings = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .frame(width: 20, height: 20)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Category Tab Bar
    private var categoryTabBar: some View {
        HStack(spacing: 4) {
            ForEach(SettingsCategory.allCases) { cat in
                Button {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        selectedTab = cat
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: cat.icon)
                            .font(.system(size: 9.5, weight: .medium))
                        Text(cat.label)
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(selectedTab == cat ? Color.white : Color.white.opacity(0.5))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(selectedTab == cat ? Color.white.opacity(0.12) : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    // MARK: - Tab 1: Engines
    private var enginesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("外部 CLI Agent 接入矩阵")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))

            Text("Notch 作为顶部交互壳与调度器，拉起本机已安装的外部 CLI 进程，认证由各 CLI 自行保持。")
                .font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.48))
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 6) {
                ForEach(engineOptions) { provider in
                    let isCurrent = (provider.id == activeProviderId)
                    let available = providerAvailability(provider.id)
                    let discovered = state.discoveredAgents.first(where: { $0.id == provider.id })

                    Button {
                        activeProviderId = provider.id
                        testResult = nil
                    } label: {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(isCurrent ? Color.white : Color.clear)
                                .frame(width: 12, height: 12)
                                .overlay(
                                    Circle()
                                        .strokeBorder(isCurrent ? Color.white : Color.white.opacity(0.35), lineWidth: 1.5)
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(provider.name)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color.white)
                                    Text(provider.tag)
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(Color.white.opacity(0.4))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 3))
                                }

                                Text(providerBinaryPath(for: provider.id, discovered: discovered))
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(Color.white.opacity(0.4))
                                    .lineLimit(1)
                            }

                            Spacer()

                            HStack(spacing: 4) {
                                Circle()
                                    .fill(available ? Color.green : Color.orange)
                                    .frame(width: 5, height: 5)
                                Text(available ? "就绪" : "未安装")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(available ? Color.green.opacity(0.85) : Color.orange.opacity(0.85))
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.white.opacity(0.05), in: Capsule())
                        }
                        .padding(9)
                        .background(isCurrent ? Color.white.opacity(0.10) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(isCurrent ? Color.white.opacity(0.22) : Color.clear, lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            profileEditorSection

            if let result = testResult {
                HStack(spacing: 6) {
                    Image(systemName: testSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(testSuccess ? Color.green : Color.orange)
                    Text(result)
                        .font(.system(size: 10))
                        .foregroundStyle(testSuccess ? Color.green.opacity(0.9) : Color.orange.opacity(0.9))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    // MARK: - Tab 2: Protocols
    private var protocolsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("通信与协议网关 (ACP & MCP)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))

            // ACP Daemon Card
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .foregroundStyle(Color(red: 0.0, green: 0.81, blue: 0.73))
                    Text("Gateway 本地守护进程 (HTTP / SSE / PTY)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text("127.0.0.1:4096")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.4))
                }
                Text("提供进程复用、多租户会话隔离、活动热力图数据提取及微差量输出 (Stream Diff)。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.white.opacity(0.45))
            }
            .padding(10)
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Tab 3: Security
    private var securityTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("安全拦截与执行策略")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))

            VStack(spacing: 6) {
                securityOptionRow(
                    tier: "standard",
                    title: "标准安全模式 (推荐)",
                    desc: "只读文件与信息查询自动放行；终端执行、写入与删除需要人工弹窗审批。",
                    badge: "推荐"
                )
                securityOptionRow(
                    tier: "strict",
                    title: "严苛审查模式",
                    desc: "所有工具调用、网络访问及外部进程唤起均触发审批，适合敏感仓库。",
                    badge: "防泄漏"
                )
                securityOptionRow(
                    tier: "yolo",
                    title: "全自动放行模式 (YOLO)",
                    desc: "自动批准所有 Agent 操作，仅在遇到高危黑名单命令时拦截。",
                    badge: "极速"
                )
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("高危黑名单拦截清单:")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.6))
                Text("rm -rf /  ·  git push --force  ·  sudo  ·  dd of=/dev  ·  mkfs")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.55))
            }
            .padding(8)
            .background(Color.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func securityOptionRow(tier: String, title: String, desc: String, badge: String) -> some View {
        let isSelected = (securityTier == tier)
        return Button {
            securityTier = tier
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(isSelected ? Color.white : Color.clear)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(isSelected ? Color.white : Color.white.opacity(0.3), lineWidth: 1.5))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(badge)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.4))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.white.opacity(0.06), in: Capsule())
                    }
                    Text(desc)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                Spacer()
            }
            .padding(8)
            .background(isSelected ? Color.white.opacity(0.08) : Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 4: Workspace
    private var workspaceTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("工作区与环境变量")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))

            VStack(alignment: .leading, spacing: 4) {
                Text("默认项目根目录 (cwd)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))

                HStack(spacing: 6) {
                    TextField("/Users/…", text: $workspacePath)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5, design: .monospaced))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.1), lineWidth: 0.8))

                    Button {
                        chooseWorkspaceFolder()
                    } label: {
                        Text("选择文件夹...")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("API 密钥由外部 CLI 自主维护：")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
                Text("• Claude Code: ~/.claude.json 或 claude auth login\n• Codex CLI: ~/.codex/config.json\n• OpenCode: ~/.opencode/config.json")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.4))
                    .lineSpacing(2)
            }
            .padding(8)
            .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    // MARK: - Tab 5: Appearance
    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("吉祥物形态与快捷键交互")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))

            VStack(alignment: .leading, spacing: 4) {
                Text("Bloub 核心形态")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))

                Picker("", selection: $shape) {
                    Text("方圆").tag("squircle")
                    Text("六边形").tag("hexagon")
                    Text("蛋形").tag("egg")
                    Text("三角").tag("triangle")
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle(isOn: $autoExpandOnHover) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("悬停刘海时自动平滑展开")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white)
                        Text("鼠标移入顶部刘海区域经 180ms 延时后自动呈现控制岛")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.white.opacity(0.4))
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)

                Toggle(isOn: $autoCollapseOnFullScreen) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("全屏应用激活时自动收起")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white)
                        Text("切换至全屏视频或 IDE 时不遮挡系统菜单栏")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.white.opacity(0.4))
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }

            HStack(spacing: 8) {
                Image(systemName: "command")
                    .foregroundStyle(Color.white.opacity(0.4))
                Text("全局呼出 / 收起快捷键:")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.6))
                Text("⌥ Space (Option + 空格)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.0, green: 0.81, blue: 0.73))
            }
            .padding(8)
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    // MARK: - Footer
    private var footerBar: some View {
        HStack {
            Button {
                runProviderDoctor()
            } label: {
                HStack(spacing: 4) {
                    if isTestingConnection {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "stethoscope")
                            .font(.system(size: 9.5))
                    }
                    Text(isTestingConnection ? "正在检测..." : "测试连接")
                        .font(.system(size: 10, weight: .medium))
                }
                .foregroundStyle(Color.white.opacity(0.85))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isTestingConnection)

            Spacer()

            Button {
                saveSettings()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                    Text("保存配置")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 4.5)
                .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Helpers
    private func chooseWorkspaceFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择工作区"
        if panel.runModal() == .OK, let url = panel.url {
            workspacePath = url.path
        }
    }

    private var profileEditorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Agent Profiles")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))
            Text("基于当前内置 Agent 复制一套独立启动参数（command / args），出现在同一引擎列表中。")
                .font(.system(size: 10))
                .foregroundStyle(Color.white.opacity(0.48))
                .fixedSize(horizontal: false, vertical: true)

            if !state.agentProfiles.isEmpty {
                ForEach(state.agentProfiles) { profile in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.white)
                            Text("base: \(profile.baseAgentId)")
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.4))
                        }
                        Spacer()
                        Button("删除") {
                            deleteProfile(profile.id)
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.red.opacity(0.85))
                        .buttonStyle(.plain)
                    }
                    .padding(8)
                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            HStack(spacing: 8) {
                TextField("新 Profile 名称", text: $newProfileLabel)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .padding(8)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Button("从当前引擎复制") {
                    duplicateCurrentAsProfile()
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.9), in: Capsule())
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 8)
    }

    private func providerAvailability(_ id: String) -> Bool {
        if let agent = state.discoveredAgents.first(where: { $0.id == id }) {
            return agent.isAvailable
        }
        guard let row = providerRows.first(where: {
            ($0["id"] as? String) == id || ($0["id"] as? String) == AppConfig.normalizeProviderId(id)
        }) else {
            return true
        }
        return (row["available"] as? Bool) ?? true
    }

    private func providerBinaryPath(for id: String, discovered: DiscoveredAgentInfo?) -> String {
        if let discovered {
            let path = discovered.binaryPath.isEmpty ? "未在 PATH 中找到" : discovered.binaryPath
            let ver = discovered.version.isEmpty ? "" : " (\(discovered.version))"
            return path + ver
        }
        if let row = providerRows.first(where: { ($0["id"] as? String) == id }),
           let path = row["path"] as? String, !path.isEmpty {
            let ver = (row["version"] as? String).map { " (\($0))" } ?? ""
            return path + ver
        }
        return "系统 PATH 自动发现"
    }

    private func refreshProviders() {
        Task {
            _ = await AgentClient.shared.refreshDiscoveredAgents()
            guard let url = URL(string: "http://127.0.0.1:4096/api/providers") else { return }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let providers = json["providers"] as? [[String: Any]] {
                    await MainActor.run { self.providerRows = providers }
                }
            } catch {}
        }
    }

    private func duplicateCurrentAsProfile() {
        let baseId = AppConfig.normalizeProviderId(
            state.discoveredAgents.first(where: { $0.id == activeProviderId })?.baseAgentId
                ?? activeProviderId
        )
        let label = newProfileLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = label.isEmpty ? "\(baseId)-profile" : label
        let profileId = "profile-\(baseId)-\(Int(Date().timeIntervalSince1970))"
        let profile = AgentProfileInfo(id: profileId, baseAgentId: baseId, label: finalLabel)
        var next = state.agentProfiles
        next.append(profile)
        state.agentProfiles = next
        activeProviderId = profileId
        newProfileLabel = ""
        persistProfiles(next)
    }

    private func deleteProfile(_ id: String) {
        let next = state.agentProfiles.filter { $0.id != id }
        state.agentProfiles = next
        if activeProviderId == id {
            activeProviderId = AppConfig.normalizeProviderId(state.config.activeProviderId)
            if activeProviderId == id {
                activeProviderId = "codex"
            }
        }
        persistProfiles(next)
    }

    private func persistProfiles(_ profiles: [AgentProfileInfo]) {
        Task {
            guard let url = URL(string: "http://127.0.0.1:4096/api/settings") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let encodedProfiles: [[String: Any]] = profiles.map { p in
                var dict: [String: Any] = [
                    "id": p.id,
                    "baseAgentId": p.baseAgentId,
                    "label": p.label
                ]
                if let command = p.command { dict["command"] = command }
                if let args = p.args { dict["args"] = args }
                if let env = p.env { dict["env"] = env }
                return dict
            }
            let payload: [String: Any] = [
                "activeProviderId": AppConfig.normalizeProviderId(activeProviderId),
                "workspacePath": workspacePath,
                "agentProfiles": encodedProfiles
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
            _ = try? await URLSession.shared.data(for: req)
            _ = await AgentClient.shared.refreshDiscoveredAgents(force: true)
        }
    }

    private func runProviderDoctor() {
        isTestingConnection = true
        testResult = nil
        let id = activeProviderId

        Task {
            AgentProcessManager.shared.start()
            try? await Task.sleep(nanoseconds: 400_000_000)

            guard let url = URL(string: "http://127.0.0.1:4096/api/test-provider") else {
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
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["providerId": id])

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if let httpResp = response as? HTTPURLResponse, httpResp.statusCode == 200,
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let ok = json["ok"] as? Bool ?? false
                    await MainActor.run {
                        self.isTestingConnection = false
                        self.testSuccess = ok
                        if ok {
                            self.testResult = "\(id) 运行正常 — 已连接网关"
                        } else {
                            self.testResult = (json["error"] as? String) ?? "Provider 响应异常"
                        }
                        self.refreshProviders()
                    }
                } else {
                    await MainActor.run {
                        self.isTestingConnection = false
                        self.testSuccess = false
                        self.testResult = "网关未响应，请检查端口 4096"
                    }
                }
            } catch {
                await MainActor.run {
                    self.isTestingConnection = false
                    self.testSuccess = false
                    self.testResult = "连接异常: \(error.localizedDescription)"
                }
            }
        }
    }

    private func saveSettings() {
        state.setActiveProvider(activeProviderId)
        state.config.workspacePath = workspacePath.trimmingCharacters(in: .whitespacesAndNewlines)
        state.config.characterShape = shape
        state.config.autoCollapseOnFullScreen = autoCollapseOnFullScreen
        state.config.autoExpandOnHover = autoExpandOnHover
        state.bloubShape = shape
        state.config.save()

        // Push settings update to gateway
        Task {
            _ = await AgentClient.shared.fetchAndSyncExternalAgentSessions()
            if let url = URL(string: "http://127.0.0.1:4096/api/settings") {
                var req = URLRequest(url: url)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                let encodedProfiles: [[String: Any]] = state.agentProfiles.map { p in
                    var dict: [String: Any] = [
                        "id": p.id,
                        "baseAgentId": p.baseAgentId,
                        "label": p.label
                    ]
                    if let command = p.command { dict["command"] = command }
                    if let args = p.args { dict["args"] = args }
                    if let env = p.env { dict["env"] = env }
                    return dict
                }
                let payload: [String: Any] = [
                    "activeProviderId": AppConfig.normalizeProviderId(activeProviderId),
                    "workspacePath": workspacePath,
                    "characterShape": shape,
                    "autoExpandOnHover": autoExpandOnHover,
                    "autoCollapseOnFullScreen": autoCollapseOnFullScreen,
                    "agentProfiles": encodedProfiles
                ]
                req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
                _ = try? await URLSession.shared.data(for: req)
            }
        }

        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
            state.showSettings = false
        }
    }
}
