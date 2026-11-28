import SwiftUI

@main
struct GuardianWatchApp: App {
    @State private var store = WatchFaceStore()

    init() {
        WatchSessionBridge.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchFaceScreen()
                .environment(store)
                .task { WatchSessionBridge.shared.bind(store) }
        }
    }
}
