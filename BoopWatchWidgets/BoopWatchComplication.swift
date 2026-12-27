import BoopCore
import SwiftUI
import WidgetKit

struct BoopWatchComplicationEntry: TimelineEntry {
    let date: Date
    let snapshot: BoopTimerSnapshot
}

struct BoopWatchComplicationProvider: TimelineProvider {
    private let store = BoopSharedStore()

    func placeholder(in context: Context) -> BoopWatchComplicationEntry {
        BoopWatchComplicationEntry(date: Date(), snapshot: .idle(origin: .appleWatch))
    }

    func getSnapshot(in context: Context, completion: @escaping (BoopWatchComplicationEntry) -> Void) {
        let snapshot = store.loadSnapshot() ?? .idle(origin: .appleWatch)
        completion(BoopWatchComplicationEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BoopWatchComplicationEntry>) -> Void) {
        let now = Date()
        let snapshot = store.loadSnapshot() ?? .idle(origin: .appleWatch)
        let entry = BoopWatchComplicationEntry(date: now, snapshot: snapshot)

        let policy: TimelineReloadPolicy
        if case .running(_, let endDate, _) = snapshot.mode, endDate > now {
            policy = .after(endDate)
        } else {
            policy = .after(now.addingTimeInterval(15 * 60))
        }
        completion(Timeline(entries: [entry], policy: policy))
    }
}

@main
struct BoopWatchComplicationWidget: Widget {
    let kind = "BoopWatchComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BoopWatchComplicationProvider()) { entry in
            BoopWatchComplicationView(entry: entry)
                .widgetURL(URL(string: "boop://step"))
        }
        .configurationDisplayName("Boop Timer")
        .description("One nose-boop launches directly into Boop.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner])
    }
}

struct BoopWatchComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BoopWatchComplicationEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("BOOP")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .foregroundStyle(BoopColors.brandPinkBright)
                    statusLine
                }
                Spacer()
                BoopMark(size: 24)
                    .foregroundStyle(accentColor)
            }
            .padding(.horizontal, 6)
            .containerBackground(for: .widget) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(accentColor.opacity(0.22))
            }

        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    BoopMark(size: 17)
                        .foregroundStyle(accentColor)
                    Text(shortCircularText)
                        .font(.system(size: 9, weight: .black, design: .rounded))
                        .monospacedDigit()
                }
            }
            .containerBackground(.clear, for: .widget)

        default:
            BoopMark(size: 22)
                .foregroundStyle(accentColor)
                .widgetLabel {
                    Text("BOOP")
                }
                .containerBackground(.clear, for: .widget)
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch entry.snapshot.mode {
        case .running(_, let endDate, _):
            Text(timerInterval: Date()...max(Date(), endDate), countsDown: true)
                .font(.system(size: 19, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        case .paused(_, let remaining, _):
            Text("\(BoopTimeFormatter.formatClock(remaining)) Paused")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(BoopColors.pausedSubtext)
        case .ringing:
            Text("DONE · STOP")
                .font(.system(size: 14, weight: .black, design: .rounded))
                .foregroundStyle(BoopColors.stopTop)
        default:
            Text("Boop to start")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
    }

    private var shortCircularText: String {
        switch entry.snapshot.mode {
        case .running(_, let endDate, _):
            let remaining = max(0, endDate.timeIntervalSince(entry.date))
            return BoopTimeFormatter.formatShortPreset(remaining)
        case .paused(_, let remaining, _):
            return BoopTimeFormatter.formatShortPreset(remaining)
        case .ringing:
            return "STOP"
        default:
            return "BOOP"
        }
    }

    private var accentColor: Color {
        switch entry.snapshot.mode {
        case .running: BoopColors.runningStroke
        case .paused: BoopColors.pausedStroke
        case .ringing: BoopColors.stopTop
        default: BoopColors.brandPinkBright
        }
    }
}
