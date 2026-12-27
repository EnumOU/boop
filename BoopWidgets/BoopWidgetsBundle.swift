import SwiftUI
import WidgetKit

@main
struct BoopWidgetsBundle: WidgetBundle {
    var body: some Widget {
        BoopQuickLaunchWidget()
        BoopAlarmLiveActivity()
    }
}
