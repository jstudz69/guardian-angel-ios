import SwiftUI

struct CalendarView: View {
    var onOpenProfile: () -> Void

    var body: some View {
        PlaceholderScreen(
            tab: .calendar,
            summary: "Google Calendar events via `/api/google-calendar` — same link flow as web.",
            webPath: "app/(tabs)/calendar.tsx",
            onOpenProfile: onOpenProfile
        )
    }
}
