import Foundation

public enum BoopFeedbackEvent: Equatable, Sendable {
    case stepPreset(BoopPreset)
    case timerStarted(duration: TimeInterval, label: String)
    case paused
    case resumed
    case addedTime(delta: TimeInterval, remaining: TimeInterval)
    case cancelled
    case ringingStarted(label: String)
    case snoozed(duration: TimeInterval)
    case stopped
}

public struct BoopTimerEngine: Sendable {
    public let origin: BoopDeviceOrigin
    public private(set) var snapshot: BoopTimerSnapshot
    public private(set) var settings: BoopSettings

    /// If a remote/restored timer expired longer ago than this threshold, treat it as stale and return to idle.
    public static let staleRingingThreshold: TimeInterval = 15 * 60

    public init(
        origin: BoopDeviceOrigin,
        snapshot: BoopTimerSnapshot? = nil,
        settings: BoopSettings = .default
    ) {
        self.origin = origin
        self.snapshot = snapshot ?? .idle(origin: origin)
        self.settings = settings
    }

    /// Steps through configured presets on each boop while idle or arming, resetting the auto-start timer.
    @discardableResult
    public mutating func boopToStep(now: Date = Date()) -> BoopFeedbackEvent? {
        let presets = settings.stepPresets
        guard !presets.isEmpty else { return nil }

        let nextIndex: Int
        switch snapshot.mode {
        case .idle:
            nextIndex = 0
        case .arming(let currentIndex, _, _, _):
            nextIndex = (currentIndex + 1) % presets.count
        case .running, .paused, .ringing:
            return nil
        }

        let preset = presets[nextIndex]
        let autoStartDate = now.addingTimeInterval(settings.autoStartDelay)
        snapshot = BoopTimerSnapshot(
            timerID: snapshot.isArming ? snapshot.timerID : UUID(),
            mode: .arming(
                presetIndex: nextIndex,
                duration: preset.durationSeconds,
                label: preset.label,
                autoStartDate: autoStartDate
            ),
            updatedAt: now,
            origin: origin
        )
        return .stepPreset(preset)
    }

    /// Starts a preset immediately (used by iPhone's 2x2 giant boop grid).
    @discardableResult
    public mutating func startPreset(_ preset: BoopPreset, now: Date = Date()) -> BoopFeedbackEvent {
        startImmediate(duration: preset.durationSeconds, label: preset.label, now: now)
    }

    /// Starts a timer immediately for the given duration and label.
    @discardableResult
    public mutating func startImmediate(duration: TimeInterval, label: String, now: Date = Date()) -> BoopFeedbackEvent {
        let safeDuration = max(1, duration)
        let endDate = now.addingTimeInterval(safeDuration)
        snapshot = BoopTimerSnapshot(
            timerID: UUID(),
            mode: .running(totalDuration: safeDuration, endDate: endDate, label: label),
            updatedAt: now,
            origin: origin
        )
        return .timerStarted(duration: safeDuration, label: label)
    }

    /// Single boop while active: pauses if running, resumes if paused.
    @discardableResult
    public mutating func togglePauseResume(now: Date = Date()) -> BoopFeedbackEvent? {
        switch snapshot.mode {
        case .running(let total, let endDate, let label):
            let remaining = max(1, endDate.timeIntervalSince(now))
            snapshot = BoopTimerSnapshot(
                timerID: snapshot.timerID,
                mode: .paused(totalDuration: total, remainingDuration: remaining, label: label),
                updatedAt: now,
                origin: origin
            )
            return .paused

        case .paused(let total, let remaining, let label):
            let safeRemaining = max(1, remaining)
            let endDate = now.addingTimeInterval(safeRemaining)
            snapshot = BoopTimerSnapshot(
                timerID: snapshot.timerID,
                mode: .running(totalDuration: max(total, safeRemaining), endDate: endDate, label: label),
                updatedAt: now,
                origin: origin
            )
            return .resumed

        case .idle, .arming, .ringing:
            return nil
        }
    }

    /// Double boop while active: adds extra time (defaults to `settings.doubleBoopIncrement`).
    @discardableResult
    public mutating func addTime(seconds: TimeInterval? = nil, now: Date = Date()) -> BoopFeedbackEvent? {
        let delta = max(1, seconds ?? settings.doubleBoopIncrement)
        switch snapshot.mode {
        case .running(let total, let endDate, let label):
            let currentRemaining = max(0, endDate.timeIntervalSince(now))
            let newRemaining = currentRemaining + delta
            let newEnd = now.addingTimeInterval(newRemaining)
            snapshot = BoopTimerSnapshot(
                timerID: snapshot.timerID,
                mode: .running(totalDuration: max(total, newRemaining), endDate: newEnd, label: label),
                updatedAt: now,
                origin: origin
            )
            return .addedTime(delta: delta, remaining: newRemaining)

        case .paused(let total, let remaining, let label):
            let newRemaining = max(0, remaining) + delta
            snapshot = BoopTimerSnapshot(
                timerID: snapshot.timerID,
                mode: .paused(totalDuration: max(total, newRemaining), remainingDuration: newRemaining, label: label),
                updatedAt: now,
                origin: origin
            )
            return .addedTime(delta: delta, remaining: newRemaining)

        case .idle, .arming, .ringing:
            return nil
        }
    }

