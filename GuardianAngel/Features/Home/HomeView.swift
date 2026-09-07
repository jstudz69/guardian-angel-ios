import SwiftUI

struct HomeView: View {
    var onOpenProfile: () -> Void

    @State private var health: APIHealth?
    @State private var status = "API · checking"
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            NightHeader(tab: .home, status: status, onOpenProfile: onOpenProfile)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Today")
                        .font(TypeScale.title)
                        .foregroundStyle(Theme.text)

                    Text("Dashboard metrics will match the web Home once finance, food, health, and habits are wired.")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)

                    if let error {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.coral)
                    }

                    if let health {
                        VStack(alignment: .leading, spacing: 10) {
                            capability("API", health.ok)
                            capability("Supabase", health.supabase ?? false)
                            capability("Food", health.food ?? false)
                            capability("Plaid", health.plaid ?? false)
                            capability("Calendar", health.googleCalendar ?? false)
                            capability("Coach", health.wellness ?? false)
                        }
                        .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
        }
        .background(Theme.bg)
        .task { await ping() }
    }

    private func capability(_ name: String, _ on: Bool) -> some View {
        HStack {
            Text(name)
                .font(TypeScale.kicker)
                .tracking(1.1)
                .textCase(.uppercase)
                .foregroundStyle(Theme.faint)
            Spacer()
            Text(on ? "On" : "Off")
                .font(TypeScale.kicker)
                .tracking(1.1)
                .textCase(.uppercase)
                .foregroundStyle(on ? Theme.lime : Theme.quiet)
        }
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }

    @MainActor
    private func ping() async {
        do {
            let result = try await APIClient().health()
            health = result
            status = result.ok ? "API · live" : "API · down"
        } catch {
            self.error = "Could not reach \(AppConfig.apiBaseURL.absoluteString). Start `npm run server` in the web repo."
            status = "API · down"
        }
    }
}
