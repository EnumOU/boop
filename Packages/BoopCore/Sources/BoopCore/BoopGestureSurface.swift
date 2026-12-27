import SwiftUI

public enum BoopSurfaceMode: Equatable, Sendable {
    /// Immediate response on tap with no double-tap delay (idle, arming, ringing).
    case immediate
    /// A tap advances presets and a deliberate hold opens the watch theme picker.
    case watchIdle
    /// Supports 1x tap (pause/resume), 2x tap (+1 min), and 1.2s hold-to-cancel with progress ring.
    case active
}

private struct BoopRippleItem: Identifiable {
    let id = UUID()
    let location: CGPoint
}

/// Nose-ergonomic full-screen gesture surface supporting single-boop, double-boop,
/// and hold-to-cancel with an animated radial ring and ripple feedback.
public struct BoopGestureSurface<Content: View>: View {
    public let mode: BoopSurfaceMode
    public let ringSize: CGFloat
    public let onSingleBoop: (CGPoint) -> Void
    public let onDoubleBoop: () -> Void
    public let onLongBoop: () -> Void
    public let onHoldProgressTick: (() -> Void)?
    private let content: () -> Content

    @State private var isPressing = false
    @State private var pressStartDate: Date?
    @State private var holdProgress: Double = 0
    @State private var holdTriggered = false
    @State private var showHoldOverlay = false
    @State private var holdTask: Task<Void, Never>?

    @State private var pendingTapCount = 0
    @State private var tapResolutionTask: Task<Void, Never>?
    @State private var lastBoopDate: Date = .distantPast
    @State private var ripples: [BoopRippleItem] = []

    private let holdRevealDelay: TimeInterval = 0.22
    private let holdCompleteDuration: TimeInterval = 1.20
    private let doubleTapWindow: TimeInterval = 0.26
    private let noseDebounceInterval: TimeInterval = 0.08

    public init(
        mode: BoopSurfaceMode,
        ringSize: CGFloat = 78,
        onSingleBoop: @escaping (CGPoint) -> Void,
        onDoubleBoop: @escaping () -> Void = {},
        onLongBoop: @escaping () -> Void = {},
        onHoldProgressTick: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.mode = mode
        self.ringSize = ringSize
        self.onSingleBoop = onSingleBoop
        self.onDoubleBoop = onDoubleBoop
        self.onLongBoop = onLongBoop
        self.onHoldProgressTick = onHoldProgressTick
        self.content = content
    }

    public var body: some View {
        GeometryReader { proxy in
            ZStack {
                content()
                    .frame(width: proxy.size.width, height: proxy.size.height)

                ForEach(ripples) { ripple in
                    BoopRippleView()
                        .position(ripple.location)
                        .allowsHitTesting(false)
                }

                if showHoldOverlay {
                    ZStack {
                        Color.black.opacity(0.68)
                            .ignoresSafeArea()
                        VStack(spacing: 10) {
                            ZStack {
                                Circle()
                                    .stroke(Color.white.opacity(0.22), lineWidth: 7)
                                Circle()
                                    .trim(from: 0, to: holdProgress)
                                    .stroke(
                                        BoopColors.stopTop,
                                        style: StrokeStyle(lineWidth: 7, lineCap: .round)
                                    )
                                    .rotationEffect(.degrees(-90))
                            }
                            .frame(width: ringSize, height: ringSize)

                            Text(mode == .watchIdle ? "THEMES" : "HOLD TO CANCEL")
                                .font(.system(size: ringSize < 70 ? 11 : 13, weight: .heavy, design: .rounded))
                                .tracking(0.8)
                                .foregroundStyle(.white)
                        }
                    }
                    .transition(.opacity)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        if !isPressing {
                            beginPress(at: value.location)
                        }
                    }
                    .onEnded { value in
                        let normalized = CGPoint(
                            x: proxy.size.width > 0 ? min(1, max(0, value.location.x / proxy.size.width)) : 0.5,
                            y: proxy.size.height > 0 ? min(1, max(0, value.location.y / proxy.size.height)) : 0.5
                        )
                        endPress(at: value.location, normalized: normalized)
                    }
            )
            .onChange(of: mode) { _, _ in
                cancelPendingHold()
                cancelPendingTap()
            }
            .onDisappear {
                cancelPendingHold()
                cancelPendingTap()
            }
        }
    }

