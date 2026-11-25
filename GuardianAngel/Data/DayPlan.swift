import CoreLocation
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
        let origin = anchors.contains(where: { $0.location != nil }) ? await TravelOrigin.shared.currentFix() : nil
        let commutes = await commuteSlots(between: anchors, origin: origin)
        var busy = busyWindows(events, date: date)
        // Lunch/Rest keep preferred times inside focus-optimized work; sprints skip those breaks.
        busy.append(contentsOf: anchors.filter { !$0.focusWork }.map { ($0.start, $0.end) })
        busy.append(contentsOf: commutes.map { ($0.start, $0.end) })
        busy.sort { $0.0 < $1.0 }

        var work: [(Int, Int)] = []
        for event in events {
            guard event.localDayKey == date, !event.allDay else { continue }
            guard let start = minutes(from: event.start) else { continue }
            let end = max(start + 15, minutes(from: event.end) ?? (start + 30))
            if isWorkTitle(event.summary) { work.append((start, end)) }
        }
        for anchor in anchors where anchor.focusWork || isWorkTitle(anchor.title) {
            work.append((anchor.start, anchor.end))
        }

        var slots: [(title: String, time: String, minutes: Int, location: String?)] = commutes.map {
            ($0.title, clockFromMinutes($0.start), $0.end - $0.start, $0.location)
        }

        func place(_ title: String, preferred: Int, minutes: Int) {
            let generated = FocusEngine.isGeneratedWorkTitle(title)
            let segments: [(offset: Int, minutes: Int)] = generated
                ? FocusEngine.workSegments(workMinutes: minutes)
                : [(offset: 0, minutes: minutes)]
            var cursor = preferred
            for (index, segment) in segments.enumerated() {
                let start = placeChunk(title, preferred: cursor, minutes: segment.minutes, generated: generated)
                guard index < segments.count - 1 else { continue }
                let breakStart = start + segment.minutes
                let breakEnd = breakStart + FocusEngine.minimumBreakMinutes
                if !busy.contains(where: { breakStart < $0.1 && breakEnd > $0.0 }) {
                    slots.append(("Break", clockFromMinutes(breakStart), FocusEngine.minimumBreakMinutes, nil))
                    busy.append((breakStart, breakEnd))
                    busy.sort { $0.0 < $1.0 }
                }
                cursor = breakEnd
            }
        }

        func placeChunk(_ title: String, preferred: Int, minutes: Int, generated: Bool) -> Int {
            var start = firstFree(preferred, duration: minutes, busy: busy) ?? preferred
            if generated {
                start = ScheduleLayout.separatedStart(
                    start,
                    leading: minutes,
                    trailing: minutes,
                    span: minutes,
                    runs: work,
                    busy: busy
                )
            }
            slots.append((title, clockFromMinutes(start), minutes, nil))
            let span = (start, start + minutes)
            busy.append(span)
            busy.sort { $0.0 < $1.0 }
            if generated { work.append(span) }
            return start
        }

        if dailyFoodTotals(data.foodLogs, date: date).count == 0 {
            place("Lunch", preferred: 12 * 60 + 30, minutes: 30)
        }
        place("Rest", preferred: 14 * 60, minutes: rest)
        busy.append(contentsOf: anchors.filter(\.focusWork).map { ($0.start, $0.end) })
        busy.sort { $0.0 < $1.0 }

        let activeGoals = data.goals.filter { !$0.completed }
        let coverage = goalCoverage(from: data, date: date, goals: activeGoals)
        let preferredGoal = resolved == "recovery" ? 10 * 60 : 16 * 60
        var placedGoal = 0
        if activeGoals.isEmpty {
            place("Deep work", preferred: 16 * 60, minutes: goal)
            placedGoal = goal
        } else {
            for item in activeGoals {
                let covered = coverage[item.id] ?? 0
                if covered >= 15 { continue }
                let extra = goal - covered
                if extra < 15 { continue }
                let title = covered > 0 ? "More time on \(item.title)" : "Work on \(item.title)"
                place(title, preferred: preferredGoal, minutes: extra)
                placedGoal = extra
                break
            }
        }
        if resolved != "recovery" {
            place("Wrap the day", preferred: 20 * 60, minutes: 20)
        }

        let blocks = slots
            .sorted { $0.time < $1.time }
            .map { slot in
                DayPlanBlock(id: newId(), title: slot.title, time: slot.time, minutes: slot.minutes, location: slot.location)
            }
        let coveredGoal = coverage.values.reduce(0, +)
        return AppliedDayPlan(
            date: date,
            intensity: resolved,
            restMinutes: rest,
            goalMinutes: max(goal, coveredGoal + placedGoal),
            blocks: blocks
        )
    }

    private struct Anchor {
        var title: String
        var start: Int
        var end: Int
        var location: String?
        var focusWork: Bool = false
    }

    private static func goalCoverage(from data: AppData, date: String, goals: [Goal]) -> [String: Int] {
        guard !goals.isEmpty else { return [:] }
        var minutes: [String: Int] = [:]
        func credit(_ goalId: String?, title: String, duration: Int?, times: Int?) {
            guard let id = resolvedGoalId(explicit: goalId, title: title, goals: goals) else { return }
            let block = max(15, duration ?? 30)
            let repeats = max(1, times ?? 1)
            minutes[id, default: 0] += block * repeats
        }
        for habit in data.habits where habit.type != .negative && matchesSchedule(
            repeat: habit.repeat,
            date: date,
            weekdayTarget: habit.repeatWeekday,
            weekdays: habit.repeatWeekdays,
            dueDate: nil
        ) {
            credit(habit.goalId, title: habit.name, duration: habit.durationMinutes ?? habit.targetMinutesPerDay, times: habit.timesPerDay)
        }
        for activity in data.activities where !isPlanGenerated(activity) && activity.bucket != "someday" && matchesSchedule(
            repeat: activity.repeat,
            date: date,
            weekdayTarget: activity.repeatWeekday,
            weekdays: activity.repeatWeekdays,
            dueDate: activity.dueDate
        ) {
            credit(activity.goalId, title: activity.title, duration: activity.durationMinutes, times: activity.timesPerDay)
        }
        return minutes
    }

    private static func resolvedGoalId(explicit: String?, title: String, goals: [Goal]) -> String? {
        if let explicit, goals.contains(where: { $0.id == explicit }) { return explicit }
        let needle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nil }
        if let exact = goals.first(where: {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == needle
        }) {
            return exact.id
        }
        return nil
    }

    private static func timedAnchors(data: AppData, events: [CalendarEvent], date: String) -> [Anchor] {
        var anchors: [Anchor] = []
        let clocks = ScheduleLayout.placedStarts(
            ScheduleLayout.requests(from: data, date: date),
            extraBusy: busyWindows(events, date: date),
            workRuns: ScheduleLayout.calendarWork(events, date: date)
        )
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
            guard let start = clocks["routine|\(habit.id)"] else { continue }
            let duration = ScheduleLayout.clockSpan(
                explicit: habit.durationMinutes,
                focus: habit.focusSettings,
                fixed: minutesFromClock(habit.time) != nil,
                title: habit.name
            )
            anchors.append(
                Anchor(
                    title: habit.name,
                    start: start,
                    end: start + duration,
                    location: cleaned(habit.location),
                    focusWork: habit.focusSettings != nil
                )
            )
        }
        for activity in data.activities where !isPlanGenerated(activity) && activity.bucket != "someday" && matchesSchedule(
            repeat: activity.repeat,
            date: date,
            weekdayTarget: activity.repeatWeekday,
            weekdays: activity.repeatWeekdays,
            dueDate: activity.dueDate
        ) {
            guard let start = clocks["activity|\(activity.id)"] else { continue }
            let duration = ScheduleLayout.clockSpan(
                explicit: activity.durationMinutes,
                focus: activity.focusSettings,
                fixed: minutesFromClock(activity.time) != nil,
                title: activity.title
            )
            anchors.append(
                Anchor(
                    title: activity.title,
                    start: start,
                    end: start + duration,
                    location: cleaned(activity.location),
                    focusWork: activity.focusSettings != nil
                )
            )
        }
        return anchors.sorted { $0.start < $1.start }
    }

    /// Travel from where you are now into the first place, then between places that differ.
    private static func commuteSlots(between anchors: [Anchor], origin: CLLocation?) async -> [Anchor] {
        var slots: [Anchor] = []
        var here = origin
        var hereLabel: String?
        var previousEnd = 0
        for next in anchors {
            let occupiedUntil = max(previousEnd, next.end)
            defer { previousEnd = occupiedUntil }
            guard let destination = next.location else { continue }
            if let hereLabel, hereLabel.caseInsensitiveCompare(destination) == .orderedSame {
                here = nil
                continue
            }
            let eta: Int?
            if let here {
                eta = await mapTravelMinutes(from: here, to: destination)
            } else if let hereLabel {
                eta = await mapTravelMinutes(from: hereLabel, to: destination)
            } else {
                hereLabel = destination
                here = nil
                continue
            }
            let travel = min(90, eta ?? 20)
            if travel >= 5, next.start > previousEnd {
                var start = next.start - travel
                if start < previousEnd { start = previousEnd }
                if next.start - start >= 5 {
                    slots.append(
                        Anchor(
                            title: "Commute to \(destination)",
                            start: start,
                            end: next.start,
                            location: destination
                        )
                    )
                }
            }
            hereLabel = destination
            here = nil
        }
        return slots
    }

    private static func mapTravelMinutes(from: String, to: String) async -> Int? {
        let geocoder = CLGeocoder()
        guard let origin = try? await geocoder.geocodeAddressString(from).first?.location else { return nil }
        return await mapTravelMinutes(from: origin, to: to)
    }

    private static func mapTravelMinutes(from origin: CLLocation, to address: String) async -> Int? {
        let geocoder = CLGeocoder()
        guard let destination = try? await geocoder.geocodeAddressString(address).first?.location else { return nil }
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

    /// Desk work already on the clock. Rest, meals, sleep, and travel do not extend the run.
    private static func isWorkTitle(_ title: String) -> Bool {
        FocusEngine.countsAsWork(title)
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

/// One-shot device location for the first commute of the day. Stays quiet when access is off.
@MainActor
final class TravelOrigin: NSObject, CLLocationManagerDelegate {
    static let shared = TravelOrigin()

    private let manager = CLLocationManager()
    private var waiter: CheckedContinuation<CLLocation?, Never>?
    private var inFlight: Task<CLLocation?, Never>?

    func currentFix() async -> CLLocation? {
        if let inFlight { return await inFlight.value }
        let task = Task { @MainActor in await self.load() }
        inFlight = task
        let value = await task.value
        inFlight = nil
        return value
    }

    private func load() async -> CLLocation? {
        switch manager.authorizationStatus {
        case .authorizedAlways:
            return await locate(prompt: false)
        #if os(iOS)
        case .authorizedWhenInUse:
            return await locate(prompt: false)
        case .notDetermined:
            return await locate(prompt: true)
        #endif
        default:
            return nil
        }
    }

    private func locate(prompt: Bool) async -> CLLocation? {
        await withCheckedContinuation { continuation in
            waiter = continuation
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            if prompt {
                #if os(iOS)
                manager.requestWhenInUseAuthorization()
                #endif
            } else {
                manager.requestLocation()
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(prompt ? 12 : 4))
                self.finish(nil)
            }
        }
    }

    private static func isAuthorized(_ status: CLAuthorizationStatus) -> Bool {
        switch status {
        case .authorizedAlways:
            return true
        #if os(iOS)
        case .authorizedWhenInUse:
            return true
        #endif
        default:
            return false
        }
    }

    private func finish(_ location: CLLocation?) {
        waiter?.resume(returning: location)
        waiter = nil
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard Self.isAuthorized(status) else {
                if status != .notDetermined { self.finish(nil) }
                return
            }
            guard self.waiter != nil else { return }
            manager.requestLocation()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let fix = locations.last
        Task { @MainActor in
            self.finish(fix)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.finish(nil)
        }
    }
}
