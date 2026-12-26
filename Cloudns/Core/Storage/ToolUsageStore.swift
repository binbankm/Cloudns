import Combine
import Foundation

// MARK: - ToolUsageLog

/// Which diagnostics tools were opened and when. Kept on this device only (UserDefaults); never
/// uploaded, synced or shared with the widgets.
struct ToolUsageLog: Codable, Equatable {
    /// How often and how recently one tool was opened.
    struct Entry: Codable, Equatable {
        var count: Int
        var lastUsed: Date

        enum CodingKeys: String, CodingKey {
            case count
            case lastUsed = "last_used"
        }
    }

    private(set) var entries: [String: Entry] = [:]

    enum CodingKeys: String, CodingKey {
        case entries
    }

    var isEmpty: Bool {
        entries.isEmpty
    }

    mutating func record(_ toolId: String, at date: Date) {
        guard !toolId.isEmpty else { return }
        var entry = entries[toolId] ?? Entry(count: 0, lastUsed: date)
        entry.count += 1
        entry.lastUsed = date
        entries[toolId] = entry
    }

    /// Tool IDs, most recently opened first (ties broken by ID so the order is stable).
    func recent(limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        let sorted = entries.sorted { lhs, rhs in
            lhs.value.lastUsed == rhs.value.lastUsed ? lhs.key < rhs.key : lhs.value.lastUsed > rhs.value.lastUsed
        }
        return sorted.prefix(limit).map(\.key)
    }

    func count(for toolId: String) -> Int {
        entries[toolId]?.count ?? 0
    }

    /// Recently opened tools first, then `fallback` to fill up to `limit`, without duplicates.
    func recent(limit: Int, fillingWith fallback: [String]) -> [String] {
        var result = recent(limit: limit)
        for toolId in fallback where result.count < limit && !result.contains(toolId) {
            result.append(toolId)
        }
        return result
    }
}

// MARK: - ToolUsageStore

/// Reads and writes the local tool usage log; the Tools tab and the dashboard observe it.
@MainActor
final class ToolUsageStore: ObservableObject {
    static let shared = ToolUsageStore()

    @Published private(set) var log: ToolUsageLog

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: AppStorageKey.toolUsageLog),
           let saved = try? JSONDecoder().decode(ToolUsageLog.self, from: data) {
            log = saved
        } else {
            log = ToolUsageLog()
        }
    }

    func record(_ toolId: String, at date: Date = Date()) {
        log.record(toolId, at: date)
        save()
    }

    func clear() {
        log = ToolUsageLog()
        defaults.removeObject(forKey: AppStorageKey.toolUsageLog)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(log) else { return }
        defaults.set(data, forKey: AppStorageKey.toolUsageLog)
    }
}
