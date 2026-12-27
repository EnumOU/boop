import BoopCore
import SwiftUI
import UserNotifications

@main
struct BoopWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let controller = BoopWatchController.shared

    var body: some Scene {
        WindowGroup {
            BoopWatchRootView(controller: controller)
                .onOpenURL { url in
                    controller.handleDeepLink(url)
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    controller.setActive(phase == .active)
                }
        }
        WKNotificationScene(controller: BoopTimerNotification.self,
                            category: BoopWatchNotificationService.categoryID)
    }
}

final class BoopTimerNotification: WKUserNotificationHostingController<BoopNotificationView> {
    override class var isInteractive: Bool { true }
    private var timerID: String?

    override func didReceive(_ notification: UNNotification) {
        timerID = notification.request.content.userInfo["timerID"] as? String
        notificationActions = []
    }

    override var body: BoopNotificationView {
        let controller = BoopWatchController.shared
        return BoopNotificationView(controls: BoopRingingControls(
            settings: controller.settings, label: controller.snapshot.displayLabel,
            stop: { [weak self] in self?.respond(controller.stopRinging) },
            snooze: { [weak self] in self?.respond(controller.snoozeRinging) }
        ))
    }

    private func respond(_ action: () -> Void) {
        defer { performDismissAction() }
        if let timerID, !BoopWatchController.shared.snapshot.acceptsAlarmAction(timerID: timerID, at: Date()) { return }
        action()
    }
}

struct BoopNotificationView: View {
    let controls: BoopRingingControls

    var body: some View {
        controls
            .frame(height: 130)
            .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
