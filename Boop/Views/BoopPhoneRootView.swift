import BoopCore
import SwiftUI

extension BoopPhoneController: BoopTimerControls {}

struct BoopPhoneRootView: View {
    @Bindable var controller: BoopPhoneController
    @State private var showingSettings = false

    private var theme: BoopTheme { controller.settings.theme }
    private var stepping: Bool { controller.settings.iPhoneIdleMode == .boopToStep }

    var body: some View {
        Group {
            if controller.snapshot.isIdle {
                VStack(spacing: 0) {
                    header
                    if stepping {
                        BoopStepScreen(settings: controller.settings, onTap: controller.boopToStep)
                    } else {
                        presets
                    }
                    Label(controller.syncStatusLabel, systemImage: controller.isCompanionActive ? "applewatch" : "iphone")
                        .font(.footnote.weight(.medium))
                        .opacity(0.82)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity)
                        .background {
                            if theme == .paper && !stepping {
                                theme.tileColor(at: 3).ignoresSafeArea(edges: .bottom)
                            }
                        }
                }
                .foregroundStyle(theme.ink)
                .background(theme.background.ignoresSafeArea())
            } else {
                BoopTimerScreen(controller: controller)
            }
        }
        .preferredColorScheme(lightSurface ? .light : .dark)
        .statusBarHidden(controller.snapshot.isRinging)
        .onChange(of: controller.snapshot.isRinging) { _, ringing in
            if ringing { showingSettings = false }
        }
        .sheet(isPresented: $showingSettings, onDismiss: controller.stopVoicePreview) {
            BoopSettingsSheet(
                settings: controller.settings,
                onPreviewVoice: controller.previewVoice,
                onSave: controller.saveSettings
            )
        }
    }

    private var lightSurface: Bool {
        controller.snapshot.isIdle ? theme == .paper : theme != .orbit
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                if theme != .pop { Image(systemName: theme.symbol).foregroundStyle(theme.accent) }
                Text(theme == .pop ? "boop" : theme == .orbit ? "BOOP" : "Boop")
                    .font(.system(size: theme == .orbit ? 26 : 38, weight: .black, design: theme.fontDesign))
                    .tracking(-1.6)
                    .italic(theme == .orbit)
                if theme == .pop { Image(systemName: theme.symbol).offset(y: -7) }
            }
            .font(.system(size: 23, weight: .bold))
            .foregroundStyle(theme == .pop ? theme.accent : theme.ink)
            .rotationEffect(.degrees(theme == .pop ? -5 : 0))
            .accessibilityLabel("Boop")
            Spacer(minLength: 0)
            Button(action: controller.toggleIdleMode) {
                Label(stepping ? theme.presetLayout : "Step",
                      systemImage: stepping ? (theme == .paper ? "list.bullet" : "square.grid.2x2.fill") : "stairs")
                    .font(.system(size: 14, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(theme.ink.opacity(0.09), in: Capsule())
            }
            .accessibilityLabel(stepping ? "Switch to \(theme.presetLayout)" : "Switch to Boop-to-Step")
            Button { showingSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 44, height: 44)
                    .background(theme.ink.opacity(0.09), in: Circle())
            }
            .accessibilityLabel("Settings and themes")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private var presets: some View {
        GeometryReader { geo in
            let rows = theme == .paper
            let gap: CGFloat = rows ? 0 : 9
            let height = rows ? geo.size.height / 4 : (geo.size.height - gap) / 2
            let columns = Array(repeating: GridItem(.flexible(), spacing: gap), count: rows ? 1 : 2)
            LazyVGrid(columns: columns, spacing: gap) {
                ForEach(Array(controller.settings.gridPresets.enumerated()), id: \.element.id) { index, preset in
                    Button { controller.startPreset(preset) } label: {
                        presetLabel(preset, height: height)
                            .foregroundStyle(theme.tileInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: height)
                            .background(theme.tileColor(at: index),
                                        in: RoundedRectangle(cornerRadius: rows ? 0 : theme == .pop ? 30 : 16))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(BoopScaleButtonStyle())
                    .accessibilityLabel("Start \(preset.label), \(BoopTimeFormatter.spokenDuration(preset.durationSeconds))")
                }
            }
            .padding(.horizontal, rows ? 0 : 12)
        }
    }

    private func presetLabel(_ preset: BoopPreset, height: CGFloat) -> some View {
        let rows = theme == .paper
        let imageSize = rows ? min(56, height * 0.45) : min(theme == .pop ? 104 : 60, height * 0.37)
        let art = BoopIllustration(preset.label, theme: theme).frame(width: imageSize, height: imageSize)
        let title = Text(preset.label)
            .font(.system(size: 21, weight: .semibold, design: theme == .pop ? .rounded : .default))
        let duration = durationLabel(preset)
            .font(.system(size: min(72, height * (rows ? 0.48 : 0.26)),
                          weight: rows ? .medium : .bold, design: theme.fontDesign))
            .tracking(-2)
        return Group {
            if rows {
                HStack(spacing: 12) {
                    art
                    title
                    Spacer(minLength: 0)
                    duration.layoutPriority(1)
                }
                .padding(.horizontal, 20)
            } else {
                VStack(spacing: 4) {
                    art.padding(.bottom, 6)
                    duration
                    title
                }
                .padding(.horizontal, 8)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.45)
    }

    private func durationLabel(_ preset: BoopPreset) -> Text {
        let duration = preset.shortDuration
        guard duration.hasSuffix("m"), !duration.contains(" ") else { return Text(duration) }
        let unit = Text("m").font(.system(size: theme == .paper ? 24 : 32, weight: .semibold, design: theme.fontDesign))
        return Text("\(duration.dropLast())\(unit)")
    }
}

private struct BoopScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
