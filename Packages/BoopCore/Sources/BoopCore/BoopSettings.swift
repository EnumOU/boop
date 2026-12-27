import Foundation

public enum BoopIPhoneIdleMode: String, Codable, CaseIterable, Equatable, Sendable {
    case presetGrid
    case boopToStep
}

public enum BoopTheme: String, Codable, CaseIterable, Identifiable, Sendable {
    case pop, orbit, paper

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var defaultMode: BoopIPhoneIdleMode { self == .orbit ? .boopToStep : .presetGrid }
    public var presetLayout: String { self == .paper ? "Rows" : "Grid" }
}

public struct BoopSettings: Codable, Equatable, Sendable {
    public var autoStartDelay: TimeInterval
    public var doubleBoopIncrement: TimeInterval
    public var snoozeDuration: TimeInterval
    public var spokenFeedbackEnabled: Bool
    public var keepScreenAwake: Bool
    public var iPhoneIdleMode: BoopIPhoneIdleMode
    // Optional storage keeps v1 settings and sync payloads decodable without migration.
    private var selectedTheme: BoopTheme?
    private var savedModes: [String: BoopIPhoneIdleMode]?
    private var selectedVoicePack: BoopVoicePack?

    public var theme: BoopTheme {
        get { selectedTheme ?? .pop }
        set {
            guard newValue != theme else { return }
            if savedModes == nil { savedModes = [:] }
            let previous = theme.rawValue
            savedModes?[previous] = iPhoneIdleMode
            selectedTheme = newValue
            iPhoneIdleMode = savedModes?[newValue.rawValue] ?? newValue.defaultMode
        }
    }

    public var voicePack: BoopVoicePack {
        get { selectedVoicePack ?? .playful }
        set { selectedVoicePack = newValue }
    }

    public var stepPresets: [BoopPreset]
    public var gridPresets: [BoopPreset]
    public var updatedAt: Date

    public init(
        autoStartDelay: TimeInterval = 2.0,
        doubleBoopIncrement: TimeInterval = 60,
        snoozeDuration: TimeInterval = 60,
        spokenFeedbackEnabled: Bool = true,
        keepScreenAwake: Bool = true,
        iPhoneIdleMode: BoopIPhoneIdleMode = .presetGrid,
        stepPresets: [BoopPreset] = BoopPreset.defaultStepPresets,
        gridPresets: [BoopPreset] = BoopPreset.defaultGridPresets,
        updatedAt: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.autoStartDelay = max(0.8, min(5.0, autoStartDelay))
        self.doubleBoopIncrement = max(15, doubleBoopIncrement)
        self.snoozeDuration = max(15, snoozeDuration)
        self.spokenFeedbackEnabled = spokenFeedbackEnabled
        self.keepScreenAwake = keepScreenAwake
        self.iPhoneIdleMode = iPhoneIdleMode
        self.stepPresets = stepPresets.isEmpty ? BoopPreset.defaultStepPresets : stepPresets
        self.gridPresets = gridPresets.count == 4 ? gridPresets : BoopPreset.defaultGridPresets
        self.updatedAt = updatedAt
    }

    public static let `default` = BoopSettings()
}
