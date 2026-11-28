#if canImport(UIKit)
import SwiftUI
import PoseyCore
import PoseyDesign

/// One coming move on the lane. `secondsUntil` is the time to its beat: the caller recomputes it every frame.
public struct LaneMove: Identifiable {
    public let id: Int
    public var pose: PoseFrame
    /// The pose before it, so the arrows can show which way the arms move. Nil: no arrows.
    public var previousPose: PoseFrame?
    public var secondsUntil: Double
    public init(id: Int, pose: PoseFrame, previousPose: PoseFrame?, secondsUntil: Double) {
        self.id = id; self.pose = pose; self.previousPose = previousPose; self.secondsUntil = secondsUntil
    }
}

/// Everything drawn over the camera during a dance except the silhouette: score top-left, combo top-right, the
/// rating word near the top, and the moves lane along the bottom with the progress line under it.
/// Transparent apart from the lane band. Lane positions are a pure function of the inputs (no travel animation).
/// Moves-lane sizes, overriding the theme's placeholder ones after the first phone recordings (the pictograms were
/// too small to read). Tune here.
enum Lane {
    static let cellWidth: CGFloat = 58
    static let cellHeight: CGFloat = 76
    static let rowHeight: CGFloat = 92
    static let gap: CGFloat = 84
    static let hitWidth: CGFloat = cellWidth * PoseyTheme.pictogramHitScale + 4
    static let hitHeight: CGFloat = min(rowHeight - 4, cellHeight * PoseyTheme.pictogramHitScale + 4)
}

public struct DanceHUD: View {
    public var score: Int
    public var combo: Int
    public var lastEvent: ScoreEvent?
    public var progress: Double
    public var lane: [LaneMove]
    /// Seconds between beats: one beat moves a pictogram one `laneGap`.
    public var secondsPerGap: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shownScore: Double = 0
    @State private var appearedAt: Date?
    @State private var entranceDone = false

    public init(score: Int, combo: Int, lastEvent: ScoreEvent?, progress: Double, lane: [LaneMove], secondsPerGap: Double) {
        self.score = score; self.combo = combo; self.lastEvent = lastEvent
        self.progress = progress; self.lane = lane; self.secondsPerGap = secondsPerGap
    }

    public var body: some View {
        VStack(spacing: 0) {
            topRow
                .padding(.horizontal, PoseyTheme.margin)
                .padding(.top, PoseyTheme.unit)
            Spacer(minLength: 0)
            // Just above the lane, over the hit frame: clear of the corner video at the top right.
            RatingPop(lastEvent: lastEvent, alignment: .leading)
                .padding(.leading, PoseyTheme.margin)
                .padding(.bottom, PoseyTheme.unit)
            laneBand
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .onAppear { shownScore = Double(score) }
        .task {
            // First appearance only: the hit frame draws in and the pictograms slide in from the right.
            guard appearedAt == nil else { return }
            appearedAt = Date()
            try? await Task.sleep(for: .seconds(0.9))
            entranceDone = true
        }
        .onChange(of: score) { _, new in
            if reduceMotion { shownScore = Double(new) } else {
                withAnimation(.easeOut(duration: PoseyTheme.standard)) { shownScore = Double(new) }
            }
        }
    }

    // MARK: Score, combo, rating word

    private var topRow: some View {
        HStack(alignment: .firstTextBaseline) {
            CountingNumber(value: shownScore)
                .font(PoseyTheme.displayFont(size: PoseyTheme.scoreSize))
                .foregroundStyle(PoseyTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityLabel("Score \(score.grouped)")
            Spacer(minLength: PoseyTheme.unit * 2)
            Text("×\(combo)")
                .font(PoseyTheme.displayFont(size: PoseyTheme.comboSize))
                .foregroundStyle(combo > 0 ? PoseyTheme.ink : PoseyTheme.inkMuted)
                .lineLimit(1)
                .accessibilityLabel("Combo \(combo)")
        }
        .overVideo()
    }

    // MARK: Moves lane

    private var laneBand: some View {
        VStack(spacing: PoseyTheme.unit) {
            TimelineView(.animation(minimumInterval: nil, paused: entranceDone)) { context in
                let e = appearedAt.map { context.date.timeIntervalSince($0) } ?? 0
                GeometryReader { proxy in
                    let hitX = PoseyTheme.margin + Lane.hitWidth / 2
                    let midY = proxy.size.height / 2
                    let draw = reduceMotion ? 1 : Ease.out(min(1, max(0, e / 0.3)))
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
                            .inset(by: PoseyTheme.hitFrameLine / 2)
                            .trim(from: 0, to: draw)
                            .stroke(PoseyTheme.hitFrame, style: StrokeStyle(lineWidth: PoseyTheme.hitFrameLine, lineCap: .round))
                            .frame(width: Lane.hitWidth, height: Lane.hitHeight)
                            .background(HitFlash(lastEvent: lastEvent))
                            .position(x: hitX, y: midY)
                        ForEach(Array(lane.enumerated()), id: \.element.id) { i, move in
                            if let place = place(move, hitX: hitX, width: proxy.size.width) {
                                let enter = entrance(e, index: i)
                                LanePictogram(move: move)
                                    .frame(width: Lane.cellWidth, height: Lane.cellHeight)
                                    .scaleEffect(place.scale)
                                    .opacity(place.opacity * (reduceMotion ? min(1, e / 0.3) : 1))
                                    .position(x: place.x + (1 - enter) * (proxy.size.width + Lane.cellWidth - place.x), y: midY)
                            }
                        }
                    }
                }
            }
            .frame(height: Lane.rowHeight)
            .clipped()

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(PoseyTheme.line)
                    Capsule().fill(PoseyTheme.ink)
                        .frame(width: max(PoseyTheme.progressHeight, proxy.size.width * min(1, max(0, progress))))
                }
            }
            .frame(height: PoseyTheme.progressHeight)
            .padding(.horizontal, PoseyTheme.margin)
            .padding(.bottom, PoseyTheme.unit)
        }
        .padding(.top, PoseyTheme.unit / 2)
        .background(PoseyTheme.laneFill.ignoresSafeArea(edges: .bottom))
        .accessibilityHidden(true)
    }

    /// 0 off the right edge, 1 landed. A spring per pictogram, 0.06 s apart; an offset on top of the travel.
    private func entrance(_ e: Double, index: Int) -> CGFloat {
        if reduceMotion || entranceDone { return 1 }
        let p = min(1, max(0, (e - 0.06 * Double(min(index, 5))) / 0.32))
        return CGFloat(Ease.back(p))
    }

    private func place(_ move: LaneMove, hitX: CGFloat, width: CGFloat) -> (x: CGFloat, scale: CGFloat, opacity: Double)? {
        guard secondsPerGap > 0 else { return nil }
        let s = move.secondsUntil
        guard s >= -0.1 else { return nil }
        let x = hitX + CGFloat(s / secondsPerGap) * Lane.gap
        guard x - Lane.cellWidth / 2 <= width else { return nil }
        // Grows over the last half beat; fades over the 0.1 s after its beat.
        let arriving = s >= 0 ? max(0, min(1, 1 - s / (secondsPerGap * 0.5))) : 1
        let scale = 1 + (PoseyTheme.pictogramHitScale - 1) * CGFloat(arriving)
        // The one arriving in the hit frame is the clearest; the ones queued behind it sit a little back.
        let opacity = s >= 0 ? 0.75 + 0.25 * arriving : max(0, 1 + s / 0.1)
        return (x, scale, opacity)
    }
}

