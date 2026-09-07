import SwiftUI

struct HealthView: View {
    var onOpenProfile: () -> Void

    var body: some View {
        PlaceholderScreen(
            tab: .health,
            summary: "Health metrics summary and HealthKit upload — same `/api/health-metrics` routes as web.",
            webPath: "app/(tabs)/health.tsx",
            onOpenProfile: onOpenProfile
        )
    }
}
