import BoopCore
import SwiftUI

struct BoopSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: BoopSettings
    let onPreviewVoice: (BoopVoicePack) -> Void
    let onSave: (BoopSettings) -> Void

    init(
        settings: BoopSettings,
        onPreviewVoice: @escaping (BoopVoicePack) -> Void = { _ in },
        onSave: @escaping (BoopSettings) -> Void
    ) {
        _draft = State(initialValue: settings)
        self.onPreviewVoice = onPreviewVoice
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(BoopTheme.allCases) { theme in
                        Button { draft.theme = theme } label: {
                            BoopThemeOption(theme, selected: draft.theme == theme)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
                    }
                } header: {
                    Text("Theme")
                } footer: {
                    Text("Applies to iPhone and Apple Watch. Each theme remembers its iPhone idle mode.")
                }

                Section {
                    Toggle("Spoken Confirmations & Alerts", isOn: $draft.spokenFeedbackEnabled)
                    if draft.spokenFeedbackEnabled {
                        ForEach(BoopVoiceClips.availablePacks) { pack in
                            Button {
                                draft.voicePack = pack
                                onPreviewVoice(pack)
                            } label: {
                                BoopVoiceOption(pack, theme: draft.theme, selected: draft.voicePack == pack)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
                        }
                    }
                } header: {
                    Text("Voice")
                } footer: {
                    if BoopVoiceClips.availablePacks.isEmpty {
                        Text("Spoken feedback uses the system voice on each device.")
                    } else {
                        Text("Tap a voice to preview. Syncs across iPhone and Apple Watch.")
                    }
                }

                Section("Boop Behavior") {
                    Picker("iPhone Idle Mode", selection: $draft.iPhoneIdleMode) {
                        Text(draft.theme == .paper ? "Full-width rows" : "2×2 grid").tag(BoopIPhoneIdleMode.presetGrid)
                        Text("Full-Screen Boop-to-Step").tag(BoopIPhoneIdleMode.boopToStep)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Auto-Start Delay")
                            Spacer()
                            Text(String(format: "%.1fs", draft.autoStartDelay))
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $draft.autoStartDelay, in: 1.0...4.0, step: 0.5)
                            .tint(draft.theme.accent)
                    }

                    Picker("Double-Boop Add Time", selection: $draft.doubleBoopIncrement) {
                        Text("+30 sec").tag(TimeInterval(30))
                        Text("+1 min").tag(TimeInterval(60))
                        Text("+2 min").tag(TimeInterval(120))
                        Text("+5 min").tag(TimeInterval(300))
                    }

                    Picker("Snooze Duration", selection: $draft.snoozeDuration) {
                        Text("+1 min").tag(TimeInterval(60))
                        Text("+2 min").tag(TimeInterval(120))
                        Text("+5 min").tag(TimeInterval(300))
                    }

                    Toggle("Keep Screen Awake While Active", isOn: $draft.keepScreenAwake)
                }

                Section("iPhone Presets") {
                    ForEach($draft.gridPresets) { $preset in
                        HStack {
                            TextField("Label", text: $preset.label)
                            Spacer()
                            Stepper(
                                preset.shortDuration,
                                value: Binding(
                                    get: { Int(preset.durationSeconds / 60) },
                                    set: { preset.durationSeconds = TimeInterval(max(1, $0) * 60) }
                                ),
                                in: 1...120
                            )
                            .fixedSize()
                        }
                    }
                }

                Section("Boop-to-Step Sequence") {
                    ForEach($draft.stepPresets) { $preset in
                        HStack {
                            TextField("Label", text: $preset.label)
                            Spacer()
                            Stepper(
                                preset.shortDuration,
                                value: Binding(
                                    get: { Int(preset.durationSeconds / 60) },
                                    set: { preset.durationSeconds = TimeInterval(max(1, $0) * 60) }
                                ),
                                in: 1...180
                            )
                            .fixedSize()
                        }
                    }
                    .onDelete { indices in
                        guard draft.stepPresets.count > 1 else { return }
                        draft.stepPresets.remove(atOffsets: indices)
                    }

                    Button {
                        let lastDuration = draft.stepPresets.last?.durationSeconds ?? 300
                        draft.stepPresets.append(
                            BoopPreset(durationSeconds: lastDuration + 300, label: "Custom", color: .magenta)
                        )
                    } label: {
                        Label("Add Step Preset", systemImage: "plus.circle.fill")
                            .foregroundStyle(draft.theme.accent)
                    }
                }

                EnumSupportSections()

                Section {
                    Button("Reset to Defaults", role: .destructive) {
                        draft = .default
                    }
                }
            }
            .id(draft.theme)
            .navigationTitle("Boop Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(draft)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .tint(draft.theme.accent)
        .preferredColorScheme(draft.theme == .paper ? .light : .dark)
    }
}
