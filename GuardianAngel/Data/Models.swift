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
    formatter.locale = Locale(identifier: "en_US")
    formatter.numberStyle = .currency
    formatter.currencyCode = "USD"
    formatter.currencySymbol = "$"
    formatter.usesGroupingSeparator = true
    formatter.maximumFractionDigits = cents ? 2 : 0
    formatter.minimumFractionDigits = cents ? 2 : 0
    formatter.positivePrefix = "$"
    formatter.positiveSuffix = ""
    formatter.negativePrefix = "−$"
    formatter.negativeSuffix = ""
    let fallback = amount < 0 ? "−$\(Int(abs(amount)))" : "$\(Int(amount))"
    return formatter.string(from: NSNumber(value: amount)) ?? fallback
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
    var weekStart: String? = nil
}

struct GoalPlan: Identifiable, Hashable, Codable {
    var id: String
    var steps: [GoalPlanStep]
    var createdAt: String

    var completedCount: Int { steps.filter(\.done).count }

    func focusedStep(on day: String = dateKey()) -> GoalPlanStep? {
        if let current = steps.first(where: { $0.covers(day) }) {
            return current
        }
        return steps.first { !$0.done } ?? steps.last
    }
}

extension GoalPlanStep {
    func covers(_ day: String) -> Bool {
        guard let weekStart else { return false }
        return weekStart <= day && day <= addDays(weekStart, 6)
    }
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
    var stake: StakeCommitment? = nil
    var verification: ItemVerification? = nil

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
    var stake: StakeCommitment? = nil
    var verification: ItemVerification? = nil

    var focusSettings: FocusSettings? { FocusSettings.parse(from: note) }
    var userNote: String? { FocusSettings.stripped(note) }
    var resolvedPeriod: DayPeriod { periodFromFields(time: time, period: period) }
}

/// Location and foreground-app checks that mark a habit or activity done.
struct ItemVerification: Hashable, Codable, Equatable {
    var locationOn: Bool = false
    var address: String?
    var latitude: Double?
    var longitude: Double?
    var windowStart: String?
    var windowEnd: String?
    var wiggleMinutes: Int = 15
    var appTimeOn: Bool = false
    var appMinutes: Int = 20

    var timedPlace: TimedPlace? {
        guard locationOn, let address, !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return TimedPlace(
            address: address,
            latitude: latitude,
            longitude: longitude,
            windowStart: windowStart,
            windowEnd: windowEnd,
            wiggleMinutes: wiggleMinutes
        )
    }

    var label: String {
        var parts: [String] = []
        if locationOn { parts.append("Place") }
        if appTimeOn { parts.append("\(max(1, appMinutes)) min") }
        return parts.isEmpty ? "Off" : parts.joined(separator: " · ")
    }

    enum CodingKeys: String, CodingKey {
        case locationOn = "location_on"
        case address
        case latitude
        case longitude
        case windowStart = "window_start"
        case windowEnd = "window_end"
        case wiggleMinutes = "wiggle_minutes"
        case appTimeOn = "app_time_on"
        case appMinutes = "app_minutes"
    }

    init(
        locationOn: Bool = false,
        address: String? = nil,
        latitude: Double? = nil,
        longitude: Double? = nil,
        windowStart: String? = nil,
        windowEnd: String? = nil,
        wiggleMinutes: Int = 15,
        appTimeOn: Bool = false,
        appMinutes: Int = 20
    ) {
        self.locationOn = locationOn
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.wiggleMinutes = wiggleMinutes
        self.appTimeOn = appTimeOn
        self.appMinutes = appMinutes
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        locationOn = try container.decodeIfPresent(Bool.self, forKey: .locationOn) ?? false
        address = try container.decodeIfPresent(String.self, forKey: .address)
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
        windowStart = try container.decodeIfPresent(String.self, forKey: .windowStart)
        windowEnd = try container.decodeIfPresent(String.self, forKey: .windowEnd)
        wiggleMinutes = try container.decodeIfPresent(Int.self, forKey: .wiggleMinutes) ?? 15
        appTimeOn = try container.decodeIfPresent(Bool.self, forKey: .appTimeOn) ?? false
        appMinutes = try container.decodeIfPresent(Int.self, forKey: .appMinutes) ?? 20
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(locationOn, forKey: .locationOn)
        try container.encodeIfPresent(address, forKey: .address)
        try container.encodeIfPresent(latitude, forKey: .latitude)
        try container.encodeIfPresent(longitude, forKey: .longitude)
        try container.encodeIfPresent(windowStart, forKey: .windowStart)
        try container.encodeIfPresent(windowEnd, forKey: .windowEnd)
        try container.encode(wiggleMinutes, forKey: .wiggleMinutes)
        try container.encode(appTimeOn, forKey: .appTimeOn)
        try container.encode(appMinutes, forKey: .appMinutes)
    }
}

