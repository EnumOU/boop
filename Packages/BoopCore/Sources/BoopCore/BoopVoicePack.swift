import AVFoundation
import Foundation

public enum BoopVoicePack: String, Codable, CaseIterable, Identifiable, Sendable {
    case playful
    case butler
    case natural

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .playful: "Playful"
        case .butler: "Butler"
        case .natural: "Natural"
        }
    }

    public var subtitle: String {
        switch self {
        case .playful: "Cheeky & upbeat"
        case .butler: "Posh British charm"
        case .natural: "Clean & crisp"
        }
    }

    public var symbol: String {
        switch self {
        case .playful: "sparkles"
        case .butler: "crown"
        case .natural: "waveform"
        }
    }

    var preferredFallbackLanguage: String {
        switch self {
        case .butler: "en-GB"
        case .playful, .natural: "en-US"
        }
    }
}

/// Resolve optional voice recordings for timer events.
public enum BoopVoiceClips {
    public static let subdirectoryRoot = "VoicePacks"

    public static let availablePacks = BoopVoicePack.allCases.filter {
        clipURL(named: "preview", pack: $0) != nil
    }

    public static let durationKeys: [Int: String] = [
        30: "30s",
        60: "1m",
        120: "2m",
        180: "3m",
        240: "4m",
        300: "5m",
        360: "6m",
        420: "7m",
        480: "8m",
        600: "10m",
        720: "12m",
        900: "15m",
        1200: "20m",
        1500: "25m",
        1800: "30m",
        2700: "45m",
        3600: "60m"
    ]

    public static func durationKey(for seconds: TimeInterval) -> String? {
        let rounded = Int(round(seconds))
        return durationKeys[rounded]
    }

    public static func clipURL(named clipName: String, pack: BoopVoicePack) -> URL? {
        Bundle.module.url(
            forResource: clipName,
            withExtension: "m4a",
            subdirectory: "\(subdirectoryRoot)/\(pack.rawValue)"
        )
    }

    public static func availableVariations(prefix: String, maxCount: Int = 3, pack: BoopVoicePack) -> [String] {
        (1...maxCount).compactMap { index in
            let name = "\(prefix)_\(index)"
            return clipURL(named: name, pack: pack) != nil ? name : nil
        }
    }

    /// Returns candidate bundled clip names for a feedback event, or `nil` when enhanced speech fallback is needed.
    public static func candidateClips(for event: BoopFeedbackEvent, pack: BoopVoicePack) -> [String]? {
        switch event {
        case .stepPreset(let preset):
            guard let key = durationKey(for: preset.durationSeconds) else { return nil }
            let name = "dur_\(key)"
            return clipURL(named: name, pack: pack) != nil ? [name] : nil

        case .timerStarted(let duration, _):
            if let key = durationKey(for: duration) {
                let exact = "started_\(key)"
                if clipURL(named: exact, pack: pack) != nil {
                    return [exact]
                }
                if clipURL(named: "dur_\(key)", pack: pack) != nil,
                   clipURL(named: "started_generic", pack: pack) != nil {
                    return ["started_generic"]
                }
            }
            return nil

        case .addedTime(let delta, _):
            guard let key = durationKey(for: delta) else { return nil }
            let name = "add_\(key)"
            return clipURL(named: name, pack: pack) != nil ? [name] : nil

        case .snoozed(let duration):
            guard let key = durationKey(for: duration) else { return nil }
            let name = "snooze_\(key)"
            return clipURL(named: name, pack: pack) != nil ? [name] : nil

        case .paused:
            let vars = availableVariations(prefix: "paused", pack: pack)
            return vars.isEmpty ? nil : vars

        case .resumed:
            let vars = availableVariations(prefix: "resumed", pack: pack)
            return vars.isEmpty ? nil : vars

        case .cancelled:
            let vars = availableVariations(prefix: "cancelled", pack: pack)
            return vars.isEmpty ? nil : vars

        case .stopped:
            let vars = availableVariations(prefix: "stopped", pack: pack)
            return vars.isEmpty ? nil : vars

        case .ringingStarted:
            let vars = availableVariations(prefix: "ringing", pack: pack)
            return vars.isEmpty ? nil : vars
        }
    }

    /// Fallback spoken text if a user configures an unbundled custom duration (e.g. 17m).
    public static func fallbackPhrase(for event: BoopFeedbackEvent) -> String? {
        switch event {
        case .stepPreset(let preset):
            return BoopTimeFormatter.spokenDuration(preset.durationSeconds)
        case .timerStarted(let duration, _):
            return "Started \(BoopTimeFormatter.spokenDuration(duration))"
        case .paused:
            return "Paused"
        case .resumed:
            return "Resumed"
        case .addedTime(let delta, _):
            return "Plus \(BoopTimeFormatter.spokenDuration(delta))"
        case .cancelled:
            return "Cancelled"
        case .ringingStarted:
            return "Time's up"
        case .snoozed(let duration):
            return "Snoozed \(BoopTimeFormatter.spokenDuration(duration))"
        case .stopped:
            return "Stopped"
        }
    }
}

/// Shared voice playback engine for iOS and watchOS.
/// Uses system speech if a recording is unavailable.
@MainActor
public final class BoopVoicePlayer: NSObject {
    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var lastPickedClip: [String: String] = [:]
    private var keepAudioSessionActive = false

