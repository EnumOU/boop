import ActivityKit
import AlarmKit
import BoopCore
import SwiftUI
import WidgetKit

struct BoopAlarmLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<BoopAlarmMetadata>.self) { context in
            lockScreenView(context: context)
                .activityBackgroundTint(backgroundColor(for: context.state.mode))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        BoopMark(size: 22)
                            .foregroundStyle(BoopColors.brandPinkBright)
                        Text(context.attributes.metadata?.label ?? "Boop")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    statusPill(for: context.state.mode)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    countdownText(for: context.state.mode, fontSize: 38)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
            } compactLeading: {
                Circle()
                    .fill(dotColor(for: context.state.mode))
                    .frame(width: 9, height: 9)
                    .padding(.leading, 4)
            } compactTrailing: {
                compactCountdown(for: context.state.mode)
                    .foregroundStyle(dotColor(for: context.state.mode))
            } minimal: {
                BoopMark(size: 18)
                    .foregroundStyle(dotColor(for: context.state.mode))
            }
        }
    }

    @ViewBuilder
    private func lockScreenView(context: ActivityViewContext<AlarmAttributes<BoopAlarmMetadata>>) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("BOOP")
                        .font(.caption.weight(.black))
                        .foregroundStyle(BoopColors.brandPinkBright)
                    statusPill(for: context.state.mode)
                }
                Text(context.attributes.metadata?.label ?? "Timer")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
            }
            Spacer()
            countdownText(for: context.state.mode, fontSize: 34)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private func countdownText(for mode: AlarmPresentationState.Mode, fontSize: CGFloat) -> some View {
        switch mode {
        case .countdown(let countdown):
            Text(timerInterval: Date()...max(Date(), countdown.fireDate), countsDown: true)
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        case .paused(let paused):
            let remaining = max(0, paused.totalCountdownDuration - paused.previouslyElapsedDuration)
            Text(BoopTimeFormatter.formatClock(remaining))
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(BoopColors.pausedSubtext)
        case .alert:
            Text("00:00")
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
        @unknown default:
            Text("--:--")
                .font(.system(size: fontSize, weight: .black, design: .rounded))
                .foregroundStyle(.white)
        }
    }

    @ViewBuilder
    private func compactCountdown(for mode: AlarmPresentationState.Mode) -> some View {
        switch mode {
        case .countdown(let countdown):
            Text(timerInterval: Date()...max(Date(), countdown.fireDate), countsDown: true)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .frame(maxWidth: 48)
        case .paused(let paused):
            let remaining = max(0, paused.totalCountdownDuration - paused.previouslyElapsedDuration)
            Text(BoopTimeFormatter.formatClock(remaining))
                .font(.caption.weight(.bold))
                .monospacedDigit()
        case .alert:
            Text("DONE")
                .font(.caption2.weight(.black))
        @unknown default:
            Text("BOOP")
                .font(.caption2.weight(.bold))
        }
    }

    @ViewBuilder
    private func statusPill(for mode: AlarmPresentationState.Mode) -> some View {
        let (title, color): (String, Color) = switch mode {
        case .countdown: ("RUNNING", BoopColors.runningSubtext)
        case .paused: ("PAUSED", BoopColors.pausedSubtext)
        case .alert: ("RINGING", .white)
        @unknown default: ("BOOP", BoopColors.brandPinkBright)
        }
        Text(title)
            .font(.caption2.weight(.black))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.white.opacity(0.14), in: Capsule())
    }

    private func dotColor(for mode: AlarmPresentationState.Mode) -> Color {
        switch mode {
        case .countdown: BoopColors.runningStroke
        case .paused: BoopColors.pausedStroke
        case .alert: BoopColors.stopTop
        @unknown default: BoopColors.brandPinkBright
        }
    }

    private func backgroundColor(for mode: AlarmPresentationState.Mode) -> Color {
        switch mode {
        case .countdown: BoopColors.runningDeep
        case .paused: BoopColors.pausedDeep
        case .alert: BoopColors.stopBottom
        @unknown default: BoopColors.oledBlack
        }
    }
}
