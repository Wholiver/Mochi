import SwiftUI

public struct DockedTrayHeightKey: PreferenceKey {
    public static var defaultValue: CGFloat = 0
    public static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Docked tray extending upward from `OpenCodePromptBar`, using the exact
/// `OpenCodeTheme.Typography` scale (`13pt` body / `12pt` ui / `11pt` micro)
/// and borderless list aesthetics of `OpenCodePromptBar`.
public struct PromptDockedTrayView: View {
    @ObservedObject private var state = AgentState.shared
    var onJumpToSubagent: ((String) -> Void)? = nil
    var onSendQueuedNow: ((QueuedPromptItem) -> Void)? = nil

    @State private var isPlanExpanded: Bool = false
    @State private var isTrayCollapsed: Bool = false

    public init(
        onJumpToSubagent: ((String) -> Void)? = nil,
        onSendQueuedNow: ((QueuedPromptItem) -> Void)? = nil
    ) {
        self.onJumpToSubagent = onJumpToSubagent
        self.onSendQueuedNow = onSendQueuedNow
    }

    private var queuedForSession: [QueuedPromptItem] {
        state.queuedPrompts(for: state.activeSessionId)
    }

    public var hasContent: Bool {
        state.currentSafetyPrompt != nil
            || (state.currentSessionPlan.map { !$0.isEmpty } ?? false)
            || !queuedForSession.isEmpty
    }

    public var body: some View {
        if hasContent {
            let drawerShape = UnevenRoundedRectangle(
                topLeadingRadius: 20,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 20,
                style: .continuous
            )

            VStack(alignment: .leading, spacing: 8) {
                if isTrayCollapsed {
                    collapsedSummaryRow
                } else {
                    if let prompt = state.currentSafetyPrompt {
                        UnifiedAskApprovalCard(
                            prompt: prompt,
                            onJumpToSubagent: onJumpToSubagent,
                            onCollapse: {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                    isTrayCollapsed = true
                                }
                            }
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else if let collapseHeader = nonPromptHeaderSummary {
                        HStack(spacing: 6) {
                            Text(collapseHeader)
                                .font(OpenCodeTheme.Typography.micro)
                                .foregroundStyle(Color.white.opacity(0.45))
                            Spacer()
                            Button {
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                    isTrayCollapsed = true
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.42))
                                    .padding(3)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let plan = state.currentSessionPlan, !plan.isEmpty {
                        if state.currentSafetyPrompt != nil {
                            trayDivider
                        }
                        StickyPlanTrackerCard(
                            plan: plan,
                            isExpanded: $isPlanExpanded
                        )
                        .transition(.opacity)
                    }

                    if !queuedForSession.isEmpty {
                        if state.currentSafetyPrompt != nil || (state.currentSessionPlan.map { !$0.isEmpty } ?? false) {
                            trayDivider
                        }
                        QueuedPromptsTray(
                            items: queuedForSession,
                            onSendNow: { item in
                                onSendQueuedNow?(item)
                            },
                            onRemove: { item in
                                state.removeQueuedPrompt(id: item.id)
                            }
                        )
                        .transition(.opacity)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, isTrayCollapsed ? 8 : 10)
            .padding(.bottom, 24)
            .background(Color(red: 0.12, green: 0.12, blue: 0.13), in: drawerShape)
            .overlay(
                drawerShape
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: DockedTrayHeightKey.self, value: geo.size.height)
                }
            )
            .onChange(of: state.currentSafetyPrompt?.id) { newId in
                if newId != nil {
                    isTrayCollapsed = false
                }
            }
            .animation(.spring(response: 0.26, dampingFraction: 0.86), value: state.currentSafetyPrompt?.id)
            .animation(.spring(response: 0.24, dampingFraction: 0.86), value: isTrayCollapsed)
            .animation(.easeOut(duration: 0.18), value: queuedForSession.count)
        } else {
            Color.clear
                .frame(height: 0)
                .preference(key: DockedTrayHeightKey.self, value: 0)
        }
    }

    private var nonPromptHeaderSummary: String? {
        if let plan = state.currentSessionPlan, !plan.isEmpty {
            return nil
        }
        if !queuedForSession.isEmpty {
            return L10n.t("待发送队列 (\(queuedForSession.count))", "Queued (\(queuedForSession.count))")
        }
        return nil
    }

    private var collapsedSummaryText: String {
        if let prompt = state.currentSafetyPrompt {
            switch prompt.kind {
            case "ask":
                return L10n.t("待确认：\(prompt.questions.first?.question ?? prompt.command)", "Confirm: \(prompt.questions.first?.question ?? prompt.command)")
            case "plan":
                return L10n.t("待审阅：\(prompt.command)", "Review: \(prompt.command)")
            default:
                return L10n.t("待授权：\(prompt.command)", "Authorize: \(prompt.command)")
            }
        }
        if let plan = state.currentSessionPlan, !plan.isEmpty {
            if !plan.steps.isEmpty {
                return "\(plan.title) · \(plan.completedCount)/\(plan.steps.count)"
            }
            return plan.title
        }
        if !queuedForSession.isEmpty {
            return L10n.t("排队消息 \(queuedForSession.count) 条 · \(queuedForSession[0].text)", "\(queuedForSession.count) queued · \(queuedForSession[0].text)")
        }
        return ""
    }

    private var collapsedSummaryRow: some View {
        Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                isTrayCollapsed = false
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: state.currentSafetyPrompt != nil ? "questionmark.bubble" : "list.bullet.clipboard")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))

