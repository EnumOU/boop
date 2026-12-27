import Foundation
import UserNotifications

@MainActor
final class BoopWatchNotificationService {
    static let categoryID = "BOOP_WATCH_TIMER_RINGING"
    static let stopActionID = "BOOP_WATCH_ACTION_STOP"
    static let snoozeActionID = "BOOP_WATCH_ACTION_SNOOZE"

    private let notificationID = "boop.watch.timer.notification"

    init() {
        registerCategories()
    }

    func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func scheduleTimerNotification(duration: TimeInterval, label: String) async {
        cancelTimerNotification()
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Boop · \(label) Done"
        content.body = "Boop to stop or snooze +1 min."
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.categoryIdentifier = Self.categoryID

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, duration), repeats: false)
        let request = UNNotificationRequest(identifier: notificationID, content: content, trigger: trigger)
        try? await center.add(request)
    }

    func cancelTimerNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [notificationID])
    }

    private func registerCategories() {
        let snooze = UNNotificationAction(
            identifier: Self.snoozeActionID,
            title: "+1 Min",
            options: []
        )
        let stop = UNNotificationAction(
            identifier: Self.stopActionID,
            title: "Stop",
            options: [.destructive]
        )
        let category = UNNotificationCategory(
            identifier: Self.categoryID,
            actions: [snooze, stop],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }
}
