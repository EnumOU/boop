import BoopCore
import Foundation
import Observation
import UserNotifications
import WidgetKit

@Observable
@MainActor
final class BoopWatchController: NSObject {
    // Notification controls and the app must operate on the same engine and WCSession.
    static let shared = BoopWatchController()
    private var isActive = false
    private let store = BoopSharedStore()
    private let feedback = BoopWatchFeedbackService()
    private let notifications = BoopWatchNotificationService()
    private let connectivity = BoopWatchConnectivityService()

    private var engine: BoopTimerEngine
    private var tickTask: Task<Void, Never>?

    private(set) var now: Date = Date()
    private(set) var isPhoneReachable: Bool = false

    var snapshot: BoopTimerSnapshot { engine.snapshot }
    var settings: BoopSettings { engine.settings }
    var nextStepPreset: BoopPreset? { engine.nextStepPreset }

    override init() {
        let restoredSettings = store.loadSettings()
        let restoredSnapshot = store.loadSnapshot()
        self.engine = BoopTimerEngine(
            origin: .appleWatch,
            snapshot: restoredSnapshot,
            settings: restoredSettings
        )
        super.init()

        UNUserNotificationCenter.current().delegate = self
        isPhoneReachable = connectivity.isReachable

        connectivity.onStatusChange = { [weak self] in
            guard let self else { return }
            self.isPhoneReachable = self.connectivity.isReachable
            // A notification or alarm action can stop the timer before WCSession activates.
            if self.snapshot.updatedAt.timeIntervalSince1970 > 0 ||
                self.settings.updatedAt > BoopSettings.default.updatedAt {
                self.connectivity.send(snapshot: self.snapshot, settings: self.settings)
            }
        }

        connectivity.onReceivePayload = { [weak self] payload in
            self?.handleRemotePayload(payload)
        }

        reconcileState()
        startTicker()
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        guard active else {
            if snapshot.isRinging {
                feedback.stopRingingLoop()
                // The wrist dropped after the foreground had already cleared the notification.
                notifications.scheduleTimerNotification(id: snapshot.timerID, duration: 1, label: snapshot.displayLabel)
            }
            return
        }
        reconcileState()
        Task {
            await notifications.requestAuthorizationIfNeeded()
        }
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "boop" else { return }
        if url.host?.lowercased() == "step", snapshot.isIdle || snapshot.isArming {
            boopToStep()
        }
    }

    // MARK: - Nose-Boop Actions

    func selectTheme(_ theme: BoopTheme) {
        guard theme != settings.theme else { return }
        var updated = settings
        updated.theme = theme
        engine.updateSettings(updated)
        store.saveSettings(engine.settings)
        connectivity.send(snapshot: engine.snapshot, settings: engine.settings)
    }

    func selectVoicePack(_ pack: BoopVoicePack) {
        if pack != settings.voicePack {
            var updated = settings
            updated.voicePack = pack
            engine.updateSettings(updated)
            store.saveSettings(engine.settings)
            connectivity.send(snapshot: engine.snapshot, settings: engine.settings)
        }
        if settings.spokenFeedbackEnabled {
            feedback.previewVoice(pack)
        }
    }

    func stopVoicePreview() {
        feedback.stopVoicePreview()
    }

    func boopToStep() {
        let current = Date()
        now = current
        guard let event = engine.boopToStep(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        persistAndBroadcast()
    }

    func togglePauseResume() {
        let current = Date()
        now = current
        guard let event = engine.togglePauseResume(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        syncLocalNotificationForCurrentState(now: current)
        persistAndBroadcast()
    }

    func doubleBoopAddTime() {
        let current = Date()
        now = current
        guard let event = engine.addTime(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        syncLocalNotificationForCurrentState(now: current)
        persistAndBroadcast()
    }

    func cancelTimer() {
        let current = Date()
        now = current
        guard let event = engine.cancel(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        notifications.cancelTimerNotification()
        persistAndBroadcast()
    }

    func stopRinging() {
        let current = Date()
        now = current
        guard let event = engine.stopRinging(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        notifications.cancelTimerNotification()
        persistAndBroadcast()
    }

    func snoozeRinging() {
        let current = Date()
        now = current
        guard let event = engine.snooze(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        syncLocalNotificationForCurrentState(now: current)
        persistAndBroadcast()
    }

    func playHoldTick() {
        feedback.playHoldTick()
    }

    // MARK: - Internal State & Sync

    private func reconcileState() {
        let current = Date()
        now = current
        if let event = engine.reconcile(now: current) {
            handleTickEvent(event, now: current)
        } else if snapshot.isRinging {
            presentRingingControls()
        } else {
            feedback.stopRingingLoop()
        }
        store.saveSnapshot(engine.snapshot)
    }

    private func startTicker() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { break }
                let current = Date()
                self.now = current
                if let event = self.engine.tick(now: current) {
                    self.handleTickEvent(event, now: current)
                }
            }
        }
    }

    private func handleTickEvent(_ event: BoopFeedbackEvent, now current: Date) {
        if case .ringingStarted = event {
            presentRingingControls()
        } else {
            feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
            if case .timerStarted = event { syncLocalNotificationForCurrentState(now: current) }
        }
        persistAndBroadcast()
    }

    private func presentRingingControls() {
        // While the wrist is down, leave the interactive notification in place.
        guard isActive else { return }
        notifications.cancelTimerNotification()
        feedback.startRingingLoop(spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
    }

    private func syncLocalNotificationForCurrentState(now current: Date) {
        if case .running(_, let endDate, let label) = engine.snapshot.mode {
            let remaining = max(1, endDate.timeIntervalSince(current))
            notifications.scheduleTimerNotification(id: snapshot.timerID, duration: remaining, label: label)
        } else {
            notifications.cancelTimerNotification()
        }
    }

    private func persistAndBroadcast() {
        store.saveSnapshot(engine.snapshot)
        connectivity.send(snapshot: engine.snapshot, settings: engine.settings)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func handleRemotePayload(_ payload: BoopSyncPayload) {
        let current = Date()
        now = current
        var changed = false
        // The companion echoes timer starts; only silence audio if this device was ringing,
        // otherwise the echo cuts off the spoken confirmation that just began.
        let wasRinging = snapshot.isRinging

        if let remoteSettings = payload.settings, engine.applyRemoteSettings(remoteSettings) {
            store.saveSettings(engine.settings)
            changed = true
        }

        if let remoteSnapshot = payload.snapshot, engine.applyRemoteSnapshot(remoteSnapshot, now: current) {
            store.saveSnapshot(engine.snapshot)
            changed = true

            if engine.snapshot.isRinging {
                presentRingingControls()
            } else {
                if wasRinging { feedback.stopRingingLoop() }
                syncLocalNotificationForCurrentState(now: current)
            }
        }

        if changed {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

extension BoopWatchController: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        // Boop itself fills the foreground with Stop and Snooze.
        if notification.request.content.categoryIdentifier == BoopWatchNotificationService.categoryID,
           await isActive {
            return []
        }
        return [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionID = response.actionIdentifier
        let id = response.notification.request.content.userInfo["timerID"] as? String
        await MainActor.run {
            if let id, !self.snapshot.acceptsAlarmAction(timerID: id, at: Date()) { return }
            switch actionID {
            case BoopWatchNotificationService.stopActionID:
                self.stopRinging()
            case BoopWatchNotificationService.snoozeActionID:
                self.snoozeRinging()
            default:
                self.reconcileState()
            }
        }
    }
}
