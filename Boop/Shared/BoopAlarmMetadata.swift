import AlarmKit
import Foundation

@available(iOS 26.0, *)
public struct BoopAlarmMetadata: AlarmMetadata {
    public var label: String

    public init(label: String) {
        self.label = label
    }
}
