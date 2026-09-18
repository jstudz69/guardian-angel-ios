import Foundation

func newId() -> String {
    "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(7).lowercased())"
}

func dateKey(_ date: Date = Date()) -> String {
    let c = Calendar.current
    let y = c.component(.year, from: date)
    let m = c.component(.month, from: date)
    let d = c.component(.day, from: date)
    return String(format: "%04d-%02d-%02d", y, m, d)
}

func addDays(_ key: String, _ delta: Int) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.dateFormat = "yyyy-MM-dd"
    guard let date = formatter.date(from: key) else { return key }
    return dateKey(Calendar.current.date(byAdding: .day, value: delta, to: date) ?? date)
}

func lastNDaysRange(_ days: Int, now: Date = Date()) -> (start: String, end: String) {
    let end = dateKey(now)
    let startDate = Calendar.current.date(byAdding: .day, value: -(days - 1), to: now) ?? now
    return (dateKey(startDate), end)
}

func inRange(_ date: String, start: String, end: String) -> Bool {
    let day = String(date.prefix(10))
    return day >= start && day <= end
}

func formatDollars(_ amount: Double, cents: Bool = false) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = "USD"
    formatter.currencySymbol = "$"
    formatter.maximumFractionDigits = cents ? 2 : 0
    formatter.minimumFractionDigits = cents ? 2 : 0
    formatter.negativePrefix = "−$"
    formatter.positivePrefix = "$"
    return formatter.string(from: NSNumber(value: amount)) ?? (amount < 0 ? "−$\(Int(abs(amount)))" : "$\(Int(amount))")
}

func parseDateKey(_ key: String?) -> Date? {
    guard let key, key.count >= 10 else { return nil }
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: String(key.prefix(10)))
}

func weekdayName(_ weekday: Int) -> String {
    let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    guard weekday >= 0, weekday < names.count else { return "Sunday" }
    return names[weekday]
}

enum Mood: Int, Codable, CaseIterable, Identifiable {
    case struggling = 1, low = 2, okay = 3, good = 4, great = 5
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .struggling: "Struggling"
        case .low: "Low"
        case .okay: "Okay"
        case .good: "Good"
        case .great: "Great"
        }
    }

    static let composer: [Mood] = [.low, .okay, .good, .great]
}

enum MealType: String, CaseIterable, Identifiable, Codable {
    case breakfast, lunch, dinner, snack
    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    static func forHour(_ date: Date = Date()) -> MealType {
        let h = Calendar.current.component(.hour, from: date)
        if h < 11 { return .breakfast }
        if h < 15 { return .lunch }
        if h < 21 { return .dinner }
        return .snack
    }
}

enum RepeatPattern: String, Codable, Hashable, CaseIterable {
    case none, daily, weekdays, weekly, custom
}

enum HabitKind: String, Codable, CaseIterable {
    case positive, negative
}

enum DayPeriod: String, Codable, CaseIterable, Identifiable {
    case morning, afternoon, evening, anytime
    var id: String { rawValue }
    var label: String {
        switch self {
        case .morning: "Morning"
        case .afternoon: "Afternoon"
        case .evening: "Evening"
        case .anytime: "Any time"
        }
    }
}

enum TaskPriority: String, Codable, CaseIterable, Identifiable {
    case low, medium, high
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

struct Subtask: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var done: Bool
}

struct JournalEntry: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var body: String
    var mood: Int
    var createdAt: String
    var updatedAt: String
    var moodLabel: String { Mood(rawValue: mood)?.label ?? "Okay" }
}

struct MoneyTransaction: Identifiable, Hashable, Codable {
    var id: String
    var amount: Double
    var description: String
    var category: String
    var date: String
    var isIncome: Bool
}

struct CategoryAllocation: Identifiable, Hashable, Codable {
    var id: String
    var category: String
    var amount: Double
}

struct TransactionSplit: Identifiable, Hashable, Codable {
    var id: String
    var allocations: [CategoryAllocation]

    var total: Double { allocations.reduce(0) { $0 + $1.amount } }

    func amount(in category: String) -> Double {
        allocations.filter { $0.category == category }.reduce(0) { $0 + $1.amount }
    }
}

