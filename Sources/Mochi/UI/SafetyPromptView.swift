import SwiftUI

public struct SafetyPromptView: View {
    public let prompt: SafetyConfirmation

    public init(prompt: SafetyConfirmation) {
        self.prompt = prompt
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundColor(Color(red: 1.0, green: 0.76, blue: 0.2))
                    .font(.system(size: 13, weight: .bold))

                Text(L10n.t("安全拦截验证", "Security Verification"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)

                Text("SECURITY GUARD")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(Color(red: 1.0, green: 0.76, blue: 0.2))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Color(red: 1.0, green: 0.76, blue: 0.2).opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 3))

                Spacer()
            }

            Text(prompt.reason)
                .font(.system(size: 11))
                .foregroundColor(Color.white.opacity(0.85))
                .lineLimit(2)

            // Monospaced Code Block
            HStack(alignment: .top, spacing: 6) {
                Text("$")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(red: 1.0, green: 0.76, blue: 0.2).opacity(0.8))

                Text(prompt.command)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Color.white.opacity(0.95))
                    .lineLimit(2)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.black.opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
            )

            Spacer(minLength: 0)

            // Actions
            HStack(spacing: 10) {
                Button(action: {
                    prompt.onReject()
                }) {
                    Text(L10n.t("取消拦截", "Deny"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color.white.opacity(0.8))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Spacer()

                Button(action: {
                    prompt.onConfirm()
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 10, weight: .bold))
                        Text(L10n.t("授权并执行", "Approve & Run"))
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 5)
                    .background(Color(red: 1.0, green: 0.76, blue: 0.2))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(red: 0.12, green: 0.08, blue: 0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(red: 1.0, green: 0.76, blue: 0.2).opacity(0.25), lineWidth: 1)
        )
    }
}
