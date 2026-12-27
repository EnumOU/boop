import BoopCore
import Foundation
import WatchConnectivity

@MainActor
final class BoopPhoneConnectivityService: NSObject {
    private(set) var isPaired: Bool = false
    private(set) var isWatchAppInstalled: Bool = false
    private(set) var isReachable: Bool = false

    var onStatusChange: (() -> Void)?
    var onReceivePayload: ((BoopSyncPayload) -> Void)?

    override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
            refreshSessionState(session)
        }
    }

    var statusLabel: String {
        if !WCSession.isSupported() || !isPaired {
            return "iPhone Standalone"
        }
        if !isWatchAppInstalled {
            return "Watch App Not Installed"
        }
        return isReachable ? "Synced with Watch" : "Watch Paired"
    }

    var isCompanionActive: Bool {
        WCSession.isSupported() && isPaired && isWatchAppInstalled
    }

    func send(snapshot: BoopTimerSnapshot?, settings: BoopSettings?) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }

        let payload = BoopSyncPayload(snapshot: snapshot, settings: settings)
        guard let dict = payload.toDictionary() else { return }

        try? session.updateApplicationContext(dict)
        if session.isReachable {
            session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
        }
    }

    private func updateSessionState(isPaired: Bool, isWatchAppInstalled: Bool, isReachable: Bool) {
        self.isPaired = isPaired
        self.isWatchAppInstalled = isWatchAppInstalled
        self.isReachable = isReachable
        onStatusChange?()
    }

    private func refreshSessionState(_ session: WCSession) {
        updateSessionState(
            isPaired: session.isPaired,
            isWatchAppInstalled: session.isWatchAppInstalled,
            isReachable: session.isReachable
        )
    }
}

extension BoopPhoneConnectivityService: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            updateSessionState(isPaired: paired, isWatchAppInstalled: installed, isReachable: reachable)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            updateSessionState(isPaired: paired, isWatchAppInstalled: installed, isReachable: reachable)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            updateSessionState(isPaired: paired, isWatchAppInstalled: installed, isReachable: reachable)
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
