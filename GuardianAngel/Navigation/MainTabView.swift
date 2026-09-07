import SwiftUI

struct MainTabView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var tab: AppTab = .home
    @State private var showAssist = false

    var body: some View {
        Group {
            if sizeClass == .regular {
                HStack(spacing: 0) {
                    NightRail(selection: $tab)
                    screen
                }
            } else {
                VStack(spacing: 0) {
                    screen
                    NightTabBar(selection: $tab)
                }
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) {
            if tab != .profile {
                AskGuardianButton { showAssist = true }
                    .padding(.trailing, 20)
                    .padding(.bottom, sizeClass == .regular ? 28 : 88)
            }
        }
        .sheet(isPresented: $showAssist) {
            AssistPlaceholderView()
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch tab {
        case .home: HomeView(onOpenProfile: { tab = .profile })
        case .finance: FinanceView(onOpenProfile: { tab = .profile })
        case .habits: HabitsView(onOpenProfile: { tab = .profile })
        case .food: FoodView(onOpenProfile: { tab = .profile })
        case .health: HealthView(onOpenProfile: { tab = .profile })
        case .journal: JournalView(onOpenProfile: { tab = .profile })
        case .calendar: CalendarView(onOpenProfile: { tab = .profile })
        case .profile: ProfileView()
        }
    }
}

private struct AskGuardianButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("✦")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.bg)
                .frame(width: 52, height: 52)
                .background(Theme.lime)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask Guardian")
    }
}

private struct AssistPlaceholderView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Ask Guardian")
                    .font(TypeScale.title)
                    .foregroundStyle(Theme.text)
                Text("Chat with the coach will use the same `/api/agent/chat` route as the web app.")
                    .font(TypeScale.body)
                    .foregroundStyle(Theme.muted)
                Spacer()
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.bg)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
