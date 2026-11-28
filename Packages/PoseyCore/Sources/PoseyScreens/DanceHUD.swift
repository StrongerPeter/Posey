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
    static let gap: CGFloat = 112
    /// A pictogram holds in the hit frame this long after its beat (the rating lands about 0.2 s after the beat),
    /// then fades over `holdFade`.
    static let hold: Double = 0.25
    static let holdFade: Double = 0.1
    /// Peak opacity of the rating colour filling the hit frame (low enough that the held pictogram shows through).
    static let flashFill: Double = 0.55
    /// The streak shows from this many non-Miss moves in a row, and turns pink from `streakHot`.
    static let streakMin = 2
    static let streakHot = 4
    static let hitWidth: CGFloat = cellWidth * PoseyTheme.pictogramHitScale + 4
    static let hitHeight: CGFloat = min(rowHeight - 4, cellHeight * PoseyTheme.pictogramHitScale + 4)
    /// Movement arrows (the Just Dance cue): colour, stroke, head, length, the room they get outside the cell,
    /// and the least hand travel (in shoulder widths) that earns an arrow.
    static let arrowColour = PoseyTheme.good
    static let arrowStroke: CGFloat = 3.5
    static let arrowHead: CGFloat = 9
    static let arrowLength: CGFloat = 24
    static let arrowRoom: CGFloat = 18
    static let arrowMinTravel: CGFloat = 0.3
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
    @State private var streakPop: CGFloat = 1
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
        .onChange(of: combo) { _, new in
            guard new >= Lane.streakMin, !reduceMotion else { return }
            streakPop = 1.35
            withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { streakPop = 1 }
        }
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
            // The streak of non-Miss moves: hidden below 2, pops on each change, pink from 4.
            if combo >= Lane.streakMin {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(combo)")
                        .font(PoseyTheme.displayFont(size: PoseyTheme.comboSize))
                        .foregroundStyle(combo >= Lane.streakHot ? PoseyTheme.silhouette : PoseyTheme.ink)
                        .lineLimit(1)
                    Text("streak")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .semibold))
                        .foregroundStyle(PoseyTheme.ink)
                }
                .scaleEffect(streakPop, anchor: .trailing)
                .transition(.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Streak \(combo)")
            }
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
                                LanePictogram(move: move, emphasis: move.secondsUntil <= secondsPerGap * 0.6 ? 1 : 0.55)
                                    .frame(width: Lane.cellWidth, height: Lane.cellHeight)
                                    .scaleEffect(place.scale)
                                    .opacity(place.opacity * (reduceMotion ? min(1, e / 0.3) : 1))
                                    .position(x: place.x + (1 - enter) * (proxy.size.width + Lane.cellWidth - place.x), y: midY)
                                    // The held one (at or past its beat) draws over the next as it arrives.
                                    .zIndex(move.secondsUntil <= 0 ? 1 : 0)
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
        guard s >= -(Lane.hold + Lane.holdFade) else { return nil }
        // Travels until its beat, then holds in the hit frame so the rating lands on its own move.
        let x = s >= 0 ? hitX + CGFloat(s / secondsPerGap) * Lane.gap : hitX
        guard x - Lane.cellWidth / 2 <= width else { return nil }
        // Grows over the last half beat; fades over the 0.1 s after its beat.
        let arriving = s >= 0 ? max(0, min(1, 1 - s / (secondsPerGap * 0.5))) : 1
        let scale = 1 + (PoseyTheme.pictogramHitScale - 1) * CGFloat(arriving)
        // The one arriving in the hit frame is the clearest; the ones queued behind it sit a little back.
        let opacity = s >= 0 ? 0.75 + 0.25 * arriving
            : (s >= -Lane.hold ? 1 : max(0, 1 - (-s - Lane.hold) / Lane.holdFade))
        return (x, scale, opacity)
    }
}

