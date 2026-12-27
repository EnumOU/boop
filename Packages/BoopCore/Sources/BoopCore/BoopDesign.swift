import SwiftUI

public enum BoopColors {
    // OLED Base & Brand
    public static let oledBlack = Color(red: 0.02, green: 0.02, blue: 0.03)
    public static let brandPink = Color(red: 0.859, green: 0.153, blue: 0.467)        // #db2777
    public static let brandPinkBright = Color(red: 0.957, green: 0.447, blue: 0.714)  // #f472b6
    public static let brandPinkDeep = Color(red: 0.745, green: 0.094, blue: 0.365)    // #be185d

    // Arming (Warm Orange)
    public static let armingGlow = Color(red: 0.486, green: 0.176, blue: 0.071)       // #7c2d12
    public static let armingDeep = Color(red: 0.102, green: 0.039, blue: 0.012)       // #1a0a03
    public static let armingStroke = Color(red: 0.984, green: 0.573, blue: 0.235)     // #fb923c
    public static let armingSubtext = Color(red: 0.992, green: 0.729, blue: 0.455)    // #fdba74

    // Running (Emerald)
    public static let runningGlow = Color(red: 0.024, green: 0.373, blue: 0.275)      // #065f46
    public static let runningDeep = Color(red: 0.008, green: 0.110, blue: 0.082)      // #021c15
    public static let runningStroke = Color(red: 0.204, green: 0.827, blue: 0.600)    // #34d399
    public static let runningSubtext = Color(red: 0.431, green: 0.906, blue: 0.718)   // #6ee7b7

    // Paused (Amber)
    public static let pausedGlow = Color(red: 0.471, green: 0.208, blue: 0.059)       // #78350f
    public static let pausedDeep = Color(red: 0.110, green: 0.059, blue: 0.008)       // #1c0f02
    public static let pausedStroke = Color(red: 0.984, green: 0.749, blue: 0.141)     // #fbbf24
    public static let pausedSubtext = Color(red: 0.992, green: 0.902, blue: 0.541)    // #fde68a

    // Ringing (Split Amber + Pulsing Crimson)
    public static let snoozeTop = Color(red: 0.851, green: 0.467, blue: 0.024)        // #d97706
    public static let snoozeBottom = Color(red: 0.573, green: 0.251, blue: 0.055)     // #92400e
    public static let stopTop = Color(red: 0.937, green: 0.267, blue: 0.267)          // #ef4444
    public static let stopBottom = Color(red: 0.600, green: 0.106, blue: 0.106)       // #991b1b
    public static let stopPulseDark = Color(red: 0.863, green: 0.149, blue: 0.149)    // #dc2626

    public static func tileGradient(for color: BoopTileColor) -> LinearGradient {
        let stops: [Color]
        switch color {
        case .cobalt:
            stops = [Color(red: 0.114, green: 0.306, blue: 0.847), Color(red: 0.118, green: 0.227, blue: 0.541)]
        case .magenta:
            stops = [Color(red: 0.859, green: 0.153, blue: 0.467), Color(red: 0.616, green: 0.090, blue: 0.302)]
        case .tangerine:
            stops = [Color(red: 0.918, green: 0.345, blue: 0.047), Color(red: 0.604, green: 0.204, blue: 0.071)]
        case .emerald:
            stops = [Color(red: 0.020, green: 0.588, blue: 0.412), Color(red: 0.024, green: 0.373, blue: 0.275)]
        }
        return LinearGradient(colors: stops, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    public static func radialWash(glow: Color, deep: Color) -> RadialGradient {
        RadialGradient(
            colors: [glow, deep],
            center: UnitPoint(x: 0.5, y: 0.42),
            startRadius: 10,
            endRadius: 340
        )
    }
}
