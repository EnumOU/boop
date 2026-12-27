import Foundation

public enum BoopDeviceOrigin: String, Codable, Equatable, Sendable {
    case iPhone
    case appleWatch
}

public enum BoopTimerMode: Codable, Equatable, Sendable {
    case idle
    case arming(presetIndex: Int, duration: TimeInterval, label: String, autoStartDate: Date)
    case running(totalDuration: TimeInterval, endDate: Date, label: String)
    case paused(totalDuration: TimeInterval, remainingDuration: TimeInterval, label: String)
    case ringing(label: String, rangAt: Date)
}

public struct BoopTimerSnapshot: Codable, Equatable, Sendable {
    public var timerID: UUID
    public var mode: BoopTimerMode
    public var updatedAt: Date
    public var origin: BoopDeviceOrigin

    public init(
        timerID: UUID = UUID(),
        mode: BoopTimerMode = .idle,
        updatedAt: Date = Date(timeIntervalSince1970: 0),
        origin: BoopDeviceOrigin = .iPhone
    ) {
        self.timerID = timerID
        self.mode = mode
        self.updatedAt = updatedAt
        self.origin = origin
    }

    public static func idle(origin: BoopDeviceOrigin, at date: Date = Date(timeIntervalSince1970: 0)) -> BoopTimerSnapshot {
        BoopTimerSnapshot(timerID: UUID(), mode: .idle, updatedAt: date, origin: origin)
    }

    public var isIdle: Bool {
        if case .idle = mode { return true }
        return false
    }

    public var isArming: Bool {
        if case .arming = mode { return true }
        return false
    }

    public var isRunning: Bool {
        if case .running = mode { return true }
        return false
    }

    public var isPaused: Bool {
        if case .paused = mode { return true }
        return false
    }

    public var isRinging: Bool {
        if case .ringing = mode { return true }
        return false
    }

    /// A system action may arrive while suspended, before the next timer tick.
    public func acceptsAlarmAction(timerID: String, at now: Date) -> Bool {
        guard UUID(uuidString: timerID) == self.timerID else { return false }
        switch mode {
        case .ringing:
            return true
        case .running(_, let end, _):
            return (0...BoopTimerEngine.staleRingingThreshold).contains(now.timeIntervalSince(end))
        default:
            return false
        }
    }

    /// Leave time to withdraw the system alert before it can cover the foreground controls.
    public func needsForegroundAlarm(at now: Date) -> Bool {
        isRinging || (isRunning && remainingTime(at: now) <= 2)
    }

    public var isActiveOrArming: Bool {
        !isIdle
    }

    public var displayLabel: String {
        switch mode {
        case .idle:
            return "Boop"
        case .arming(_, _, let label, _):
            return label
        case .running(_, _, let label):
            return label
        case .paused(_, _, let label):
            return label
        case .ringing(let label, _):
            return label
        }
    }

    public func remainingTime(at now: Date) -> TimeInterval {
        switch mode {
        case .idle:
            return 0
        case .arming(_, let duration, _, _):
            return duration
        case .running(_, let endDate, _):
            return max(0, endDate.timeIntervalSince(now))
        case .paused(_, let remaining, _):
            return max(0, remaining)
        case .ringing:
            return 0
        }
    }

    public func progress(at now: Date) -> Double {
        switch mode {
        case .running(let total, let endDate, _):
            guard total > 0 else { return 0 }
            return min(1, max(0, endDate.timeIntervalSince(now) / total))
        case .paused(let total, let remaining, _):
            guard total > 0 else { return 0 }
            return min(1, max(0, remaining / total))
        case .arming:
            return 1
        case .idle, .ringing:
            return 0
        }
    }

    public func armingRemaining(at now: Date) -> TimeInterval {
        guard case .arming(_, _, _, let autoStartDate) = mode else { return 0 }
        return max(0, autoStartDate.timeIntervalSince(now))
    }

    public func armingProgress(at now: Date, autoStartDelay: TimeInterval) -> Double {
        guard autoStartDelay > 0 else { return 0 }
        return min(1, max(0, armingRemaining(at: now) / autoStartDelay))
    }
}
