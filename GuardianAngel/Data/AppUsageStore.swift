import DeviceActivity
import FamilyControls
import ManagedSettings
import SwiftUI
import UIKit

struct ForegroundUsageDraft {
    var enabled = false
    var minutes = 20
    var selection = FamilyActivitySelection()
}

struct StoredUsage: Codable, Equatable {
    var selection: FamilyActivitySelection
    var targetMinutes: Int

    var hasSelection: Bool { Self.hasSelection(selection) }

    static func hasSelection(_ selection: FamilyActivitySelection) -> Bool {
        !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty || !selection.webDomainTokens.isEmpty
    }
}

/// Picks an app for a habit and reads how long it stayed in the foreground today.
@MainActor
@Observable
final class AppUsageStore {
    static let shared = AppUsageStore()

    private(set) var minutesByHabit: [String: Int] = [:]
    private(set) var authorizationStatus: AuthorizationStatus = .notDetermined
    var lastError: String?
    private var bindings: [String: StoredUsage] = [:]
    private var appliedBindings: [String: StoredUsage]?

    private static let bindingsKey = "foregroundBindings"
    private static let ladder = [5, 10, 15, 20, 30, 45, 60, 90, 120]

    private init() {
        bindings = Self.loadBindings()
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        reloadMinutes()
    }

    var isAuthorized: Bool {
        if authorizationStatus == .approved { return true }
        if #available(iOS 26.4, *), authorizationStatus == .approvedWithDataAccess { return true }
        return false
    }

    func isTracking(_ habitId: String) -> Bool {
        bindings[habitId]?.hasSelection == true
    }

    func targetMinutes(_ habitId: String) -> Int? {
        guard isTracking(habitId) else { return nil }
        return bindings[habitId]?.targetMinutes
    }

    func metTarget(_ habitId: String) -> Bool {
        guard let target = targetMinutes(habitId) else { return false }
        return (minutesByHabit[habitId] ?? 0) >= target
    }

    func statusLabel(for habitId: String) -> String {
        let minutes = minutesByHabit[habitId] ?? 0
        if let target = targetMinutes(habitId) {
            return "\(minutes)/\(target) min open"
        }
        return "\(minutes) min open"
    }

    /// Saves the picked app. Returns the minute target to store on the habit, or nil when counting is off.
    func apply(draft: ForegroundUsageDraft, habitId: String) -> Int? {
        guard draft.enabled, StoredUsage.hasSelection(draft.selection) else {
            unbind(habitId: habitId)
            return nil
        }
        let minutes = max(1, draft.minutes)
        bindings[habitId] = StoredUsage(selection: draft.selection, targetMinutes: minutes)
        persistBindings()
        syncMonitoring()
        return minutes
    }

    func unbind(habitId: String) {
        guard bindings.removeValue(forKey: habitId) != nil else { return }
        minutesByHabit.removeValue(forKey: habitId)
        persistBindings()
        syncMonitoring()
    }

    func authorize() async -> Bool {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        if isAuthorized { return true }
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        return isAuthorized
    }

    func refresh(store: AppDataStore) async {
        authorizationStatus = AuthorizationCenter.shared.authorizationStatus
        reloadMinutes()
        if isAuthorized {
            await pullExactMinutes()
            reloadMinutes()
        }
        syncMonitoring()
        await applyProofs(to: store)
    }

    func noteManualClear(habitId: String, date: String, placeHit: Bool = false) {
        guard date == AppUsageLedger.dayKey() else { return }
        let usageMet = isTracking(habitId) && metTarget(habitId)
        guard usageMet || placeHit else { return }
        AppUsageLedger.setCleared(habitId: habitId, day: date)
    }

    func noteManualCheck(habitId: String, date: String) {
        guard date == AppUsageLedger.dayKey() else { return }
        AppUsageLedger.clearCleared(habitId: habitId, day: date)
    }

    nonisolated static func draft(id: String?, proof: ItemVerification?, fallbackMinutes: Int?) -> ForegroundUsageDraft {
        let minutes = max(1, proof?.appMinutes ?? fallbackMinutes ?? 20)
        guard let id, let stored = loadBindings()[id], stored.hasSelection else {
            return ForegroundUsageDraft(enabled: proof?.appTimeOn == true, minutes: minutes, selection: FamilyActivitySelection())
        }
        return ForegroundUsageDraft(enabled: true, minutes: stored.targetMinutes, selection: stored.selection)
    }

    nonisolated static func draft(for habit: Habit?) -> ForegroundUsageDraft {
        draft(id: habit?.id, proof: habit?.verification, fallbackMinutes: habit?.targetMinutesPerDay ?? habit?.durationMinutes)
    }

