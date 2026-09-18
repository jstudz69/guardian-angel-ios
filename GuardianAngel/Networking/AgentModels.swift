import Foundation

struct AgentChatMessage: Codable, Equatable {
    var role: String
    var content: String
}

struct AgentChatRequest: Encodable {
    var messages: [AgentChatMessage]
    var appSummary: AgentAppSummary
}

struct AgentChatResponse: Decodable {
    var reply: String
    var actions: [AgentAction]
}

struct AgentAppSummary: Encodable {
    var monthKey: String
    var budgets: [AgentBudget]
    var routines: [AgentRoutine]
    var recentTransactions: [AgentTransaction]
    var categories: [AgentCategory]
    var canCreateCategories: Bool
    var supportedActions: [String]
    var calendarConnected: Bool
    var upcomingEvents: [AgentEvent]
    var health: HealthCoachSummary?
    var todaySchedule: AgentDaySchedule
    var tomorrowSchedule: AgentDaySchedule
    var financeAnalysis: AgentFinanceAnalysis
}

struct AgentBudget: Encodable {
    var category: String
    var monthlyLimit: Double
    var note: String?
}

struct AgentRoutine: Encodable {
    var name: String
    var `repeat`: String?
    var repeatWeekday: Int?
    var time: String?
    var period: String?
    var durationMinutes: Int?
    var location: String?
}

struct AgentTransaction: Encodable {
    var description: String
    var amount: Double
    var category: String
    var isIncome: Bool
    var date: String
}

struct AgentCategory: Encodable {
    var value: String
    var label: String
}

struct AgentEvent: Encodable {
    var summary: String
    var start: String
    var end: String
    var location: String?
    var allDay: Bool
    var calendarName: String?
}

struct AgentDaySchedule: Encodable {
    var date: String
    var items: [AgentDayItem]
    var goals: [AgentGoal]
    var appliedPlan: AgentAppliedPlan?
}

struct AgentDayItem: Encodable {
    var title: String
    var time: String?
    var durationMinutes: Int?
    var kind: String
    var location: String?
}

struct AgentGoal: Encodable {
    var title: String
    var progress: String?
}

struct AgentAppliedPlan: Encodable {
    var intensity: String
    var restMinutes: Int
    var goalMinutes: Int
}

struct AgentFinanceAnalysis: Encodable {
    var analysisDays: Int
    var periodLabel: String
    var periodStart: String
    var periodEnd: String
    var income: Double
    var totalSpend: Double
    var bankLinked: Bool
    var categories: [AgentSpendRow]
    var warnings: [String]
    var topTransactions: [AgentBankTx]
    var recentTransactions: [AgentBankTx]
    var incomeTransactions: [AgentBankTx]
    var transactionCount: Int
    var incomeTransactionCount: Int
}

struct AgentSpendRow: Encodable {
    var category: String
    var label: String
    var spent: Double
    var budget: Double?
    var budgetSource: String
    var pctOfBudget: Int?
    var pctOfIncome: Int?
    var statusTone: String
    var statusLabel: String
}

struct AgentBankTx: Encodable {
    var id: String
    var date: String
    var name: String
    var merchantName: String?
    var amount: Double
    var category: String
    var isIncome: Bool
}

struct CategoryAssignment: Equatable {
    var transactionId: String
    var category: String
}

enum AgentAction: Equatable {
    case setBudget(category: String, monthlyLimit: Double, note: String?)
    case createRoutine(name: String, habitType: String?, repeat: String, repeatWeekday: Int?, time: String?, durationMinutes: Int?, period: String?, note: String?)
    case addTransaction(description: String, amount: Double, category: String, isIncome: Bool)
    case createJournal(title: String?, body: String, mood: Int?)
    case logHabit(habitName: String, minutes: Int?, note: String?)
    case logFood(name: String, meal: String, calories: Double, proteinG: Double, carbsG: Double, fatG: Double, quantity: Double?, brand: String?, servingDescription: String?, foodId: String?, servingId: String?)
    case createCategory(label: String, id: String?, matchKeywords: [String]?)
    case reclassifyTransactions(assignments: [CategoryAssignment])
    case createCalendarEvent(summary: String, start: String, end: String, description: String?, location: String?, allDay: Bool, timeZone: String?)
    case applyDayPlan(intensity: String, date: String?)

