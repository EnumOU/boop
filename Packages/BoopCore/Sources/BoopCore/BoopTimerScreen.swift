import SwiftUI

@MainActor
public protocol BoopTimerControls: AnyObject {
    var settings: BoopSettings { get }
    var snapshot: BoopTimerSnapshot { get }
    var now: Date { get }
    var nextStepPreset: BoopPreset? { get }
    func boopToStep()
    func togglePauseResume()
    func doubleBoopAddTime()
    func cancelTimer()
    func playHoldTick()
    func stopRinging()
    func snoozeRinging()
}

#if os(watchOS)
private let watch = true
#else
private let watch = false
#endif

private struct StepStrip: View {
    let settings: BoopSettings
    let index: Int
    let ink: Color
    let highlight: Color
    let highlightInk: Color

    var body: some View {
        let start = min(max(0, index - 2), max(0, settings.stepPresets.count - 6))
        HStack(spacing: 5) {
            ForEach(settings.stepPresets.indices.dropFirst(start).prefix(6), id: \.self) { i in
                Text(settings.stepPresets[i].shortDuration)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.55)
                    .lineLimit(1)
                    .frame(maxWidth: 48, minHeight: 40)
                    .foregroundStyle(i == index ? highlightInk : ink)
                    .background(i == index ? highlight : .clear, in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .accessibilityHidden(true)
    }
}

private struct Readout: View {
    let theme: BoopTheme
    let time: TimeInterval
    let label: String
    let progress: Double
    let width: CGFloat
    let clockColor: Color

    var body: some View {
        let orbit = theme == .orbit
        ZStack {
            if orbit {
                BoopDial(progress: progress)
            }
            VStack(spacing: watch ? 2 : 8) {
                Text(BoopTimeFormatter.formatClock(time))
                    .font(.system(size: width * (orbit ? 0.235 : 0.28),
                                  weight: theme == .pop ? .black : .medium, design: theme.fontDesign))
                    .monospacedDigit()
                    .tracking(-width * 0.013)
                    .foregroundStyle(clockColor)
                Text(orbit ? label.uppercased() : label)
                    .font(.system(size: watch ? 13 : 20, weight: .semibold,
                                  design: orbit ? .monospaced : .default))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.42)
            .frame(width: width * (orbit ? 0.69 : 0.92))
        }
        .frame(width: width, height: orbit ? width : nil)
    }
}

public struct BoopStepScreen: View {
    let settings: BoopSettings
    let onTap: () -> Void
    let onThemes: (() -> Void)?

    public init(settings: BoopSettings, onTap: @escaping () -> Void, onThemes: (() -> Void)? = nil) {
        self.settings = settings
        self.onTap = onTap
        self.onThemes = onThemes
    }

    public var body: some View {
        let theme = settings.theme
        GeometryReader { geo in
            let side = min(geo.size.width * 0.92, geo.size.height * (watch ? 0.66 : 0.59))
            BoopGestureSurface(mode: onThemes == nil ? .immediate : .watchIdle, ringSize: 56,
                               onSingleBoop: { _ in onTap() }, onLongBoop: { onThemes?() }) {
                VStack(spacing: watch ? 4 : 16) {
                    if let first = settings.stepPresets.first {
                        if theme == .orbit {
                            Readout(theme: theme, time: first.durationSeconds, label: first.label,
                                    progress: 1 / Double(settings.stepPresets.count), width: side, clockColor: .white)
                                .foregroundStyle(theme.accent)
                        } else {
                            BoopIllustration(theme: theme)
                                .frame(width: side * 0.56, height: side * 0.56)
                        }
                        if !watch {
                            StepStrip(settings: settings, index: 0, ink: theme.ink,
                                      highlight: theme.accent, highlightInk: theme.background)
                        }
                        Text(watch ? "Tap to step" : "Tap anywhere")
                            .font(.system(size: watch ? 18 : 28, weight: .bold, design: theme.fontDesign))
                        Text(watch ? "Hold for themes" : "Starts at \(first.shortDuration) · Auto-start after \(settings.autoStartDelay.formatted())s")
                            .font(.system(size: watch ? 11 : 15, weight: .medium))
                            .opacity(0.8)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 6)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onTap() }
            .accessibilityActions {
                if let onThemes { Button("Themes", action: onThemes) }
            }
        }
        .background(theme.background.ignoresSafeArea())
    }
}

/// Both apps use the same gesture surface and timer state, with a compact watch readout.
public struct BoopTimerScreen: View {
    private let controller: any BoopTimerControls
    private var theme: BoopTheme { controller.settings.theme }
    private var snapshot: BoopTimerSnapshot { controller.snapshot }

    public init(controller: any BoopTimerControls) {
        self.controller = controller
    }

    public var body: some View {
        if snapshot.isRinging {
            BoopRingingControls(settings: controller.settings, label: snapshot.displayLabel,
                                stop: controller.stopRinging, snooze: controller.snoozeRinging)
                .ignoresSafeArea()
        } else {
            let colors = theme.timerColors(for: snapshot)
            BoopGestureSurface(
                mode: snapshot.isArming ? .immediate : .active,
                ringSize: watch ? 58 : 96,
                onSingleBoop: { _ in primaryAction() },
                onDoubleBoop: controller.doubleBoopAddTime,
                onLongBoop: controller.cancelTimer,
                onHoldProgressTick: controller.playHoldTick
            ) {
                GeometryReader { geo in
                    countdown(size: geo.size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .offset(y: watch ? 5 : 0)
                        .foregroundStyle(colors.ink)
                }
            }

            .background(colors.background.ignoresSafeArea())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { primaryAction() }
            .accessibilityActions {
                if !snapshot.isArming {
                    Button("Add time", action: controller.doubleBoopAddTime)
                    Button("Cancel timer", action: controller.cancelTimer)
                }
            }
        }
    }

    private func primaryAction() {
        if snapshot.isArming { controller.boopToStep() } else { controller.togglePauseResume() }
    }

    private func countdown(size: CGSize) -> some View {
        let settings = controller.settings
        let now = controller.now
        let arming = snapshot.isArming
        let paused = snapshot.isPaused
        let orbit = theme == .orbit
        let progress = arming ? 1 - snapshot.armingProgress(at: now, autoStartDelay: settings.autoStartDelay)
                              : snapshot.progress(at: now)
        let side = min(size.width * 0.94, size.height * (watch ? 0.66 : 0.57))
        let artSize = min(size.height * 0.21, side * (theme == .pop ? 0.42 : 0.28))
        return VStack(spacing: watch ? 3 : 16) {
            if !watch { Spacer(minLength: 0) }
            Group {
                if arming {
                    Text("Starts in \(String(format: "%.1f", snapshot.armingRemaining(at: now)))s")
                } else {
                    Label(paused ? "Paused" : "Running", systemImage: paused ? "pause.fill" : "play.fill")
                }
            }
            .font(.system(size: watch ? 12 : 17, weight: .bold, design: orbit ? .monospaced : .rounded))

            if !watch && !orbit {
                BoopIllustration(snapshot.displayLabel, theme: theme)
                    .frame(width: artSize, height: artSize)
            }

            Readout(theme: theme, time: snapshot.remainingTime(at: now), label: snapshot.displayLabel,
                    progress: progress, width: side, clockColor: orbit ? .white : theme.timerColors(for: snapshot).ink)
            if !orbit {
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
                    .accessibilityHidden(true)
                    .tint(theme.timerColors(for: snapshot).ink)
                    .frame(width: size.width * 0.72)
            }

            if case .arming(let index, _, _, _) = snapshot.mode {
                if !watch {
                    let colors = theme.timerColors(for: snapshot)
                    StepStrip(settings: settings, index: index, ink: colors.ink,
                              highlight: colors.ink, highlightInk: colors.background)
                }
                if let next = controller.nextStepPreset {
                    Text("Tap for \(next.shortDuration)").font(.system(size: watch ? 12 : 18, weight: .semibold))
                }
            } else if watch {
                Text(paused ? "Tap to resume" : "Tap to pause").font(.system(size: 12, weight: .medium))
            } else {
                if case .running(_, let end, _) = snapshot.mode {
                    Text("Ends \(BoopTimeFormatter.formatEndTime(end))").font(.subheadline)
                }
                Spacer(minLength: 0)
                HStack {
                    hint("Tap", paused ? "Resume" : "Pause")
                    hint("Double tap", "+" + BoopTimeFormatter.formatShortPreset(settings.doubleBoopIncrement))
                    hint("Hold 1.2s", "Cancel")
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
            if arming && !watch { Spacer(minLength: 0) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.55)
    }

    private func hint(_ gesture: String, _ action: String) -> some View {
        VStack(spacing: 3) {
            Text(gesture).bold()
            Text(action)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity)
    }
}

/// The Watch notification and both full-screen timers use the same two tap targets.
public struct BoopRingingControls: View {
    private let settings: BoopSettings
    private let label: String
    private let stop: () -> Void
    private let snooze: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    public init(settings: BoopSettings, label: String, stop: @escaping () -> Void, snooze: @escaping () -> Void) {
        self.settings = settings
        self.label = label
        self.stop = stop
        self.snooze = snooze
    }

    public var body: some View {
        let theme = settings.theme
        let stopColor = Color(boop: theme == .paper ? 0xbc3021 : theme == .pop ? 0xdf2039 : 0xff4638)
        let duration = BoopTimeFormatter.formatShortPreset(settings.snoozeDuration)
        return GeometryReader { geo in
            VStack(spacing: 0) {
                Button(action: snooze) {
                    VStack {
                        Text("+\(duration)").font(.system(size: watch ? 24 : 52, weight: .bold, design: theme.fontDesign))
                        if !watch { Text("Snooze").font(.headline) }
                    }
                    .foregroundStyle(Color(boop: 0x321908))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(boop: 0xffcb54))
                    .contentShape(Rectangle())
                }
                .frame(height: geo.size.height * 0.35)
                .accessibilityLabel("Snooze for \(duration)")

                Button(action: stop) {
                    VStack {
                        if !watch { Image(systemName: "bell.badge").font(.system(size: 60)) }
                        Text(theme == .orbit ? "STOP" : "Stop")
                            .font(.system(size: watch ? 40 : 100, weight: .bold, design: theme.fontDesign))
                        Text(label + " · Time’s up")
                            .font(.system(size: watch ? 12 : 21, weight: .semibold))
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(theme == .orbit ? Color.black : Color.white)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(stopColor.brightness(pulse ? -0.10 : 0))
                    .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
        }
        .onAppear {
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 0.75).repeatForever()) { pulse = true }
            }
        }
    }
}
