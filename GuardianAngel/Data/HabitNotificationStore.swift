import Foundation
import UserNotifications

extension Notification.Name {
    static let openHabitsTab = Notification.Name("ga.openHabitsTab")
}

@MainActor
@Observable
final class HabitNotificationStore {
    static let identifierPrefix = "habit-event."
    private static let enabledKey = "ga.habitNotifications.enabled"

    var isEnabled: Bool
    var authorization: UNAuthorizationStatus = .notDetermined

    var isAuthorized: Bool {
        authorization == .authorized || authorization == .provisional || authorization == .ephemeral
    }

    private var syncTask: Task<Void, Never>?

    init() {
        if UserDefaults.standard.object(forKey: Self.enabledKey) == nil {
            isEnabled = true
        } else {
            isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        }
    }

    static func installDelegate() {
        UNUserNotificationCenter.current().delegate = HabitNotificationDelegate.shared
    }

    func refreshAuthorization() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorization = settings.authorizationStatus
    }

    @discardableResult
    func requestAccess() async -> Bool {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await refreshAuthorization()
            if granted {
                isEnabled = true
                persistEnabled()
            }
            return granted
        } catch {
            await refreshAuthorization()
            return false
        }
    }

    func setEnabled(_ enabled: Bool, data: AppData, plans: [String: AppliedDayPlan], events: [CalendarEvent] = []) async {
        isEnabled = enabled
        persistEnabled()
        if enabled {
            if !isAuthorized {
                let granted = await requestAccess()
                guard granted else { return }
            }
            await sync(data: data, plans: plans, events: events)
        } else {
            await cancelAll()
        }
    }

    func scheduleSync(data: AppData, plans: [String: AppliedDayPlan], events: [CalendarEvent] = []) {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await self?.sync(data: data, plans: plans, events: events)
        }
    }

    func sync(data: AppData, plans: [String: AppliedDayPlan], events: [CalendarEvent] = []) async {
        await refreshAuthorization()
        guard isEnabled, isAuthorized else {
            await cancelAll()
            return
        }
        await cancelAll()
        let now = Date()
        let day = dateKey(now)
        let items = buildMyDayItems(from: data, date: day, plan: plans[day], events: events)
        var requests: [UNNotificationRequest] = []
        for item in items {
            guard item.kind != "rest", item.kind != "break", item.kind != "sleep", item.kind != "relaxation" else { continue }
            guard !item.completed else { continue }
            guard let fireAt = fireDate(day: day, time: item.time), fireAt > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = body(for: item)
            content.sound = .default
            content.userInfo = ["tab": "habits", "itemId": item.id, "date": day]
            content.threadIdentifier = "habits"
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireAt)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            requests.append(
                UNNotificationRequest(
                    identifier: "\(Self.identifierPrefix)\(item.kind).\(item.id).\(day)",
                    content: content,
                    trigger: trigger
                )
            )
        }
        requests.insert(contentsOf: StakeWatch.reminders(data: data, now: now), at: 0)
        requests.append(weeklyCheckInRequest(weekday: data.weeklyCheckInWeekday))
        for request in requests.prefix(60) {
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    private func weeklyCheckInRequest(weekday: Int) -> UNNotificationRequest {
        var comps = DateComponents()
        comps.weekday = weekday + 1
        comps.hour = 18
        comps.minute = 0
        let content = UNMutableNotificationContent()
        content.title = "Weekly check-in"
        content.body = "How did habits and goals go this week? Open Goals and mark this week’s target."
        content.sound = .default
        content.userInfo = ["tab": "habits"]
        content.threadIdentifier = "habits"
        return UNNotificationRequest(
            identifier: "\(Self.identifierPrefix)weekly-checkin",
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        )
    }

    func cancelAll() async {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        let ids = pending.map(\.identifier).filter { $0.hasPrefix(Self.identifierPrefix) }
        guard !ids.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    private func persistEnabled() {
        UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
    }

    private func body(for item: DayItem) -> String {
        var parts: [String]
        switch item.kind {
        case "activity": parts = ["ToDo"]
        case "plan": parts = ["Plan"]
        case "focus": parts = ["Focus"]
        default: parts = ["Routine"]
        }
        if let time = item.time, !time.isEmpty { parts.append(time) }
        if let location = item.location, !location.isEmpty { parts.append(location) }
        return parts.joined(separator: " · ")
    }

    private func fireDate(day: String, time: String?) -> Date? {
        guard let parsed = parseTime(time) else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: day) else { return nil }
        return Calendar.current.date(bySettingHour: parsed.hour, minute: parsed.minute, second: 0, of: date)
    }

    private func parseTime(_ raw: String?) -> (hour: Int, minute: Int)? {
        guard let raw else { return nil }
        let parts = raw.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count >= 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0 ... 23).contains(hour),
              (0 ... 59).contains(minute)
        else { return nil }
        return (hour, minute)
    }
}

final class HabitNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = HabitNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        NotificationCenter.default.post(name: .openHabitsTab, object: nil, userInfo: response.notification.request.content.userInfo)
        completionHandler()
    }
}