    var typeName: String {
        switch self {
        case .setBudget: "set_budget"
        case .createRoutine: "create_routine"
        case .addTransaction: "add_transaction"
        case .createJournal: "create_journal"
        case .logHabit: "log_habit"
        case .logFood: "log_food"
        case .createCategory: "create_category"
        case .reclassifyTransactions: "reclassify_transactions"
        case .createCalendarEvent: "create_calendar_event"
        case .applyDayPlan: "apply_day_plan"
        }
    }

    var summary: String {
        switch self {
        case .setBudget(let category, let limit, let note):
            return "Set \(categoryLabel(category, custom: [])) budget to \(formatDollars(limit))\(note.map { " (\($0))" } ?? "")"
        case .createRoutine(let name, _, let pattern, let weekday, let time, let duration, let period, _):
            var parts = ["Create routine \"\(name)\""]
            if pattern == "weekly", let weekday {
                let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
                if weekday >= 0, weekday < names.count { parts.append("every \(names[weekday])") }
            } else if pattern != "none" {
                parts.append(pattern)
            }
            if let time { parts.append("at \(time)") }
            else if let period, period != "anytime" { parts.append(period) }
            if let duration { parts.append("for \(duration) min") }
            return parts.joined(separator: " · ")
        case .addTransaction(let description, let amount, let category, let isIncome):
            return isIncome
                ? "Log income: \(description) (\(formatDollars(amount)))"
                : "Log expense: \(description) — \(categoryLabel(category, custom: [])) (\(formatDollars(amount)))"
        case .createJournal(let title, _, _):
            return "New journal entry\(title.map { ": \"\($0)\"" } ?? "")"
        case .logHabit(let name, let minutes, _):
            return "Log \"\(name)\" for today\(minutes.map { " (\($0) min)" } ?? "")"
        case .logFood(let name, let meal, let calories, _, _, _, let quantity, let brand, _, _, _):
            let qty = (quantity ?? 1) != 1 ? "\(quantity ?? 1)× " : ""
            let brandBit = brand.map { " (\($0))" } ?? ""
            return "Log \(qty)\(name)\(brandBit) for \(meal) · \(Int(calories.rounded())) kcal"
        case .createCategory(let label, _, let keywords):
            let kw = (keywords?.isEmpty == false) ? " (match: \(keywords!.joined(separator: ", ")))" : ""
            return "Create category \"\(label)\"\(kw)"
        case .reclassifyTransactions(let assignments):
            return "Reclassify \(assignments.count) transaction\(assignments.count == 1 ? "" : "s")"
        case .createCalendarEvent(let summary, let start, _, _, _, let allDay, _):
            return "Create calendar event \"\(summary)\" (\(allDay ? String(start.prefix(10)) : start))"
        case .applyDayPlan(let intensity, let date):
            let label = intensity.capitalized
            return "Apply \(label) day plan\(date.map { " for \($0)" } ?? "")"
        }
    }
}

