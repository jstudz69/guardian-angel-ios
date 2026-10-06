import Foundation

struct AppliedDayPlan: Equatable {
    var date: String
    var intensity: String
    var restMinutes: Int
    var goalMinutes: Int
    var blocks: [DayPlanBlock]
}

struct HealthCoachSummary {
    var connected: Bool = false
    var lastNightSleepHours: Double? = nil
    var flags: [String]? = nil
}