struct DayCompletion: Identifiable, Hashable, Codable {
    var id: String
    var kind: String
    var refId: String
    var date: String
}

struct Subgoal: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var done: Bool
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
    var subgoals: [Subgoal] = []
    var stake: StakeCommitment? = nil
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
    var portionLabel: String {
        let count = quantity == 0 ? 1 : quantity
        let shown = count.rounded() == count ? String(Int(count)) : String(format: "%g", count)
        let unit = servingDescription.trimmingCharacters(in: .whitespaces)
        let short: Set<String> = ["g", "ml", "oz", "fl oz", "cup", "tbsp", "tsp", "piece", "serving"]
        if short.contains(unit) { return "\(shown) \(unit)" }
        if abs(count - 1) < 0.001 { return unit }
        return "\(shown) × \(unit)"
    }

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
    var goalId: String? = nil
    /// A clock the user set, or a calendar event. The cap will not slide it to make room for a break.
    var pinnedClock: Bool = false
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

func formatClockLabel(_ minutes: Int) -> String {
    let wrapped = ((minutes % 1440) + 1440) % 1440
    let hour24 = wrapped / 60
    let minute = wrapped % 60
    let suffix = hour24 < 12 ? "AM" : "PM"
    let hour = hour24 % 12 == 0 ? 12 : hour24 % 12
    return String(format: "%d:%02d %@", hour, minute, suffix)
}