extension AgentAction: Decodable {
    private enum CodingKeys: String, CodingKey {
        case type, category, monthlyLimit, note, name, habitType, `repeat`, repeatWeekday
        case time, durationMinutes, period, description, amount, isIncome, title, body, mood
        case habitName, minutes, meal, calories, proteinG, carbsG, fatG, quantity, brand
        case servingDescription, foodId, servingId, label, id, matchKeywords, assignments
        case summary, start, end, location, allDay, timeZone, intensity, date
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "set_budget":
            self = .setBudget(
                category: try c.decode(String.self, forKey: .category),
                monthlyLimit: try c.decode(FlexNumber.self, forKey: .monthlyLimit).value,
                note: try c.decodeIfPresent(String.self, forKey: .note)
            )
        case "create_routine":
            self = .createRoutine(
                name: try c.decode(String.self, forKey: .name),
                habitType: try c.decodeIfPresent(String.self, forKey: .habitType),
                repeat: try c.decodeIfPresent(String.self, forKey: .repeat) ?? "daily",
                repeatWeekday: try c.decodeIfPresent(Int.self, forKey: .repeatWeekday),
                time: try c.decodeIfPresent(String.self, forKey: .time),
                durationMinutes: try c.decodeIfPresent(FlexNumber.self, forKey: .durationMinutes)?.intValue,
                period: try c.decodeIfPresent(String.self, forKey: .period),
                note: try c.decodeIfPresent(String.self, forKey: .note)
            )
        case "add_transaction":
            self = .addTransaction(
                description: try c.decode(String.self, forKey: .description),
                amount: try c.decode(FlexNumber.self, forKey: .amount).value,
                category: try c.decode(String.self, forKey: .category),
                isIncome: try c.decodeIfPresent(Bool.self, forKey: .isIncome) ?? false
            )
        case "create_journal":
            self = .createJournal(
                title: try c.decodeIfPresent(String.self, forKey: .title),
                body: try c.decode(String.self, forKey: .body),
                mood: try c.decodeIfPresent(Int.self, forKey: .mood)
            )
        case "log_habit":
            self = .logHabit(
                habitName: try c.decode(String.self, forKey: .habitName),
                minutes: try c.decodeIfPresent(FlexNumber.self, forKey: .minutes)?.intValue,
                note: try c.decodeIfPresent(String.self, forKey: .note)
            )
        case "log_food":
            self = .logFood(
                name: try c.decode(String.self, forKey: .name),
                meal: try c.decode(String.self, forKey: .meal),
                calories: try c.decode(FlexNumber.self, forKey: .calories).value,
                proteinG: try c.decodeIfPresent(FlexNumber.self, forKey: .proteinG)?.value ?? 0,
                carbsG: try c.decodeIfPresent(FlexNumber.self, forKey: .carbsG)?.value ?? 0,
                fatG: try c.decodeIfPresent(FlexNumber.self, forKey: .fatG)?.value ?? 0,
                quantity: try c.decodeIfPresent(FlexNumber.self, forKey: .quantity)?.value,
                brand: try c.decodeIfPresent(String.self, forKey: .brand),
                servingDescription: try c.decodeIfPresent(String.self, forKey: .servingDescription),
                foodId: try c.decodeIfPresent(String.self, forKey: .foodId),
                servingId: try c.decodeIfPresent(String.self, forKey: .servingId)
            )
        case "create_category":
            self = .createCategory(
                label: try c.decode(String.self, forKey: .label),
                id: try c.decodeIfPresent(String.self, forKey: .id),
                matchKeywords: try c.decodeIfPresent([String].self, forKey: .matchKeywords)
            )
        case "reclassify_transactions":
            struct Row: Decodable {
                var transactionId: String
                var category: String
            }
            let rows = try c.decode([Row].self, forKey: .assignments)
            self = .reclassifyTransactions(assignments: rows.map { CategoryAssignment(transactionId: $0.transactionId, category: $0.category) })
        case "create_calendar_event":
            self = .createCalendarEvent(
                summary: try c.decode(String.self, forKey: .summary),
                start: try c.decode(String.self, forKey: .start),
                end: try c.decode(String.self, forKey: .end),
                description: try c.decodeIfPresent(String.self, forKey: .description),
                location: try c.decodeIfPresent(String.self, forKey: .location),
                allDay: try c.decodeIfPresent(Bool.self, forKey: .allDay) ?? false,
                timeZone: try c.decodeIfPresent(String.self, forKey: .timeZone)
            )
        case "apply_day_plan":
            self = .applyDayPlan(
                intensity: try c.decodeIfPresent(String.self, forKey: .intensity) ?? "balanced",
                date: try c.decodeIfPresent(String.self, forKey: .date)
            )
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown action \(type)")
        }
    }
}

