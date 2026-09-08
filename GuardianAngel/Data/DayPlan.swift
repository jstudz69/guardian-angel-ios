import Foundation

enum DayPlanEngine {
    static func planTag(_ date: String) -> String { "[day-plan:\(date)]" }

    static func isPlanActivity(_ activity: ActivityItem, date: String) -> Bool {
        activity.note?.contains(planTag(date)) == true
    }

    static func build(
        intensity: String,
        date: String,
        data: AppData,
        events: [CalendarEvent],
        health: HealthCoachSummary?
    ) -> (activities: [ActivityItem], applied: AppliedDayPlan) {
        let shortSleep = (health?.lastNightSleepHours ?? 8) < 6
            || (health?.flags ?? []).contains("short_sleep")
        let resolved = shortSleep && intensity == "ambitious" ? "balanced" : intensity

        let rest: Int
        let goal: Int
        switch resolved {
        case "recovery":
            rest = 90
            goal = 30
        case "ambitious":
            rest = 20
            goal = 90
        default:
            rest = 45
            goal = 60
        }

        var blocks: [(title: String, time: String, minutes: Int)] = []
        let busy = busyWindows(events, date: date)

        func place(_ title: String, preferred: Int, minutes: Int) {
            let start = firstFree(preferred, duration: minutes, busy: busy) ?? preferred
            blocks.append((title, clock(start), minutes))
        }

        if dailyFoodTotals(data.foodLogs, date: date).count == 0 {
            place("Lunch", preferred: 12 * 60 + 30, minutes: 30)
        }
        place("Rest", preferred: 14 * 60, minutes: rest)
        if let goalTitle = data.goals.first(where: { !$0.completed })?.title {
            place("Work on \(goalTitle)", preferred: resolved == "recovery" ? 10 * 60 : 16 * 60, minutes: goal)
        } else {
            place("Deep work", preferred: 16 * 60, minutes: goal)
        }
        if resolved != "recovery" {
            place("Wrap the day", preferred: 20 * 60, minutes: 20)
        }

        let now = ISO8601DateFormatter().string(from: Date())
        let activities = blocks.map { block in
            ActivityItem(
                id: newId(),
                title: block.title,
                note: planTag(date),
                dueDate: date,
                repeat: .none,
                repeatWeekday: nil,
                repeatWeekdays: [],
                time: block.time,
                durationMinutes: block.minutes,
                period: periodFor(block.time),
                bucket: "scheduled",
                createdAt: now
            )
        }
        return (activities, AppliedDayPlan(date: date, intensity: resolved, restMinutes: rest, goalMinutes: goal))
    }

    private static func busyWindows(_ events: [CalendarEvent], date: String) -> [(Int, Int)] {
        events.compactMap { event in
            let day = String(event.start.prefix(10))
            guard day == date, !event.allDay else { return nil }
            guard let start = minutes(from: event.start), let end = minutes(from: event.end) else { return nil }
            return (start, max(start + 15, end))
        }
    }

    private static func firstFree(_ preferred: Int, duration: Int, busy: [(Int, Int)]) -> Int? {
        var cursor = preferred
        for _ in 0 ..< 24 {
            let end = cursor + duration
            let hit = busy.contains { cursor < $1 && end > $0 }
            if !hit { return cursor }
            cursor += 15
            if cursor > 21 * 60 { return nil }
        }
        return nil
    }

    private static func minutes(from iso: String) -> Int? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = formatter.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return nil }
        return Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
    }

    private static func clock(_ minutes: Int) -> String {
        let wrapped = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", wrapped / 60, wrapped % 60)
    }

    private static func periodFor(_ time: String) -> String {
        guard let hour = Int(time.prefix(2)) else { return "anytime" }
        if hour < 12 { return "morning" }
        if hour < 17 { return "afternoon" }
        return "evening"
    }
}