func formatScheduleRange(start: String?, minutes: Int?) -> String {
    guard let startMinute = minutesFromClock(start) else { return "Anytime" }
    guard let minutes, minutes > 0 else { return formatClockLabel(startMinute) }
    return "\(formatClockLabel(startMinute))–\(formatClockLabel(startMinute + minutes))"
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

/// A stake counts on a day only after it starts, and only when that day is on the habit or activity schedule.
/// Goals pass `pattern: nil` and count every day from `startsOn`.
func stakeIsDue(
    on date: String,
    startsOn: String,
    pattern: RepeatPattern?,
    weekdayTarget: Int? = nil,
    weekdays: [Int] = [],
    dueDate: String? = nil
) -> Bool {
    guard date >= startsOn else { return false }
    guard let pattern else { return true }
    return matchesSchedule(
        repeat: pattern,
        date: date,
        weekdayTarget: weekdayTarget,
        weekdays: weekdays,
        dueDate: dueDate
    )
}

func buildMyDayItems(from data: AppData, date: String, plan: AppliedDayPlan? = nil, events: [CalendarEvent] = []) -> [DayItem] {
    let clocks = ScheduleLayout.placedStarts(
        ScheduleLayout.requests(from: data, date: date),
        extraBusy: ScheduleLayout.eventBusy(events, date: date) + ScheduleLayout.planBusy(plan),
        workRuns: ScheduleLayout.planWork(plan) + ScheduleLayout.calendarWork(events, date: date)
    )
    let restBusy = reservedRestWindows(data: data, plan: plan, date: date, clocks: clocks)
    let routines = data.habits
        .filter { matchesSchedule(repeat: $0.repeat, date: date, weekdayTarget: $0.repeatWeekday, weekdays: $0.repeatWeekdays, dueDate: nil) }
        .flatMap { habit in
            scheduledItems(
                id: habit.id,
                kind: "routine",
                title: habit.name,
                time: scheduledClock(clocks["routine|\(habit.id)"], fallback: habit.time),
                durationMinutes: ScheduleLayout.blockMinutes(explicit: habit.durationMinutes, focus: habit.focusSettings),
                fixedClock: minutesFromClock(habit.time) != nil,
                pinnedClock: minutesFromClock(habit.time) != nil,
                location: habit.location,
                settings: habit.focusSettings,
                date: date,
                data: data,
                events: events,
                extraBusy: restBusy.filter { $0.id != habit.id }.map { ($0.start, $0.end) },
                goalId: habit.goalId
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
                time: scheduledClock(clocks["activity|\(activity.id)"], fallback: activity.time),
                durationMinutes: ScheduleLayout.blockMinutes(explicit: activity.durationMinutes, focus: activity.focusSettings),
                fixedClock: minutesFromClock(activity.time) != nil,
                pinnedClock: minutesFromClock(activity.time) != nil,
                location: activity.location,
                settings: activity.focusSettings,
                date: date,
                data: data,
                events: events,
                extraBusy: restBusy.filter { $0.id != activity.id }.map { ($0.start, $0.end) },
                goalId: activity.goalId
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
            durationMinutes: event.durationMinutes,
            pinnedClock: true
        )
    }
    let concrete = ScheduleLayout.capAdjacentWork(routines + todos + planned + meetings)
    let fillers = ScheduleLayout.fillerItems(around: concrete)
    return (concrete + fillers).sorted { ($0.time ?? "99") < ($1.time ?? "99") }
}

private func scheduledClock(_ minute: Int?, fallback: String?) -> String? {
    if let minute { return clockFromMinutes(minute) }
    return fallback
}

private func reservedRestWindows(
    data: AppData,
    plan: AppliedDayPlan?,
    date: String,
    clocks: [String: Int]
) -> [(id: String, start: Int, end: Int)] {
    var busy: [(id: String, start: Int, end: Int)] = []

    func add(id: String, title: String, time: String?, minutes: Int?, clock: Int?) {
        guard FocusEngine.isRestOverride(title) else { return }
        guard let start = clock ?? minutesFromClock(time) else { return }
        busy.append((id, start, start + max(1, minutes ?? 30)))
    }

    for block in plan?.blocks ?? [] {
        add(id: block.id, title: block.title, time: block.time, minutes: block.minutes, clock: nil)
    }
    for habit in data.habits {
        guard matchesSchedule(
            repeat: habit.repeat,
            date: date,
            weekdayTarget: habit.repeatWeekday,
            weekdays: habit.repeatWeekdays,
            dueDate: nil
        ) else { continue }
        add(
            id: habit.id,
            title: habit.name,
            time: habit.time,
            minutes: ScheduleLayout.blockMinutes(explicit: habit.durationMinutes, focus: habit.focusSettings),
            clock: clocks["routine|\(habit.id)"]
        )
    }
    for activity in data.activities where !DayPlanEngine.isPlanGenerated(activity) && activity.bucket != "someday" {
        guard matchesSchedule(
            repeat: activity.repeat,
            date: date,
            weekdayTarget: activity.repeatWeekday,
            weekdays: activity.repeatWeekdays,
            dueDate: activity.dueDate
        ) else { continue }
        add(
            id: activity.id,
            title: activity.title,
            time: activity.time,
            minutes: ScheduleLayout.blockMinutes(explicit: activity.durationMinutes, focus: activity.focusSettings),
            clock: clocks["activity|\(activity.id)"]
        )
    }
    return busy
}

private func scheduledItems(
    id: String,
    kind: String,
    title: String,
    time: String?,
    durationMinutes: Int?,
    fixedClock: Bool = false,
    pinnedClock: Bool = false,
    location: String?,
    settings: FocusSettings?,
    date: String,
    data: AppData,
    events: [CalendarEvent],
    extraBusy: [(Int, Int)],
    goalId: String? = nil
) -> [DayItem] {
    let parentDone = data.dayCompletions.contains { $0.kind == kind && $0.refId == id && $0.date == date }
    if settings == nil,
       !fixedClock,
       FocusEngine.countsAsWork(title),
       let durationMinutes,
       durationMinutes > FocusEngine.workCapMinutes,
       let time,
       let start = minutesFromClock(time) {
        return splitLongWork(
            id: id,
            kind: kind,
            title: title,
            start: start,
            workMinutes: durationMinutes,
            location: location,
            completed: parentDone,
            goalId: goalId
        )
    }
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
                    sprintTotal: sprintTotal,
                    goalId: goalId,
                    pinnedClock: pinnedClock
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
            durationMinutes: durationMinutes,
            goalId: goalId,
            pinnedClock: pinnedClock
        )
    ]
}

