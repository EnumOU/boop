import BoopCore
import Foundation
import WatchConnectivity

@MainActor
final class BoopWatchConnectivityService: NSObject {
    private(set) var isReachable: Bool = false

    var onStatusChange: (() -> Void)?
    var onReceivePayload: ((BoopSyncPayload) -> Void)?

    override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
            isReachable = session.isReachable
        }
    }

    func send(snapshot: BoopTimerSnapshot?, settings: BoopSettings?) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        let payload = BoopSyncPayload(snapshot: snapshot, settings: settings)
        guard let dict = payload.toDictionary() else { return }

        try? session.updateApplicationContext(dict)
        if session.isReachable {
            session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
        }
    }
}

extension BoopWatchConnectivityService: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isReachable = reachable
            self.onStatusChange?()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isReachable = reachable
            self.onStatusChange?()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let payload = BoopSyncPayload.fromDictionary(message) else { return }
        Task { @MainActor in
            self.onReceivePayload?(payload)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let payload = BoopSyncPayload.fromDictionary(applicationContext) else { return }
        Task { @MainActor in
            self.onReceivePayload?(payload)
        }
    }
}
