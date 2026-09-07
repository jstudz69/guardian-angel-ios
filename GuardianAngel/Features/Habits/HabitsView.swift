import SwiftUI

struct HabitsView: View {
    var onOpenProfile: () -> Void

    var body: some View {
        PlaceholderScreen(
            tab: .habits,
            summary: "Habit definitions and daily logs — same model as the web Habits tab.",
            webPath: "app/(tabs)/behavior.tsx",
            onOpenProfile: onOpenProfile
        )
    }
}
