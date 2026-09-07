import SwiftUI

struct ProfileView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(spacing: 0) {
            NightHeader(tab: .profile)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(session.displayName)
                        .font(TypeScale.title)
                        .foregroundStyle(Theme.text)
                    if !session.email.isEmpty {
                        Text(session.email)
                            .font(TypeScale.body)
                            .foregroundStyle(Theme.muted)
                    }
                    Text("Demographics, bank, calendar, and Apple Health connections will match the web Profile screen.")
                        .font(TypeScale.body)
                        .foregroundStyle(Theme.muted)

                    Button {
                        session.signOut()
                    } label: {
                        Text("Sign out")
                            .font(TypeScale.kicker)
                            .tracking(1.1)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.coral)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 12)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
        }
        .background(Theme.bg)
    }
}
