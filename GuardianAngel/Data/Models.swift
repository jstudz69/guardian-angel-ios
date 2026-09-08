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

func formatDollars(_ amount: Double) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .currency
    formatter.currencyCode = "USD"
    formatter.maximumFractionDigits = 0
    return formatter.string(from: NSNumber(value: amount)) ?? "$\(Int(amount))"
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

enum RepeatPattern: String, Codable, Hashable {
    case none, daily, weekdays, weekly, custom
}

enum HabitKind: String, Codable {
    case positive, negative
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

    var focusSettings: FocusSettings? { FocusSettings.parse(from: note) }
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

    var focusSettings: FocusSettings? { FocusSettings.parse(from: note) }
}

struct DayCompletion: Identifiable, Hashable, Codable {
    var id: String
    var kind: String
    var refId: String
    var date: String
}

struct Goal: Identifiable, Hashable, Codable {
    var id: String
    var title: String
    var currentValue: Double
    var targetValue: Double?
    var completed: Bool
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
}

enum SpendCategory: String, CaseIterable, Identifiable {
    case housing, food, transport, health, entertainment, shopping, utilities, financial, income, other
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
                events: events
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
                events: events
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
    events: [CalendarEvent]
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
