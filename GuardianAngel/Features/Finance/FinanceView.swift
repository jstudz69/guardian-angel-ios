import SwiftUI

struct FinanceView: View {
    var onOpenProfile: () -> Void

    var body: some View {
        PlaceholderScreen(
            tab: .finance,
            summary: "Budgets, transactions, and Plaid bank link — same data as the web Finance tab.",
            webPath: "app/(tabs)/finance.tsx",
            onOpenProfile: onOpenProfile
        )
    }
}
