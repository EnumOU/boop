import AlarmKit
import BoopCore
import Foundation
import Observation
import UIKit
import UserNotifications
import WidgetKit

@Observable
@MainActor
final class BoopPhoneController: NSObject {
    private let store = BoopSharedStore()
    private let alarmService = BoopAlarmKitService()
    private let feedback = BoopPhoneFeedbackService()
    private let connectivity = BoopPhoneConnectivityService()

    private var engine: BoopTimerEngine
    private var tickTask: Task<Void, Never>?

    private(set) var now: Date = Date()
    private(set) var syncStatusLabel: String = "iPhone Standalone"
    private(set) var isCompanionActive: Bool = false

    var snapshot: BoopTimerSnapshot { engine.snapshot }
    var settings: BoopSettings { engine.settings }
    var nextStepPreset: BoopPreset? { engine.nextStepPreset }

    override init() {
        let restoredSettings = store.loadSettings()
        let restoredSnapshot = store.loadSnapshot()
        self.engine = BoopTimerEngine(
            origin: .iPhone,
            snapshot: restoredSnapshot,
            settings: restoredSettings
        )
        super.init()

        BoopNotificationConstants.registerCategories()
        UNUserNotificationCenter.current().delegate = self

        syncStatusLabel = connectivity.statusLabel
        isCompanionActive = connectivity.isCompanionActive

        connectivity.onStatusChange = { [weak self] in
            guard let self else { return }
            self.syncStatusLabel = self.connectivity.statusLabel
            self.isCompanionActive = self.connectivity.isCompanionActive
            // Application context replaces earlier messages. Retry saved preferences on activation.
            if self.settings.updatedAt > BoopSettings.default.updatedAt {
                self.connectivity.send(snapshot: self.snapshot, settings: self.settings)
            }
        }

        connectivity.onReceivePayload = { [weak self] payload in
            self?.handleRemotePayload(payload)
        }

        alarmService.onExternalAlarmStateChange = { [weak self] alarmID, state in
            self?.handleExternalAlarmChange(alarmID: alarmID, state: state)
        }

        reconcileState()
        startTicker()
    }

    func onAppBecomeActive() {
        reconcileState()
        Task {
            await alarmService.requestAuthorizationIfNeeded()
        }
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "boop" else { return }
        switch url.host?.lowercased() {
        case "step":
            if snapshot.isIdle || snapshot.isArming {
                boopToStep()
            }
        case "stop":
            if snapshot.isRinging {
                stopRinging()
            }
        case "snooze":
            if snapshot.isRinging {
                snoozeRinging()
            }
        default:
            break
        }
    }

    // MARK: - User Actions

    func startPreset(_ preset: BoopPreset) {
        let current = Date()
        now = current
        let event = engine.startPreset(preset, now: current)
        commitLocalChange(event: event, scheduleAlarm: true)
    }

    func boopToStep() {
        let current = Date()
        now = current
        if let event = engine.boopToStep(now: current) {
            commitLocalChange(event: event, scheduleAlarm: false)
        }
    }

