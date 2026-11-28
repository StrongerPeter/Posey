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
    @State private var popRating: Rating?
    @State private var popScale: CGFloat = 1
    @State private var popOpacity: Double = 0

    public init(score: Int, combo: Int, lastEvent: ScoreEvent?, progress: Double, lane: [LaneMove], secondsPerGap: Double) {
        self.score = score; self.combo = combo; self.lastEvent = lastEvent
        self.progress = progress; self.lane = lane; self.secondsPerGap = secondsPerGap
    }

    public var body: some View {
        VStack(spacing: 0) {
            topRow
                .padding(.horizontal, PoseyTheme.margin)
                .padding(.top, PoseyTheme.unit)
            ratingWord
                .padding(.top, PoseyTheme.unit * 2)
            Spacer(minLength: 0)
            laneBand
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .onAppear { shownScore = Double(score) }
        .onChange(of: score) { _, new in
            if reduceMotion { shownScore = Double(new) } else {
                withAnimation(.easeOut(duration: PoseyTheme.standard)) { shownScore = Double(new) }
            }
        }
        .task(id: lastEvent?.moveIndex) { await pop() }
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

    private var ratingWord: some View {
        // A fixed slot so nothing moves when the word appears.
        ZStack {
            if let rating = popRating {
                HardShadowText(text: rating.word, font: PoseyTheme.displayFont(size: PoseyTheme.ratingWordSize), colour: rating.colour)
                    .opacity(rating == .miss ? PoseyTheme.missWordOpacity : 1)
                    .scaleEffect(popScale)
                    .opacity(popOpacity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: PoseyTheme.ratingWordSize * 1.6)
        .accessibilityHidden(true)
    }

    /// Pops in to `ratingPopScale`, settles to 1, holds, fades. Reduce Motion: fade only.
    @MainActor private func pop() async {
        guard let event = lastEvent else { return }
        popRating = event.rating
        if reduceMotion {
            popScale = 1
            withAnimation(.easeOut(duration: PoseyTheme.ratingPopIn)) { popOpacity = 1 }
            try? await Task.sleep(for: .seconds(PoseyTheme.ratingPopIn + PoseyTheme.ratingHold))
        } else {
            popScale = 0.6
            popOpacity = 0
            withAnimation(.easeOut(duration: PoseyTheme.ratingPopIn)) {
                popScale = PoseyTheme.ratingPopScale
                popOpacity = 1
            }
            try? await Task.sleep(for: .seconds(PoseyTheme.ratingPopIn))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: PoseyTheme.ratingPopIn)) { popScale = 1 }
            try? await Task.sleep(for: .seconds(PoseyTheme.ratingHold))
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeIn(duration: PoseyTheme.ratingFadeOut)) { popOpacity = 0 }
    }

    // MARK: Moves lane

    private var laneBand: some View {
        VStack(spacing: PoseyTheme.unit) {
            GeometryReader { proxy in
                let hitX = PoseyTheme.margin + PoseyTheme.hitFrameWidth / 2
                let midY = proxy.size.height / 2
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
                        .strokeBorder(PoseyTheme.hitFrame, lineWidth: PoseyTheme.hitFrameLine)
                        .frame(width: PoseyTheme.hitFrameWidth,
                               height: min(proxy.size.height - PoseyTheme.unit, PoseyTheme.pictogramHeight + PoseyTheme.unit))
                        .position(x: hitX, y: midY)
                    ForEach(lane) { move in
                        if let place = place(move, hitX: hitX, width: proxy.size.width) {
                            LanePictogram(move: move)
                                .frame(width: PoseyTheme.pictogramWidth, height: PoseyTheme.pictogramHeight)
                                .scaleEffect(place.scale)
                                .opacity(place.opacity)
                                .position(x: place.x, y: midY)
                        }
                    }
                }
            }
            .frame(height: PoseyTheme.laneHeight)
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

    private func place(_ move: LaneMove, hitX: CGFloat, width: CGFloat) -> (x: CGFloat, scale: CGFloat, opacity: Double)? {
        guard secondsPerGap > 0 else { return nil }
        let s = move.secondsUntil
        guard s >= -0.1 else { return nil }
        let x = hitX + CGFloat(s / secondsPerGap) * PoseyTheme.laneGap
        guard x - PoseyTheme.pictogramWidth / 2 <= width else { return nil }
        // Grows over the last half beat; fades over the 0.1 s after its beat.
        let arriving = s >= 0 ? max(0, min(1, 1 - s / (secondsPerGap * 0.5))) : 1
        let scale = 1 + (PoseyTheme.pictogramHitScale - 1) * CGFloat(arriving)
        let opacity = s >= 0 ? 1 : max(0, 1 + s / 0.1)
        return (x, scale, opacity)
    }
}

/// One pictogram: the move's pose in solid pink, with one or two arrows at the hands that move most.
struct LanePictogram: View {
    var move: LaneMove

    var body: some View {
        // The canvas is larger than the pictogram so arrows can reach past the figure without clipping.
        let pad = PoseyTheme.pictogramWidth * 0.3
        Canvas { context, size in
            let inner = CGSize(width: size.width - pad * 2, height: size.height - pad * 2)
            guard let framed = FigureGeometry.framed(move.pose, in: inner, framing: .bounds, aspect: 9.0 / 16.0, padding: 0.02)
            else { return }
            var ctx = context
            ctx.translateBy(x: pad, y: pad)
            FigureGeometry.draw(framed.geometry, in: ctx, tint: PoseyTheme.silhouette, opacity: 1, edge: 0, finish: false)
            for arrow in arrows(transform: framed.transform, unit: framed.geometry.unit / framed.transform.scale) {
                drawArrow(at: arrow.hand, direction: arrow.dir, width: inner.width, in: ctx)
            }
        }
        .frame(width: PoseyTheme.pictogramWidth + pad * 2, height: PoseyTheme.pictogramHeight + pad * 2)
    }

    private func arrows(transform t: FigureGeometry.Transform, unit: CGFloat) -> [(hand: CGPoint, dir: CGVector)] {
        guard let prev = move.previousPose else { return [] }
        let a: CGFloat = 9.0 / 16.0
        func pt(_ p: JointPoint) -> CGPoint { CGPoint(x: p.x * a, y: p.y) }
        var found: [(hand: CGPoint, dir: CGVector, size: CGFloat)] = []
        for (wrist, elbow) in [(Joint.leftWrist, Joint.leftElbow), (.rightWrist, .rightElbow)] {
            let pair: (JointPoint, JointPoint)?
            if let c = move.pose.seen(wrist), let p = prev.seen(wrist) { pair = (c, p) }
            else if let c = move.pose.seen(elbow), let p = prev.seen(elbow) { pair = (c, p) }
            else { pair = nil }
            guard let (c, p) = pair else { continue }
            let v = CGVector(dx: pt(c).x - pt(p).x, dy: pt(c).y - pt(p).y)
            let size = hypot(v.dx, v.dy)
            // Meaningful: the hand travels at least a third of a shoulder width.
            guard size > unit * 0.35 else { continue }
            found.append((t.apply(pt(c)), CGVector(dx: v.dx / size, dy: v.dy / size), size))
        }
        found.sort { $0.size > $1.size }
        if found.count == 2 && found[1].size < found[0].size * 0.5 { found.removeLast() }
        return found.map { ($0.hand, $0.dir) }
    }

    /// A short arrow ending just past the hand, pointing the way the hand moves into the pose.
    private func drawArrow(at hand: CGPoint, direction d: CGVector, width: CGFloat, in context: GraphicsContext) {
        let length = width * 0.5
        let line = max(1, width * PoseyTheme.laneArrowLine)
        let tip = CGPoint(x: hand.x + d.dx * width * 0.18, y: hand.y + d.dy * width * 0.18)
        let tail = CGPoint(x: tip.x - d.dx * length, y: tip.y - d.dy * length)
        let head = width * 0.18
        func wing(_ angle: CGFloat) -> CGPoint {
            let c = cos(angle), s = sin(angle)
            let bx = -d.dx, by = -d.dy
            return CGPoint(x: tip.x + (bx * c - by * s) * head, y: tip.y + (bx * s + by * c) * head)
        }
        var path = Path()
        path.move(to: tail); path.addLine(to: tip)
        path.move(to: wing(.pi / 5)); path.addLine(to: tip); path.addLine(to: wing(-.pi / 5))
        // A thin ground outline so the arrow reads where it crosses the pink.
        context.stroke(path, with: .color(PoseyTheme.ground), style: StrokeStyle(lineWidth: line + 2, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(PoseyTheme.laneArrow), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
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
