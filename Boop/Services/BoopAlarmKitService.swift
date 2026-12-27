import ActivityKit
import AlarmKit
import AppIntents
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
    private var scheduleTask: Task<Void, Never>?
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

    func scheduleTimer(id: UUID, endDate: Date, label: String) {
        // Serialize replacements, including a return to the background during handoff.
        let previous = scheduleTask
        cancelAll()
        scheduleTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            await self.installTimer(id: id, endDate: endDate, label: label)
        }
    }

    private func installTimer(id: UUID, endDate: Date, label: String) async {
        if authorizationStatus == .unknown {
            await requestAuthorizationIfNeeded()
        }

        guard !Task.isCancelled else { return }
        let safeDuration = max(1, endDate.timeIntervalSinceNow)
        if authorizationStatus == .authorized {
            do {
                let alertTitle = LocalizedStringResource(stringLiteral: "\(label) Done")
                let countdownTitle = LocalizedStringResource(stringLiteral: label)
                let pausedTitle = LocalizedStringResource(stringLiteral: "\(label) Paused")

                // The system owns the primary Stop control (which may require a slide).
                // Use the prominent tap target for a background Stop, even when locked.
                let boopButton = AlarmButton(
                    text: "Boop to Stop",
                    textColor: .white,
                    systemImageName: "stop.fill"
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
                        secondaryButton: boopButton,
                        secondaryButtonBehavior: .custom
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
                        secondaryButton: boopButton,
                        secondaryButtonBehavior: .custom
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
                    tintColor: BoopColors.stopPulseDark
                )

                let config = AlarmManager.AlarmConfiguration<BoopAlarmMetadata>(
                    countdownDuration: Alarm.CountdownDuration(
                        preAlert: safeDuration,
                        postAlert: nil
                    ),
                    schedule: nil,
                    attributes: attributes,
                    stopIntent: StopBoopAlarm(timerID: id),
                    secondaryIntent: StopBoopAlarm(timerID: id),
                    sound: .default
                )

                _ = try await AlarmManager.shared.schedule(id: id, configuration: config)
                guard !Task.isCancelled else {
                    try? AlarmManager.shared.cancel(id: id)
                    return
                }
                scheduledAlarmID = id
                return
            } catch {
                // Fall back to time-sensitive local notification if AlarmKit scheduling fails (e.g. simulator limitations).
            }
        }

        guard !Task.isCancelled else { return }
        await scheduleFallbackNotification(id: id, duration: max(1, endDate.timeIntervalSinceNow), label: label)
        if Task.isCancelled { cancelFallbackNotification() }
    }

    func pause(id: UUID) {
        scheduleTask?.cancel()
        if let activeID = scheduledAlarmID, activeID == id {
            try? AlarmManager.shared.pause(id: activeID)
        }
        cancelFallbackNotification()
    }

    func resume(id: UUID, endDate: Date, label: String) {
        if let activeID = scheduledAlarmID, activeID == id, authorizationStatus == .authorized {
            do {
                try AlarmManager.shared.resume(id: activeID)
                return
            } catch {
                // Re-schedule cleanly below if resume failed
            }
        }
        scheduleTimer(id: id, endDate: endDate, label: label)
    }

    func stop(id: UUID) {
        scheduleTask?.cancel()
        scheduledAlarmID = nil
        try? AlarmManager.shared.stop(id: id)
        try? AlarmManager.shared.cancel(id: id)
        cancelFallbackNotification()
    }

    func cancelAll() {
        scheduleTask?.cancel()
        scheduledAlarmID = nil
        if let existing = try? AlarmManager.shared.alarms {
            for alarm in existing {
                try? AlarmManager.shared.cancel(id: alarm.id)
            }
        }
        cancelFallbackNotification()
    }

    private func scheduleFallbackNotification(id: UUID, duration: TimeInterval, label: String) async {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Boop · \(label) Done"
        content.body = "Tap to open Stop and Snooze."
        content.userInfo = ["timerID": id.uuidString]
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
                        // A foreground handoff also removes the alarm. Only a Stop action ends the timer.
                        self.scheduledAlarmID = nil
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
            title: "Snooze",
            options: []
        )
        let stop = UNNotificationAction(
            identifier: stopActionID,
            title: "Stop",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: categoryID,
            actions: [stop, snooze],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }
}

struct StopBoopAlarm: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Boop Alarm"
    static let isDiscoverable = false
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Timer ID") var timerID: String

    init() {}

    init(timerID: UUID) {
        self.timerID = timerID.uuidString
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let controller = BoopPhoneController.shared
        if controller.snapshot.acceptsAlarmAction(timerID: timerID, at: Date()) {
            controller.stopRinging()
        }
        return .result()
    }
}
