import SwiftUI

/// Horizontal-scrolling onboarding carousel rendered in place of the activity heatmap on Home.
/// Top title and bottom hints align directly with the mascot's visual top and bottom edges.
public struct OnboardingGuideView: View {
    public struct Page: Identifiable {
        public let id: Int
        public let title: String
        public let description: String
        public let hints: [(icon: String, text: String)]
        public let showAgentBrands: Bool
        public let showLanguagePicker: Bool
        public let showLaunchAtLogin: Bool
    }

    private struct OnboardingAgentRow: Identifiable {
        let id: String
        let name: String
        let isAvailable: Bool
        let isBound: Bool
        let canLogin: Bool
        let isActive: Bool
    }

    public static let pageCount = 6

    /// Bloub SVG `viewBox` ±130, body `scale: 75`, squircle `n=4.2` normalized so *diagonal* max = 1.15.
    /// Top/bottom sit on the axes, where radius is smaller: 1.15 / 2^(0.5 − 1/4.2) ≈ 0.959.
    /// Inset ratio = (130 − 75×0.959) / 260 ≈ 0.223 — guide title/hints only; mascot layout untouched.
    private static let mascotVisualInsetRatio: CGFloat = (130 - 75 * 1.15 / CGFloat(pow(2.0, 0.5 - 1.0 / 4.2))) / 260

    public let hotkey: String
    @Binding public var currentIndex: Int
    public var onConfigureAgent: ((String) -> Void)?

    @ObservedObject private var state = AgentState.shared
    @ObservedObject private var lifecycle = AppLifecycleManager.shared
    @GestureState private var dragOffset: CGFloat = 0
    @State private var busyAuthAgentId: String? = nil

    public init(
        hotkey: String = "⌥Space",
        currentIndex: Binding<Int>,
        onConfigureAgent: ((String) -> Void)? = nil
    ) {
        self.hotkey = hotkey
        self._currentIndex = currentIndex
        self.onConfigureAgent = onConfigureAgent
    }

    private var agentRows: [OnboardingAgentRow] {
        let activeNorm = AppConfig.normalizeProviderId(state.config.activeProviderId)
        if !state.accountCenter.bindings.isEmpty {
            return state.accountCenter.bindings.map { binding in
                let normId = AppConfig.normalizeProviderId(binding.agentId)
                return OnboardingAgentRow(
                    id: binding.agentId,
                    name: binding.agentName,
                    isAvailable: binding.isAvailable,
                    isBound: binding.isBound,
                    canLogin: binding.editable?.canLogin ?? true,
                    isActive: normId == activeNorm && binding.isAvailable
                )
            }
        }
        if !state.discoveredAgents.isEmpty {
            return state.discoveredAgents.filter { !$0.isProfile }.map { agent in
                let normId = AppConfig.normalizeProviderId(agent.id)
                let isBound = agent.authStatus == "authenticated" || agent.authStatus == "connected"
                let canLogin = !["opencode", "pi"].contains(normId)
                return OnboardingAgentRow(
                    id: agent.id,
                    name: agent.name,
                    isAvailable: agent.isAvailable,
                    isBound: isBound,
                    canLogin: canLogin,
                    isActive: normId == activeNorm && agent.isAvailable
                )
            }
        }
        let defaults: [(String, String, Bool)] = [
            ("codex", "Codex", true),
            ("claude-code", "Claude Code", true),
            ("cursor", "Cursor", true),
            ("antigravity", "Antigravity", true),
            ("opencode", "OpenCode", false)
        ]
        return defaults.map { id, name, canLogin in
            OnboardingAgentRow(
                id: id,
                name: name,
                isAvailable: false,
                isBound: false,
                canLogin: canLogin,
                isActive: false
            )
        }
    }

    private var agentSetupDescription: String {
        let rows = agentRows
        let installedCount = rows.filter(\.isAvailable).count
        let readyCount = rows.filter { $0.isAvailable && $0.isBound }.count
        let activeName = rows.first(where: \.isActive)?.name

        if installedCount == 0 {
            return L10n.t(
                "暂未检测到本地 Agent CLI。点击下方任意图标即可一键安装，或前往用户中心配置 API Key 后开始使用。",
                "No local Agent CLI found. Click an icon below to install or set an API key."
            )
        }
        if readyCount == 0 {
            return L10n.t(
                "已检测到 \(installedCount) 个 CLI，但尚未登录或配置。点击下方图标完成登录，或前往用户中心配置。",
                "\(installedCount) CLI(s) found, not set up yet. Click an icon below to sign in or configure."
            )
        }
        if let activeName, !activeName.isEmpty {
            return L10n.t(
                "已就绪 \(readyCount) 个 Agent（当前：\(activeName)）。点击下方图标可继续安装、登录或切换默认助手。",
                "\(readyCount) Agent(s) ready (\(activeName)). Click an icon below to install or switch."
            )
        }
        return L10n.t(
            "已就绪 \(readyCount) 个 Agent。点击下方图标即可启用或继续安装其他助手。",
            "\(readyCount) Agent(s) ready. Click an icon below to activate or install more."
        )
    }

