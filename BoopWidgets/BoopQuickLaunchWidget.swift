import BoopCore
import SwiftUI
import WidgetKit

struct BoopWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: BoopTimerSnapshot
}

struct BoopWidgetProvider: TimelineProvider {
    private let store = BoopSharedStore()

    func placeholder(in context: Context) -> BoopWidgetEntry {
        BoopWidgetEntry(date: Date(), snapshot: .idle(origin: .iPhone))
    }

    func getSnapshot(in context: Context, completion: @escaping (BoopWidgetEntry) -> Void) {
        let snapshot = store.loadSnapshot() ?? .idle(origin: .iPhone)
        completion(BoopWidgetEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BoopWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = store.loadSnapshot() ?? .idle(origin: .iPhone)
        let entry = BoopWidgetEntry(date: now, snapshot: snapshot)

        let policy: TimelineReloadPolicy
        if case .running(_, let endDate, _) = snapshot.mode, endDate > now {
            policy = .after(endDate)
        } else {
            policy = .after(now.addingTimeInterval(15 * 60))
        }
        completion(Timeline(entries: [entry], policy: policy))
    }
}

struct BoopQuickLaunchWidget: Widget {
    let kind = "BoopQuickLaunchWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BoopWidgetProvider()) { entry in
            BoopQuickLaunchWidgetView(entry: entry)
                .widgetURL(URL(string: "boop://step"))
        }
        .configurationDisplayName("Boop Timer")
        .description("One boop launches straight into your timer.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct BoopQuickLaunchWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BoopWidgetEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    BoopMark(size: 18)
                    Text("BOOP")
                        .font(.system(size: 9, weight: .black, design: .rounded))
                }
            }
            .containerBackground(.clear, for: .widget)

        case .accessoryRectangular:
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("BOOP")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                    activeSubtitle
                }
                Spacer()
                BoopMark(size: 24)
            }
            .containerBackground(.clear, for: .widget)

        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("BOOP")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(1)
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    BoopMark(size: 22)
                        .foregroundStyle(.white)
                }
                Spacer()
                largeStatusText
                Text(entry.snapshot.isRunning ? entry.snapshot.displayLabel : "Boop to start")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(14)
            .containerBackground(for: .widget) {
                LinearGradient(
                    colors: backgroundColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    @ViewBuilder
    private var activeSubtitle: some View {
        switch entry.snapshot.mode {
        case .running(_, let endDate, _):
            Text(timerInterval: Date()...max(Date(), endDate), countsDown: true)
                .font(.system(size: 18, weight: .black, design: .rounded))
                .monospacedDigit()
        case .paused(_, let remaining, _):
            Text("\(BoopTimeFormatter.formatClock(remaining)) Paused")
                .font(.system(size: 14, weight: .bold, design: .rounded))
        case .ringing:
            Text("DONE · Tap Stop")
                .font(.system(size: 14, weight: .black, design: .rounded))
        default:
            Text("Boop to start")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
        }
    }

    @ViewBuilder
    private var largeStatusText: some View {
        switch entry.snapshot.mode {
        case .running(_, let endDate, _):
            Text(timerInterval: Date()...max(Date(), endDate), countsDown: true)
                .font(.system(size: 32, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        case .paused(_, let remaining, _):
            Text(BoopTimeFormatter.formatClock(remaining))
                .font(.system(size: 32, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(BoopColors.pausedSubtext)
        case .ringing:
            Text("STOP")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .foregroundStyle(.white)
        default:
            Text("BOOP")
                .font(.system(size: 30, weight: .black, design: .rounded))
                .foregroundStyle(.white)
        }
    }

    private var backgroundColors: [Color] {
        switch entry.snapshot.mode {
        case .running: [BoopColors.runningGlow, BoopColors.runningDeep]
        case .paused: [BoopColors.pausedGlow, BoopColors.pausedDeep]
        case .ringing: [BoopColors.stopTop, BoopColors.stopBottom]
        default: [BoopColors.brandPink, BoopColors.brandPinkDeep]
        }
    }
}