private struct FlexNumber: Decodable {
    var value: Double
    var intValue: Int { Int(value.rounded()) }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) { value = d; return }
        if let i = try? c.decode(Int.self) { value = Double(i); return }
        if let s = try? c.decode(String.self), let d = Double(s) { value = d; return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Expected a number")
    }
}

struct ChatMessage: Identifiable, Equatable {
    var id: String
    var role: String
    var text: String
    var pendingActions: [AgentAction]?
    var appliedSummaries: [String]?
    var planDate: String?
}

struct WellnessFactor: Codable, Equatable {
    var score: Int
    var label: String
    var note: String

    enum CodingKeys: String, CodingKey { case score, label, note }

    init(score: Int, label: String, note: String) {
        self.score = score
        self.label = label
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        score = Self.int(c, .score) ?? 0
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? ""
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
    }

    private static func int(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? c.decodeIfPresent(Double.self, forKey: key) { return Int(value.rounded()) }
        if let value = try? c.decodeIfPresent(String.self, forKey: key), let parsed = Int(value) { return parsed }
        return nil
    }
}

struct WellnessFactors: Codable, Equatable {
    var financial: WellnessFactor
    var mental: WellnessFactor
    var behavioral: WellnessFactor

    enum CodingKeys: String, CodingKey { case financial, mental, behavioral }

    init(financial: WellnessFactor, mental: WellnessFactor, behavioral: WellnessFactor) {
        self.financial = financial
        self.mental = mental
        self.behavioral = behavioral
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = WellnessFactor(score: 50, label: "Quiet", note: "Not enough signal yet.")
        financial = (try? c.decodeIfPresent(WellnessFactor.self, forKey: .financial)) ?? fallback
        mental = (try? c.decodeIfPresent(WellnessFactor.self, forKey: .mental)) ?? fallback
        behavioral = (try? c.decodeIfPresent(WellnessFactor.self, forKey: .behavioral)) ?? fallback
    }
}

struct WellnessProfile: Codable, Equatable {
    var version: Int?
    var updatedAt: String
    var dataFingerprint: String
    var contextFingerprint: String?
    var archetype: String
    var healthScore: Int
    var factors: WellnessFactors
    var connections: [String]
    var strengths: [String]
    var growthAreas: [String]
    var guidance: String
    var nextStep: String
    var localFallback: Bool?

    enum CodingKeys: String, CodingKey {
        case version, updatedAt, dataFingerprint, contextFingerprint, archetype, healthScore
        case factors, connections, strengths, growthAreas, guidance, nextStep, localFallback
    }