struct GoalPlanStep: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var detail: String?
    var done: Bool
}

struct GoalPlan: Identifiable, Hashable, Codable {
    var id: String
    var steps: [GoalPlanStep]
    var createdAt: String

    var completedCount: Int { steps.filter(\.done).count }
}

struct Budget: Identifiable, Hashable, Codable {
    var id: String
    var category: String
    var monthlyLimit: Double
    var note: String?
}

struct CustomCategory: Identifiable, Hashable, Codable {
    var id: String
    var label: String
}

struct Habit: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var type: HabitKind
    var note: String?
    var `repeat`: RepeatPattern
    var repeatWeekday: Int?
    var repeatWeekdays: [Int]
    var time: String?
    var durationMinutes: Int?
    var period: String?
    var location: String?
    var createdAt: String?
    var targetMinutesPerDay: Int? = nil
    var timesPerDay: Int? = nil
    var reminder: String? = nil
    var subtasks: [Subtask] = []
    var tags: [String] = []
    var priority: TaskPriority = .medium
    var goalId: String? = nil

    var focusSettings: FocusSettings? { FocusSettings.parse(from: note) }
    var userNote: String? { FocusSettings.stripped(note) }
    var resolvedPeriod: DayPeriod { periodFromFields(time: time, period: period) }
}

struct ActivityItem: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var note: String?
    var dueDate: String?
    var `repeat`: RepeatPattern
    var repeatWeekday: Int?
    var repeatWeekdays: [Int]
    var time: String?
    var durationMinutes: Int?
    var period: String?
    var location: String?
    var bucket: String
    var createdAt: String
    var timesPerDay: Int? = nil
    var reminder: String? = nil
    var subtasks: [Subtask] = []
    var tags: [String] = []
    var priority: TaskPriority = .medium
    var goalId: String? = nil

    var focusSettings: FocusSettings? { FocusSettings.parse(from: note) }
    var userNote: String? { FocusSettings.stripped(note) }
    var resolvedPeriod: DayPeriod { periodFromFields(time: time, period: period) }
}

struct DayCompletion: Identifiable, Hashable, Codable {
    var id: String
    var kind: String
    var refId: String
    var date: String
}

struct GoalReflection: Hashable, Codable, Equatable {
    var importance: String?
    var gains: String?
    var price: String?
    var risks: String?
    var obstacles: String?
}

struct Goal: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var currentValue: Double
    var targetValue: Double?
    var completed: Bool
    var description: String? = nil
    var source: String = "behavior"
    var unit: String? = nil
    var dueDate: String? = nil
    var startDate: String? = nil
    var startingValue: Double? = nil
    var project: String? = nil
    var reflection: GoalReflection? = nil
    var createdAt: String = ""
    var imageColor: String? = nil
}

struct FoodLog: Identifiable, Hashable, Codable {
    var id: String
    var date: String
    var meal: MealType
    var foodId: String
    var servingId: String
    var name: String
    var brand: String?
    var servingDescription: String
    var quantity: Double
    var calories: Double
    var proteinG: Double
    var carbsG: Double
    var fatG: Double
    var loggedAt: String
}

struct UserProfile: Hashable {
    var id: String
    var name: String
    var email: String
    var createdAt: String
}

struct AppData: Codable, Equatable {
    var journalEntries: [JournalEntry] = []
    var transactions: [MoneyTransaction] = []
    var customCategories: [CustomCategory] = []
    var budgets: [Budget] = []
    var habits: [Habit] = []
    var activities: [ActivityItem] = []
    var dayCompletions: [DayCompletion] = []
    var goals: [Goal] = []
    var foodLogs: [FoodLog] = []
    var categoryRules: [CategoryRule] = []
    var transactionOverrides: [TransactionCategoryOverride] = []
    var transactionSplits: [TransactionSplit] = []
    var dismissedRecurring: [String] = []
    var goalPlans: [GoalPlan] = []
    var weeklyCheckInWeekday: Int = 0
}

