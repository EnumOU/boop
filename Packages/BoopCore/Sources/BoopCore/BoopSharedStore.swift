import Foundation

public final class BoopSharedStore: @unchecked Sendable {
    public static var appGroupIdentifier: String? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "BoopAppGroup") as? String,
              group.hasPrefix("group."), !group.contains("$(") else { return nil }
        return group
    }
    private static let snapshotKey = "boop.shared.snapshot.v1"
    private static let settingsKey = "boop.shared.settings.v1"

    private let defaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(suiteName: String? = BoopSharedStore.appGroupIdentifier) {
        if let suiteName, let suite = UserDefaults(suiteName: suiteName) {
            self.defaults = suite
        } else {
            self.defaults = .standard
        }
    }

    public func loadSnapshot() -> BoopTimerSnapshot? {
        guard let data = defaults.data(forKey: Self.snapshotKey) else { return nil }
        return try? decoder.decode(BoopTimerSnapshot.self, from: data)
    }

    public func saveSnapshot(_ snapshot: BoopTimerSnapshot) {
        guard let data = try? encoder.encode(snapshot) else { return }
        defaults.set(data, forKey: Self.snapshotKey)
    }

    public func loadSettings() -> BoopSettings {
        guard let data = defaults.data(forKey: Self.settingsKey),
              let decoded = try? decoder.decode(BoopSettings.self, from: data) else {
            return .default
        }
        return decoded
    }

    public func saveSettings(_ settings: BoopSettings) {
        guard let data = try? encoder.encode(settings) else { return }
        defaults.set(data, forKey: Self.settingsKey)
    }
}