    private var pages: [Page] {
        [
            Page(
                id: 0,
                title: L10n.t("你好，我是 Mochi", "Hi, I'm Mochi"),
                description: L10n.t(
                    "鼠标悬停顶部刘海，或按下 \(hotkey) 即可随时唤醒我。支持直接把文件或截图拖入刘海发起协作。",
                    "Hover the notch or press \(hotkey) to open. Drop files or screenshots here anytime."
                ),
                hints: [
                    ("cursorarrow.motionlines", L10n.t("悬停唤醒", "Hover")),
                    ("keyboard", L10n.t("\(hotkey) 快捷键", "\(hotkey) Key")),
                    ("arrow.down.doc.fill", L10n.t("拖放文件", "Drop Files"))
                ],
                showAgentBrands: false,
                showLanguagePicker: false,
                showLaunchAtLogin: false
            ),
            Page(
                id: 1,
                title: L10n.t("选择界面语言", "Choose Language"),
                description: L10n.t(
                    "选择你偏好的界面显示语言，切换后会立即应用到所有界面。之后也可随时在通用设置中调整。",
                    "Select your display language. Applies immediately and can be changed in Settings."
                ),
                hints: [],
                showAgentBrands: false,
                showLanguagePicker: true,
                showLaunchAtLogin: false
            ),
            Page(
                id: 2,
                title: L10n.t("开机自启动", "Launch at Login"),
                description: L10n.t(
                    "开启后，每次登录 macOS 时 Mochi 都会自动在后台就绪，悬停刘海或按下 \(hotkey) 即可随时唤醒。",
                    "Start Mochi in the background at macOS login, ready at your notch or \(hotkey)."
                ),
                hints: [],
                showAgentBrands: false,
                showLanguagePicker: false,
                showLaunchAtLogin: true
            ),
            Page(
                id: 3,
                title: L10n.t("安装与配置 Agent", "Set Up Agents"),
                description: agentSetupDescription,
                hints: [],
                showAgentBrands: true,
                showLanguagePicker: false,
                showLaunchAtLogin: false
            ),
            Page(
                id: 4,
                title: L10n.t("任务记录与内置终端", "Tasks & Terminal"),
                description: L10n.t(
                    "顶部导航可切换「主页」「任务」「终端」：随时回看历史对话与子任务进度，或直接在刘海里运行终端命令。",
                    "Use the top tabs to switch between Home, Tasks, and Terminal anytime."
                ),
                hints: [
                    ("house.fill", L10n.t("主页发起", "Home")),
                    ("tray.full.fill", L10n.t("任务记录", "Tasks")),
                    ("apple.terminal.fill", L10n.t("内置终端", "Terminal"))
                ],
                showAgentBrands: false,
                showLanguagePicker: false,
                showLaunchAtLogin: false
            ),
            Page(
                id: 5,
                title: L10n.t("扩展中心与个性化", "Extensions & Account"),
                description: L10n.t(
                    "右上角可管理技能与 MCP 扩展、绑定各 Agent 账号，并自定义工作目录与我的外观。",
                    "Manage skills, MCPs, agent accounts, and workspace settings from the top-right."
                ),
                hints: [
                    ("puzzlepiece.fill", L10n.t("扩展中心", "Extensions")),
                    ("person.crop.circle.fill", L10n.t("用户中心", "User Center"))
                ],
                showAgentBrands: false,
                showLanguagePicker: false,
                showLaunchAtLogin: false
            )
        ]
    }

    private var isFirstPage: Bool { currentIndex == 0 }
    private var isLastPage: Bool { currentIndex >= pages.count - 1 }