enum SpendCategory: String, CaseIterable, Identifiable {
    case housing, food, transport, health, entertainment, shopping, utilities, financial, income, other, uncategorized
    var id: String { rawValue }
    var label: String {
        switch self {
        case .housing: "Housing"
        case .food: "Food"
        case .transport: "Transport"
        case .health: "Health"
        case .entertainment: "Entertainment"
        case .shopping: "Shopping"
        case .utilities: "Utilities"
        case .financial: "Financial"
        case .income: "Income"
        case .other: "Other"
        case .uncategorized: "Uncategorized"
        }
    }
}

func categoryLabel(_ id: String, custom: [CustomCategory]) -> String {
    if let builtin = SpendCategory(rawValue: id) { return builtin.label }
    return custom.first(where: { $0.id == id })?.label ?? id
}

struct DayItem: Identifiable {
    var id: String
    var kind: String
    var title: String
    var time: String?
    var location: String?
    var completed: Bool
    var completable: Bool = true
    var durationMinutes: Int? = nil
    var parentId: String? = nil
    var parentKind: String? = nil
    var sprintIndex: Int? = nil
    var sprintTotal: Int? = nil
    var identity: String { "\(kind)-\(id)" }
}

func weekday(of key: String) -> Int {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.dateFormat = "yyyy-MM-dd"
    guard let date = formatter.date(from: key) else { return 0 }
    return Calendar(identifier: .gregorian).component(.weekday, from: date) - 1
}

func minutesFromClock(_ time: String?) -> Int? {
    guard let time, time.count >= 4 else { return nil }
    let parts = time.split(separator: ":")
    guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
    return hour * 60 + minute
}

func clockFromMinutes(_ minutes: Int) -> String {
    let wrapped = ((minutes % 1440) + 1440) % 1440
    return String(format: "%02d:%02d", wrapped / 60, wrapped % 60)
}

func periodFromFields(time: String?, period: String?) -> DayPeriod {
    if let hour = time.flatMap({ Int($0.prefix(2)) }) {
        if hour < 12 { return .morning }
        if hour < 17 { return .afternoon }
        return .evening
    }
    return DayPeriod(rawValue: period ?? "") ?? .anytime
}

func repeatLabel(_ pattern: RepeatPattern, weekday: Int?, weekdays: [Int]) -> String {
    switch pattern {
    case .none: return "One time"
    case .daily: return "Every day"
    case .weekdays: return "Every weekday"
    case .weekly:
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        if let weekday, weekday >= 0, weekday < names.count { return "Every \(names[weekday])" }
        return "Weekly"
    case .custom:
        if weekdays.isEmpty { return "Select days" }
        if weekdays.count == 7 { return "Every day" }
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        if weekdays.count == 5, weekdays.allSatisfy({ $0 >= 1 && $0 <= 5 }) { return "Weekdays" }
        return weekdays.sorted().compactMap { names.indices.contains($0) ? names[$0] : nil }.joined(separator: ", ")
    }
}

func parseDurationInput(_ raw: String) -> Int? {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !text.isEmpty else { return nil }
    if let match = text.range(of: #"^(\d+)\s*h(?:\s*(\d+)\s*m)?$"#, options: .regularExpression) {
        let parts = String(text[match]).split { !$0.isNumber }.compactMap { Int($0) }
        let hours = parts.first ?? 0
        let mins = parts.count > 1 ? parts[1] : 0
        let total = hours * 60 + mins
        return total > 0 ? total : nil
    }
    if let match = text.range(of: #"^(\d+):(\d{1,2})$"#, options: .regularExpression) {
        let parts = String(text[match]).split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        let total = parts[0] * 60 + parts[1]
        return total > 0 ? total : nil
    }
    if let match = text.range(of: #"^(\d+)\s*m?$"#, options: .regularExpression) {
        let total = Int(text[match].filter(\.isNumber)) ?? 0
        return total > 0 ? total : nil
    }
    return nil
}

func formatDurationMinutes(_ minutes: Int?) -> String {
    guard let minutes, minutes > 0 else { return "" }
    if minutes < 60 { return "\(minutes)m" }
    let hours = minutes / 60
    let mins = minutes % 60
    return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h"
}

