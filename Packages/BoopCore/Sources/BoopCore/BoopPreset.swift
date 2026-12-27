import Foundation

public enum BoopTileColor: String, Codable, CaseIterable, Hashable, Sendable {
    case cobalt
    case magenta
    case tangerine
    case emerald
}

public struct BoopPreset: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var durationSeconds: TimeInterval
    public var label: String
    public var color: BoopTileColor

    public init(
        id: UUID = UUID(),
        durationSeconds: TimeInterval,
        label: String,
        color: BoopTileColor = .magenta
    ) {
        self.id = id
        self.durationSeconds = max(5, durationSeconds)
        self.label = label
        self.color = color
    }

    public var shortDuration: String {
        BoopTimeFormatter.formatShortPreset(durationSeconds)
    }

    public static let defaultStepPresets: [BoopPreset] = [
        BoopPreset(id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!, durationSeconds: 60, label: "Quick", color: .cobalt),
        BoopPreset(id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!, durationSeconds: 180, label: "Eggs", color: .tangerine),
        BoopPreset(id: UUID(uuidString: "10000000-0000-0000-0000-000000000003")!, durationSeconds: 300, label: "Tea", color: .magenta),
        BoopPreset(id: UUID(uuidString: "10000000-0000-0000-0000-000000000004")!, durationSeconds: 600, label: "Pasta", color: .tangerine),
        BoopPreset(id: UUID(uuidString: "10000000-0000-0000-0000-000000000005")!, durationSeconds: 900, label: "Oven", color: .emerald),
        BoopPreset(id: UUID(uuidString: "10000000-0000-0000-0000-000000000006")!, durationSeconds: 1800, label: "Bake", color: .cobalt)
    ]

    public static let defaultGridPresets: [BoopPreset] = [
        BoopPreset(id: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!, durationSeconds: 60, label: "Quick", color: .cobalt),
        BoopPreset(id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!, durationSeconds: 300, label: "Tea", color: .magenta),
        BoopPreset(id: UUID(uuidString: "20000000-0000-0000-0000-000000000003")!, durationSeconds: 600, label: "Pasta", color: .tangerine),
        BoopPreset(id: UUID(uuidString: "20000000-0000-0000-0000-000000000004")!, durationSeconds: 900, label: "Oven", color: .emerald)
    ]
}