    /// Long boop (1.2s hold): cancels any active or arming timer back to idle.
    @discardableResult
    public mutating func cancel(now: Date = Date()) -> BoopFeedbackEvent? {
        guard !snapshot.isIdle else { return nil }
        snapshot = BoopTimerSnapshot(
            timerID: snapshot.timerID,
            mode: .idle,
            updatedAt: now,
            origin: origin
        )
        return .cancelled
    }

    /// Bottom zone boop while ringing: stops the alarm cleanly.
    @discardableResult
    public mutating func stopRinging(now: Date = Date()) -> BoopFeedbackEvent? {
        // A notification action can wake the app before the next timer tick.
        if snapshot.isRunning { tick(now: now) }
        guard snapshot.isRinging else { return nil }
        snapshot = BoopTimerSnapshot(
            timerID: snapshot.timerID,
            mode: .idle,
            updatedAt: now,
            origin: origin
        )
        return .stopped
    }

    /// Top zone boop while ringing: starts a snooze countdown.
    @discardableResult
    public mutating func snooze(now: Date = Date()) -> BoopFeedbackEvent? {
        if snapshot.isRunning { tick(now: now) }
        guard snapshot.isRinging else { return nil }
        let snoozeSec = settings.snoozeDuration
        let snoozeLabel = "Snooze +\(BoopTimeFormatter.formatShortPreset(snoozeSec))"
        snapshot = BoopTimerSnapshot(
            timerID: UUID(),
            mode: .running(
                totalDuration: snoozeSec,
                endDate: now.addingTimeInterval(snoozeSec),
                label: snoozeLabel
            ),
            updatedAt: now,
            origin: origin
        )
        return .snoozed(duration: snoozeSec)
    }

    /// Advances time-driven transitions (arming -> running, running -> ringing).
    @discardableResult
    public mutating func tick(now: Date = Date()) -> BoopFeedbackEvent? {
        switch snapshot.mode {
        case .arming(_, let duration, let label, let autoStartDate):
            guard now >= autoStartDate else { return nil }
            let endDate = now.addingTimeInterval(duration)
            snapshot = BoopTimerSnapshot(
                timerID: snapshot.timerID,
                mode: .running(totalDuration: duration, endDate: endDate, label: label),
                updatedAt: now,
                origin: origin
            )
            return .timerStarted(duration: duration, label: label)

        case .running(_, let endDate, let label):
            guard now >= endDate else { return nil }
            let elapsedSinceEnd = now.timeIntervalSince(endDate)
            if elapsedSinceEnd > Self.staleRingingThreshold {
                snapshot = BoopTimerSnapshot(
                    timerID: snapshot.timerID,
                    mode: .idle,
                    updatedAt: now,
                    origin: origin
                )
                return nil
            }
            snapshot = BoopTimerSnapshot(
                timerID: snapshot.timerID,
                mode: .ringing(label: label, rangAt: endDate),
                // A late wake on one device must not outrank a Stop on the other.
                updatedAt: endDate,
                origin: origin
            )
            return .ringingStarted(label: label)

        case .idle, .paused, .ringing:
            return nil
        }
    }

    /// Updates local settings and stamps `updatedAt` for companion sync.
    public mutating func updateSettings(_ newSettings: BoopSettings, now: Date = Date()) {
        var stamped = newSettings
        stamped.updatedAt = now
        self.settings = stamped
    }

    /// Merges a snapshot received from the companion device using last-write-wins timestamp resolution.
    @discardableResult
    public mutating func applyRemoteSnapshot(_ remote: BoopTimerSnapshot, now: Date = Date()) -> Bool {
        // Stop wins even if it arrived on the exact tick that rang on the companion.
        let simultaneousStop = remote.timerID == snapshot.timerID && remote.isIdle &&
            snapshot.isRinging && remote.updatedAt == snapshot.updatedAt
        guard remote.updatedAt > snapshot.updatedAt || simultaneousStop else { return false }
        snapshot = remote
        _ = tick(now: now)
        return true
    }

    /// Merges settings received from the companion device using last-write-wins timestamp resolution.
    @discardableResult
    public mutating func applyRemoteSettings(_ remote: BoopSettings) -> Bool {
        guard remote.updatedAt > settings.updatedAt else { return false }
        settings = remote
        return true
    }

    /// Reconciles local restored state on app launch or foreground resume.
    @discardableResult
    public mutating func reconcile(now: Date = Date()) -> BoopFeedbackEvent? {
        if case .ringing(_, let rangAt) = snapshot.mode,
           now.timeIntervalSince(rangAt) > Self.staleRingingThreshold {
            snapshot = BoopTimerSnapshot(
                timerID: snapshot.timerID,
                mode: .idle,
                updatedAt: now,
                origin: origin
            )
            return nil
        }
        return tick(now: now)
    }

    /// Next preset preview string while arming (e.g. "10m").
    public var nextStepPreset: BoopPreset? {
        guard !settings.stepPresets.isEmpty else { return nil }
        switch snapshot.mode {
        case .idle:
            return settings.stepPresets.first
        case .arming(let idx, _, _, _):
            return settings.stepPresets[(idx + 1) % settings.stepPresets.count]
        case .running, .paused, .ringing:
            return nil
        }
    }
}
