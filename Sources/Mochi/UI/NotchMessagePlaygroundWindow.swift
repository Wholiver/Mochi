import AppKit
import SwiftUI

/// Floating playground window for previewing collapsed-notch messages ("刘海消息")
/// without keeping the main notch expanded, styled with OpenCodeTheme tokens.
@MainActor
public final class NotchMessagePlaygroundController {
    public static let shared = NotchMessagePlaygroundController()

    private var window: NSWindow?

    private init() {}

    public func show() {
        AgentState.shared.isExpanded = false

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = NotchMessagePlaygroundView(onClose: { [weak self] in
            self?.close()
        })
        let hosting = NSHostingController(rootView: contentView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = L10n.t("Mochi · 刘海消息测试空间", "Mochi · Notch Message Playground")
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.backgroundColor = NSColor(red: 0.1216, green: 0.1216, blue: 0.1216, alpha: 0.98) // OpenCodeTheme.backgroundBase #1f1f1f
        win.level = .floating
        win.isReleasedWhenClosed = false
        win.contentViewController = hosting

        if let screen = NSScreen.notchScreen ?? NSScreen.main {
            let sf = screen.visibleFrame
            let x = sf.midX - 260
            let y = sf.maxY - 680
            win.setFrameOrigin(NSPoint(x: x, y: max(sf.minY + 20, y)))
        } else {
            win.center()
        }

        self.window = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func close() {
        window?.close()
    }
}

private struct NotchMessagePlaygroundView: View {
    @ObservedObject private var state = AgentState.shared
    let onClose: () -> Void

    @State private var customBadge: String = L10n.t("消息", "Message")
    @State private var customTone: NotchBannerMessage.Tone = .neutral
    @State private var customText: String = L10n.t("已完成 NotchView.swift 与 AgentClient.swift 的重构", "Refactored NotchView.swift and AgentClient.swift")
    @State private var customIncludePrimary: Bool = true
    @State private var customIncludeSecondary: Bool = false
    @State private var customPrimaryTitle: String = L10n.t("查看", "View")
    @State private var customSecondaryTitle: String = L10n.t("忽略", "Dismiss")
    @State private var customPersistent: Bool = false
    @State private var lastEventLog: String = L10n.t("点击下方任意场景，观察顶部刘海变化（有消息时悬停不会误展开）", "Click any scenario below to preview notch banners (hover won't auto-expand while active)")
    @State private var isAutoCycling: Bool = false
    @State private var cycleTask: Task<Void, Never>? = nil

    private let successAccent = Color(red: 0.42, green: 0.85, blue: 0.58)
    private let warningAccent = Color(red: 1.0, green: 0.76, blue: 0.2)
    private let dangerAccent = Color(red: 0.96, green: 0.45, blue: 0.47)
    private let neutralAccent = Color(red: 0.52, green: 0.72, blue: 1.0)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerBar
            telemetryCard

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    sectionHeader(L10n.t("Level 1 · 优先横向拓宽（单行，不加高）", "Level 1 · Widen Horizontally (Single Row)"))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        scenarioButton(
                            title: L10n.t("终端短完成", "Terminal Done (Short)"),
                            subtitle: L10n.t("终端 · npm 完成", "Terminal · npm done"),
                            tint: successAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .terminalDone,
                                    tone: .success,
                                    badge: L10n.t("终端", "Terminal"),
                                    text: L10n.t("npm 完成", "npm done"),
                                    autoDismissAfter: 5.0,
                                    onBodyTap: { log(L10n.t("点击了【终端短完成】消息体", "Tapped [Terminal Done] banner")) }
                                ),
                                logText: L10n.t("Level 1 · 终端短完成", "Level 1 · Terminal Done (Short)")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("Agent 运行中", "Agent Running"),
                            subtitle: L10n.t("运行中 · Bash: swift test", "Running · Bash: swift test"),
                            tint: neutralAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .running,
                                    tone: .neutral,
                                    badge: L10n.t("运行中", "Running"),
                                    text: "Bash: swift test",
                                    autoDismissAfter: 6.0,
                                    onBodyTap: { log(L10n.t("点击了【Agent 运行中】消息体", "Tapped [Agent Running] banner")) }
                                ),
                                logText: L10n.t("Level 1 · Agent 运行中", "Level 1 · Agent Running")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("排队任务进度", "Queued Progress"),
                            subtitle: L10n.t("队列 · 2/4 执行中", "Queue · 2/4 running"),
                            tint: neutralAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .running,
                                    tone: .neutral,
                                    badge: L10n.t("队列", "Queue"),
                                    text: L10n.t("2/4 执行中", "2/4 running"),
                                    autoDismissAfter: 5.0,
                                    onBodyTap: { log(L10n.t("点击了【排队进度】消息体", "Tapped [Queued Progress] banner")) }
                                ),
                                logText: L10n.t("Level 1 · 排队任务进度", "Level 1 · Queued Progress")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("CLI 安装进度", "CLI Install Progress"),
                            subtitle: L10n.t("安装 · Claude 68%", "Install · Claude 68%"),
                            tint: neutralAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .info,
                                    tone: .neutral,
                                    badge: L10n.t("安装", "Install"),
                                    text: "Claude 68%",
                                    autoDismissAfter: 5.0,
                                    onBodyTap: { log(L10n.t("点击了【CLI 安装】消息体", "Tapped [CLI Install] banner")) }
                                ),
                                logText: L10n.t("Level 1 · CLI 安装进度", "Level 1 · CLI Install Progress")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("文件拖入附加", "Files Attached"),
                            subtitle: L10n.t("附件 · 已添加 2 文件", "Files · 2 attached"),
                            tint: successAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .info,
                                    tone: .success,
                                    badge: L10n.t("附件", "Files"),
                                    text: L10n.t("已添加 2 文件", "2 files attached"),
                                    autoDismissAfter: 3.5,
                                    onBodyTap: { log(L10n.t("点击了【文件附加】消息体", "Tapped [Files Attached] banner")) }
                                ),
                                logText: L10n.t("Level 1 · 文件拖入反馈", "Level 1 · Files Attached")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("检查点回滚完成", "Checkpoint Reverted"),
                            subtitle: L10n.t("回滚 · 已恢复 3 文件", "Revert · 3 files restored"),
                            tint: successAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .info,
                                    tone: .success,
                                    badge: L10n.t("回滚", "Revert"),
                                    text: L10n.t("已恢复 3 文件", "3 files restored"),
                                    autoDismissAfter: 4.0,
                                    onBodyTap: { log(L10n.t("点击了【检查点回滚】消息体", "Tapped [Checkpoint Reverted] banner")) }
                                ),
                                logText: L10n.t("Level 1 · 检查点回滚完成", "Level 1 · Checkpoint Reverted")
                            )
                        }
                    }

                    sectionHeader(L10n.t("Level 2 · 拓宽 + 下托 1 行（长文案 / 收起态快捷操作）", "Level 2 · Widen + Drop 1 Row (Long Text / Quick Actions)"))
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        scenarioButton(
                            title: L10n.t("安全确认（双按钮）", "Safety Confirm (2 Buttons)"),
                            subtitle: L10n.t("常驻 · 允许 / 拒绝", "Pinned · Allow / Deny"),
                            tint: warningAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .confirm,
                                    tone: .warning,
                                    badge: L10n.t("确认", "Confirm"),
                                    text: "git push origin master --force",
                                    primaryActionTitle: L10n.t("允许", "Allow"),
                                    secondaryActionTitle: L10n.t("拒绝", "Deny"),
                                    autoDismissAfter: nil,
                                    onPrimaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：用户点击了【允许】", "Action: clicked [Allow]"))
                                    },
                                    onSecondaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：用户点击了【拒绝】", "Action: clicked [Deny]"))
                                    },
                                    onBodyTap: { log(L10n.t("回调：点击了安全确认消息体", "Action: tapped confirm banner")) }
                                ),
                                logText: L10n.t("Level 2 · 安全确认（可直接在收起态点 允许/拒绝）", "Level 2 · Safety Confirm (Allow/Deny directly)")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("高危删除确认", "High-Risk Delete Confirm"),
                            subtitle: L10n.t("常驻 · 删除 / 取消", "Pinned · Delete / Cancel"),
                            tint: dangerAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .confirm,
                                    tone: .danger,
                                    badge: L10n.t("高危", "Danger"),
                                    text: "rm -rf ./dist && rm -rf ./build/Mochi.app",
                                    primaryActionTitle: L10n.t("删除", "Delete"),
                                    secondaryActionTitle: L10n.t("取消", "Cancel"),
                                    autoDismissAfter: nil,
                                    onPrimaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：用户点击了【删除】", "Action: clicked [Delete]"))
                                    },
                                    onSecondaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：用户点击了【取消】", "Action: clicked [Cancel]"))
                                    }
                                ),
                                logText: L10n.t("Level 2 · 高危删除确认", "Level 2 · High-Risk Delete Confirm")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("子 Agent 提问审批", "Subagent Question"),
                            subtitle: L10n.t("常驻 · 去处理 / 稍后", "Pinned · Review / Later"),
                            tint: warningAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .confirm,
                                    tone: .warning,
                                    badge: L10n.t("提问", "Ask"),
                                    text: L10n.t("Explore 子 Agent 有 2 个架构问题需要你选择", "Explore subagent has 2 architecture questions for you"),
                                    primaryActionTitle: L10n.t("去处理", "Review"),
                                    secondaryActionTitle: L10n.t("稍后", "Later"),
                                    autoDismissAfter: nil,
                                    onPrimaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：点击了【去处理】", "Action: clicked [Review]"))
                                    },
                                    onSecondaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：点击了【稍后】", "Action: clicked [Later]"))
                                    }
                                ),
                                logText: L10n.t("Level 2 · 子 Agent 提问审批", "Level 2 · Subagent Question")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("Agent 长摘要完成", "Agent Long Summary"),
                            subtitle: L10n.t("5s · 查看", "5s · View"),
                            tint: successAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .agentDone,
                                    tone: .success,
                                    badge: L10n.t("完成", "Done"),
                                    text: L10n.t("已完成 4 个文件的代码重构与 21 项单元测试验证", "Refactored 4 files and verified 21 unit tests"),
                                    primaryActionTitle: L10n.t("查看", "View"),
                                    autoDismissAfter: 5.0,
                                    onPrimaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：点击了【查看】", "Action: clicked [View]"))
                                    },
                                    onBodyTap: { log(L10n.t("回调：点击了 Agent 完成消息体", "Action: tapped Agent Done banner")) }
                                ),
                                logText: L10n.t("Level 2 · Agent 长摘要完成", "Level 2 · Agent Long Summary")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("终端长命令完成", "Terminal Long Command"),
                            subtitle: L10n.t("5s · 打开终端", "5s · Open Terminal"),
                            tint: successAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .terminalDone,
                                    tone: .success,
                                    badge: L10n.t("终端", "Terminal"),
                                    text: L10n.t("前端构建 · vite build --mode production 已完成 (3.2s)", "Frontend Build · vite build --mode production finished (3.2s)"),
                                    primaryActionTitle: L10n.t("打开终端", "Terminal"),
                                    autoDismissAfter: 5.0,
                                    onPrimaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：点击了【打开终端】", "Action: clicked [Terminal]"))
                                    }
                                ),
                                logText: L10n.t("Level 2 · 终端长命令完成", "Level 2 · Terminal Long Command")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("构建失败告警", "Build Failure Alert"),
                            subtitle: L10n.t("6s · 查看错误", "6s · View Error"),
                            tint: dangerAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .error,
                                    tone: .danger,
                                    badge: L10n.t("失败", "Failed"),
                                    text: L10n.t("构建失败：NotchView.swift 存在 2 个编译错误", "Build failed: 2 compile errors in NotchView.swift"),
                                    primaryActionTitle: L10n.t("查看错误", "View Error"),
                                    autoDismissAfter: 6.0,
                                    onPrimaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：点击了【查看错误】", "Action: clicked [View Error]"))
                                    }
                                ),
                                logText: L10n.t("Level 2 · 构建失败告警", "Level 2 · Build Failure Alert")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("网关断连提醒", "Gateway Disconnected"),
                            subtitle: L10n.t("常驻 · 重连 / 忽略", "Pinned · Reconnect / Dismiss"),
                            tint: dangerAccent
                        ) {
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .error,
                                    tone: .danger,
                                    badge: L10n.t("断连", "Offline"),
                                    text: L10n.t("Mochi Gateway (4096) 连接已断开", "Mochi Gateway (4096) disconnected"),
                                    primaryActionTitle: L10n.t("重连", "Reconnect"),
                                    secondaryActionTitle: L10n.t("忽略", "Dismiss"),
                                    autoDismissAfter: nil,
                                    onPrimaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：点击了【重连】", "Action: clicked [Reconnect]"))
                                    },
                                    onSecondaryAction: {
                                        state.dismissNotchMessage()
                                        log(L10n.t("回调：点击了【忽略】", "Action: clicked [Dismiss]"))
                                    }
                                ),
                                logText: L10n.t("Level 2 · 网关断连提醒", "Level 2 · Gateway Disconnected")
                            )
                        }

                        scenarioButton(
                            title: L10n.t("联动 · 系统通知+刘海", "Sync · System + Notch"),
                            subtitle: L10n.t("macOS 横幅 + 刘海同步", "macOS banner + notch sync"),
                            tint: Color(red: 0.72, green: 0.56, blue: 0.96)
                        ) {
                            NotificationManager.shared.notifyTerminalTaskCompleted(
                                tabId: "demo-tab",
                                tabTitle: L10n.t("前端构建", "Frontend Build"),
                                processName: "vite",
                                sessionId: "demo-session"
                            )
                            triggerPreview(
                                NotchBannerMessage(
                                    kind: .terminalDone,
                                    tone: .success,
                                    badge: L10n.t("终端", "Terminal"),
                                    text: L10n.t("前端构建 · vite 已完成", "Frontend Build · vite done"),
                                    autoDismissAfter: 4.5
                                ),
                                logText: L10n.t("已同时发送 macOS 系统通知与刘海消息", "Sent macOS notification and notch banner")
                            )
                        }
                    }

                    Rectangle()
                        .fill(OpenCodeTheme.borderWeak)
                        .frame(height: 1)

                    customBuilderSection
                }
                .padding(.trailing, 4)
            }

            HStack(spacing: 8) {
                footerActionButton(
                    title: isAutoCycling ? L10n.t("停止轮播", "Stop Cycle") : L10n.t("自动轮播全部效果", "Auto-Cycle All Presets"),
                    isPrimary: isAutoCycling
                ) {
                    if isAutoCycling {
                        stopAutoCycle()
                    } else {
                        startAutoCycle()
                    }
                }

                footerActionButton(title: L10n.t("优先级抢占测试", "Priority Preemption Test"), isPrimary: false) {
                    runPriorityPreemptionDemo()
                }

                Spacer()

                footerActionButton(title: L10n.t("清空 / 恢复默认", "Clear / Reset"), isPrimary: false) {
                    stopAutoCycle()
                    state.dismissNotchMessage()
                    state.isExpanded = false
                    log(L10n.t("已清空消息，刘海恢复默认收起态", "Cleared banner; notch restored to default"))
                }
            }
        }
        .padding(16)
        .frame(width: 520, height: 640)
        .background(OpenCodeTheme.backgroundBase)
        .onDisappear {
            stopAutoCycle()
        }
    }

    private var customBuilderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(L10n.t("自定义构造器（自由测试文案长度、色调与按钮组合）", "Custom Builder (Test Text Length, Tone & Buttons)"))

            HStack(spacing: 8) {
                TextField(L10n.t("标签", "Badge"), text: $customBadge)
                    .textFieldStyle(.plain)
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(OpenCodeTheme.textStrong)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(width: 72)
                    .background(
                        RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                            .fill(OpenCodeTheme.surfaceBase)
                            .overlay(
                                RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                                    .stroke(OpenCodeTheme.borderWeak, lineWidth: 1)
                            )
                    )

                Picker("", selection: $customTone) {
                    Text(L10n.t("默认", "Default")).tag(NotchBannerMessage.Tone.neutral)
                    Text(L10n.t("成功", "Success")).tag(NotchBannerMessage.Tone.success)
                    Text(L10n.t("警告", "Warning")).tag(NotchBannerMessage.Tone.warning)
                    Text(L10n.t("危险", "Danger")).tag(NotchBannerMessage.Tone.danger)
                }
                .labelsHidden()
                .frame(width: 90)

                TextField(L10n.t("输入任意长度文案...", "Enter any message text..."), text: $customText)
                    .textFieldStyle(.plain)
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(OpenCodeTheme.textStrong)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                            .fill(OpenCodeTheme.surfaceBase)
                            .overlay(
                                RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                                    .stroke(OpenCodeTheme.borderWeak, lineWidth: 1)
                            )
                    )

                Button {
                    triggerPreview(
                        NotchBannerMessage(
                            kind: customIncludePrimary ? .confirm : .info,
                            tone: customTone,
                            badge: customBadge.isEmpty ? L10n.t("消息", "Message") : customBadge,
                            text: customText,
                            primaryActionTitle: customIncludePrimary ? (customPrimaryTitle.isEmpty ? L10n.t("确定", "OK") : customPrimaryTitle) : nil,
                            secondaryActionTitle: customIncludeSecondary ? (customSecondaryTitle.isEmpty ? L10n.t("取消", "Cancel") : customSecondaryTitle) : nil,
                            autoDismissAfter: customPersistent ? nil : 5.0,
                            onPrimaryAction: {
                                state.dismissNotchMessage()
                                log(L10n.t("自定义主按钮：点击了【\(customPrimaryTitle)】", "Custom primary: clicked [\(customPrimaryTitle)]"))
                            },
                            onSecondaryAction: {
                                state.dismissNotchMessage()
                                log(L10n.t("自定义次按钮：点击了【\(customSecondaryTitle)】", "Custom secondary: clicked [\(customSecondaryTitle)]"))
                            },
                            onBodyTap: { log(L10n.t("自定义消息：点击了消息体", "Custom banner: tapped body")) }
                        ),
                        logText: L10n.t("已发送自定义刘海消息", "Sent custom notch banner")
                    )
                } label: {
                    Text(L10n.t("发送", "Send"))
                        .font(OpenCodeTheme.Typography.microSemibold)
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                                .fill(OpenCodeTheme.ink)
                        )
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 12) {
                Toggle(L10n.t("主按钮", "Primary"), isOn: $customIncludePrimary)
                    .font(OpenCodeTheme.Typography.micro)
                    .foregroundStyle(OpenCodeTheme.textBase)
                    .toggleStyle(.checkbox)

                if customIncludePrimary {
                    TextField(L10n.t("主按钮", "Primary"), text: $customPrimaryTitle)
                        .textFieldStyle(.plain)
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .frame(width: 64)
                        .background(
                            RoundedRectangle(cornerRadius: OpenCodeTheme.radiusSm, style: .continuous)
                                .fill(OpenCodeTheme.surfaceBase)
                                .overlay(
                                    RoundedRectangle(cornerRadius: OpenCodeTheme.radiusSm, style: .continuous)
                                        .stroke(OpenCodeTheme.borderWeak, lineWidth: 1)
                                )
                        )
                }

                Toggle(L10n.t("次按钮", "Secondary"), isOn: $customIncludeSecondary)
                    .font(OpenCodeTheme.Typography.micro)
                    .foregroundStyle(OpenCodeTheme.textBase)
                    .toggleStyle(.checkbox)

                if customIncludeSecondary {
                    TextField(L10n.t("次按钮", "Secondary"), text: $customSecondaryTitle)
                        .textFieldStyle(.plain)
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .frame(width: 64)
                        .background(
                            RoundedRectangle(cornerRadius: OpenCodeTheme.radiusSm, style: .continuous)
                                .fill(OpenCodeTheme.surfaceBase)
                                .overlay(
                                    RoundedRectangle(cornerRadius: OpenCodeTheme.radiusSm, style: .continuous)
                                        .stroke(OpenCodeTheme.borderWeak, lineWidth: 1)
                                )
                        )
                }

                Toggle(L10n.t("常驻", "Pinned"), isOn: $customPersistent)
                    .font(OpenCodeTheme.Typography.micro)
                    .foregroundStyle(OpenCodeTheme.textBase)
                    .toggleStyle(.checkbox)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(OpenCodeTheme.Typography.microSemibold)
            .foregroundStyle(OpenCodeTheme.textBase)
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("刘海消息测试空间", "Notch Message Playground"))
                    .font(OpenCodeTheme.Typography.bodyMedium)
                    .foregroundStyle(OpenCodeTheme.textStrong)
                Text(L10n.t("保持顶部刘海收起，预览所有等级、物理刘海避让与收起态按钮交互", "Keep the notch collapsed to preview banner levels, notch avoidance & quick actions"))
                    .font(OpenCodeTheme.Typography.micro)
                    .foregroundStyle(OpenCodeTheme.textWeak)
            }
            Spacer()
            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(OpenCodeTheme.textBase)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                            .fill(OpenCodeTheme.surfaceRaised)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var telemetryCard: some View {
        let size = state.compactNotchSize
        let metrics = state.screenMetrics
        let hasExtraRow = size.height > metrics.closedHeight + 1
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Label(
                    "\(Int(size.width)) × \(Int(size.height)) pt",
                    systemImage: "aspectratio"
                )
                .font(OpenCodeTheme.Typography.microMono)
                .foregroundStyle(OpenCodeTheme.textStrong)

                Text(hasExtraRow ? L10n.t("Level 2 · 拓宽+下托1行", "Level 2 · Widen + 1 Row") : (state.activeNotchMessage != nil ? L10n.t("Level 1 · 单行拓宽", "Level 1 · Single Row") : L10n.t("Level 0 · 默认收起", "Level 0 · Collapsed")))
                    .font(OpenCodeTheme.Typography.microSemibold)
                    .foregroundStyle(hasExtraRow ? warningAccent : successAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: OpenCodeTheme.radiusSm, style: .continuous)
                            .fill((hasExtraRow ? warningAccent : successAccent).opacity(0.12))
                    )

                Spacer()

                Text(metrics.hasPhysicalNotch ? L10n.t("物理刘海 \(Int(metrics.physicalNotchWidth))pt", "Notch \(Int(metrics.physicalNotchWidth))pt") : L10n.t("无物理刘海", "No Physical Notch"))
                    .font(OpenCodeTheme.Typography.microMono)
                    .foregroundStyle(OpenCodeTheme.textWeak)
            }
            Text(lastEventLog)
                .font(OpenCodeTheme.Typography.micro)
                .foregroundStyle(OpenCodeTheme.textBase)
                .lineLimit(1)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OpenCodeTheme.radiusDock, style: .continuous)
                .fill(OpenCodeTheme.surfaceBase)
                .overlay(
                    RoundedRectangle(cornerRadius: OpenCodeTheme.radiusDock, style: .continuous)
                        .stroke(OpenCodeTheme.borderWeak, lineWidth: 1)
                )
        )
    }

    private func scenarioButton(
        title: String,
        subtitle: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(tint).frame(width: 6, height: 6)
                    Text(title)
                        .font(OpenCodeTheme.Typography.uiMedium)
                        .foregroundStyle(OpenCodeTheme.textStrong)
                }
                Text(subtitle)
                    .font(OpenCodeTheme.Typography.micro)
                    .foregroundStyle(OpenCodeTheme.textWeak)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                    .fill(OpenCodeTheme.surfaceRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                            .stroke(OpenCodeTheme.borderWeak, lineWidth: 1)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func footerActionButton(title: String, isPrimary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(isPrimary ? OpenCodeTheme.Typography.microSemibold : OpenCodeTheme.Typography.micro)
                .foregroundStyle(isPrimary ? Color.black : OpenCodeTheme.textStrong)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                        .fill(isPrimary ? OpenCodeTheme.ink : OpenCodeTheme.surfaceRaised)
                        .overlay(
                            RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous)
                                .stroke(isPrimary ? Color.clear : OpenCodeTheme.borderWeak, lineWidth: 1)
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: OpenCodeTheme.radiusMd, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func triggerPreview(_ message: NotchBannerMessage, logText: String) {
        stopAutoCycle()
        state.isExpanded = false
        state.presentNotchMessage(message, forceReplace: true)
        lastEventLog = logText
    }

    private func log(_ text: String) {
        lastEventLog = text
    }

    private func runPriorityPreemptionDemo() {
        stopAutoCycle()
        isAutoCycling = true
        state.isExpanded = false
        cycleTask = Task { @MainActor in
            state.presentNotchMessage(
                NotchBannerMessage(kind: .running, tone: .neutral, badge: L10n.t("运行中", "Running"), text: L10n.t("低优先级：Bash: npm test", "Low priority: Bash: npm test")),
                forceReplace: true
            )
            log(L10n.t("1/3：发送低优先级【运行中】", "1/3: Sent low-priority [Running]"))
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }

            state.presentNotchMessage(
                NotchBannerMessage(
                    kind: .confirm,
                    tone: .warning,
                    badge: L10n.t("确认", "Confirm"),
                    text: L10n.t("高优先级：允许执行 git push ?", "High priority: Allow git push?"),
                    primaryActionTitle: L10n.t("允许", "Allow"),
                    secondaryActionTitle: L10n.t("拒绝", "Deny"),
                    onPrimaryAction: { state.dismissNotchMessage(); log(L10n.t("回调：点击允许", "Action: Allow")) },
                    onSecondaryAction: { state.dismissNotchMessage(); log(L10n.t("回调：点击拒绝", "Action: Deny")) }
                ),
                forceReplace: false
            )
            log(L10n.t("2/3：高优先级【确认】成功抢占", "2/3: High-priority [Confirm] preempted"))
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }

            state.presentNotchMessage(
                NotchBannerMessage(kind: .terminalDone, tone: .success, badge: L10n.t("终端", "Terminal"), text: L10n.t("低优先级：不应覆盖确认", "Low priority: should not override Confirm")),
                forceReplace: false
            )
            log(L10n.t("3/3：低优先级【终端完成】被拦截，未覆盖安全确认", "3/3: Low-priority [Terminal] blocked by active Confirm"))
            isAutoCycling = false
        }
    }

    private func startAutoCycle() {
        stopAutoCycle()
        isAutoCycling = true
        state.isExpanded = false
        cycleTask = Task { @MainActor in
            let steps: [(String, NotchBannerMessage?)] = [
                (L10n.t("轮播 1/6：Level 1 终端短完成", "Cycle 1/6: Level 1 Terminal Done"), NotchBannerMessage(kind: .terminalDone, tone: .success, badge: L10n.t("终端", "Terminal"), text: L10n.t("npm 完成", "npm done"))),
                (L10n.t("轮播 2/6：Level 1 运行中摘要", "Cycle 2/6: Level 1 Running"), NotchBannerMessage(kind: .running, tone: .neutral, badge: L10n.t("运行中", "Running"), text: "Bash: swift test")),
                (L10n.t("轮播 3/6：Level 2 长消息完成", "Cycle 3/6: Level 2 Long Done"), NotchBannerMessage(kind: .agentDone, tone: .success, badge: L10n.t("完成", "Done"), text: L10n.t("已完成 4 个文件的代码重构与 21 项单元测试验证", "Refactored 4 files and verified 21 unit tests"), primaryActionTitle: L10n.t("查看", "View"), onPrimaryAction: { state.dismissNotchMessage() })),
                (L10n.t("轮播 4/6：Level 2 安全确认", "Cycle 4/6: Level 2 Confirm"), NotchBannerMessage(kind: .confirm, tone: .warning, badge: L10n.t("确认", "Confirm"), text: "git push origin master --force", primaryActionTitle: L10n.t("允许", "Allow"), secondaryActionTitle: L10n.t("拒绝", "Deny"), onPrimaryAction: { state.dismissNotchMessage() }, onSecondaryAction: { state.dismissNotchMessage() })),
                (L10n.t("轮播 5/6：Level 2 错误告警", "Cycle 5/6: Level 2 Error"), NotchBannerMessage(kind: .error, tone: .danger, badge: L10n.t("失败", "Failed"), text: L10n.t("构建失败：NotchView.swift 存在 2 个编译错误", "Build failed: 2 compile errors in NotchView.swift"), primaryActionTitle: L10n.t("查看错误", "View Error"), onPrimaryAction: { state.dismissNotchMessage() })),
                (L10n.t("轮播 6/6：恢复默认收起态", "Cycle 6/6: Reset Collapsed"), nil)
            ]
            for (text, msg) in steps {
                guard !Task.isCancelled else { return }
                state.isExpanded = false
                if let msg {
                    state.presentNotchMessage(msg, forceReplace: true)
                } else {
                    state.dismissNotchMessage()
                }
                lastEventLog = text
                try? await Task.sleep(nanoseconds: 2_600_000_000)
            }
            isAutoCycling = false
        }
    }

    private func stopAutoCycle() {
        cycleTask?.cancel()
        cycleTask = nil
        isAutoCycling = false
    }
}