                Text(collapsedSummaryText)
                    .font(OpenCodeTheme.Typography.uiMedium)
                    .foregroundStyle(Color.white.opacity(0.84))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 6)

                Image(systemName: "chevron.up")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.45))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var trayDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 1)
    }
}

// MARK: - Unified Ask / Permission / Plan Approval Card

public struct UnifiedAskApprovalCard: View {
    public let prompt: SafetyConfirmation
    public var onJumpToSubagent: ((String) -> Void)?
    public var onCollapse: (() -> Void)?

    @State private var questionIndex: Int = 0
    @State private var selectedSingle: [String: String] = [:]
    @State private var selectedMulti: [String: Set<String>] = [:]
    @State private var textInputByQuestion: [String: String] = [:]
    @State private var showPlanFull: Bool = false
    @State private var isEditingPlanFeedback: Bool = false
    @State private var planFeedbackText: String = ""

    public init(
        prompt: SafetyConfirmation,
        onJumpToSubagent: ((String) -> Void)? = nil,
        onCollapse: (() -> Void)? = nil
    ) {
        self.prompt = prompt
        self.onJumpToSubagent = onJumpToSubagent
        self.onCollapse = onCollapse
    }

    public var body: some View {
        if prompt.kind == "ask", !prompt.questions.isEmpty {
            askBody
        } else if prompt.kind == "plan" {
            planBody
        } else {
            permissionBody
        }
    }

