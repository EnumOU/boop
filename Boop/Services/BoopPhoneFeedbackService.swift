import AudioToolbox
import BoopCore
import Foundation
import UIKit

@MainActor
final class BoopPhoneFeedbackService {
    private let voicePlayer = BoopVoicePlayer(volume: 0.95)
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)
    private let notificationFeedback = UINotificationFeedbackGenerator()

    private var ringingLoopTask: Task<Void, Never>?

    init() {
        lightImpact.prepare()
        mediumImpact.prepare()
        heavyImpact.prepare()
        notificationFeedback.prepare()
    }

    func playHoldTick() {
        lightImpact.impactOccurred(intensity: 0.7)
    }

    func previewVoice(_ pack: BoopVoicePack) {
        lightImpact.impactOccurred(intensity: 0.6)
        voicePlayer.playPreview(pack: pack)
    }

    func stopVoicePreview() {
        guard ringingLoopTask == nil else { return }
        voicePlayer.stop(releaseSession: true)
    }

    func handle(_ event: BoopFeedbackEvent, spokenEnabled: Bool, voicePack: BoopVoicePack) {
        switch event {
        case .stepPreset:
            mediumImpact.impactOccurred(intensity: 0.9)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .timerStarted:
            stopRingingLoop(releaseSession: !spokenEnabled)
            heavyImpact.impactOccurred(intensity: 1.0)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .paused:
            stopRingingLoop(releaseSession: !spokenEnabled)
            lightImpact.impactOccurred(intensity: 0.8)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(90))
                lightImpact.impactOccurred(intensity: 0.6)
            }
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .resumed:
            mediumImpact.impactOccurred(intensity: 0.95)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .addedTime:
            mediumImpact.impactOccurred(intensity: 0.7)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(75))
                heavyImpact.impactOccurred(intensity: 1.0)
            }
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .cancelled:
            stopRingingLoop(releaseSession: !spokenEnabled)
            notificationFeedback.notificationOccurred(.warning)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .ringingStarted:
            startRingingLoop(spokenEnabled: spokenEnabled, voicePack: voicePack)

        case .snoozed:
            stopRingingLoop(releaseSession: !spokenEnabled)
            heavyImpact.impactOccurred(intensity: 1.0)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .stopped:
            stopRingingLoop(releaseSession: !spokenEnabled)
            notificationFeedback.notificationOccurred(.success)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }
        }
    }

    func startRingingLoop(spokenEnabled: Bool, voicePack: BoopVoicePack) {
        stopRingingLoop(releaseSession: false)
        voicePlayer.setAlertSessionActive(true)
        ringingLoopTask = Task { @MainActor in
            var beat = 0
            while !Task.isCancelled {
                notificationFeedback.notificationOccurred(.error)
                if spokenEnabled && beat.isMultiple(of: 4) {
                    voicePlayer.playRingingCallout(pack: voicePack)
                } else {
                    AudioServicesPlaySystemSound(1005)
                }
                beat += 1
                try? await Task.sleep(for: .milliseconds(1250))
            }
        }
    }

    func stopRingingLoop(releaseSession: Bool = true) {
        ringingLoopTask?.cancel()
        ringingLoopTask = nil
        voicePlayer.stop(releaseSession: releaseSession)
    }
}