/// One pictogram: the move's pose with a half-strength pink body and solid white arms, cut at the waist when the
/// hips were not seen, framed to fill its cell. (The direction arrows were dropped: they fought the white arms.)
struct LanePictogram: View {
    var move: LaneMove
    /// 1 for the move being performed (in or arriving at the hit frame): boldest arrows. Lower for queued moves.
    var emphasis: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The canvas is wider than the cell so arrows can sit outside the figure.
        let pad = Lane.arrowRoom
        Canvas { context, size in
            let inner = CGSize(width: size.width - pad * 2, height: size.height - pad * 2)
            guard let framed = FigureGeometry.framedPictogram(move.pose, in: inner, aspect: 9.0 / 16.0) else { return }
            var ctx = context
            ctx.translateBy(x: pad, y: pad)
            FigureGeometry.drawPictogram(framed.geometry, in: ctx, clipBelow: framed.cut)
            // One short nudge in the arrow's direction as the move enters the hit frame.
            let s = move.secondsUntil
            let nudge: CGFloat = reduceMotion || s < 0 || s > 0.3 ? 0 : 4 * CGFloat(sin(.pi * (1 - s / 0.3)))
            for arrow in Self.arrows(move, transform: framed.transform, unit: framed.geometry.unit / framed.transform.scale) {
                Self.drawArrow(arrow, in: ctx, emphasis: emphasis, nudge: nudge)
            }
        }
        .padding(-pad)
        .accessibilityHidden(true)
    }

    struct Arrow { var hand: CGPoint; var dir: CGVector; var centre: CGPoint }

    /// One arrow per arm whose hand (or elbow) moved at least `Lane.arrowMinTravel` shoulder widths since the
    /// previous move, at most two, biggest first.
    static func arrows(_ move: LaneMove, transform t: FigureGeometry.Transform, unit: CGFloat) -> [Arrow] {
        guard let prev = move.previousPose else { return [] }
        let a: CGFloat = 9.0 / 16.0
        func pt(_ p: JointPoint) -> CGPoint { CGPoint(x: p.x * a, y: p.y) }
        let centre = move.pose.seen(.neck).map { t.apply(pt($0)) } ?? .zero
        var found: [(Arrow, CGFloat)] = []
        for (wrist, elbow) in [(Joint.leftWrist, Joint.leftElbow), (.rightWrist, .rightElbow)] {
            let pair: (JointPoint, JointPoint)?
            if let c = move.pose.seen(wrist), let p = prev.seen(wrist) { pair = (c, p) }
            else if let c = move.pose.seen(elbow), let p = prev.seen(elbow) { pair = (c, p) }
            else { pair = nil }
            guard let (c, p) = pair else { continue }
            let v = CGVector(dx: pt(c).x - pt(p).x, dy: pt(c).y - pt(p).y)
            let size = hypot(v.dx, v.dy)
            guard size >= unit * Lane.arrowMinTravel else { continue }
            found.append((Arrow(hand: t.apply(pt(c)), dir: CGVector(dx: v.dx / size, dy: v.dy / size), centre: centre), size))
        }
        var ranked = found.sorted { $0.1 > $1.1 }.prefix(2).map(\.0)
        // Two hands close together (in front of the body) would give two tangled arrows: keep the bigger move.
        func middle(_ a: Arrow) -> CGPoint {
            let back = Lane.arrowLength / 2 + 6
            return CGPoint(x: a.hand.x - a.dir.dx * back, y: a.hand.y - a.dir.dy * back)
        }
        if ranked.count == 2 {
            let m0 = middle(ranked[0]), m1 = middle(ranked[1])
            if hypot(m0.x - m1.x, m0.y - m1.y) < Lane.arrowLength * 1.1 { ranked.removeLast() }
        }
        return ranked
    }

    /// A short, bold, slightly curved arrow ending just before the hand, coming from the side the hand travelled
    /// from and bowing away from the body: `Lane.arrowColour`, a `ground` outline, a filled head.
    static func drawArrow(_ arrow: Arrow, in context: GraphicsContext, emphasis: Double, nudge: CGFloat) {
        let d = arrow.dir
        let width = Lane.arrowStroke * CGFloat(0.75 + 0.25 * emphasis)
        let head = Lane.arrowHead
        let length = Lane.arrowLength
        // Bow away from the body: the perpendicular that points away from the neck.
        var n = CGVector(dx: -d.dy, dy: d.dx)
        if (arrow.hand.x - arrow.centre.x) * n.dx + (arrow.hand.y - arrow.centre.y) * n.dy < 0 { n = CGVector(dx: -n.dx, dy: -n.dy) }
        let side: CGFloat = 7
        let tip = CGPoint(x: arrow.hand.x - d.dx * 6 + n.dx * side + d.dx * nudge,
                          y: arrow.hand.y - d.dy * 6 + n.dy * side + d.dy * nudge)
        let tail = CGPoint(x: tip.x - d.dx * length, y: tip.y - d.dy * length)
        let control = CGPoint(x: (tip.x + tail.x) / 2 + n.dx * length * 0.22, y: (tip.y + tail.y) / 2 + n.dy * length * 0.22)
        // Shaft stops at the head's base, along the curve's end tangent.
        var end = CGVector(dx: tip.x - control.x, dy: tip.y - control.y)
        let el = max(0.001, hypot(end.dx, end.dy)); end = CGVector(dx: end.dx / el, dy: end.dy / el)
        let base = CGPoint(x: tip.x - end.dx * head * 0.8, y: tip.y - end.dy * head * 0.8)
        var shaft = Path()
        shaft.move(to: tail)
        shaft.addQuadCurve(to: base, control: control)
        var arrowHead = Path()
        let perp = CGVector(dx: -end.dy, dy: end.dx)
        arrowHead.move(to: tip)
        arrowHead.addLine(to: CGPoint(x: tip.x - end.dx * head + perp.dx * head * 0.62, y: tip.y - end.dy * head + perp.dy * head * 0.62))
        arrowHead.addLine(to: CGPoint(x: tip.x - end.dx * head - perp.dx * head * 0.62, y: tip.y - end.dy * head - perp.dy * head * 0.62))
        arrowHead.closeSubpath()
        var c = context
        c.opacity = 0.65 + 0.35 * emphasis
        c.drawLayer { l in
            let outline = StrokeStyle(lineWidth: width + 3, lineCap: .round, lineJoin: .round)
            l.stroke(shaft, with: .color(PoseyTheme.ground), style: outline)
            l.stroke(arrowHead, with: .color(PoseyTheme.ground), style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            l.stroke(shaft, with: .color(Lane.arrowColour), style: StrokeStyle(lineWidth: width, lineCap: .round))
            l.fill(arrowHead, with: .color(Lane.arrowColour))
        }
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
                    shape.fill(rating.colour).opacity(Lane.flashFill * max(0, 1 - e / PoseyTheme.silhouetteFlash))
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
