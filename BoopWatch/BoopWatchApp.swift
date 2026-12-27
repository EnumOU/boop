import SwiftUI

@main
struct BoopWatchApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller = BoopWatchController()

    var body: some Scene {
        WindowGroup {
            BoopWatchRootView(controller: controller)
                .onOpenURL { url in
                    controller.handleDeepLink(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        controller.onAppBecomeActive()
                    }
                }
                .task {
                    controller.onAppBecomeActive()
                }
        }
    }
}
