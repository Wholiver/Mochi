import AppKit
import SwiftUI

/// Renders the official colored brand icon for an agent CLI (sourced from @lobehub/icons & official assets).
struct AgentBrandIconView: View {
    let providerId: String?
    var size: CGFloat = 13

    private static var cache: [String: NSImage] = [:]

    private var canonicalAgentId: String? {
        guard let raw = providerId?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let normalized = AppConfig.normalizeProviderId(raw).lowercased()
        switch normalized {
        case "claude-code", "claude":
            return "claude-code"
        case "codex", "codex-cli", "openai":
            return "codex"
        case "opencode":
            return "opencode"
        case "antigravity", "agy", "gemini-cli", "gemini":
            return "gemini-cli"
        case "cursor", "cursor-agent":
            return "cursor"
        case "pi", "pi-coding-agent":
            return "pi"
        case "copilot", "github-copilot", "copilot-cli":
            return "copilot"
        case "aider":
            return "aider"
        default:
            if let matched = AgentState.shared.discoveredAgents.first(where: { $0.id == raw }),
               let base = matched.baseAgentId, !base.isEmpty {
                return AppConfig.normalizeProviderId(base).lowercased()
            }
            return nil
        }
    }

    private func loadIcon(named name: String) -> NSImage? {
        if let cached = Self.cache[name] {
            return cached
        }
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent("agent-icons/\(name).png"),
            Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "agent-icons"),
        ]
        for url in candidates.compactMap({ $0 }) {
            if let img = NSImage(contentsOf: url) {
                Self.cache[name] = img
                return img
            }
        }
        return nil
    }

    var body: some View {
        if let iconName = canonicalAgentId, let nsImage = loadIcon(named: iconName) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .opacity(0.92)
        } else if canonicalAgentId == "pi" {
            Image(systemName: "terminal")
                .font(.system(size: size * 0.65, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))
                .frame(width: size, height: size)
        } else if canonicalAgentId == "copilot" {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .font(.system(size: size * 0.65, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))
                .frame(width: size, height: size)
        }
    }
}
