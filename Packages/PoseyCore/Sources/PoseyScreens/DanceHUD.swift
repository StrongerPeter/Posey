#if canImport(UIKit)
import SwiftUI
import PoseyCore
import PoseyDesign

/// Everything drawn over the camera during a dance except the silhouette: score top-left, combo top-right, the rating
/// word popping near the top, the next three moves as mini figures, and a thin progress line at the bottom.
/// Transparent background; soft scrims at the top and bottom keep type readable over any video.
public struct DanceHUD: View {
    public var score: Int
    public var combo: Int
    public var lastEvent: ScoreEvent?
    public var progress: Double
    public var upcoming: [PoseFrame]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownScore: Double = 0
    @State private var popRating: Rating?
    @State private var popScale: CGFloat = 1
    @State private var popOpacity: Double = 0
    @State private var comboBump: CGFloat = 1

    public init(score: Int, combo: Int, lastEvent: ScoreEvent?, progress: Double, upcoming: [PoseFrame]) {
        self.score = score; self.combo = combo; self.lastEvent = lastEvent
        self.progress = progress; self.upcoming = upcoming
    }

    public var body: some View {
        VStack(spacing: 0) {
            topRow
            ratingWord
                .padding(.top, PoseyTheme.unit * 2)
            Spacer(minLength: 0)
            comingUp
            progressLine
                .padding(.top, PoseyTheme.unit * 2.5)
        }
        .padding(.horizontal, PoseyTheme.unit * 3)
        .padding(.top, PoseyTheme.unit)
        .padding(.bottom, PoseyTheme.unit * 1.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { scrims }
        .allowsHitTesting(false)
        .onAppear { shownScore = Double(score) }
        .onChange(of: score) { _, new in
            if reduceMotion { shownScore = Double(new) } else {
                withAnimation(.easeOut(duration: 0.45)) { shownScore = Double(new) }
            }
        }
        .onChange(of: combo) { old, new in
            guard new > old, !reduceMotion else { return }
            comboBump = 1.18
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { comboBump = 1 }
        }
        .task(id: lastEvent?.moveIndex) { await pop() }
    }

    // MARK: Pieces

    private var topRow: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                CountingNumber(value: shownScore)
                    .font(PoseyTheme.displayFont(size: 40))
                    .foregroundStyle(PoseyTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                caption("Score")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Score \(score.grouped)")
            Spacer(minLength: PoseyTheme.unit * 2)
            VStack(alignment: .trailing, spacing: 0) {
                Text("×\(combo)")
                    .font(PoseyTheme.displayFont(size: 40))
                    .monospacedDigit()
                    .foregroundStyle(combo > 0 ? PoseyTheme.ink : PoseyTheme.ink.opacity(0.45))
                    .scaleEffect(comboBump, anchor: .trailing)
                caption("Combo")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Combo \(combo)")
        }
        .overVideo()
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(PoseyTheme.bodyFont(size: 14))
            .foregroundStyle(PoseyTheme.ink.opacity(0.75))
    }

    private var ratingWord: some View {
        // A fixed slot so the layout never moves when the word appears.
        ZStack {
            if let rating = popRating {
                Text(rating.word)
                    .font(PoseyTheme.displayFont(size: 76))
                    .foregroundStyle(rating.colour)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .shadow(color: rating.colour.opacity(0.45), radius: 18)
                    .overVideo(10)
                    .scaleEffect(popScale)
                    .opacity(popOpacity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var comingUp: some View {
        let next = Array(upcoming.prefix(3).enumerated())
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: PoseyTheme.unit) {
                caption("Coming up")
                HStack(alignment: .bottom, spacing: PoseyTheme.unit * 1.5) {
                    ForEach(next, id: \.offset) { i, pose in
                        FittedFigure(pose: pose, tint: PoseyTheme.silhouette,
                                     opacity: i == 0 ? 0.95 : (i == 1 ? 0.65 : 0.4))
                            .frame(width: i == 0 ? 76 : 54, height: i == 0 ? 112 : 80)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overVideo()
            .accessibilityHidden(true)
        }
    }

    private var progressLine: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(PoseyTheme.ink.opacity(0.22))
                Capsule().fill(PoseyTheme.accent)
                    .frame(width: max(3, proxy.size.width * min(1, max(0, progress))))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }

    private var scrims: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [PoseyTheme.ground.opacity(0.6), PoseyTheme.ground.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 260)
            Spacer(minLength: 0)
            LinearGradient(colors: [PoseyTheme.ground.opacity(0), PoseyTheme.ground.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .frame(height: 260)
        }
        .ignoresSafeArea()
    }

    // MARK: The pop: scale in, hold, fade.

    @MainActor private func pop() async {
        guard let event = lastEvent else { return }
        popRating = event.rating
        if reduceMotion {
            popScale = 1
            withAnimation(.easeOut(duration: 0.15)) { popOpacity = 1 }
        } else {
            popScale = 0.55
            popOpacity = 0
            withAnimation(.spring(response: 0.28, dampingFraction: 0.6)) {
                popScale = 1
                popOpacity = 1
            }
        }
        try? await Task.sleep(for: .milliseconds(520))
        guard !Task.isCancelled else { return }
        withAnimation(.easeIn(duration: 0.28)) {
            popOpacity = 0
            if !reduceMotion { popScale = 1.08 }
        }
    }
}

#Preview("Dance HUD") {
    struct Demo: View {
        @State var i = 0
        var body: some View {
            let events = PoseySamples.summary.events
            let e = events[i % events.count]
            ZStack {
                PoseyTheme.card.ignoresSafeArea()
                SilhouetteFigure(pose: PoseySamples.waistUpPoses[(i % 7) + 1], tint: PoseyTheme.silhouette,
                                 opacity: PoseyTheme.silhouetteOpacity, mood: e.rating == .perfect ? .happy : e.rating == .miss ? .sad : .neutral)
                    .ignoresSafeArea()
                DanceHUD(score: e.total, combo: e.combo, lastEvent: e, progress: Double(i % events.count) / Double(events.count),
                         upcoming: (1...3).map { PoseySamples.waistUpPoses[((i + $0) % 7) + 1] })
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(900))
                    i += 1
                }
            }
        }
    }
    return Demo()
}
#endif