func matchesSchedule(repeat pattern: RepeatPattern, date: String, weekdayTarget: Int?, weekdays: [Int], dueDate: String?) -> Bool {
    switch pattern {
    case .none:
        return dueDate == date
    case .daily:
        return true
    case .weekdays:
        let day = weekday(of: date)
        return day >= 1 && day <= 5
    case .weekly:
        let target = weekdayTarget ?? weekday(of: dueDate ?? date)
        return weekday(of: date) == target
    case .custom:
        let days = weekdays.isEmpty ? (weekdayTarget.map { [$0] } ?? []) : weekdays
        return days.contains(weekday(of: date))
    }
}

func buildMyDayItems(from data: AppData, date: String, plan: AppliedDayPlan? = nil, events: [CalendarEvent] = []) -> [DayItem] {
    let restBusy = reservedRestWindows(data: data, plan: plan, date: date)
    let routines = data.habits
        .filter { matchesSchedule(repeat: $0.repeat, date: date, weekdayTarget: $0.repeatWeekday, weekdays: $0.repeatWeekdays, dueDate: nil) }
        .flatMap { habit in
            scheduledItems(
                id: habit.id,
                kind: "routine",
                title: habit.name,
                time: habit.time,
                durationMinutes: habit.durationMinutes,
                location: habit.location,
                settings: habit.focusSettings,
                date: date,
                data: data,
                events: events,
                extraBusy: restBusy.filter { $0.id != habit.id }.map { ($0.start, $0.end) }
            )
        }
    let todos = data.activities
        .filter { $0.bucket != "someday" }
        .filter { !DayPlanEngine.isPlanGenerated($0) }
        .filter { matchesSchedule(repeat: $0.repeat, date: date, weekdayTarget: $0.repeatWeekday, weekdays: $0.repeatWeekdays, dueDate: $0.dueDate) }
        .flatMap { activity in
            scheduledItems(
                id: activity.id,
                kind: "activity",
                title: activity.title,
                time: activity.time,
                durationMinutes: activity.durationMinutes,
                location: activity.location,
                settings: activity.focusSettings,
                date: date,
                data: data,
                events: events,
                extraBusy: restBusy.filter { $0.id != activity.id }.map { ($0.start, $0.end) }
            )
        }
    let planned = (plan?.blocks ?? []).map { block in
            DayItem(
                id: block.id,
                kind: "plan",
                title: block.title,
                time: block.time,
                location: block.location,
                completed: data.dayCompletions.contains { $0.kind == "plan" && $0.refId == block.id && $0.date == date },
                durationMinutes: block.minutes
            )
    }
    let meetings = events.filter { $0.localDayKey == date }.map { event in
        DayItem(
            id: event.id,
            kind: "calendar",
            title: event.summary,
            time: event.clockTime,
            location: event.location,
            completed: false,
            completable: false,
            durationMinutes: event.durationMinutes
        )
    }
    return (routines + todos + planned + meetings).sorted { ($0.time ?? "99") < ($1.time ?? "99") }
}

private func reservedRestWindows(data: AppData, plan: AppliedDayPlan?, date: String) -> [(id: String, start: Int, end: Int)] {
    var busy: [(id: String, start: Int, end: Int)] = []

    func add(id: String, title: String, time: String?, minutes: Int?) {
        guard FocusEngine.isRestOverride(title), let start = minutesFromClock(time) else { return }
        busy.append((id, start, start + max(1, minutes ?? 30)))
    }

    for block in plan?.blocks ?? [] {
        add(id: block.id, title: block.title, time: block.time, minutes: block.minutes)
    }
    for habit in data.habits {
        guard matchesSchedule(
            repeat: habit.repeat,
            date: date,
            weekdayTarget: habit.repeatWeekday,
            weekdays: habit.repeatWeekdays,
            dueDate: nil
        ) else { continue }
        add(id: habit.id, title: habit.name, time: habit.time, minutes: habit.durationMinutes)
    }
    for activity in data.activities where !DayPlanEngine.isPlanGenerated(activity) && activity.bucket != "someday" {
        guard matchesSchedule(
            repeat: activity.repeat,
            date: date,
            weekdayTarget: activity.repeatWeekday,
            weekdays: activity.repeatWeekdays,
            dueDate: activity.dueDate
        ) else { continue }
        add(id: activity.id, title: activity.title, time: activity.time, minutes: activity.durationMinutes)
    }
    return busy
}

