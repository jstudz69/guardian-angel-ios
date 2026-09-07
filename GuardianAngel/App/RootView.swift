import SwiftUI

struct RootView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        Group {
            if session.isSignedIn {
                MainTabView()
            } else {
                LoginView()
            }
        }
        .background(Theme.bg.ignoresSafeArea())
        .tint(Theme.lime)
    }
}

#Preview {
    RootView()
        .environment(SessionStore())
}
