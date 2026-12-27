import BoopCore
import SwiftUI

extension BoopWatchController: BoopTimerControls {}

struct BoopWatchRootView: View {
    @Bindable var controller: BoopWatchController
    @State private var showingThemes = false

    var body: some View {
        Group {
            if controller.snapshot.isIdle {
                BoopStepScreen(settings: controller.settings, onTap: controller.boopToStep) {
                    showingThemes = true
                }
                .accessibilityHint(controller.isPhoneReachable ? "Synced with iPhone" : "Standalone")
            } else {
                BoopTimerScreen(controller: controller)
            }
        }
        .ignoresSafeArea()
        .onChange(of: controller.snapshot.isIdle) { _, idle in
            if !idle { showingThemes = false }
        }
        .sheet(isPresented: $showingThemes, onDismiss: controller.stopVoicePreview) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Theme")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                        ForEach(BoopTheme.allCases) { theme in
                            Button {
                                controller.selectTheme(theme)
                                showingThemes = false
                            } label: {
                                BoopThemeOption(theme, selected: controller.settings.theme == theme)
                            }
                            .buttonStyle(.plain)
                        }

                        if !BoopVoiceClips.availablePacks.isEmpty {
                            Text("Voice")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 4)
                                .padding(.top, 8)
                            ForEach(BoopVoiceClips.availablePacks) { pack in
                                Button {
                                    controller.selectVoicePack(pack)
                                } label: {
                                    BoopVoiceOption(
                                        pack,
                                        theme: controller.settings.theme,
                                        selected: controller.settings.voicePack == pack
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        EnumHelpLinks()
                    }
                }
                .navigationTitle("Customize")
            }
        }
    }
}
