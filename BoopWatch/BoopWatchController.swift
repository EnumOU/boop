import BoopCore
import Foundation
import Observation
import UserNotifications
import WidgetKit

@Observable
@MainActor
final class BoopWatchController: NSObject {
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
            // Application context replaces earlier messages. Retry saved preferences on activation.
            if self.settings.updatedAt > BoopSettings.default.updatedAt {
                self.connectivity.send(snapshot: self.snapshot, settings: self.settings)
            }
        }

        connectivity.onReceivePayload = { [weak self] payload in
            self?.handleRemotePayload(payload)
        }

        reconcileState()
        startTicker()
    }

    func onAppBecomeActive() {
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
            feedback.startRingingLoop(spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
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
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        switch event {
        case .timerStarted:
            syncLocalNotificationForCurrentState(now: current)
        case .ringingStarted:
            notifications.cancelTimerNotification()
        default:
            break
        }
        persistAndBroadcast()
    }

    private func syncLocalNotificationForCurrentState(now current: Date) {
        if case .running(_, let endDate, let label) = engine.snapshot.mode {
            let remaining = max(1, endDate.timeIntervalSince(current))
            Task {
                await notifications.scheduleTimerNotification(duration: remaining, label: label)
            }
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
                feedback.startRingingLoop(spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
                notifications.cancelTimerNotification()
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
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let actionID = response.actionIdentifier
        await MainActor.run {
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