    func togglePauseResume() {
        let current = Date()
        now = current
        guard let event = engine.togglePauseResume(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        persistAndBroadcast()
        updateIdleTimer()

        switch snapshot.mode {
        case .paused:
            alarmService.pause(id: snapshot.timerID)
        case .running(_, let endDate, let label):
            let remaining = max(1, endDate.timeIntervalSince(current))
            Task {
                await alarmService.resume(
                    id: snapshot.timerID,
                    remainingDuration: remaining,
                    snoozeDuration: settings.snoozeDuration,
                    label: label
                )
            }
        default:
            break
        }
    }

    func doubleBoopAddTime() {
        let current = Date()
        now = current
        guard let event = engine.addTime(now: current) else { return }
        commitLocalChange(event: event, scheduleAlarm: snapshot.isRunning)
    }

    func cancelTimer() {
        let current = Date()
        now = current
        let activeID = snapshot.timerID
        guard let event = engine.cancel(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        alarmService.stop(id: activeID)
        persistAndBroadcast()
        updateIdleTimer()
    }

    func stopRinging() {
        let current = Date()
        now = current
        let activeID = snapshot.timerID
        guard let event = engine.stopRinging(now: current) else { return }
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        alarmService.stop(id: activeID)
        persistAndBroadcast()
        updateIdleTimer()
    }

    func snoozeRinging() {
        let current = Date()
        now = current
        let oldID = snapshot.timerID
        guard let event = engine.snooze(now: current) else { return }
        alarmService.stop(id: oldID)
        commitLocalChange(event: event, scheduleAlarm: true)
    }

    func playHoldTick() {
        feedback.playHoldTick()
    }

    func previewVoice(_ pack: BoopVoicePack) {
        feedback.previewVoice(pack)
    }

    func stopVoicePreview() {
        feedback.stopVoicePreview()
    }

    func toggleIdleMode() {
        var updated = settings
        updated.iPhoneIdleMode = (updated.iPhoneIdleMode == .presetGrid) ? .boopToStep : .presetGrid
        saveSettings(updated)
    }

    func saveSettings(_ newSettings: BoopSettings) {
        engine.updateSettings(newSettings, now: Date())
        store.saveSettings(engine.settings)
        connectivity.send(snapshot: engine.snapshot, settings: engine.settings)
        updateIdleTimer()
    }

    // MARK: - Internal State & Sync

    private func commitLocalChange(event: BoopFeedbackEvent, scheduleAlarm: Bool) {
        feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        persistAndBroadcast()
        updateIdleTimer()

        if scheduleAlarm, case .running(_, let endDate, let label) = snapshot.mode {
            let duration = max(1, endDate.timeIntervalSince(now))
            let id = snapshot.timerID
            let snooze = settings.snoozeDuration
            Task {
                await alarmService.scheduleTimer(
                    id: id,
                    duration: duration,
                    snoozeDuration: snooze,
                    label: label
                )
            }
        }
    }

    private func persistAndBroadcast() {
        store.saveSnapshot(engine.snapshot)
        connectivity.send(snapshot: engine.snapshot, settings: engine.settings)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func reconcileState() {
        let current = Date()
        now = current
        if let event = engine.reconcile(now: current) {
            handleTickEvent(event)
        } else if snapshot.isRinging {
            feedback.startRingingLoop(spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        } else {
            feedback.stopRingingLoop()
        }
        store.saveSnapshot(engine.snapshot)
        updateIdleTimer()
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
                    self.handleTickEvent(event)
                }
            }
        }
    }

    private func handleTickEvent(_ event: BoopFeedbackEvent) {
        switch event {
        case .timerStarted:
            commitLocalChange(event: event, scheduleAlarm: true)
        case .ringingStarted:
            feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
            store.saveSnapshot(engine.snapshot)
            connectivity.send(snapshot: engine.snapshot, settings: engine.settings)
            WidgetCenter.shared.reloadAllTimelines()
            updateIdleTimer()
        default:
            feedback.handle(event, spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
        }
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

            // Mirror remote timer changes into iPhone AlarmKit + foreground ringing
            switch engine.snapshot.mode {
            case .running(_, let endDate, let label):
                if wasRinging { feedback.stopRingingLoop() }
                let remaining = max(1, endDate.timeIntervalSince(current))
                let id = engine.snapshot.timerID
                let snooze = engine.settings.snoozeDuration
                Task {
                    await alarmService.scheduleTimer(
                        id: id,
                        duration: remaining,
                        snoozeDuration: snooze,
                        label: label
                    )
                }
            case .paused:
                if wasRinging { feedback.stopRingingLoop() }
                alarmService.pause(id: engine.snapshot.timerID)
            case .idle, .arming:
                if wasRinging { feedback.stopRingingLoop() }
                Task { await alarmService.cancelAll() }
            case .ringing:
                feedback.startRingingLoop(spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
            }
        }

        if changed {
            WidgetCenter.shared.reloadAllTimelines()
            updateIdleTimer()
        }
    }

    private func handleExternalAlarmChange(alarmID: UUID, state: Alarm.State) {
        guard snapshot.timerID == alarmID else { return }
        let current = Date()
        now = current

        switch state {
        case .paused:
            if snapshot.isRunning {
                _ = engine.togglePauseResume(now: current)
                persistAndBroadcast()
                updateIdleTimer()
            }
        case .countdown:
            if snapshot.isPaused {
                _ = engine.togglePauseResume(now: current)
                persistAndBroadcast()
                updateIdleTimer()
            } else if snapshot.isRinging {
                _ = engine.snooze(now: current)
                feedback.stopRingingLoop()
                persistAndBroadcast()
                updateIdleTimer()
            }
        case .alerting:
            if snapshot.isRunning {
                _ = engine.tick(now: current)
                feedback.startRingingLoop(spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
                persistAndBroadcast()
                updateIdleTimer()
            }
        case .scheduled:
            // Alarm was dismissed/stopped externally from Lock Screen.
            if !snapshot.isIdle {
                _ = engine.cancel(now: current)
                feedback.stopRingingLoop()
                persistAndBroadcast()
                updateIdleTimer()
            }
        @unknown default:
            break
        }
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = settings.keepScreenAwake && snapshot.isActiveOrArming
    }
}

extension BoopPhoneController: UNUserNotificationCenterDelegate {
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
            case BoopNotificationConstants.stopActionID:
                self.stopRinging()
            case BoopNotificationConstants.snoozeActionID:
                self.snoozeRinging()
            default:
                self.reconcileState()
            }
        }
    }
}
