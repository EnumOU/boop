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
    static let shared = BoopPhoneController()
    private var isActive = false
    private var foregroundAlarmID: UUID?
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
            // A notification or alarm action can stop the timer before WCSession activates.
            if self.snapshot.updatedAt.timeIntervalSince1970 > 0 ||
                self.settings.updatedAt > BoopSettings.default.updatedAt {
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

    func setActive(_ active: Bool) {
        isActive = active
        guard active else {
            if snapshot.isRinging { feedback.stopRingingLoop() }
            // If we leave during the final seconds or while ringing, restore system delivery.
            if foregroundAlarmID == snapshot.timerID {
                foregroundAlarmID = nil
                scheduleSystemAlarm()
            }
            return
        }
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
            stopRinging()
        case "snooze":
            snoozeRinging()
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

        foregroundAlarmID = nil
        switch snapshot.mode {
        case .paused:
            alarmService.pause(id: snapshot.timerID)
        case .running(_, let endDate, let label):
            if !takeOverAlarmIfNeeded() {
                alarmService.resume(id: snapshot.timerID, endDate: endDate, label: label)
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
        foregroundAlarmID = nil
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
        foregroundAlarmID = nil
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

        if scheduleAlarm { scheduleSystemAlarm() }
    }

    private func scheduleSystemAlarm() {
        foregroundAlarmID = nil
        guard !takeOverAlarmIfNeeded() else { return }
        switch snapshot.mode {
        case .running(_, let endDate, let label):
            alarmService.scheduleTimer(id: snapshot.timerID, endDate: endDate, label: label)
        case .ringing(let label, _):
            alarmService.scheduleTimer(id: snapshot.timerID, endDate: Date(), label: label)
        default:
            break
        }
    }

    // Keep AlarmKit's countdown until just before expiry. Its alert would cover the boop targets.
    @discardableResult
    private func takeOverAlarmIfNeeded() -> Bool {
        guard isActive, snapshot.needsForegroundAlarm(at: now) else { return false }
        if foregroundAlarmID != snapshot.timerID {
            foregroundAlarmID = snapshot.timerID
            alarmService.stop(id: snapshot.timerID)
        }
        return true
    }

    private func presentRingingControls() {
        guard takeOverAlarmIfNeeded() else { return }
        feedback.startRingingLoop(spokenEnabled: settings.spokenFeedbackEnabled, voicePack: settings.voicePack)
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
            presentRingingControls()
        } else {
            takeOverAlarmIfNeeded()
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
                } else if self.snapshot.isRunning {
                    self.takeOverAlarmIfNeeded()
                }
            }
        }
    }

    private func handleTickEvent(_ event: BoopFeedbackEvent) {
        switch event {
        case .timerStarted:
            commitLocalChange(event: event, scheduleAlarm: true)
        case .ringingStarted:
            presentRingingControls()
            persistAndBroadcast()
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
            if wasRinging && !snapshot.isRinging { feedback.stopRingingLoop() }
            if !snapshot.isRinging { foregroundAlarmID = nil }
            switch snapshot.mode {
            case .running:
                scheduleSystemAlarm()
            case .paused:
                alarmService.pause(id: snapshot.timerID)
            case .idle, .arming:
                alarmService.cancelAll()
            case .ringing:
                presentRingingControls()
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
            }
        case .alerting:
            if let event = engine.tick(now: current) {
                handleTickEvent(event)
            }
        case .scheduled:
            break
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
        // Boop itself fills the foreground with Stop and Snooze.
        if notification.request.content.categoryIdentifier == BoopNotificationConstants.categoryID,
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
