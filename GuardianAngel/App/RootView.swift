import SwiftUI

struct RootView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        Group {
            if session.isSignedIn {
                MainTabView()
            } else if session.isBootstrapping {
                splash
            } else {
                LoginView()
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .tint(Theme.lime)
    }

    private var splash: some View {
        VStack(alignment: .leading, spacing: 16) {
            NightKicker(text: "Guardian Angel", color: Theme.lime)
            Text("Opening the board")
                .font(TypeScale.title)
                .foregroundStyle(Theme.text)
            ProgressView()
                .tint(Theme.lime)
            if let error = session.lastError {
                Text(error)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.coral)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(24)
        .background(Theme.bg.ignoresSafeArea())
    }
}
