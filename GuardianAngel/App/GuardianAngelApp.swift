import SwiftUI

@main
struct GuardianAngelApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session = SessionStore()
    @State private var appData = AppDataStore()
    @State private var calendar = CalendarStore()
    @State private var health = HealthMetricsStore()
    @State private var wellness = WellnessStore()
    @State private var chat = AgentChatStore()
    @State private var plaid = PlaidStore()
    @State private var notifications = HabitNotificationStore()
    @State private var usage = AppUsageStore.shared

    init() {
        HabitNotificationStore.installDelegate()
        WatchFaceRelay.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(appData)
                .environment(calendar)
                .environment(health)
                .environment(wellness)
                .environment(chat)
                .environment(plaid)
                .environment(notifications)
                .environment(usage)
                .preferredColorScheme(.dark)
                .task {
                    await session.bootstrap()
                    await hydrate()
                }
                .task(id: session.userId) {
                    guard session.isConfigured, !session.isBootstrapping else { return }
                    await hydrate()
                }
                .onOpenURL { url in
                    guard let tab = AppTab.opened(from: url) else { return }
                    WidgetLink.pendingTab = tab
                    NotificationCenter.default.post(name: .openAppTab, object: tab)
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active, session.isSignedIn else { return }
                    Task {
                        await session.refreshSession()
                        await health.handleForeground(api: session.api)
                        let hits = await StakeWatch.shared.evaluate(data: appData.data, days: health.days)
                        await appData.completeProofs(hits)
                        await notifications.sync(data: appData.data, plans: appData.appliedPlans, events: calendar.events)
                        await usage.refresh(store: appData)
                        syncWidgets()
                    }
                }
                .onChange(of: appData.data) { _, data in
                    notifications.scheduleSync(data: data, plans: appData.appliedPlans, events: calendar.events)
                    syncWidgets()
                }
                .onChange(of: appData.appliedPlans) { _, plans in
                    notifications.scheduleSync(data: appData.data, plans: plans, events: calendar.events)
                    syncWidgets()
                }
                .onChange(of: calendar.events) { _, events in
                    notifications.scheduleSync(data: appData.data, plans: appData.appliedPlans, events: events)
                    syncWidgets()
                }
                .onChange(of: wellness.profile) { _, _ in
                    syncWidgets()
                }
                .onChange(of: usage.minutesByHabit) { _, _ in
                    syncWidgets()
                }
                .onChange(of: widgetHealthKey) { _, _ in
                    syncWidgets()
                }
                .onChange(of: widgetMoneyKey) { _, _ in
                    syncWidgets()
                }
                .onChange(of: health.stakeSyncKey) { _, _ in
                    Task { await appData.refreshStakes() }
                }
        }
    }

    @MainActor
    private func hydrate() async {
        await appData.attach(client: session.client, userId: session.userId)
        await plaid.attach(client: session.client, userId: session.userId)
        calendar.restore()
        wellness.attach(userId: session.userId)
        if session.isSignedIn {
            await calendar.refresh(api: session.api)
            await health.startLive(api: session.api)
            await plaid.refresh(api: session.api)
            await wellness.refresh(
                data: appData.data,
                health: health.summary,
                api: session.api,
                bankLinked: plaid.isConnected,
                plaidTransactions: plaid.transactions
            )
            await notifications.sync(data: appData.data, plans: appData.appliedPlans, events: calendar.events)
            await usage.refresh(store: appData)
            syncWidgets()
        } else {
            health.stopLive()
            chat.reset()
            await notifications.cancelAll()
            WidgetBoard.clear()
        }
    }

    @MainActor
    private func syncWidgets() {
        guard session.isSignedIn else {
            WidgetBoard.clear()
            return
        }
        let range = lastNDaysRange(30)
        WidgetBoard.publish(
            data: appData.data,
            plans: appData.appliedPlans,
            events: calendar.events,
            health: health.summary,
            profile: wellness.profile,
            plaidConnected: plaid.isConnected,
            plaidSpend: plaid.isConnected ? plaid.spend(in: range) : nil,
            plaidIncome: plaid.isConnected ? plaid.income(in: range) : nil,
            plaidTransactions: plaid.isConnected ? plaid.posted(in: range) : [],
            usage: usage,
            days: health.days,
            workouts: health.workouts
        )
    }

    private var widgetHealthKey: String {
        let summary = health.summary
        let day = health.days.first { $0.date == dateKey() }
        let connected = summary?.connected == true ? "1" : "0"
        let sleep = summary?.lastNightSleepHours.map { String($0) } ?? ""
        let steps = summary?.today?.steps.map { String($0) } ?? ""
        let energy = day?.activeEnergyKcal.map { String($0) } ?? ""
        let hrv = day?.hrvSdnnMs.map { String($0) } ?? ""
        let heart = day?.restingHeartRate.map { String($0) } ?? ""
        let asleep = day?.sleepAsleepMinutes.map { String($0) } ?? ""
        let effort = day?.physicalEffort.map { String($0) } ?? ""
        let workouts = health.workouts.filter { $0.date == dateKey() }.count
        return "\(connected)|\(sleep)|\(steps)|\(energy)|\(hrv)|\(heart)|\(asleep)|\(effort)|\(workouts)"
    }

    private var widgetMoneyKey: String {
        guard plaid.isConnected else { return "off" }
        let range = lastNDaysRange(30)
        return "\(plaid.spend(in: range))|\(plaid.income(in: range))"
    }
}