    private func applyProofs(to store: AppDataStore) async {
        let day = dateKey()
        for habit in store.data.habits {
            await completeIfMet(
                store,
                kind: "routine",
                id: habit.id,
                day: day,
                pattern: habit.repeat,
                weekday: habit.repeatWeekday,
                weekdays: habit.repeatWeekdays,
                due: nil
            )
        }
        for activity in store.data.activities {
            await completeIfMet(
                store,
                kind: "activity",
                id: activity.id,
                day: day,
                pattern: activity.repeat,
                weekday: activity.repeatWeekday,
                weekdays: activity.repeatWeekdays,
                due: activity.dueDate
            )
        }
    }

    private func completeIfMet(
        _ store: AppDataStore,
        kind: String,
        id: String,
        day: String,
        pattern: RepeatPattern,
        weekday: Int?,
        weekdays: [Int],
        due: String?
    ) async {
        guard metTarget(id) else { return }
        guard !AppUsageLedger.isCleared(habitId: id, day: day) else { return }
        guard matchesSchedule(repeat: pattern, date: day, weekdayTarget: weekday, weekdays: weekdays, dueDate: due) else { return }
        await store.completeFromProof(kind: kind, id: id, date: day)
    }

    private func reloadMinutes() {
        let day = AppUsageLedger.dayKey()
        var next: [String: Int] = [:]
        for habitId in bindings.keys where isTracking(habitId) {
            next[habitId] = AppUsageLedger.minutes(habitId: habitId, day: day)
        }
        minutesByHabit = next
    }

    private func pullExactMinutes() async {
        guard #available(iOS 26.4, *) else { return }
        let tracked = bindings.filter(\.value.hasSelection)
        guard !tracked.isEmpty else { return }
        do {
            try await ingest(tracked, policy: .live)
            lastError = nil
        } catch {
            do {
                try await ingest(tracked, policy: .cached)
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    @available(iOS 26.4, *)
    private func ingest(_ tracked: [String: StoredUsage], policy: DeviceActivityData.Policy) async throws {
        let model: DeviceActivityData.Device.Model = UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
        let start = Calendar.current.startOfDay(for: Date())
        let interval = DateInterval(start: start, end: max(Date(), start.addingTimeInterval(60)))
        for (habitId, binding) in tracked {
            let filter = DeviceActivityFilter(
                segment: .daily(during: interval),
                devices: DeviceActivityFilter.Devices([model]),
                applications: binding.selection.applicationTokens,
                categories: binding.selection.categoryTokens,
                webDomains: binding.selection.webDomainTokens
            )
            var total: TimeInterval = 0
            var sawSegment = false
            for try await data in DeviceActivityData.activityData(filteredBy: filter, using: policy) {
                for await segment in data.activitySegments {
                    sawSegment = true
                    total += segment.totalActivityDuration
                }
            }
            guard sawSegment else { continue }
            AppUsageLedger.record(habitId: habitId, minutes: Int(total / 60))
        }
    }

    private func syncMonitoring() {
        let center = DeviceActivityCenter()
        let current = center.activities.filter { $0.rawValue.hasPrefix("usage-") }
        guard isAuthorized else {
            appliedBindings = nil
            if !current.isEmpty { center.stopMonitoring(current) }
            return
        }
        if appliedBindings == bindings { return }
        if !current.isEmpty { center.stopMonitoring(current) }
        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0, second: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
            repeats: true
        )
        for (habitId, binding) in bindings where binding.hasSelection {
            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
            for minutes in Self.thresholds(including: binding.targetMinutes) {
                events[DeviceActivityEvent.Name("m-\(minutes)")] = Self.makeEvent(binding, minutes: minutes)
            }
            do {
                try center.startMonitoring(DeviceActivityName("usage-\(habitId)"), during: schedule, events: events)
            } catch {
                lastError = error.localizedDescription
                return
            }
        }
        appliedBindings = bindings
    }

    private static func thresholds(including target: Int) -> [Int] {
        Array(Set(ladder + [max(target, 1)])).sorted()
    }

    private static func makeEvent(_ binding: StoredUsage, minutes: Int) -> DeviceActivityEvent {
        let threshold = DateComponents(minute: minutes)
        let apps = binding.selection.applicationTokens
        let categories = binding.selection.categoryTokens
        let webs = binding.selection.webDomainTokens
        if #available(iOS 17.4, *) {
            return DeviceActivityEvent(
                applications: apps,
                categories: categories,
                webDomains: webs,
                threshold: threshold,
                includesPastActivity: true
            )
        }
        return DeviceActivityEvent(applications: apps, categories: categories, webDomains: webs, threshold: threshold)
    }

    private func persistBindings() {
        guard let data = try? JSONEncoder().encode(bindings) else { return }
        Self.defaults.set(data, forKey: Self.bindingsKey)
    }

    nonisolated private static func loadBindings() -> [String: StoredUsage] {
        guard let data = defaults.data(forKey: bindingsKey),
              let decoded = try? JSONDecoder().decode([String: StoredUsage].self, from: data) else { return [:] }
        return decoded
    }

    nonisolated private static var defaults: UserDefaults {
        UserDefaults(suiteName: AppUsageLedger.groupID) ?? .standard
    }
}
