import ActivityKit
import AlarmKit
import BoopCore
import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class BoopAlarmKitService {
    enum AuthorizationStatus: String {
        case unknown
        case authorized
        case denied
    }

    private(set) var authorizationStatus: AuthorizationStatus = .unknown
    private var scheduledAlarmID: UUID?
    private var observationTask: Task<Void, Never>?
    private let fallbackNotificationID = "boop.timer.fallback.notification"

    var onExternalAlarmStateChange: ((UUID, Alarm.State) -> Void)?

    init() {
        refreshAuthorizationState()
        startObservingAlarmUpdates()
    }

    deinit {
        observationTask?.cancel()
    }

    func refreshAuthorizationState() {
        switch AlarmManager.shared.authorizationState {
        case .authorized:
            authorizationStatus = .authorized
        case .denied:
            authorizationStatus = .denied
        case .notDetermined:
            authorizationStatus = .unknown
        @unknown default:
            authorizationStatus = .unknown
        }
    }

    func requestAuthorizationIfNeeded() async {
        refreshAuthorizationState()
        if authorizationStatus == .unknown {
            do {
                let state = try await AlarmManager.shared.requestAuthorization()
                authorizationStatus = (state == .authorized) ? .authorized : .denied
            } catch {
                authorizationStatus = .denied
            }
        }
        // Also request local notification authorization as a graceful fallback.
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func scheduleTimer(
        id: UUID,
        duration: TimeInterval,
        snoozeDuration: TimeInterval,
        label: String
    ) async {
        await cancelAll()
        let safeDuration = max(1, duration)
        let safeSnooze = max(15, snoozeDuration)

        if authorizationStatus == .unknown {
            await requestAuthorizationIfNeeded()
        }

        if authorizationStatus == .authorized {
            do {
                let snoozeText = "+\(BoopTimeFormatter.formatShortPreset(safeSnooze))"
                let alertTitle = LocalizedStringResource(stringLiteral: "\(label) Done")
                let countdownTitle = LocalizedStringResource(stringLiteral: label)
                let pausedTitle = LocalizedStringResource(stringLiteral: "\(label) Paused")

                let snoozeButton = AlarmButton(
                    text: LocalizedStringResource(stringLiteral: snoozeText),
                    textColor: .white,
                    systemImageName: "plus.circle.fill"
                )
                let pauseButton = AlarmButton(
                    text: "Pause",
                    textColor: .white,
                    systemImageName: "pause.fill"
                )
                let resumeButton = AlarmButton(
                    text: "Resume",
                    textColor: .white,
                    systemImageName: "play.fill"
                )

                let alertPresentation: AlarmPresentation.Alert
                if #available(iOS 26.1, *) {
                    alertPresentation = AlarmPresentation.Alert(
                        title: alertTitle,
                        secondaryButton: snoozeButton,
                        secondaryButtonBehavior: .countdown
                    )
                } else {
                    let stopButton = AlarmButton(
                        text: "Stop",
                        textColor: .white,
                        systemImageName: "stop.fill"
                    )
                    alertPresentation = AlarmPresentation.Alert(
                        title: alertTitle,
                        stopButton: stopButton,
                        secondaryButton: snoozeButton,
                        secondaryButtonBehavior: .countdown
                    )
                }

                let presentation = AlarmPresentation(
                    alert: alertPresentation,
                    countdown: AlarmPresentation.Countdown(
                        title: countdownTitle,
                        pauseButton: pauseButton
                    ),
                    paused: AlarmPresentation.Paused(
                        title: pausedTitle,
                        resumeButton: resumeButton
                    )
                )

                let attributes = AlarmAttributes<BoopAlarmMetadata>(
                    presentation: presentation,
                    metadata: BoopAlarmMetadata(label: label),
                    tintColor: BoopColors.brandPink
                )

                let config = AlarmManager.AlarmConfiguration<BoopAlarmMetadata>(
                    countdownDuration: Alarm.CountdownDuration(
                        preAlert: safeDuration,
                        postAlert: safeSnooze
                    ),
                    schedule: nil,
                    attributes: attributes,
                    sound: .default
                )

                _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
                scheduledAlarmID = id
                return
            } catch {
                // Fall back to time-sensitive local notification if AlarmKit scheduling fails (e.g. simulator limitations).
            }
        }

        await scheduleFallbackNotification(duration: safeDuration, label: label)
    }

    func pause(id: UUID) {
        if let activeID = scheduledAlarmID, activeID == id {
            try? AlarmManager.shared.pause(id: activeID)
        }
        cancelFallbackNotification()
    }

    func resume(id: UUID, remainingDuration: TimeInterval, snoozeDuration: TimeInterval, label: String) async {
        if let activeID = scheduledAlarmID, activeID == id, authorizationStatus == .authorized {
            do {
                try AlarmManager.shared.resume(id: activeID)
                return
            } catch {
                // Re-schedule cleanly below if resume failed
            }
        }
        await scheduleTimer(id: id, duration: remainingDuration, snoozeDuration: snoozeDuration, label: label)
    }

    func stop(id: UUID) {
        if let activeID = scheduledAlarmID {
            try? AlarmManager.shared.stop(id: activeID)
            try? AlarmManager.shared.cancel(id: activeID)
            scheduledAlarmID = nil
        } else {
            try? AlarmManager.shared.stop(id: id)
            try? AlarmManager.shared.cancel(id: id)
        }
        cancelFallbackNotification()
    }

    func cancelAll() async {
        if let activeID = scheduledAlarmID {
            try? AlarmManager.shared.cancel(id: activeID)
            scheduledAlarmID = nil
        }
        if let existing = try? AlarmManager.shared.alarms {
            for alarm in existing {
                try? AlarmManager.shared.cancel(id: alarm.id)
            }
        }
        cancelFallbackNotification()
    }

    private func scheduleFallbackNotification(duration: TimeInterval, label: String) async {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Boop · \(label) Done"
        content.body = "Tap to stop or snooze +1 min."
        content.sound = .defaultCritical
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = BoopNotificationConstants.categoryID

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, duration), repeats: false)
        let request = UNNotificationRequest(identifier: fallbackNotificationID, content: content, trigger: trigger)
        try? await center.add(request)
    }

    private func cancelFallbackNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [fallbackNotificationID])
        center.removeDeliveredNotifications(withIdentifiers: [fallbackNotificationID])
    }

    private func startObservingAlarmUpdates() {
        observationTask = Task { [weak self] in
            for await alarms in AlarmManager.shared.alarmUpdates {
                guard !Task.isCancelled else { break }
                await MainActor.run {
                    guard let self else { return }
                    guard let trackedID = self.scheduledAlarmID else { return }
                    if let match = alarms.first(where: { $0.id == trackedID }) {
                        self.onExternalAlarmStateChange?(trackedID, match.state)
                    } else {
                        // Alarm was stopped/dismissed from Lock Screen or Dynamic Island.
                        self.scheduledAlarmID = nil
                        self.onExternalAlarmStateChange?(trackedID, .scheduled)
                    }
                }
            }
        }
    }
}

enum BoopNotificationConstants {
    static let categoryID = "BOOP_TIMER_RINGING"
    static let stopActionID = "BOOP_ACTION_STOP"
    static let snoozeActionID = "BOOP_ACTION_SNOOZE"

    static func registerCategories() {
        let snooze = UNNotificationAction(
            identifier: snoozeActionID,
            title: "+1 Min",
            options: []
        )
        let stop = UNNotificationAction(
            identifier: stopActionID,
            title: "Stop",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: categoryID,
            actions: [snooze, stop],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }
}
