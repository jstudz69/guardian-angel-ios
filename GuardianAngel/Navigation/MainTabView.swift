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
            AskGuardianButton { showAssist = true }
                .padding(.trailing, 16)
                .padding(.bottom, sizeClass == .regular ? 28 : 92)
        }
        .sheet(isPresented: $showAssist) {
            AssistView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .onAppear(perform: applyWidgetLink)
        .onReceive(NotificationCenter.default.publisher(for: .openHabitsTab)) { _ in
            tab = .habits
        }
        .onReceive(NotificationCenter.default.publisher(for: .openAppTab)) { note in
            if let next = note.object as? AppTab {
                tab = next
                WidgetLink.pendingTab = nil
            } else {
                applyWidgetLink()
            }
        }
    }

    private func applyWidgetLink() {
        guard let next = WidgetLink.pendingTab else { return }
        tab = next
        WidgetLink.pendingTab = nil
    }

    @ViewBuilder
    private var screen: some View {
        switch tab {
        case .home: HomeView(onOpenProfile: { tab = .profile }, onOpenTab: { tab = $0 }, onAsk: { showAssist = true })
        case .finance: FinanceView(onOpenProfile: { tab = .profile })
        case .habits: HabitsView(onOpenProfile: { tab = .profile })
        case .food: FoodView(onOpenProfile: { tab = .profile })
        case .health: HealthView(onOpenProfile: { tab = .profile })
        case .journal: JournalView(onOpenProfile: { tab = .profile })
        case .profile: ProfileView(onBack: { tab = .home })
        }
    }
}

