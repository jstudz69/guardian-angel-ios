import Foundation
import WatchConnectivity
import WidgetKit

@MainActor
@Observable
final class WatchFaceStore {
    var face: WatchFaceBoard? = WidgetSnapshotStore.loadFace()

    func reload() {
        face = WidgetSnapshotStore.loadFace()
    }
}

final class WatchSessionBridge: NSObject, WCSessionDelegate {
    static let shared = WatchSessionBridge()
    var store: WatchFaceStore?

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func bind(_ store: WatchFaceStore) {
        self.store = store
        Task { @MainActor in
            store.reload()
        }
        activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        apply(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        apply(applicationContext)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        apply(userInfo)
    }

    private func apply(_ context: [String: Any]) {
        guard WidgetSnapshotStore.applyFaceContext(context) else { return }
        let store = self.store
        Task { @MainActor in
            store?.reload()
        }
    }
}
