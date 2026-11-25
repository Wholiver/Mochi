import SwiftUI

/// Dedicated General Settings view opened from the gear icon to the right of UserCenterHeaderButton.
struct GeneralSettingsView: View {
    private static let configRowHeight: CGFloat = 42

    @ObservedObject private var state = AgentState.shared
    @ObservedObject private var lifecycle = AppLifecycleManager.shared
    @ObservedObject private var updateManager = AppUpdateManager.shared
    @State private var isLanguagePickerOpen: Bool = false
    @State private var languageAnchorRect: CGRect = .zero
    @State private var activeHelpTip: UserCenterView.UserCenterHelpTipState? = nil
    @State private var statusMessage: String? = nil

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    generalSection

                    if let statusMessage, !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(OpenCodeTheme.Typography.micro)
                            .foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.56))
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.top, 10)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .coordinateSpace(name: "userCenterSpace")
        .overlay {
            if isLanguagePickerOpen {
                languagePickerOverlay
                    .transition(.opacity)
            } else if let tip = activeHelpTip {
                helpTipOverlay(tip)
                    .transition(.opacity)
            }
        }
        .padding(.top, 2)
        .onAppear {
            lifecycle.refreshLaunchAtLoginStatus()
        }
        .onChange(of: state.showGeneralSettings) { open in
            if open {
                lifecycle.refreshLaunchAtLoginStatus()
                statusMessage = nil
            } else {
                isLanguagePickerOpen = false
                activeHelpTip = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            lifecycle.refreshLaunchAtLoginStatus()
        }
    }

    private var generalSection: some View {
        let currentLang = AppLanguage.from(state.config.appLanguage)
        let launchAtLoginBinding = Binding<Bool>(
            get: { lifecycle.launchAtLoginEnabled },
            set: { newValue in
                statusMessage = lifecycle.setLaunchAtLogin(newValue)
            }
        )
        let autoCheckUpdatesBinding = Binding<Bool>(
            get: { state.config.autoCheckForUpdates },
            set: { newValue in
                state.config.autoCheckForUpdates = newValue
                state.config.save()
            }
        )

        return VStack(alignment: .leading, spacing: 6) {
            Text(L10n.t("通用", "General"))
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.45))
                .padding(.horizontal, 2)

            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    settingLabel(
                        L10n.t("界面语言", "Language"),
                        help: L10n.t("切换 Mochi 界面显示语言（支持跟随系统、简体中文与英文）", "Switch Mochi UI display language (Follow System, Simplified Chinese, or English)")
                    )
                    Spacer(minLength: 8)
                    AnchoredSelectCapsule(
                        pickerId: "general:language",
                        label: currentLang.displayName,
                        isOpen: isLanguagePickerOpen
                    ) { anchorRect in
                        languageAnchorRect = anchorRect
                        withAnimation(.easeOut(duration: 0.14)) {
                            activeHelpTip = nil
                            isLanguagePickerOpen.toggle()
                        }
                    }
                }
                .frame(height: Self.configRowHeight)

                rowDivider()

                HStack(spacing: 10) {
                    settingLabel(
                        L10n.t("开机自启动", "Launch at Login"),
                        help: L10n.t("登录 macOS 时自动在后台启动 Mochi", "Automatically launch Mochi in the background when logging in to macOS")
                    )
                    Spacer(minLength: 8)
                    if lifecycle.launchAtLoginRequiresApproval {
                        Button {
                            lifecycle.openLoginItemsSettings()
                        } label: {
                            Text(L10n.t("需在系统设置允许", "Approve in Settings"))
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color(red: 0.96, green: 0.76, blue: 0.35))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 7)
                                .frame(height: 20)
                                .background(Color(red: 0.96, green: 0.76, blue: 0.35).opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }
                    Toggle("", isOn: launchAtLoginBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .frame(height: Self.configRowHeight)

                rowDivider()

                HStack(spacing: 10) {
                    settingLabel(
                        L10n.t("自动检查更新", "Auto-check Updates"),
                        help: L10n.t("启动时及每隔 4 小时自动检测 GitHub / Gitee 仓库中的版本更新", "Automatically check for updates in GitHub / Gitee on launch and every 4 hours")
                    )
                    Spacer(minLength: 8)
                    Toggle("", isOn: autoCheckUpdatesBinding)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
                .frame(height: Self.configRowHeight)

                rowDivider()

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(L10n.t("软件版本", "Version"))
                                .font(OpenCodeTheme.Typography.ui)
                                .foregroundStyle(Color.white.opacity(0.68))
                            Text("v\(updateManager.currentAppVersion)")
                                .font(OpenCodeTheme.Typography.microSemibold)
                                .foregroundStyle(Color.white.opacity(0.85))
                        }
                        if let subtitle = updateStatusText {
                            Text(subtitle)
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(updateStatusColor)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if updateManager.availableUpdate != nil {
                        Button {
                            updateManager.openDownloadPage()
                        } label: {
                            Text(L10n.t("去更新", "Update"))
                                .font(OpenCodeTheme.Typography.microSemibold)
                                .foregroundStyle(Color.black)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(Color(red: 0.52, green: 0.72, blue: 1.0), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                    }
                    Button {
                        Task {
                            await updateManager.checkForUpdates(manual: true)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if updateManager.isChecking {
                                ProgressView().controlSize(.mini)
                            }
                            Text(updateManager.isChecking ? L10n.t("检查中…", "Checking…") : L10n.t("检查更新", "Check"))
                                .font(OpenCodeTheme.Typography.microSemibold)
                                .foregroundStyle(Color.white.opacity(0.85))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(Color.white.opacity(0.09), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(updateManager.isChecking)
                }
                .padding(.vertical, 8)

                rowDivider()

                HStack(spacing: 8) {
                    Button {
                        lifecycle.restartApp()
                    } label: {
                        HStack(spacing: 5) {
                            if lifecycle.isTerminating {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            Text(lifecycle.isTerminating ? L10n.t("正在退出进程…", "Stopping…") : L10n.t("重启软件", "Restart App"))
                                .font(OpenCodeTheme.Typography.uiSemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(Color.white.opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(lifecycle.isTerminating)

                    Button {
                        lifecycle.quitApp()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "power")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(L10n.t("退出软件", "Quit App"))
                                .font(OpenCodeTheme.Typography.uiSemibold)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        .foregroundStyle(Color(red: 0.98, green: 0.52, blue: 0.50))
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(Color(red: 0.95, green: 0.42, blue: 0.40).opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(lifecycle.isTerminating)
                }
                .padding(.vertical, 8)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private var updateStatusText: String? {
        switch updateManager.status {
        case .idle:
            return nil
        case .checking:
            return L10n.t("正在检查更新…", "Checking for updates…")
        case .upToDate(_, let source, _):
            let mirror = source == .gitee ? "Gitee" : "GitHub"
            return L10n.t("已是最新版本（\(mirror)）", "Up to date (\(mirror))")
        case .updateAvailable(let info):
            return L10n.t("发现新版本 v\(info.latestVersion)", "New version v\(info.latestVersion) available")
        case .failed(let message):
            return L10n.t("检查失败：\(message)", "Check failed: \(message)")
        }
    }

    private var updateStatusColor: Color {
        switch updateManager.status {
        case .updateAvailable:
            return Color(red: 0.52, green: 0.72, blue: 1.0)
        case .upToDate:
            return Color(red: 0.42, green: 0.85, blue: 0.58)
        case .failed:
            return Color(red: 0.96, green: 0.62, blue: 0.56)
        case .idle, .checking:
            return Color.white.opacity(0.45)
        }
    }

    private func settingLabel(_ text: String, help helpText: String? = nil) -> some View {
        HStack(spacing: 5) {
            Text(text)
                .font(OpenCodeTheme.Typography.ui)
                .foregroundStyle(Color.white.opacity(0.68))
                .lineLimit(1)
            if let helpText, !helpText.isEmpty {
                InfoHelpBadgeView(text: helpText, activeHelpTip: $activeHelpTip)
            }
        }
    }

    private func rowDivider() -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 1)
    }

    private var languagePickerOverlay: some View {
        let currentLang = AppLanguage.from(state.config.appLanguage)
        let options = AppLanguage.allCases.map { lang in
            AgentModeOption(id: lang.rawValue, label: lang.displayName)
        }
        return GeometryReader { geo in
            let panelWidth: CGFloat = 240
            let estimatedHeight: CGFloat = min(CGFloat(options.count) * 32 + 14, 228)
            let openAbove = (languageAnchorRect.maxY + 6 + estimatedHeight > geo.size.height - 8)
                && (languageAnchorRect.minY - 6 - estimatedHeight >= 8)
            let centerX = min(
                max(12 + panelWidth / 2, languageAnchorRect.maxX - panelWidth / 2),
                geo.size.width - 12 - panelWidth / 2
            )
            let centerY = openAbove
                ? max(8 + estimatedHeight / 2, languageAnchorRect.minY - 6 - estimatedHeight / 2)
                : min(geo.size.height - 8 - estimatedHeight / 2, languageAnchorRect.maxY + 6 + estimatedHeight / 2)

            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.001)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.14)) {
                            isLanguagePickerOpen = false
                        }
                    }

                AgentOptionSubmenuPanel(
                    options: options,
                    selectedId: currentLang.rawValue,
                    iconForId: { _ in "globe" },
                    notifyRightSubmenuHover: false,
                    panelWidth: panelWidth
                ) { option in
                    state.setAppLanguage(AppLanguage.from(option.id))
                    withAnimation(.easeOut(duration: 0.14)) {
                        isLanguagePickerOpen = false
                    }
                }
                .position(x: centerX, y: centerY)
            }
        }
    }

    private func helpTipOverlay(_ tip: UserCenterView.UserCenterHelpTipState) -> some View {
        GeometryReader { geo in
            let tipWidth: CGFloat = min(236, max(160, geo.size.width - 28))
            let showBelow = tip.anchorRect.minY < 62
            let centerX = min(
                max(14 + tipWidth / 2, tip.anchorRect.midX),
                geo.size.width - 14 - tipWidth / 2
            )
            let tipY = showBelow
                ? min(geo.size.height - 24, tip.anchorRect.maxY + 20)
                : max(24, tip.anchorRect.minY - 20)

            Text(tip.text)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(Color.white.opacity(0.90))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(width: tipWidth, alignment: .leading)
                .background(
                    Color(red: 0.08, green: 0.08, blue: 0.09),
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(0.55), radius: 12, y: 4)
                .position(x: centerX, y: tipY)
                .allowsHitTesting(false)
        }
    }
}

/// Compact header trigger placed to the right of UserCenterHeaderButton.
struct GeneralSettingsHeaderButton: View {
    @ObservedObject private var state = AgentState.shared
    @ObservedObject private var updateManager = AppUpdateManager.shared

    var body: some View {
        Button {
            state.toggleGeneralSettings()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(state.showGeneralSettings ? Color.white : Color.white.opacity(0.82))
                    .frame(width: 30, height: 30)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(state.showGeneralSettings ? 0.14 : 0.0))
                    )
                    .contentShape(Rectangle())

                if updateManager.availableUpdate != nil {
                    Circle()
                        .fill(Color(red: 0.52, green: 0.72, blue: 1.0))
                        .frame(width: 6, height: 6)
                        .offset(x: -5, y: 5)
                }
            }
        }
        .buttonStyle(.plain)
        .help(state.showGeneralSettings ? L10n.t("关闭通用设置", "Close General Settings") : L10n.t("通用设置", "General Settings"))
    }
}