    public var volume: Float

    public init(volume: Float = 0.95) {
        self.volume = volume
        super.init()
        synthesizer.delegate = self
    }

    /// Plays the appropriate voice clip (or enhanced speech fallback) for a timer event.
    public func play(event: BoopFeedbackEvent, pack: BoopVoicePack, isAlert: Bool = false) {
        if let candidates = BoopVoiceClips.candidateClips(for: event, pack: pack),
           let chosen = pickClip(from: candidates, categoryKey: "\(pack.rawValue):\(eventCategoryKey(event))"),
           let url = BoopVoiceClips.clipURL(named: chosen, pack: pack) {
            playAudioFile(at: url, isAlert: isAlert)
            return
        }

        if let phrase = BoopVoiceClips.fallbackPhrase(for: event) {
            speakFallback(phrase, pack: pack, isAlert: isAlert)
        }
    }

    /// Plays the voice pack's preview clip (for Settings selection / auditioning).
    public func playPreview(pack: BoopVoicePack) {
        if let url = BoopVoiceClips.clipURL(named: "preview", pack: pack) {
            playAudioFile(at: url, isAlert: false)
        } else {
            speakFallback("\(pack.title) voice ready", pack: pack, isAlert: false)
        }
    }

    /// Plays one of the pack's ringing callouts (used by the foreground ringing loop).
    public func playRingingCallout(pack: BoopVoicePack) {
        keepAudioSessionActive = true
        let candidates = BoopVoiceClips.availableVariations(prefix: "ringing", pack: pack)
        if let chosen = pickClip(from: candidates, categoryKey: "\(pack.rawValue):ringing"),
           let url = BoopVoiceClips.clipURL(named: chosen, pack: pack) {
            playAudioFile(at: url, isAlert: true)
        } else {
            speakFallback("Time's up", pack: pack, isAlert: true)
        }
    }

    public func stop(releaseSession: Bool = true) {
        keepAudioSessionActive = false
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        if releaseSession {
            deactivateAudioSessionIfIdle()
        }
    }

    public func setAlertSessionActive(_ active: Bool) {
        keepAudioSessionActive = active
        if active {
            configureAudioSession(isAlert: true)
        } else {
            deactivateAudioSessionIfIdle()
        }
    }

    // MARK: - Playback Internals

    private func playAudioFile(at url: URL, isAlert: Bool) {
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        configureAudioSession(isAlert: isAlert)

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.volume = volume
            player.prepareToPlay()
            player.play()
            audioPlayer = player
        } catch {
            deactivateAudioSessionIfIdle()
        }
    }

    private func speakFallback(_ text: String, pack: BoopVoicePack, isAlert: Bool) {
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        configureAudioSession(isAlert: isAlert)

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = bestSpeechVoice(preferredLanguage: pack.preferredFallbackLanguage)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.volume = volume
        synthesizer.speak(utterance)
    }

    private func bestSpeechVoice(preferredLanguage: String) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        let matching = voices.filter { $0.language.lowercased() == preferredLanguage.lowercased() }
        if let premium = matching.first(where: { $0.quality == .premium }) {
            return premium
        }
        if let enhanced = matching.first(where: { $0.quality == .enhanced }) {
            return enhanced
        }
        let english = voices.filter { $0.language.lowercased().hasPrefix("en") }
        if let premium = english.first(where: { $0.quality == .premium }) {
            return premium
        }
        if let enhanced = english.first(where: { $0.quality == .enhanced }) {
            return enhanced
        }
        return AVSpeechSynthesisVoice(language: preferredLanguage)
    }

    private func pickClip(from candidates: [String], categoryKey: String) -> String? {
        guard !candidates.isEmpty else { return nil }
        if candidates.count == 1 { return candidates[0] }
        let previous = lastPickedClip[categoryKey]
        let pool = candidates.filter { $0 != previous }
        let chosen = (pool.isEmpty ? candidates : pool).randomElement() ?? candidates[0]
        lastPickedClip[categoryKey] = chosen
        return chosen
    }

    private func eventCategoryKey(_ event: BoopFeedbackEvent) -> String {
        switch event {
        case .stepPreset: "step"
        case .timerStarted: "started"
        case .paused: "paused"
        case .resumed: "resumed"
        case .addedTime: "add"
        case .cancelled: "cancelled"
        case .ringingStarted: "ringing"
        case .snoozed: "snooze"
        case .stopped: "stopped"
        }
    }

    private func configureAudioSession(isAlert: Bool) {
        #if os(iOS) || os(watchOS)
        let session = AVAudioSession.sharedInstance()
        if isAlert {
            try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
        } else {
            try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
        }
        try? session.setActive(true)
        #endif
    }

    private func deactivateAudioSessionIfIdle() {
        #if os(iOS) || os(watchOS)
        guard !keepAudioSessionActive, audioPlayer == nil, !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }
}

extension BoopVoicePlayer: AVAudioPlayerDelegate {
    nonisolated public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finishedID = ObjectIdentifier(player)
        Task { @MainActor in
            if let current = self.audioPlayer, ObjectIdentifier(current) == finishedID {
                self.audioPlayer = nil
            }
            self.deactivateAudioSessionIfIdle()
        }
    }
}

extension BoopVoicePlayer: AVSpeechSynthesizerDelegate {
    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.deactivateAudioSessionIfIdle()
        }
    }
}
