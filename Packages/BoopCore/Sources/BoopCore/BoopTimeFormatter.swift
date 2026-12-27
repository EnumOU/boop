import Foundation

public enum BoopTimeFormatter {
    /// Formats a remaining duration as `MM:SS` or `H:MM:SS` using ceiling rounding so `0.1s` reads `00:01`.
    public static func formatClock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }

    /// Compact preset badge label like `30s`, `1m`, `5m`, `1h`, `1h 30m`.
    public static func formatShortPreset(_ seconds: TimeInterval) -> String {
        let total = max(1, Int(round(seconds)))
        if total < 60 {
            return "\(total)s"
        }
        if total % 3600 == 0 {
            return "\(total / 3600)h"
        }
        if total > 3600 {
            let h = total / 3600
            let m = (total % 3600) / 60
            return m > 0 ? "\(h)h \(m)m" : "\(h)h"
        }
        if total % 60 == 0 {
            return "\(total / 60)m"
        }
        return "\(total / 60)m \(total % 60)s"
    }

    /// Natural spoken phrase for audio confirmation when eyes can't focus close up.
    public static func spokenDuration(_ seconds: TimeInterval) -> String {
        let total = max(1, Int(round(seconds)))
        if total < 60 {
            return total == 1 ? "1 second" : "\(total) seconds"
        }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        var parts: [String] = []
        if hours > 0 {
            parts.append(hours == 1 ? "1 hour" : "\(hours) hours")
        }
        if minutes > 0 {
            parts.append(minutes == 1 ? "1 minute" : "\(minutes) minutes")
        }
        if secs > 0 && hours == 0 {
            parts.append(secs == 1 ? "1 second" : "\(secs) seconds")
        }
        return parts.joined(separator: " ")
    }

    /// Localized end-of-timer clock string (e.g., "9:45").
    public static func formatEndTime(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