private func scheduledItems(
    id: String,
    kind: String,
    title: String,
    time: String?,
    durationMinutes: Int?,
    location: String?,
    settings: FocusSettings?,
    date: String,
    data: AppData,
    events: [CalendarEvent],
    extraBusy: [(Int, Int)]
) -> [DayItem] {
    let parentDone = data.dayCompletions.contains { $0.kind == kind && $0.refId == id && $0.date == date }
    if let settings, let time, minutesFromClock(time) != nil {
        let window = max(FocusEngine.minimumFocusMinutes, durationMinutes ?? FocusEngine.defaultWindowMinutes)
        let blocks = FocusEngine.blocks(
            title: title,
            parentId: id,
            startClock: time,
            durationMinutes: window,
            settings: settings,
            events: events,
            extraBusy: extraBusy,
            date: date
        )
        if !blocks.isEmpty {
            let sprintTotal = blocks.filter { $0.kind == .focus }.count
            return blocks.map { block in
                let sprintDone = data.dayCompletions.contains { $0.kind == "focus" && $0.refId == block.id && $0.date == date }
                return DayItem(
                    id: block.id,
                    kind: block.kind.rawValue,
                    title: block.title,
                    time: block.time,
                    location: location,
                    completed: parentDone || sprintDone,
                    completable: block.kind == .focus,
                    durationMinutes: block.minutes,
                    parentId: id,
                    parentKind: kind,
                    sprintIndex: block.sprintIndex,
                    sprintTotal: sprintTotal
                )
            }
        }
    }
    return [
        DayItem(
            id: id,
            kind: kind,
            title: title,
            time: time,
            location: location,
            completed: parentDone,
            durationMinutes: durationMinutes
        )
    ]
}

func isActivityCompleted(_ activity: ActivityItem, in data: AppData) -> Bool {
    data.dayCompletions.contains { $0.kind == "activity" && $0.refId == activity.id }
}

func activityListMeta(_ activity: ActivityItem) -> String {
    if activity.bucket == "someday" && activity.repeat == .none { return "Someday" }
    if let due = activity.dueDate, activity.repeat == .none {
        return shortDateLabel(due)
    }
    return repeatLabel(activity.repeat, weekday: activity.repeatWeekday, weekdays: activity.repeatWeekdays)
}

func shortDateLabel(_ key: String) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    guard let date = formatter.date(from: String(key.prefix(10))) else { return key }
    return date.formatted(.dateTime.month(.abbreviated).day().year())
}

func collapsedScheduleItems(_ items: [DayItem]) -> [DayItem] {
    let groups = Dictionary(grouping: items.filter { $0.kind == "focus" }, by: { $0.parentId ?? $0.id })
    var seen = Set<String>()
    var result: [DayItem] = []
    for item in items {
        if item.kind == "rest" || item.kind == "break" { continue }
        if item.kind == "focus" {
            let key = item.parentId ?? item.id
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            let sprints = (groups[key] ?? []).sorted { ($0.time ?? "") < ($1.time ?? "") }
            guard let first = sprints.first else { continue }
            var collapsed = first
            collapsed.id = key
            collapsed.kind = item.parentKind ?? "routine"
            collapsed.title = first.title
            collapsed.completed = sprints.allSatisfy(\.completed)
            collapsed.completable = true
            collapsed.durationMinutes = sprints.reduce(0) { $0 + ($1.durationMinutes ?? 0) }
            collapsed.parentId = nil
            collapsed.sprintIndex = nil
            collapsed.sprintTotal = sprints.count
            result.append(collapsed)
            continue
        }
        result.append(item)
    }
    return result
}

func dayProgress(from items: [DayItem]) -> (done: Int, total: Int) {
    let units = collapsedScheduleItems(items).filter(\.completable)
    return (units.filter(\.completed).count, units.count)
}

struct FoodTotals {
    var calories = 0.0
    var proteinG = 0.0
    var carbsG = 0.0
    var fatG = 0.0
    var count = 0
}

