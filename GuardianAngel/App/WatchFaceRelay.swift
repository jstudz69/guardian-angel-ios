import Foundation
import WatchConnectivity

/// Sends the latest board to the paired watch. The watch app writes it into the watch app group for the complications.
final class WatchFaceRelay: NSObject, WCSessionDelegate {
    static let shared = WatchFaceRelay()

    private enum Payload: Equatable {
        case board(Data)
        case clear
    }

    private var pending: Payload?
    private var lastPayload: Payload?

    func start() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func push(_ snapshot: WidgetSnapshot?) {
        let payload: Payload
        if let face = snapshot?.face, let data = try? JSONEncoder().encode(face) {
            payload = .board(data)
        } else if snapshot != nil {
            return
        } else {
            payload = .clear
        }
        guard payload != lastPayload else { return }
        lastPayload = payload
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.activationState != .activated {
            pending = payload
            start()
            return
        }
        send(payload, session: session)
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        DispatchQueue.main.async { [weak self] in
            self?.resend(session)
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        DispatchQueue.main.async { [weak self] in
            self?.resend(session)
        }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { [weak self] in
            self?.resend(session)
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    private func resend(_ session: WCSession) {
        guard session.activationState == .activated else { return }
        if let pending {
            self.pending = nil
            send(pending, session: session)
            return
        }
        guard let face = WidgetSnapshotStore.loadFace(),
              let data = try? JSONEncoder().encode(face) else { return }
        send(.board(data), session: session)
    }

    private func send(_ payload: Payload, session: WCSession) {
        let context: [String: Any]
        switch payload {
        case .board(let data):
            context = ["face": data]
        case .clear:
            context = ["cleared": true]
        }
        do {
            try session.updateApplicationContext(context)
        } catch {
            lastPayload = nil
            return
        }
        if session.isPaired {
            session.transferCurrentComplicationUserInfo(context)
        }
    }
}
