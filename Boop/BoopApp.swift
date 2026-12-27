import SwiftUI

@main
struct BoopApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller = BoopPhoneController()

    var body: some Scene {
        WindowGroup {
            BoopPhoneRootView(controller: controller)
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
