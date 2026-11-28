import Foundation
import WidgetKit

/// Numbers for the Infograph face. Corners are Tasks and Spend. Subdials are Due, Protein, Recovery, and Calories.
struct WatchFaceBoard: Codable, Equatable {
    var tasksDone: Int = 0
    var tasksTotal: Int = 0
    var nextTitle: String = ""
    var nextTime: String = ""
    var budgetPct: Int = 0
    var hasBudget: Bool = false
    var proteinG: Double = 0
    var proteinGoalG: Double = 140
    var strainPct: Int = 0
    var sleepPct: Int = 0
    var recoveryPct: Int = 0
    var strainTargetPct: Int = 0
    var eatenKcal: Int = 0
    var calorieGoal: Int = 2100

    static let empty = WatchFaceBoard()

    static let sample = WatchFaceBoard(
        tasksDone: 3,
        tasksTotal: 5,
        nextTitle: "Ship iOS v1",
        nextTime: "17:00",
        budgetPct: 108,
        hasBudget: true,
        proteinG: 145,
        proteinGoalG: 140,
        strainPct: 42,
        sleepPct: 81,
        recoveryPct: 88,
        strainTargetPct: 55,
        eatenKcal: 640,
        calorieGoal: 2100
    )
}

extension WatchFaceBoard {
    private enum Key: String, CodingKey {
        case tasksDone, tasksTotal, nextTitle, nextTime, budgetPct, hasBudget
        case proteinG, proteinGoalG, strainPct, sleepPct, recoveryPct, strainTargetPct
        case eatenKcal, calorieGoal, activeKcal, moveGoalKcal
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func flex<T: Decodable>(_ key: Key, _ fallback: T) -> T {
            (try? c.decode(T.self, forKey: key)) ?? fallback
        }
        tasksDone = flex(.tasksDone, 0)
        tasksTotal = flex(.tasksTotal, 0)
        nextTitle = flex(.nextTitle, "")
        nextTime = flex(.nextTime, "")
        budgetPct = flex(.budgetPct, 0)
        hasBudget = flex(.hasBudget, false)
        proteinG = flex(.proteinG, 0)
        proteinGoalG = flex(.proteinGoalG, 140)
        strainPct = flex(.strainPct, 0)
        sleepPct = flex(.sleepPct, 0)
        recoveryPct = flex(.recoveryPct, 0)
        strainTargetPct = flex(.strainTargetPct, 0)
        eatenKcal = flex(.eatenKcal, flex(.activeKcal, 0))
        calorieGoal = flex(.calorieGoal, flex(.moveGoalKcal, 2100))
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(tasksDone, forKey: .tasksDone)
        try c.encode(tasksTotal, forKey: .tasksTotal)
        try c.encode(nextTitle, forKey: .nextTitle)
        try c.encode(nextTime, forKey: .nextTime)
        try c.encode(budgetPct, forKey: .budgetPct)
        try c.encode(hasBudget, forKey: .hasBudget)
        try c.encode(proteinG, forKey: .proteinG)
        try c.encode(proteinGoalG, forKey: .proteinGoalG)
        try c.encode(strainPct, forKey: .strainPct)
        try c.encode(sleepPct, forKey: .sleepPct)
        try c.encode(recoveryPct, forKey: .recoveryPct)
        try c.encode(strainTargetPct, forKey: .strainTargetPct)
        try c.encode(eatenKcal, forKey: .eatenKcal)
        try c.encode(calorieGoal, forKey: .calorieGoal)
    }
}

/// The home-screen reading the app writes and the widget draws.
struct WidgetSnapshot: Codable, Equatable {
    var day: String
    var score: Int?
    var archetype: String
    var pillars: Int
    var habitsDone: Int
    var habitsTotal: Int
    var streak: Int
    var signals: [WidgetSignal]
    var rows: [WidgetScheduleRow]
    var face: WatchFaceBoard? = nil
    /// Days cleared in the current week, out of 7.
    var weekDone: Int? = nil
    var weekTotal: Int? = nil
    var stake: WidgetStake? = nil
    var spend: WidgetSpend? = nil
    var commitment: WidgetCommitment? = nil
    var budgets: [WidgetBudgetLine]? = nil

    func signal(_ id: String) -> WidgetSignal? {
        signals.first { $0.id == id }
    }

