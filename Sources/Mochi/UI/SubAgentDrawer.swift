import SwiftUI

public struct SubAgentDrawer: View {
    @ObservedObject var state = AgentState.shared

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "cpu")
                    .foregroundStyle(.primary)
                Text(L10n.t("本地 Agent 指挥中心", "Local Agent Command Center"))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Text(L10n.t("\(state.activeTasks.filter { $0.status == "Running" }.count) 个运行中", "\(state.activeTasks.filter { $0.status == "Running" }.count) running"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 4)

            if state.activeTasks.isEmpty {
                HStack {
                    Spacer()
                    Text(L10n.t("当前暂无活跃的本地 Agent 任务", "No active local Agent tasks"))
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                        .padding(.vertical, 16)
                    Spacer()
                }
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(state.activeTasks) { task in
                            taskRow(for: task)
                        }
                    }
                }
                .frame(maxHeight: 180)
            }
        }
        .padding(12)
        .background(Color.black.opacity(0.6))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func taskRow(for task: SubAgentTaskInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle()
                    .fill(statusColor(for: task.status))
                    .frame(width: 8, height: 8)
                Text(task.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.white)
                Spacer()
                Text(task.status)
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.white.opacity(0.1))
                    .cornerRadius(4)
                    .foregroundColor(.white.opacity(0.8))

                if task.status == "Running" {
                    Button(action: {
                        AgentClient.shared.cancelTask()
                    }) {
                        Image(systemName: "stop.circle.fill")
                            .foregroundColor(.red.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                }
            }

            if !task.currentCommand.isEmpty {
                Text(task.currentCommand)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            if !task.logs.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(task.logs.suffix(4), id: \.self) { line in
                        Text(line)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.white.opacity(0.7))
                            .lineLimit(1)
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.4))
                .cornerRadius(6)
            }
        }
        .padding(10)
        .background(Color.white.opacity(0.04))
        .cornerRadius(8)
    }

    private func statusColor(for status: String) -> Color {
        switch status {
        case "Running": return .green
        case "Completed": return .blue
        case "Pending": return .gray
        default: return .red
        }
    }
}