func dailyFoodTotals(_ logs: [FoodLog], date: String) -> FoodTotals {
    logs.filter { $0.date == date }.reduce(into: FoodTotals()) { acc, entry in
        let q = entry.quantity == 0 ? 1 : entry.quantity
        acc.calories += entry.calories * q
        acc.proteinG += entry.proteinG * q
        acc.carbsG += entry.carbsG * q
        acc.fatG += entry.fatG * q
        acc.count += 1
    }
}

func habitStreak(from data: AppData, today: String) -> Int {
    var streak = 0
    var day = today
    for _ in 0 ..< 21 {
        let items = collapsedScheduleItems(buildMyDayItems(from: data, date: day)).filter(\.completable)
        if items.isEmpty {
            day = addDays(day, -1)
            continue
        }
        if items.contains(where: \.completed) == false { break }
        if items.allSatisfy(\.completed) {
            streak += 1
        } else {
            break
        }
        day = addDays(day, -1)
    }
    return streak
}

func blankFoodDaysThisMonth(_ dates: [String], today: String) -> Int {
    let month = String(today.prefix(7))
    let logged = Set(dates.filter { $0.hasPrefix(month) })
    let dayNum = Int(today.suffix(2)) ?? 1
    return (1 ... dayNum).reduce(0) { count, d in
        logged.contains(String(format: "%@-%02d", month, d)) ? count : count + 1
    }
}

func daysLeftInMonth(_ date: Date = Date()) -> Int {
    let last = Calendar.current.range(of: .day, in: .month, for: date)?.count ?? 30
    return max(0, last - Calendar.current.component(.day, from: date))
}

func monthLabel(_ date: Date = Date()) -> String {
    date.formatted(.dateTime.month(.wide))
}

func itemPeriod(_ item: DayItem) -> String {
    if let time = item.time, time.count >= 2, let hour = Int(time.prefix(2)) {
        if hour < 12 { return "Morning" }
        if hour < 17 { return "Afternoon" }
        return "Evening"
    }
    return "Anytime"
}

enum MacroGoals {
    static let calories = 2100.0
    static let proteinG = 140.0
    static let carbsG = 230.0
    static let fatG = 70.0
}

func generateGoalPlan(for goal: Goal) -> GoalPlan {
    let unit = goal.unit?.trimmingCharacters(in: .whitespacesAndNewlines)
    let unitLabel = (unit?.isEmpty == false) ? " \(unit!)" : ""
    let start = goal.startingValue ?? 0
    let current = goal.currentValue
    let target = goal.targetValue
    let startDate = parseDateKey(goal.startDate) ?? Date()
    let due = parseDateKey(goal.dueDate)
    let daySpan = due.map { max(7, Calendar.current.dateComponents([.day], from: startDate, to: $0).day ?? 28) } ?? 28
    let weeks = max(3, min(8, Int((Double(daySpan) / 7).rounded())))

    var steps: [GoalPlanStep] = [
        GoalPlanStep(
            id: newId(),
            title: "Win #1 — show up once",
            detail: "Spend 10 focused minutes on “\(goal.title)” this week. That’s the whole job.",
            done: false
        ),
        GoalPlanStep(
            id: newId(),
            title: "Win #2 — attach a cue",
            detail: "Link a short routine to this goal so it lands on My Day instead of living in your head.",
            done: false
        )
    ]

    if let target, target > start {
        let remaining = max(0, target - current)
        let chunk = remaining / Double(weeks)
        for week in 1 ... weeks {
            let mark = current + chunk * Double(week)
            steps.append(
                GoalPlanStep(
                    id: newId(),
                    title: "Week \(week) — \(formatGoalNumber(mark))\(unitLabel)",
                    detail: "A little victory: move from \(formatGoalNumber(current)) toward \(formatGoalNumber(target))\(unitLabel). Don’t chase the whole number this week.",
                    done: false
                )
            )
        }
    } else {
        let beats = [
            "Pick the smallest version you can finish in 15 minutes.",
            "Repeat that small version on three different days.",
            "Tell Guardian what got in the way — then shrink the next step.",
            "Stack one recovery day so the plan doesn’t over-schedule you."
        ]
        for (index, beat) in beats.enumerated() {
            steps.append(
                GoalPlanStep(
                    id: newId(),
                    title: "Win #\(index + 3)",
                    detail: beat,
                    done: false
                )
            )
        }
    }

    steps.append(
        GoalPlanStep(
            id: newId(),
            title: "Weekly check-in",
            detail: "On \(weekdayName(0)), look at what actually happened and keep only the steps that still fit your week.",
            done: false
        )
    )

    return GoalPlan(id: goal.id, steps: steps, createdAt: ISO8601DateFormatter().string(from: Date()))
}