    init(
        version: Int? = 1,
        updatedAt: String,
        dataFingerprint: String,
        contextFingerprint: String? = nil,
        archetype: String,
        healthScore: Int,
        factors: WellnessFactors,
        connections: [String],
        strengths: [String],
        growthAreas: [String],
        guidance: String,
        nextStep: String,
        localFallback: Bool? = nil
    ) {
        self.version = version
        self.updatedAt = updatedAt
        self.dataFingerprint = dataFingerprint
        self.contextFingerprint = contextFingerprint
        self.archetype = archetype
        self.healthScore = healthScore
        self.factors = factors
        self.connections = connections
        self.strengths = strengths
        self.growthAreas = growthAreas
        self.guidance = guidance
        self.nextStep = nextStep
        self.localFallback = localFallback
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version)
        updatedAt = (try? c.decodeIfPresent(String.self, forKey: .updatedAt))
            ?? ISO8601DateFormatter().string(from: Date())
        dataFingerprint = (try? c.decodeIfPresent(String.self, forKey: .dataFingerprint)) ?? ""
        contextFingerprint = try c.decodeIfPresent(String.self, forKey: .contextFingerprint)
        archetype = (try? c.decodeIfPresent(String.self, forKey: .archetype)) ?? "Getting started"
        if let score = try? c.decodeIfPresent(Int.self, forKey: .healthScore) {
            healthScore = score
        } else if let score = try? c.decodeIfPresent(Double.self, forKey: .healthScore) {
            healthScore = Int(score.rounded())
        } else {
            healthScore = 0
        }
        factors = (try? c.decodeIfPresent(WellnessFactors.self, forKey: .factors))
            ?? WellnessFactors(
                financial: WellnessFactor(score: 50, label: "Quiet", note: "Not enough money signal yet."),
                mental: WellnessFactor(score: 50, label: "Quiet", note: "Not enough journal signal yet."),
                behavioral: WellnessFactor(score: 50, label: "Quiet", note: "Not enough habit signal yet.")
            )
        connections = Self.stringList(c, .connections)
        strengths = Self.stringList(c, .strengths)
        growthAreas = Self.stringList(c, .growthAreas)
        guidance = (try? c.decodeIfPresent(String.self, forKey: .guidance)) ?? ""
        nextStep = (try? c.decodeIfPresent(String.self, forKey: .nextStep)) ?? ""
        localFallback = try c.decodeIfPresent(Bool.self, forKey: .localFallback)
    }

    private static func stringList(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> [String] {
        if let rows = try? c.decodeIfPresent([String].self, forKey: key) { return rows }
        struct Loose: Decodable { var signal: String? }
        if let objects = try? c.decodeIfPresent([Loose].self, forKey: key) {
            return objects.compactMap(\.signal).filter { !$0.isEmpty }
        }
        return []
    }
}

struct WellnessAnalyzeRequest: Encodable {
    var snapshot: WellnessSnapshot
    var previousProfile: WellnessProfile?
}

struct WellnessAnalyzeResponse: Decodable {
    var profile: WellnessProfile

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let nested = try? c.decode(WellnessProfile.self, forKey: .profile) {
            profile = nested
            return
        }
        profile = try WellnessProfile(from: decoder)
    }

    private enum CodingKeys: String, CodingKey { case profile }
}

struct WellnessSnapshot: Encodable {
    var fingerprint: String
    var finance: WellnessFinance
    var journal: WellnessJournal
    var habits: WellnessHabits
    var goals: WellnessGoals
    var connections: [WellnessConnection]
    var health: WellnessHealth?
}

struct WellnessFinance: Encodable {
    var monthSpent: Double
    var monthIncome: Double
    var netCashflow: Double
    var savingsRate: Int?
    var txnCount: Int
    var spendVsPriorMonth: Int?
    var categories: [WellnessCatSpend]
    var budgets: [WellnessBudgetRow]
    var largestExpenses: [WellnessExpense]
}

struct WellnessCatSpend: Encodable {
    var cat: String
    var amount: Double
    var pctOfSpend: Int
}

struct WellnessBudgetRow: Encodable {
    var cat: String
    var spent: Double
    var limit: Double
    var pct: Int
    var overBudget: Bool
}

struct WellnessExpense: Encodable {
    var description: String
    var amount: Double
    var cat: String
    var date: String
}

struct WellnessJournal: Encodable {
    var entryCount: Int
    var avgMood7d: Double?
    var avgMood30d: Double?
    var moodTrend: String
    var moodVolatility: String
    var linkedReflections: Int
    var financeReflectionCount: Int
    var behaviorReflectionCount: Int
    var dualReflectionCount: Int
    var weeklyMood: [WellnessWeekMood]
    var recentEntries: [WellnessJournalEntry]
}

struct WellnessWeekMood: Encodable {
    var week: String
    var avgMood: Double
    var entries: Int
}