    private func beginPress(at location: CGPoint) {
        isPressing = true
        holdTriggered = false
        pressStartDate = Date()

        guard mode != .immediate else { return }

        holdTask?.cancel()
        holdTask = Task { @MainActor in
            var lastHapticQuarter = 0
            while !Task.isCancelled {
                guard let start = pressStartDate else { break }
                let elapsed = Date().timeIntervalSince(start)

                if elapsed >= holdRevealDelay {
                    if !showHoldOverlay {
                        withAnimation(.easeOut(duration: 0.12)) {
                            showHoldOverlay = true
                        }
                    }
                    let progress = min(1.0, (elapsed - holdRevealDelay) / (holdCompleteDuration - holdRevealDelay))
                    holdProgress = progress

                    let quarter = Int(progress * 4)
                    if quarter > lastHapticQuarter && quarter < 4 {
                        lastHapticQuarter = quarter
                        onHoldProgressTick?()
                    }
                }

                if elapsed >= holdCompleteDuration {
                    holdTriggered = true
                    cancelPendingTap()
                    resetHoldVisuals()
                    spawnRipple(at: location)
                    onLongBoop()
                    break
                }

                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }

    private func endPress(at location: CGPoint, normalized: CGPoint) {
        let wasHoldTriggered = holdTriggered
        isPressing = false
        pressStartDate = nil
        cancelPendingHold()

        if wasHoldTriggered {
            holdTriggered = false
            return
        }

        let now = Date()
        // Do not discard the second half of a fast, deliberate double tap.
        if pendingTapCount == 0 && now.timeIntervalSince(lastBoopDate) < noseDebounceInterval {
            return
        }
        lastBoopDate = now

        spawnRipple(at: location)

        switch mode {
        case .immediate, .watchIdle:
            onSingleBoop(normalized)

        case .active:
            pendingTapCount += 1
            if pendingTapCount == 1 {
                tapResolutionTask?.cancel()
                tapResolutionTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(Int(doubleTapWindow * 1000)))
                    guard !Task.isCancelled else { return }
                    pendingTapCount = 0
                    onSingleBoop(normalized)
                }
            } else {
                cancelPendingTap()
                onDoubleBoop()
            }
        }
    }

    private func cancelPendingHold() {
        holdTask?.cancel()
        holdTask = nil
        resetHoldVisuals()
    }

    private func resetHoldVisuals() {
        if showHoldOverlay {
            withAnimation(.easeOut(duration: 0.12)) {
                showHoldOverlay = false
            }
        }
        holdProgress = 0
    }

    private func cancelPendingTap() {
        tapResolutionTask?.cancel()
        tapResolutionTask = nil
        pendingTapCount = 0
    }

    private func spawnRipple(at location: CGPoint) {
        let item = BoopRippleItem(location: location)
        ripples.append(item)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(480))
            ripples.removeAll { $0.id == item.id }
        }
    }
}

private struct BoopRippleView: View {
    @State private var expanded = false

    var body: some View {
        Circle()
            .fill(Color.white.opacity(expanded ? 0 : 0.34))
            .overlay(
                Circle()
                    .stroke(Color.white.opacity(expanded ? 0 : 0.72), lineWidth: 2)
            )
            .frame(width: 44, height: 44)
            .scaleEffect(expanded ? 3.2 : 0.5)
            .onAppear {
                withAnimation(.easeOut(duration: 0.44)) {
                    expanded = true
                }
            }
    }
}
