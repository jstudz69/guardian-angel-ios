import Foundation
import MapKit

struct DayPlanBlock: Codable, Equatable, Identifiable {
    var id: String
    var title: String
    var time: String
    var minutes: Int
    var location: String?
}

enum DayPlanEngine {
    static func isPlanGenerated(_ activity: ActivityItem) -> Bool {
        activity.note?.contains("[day-plan:") == true
    }

    static func build(
        intensity: String,
        date: String,
        data: AppData,
        events: [CalendarEvent],
        health: HealthCoachSummary?
    ) async -> AppliedDayPlan {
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

        let anchors = timedAnchors(data: data, events: events, date: date)
        let commutes = await commuteSlots(between: anchors)
        var busy = busyWindows(events, date: date)
        busy.append(contentsOf: anchors.map { ($0.start, $0.end) })
        busy.append(contentsOf: commutes.map { ($0.start, $0.end) })
        busy.sort { $0.0 < $1.0 }

        var slots: [(title: String, time: String, minutes: Int, location: String?)] = commutes.map {
            ($0.title, clockFromMinutes($0.start), $0.end - $0.start, $0.location)
        }

        func place(_ title: String, preferred: Int, minutes: Int) {
            let start = firstFree(preferred, duration: minutes, busy: busy) ?? preferred
            slots.append((title, clockFromMinutes(start), minutes, nil))
            busy.append((start, start + minutes))
            busy.sort { $0.0 < $1.0 }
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

        let blocks = slots
            .sorted { $0.time < $1.time }
            .map { slot in
                DayPlanBlock(id: newId(), title: slot.title, time: slot.time, minutes: slot.minutes, location: slot.location)
            }
        return AppliedDayPlan(date: date, intensity: resolved, restMinutes: rest, goalMinutes: goal, blocks: blocks)
    }

    private struct Anchor {
        var title: String
        var start: Int
        var end: Int
        var location: String?
    }

    private static func timedAnchors(data: AppData, events: [CalendarEvent], date: String) -> [Anchor] {
        var anchors: [Anchor] = []
        for event in events {
            guard event.localDayKey == date, !event.allDay else { continue }
            guard let start = minutes(from: event.start) else { continue }
            let end = minutes(from: event.end) ?? (start + 30)
            anchors.append(Anchor(title: event.summary, start: start, end: max(start + 15, end), location: cleaned(event.location)))
        }
        for habit in data.habits where matchesSchedule(
            repeat: habit.repeat,
            date: date,
            weekdayTarget: habit.repeatWeekday,
            weekdays: habit.repeatWeekdays,
            dueDate: nil
        ) {
            guard let start = minutesFromClock(habit.time) else { continue }
            let duration = max(15, habit.durationMinutes ?? 30)
            anchors.append(Anchor(title: habit.name, start: start, end: start + duration, location: cleaned(habit.location)))
        }
        for activity in data.activities where !isPlanGenerated(activity) && activity.bucket != "someday" && matchesSchedule(
            repeat: activity.repeat,
            date: date,
            weekdayTarget: activity.repeatWeekday,
            weekdays: activity.repeatWeekdays,
            dueDate: activity.dueDate
        ) {
            guard let start = minutesFromClock(activity.time) else { continue }
            let duration = max(15, activity.durationMinutes ?? 30)
            anchors.append(Anchor(title: activity.title, start: start, end: start + duration, location: cleaned(activity.location)))
        }
        return anchors.sorted { $0.start < $1.start }
    }

    private static func commuteSlots(between anchors: [Anchor]) async -> [Anchor] {
        guard anchors.count >= 2 else { return [] }
        var slots: [Anchor] = []
        for index in 1 ..< anchors.count {
            let previous = anchors[index - 1]
            let next = anchors[index]
            guard let from = previous.location, let to = next.location, from.caseInsensitiveCompare(to) != .orderedSame else { continue }
            guard next.start > previous.end else { continue }
            let travel = await commuteMinutes(from: from, to: to)
            var start = next.start - travel
            if start < previous.end { start = previous.end }
            guard next.start - start >= 5 else { continue }
            slots.append(
                Anchor(
                    title: "Commute to \(to)",
                    start: start,
                    end: next.start,
                    location: to
                )
            )
        }
        return slots
    }

    private static func commuteMinutes(from: String, to: String) async -> Int {
        if let eta = await mapTravelMinutes(from: from, to: to) {
            return max(10, min(90, eta))
        }
        return 20
    }

    private static func mapTravelMinutes(from: String, to: String) async -> Int? {
        let geocoder = CLGeocoder()
        guard
            let origin = try? await geocoder.geocodeAddressString(from).first?.location,
            let destination = try? await geocoder.geocodeAddressString(to).first?.location
        else { return nil }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination.coordinate))
        request.transportType = .automobile
        request.departureDate = Date()
        let eta = try? await MKDirections(request: request).calculateETA()
        guard let seconds = eta?.expectedTravelTime else { return nil }
        return Int((seconds / 60).rounded())
    }

    private static func busyWindows(_ events: [CalendarEvent], date: String) -> [(Int, Int)] {
        events.compactMap { event in
            guard event.localDayKey == date, !event.allDay else { return nil }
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

    private static func cleaned(_ location: String?) -> String? {
        let trimmed = location?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