struct WellnessJournalEntry: Encodable {
    var date: String
    var mood: Int
    var moodLabel: String
    var title: String
    var snippet: String
}

struct WellnessHabits: Encodable {
    var defined: Int
    var positiveCount: Int
    var negativeCount: Int
    var loggedToday: Int
    var overTargetToday: Int
    var weeklyConsistency: Double
    var totalMinutesThisWeek: Int
    var items: [WellnessHabitItem]
}

struct WellnessHabitItem: Encodable {
    var name: String
    var type: String
    var todayMinutes: Int
    var weekMinutes: Int
    var daysLoggedThisWeek: Int
    var overTarget: Bool
    var weekAvgMinutes: Int
}

struct WellnessGoals: Encodable {
    var active: Int
    var completed: Int
    var activeGoals: [WellnessGoalRow]
}

struct WellnessGoalRow: Encodable {
    var title: String
    var source: String
    var progress: String
}

struct WellnessConnection: Encodable {
    var pillars: [String]
    var signal: String
    var severity: String
}

struct WellnessHealth: Encodable {
    var daysReporting: Int
    var lastNightSleepHours: Double?
    var avgSleepHours7d: Double?
    var avgSteps7d: Double?
    var avgExerciseMinutes7d: Double?
    var avgRestingHr7d: Double?
    var todaySteps: Double?
    var workouts7d: Int
    var flags: [String]
}

extension HealthCoachSummary: Encodable {
    enum CodingKeys: String, CodingKey {
        case connected, lastUploadedAt, daysReporting, today, lastNightSleepHours, avg7, avg30, workouts7d, flags
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(connected, forKey: .connected)
        try c.encodeIfPresent(lastUploadedAt, forKey: .lastUploadedAt)
        try c.encodeIfPresent(daysReporting, forKey: .daysReporting)
        try c.encodeIfPresent(today, forKey: .today)
        try c.encodeIfPresent(lastNightSleepHours, forKey: .lastNightSleepHours)
        try c.encodeIfPresent(avg7, forKey: .avg7)
        try c.encodeIfPresent(avg30, forKey: .avg30)
        try c.encodeIfPresent(workouts7d, forKey: .workouts7d)
        try c.encodeIfPresent(flags, forKey: .flags)
    }
}

extension HealthToday: Encodable {
    enum CodingKeys: String, CodingKey {
        case date, steps, activeEnergyKcal, exerciseMinutes, standHours, restingHeartRate, sleepAsleepMinutes, sleepInBedMinutes
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(date, forKey: .date)
        try c.encodeIfPresent(steps, forKey: .steps)
        try c.encodeIfPresent(activeEnergyKcal, forKey: .activeEnergyKcal)
        try c.encodeIfPresent(exerciseMinutes, forKey: .exerciseMinutes)
        try c.encodeIfPresent(standHours, forKey: .standHours)
        try c.encodeIfPresent(restingHeartRate, forKey: .restingHeartRate)
        try c.encodeIfPresent(sleepAsleepMinutes, forKey: .sleepAsleepMinutes)
        try c.encodeIfPresent(sleepInBedMinutes, forKey: .sleepInBedMinutes)
    }
}

extension HealthAverages: Encodable {
    enum CodingKeys: String, CodingKey {
        case daysWithData, steps, activeEnergyKcal, exerciseMinutes, sleepAsleepHours, restingHeartRate
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(daysWithData, forKey: .daysWithData)
        try c.encodeIfPresent(steps, forKey: .steps)
        try c.encodeIfPresent(activeEnergyKcal, forKey: .activeEnergyKcal)
        try c.encodeIfPresent(exerciseMinutes, forKey: .exerciseMinutes)
        try c.encodeIfPresent(sleepAsleepHours, forKey: .sleepAsleepHours)
        try c.encodeIfPresent(restingHeartRate, forKey: .restingHeartRate)
    }
}