    /// The next rows from `date`: still ahead, or a completed row whose window has not ended. When the day is done, the last few stay so the card is not blank.
    func visibleRows(at date: Date, limit: Int = 6) -> [WidgetScheduleRow] {
        guard day == WidgetDay.key(date) else { return [] }
        let minute = WidgetDay.minute(date)
        let stillRelevant = rows.filter { row in
            if row.completed {
                guard let end = row.endMinute else { return false }
                return end > minute
            }
            return true
        }
        let upcoming = stillRelevant.filter { row in
            guard let start = row.startMinute else { return true }
            return start >= minute || (row.endMinute ?? start) > minute
        }
        let source = upcoming.isEmpty ? stillRelevant : upcoming
        if source.isEmpty { return Array(rows.suffix(min(limit, rows.count))) }
        return Array(source.prefix(limit))
    }
}

struct WidgetSignal: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var badge: String
    var detail: String
    var value: String
    var delta: String
    var mark: String
    var tone: String
    var valueTone: String
}

struct WidgetScheduleRow: Codable, Equatable, Identifiable {
    var id: String
    var time: String
    var title: String
    var status: String
    var completed: Bool
    var tone: String
    var startMinute: Int?
    var endMinute: Int?
    var durationMinutes: Int? = nil
}

struct WidgetStake: Codable, Equatable {
    var amount: String
    var daysLeft: Int?
    var locked: Bool
    var title: String
}

struct WidgetSpend: Codable, Equatable {
    var percent: Int
    var hasCap: Bool
    var over: Bool
    var watch: Bool
    var spent: String
    var limit: String
    var delta: String
    var pace: String
}

struct WidgetCommitment: Codable, Equatable {
    var title: String
    var done: Int
    var total: Int
    var target: String
    var daysLeft: Int?
}

struct WidgetBudgetLine: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var spentLabel: String
    var limitLabel: String
    var percent: Int
    var tone: String
    var mark: String
    var share: Double
}

enum WidgetDay {
    static func key(_ date: Date = Date()) -> String {
        let calendar = Calendar.current
        return String(
            format: "%04d-%02d-%02d",
            calendar.component(.year, from: date),
            calendar.component(.month, from: date),
            calendar.component(.day, from: date)
        )
    }

    static func minute(_ date: Date) -> Int {
        let calendar = Calendar.current
        return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    static func date(on day: Date, minute: Int) -> Date? {
        let calendar = Calendar.current
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = minute / 60
        parts.minute = minute % 60
        parts.second = 0
        return calendar.date(from: parts)
    }
}

enum WidgetSnapshotStore {
    static let kind = "TrellisBoard"
    static let faceKinds = ["TasksDial", "SpendDial", "DueDial", "ProteinDial", "RecoveryDial", "CaloriesDial"]
    static let groupID = "group.com.guardianangel.ios"
    private static let key = "widget.board"
    private static let faceKey = "widget.face"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: groupID) ?? .standard
    }

    static func load() -> WidgetSnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    static func save(_ snapshot: WidgetSnapshot) {
        guard load() != snapshot, let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func clear() {
        guard defaults.object(forKey: key) != nil else { return }
        defaults.removeObject(forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Watch app writes the phone's board into the watch app group and refreshes the face.
    static func writeBoard(_ snapshot: WidgetSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
        if let face = snapshot.face {
            writeFace(face)
        } else {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    static func loadFace() -> WatchFaceBoard? {
        if let data = defaults.data(forKey: faceKey),
           let face = try? JSONDecoder().decode(WatchFaceBoard.self, from: data) {
            return face
        }
        return load()?.face
    }

    /// Writes a phone payload when it actually changes, so a timeline refresh cannot loop.
    @discardableResult
    static func applyFaceContext(_ context: [String: Any]) -> Bool {
        if context["cleared"] as? Bool == true {
            guard defaults.object(forKey: faceKey) != nil else { return false }
            clearFace()
            return true
        }
        guard let data = context["face"] as? Data ?? context["board"] as? Data,
              let face = decodeFace(data) else { return false }
        guard loadFace() != face else { return false }
        writeFace(face)
        return true
    }

    private static func decodeFace(_ data: Data) -> WatchFaceBoard? {
        if let face = try? JSONDecoder().decode(WatchFaceBoard.self, from: data) {
            return face
        }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data).face
    }

    static func writeFace(_ face: WatchFaceBoard) {
        guard let data = try? JSONEncoder().encode(face) else { return }
        defaults.set(data, forKey: faceKey)
        defaults.synchronize()
        for kind in faceKinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    static func clearFace() {
        defaults.removeObject(forKey: faceKey)
        defaults.synchronize()
        for kind in faceKinds {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }
}
