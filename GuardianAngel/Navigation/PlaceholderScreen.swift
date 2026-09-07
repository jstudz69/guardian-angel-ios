import SwiftUI

struct PlaceholderScreen: View {
    var tab: AppTab
    var summary: String
    var webPath: String
    var onOpenProfile: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            NightHeader(tab: tab, onOpenProfile: onOpenProfile)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tab.railLabel)
                        .font(TypeScale.title)
                        .foregroundStyle(Theme.text)
                    Text(summary)
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)
                    Text("Parity · \(webPath)")
                        .font(TypeScale.kicker)
                        .tracking(1.1)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.faint)
                        .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
        }
        .background(Theme.bg)
    }
}
