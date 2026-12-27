import Foundation

public struct BoopSyncPayload: Codable, Equatable, Sendable {
    public static let messageKey = "boop.sync.payload.v1"

    public var snapshot: BoopTimerSnapshot?
    public var settings: BoopSettings?

    public init(snapshot: BoopTimerSnapshot? = nil, settings: BoopSettings? = nil) {
        self.snapshot = snapshot
        self.settings = settings
    }

    public func toDictionary() -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return [Self.messageKey: data]
    }

    public static func fromDictionary(_ dict: [String: Any]) -> BoopSyncPayload? {
        guard let data = dict[Self.messageKey] as? Data else { return nil }
        return try? JSONDecoder().decode(BoopSyncPayload.self, from: data)
    }
}
