import BoopCore
import Foundation
import WatchKit

@MainActor
final class BoopWatchFeedbackService {
    private let voicePlayer = BoopVoicePlayer(volume: 0.9)
    private var ringingTask: Task<Void, Never>?

    func playHoldTick() {
        WKInterfaceDevice.current().play(.click)
    }

    func previewVoice(_ pack: BoopVoicePack) {
        WKInterfaceDevice.current().play(.click)
        voicePlayer.playPreview(pack: pack)
    }

    func stopVoicePreview() {
        guard ringingTask == nil else { return }
        voicePlayer.stop(releaseSession: true)
    }

    func handle(_ event: BoopFeedbackEvent, spokenEnabled: Bool, voicePack: BoopVoicePack) {
        let device = WKInterfaceDevice.current()
        switch event {
        case .stepPreset:
            device.play(.click)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .timerStarted:
            stopRingingLoop(releaseSession: !spokenEnabled)
            device.play(.start)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .paused:
            stopRingingLoop(releaseSession: !spokenEnabled)
            device.play(.directionDown)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .resumed:
            device.play(.directionUp)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .addedTime:
            device.play(.retry)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .cancelled:
            stopRingingLoop(releaseSession: !spokenEnabled)
            device.play(.failure)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .ringingStarted:
            startRingingLoop(spokenEnabled: spokenEnabled, voicePack: voicePack)

        case .snoozed:
            stopRingingLoop(releaseSession: !spokenEnabled)
            device.play(.start)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }

        case .stopped:
            stopRingingLoop(releaseSession: !spokenEnabled)
            device.play(.success)
            if spokenEnabled {
                voicePlayer.play(event: event, pack: voicePack)
            }
        }
    }

    func startRingingLoop(spokenEnabled: Bool, voicePack: BoopVoicePack) {
        stopRingingLoop(releaseSession: false)
        voicePlayer.setAlertSessionActive(true)
        ringingTask = Task { @MainActor in
            var beat = 0
            while !Task.isCancelled {
                WKInterfaceDevice.current().play(.notification)
                if spokenEnabled && beat.isMultiple(of: 5) {
                    voicePlayer.playRingingCallout(pack: voicePack)
                }
                beat += 1
                try? await Task.sleep(for: .milliseconds(1100))
            }
        }
    }

    func stopRingingLoop(releaseSession: Bool = true) {
        ringingTask?.cancel()
        ringingTask = nil
        voicePlayer.stop(releaseSession: releaseSession)
    }
}
