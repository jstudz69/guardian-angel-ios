import SwiftUI

struct FoodView: View {
    var onOpenProfile: () -> Void

    var body: some View {
        PlaceholderScreen(
            tab: .food,
            summary: "Food search and daily log via `/api/food` — same catalog as the web Food tab.",
            webPath: "app/(tabs)/food.tsx",
            onOpenProfile: onOpenProfile
        )
    }
}
