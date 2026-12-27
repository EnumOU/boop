import SwiftUI

extension Color {
    init(boop rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 255) / 255,
            green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255
        )
    }
}

public extension BoopTheme {
    var background: Color {
        switch self {
        case .pop: Color(boop: 0x141116)
        case .orbit: Color(boop: 0x080a09)
        case .paper: Color(boop: 0xfff6e6)
        }
    }

    var ink: Color { self == .paper ? Color(boop: 0x341c16) : .white }
    var accent: Color {
        switch self {
        case .pop: Color(boop: 0xff91c8)
        case .orbit: Color(boop: 0xc3ff52)
        case .paper: Color(boop: 0xc63814)
        }
    }

    var fontDesign: Font.Design {
        switch self {
        case .pop: .rounded
        case .orbit: .default
        case .paper: .serif
        }
    }

    var symbol: String {
        switch self {
        case .pop: "sparkle"
        case .orbit: "circle.dotted"
        case .paper: "asterisk"
        }
    }

    func tileColor(at index: Int) -> Color {
        let colors: [UInt32] = switch self {
        case .pop: [0xafabff, 0xff9bd0, 0xffad54, 0xc7ef77]
        case .orbit: [0x191d19]
        case .paper: [0xffe8cb, 0xffcc9f, 0xffa36e, 0xff8257]
        }
        return Color(boop: colors[index % colors.count])
    }

    var tileInk: Color { self == .orbit ? accent : Color(boop: 0x24171a) }

    func timerColors(for snapshot: BoopTimerSnapshot) -> (background: Color, ink: Color) {
        switch self {
        case .pop:
            let tone: UInt32 = snapshot.isArming ? 0xff9bce : snapshot.isPaused ? 0xffd167 : 0x83ecc3
            return (Color(boop: tone), Color(boop: 0x15231c))
        case .orbit:
            if snapshot.isArming { return (Color(boop: 0x1b1429), Color(boop: 0xd5a5ff)) }
            if snapshot.isPaused { return (Color(boop: 0x382003), Color(boop: 0xffba41)) }
            return (Color(boop: 0x042b20), Color(boop: 0x67ffab))
        case .paper:
            let tone: UInt32 = snapshot.isArming ? 0xfad3bb : snapshot.isPaused ? 0xffd890 : 0xbdebcb
            return (Color(boop: tone), ink)
        }
    }
}

/// A single-color stopwatch for small surfaces that supply their own tint.
public struct BoopMark: View {
    private let size: CGFloat

    public init(size: CGFloat) {
        self.size = size
    }

    public var body: some View {
        Image("boop-mark", bundle: .module)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("Boop timer")
    }
}

public struct BoopIllustration: View {
    private let name: String
    private let theme: BoopTheme

    public init(_ label: String, theme: BoopTheme) {
        self.theme = theme
        let key = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let known = ["quick", "eggs", "tea", "pasta", "oven", "bake"]
        name = known.contains(key) ? key : "timer"
    }

    public init(theme: BoopTheme) {
        self.theme = theme
        name = theme == .pop ? "mascot" : "timer"
    }

    public var body: some View {
        Image((theme == .pop ? "pop-" : "line-") + name, bundle: .module)
            .renderingMode(theme == .pop ? .original : .template)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

/// A compact sample used in both pickers, independent of the currently selected colors.
public struct BoopThemeOption: View {
    let theme: BoopTheme
    let selected: Bool

    public init(_ theme: BoopTheme, selected: Bool) {
        self.theme = theme
        self.selected = selected
    }

    public var body: some View {
        HStack(spacing: 10) {
            Group {
                if theme == .orbit {
                    BoopDial(progress: 0.7)
                } else {
                    BoopIllustration(theme: theme)
                }
            }
            .foregroundStyle(theme.accent)
            .frame(width: 32, height: 32)
            Text(theme.title)
                .font(.system(.headline, design: theme.fontDesign, weight: .bold))
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(theme.accent)
            }
        }
        .padding(10)
        .foregroundStyle(theme.ink)
        .background(theme.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(theme.accent, lineWidth: selected ? 2 : 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A compact voice pack option used in iPhone Settings and the Apple Watch customization sheet.
public struct BoopVoiceOption: View {
    let pack: BoopVoicePack
    let theme: BoopTheme
    let selected: Bool

    public init(_ pack: BoopVoicePack, theme: BoopTheme, selected: Bool) {
        self.pack = pack
        self.theme = theme
        self.selected = selected
    }

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: pack.symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(selected ? theme.accent : theme.ink.opacity(0.75))
                .frame(width: 32, height: 32)
                .background(theme.ink.opacity(0.09), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(pack.title)
                    .font(.system(.headline, design: theme.fontDesign, weight: .bold))
                Text(pack.subtitle)
                    .font(.caption)
                    .opacity(0.72)
            }
            Spacer(minLength: 0)
            Image(systemName: selected ? "speaker.wave.2.fill" : "play.circle")
                .foregroundStyle(selected ? theme.accent : theme.ink.opacity(0.45))
        }
        .padding(10)
        .foregroundStyle(theme.ink)
        .background(theme.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(theme.accent, lineWidth: selected ? 2 : 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(pack.title), \(pack.subtitle)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct BoopDial: View {
    let progress: Double

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.rotate(by: .degrees(-150))
            for i in 0..<60 {
                let major = i.isMultiple(of: 10) || i == 59
                var tick = Path()
                tick.move(to: CGPoint(x: 0, y: -0.48 * side))
                tick.addLine(to: CGPoint(x: 0, y: -(major ? 0.37 : 0.41) * side))
                context.opacity = Double(i) < progress * 60 ? 1 : 0.21
                context.stroke(tick, with: .foreground,
                               style: StrokeStyle(lineWidth: side * (major ? 0.021 : 0.013), lineCap: .round))
                context.rotate(by: .degrees(300.0 / 59))
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}