    // MARK: Permission Mode
    @ViewBuilder
    private var permissionBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))

                Text(prompt.tool.map { L10n.t("授权 · \($0)", "Authorize · \($0)") } ?? L10n.t("授权请求", "Authorization Request"))
                    .font(OpenCodeTheme.Typography.uiSemibold)
                    .foregroundStyle(Color.white.opacity(0.88))

                if !prompt.reason.isEmpty {
                    Text(prompt.reason)
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(Color.white.opacity(0.55))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)

                if let onCollapse {
                    Button(action: onCollapse) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.42))
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !prompt.command.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Text("$")
                        .font(OpenCodeTheme.Typography.monoMedium)
                        .foregroundStyle(Color.white.opacity(0.45))
                    Text(prompt.command)
                        .font(OpenCodeTheme.Typography.mono)
                        .foregroundStyle(Color.white.opacity(0.9))
                        .lineLimit(3)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            if let diff = prompt.diff, !diff.isEmpty {
                let previewLines = Array(diff.split(separator: "\n", omittingEmptySubsequences: false).prefix(4)).map(String.init)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(previewLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(OpenCodeTheme.Typography.monoCompact)
                            .foregroundStyle(diffLineColor(for: line))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(8)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(spacing: 8) {
                secondaryButton(L10n.t("拒绝", "Deny")) {
                    submit(approved: false, optionId: "reject")
                }

                Spacer()

                let allowOptions = prompt.options.filter { !($0.kind?.contains("reject") ?? false) && $0.id != "reject" }
                if allowOptions.count > 1 {
                    ForEach(allowOptions) { opt in
                        let isPrimary = opt.id == "allow_once" || opt.kind == "allow_once"
                        if isPrimary {
                            primaryButton(opt.label) {
                                submit(approved: true, optionId: opt.id)
                            }
                        } else {
                            secondaryButton(opt.label) {
                                submit(approved: true, optionId: opt.id)
                            }
                        }
                    }
                } else {
                    primaryButton(L10n.t("允许执行", "Allow")) {
                        submit(approved: true, optionId: allowOptions.first?.id ?? "allow_once")
                    }
                }
            }
        }
    }

    // MARK: Ask Mode
    @ViewBuilder
    private var askBody: some View {
        let safeIdx = min(questionIndex, max(0, prompt.questions.count - 1))
        let q = prompt.questions[safeIdx]

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(q.question)
                    .font(OpenCodeTheme.Typography.bodyMedium)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                if prompt.questions.count > 1 {
                    HStack(spacing: 5) {
                        Button {
                            if questionIndex > 0 { questionIndex -= 1 }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(questionIndex > 0 ? 0.78 : 0.22))
                        }
                        .buttonStyle(.plain)
                        .disabled(questionIndex == 0)

                        Text("\(questionIndex + 1)/\(prompt.questions.count)")
                            .font(OpenCodeTheme.Typography.microMono)
                            .foregroundStyle(Color.white.opacity(0.5))

                        Button {
                            if questionIndex + 1 < prompt.questions.count { questionIndex += 1 }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(questionIndex + 1 < prompt.questions.count ? 0.78 : 0.22))
                        }
                        .buttonStyle(.plain)
                        .disabled(questionIndex + 1 >= prompt.questions.count)
                    }
                }

                if let onCollapse {
                    Button(action: onCollapse) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.42))
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !q.options.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(q.options) { opt in
                        let isSelected: Bool = q.multiSelect
                            ? (selectedMulti[q.id]?.contains(opt.label) ?? false)
                            : (selectedSingle[q.id] == opt.label)

                        Button {
                            if q.multiSelect {
                                var set = selectedMulti[q.id] ?? []
                                if set.contains(opt.label) {
                                    set.remove(opt.label)
                                } else {
                                    set.insert(opt.label)
                                }
                                selectedMulti[q.id] = set
                            } else {
                                selectedSingle[q.id] = opt.label
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Text(opt.label)
                                    .font(isSelected ? OpenCodeTheme.Typography.uiSemibold : OpenCodeTheme.Typography.uiMedium)
                                    .foregroundStyle(Color.white.opacity(isSelected ? 0.96 : 0.82))
                                    .lineLimit(1)

                                if let desc = opt.description, !desc.isEmpty {
                                    Text(desc)
                                        .font(OpenCodeTheme.Typography.micro)
                                        .foregroundStyle(Color.white.opacity(0.45))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }

                                Spacer(minLength: 6)

                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(0.92))
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                Color.white.opacity(isSelected ? 0.08 : 0.0),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .padding(.horizontal, -8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                TextField(
                    L10n.t("输入回答…", "Type your answer…"),
                    text: Binding(
                        get: { textInputByQuestion[q.id] ?? "" },
                        set: { textInputByQuestion[q.id] = $0 }
                    )
                )
                .textFieldStyle(.plain)
                .font(OpenCodeTheme.Typography.body)
                .foregroundStyle(Color.white.opacity(0.92))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            let currentAnswered = isQuestionAnswered(q)
            let allAnswered = prompt.questions.allSatisfy { isQuestionAnswered($0) }

            HStack(spacing: 8) {
                secondaryButton(L10n.t("跳过", "Skip")) {
                    submit(approved: false, optionId: "reject")
                }

                Spacer()

                if safeIdx + 1 < prompt.questions.count {
                    primaryButton(L10n.t("下一题", "Next"), disabled: !currentAnswered) {
                        questionIndex += 1
                    }
                } else {
                    primaryButton(L10n.t("提交", "Submit"), disabled: !allAnswered) {
                        submitAnswers()
                    }
                }
            }
        }
    }

    // MARK: Plan Approval Mode
    @ViewBuilder
    private var planBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "list.bullet.clipboard")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))

                Text(L10n.t("计划审阅", "Plan Review"))
                    .font(OpenCodeTheme.Typography.uiSemibold)
                    .foregroundStyle(Color.white.opacity(0.88))

                Spacer(minLength: 0)

                if let onCollapse {
                    Button(action: onCollapse) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.42))
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                }
            }
            if let planText = prompt.planContent, !planText.isEmpty {
                Text(planText)
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(Color.white.opacity(0.82))
                    .lineSpacing(3)
                    .lineLimit(showPlanFull ? nil : 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Button {
                    withAnimation(.easeOut(duration: 0.15)) { showPlanFull.toggle() }
                } label: {
                    Text(showPlanFull ? L10n.t("收起计划", "Collapse Plan") : L10n.t("展开完整计划", "Expand Full Plan"))
                        .font(OpenCodeTheme.Typography.micro)
                        .foregroundStyle(Color.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            } else if !prompt.reason.isEmpty {
                Text(prompt.reason)
                    .font(OpenCodeTheme.Typography.body)
                    .foregroundStyle(Color.white.opacity(0.78))
            }

            if isEditingPlanFeedback {
                TextField(L10n.t("输入对计划的修改意见…", "Enter feedback to revise the plan…"), text: $planFeedbackText)
                    .textFieldStyle(.plain)
                    .font(OpenCodeTheme.Typography.ui)
                    .foregroundStyle(Color.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(spacing: 8) {
                if isEditingPlanFeedback {
                    secondaryButton(L10n.t("取消", "Cancel")) {
                        withAnimation(.easeOut(duration: 0.15)) {
                            isEditingPlanFeedback = false
                            planFeedbackText = ""
                        }
                    }
                    Spacer()
                    let trimmedFeedback = planFeedbackText.trimmingCharacters(in: .whitespacesAndNewlines)
                    primaryButton(L10n.t("发送修改意见", "Send Feedback"), disabled: trimmedFeedback.isEmpty) {
                        submit(approved: false, feedback: trimmedFeedback)
                    }
                } else {
                    secondaryButton(L10n.t("继续修改计划", "Request Changes")) {
                        withAnimation(.easeOut(duration: 0.15)) {
                            isEditingPlanFeedback = true
                        }
                    }
                    Spacer()
                    primaryButton(L10n.t("批准并开始执行", "Approve & Run")) {
                        AgentState.shared.switchOutOfPlanMode()
                        submit(approved: true, optionId: "allow_plan")
                    }
                }
            }
        }
    }

    private func diffLineColor(for line: String) -> Color {
        if line.hasPrefix("+") { return Color.white.opacity(0.88) }
        if line.hasPrefix("-") { return Color.white.opacity(0.45) }
        return Color.white.opacity(0.6)
    }

    @ViewBuilder
    private func primaryButton(_ title: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(OpenCodeTheme.Typography.uiSemibold)
                .foregroundStyle(disabled ? Color.white.opacity(0.42) : Color.black)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 13)
                .frame(height: 26)
                .background(
                    disabled ? Color.white.opacity(0.10) : Color.white.opacity(0.92),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .disabled(disabled)
    }

    private func isQuestionAnswered(_ q: AskQuestionPromptItem) -> Bool {
        if !q.options.isEmpty {
            if q.multiSelect {
                return !(selectedMulti[q.id]?.isEmpty ?? true)
            }
            return selectedSingle[q.id] != nil
        }
        return !(textInputByQuestion[q.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @ViewBuilder
    private func secondaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(OpenCodeTheme.Typography.uiMedium)
                .foregroundStyle(Color.white.opacity(0.78))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private func submit(approved: Bool, optionId: String? = nil, answers: [String: Any]? = nil, feedback: String? = nil) {
        if let onSubmit = prompt.onSubmit {
            onSubmit(approved, optionId, answers, feedback)
        } else if approved {
            prompt.onConfirm()
        } else {
            prompt.onReject()
        }
    }

    private func submitAnswers() {
        var result: [String: Any] = [:]
        for q in prompt.questions {
            let typed = (textInputByQuestion[q.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if q.multiSelect {
                let arr = Array(selectedMulti[q.id] ?? [])
                if !arr.isEmpty {
                    result[q.id] = arr
                } else if !typed.isEmpty {
                    result[q.id] = [typed]
                }
            } else {
                if let sel = selectedSingle[q.id] {
                    result[q.id] = sel
                } else if !typed.isEmpty {
                    result[q.id] = typed
                }
            }
        }
        submit(approved: true, answers: result)
    }
}

// MARK: - Sticky Plan / Todo Tracker Card

public struct StickyPlanTrackerCard: View {
    public let plan: SessionPlanState
    @Binding public var isExpanded: Bool

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "list.bullet.clipboard")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .frame(width: 14, alignment: .center)

                    Text(plan.title)
                        .font(OpenCodeTheme.Typography.uiSemibold)
                        .foregroundStyle(Color.white.opacity(0.88))

                    if !plan.steps.isEmpty {
                        Text("\(plan.completedCount)/\(plan.steps.count)")
                            .font(OpenCodeTheme.Typography.microMono)
                            .foregroundStyle(Color.white.opacity(0.52))

                        if !isExpanded,
                           let activeStep = plan.steps.first(where: { $0.status == "in_progress" || $0.status == "running" }) {
                            Text("· \(activeStep.content)")
                                .font(OpenCodeTheme.Typography.ui)
                                .foregroundStyle(Color.white.opacity(0.48))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 4)

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.42))
                        .padding(3)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(plan.steps) { step in
                        let isActive = step.status == "in_progress" || step.status == "running"
                        let isDone = step.status == "completed" || step.status == "cancelled"
                        HStack(spacing: 7) {
                            stepIcon(for: step.status)
                                .frame(width: 14, alignment: .center)
                            Text(step.content)
                                .font(isActive ? OpenCodeTheme.Typography.uiMedium : OpenCodeTheme.Typography.ui)
                                .foregroundStyle(
                                    isActive ? Color.white.opacity(0.94) :
                                    isDone ? Color.white.opacity(0.42) :
                                    Color.white.opacity(0.76)
                                )
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            Color.white.opacity(isActive ? 0.08 : 0.0),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .padding(.horizontal, -8)
                    }
                }
                .padding(.top, 4)
            }
        }
    }

    @ViewBuilder
    private func stepIcon(for status: String) -> some View {
        switch status {
        case "completed":
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.55))
        case "in_progress", "running":
            Image(systemName: "circle.dotted")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.88))
        case "cancelled":
            Image(systemName: "xmark.circle")
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.30))
        default:
            Image(systemName: "circle")
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.30))
        }
    }
}

// MARK: - Message Queue Tray

public struct QueuedPromptsTray: View {
    public let items: [QueuedPromptItem]
    public let onSendNow: (QueuedPromptItem) -> Void
    public let onRemove: (QueuedPromptItem) -> Void

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(items) { item in
                HStack(spacing: 7) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .frame(width: 14, alignment: .center)

                    Text(item.text.isEmpty ? L10n.t("[附件 \(item.attachments.count) 个]", "[\(item.attachments.count) attachment(s)]") : item.text)
                        .font(OpenCodeTheme.Typography.ui)
                        .foregroundStyle(Color.white.opacity(0.84))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 6)

                    Button {
                        onSendNow(item)
                    } label: {
                        Image(systemName: "arrow.up.circle")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("立即插话发送", "Send immediately"))

                    Button {
                        onRemove(item)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.38))
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("取消排队", "Remove from queue"))
                }
                .padding(.vertical, 3)
            }
        }
    }
}