private func splitLongWork(
    id: String,
    kind: String,
    title: String,
    start: Int,
    workMinutes: Int,
    location: String?,
    completed: Bool,
    goalId: String?
) -> [DayItem] {
    let segments = FocusEngine.workSegments(workMinutes: workMinutes)
    var items: [DayItem] = []
    for (index, segment) in segments.enumerated() {
        let piece = index == 0 ? id : "\(id):work:\(index)"
        items.append(
            DayItem(
                id: piece,
                kind: kind,
                title: title,
                time: clockFromMinutes(start + segment.offset),
                location: location,
                completed: completed,
                durationMinutes: segment.minutes,
                goalId: goalId
            )
        )
        let last = index == segments.count - 1
        guard !last else { continue }
        items.append(
            DayItem(
                id: "\(id):break:\(index)",
                kind: "break",
                title: "Break",
                time: clockFromMinutes(start + segment.offset + segment.minutes),
                location: nil,
                completed: false,
                completable: false,
                durationMinutes: FocusEngine.minimumBreakMinutes
            )
        )
    }
    return items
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
    let focusParents = Set(items.filter { $0.kind == "focus" }.map { $0.parentId ?? $0.id })

    func parentKey(_ item: DayItem) -> String? {
        if item.kind == "focus" { return item.parentId ?? item.id }
        guard let parent = item.parentId, focusParents.contains(parent) else { return nil }
        if item.kind == "rest" || item.kind == "break" { return parent }
        return nil
    }

    var seen = Set<String>()
    var result: [DayItem] = []
    for item in items {
        if let key = parentKey(item) {
            guard seen.insert(key).inserted else { continue }
            let related = items.filter { parentKey($0) == key }
            result.append(contentsOf: collapseFocusRun(related))
            continue
        }
        if item.kind == "rest", (item.durationMinutes ?? 0) < FocusEngine.minimumBreakMinutes { continue }
        result.append(item)
    }
    return result.sorted { ($0.time ?? "99") < ($1.time ?? "99") }
}