    public var body: some View {
        GeometryReader { geo in
            let pageWidth = max(geo.size.width, 1)
            HStack(spacing: 0) {
                ForEach(pages) { page in
                    pageView(page, height: geo.size.height)
                        .frame(width: pageWidth, height: geo.size.height, alignment: .topLeading)
                        .clipped()
                }
            }
            .offset(x: -CGFloat(currentIndex) * pageWidth + dragOffset)
            .animation(.interactiveSpring(response: 0.34, dampingFraction: 0.86), value: currentIndex)
            .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.88), value: dragOffset)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 16)
                    .updating($dragOffset) { value, state, _ in
                        let raw = value.translation.width
                        if (isFirstPage && raw > 0) || (isLastPage && raw < 0) {
                            state = raw * 0.25
                        } else {
                            state = raw
                        }
                    }
                    .onEnded { value in
                        let threshold = min(pageWidth * 0.18, 48)
                        if value.translation.width < -threshold && !isLastPage {
                            currentIndex += 1
                        } else if value.translation.width > threshold && !isFirstPage {
                            currentIndex -= 1
                        }
                    }
            )
        }
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: currentIndex) {
            if currentIndex == 3 && state.accountCenter.bindings.isEmpty {
                _ = await AgentClient.shared.refreshAccountCenter(force: false, silent: true)
            }
        }
    }

    private func pageView(_ page: Page, height: CGFloat) -> some View {
        // Same row height as the Bloub square stage → proportional inset tracks the white body edges.
        let inset = max(0, height) * Self.mascotVisualInsetRatio
        return VStack(alignment: .leading, spacing: 0) {
            Text(page.title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(OpenCodeTheme.textStrong)
                .lineLimit(1)
                .minimumScaleFactor(0.85)

            Spacer(minLength: 4)

            Text(page.description)
                .font(.system(size: 12.5))
                .foregroundStyle(Color.white.opacity(0.68))
                .lineSpacing(3)
                .lineLimit(3)
                .minimumScaleFactor(0.92)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            if page.showLanguagePicker {
                onboardingLanguagePickerRow
            } else if page.showLaunchAtLogin {
                onboardingLaunchAtLoginRow
            } else if page.showAgentBrands {
                HStack(spacing: 8) {
                    ForEach(agentRows) { row in
                        agentBrandActionButton(row)
                    }
                    .animation(.easeOut(duration: 0.16), value: state.config.activeProviderId)

                    Spacer(minLength: 0)

                    Button {
                        let preferredId = agentRows.first(where: \.isActive)?.id
                            ?? agentRows.first?.id
                            ?? ""
                        onConfigureAgent?(preferredId)
                    } label: {
                        HStack(spacing: 5.5) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 11.5, weight: .medium))
                                .symbolRenderingMode(.monochrome)
                                .foregroundStyle(Color.white.opacity(0.58))
                            Text(L10n.t("去配置", "Configure"))
                                .font(OpenCodeTheme.Typography.uiMedium)
                                .foregroundStyle(Color.white.opacity(0.52))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("展开完整 Agent 配置面板", "Open full Agent configuration"))
                }
            } else if !page.hints.isEmpty {
                HStack(spacing: 10) {
                    ForEach(page.hints, id: \.text) { hint in
                        HStack(spacing: 4.5) {
                            Image(systemName: hint.icon)
                                .font(.system(size: 11.5, weight: .medium))
                                .symbolRenderingMode(.monochrome)
                                .foregroundStyle(Color.white.opacity(0.58))
                            Text(hint.text)
                                .font(OpenCodeTheme.Typography.uiMedium)
                                .foregroundStyle(Color.white.opacity(0.52))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                    }
                }
            }
        }
        .padding(.top, inset)
        .padding(.bottom, inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var onboardingLanguagePickerRow: some View {
        let currentLang = AppLanguage.from(state.config.appLanguage)

        return HStack(spacing: 6) {
            ForEach(AppLanguage.allCases) { lang in
                let isSelected = currentLang == lang
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        state.setAppLanguage(lang)
                    }
                } label: {
                    Text(lang.displayName)
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .foregroundStyle(isSelected ? OpenCodeTheme.textStrong : Color.white.opacity(0.58))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(
                            isSelected ? Color.white.opacity(0.12) : Color.white.opacity(0.05),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(
                                    isSelected ? Color.white.opacity(0.34) : Color.clear,
                                    lineWidth: 1
                                )
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private var onboardingLaunchAtLoginRow: some View {
        let launchAtLoginBinding = Binding<Bool>(
            get: { lifecycle.launchAtLoginEnabled },
            set: { newValue in
                _ = lifecycle.setLaunchAtLogin(newValue)
            }
        )

        return HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "power.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(lifecycle.launchAtLoginEnabled ? Color(red: 0.45, green: 0.84, blue: 0.56) : Color.white.opacity(0.55))
                Text(L10n.t("开机自启动", "Launch at Login"))
                    .font(OpenCodeTheme.Typography.uiMedium)
                    .foregroundStyle(Color.white.opacity(0.75))
                    .lineLimit(1)
            }

            Toggle("", isOn: launchAtLoginBinding)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)

            if lifecycle.launchAtLoginRequiresApproval {
                Button {
                    lifecycle.openLoginItemsSettings()
                } label: {
                    Text(L10n.t("需在系统设置允许", "Approve in Settings"))
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color(red: 0.96, green: 0.76, blue: 0.35))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Color(red: 0.96, green: 0.76, blue: 0.35).opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func agentBrandActionButton(_ row: OnboardingAgentRow) -> some View {
        let normId = AppConfig.normalizeProviderId(row.id)
        let installProgress = state.userCenterInstallProgressByAgent[normId]
        let isBusyAuth = busyAuthAgentId == normId

        Button {
            handleAgentIconTap(row)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(row.isActive ? Color.white.opacity(0.12) : Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                row.isActive ? Color.white.opacity(0.34) : Color.clear,
                                lineWidth: 1
                            )
                    )

                AgentBrandIconView(providerId: row.id, size: 19)
                    .opacity(row.isAvailable ? (row.isActive ? 1.0 : 0.62) : 0.32)
            }
            .frame(width: 28, height: 28)
            .overlay(alignment: .bottomTrailing) {
                if let progress = installProgress {
                    CircularInstallProgressRing(progress: progress)
                        .background(Color.black.opacity(0.85), in: Circle())
                        .offset(x: 2, y: 2)
                } else {
                    Circle()
                        .fill(statusDotColor(for: row))
                        .frame(width: 6, height: 6)
                        .overlay(
                            Circle()
                                .stroke(Color.black.opacity(0.85), lineWidth: 1)
                        )
                        .offset(x: 1, y: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusyAuth)
        .help(agentIconTooltip(for: row, installProgress: installProgress))
    }

    private func statusDotColor(for row: OnboardingAgentRow) -> Color {
        if !row.isAvailable {
            return Color.white.opacity(0.28)
        }
        if !row.isBound {
            return Color(red: 0.96, green: 0.72, blue: 0.34)
        }
        return Color(red: 0.45, green: 0.84, blue: 0.56)
    }

    private func agentIconTooltip(for row: OnboardingAgentRow, installProgress: Double?) -> String {
        if let progress = installProgress {
            return L10n.t(
                "\(row.name) 安装中 \(Int((progress * 100).rounded()))%（点击中断）",
                "Installing \(row.name) \(Int((progress * 100).rounded()))% (Click to cancel)"
            )
        }
        if !row.isAvailable {
            return L10n.t("\(row.name) 未安装（点击一键安装）", "\(row.name) not installed (Click to install)")
        }
        if !row.isBound {
            return row.canLogin
                ? L10n.t("\(row.name) 已安装（点击登录）", "\(row.name) installed (Click to sign in)")
                : L10n.t("\(row.name) 已安装（点击配置）", "\(row.name) installed (Click to configure)")
        }
        if row.isActive {
            return L10n.t("\(row.name)（当前使用中）", "\(row.name) (Active)")
        }
        return L10n.t("\(row.name) 已就绪（点击设为当前）", "\(row.name) ready (Click to activate)")
    }

    private func handleAgentIconTap(_ row: OnboardingAgentRow) {
        let normId = AppConfig.normalizeProviderId(row.id)
        if state.userCenterInstallProgressByAgent[normId] != nil {
            state.cancelAgentInstall(agentId: row.id)
            return
        }
        if !row.isAvailable {
            state.startAgentInstall(agentId: row.id, agentName: row.name)
            return
        }
        if !row.isBound {
            if row.canLogin {
                Task { await runLogin(for: row) }
            } else {
                onConfigureAgent?(row.id)
            }
            return
        }
        state.setActiveProvider(row.id)
    }

    @MainActor
    private func runLogin(for row: OnboardingAgentRow) async {
        let normId = AppConfig.normalizeProviderId(row.id)
        busyAuthAgentId = normId
        let result = await AgentClient.shared.performAccountAction(
            agentId: row.id,
            action: "login"
        )
        busyAuthAgentId = nil
        if result.ok && state.accountCenter.activeProviderId.isEmpty {
            state.setActiveProvider(row.id)
        }
    }
}

/// Bottom navigation controls for OnboardingGuideView, placed in the cleared composer slot.
public struct OnboardingFooterControls: View {
    @Binding public var currentIndex: Int
    public let pageCount: Int
    public var onFinish: () -> Void

    private var isFirstPage: Bool { currentIndex == 0 }
    private var isLastPage: Bool { currentIndex >= pageCount - 1 }

    public init(currentIndex: Binding<Int>, pageCount: Int = OnboardingGuideView.pageCount, onFinish: @escaping () -> Void) {
        self._currentIndex = currentIndex
        self.pageCount = pageCount
        self.onFinish = onFinish
    }

    public var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(0..<pageCount, id: \.self) { idx in
                    Button {
                        currentIndex = idx
                    } label: {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(idx == currentIndex ? Color.white.opacity(0.80) : Color.white.opacity(0.18))
                            .frame(width: idx == currentIndex ? 14 : 5, height: 3)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)

            if !isFirstPage {
                Button {
                    currentIndex = max(0, currentIndex - 1)
                } label: {
                    Text(L10n.t("上一步", "Back"))
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .foregroundStyle(Color.white.opacity(0.55))
                        .padding(.horizontal, 6)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Button {
                if isLastPage {
                    onFinish()
                } else {
                    currentIndex = min(pageCount - 1, currentIndex + 1)
                }
            } label: {
                HStack(spacing: 4) {
                    Text(isLastPage ? L10n.t("开始使用", "Get Started") : L10n.t("下一步", "Next"))
                    Image(systemName: isLastPage ? "sparkles" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .font(OpenCodeTheme.Typography.uiSemibold)
                .foregroundStyle(OpenCodeTheme.textStrong)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(
                    Color.white.opacity(0.11),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }
}

/// Short-lived micro-particle convergence overlay played when transitioning from
/// the onboarding guide into the active Home workspace.
public struct HomeParticleMaterializeOverlay: View {
    public let startDate: Date

    private struct Particle {
        let targetXRatio: Double
        let targetYRatio: Double
        let scatterX: Double
        let scatterY: Double
        let delay: Double
        let size: Double
        let isAccent: Bool
    }

    private let particles: [Particle] = {
        var list: [Particle] = []
        // Deterministic pseudo-random layout across header, heatmap, and composer zones.
        for i in 0..<44 {
            let s1 = sin(Double(i) * 12.9898 + 1.23) * 43758.5453
            let r1 = s1 - floor(s1)
            let s2 = sin(Double(i) * 78.233 + 4.56) * 43758.5453
            let r2 = s2 - floor(s2)
            let s3 = sin(Double(i) * 39.425 + 7.89) * 43758.5453
            let r3 = s3 - floor(s3)

            let zone = i % 3
            let tx: Double
            let ty: Double
            let delay: Double
            if zone == 0 {
                // Header tabs / right icons
                tx = (i % 2 == 0) ? (0.04 + r1 * 0.22) : (0.76 + r1 * 0.18)
                ty = 0.04 + r2 * 0.06
                delay = r3 * 0.18
            } else if zone == 1 {
                // Heatmap region (right of mascot)
                tx = 0.38 + r1 * 0.56
                ty = 0.16 + r2 * 0.44
                delay = 0.15 + r3 * 0.23
            } else {
                // Prompt bar region
                tx = 0.06 + r1 * 0.88
                ty = 0.70 + r2 * 0.24
                delay = 0.30 + r3 * 0.22
            }

            let angle = r1 * .pi * 2
            let dist = 24.0 + r2 * 24.0
            list.append(Particle(
                targetXRatio: tx,
                targetYRatio: ty,
                scatterX: cos(angle) * dist,
                scatterY: sin(angle) * dist,
                delay: delay,
                size: 1.6 + r3 * 2.0,
                isAccent: zone == 1 && (i % 4 == 0)
            ))
        }
        return list
    }()

    public init(startDate: Date) {
        self.startDate = startDate
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(startDate))
            Canvas { ctx, size in
                let duration = 1.15
                for p in particles {
                    let localT = (elapsed - p.delay) / duration
                    guard localT >= 0 && localT <= 1 else { continue }
                    // Ease-out cubic convergence toward target position.
                    let eased = 1.0 - pow(1.0 - localT, 3)
                    let x = p.targetXRatio * size.width + p.scatterX * (1.0 - eased)
                    let y = p.targetYRatio * size.height + p.scatterY * (1.0 - eased)
                    let alpha = sin(localT * .pi) * 0.85
                    let radius = p.size * (1.0 - 0.45 * eased)
                    let rect = CGRect(
                        x: x - radius,
                        y: y - radius,
                        width: radius * 2,
                        height: radius * 2
                    )
                    let color = p.isAccent
                        ? Color(red: 0.45, green: 0.84, blue: 0.56).opacity(alpha)
                        : Color.white.opacity(alpha)
                    ctx.fill(Path(ellipseIn: rect), with: .color(color))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
