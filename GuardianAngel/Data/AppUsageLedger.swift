import Foundation

/// Foreground minutes shared by the app and the Screen Time monitor extension.
enum AppUsageLedger {
    static let groupID = "group.com.guardianangel.ios"
    private static let minutesKey = "foregroundMinutes"
    private static let clearedKey = "foregroundCleared"

    static func dayKey(_ date: Date = Date()) -> String {
        let calendar = Calendar.current
        return String(format: "%04d-%02d-%02d", calendar.component(.year, from: date), calendar.component(.month, from: date), calendar.component(.day, from: date))
    }

    static func minutes(habitId: String, day: String = dayKey()) -> Int {
        loadMinutes()[day]?[habitId] ?? 0
    }

    /// Foreground time only grows during a day, so a later reading never lowers an earlier one.
    static func record(habitId: String, minutes: Int, day: String = dayKey()) {
        guard minutes > 0 else { return }
        var all = loadMinutes()
        var dayLog = all[day] ?? [:]
        dayLog[habitId] = max(dayLog[habitId] ?? 0, minutes)
        all[day] = dayLog
        let cutoff = dayKey(Calendar.current.date(byAdding: .day, value: -21, to: Date()) ?? Date())
        all = all.filter { $0.key >= cutoff }
        guard let data = try? JSONEncoder().encode(all) else { return }
        defaults.set(data, forKey: minutesKey)
    }

    static func isCleared(habitId: String, day: String = dayKey()) -> Bool {
        loadCleared()[day]?.contains(habitId) == true
    }

    static func setCleared(habitId: String, day: String = dayKey()) {
        var all = loadCleared()
        var ids = all[day] ?? []
        if !ids.contains(habitId) { ids.append(habitId) }
        all[day] = ids
        saveCleared(all)
    }

    static func clearCleared(habitId: String, day: String = dayKey()) {
        var all = loadCleared()
        all[day]?.removeAll { $0 == habitId }
        saveCleared(all)
    }

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: groupID) ?? .standard
    }

    private static func loadMinutes() -> [String: [String: Int]] {
        guard let data = defaults.data(forKey: minutesKey),
              let decoded = try? JSONDecoder().decode([String: [String: Int]].self, from: data) else { return [:] }
        return decoded
    }

    private static func loadCleared() -> [String: [String]] {
        guard let data = defaults.data(forKey: clearedKey),
              let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return decoded
    }

    private static func saveCleared(_ all: [String: [String]]) {
        guard let data = try? JSONEncoder().encode(all) else { return }
        defaults.set(data, forKey: clearedKey)
    }
}
