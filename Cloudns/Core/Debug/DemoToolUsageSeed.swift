#if DEBUG
import Foundation

// MARK: - Demo tool usage (Debug builds only)

extension DemoMode {
    /// Seeds a few local tool openings in demo mode, so screenshots show the Tools tab's
    /// "Recently Used" row. Call right after `prepareIfNeeded()`.
    static func seedToolUsageIfNeeded(in defaults: UserDefaults = .standard) {
        guard isEnabled, requestedScreen == nil else { return }
        typealias Tool = NetworkToolsView.DiagnosticToolType
        let tools: [Tool] = [.whois, .dnsPropagation, .ipLookup, .cidrCalc]
        var usage = ToolUsageLog()
        let now = Date()
        for (offset, tool) in tools.enumerated() {
            usage.record(tool.id, at: now.addingTimeInterval(-Double(offset) * 3600))
        }
        if let data = try? JSONEncoder().encode(usage) {
            defaults.set(data, forKey: AppStorageKey.toolUsageLog)
        }
    }
}
#endif