func formatGoalNumber(_ value: Double) -> String {
    value == value.rounded() ? String(Int(value)) : String(format: "%g", value)
}

func routinesLinked(to goalId: String, in data: AppData) -> [Habit] {
    data.habits.filter { $0.goalId == goalId }
}

func activitiesLinked(to goalId: String, in data: AppData) -> [ActivityItem] {
    data.activities.filter { $0.goalId == goalId }
}

enum DateKey {
    static func local(_ date: Date = .now) -> String { dateKey(date) }
    static func month(_ date: Date = .now) -> String { String(dateKey(date).prefix(7)) }
    static func daysLeftInMonth(_ date: Date = .now) -> Int {
        let last = Calendar.current.range(of: .day, in: .month, for: date)?.count ?? 30
        return max(0, last - Calendar.current.component(.day, from: date))
    }
}

enum Formatters {
    static func dollars(_ amount: Double) -> String { formatDollars(amount) }

    static func clock(_ date: Date = .now) -> String {
        let day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        return "\(day) · \(time)"
    }

    static func shortDay(_ iso: String) -> String {
        let prefix = String(iso.prefix(10))
        let parts = prefix.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              let date = Calendar.current.date(from: DateComponents(year: y, month: m, day: d))
        else { return prefix }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func newID() -> String { newId() }
}

struct CalendarSession: Codable, Equatable {
    var refreshToken: String
    var email: String?
}

struct GoogleCalendarAccount: Codable, Identifiable, Equatable {
    var id: String
    var refreshToken: String
    var email: String?

    var displayEmail: String { email ?? "Google account" }
}

struct GoogleCalendar: Codable, Identifiable, Equatable {
    var id: String
    var summary: String
    var primary: Bool?
    var backgroundColor: String?
    var accessRole: String?
    var selected: Bool?
    var writable: Bool?
    var accountId: String?
    var accountEmail: String?

    var rowId: String { "\(accountId ?? "")|\(id)" }
    var isPrimary: Bool { primary == true }
    var canWrite: Bool {
        if let writable { return writable }
        let role = accessRole?.lowercased()
        return role == "owner" || role == "writer"
    }
}

struct CalendarEvent: Codable, Identifiable, Equatable {
    var id: String
    var summary: String
    var description: String?
    var location: String?
    var start: String
    var end: String
    var allDay: Bool
    var htmlLink: String?
    var calendarId: String?
    var calendarName: String?
    var backgroundColor: String?

    var localDayKey: String {
        if allDay { return String(start.prefix(10)) }
        if let date = Self.parse(start) { return dateKey(date) }
        return String(start.prefix(10))
    }

    var clockTime: String? {
        if allDay { return nil }
        guard let date = Self.parse(start) else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    var durationMinutes: Int? {
        if allDay { return nil }
        guard let startDate = Self.parse(start) else { return nil }
        guard let endDate = Self.parse(end) else { return 30 }
        return max(15, Int(endDate.timeIntervalSince(startDate) / 60))
    }

    var startMinutes: Int? {
        if allDay { return nil }
        guard let date = Self.parse(start) else { return nil }
        return Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
    }

    var endMinutes: Int? {
        if allDay { return nil }
        guard let date = Self.parse(end) else { return startMinutes.map { $0 + (durationMinutes ?? 30) } }
        return Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
    }

    var timeLabel: String {
        if allDay { return "All day" }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        guard let startDate = Self.parse(start) else { return "" }
        if let endDate = Self.parse(end) {
            return "\(formatter.string(from: startDate)) – \(formatter.string(from: endDate))"
        }
        return formatter.string(from: startDate)
    }

    private static func parse(_ value: String) -> Date? {
        if let date = ISO8601DateFormatter().date(from: value) { return date }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: value)
    }
}
