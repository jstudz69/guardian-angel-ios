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

    init() {
        HabitNotificationStore.installDelegate()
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
                .preferredColorScheme(.dark)
                .task {
                    await session.bootstrap()
                    await hydrate()
                }
                .task(id: session.userId) {
                    guard session.isConfigured, !session.isBootstrapping else { return }
                    await hydrate()
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active, session.isSignedIn else { return }
                    Task {
                        await session.refreshSession()
                        await health.handleForeground(api: session.api)
                        await notifications.sync(data: appData.data, plans: appData.appliedPlans, events: calendar.events)
                    }
                }
                .onChange(of: appData.data) { _, data in
                    notifications.scheduleSync(data: data, plans: appData.appliedPlans, events: calendar.events)
                }
                .onChange(of: appData.appliedPlans) { _, plans in
                    notifications.scheduleSync(data: appData.data, plans: plans, events: calendar.events)
                }
                .onChange(of: calendar.events) { _, events in
                    notifications.scheduleSync(data: appData.data, plans: appData.appliedPlans, events: events)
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
        } else {
            health.stopLive()
            chat.reset()
            await notifications.cancelAll()
        }
    }
}
