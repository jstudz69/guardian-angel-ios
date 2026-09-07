import SwiftUI

struct JournalView: View {
    var onOpenProfile: () -> Void

    var body: some View {
        PlaceholderScreen(
            tab: .journal,
            summary: "Mood and journal entries — same records as the web Journal tab.",
            webPath: "app/(tabs)/journal.tsx",
            onOpenProfile: onOpenProfile
        )
    }
}