/// One Home row per stretch of focus. A break of at least 15 minutes stays visible and starts a new row.
private func collapseFocusRun(_ blocks: [DayItem]) -> [DayItem] {
    let ordered = blocks.sorted { ($0.time ?? "") < ($1.time ?? "") }
    var result: [DayItem] = []
    var chunk: [DayItem] = []
    var chunkStart: Int?
    var chunkEnd: Int?

    func closeChunk() {
        guard let start = chunkStart, let end = chunkEnd, let first = chunk.first else {
            chunk = []
            chunkStart = nil
            chunkEnd = nil
            return
        }
        var collapsed = first
        collapsed.id = "\(first.parentId ?? first.id)#\(start)"
        collapsed.kind = first.parentKind ?? "routine"
        collapsed.title = first.title
        collapsed.time = clockFromMinutes(start)
        collapsed.completed = chunk.allSatisfy(\.completed)
        collapsed.completable = true
        collapsed.durationMinutes = max(1, end - start)
        collapsed.parentId = nil
        collapsed.sprintIndex = nil
        collapsed.sprintTotal = chunk.count
        result.append(collapsed)
        chunk = []
        chunkStart = nil
        chunkEnd = nil
    }

    for block in ordered {
        guard let start = minutesFromClock(block.time) else { continue }
        let end = start + max(1, block.durationMinutes ?? 0)
        let longPause = block.kind == "break"
            || (block.kind == "rest" && (block.durationMinutes ?? 0) >= FocusEngine.minimumBreakMinutes)
        if let chunkEnd, start - chunkEnd >= FocusEngine.minimumBreakMinutes {
            closeChunk()
        }
        if longPause {
            closeChunk()
            result.append(block)
            continue
        }
        if block.kind == "focus" {
            if chunkStart == nil { chunkStart = start }
            chunkEnd = end
            chunk.append(block)
            continue
        }
        if chunkStart != nil {
            chunkEnd = max(chunkEnd ?? end, end)
        }
    }
    closeChunk()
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

func generateGoalPlan(for goal: Goal, checkInWeekday: Int = 0) -> GoalPlan {
    let origin = max(parseDateKey(goal.startDate) ?? Date(), Calendar.current.startOfDay(for: Date()))
    let due = parseDateKey(goal.dueDate)
    let numeric = goal.targetValue.map { $0 > goal.currentValue } ?? false
    let weekDates = planningWeekStarts(
        from: origin,
        due: due,
        checkInWeekday: checkInWeekday,
        minWeeks: numeric ? 1 : 4,
        maxWeeks: numeric ? 12 : 6
    )
    let unitLabel = goalUnitLabel(goal.unit)
    let steps: [GoalPlanStep]
    if numeric, let target = goal.targetValue {
        steps = numericWeeklySteps(
            goal: goal,
            target: target,
            unitLabel: unitLabel,
            weekDates: weekDates
        )
    } else {
        steps = processWeeklySteps(goal: goal, weekDates: weekDates)
    }
    return GoalPlan(id: goal.id, steps: steps, createdAt: ISO8601DateFormatter().string(from: Date()))
}

private func goalUnitLabel(_ unit: String?) -> String {
    let trimmed = unit?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? "" : " \(trimmed)"
}

private func planningWeekStarts(
    from origin: Date,
    due: Date?,
    checkInWeekday: Int,
    minWeeks: Int,
    maxWeeks: Int
) -> [Date] {
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = ((checkInWeekday % 7) + 7) % 7 + 1
    let start = startOfPlanningWeek(origin, calendar: calendar)
    let fallbackEnd = calendar.date(byAdding: .day, value: max(minWeeks, 6) * 7 - 1, to: start) ?? start
    let last = startOfPlanningWeek(due.map { max($0, origin) } ?? fallbackEnd, calendar: calendar)
    var starts: [Date] = []
    var cursor = start
    while starts.count < max(1, maxWeeks) {
        starts.append(cursor)
        guard let next = calendar.date(byAdding: .day, value: 7, to: cursor), next > cursor else { break }
        if next > last, starts.count >= minWeeks { break }
        cursor = next
    }
    return starts
}

private func startOfPlanningWeek(_ date: Date, calendar: Calendar) -> Date {
    let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
    return calendar.date(from: comps).map { calendar.startOfDay(for: $0) } ?? calendar.startOfDay(for: date)
}

private func numericWeeklySteps(
    goal: Goal,
    target: Double,
    unitLabel: String,
    weekDates: [Date]
) -> [GoalPlanStep] {
    let current = goal.currentValue
    let marks = weeklyTargetMarks(from: current, to: target, weeks: weekDates.count)
    var previous = current
    return zip(weekDates.prefix(marks.count), marks).enumerated().map { index, pair in
        let (weekStart, mark) = pair
        let delta = mark - previous
        previous = mark
        return GoalPlanStep(
            id: newId(),
            title: "Week of \(monthDayLabel(weekStart)) — \(formatGoalNumber(mark))\(unitLabel)",
            detail: weeklyDetail(
                "This week (\(weekSpanLabel(weekStart))): add \(formatGoalNumber(delta))\(unitLabel). Land at \(formatGoalNumber(mark))\(unitLabel) — that’s the only number.",
                hint: goalHint(goal, week: index, total: marks.count)
            ),
            done: false,
            weekStart: dateKey(weekStart)
        )
    }
}

private func processWeeklySteps(goal: Goal, weekDates: [Date]) -> [GoalPlanStep] {
    let name = goal.title
    let obstacle = cleanedPlanText(goal.reflection?.obstacles)
    let beats: [(title: String, detail: String)] = [
        (
            "First complete pass",
            "Finish one smallest version of “\(name)” this week. One session counts; don’t chase the whole goal."
        ),
        (
            "Three days on",
            "Repeat that same small version of “\(name)” on three different days this week."
        ),
        (
            "Clear the first two minutes",
            obstacle.map { "Shrink the start so this can’t stop you: \($0)" }
                ?? "Set the cue, time, and place for “\(name)” before the week starts."
        ),
        (
            "Increase the dose",
            "Keep the same slot for “\(name)”. Add one extra day or 10 more minutes — not a new system."
        ),
        (
            "Protect the week",
            "If a day slips, reschedule inside this week. Missing the week is the only miss."
        ),
        (
            "Keep what stuck",
            "Drop anything that didn’t happen twice. Keep only the version of “\(name)” you’ll repeat next week."
        )
    ]
    return weekDates.enumerated().map { index, weekStart in
        let beat = beats[index % beats.count]
        let extra = index >= beats.count ? "Same weekly dose as last week — no new rules." : nil
        return GoalPlanStep(
            id: newId(),
            title: "Week of \(monthDayLabel(weekStart)) — \(beat.title)",
            detail: weeklyDetail(
                "\(weekSpanLabel(weekStart)). \(beat.detail)",
                extra: extra,
                hint: goalHint(goal, week: index, total: weekDates.count)
            ),
            done: false,
            weekStart: dateKey(weekStart)
        )
    }
}

private func weeklyTargetMarks(from current: Double, to target: Double, weeks: Int) -> [Double] {
    let remaining = target - current
    guard remaining > 0, weeks > 0 else { return [] }
    let whole = current == current.rounded() && target == target.rounded()
    if whole {
        let total = Int(remaining.rounded())
        let used = min(max(weeks, 1), max(total, 1))
        let base = total / used
        let extra = total % used
        var running = Int(current.rounded())
        return (0 ..< used).map { week in
            running += base + (week < extra ? 1 : 0)
            return Double(running)
        }
    }
    return (1 ... weeks).map { week in
        if week == weeks { return target }
        let raw = current + remaining * Double(week) / Double(weeks)
        return (raw * 10).rounded() / 10
    }
}

private func weeklyDetail(_ lead: String, extra: String? = nil, hint: String? = nil) -> String {
    [lead, extra ?? "", hint ?? ""]
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")
}

private func goalHint(_ goal: Goal, week: Int, total: Int) -> String? {
    if week == 0 { return cleanedPlanText(goal.description) }
    if week == total - 1, let gains = cleanedPlanText(goal.reflection?.gains) {
        return "Keep this in view: \(gains)"
    }
    return nil
}

private func cleanedPlanText(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let first = trimmed.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? trimmed
    let clipped = first.count > 90 ? String(first.prefix(87)) + "…" : first
    return clipped.hasSuffix(".") ? clipped : clipped + "."
}

private func monthDayLabel(_ date: Date) -> String {
    date.formatted(.dateTime.month(.abbreviated).day())
}

private func weekSpanLabel(_ start: Date) -> String {
    let calendar = Calendar.current
    let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
    if calendar.component(.month, from: start) == calendar.component(.month, from: end) {
        return "\(monthDayLabel(start))–\(calendar.component(.day, from: end))"
    }
    return "\(monthDayLabel(start))–\(monthDayLabel(end))"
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