/// One pictogram: the move's pose with a half-strength pink body and solid white arms, cut at the waist when the
/// hips were not seen, framed to fill its cell. (The direction arrows were dropped: they fought the white arms.)
struct LanePictogram: View {
    var move: LaneMove

    var body: some View {
        Canvas { context, size in
            guard let framed = FigureGeometry.framedPictogram(move.pose, in: size, aspect: 9.0 / 16.0) else { return }
            FigureGeometry.drawPictogram(framed.geometry, in: context, clipBelow: framed.cut)
        }
        .accessibilityHidden(true)
    }
}

/// The hit frame's reaction to a rating: filled with the rating colour at 0.9, fading over `silhouetteFlash`; on a
/// Perfect also a 2 pt mint ring growing to 1.6 and fading over 0.4 s. Nothing on a Miss.
struct HitFlash: View {
    var lastEvent: ScoreEvent?
    @State private var start: Date?
    @State private var rating: Rating?

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: start == nil)) { context in
            let e = start.map { context.date.timeIntervalSince($0) } ?? 99
            let shape = RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
            ZStack {
                if let rating, rating != .miss {
                    shape.fill(rating.colour).opacity(0.9 * max(0, 1 - e / PoseyTheme.silhouetteFlash))
                    if rating == .perfect {
                        shape.stroke(PoseyTheme.perfect, lineWidth: 2)
                            .scaleEffect(1 + 0.6 * min(1, e / 0.4))
                            .opacity(max(0, 1 - e / 0.4))
                    }
                }
            }
        }
        .task(id: lastEvent?.moveIndex) {
            guard let event = lastEvent else { return }
            rating = event.rating
            start = Date()
            try? await Task.sleep(for: .seconds(max(PoseyTheme.silhouetteFlash, 0.4) + 0.05))
            guard !Task.isCancelled else { return }
            start = nil
        }
        .allowsHitTesting(false)
    }
}

#Preview("Dance HUD") {
    struct Demo: View {
        @State var start = Date()
        var body: some View {
            TimelineView(.animation) { context in
                let beat = 0.76
                let t = context.date.timeIntervalSince(start)
                let events = PoseySamples.summary.events
                let n = Int(t / beat)
                let e = events[n % events.count]
                let poses = PoseySamples.waistUpPoses
                let lane = (0..<7).map { k -> LaneMove in
                    let i = n + k
                    return LaneMove(id: i, pose: poses[(i % 7) + 1], previousPose: poses[((i + 6) % 7) + 1],
                                    secondsUntil: Double(i + 1) * beat - t)
                }
                ZStack {
                    PoseyTheme.card.ignoresSafeArea()
                    SilhouetteFigure(pose: poses[(n % 7) + 1], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
                        .ignoresSafeArea()
                    DanceHUD(score: e.total, combo: e.combo, lastEvent: n > 0 ? e : nil,
                             progress: Double(n % events.count) / Double(events.count), lane: lane, secondsPerGap: beat)
                }
            }
        }
    }
    return Demo()
}
#endif
