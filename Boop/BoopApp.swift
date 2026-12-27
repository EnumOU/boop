import SwiftUI

@main
struct BoopApp: App {
    @Environment(\.scenePhase) private var scenePhase
    private let controller = BoopPhoneController.shared

    var body: some Scene {
        WindowGroup {
            BoopPhoneRootView(controller: controller)
                #if os(iOS)
                .task { await EnumSupportSections.observeTips() }
                #endif
                .onOpenURL { url in
                    controller.handleDeepLink(url)
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    controller.setActive(phase == .active)
                }
        }
    }
}
