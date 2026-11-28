#if canImport(UIKit)
import SwiftUI
import UIKit
import PoseyCore
import PoseyDesign

/// Moments in the score unveil, for sound. Each scheduled cue fires once (`.rankStep` once per place climbed).
public enum UnveilCue: Sendable, Hashable { case roll, slam, rankStep, top, settle }

/// Results with the score unveil, about 4.5 s, played once on appear; a tap anywhere skips to the end.
/// Build: "Your score" fades in. Roll: the number counts up, growing a little, while Perfect / Good / Miss /
/// Longest combo tick up one after another. Slam: the number lands with a punch, takes the hard shadow and tilt, and
/// shards burst from behind it. Rank climb: a compact board rises with you at the bottom; you pass each person you beat.
/// Settle: Best move / Needs work and the buttons rise in. Reduce Motion: a cross-fade to the end, only `.settle`.
public struct ResultsScreen: View {
    public var summary: ScoreSummary
    public var bestPose: PoseFrame?
    public var worstPose: PoseFrame?
    public var board: [BoardRow]
    public var onCue: (UnveilCue) -> Void
    public var onChallenge: () -> Void
    public var onAgain: () -> Void
    public var onPickAnother: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var finished = false
    @State private var fired: Set<Int> = []
    @State private var fadeIn: Double = 1

    public init(summary: ScoreSummary, bestPose: PoseFrame?, worstPose: PoseFrame?, board: [BoardRow],
                onCue: @escaping (UnveilCue) -> Void = { _ in },
                onChallenge: @escaping () -> Void, onAgain: @escaping () -> Void, onPickAnother: @escaping () -> Void) {
        self.summary = summary; self.bestPose = bestPose; self.worstPose = worstPose; self.board = board
        self.onCue = onCue; self.onChallenge = onChallenge; self.onAgain = onAgain; self.onPickAnother = onPickAnother
    }

    private var plan: UnveilPlan { UnveilPlan(total: summary.total, board: board) }

    public var body: some View {
        let plan = self.plan
        TimelineView(.animation(minimumInterval: nil, paused: finished)) { context in
            let t = finished ? plan.end + 2 : context.date.timeIntervalSince(start)
            content(plan: plan, t: t)
        }
        .opacity(fadeIn)
        .background(PoseyTheme.ground.ignoresSafeArea())
        .overlay {
            if !finished {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { skip(plan) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Skip")
            }
        }
        .task { await run(plan) }
    }

    // MARK: Sequence

    private func run(_ plan: UnveilPlan) async {
        start = Date()
        if reduceMotion {
            finished = true
            fadeIn = 0
            withAnimation(.easeInOut(duration: PoseyTheme.standard * 2)) { fadeIn = 1 }
            fire(plan.cues.firstIndex { $0.cue == .settle } ?? 0, plan)
            return
        }
        let heavy = UIImpactFeedbackGenerator(style: .heavy)
        let light = UIImpactFeedbackGenerator(style: .light)
        heavy.prepare(); light.prepare()
        for (i, cue) in plan.cues.enumerated() {
            let wait = cue.time - Date().timeIntervalSince(start)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, !finished else { return }
            switch cue.cue {
            case .slam, .top: heavy.impactOccurred()
            case .rankStep: light.impactOccurred()
            default: break
            }
            fire(i, plan)
        }
        let rest = plan.end - Date().timeIntervalSince(start)
        if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
        guard !Task.isCancelled else { return }
        finished = true
    }

    private func fire(_ index: Int, _ plan: UnveilPlan) {
        guard index < plan.cues.count, !fired.contains(index) else { return }
        fired.insert(index)
        onCue(plan.cues[index].cue)
    }

    private func skip(_ plan: UnveilPlan) {
        guard !finished else { return }
        finished = true
        fire(plan.cues.firstIndex { $0.cue == .settle } ?? 0, plan)
    }

    // MARK: Layout (a pure function of t)

    @ViewBuilder private func content(plan: UnveilPlan, t: Double) -> some View {
        let settle = Ease.out(clamp((t - plan.settle) / 0.5))
        VStack(alignment: .leading, spacing: PoseyTheme.unit * 2) {
            scoreBlock(plan: plan, t: t)
                .padding(.top, PoseyTheme.unit)
                .zIndex(1)
            countsCard(t: t)
            if plan.hasBoard { climb(plan: plan, t: t) }
            if bestPose != nil || worstPose != nil {
                HStack(alignment: .top, spacing: PoseyTheme.unit * 2) {
                    if let bestPose { moveFigure(bestPose, "Best move") }
                    if let worstPose { moveFigure(worstPose, "Needs work") }
                }
                .opacity(settle)
                .offset(y: (1 - settle) * PoseyTheme.unit * 2)
                .layoutPriority(-1)
            }
            Spacer(minLength: 0)
            VStack(spacing: PoseyTheme.unit) {
                Button("Challenge a friend", action: onChallenge)
                    .buttonStyle(PoseyButtonStyle(.primary))
                HStack(spacing: PoseyTheme.unit * 3) {
                    Button("Go again", action: onAgain).buttonStyle(PoseyButtonStyle(.quiet))
                    Button("Pick another", action: onPickAnother).buttonStyle(PoseyButtonStyle(.quiet))
                }
            }
            .opacity(settle)
            .offset(y: (1 - settle) * PoseyTheme.unit * 3)
            .allowsHitTesting(finished || t >= plan.settle)
        }
        .padding(.horizontal, PoseyTheme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func scoreBlock(plan: UnveilPlan, t: Double) -> some View {
        let roll = clamp((t - plan.rollStart) / (plan.slam - plan.rollStart))
        // Fast, then easing out hard into the slam.
        let value = t >= plan.slam ? plan.total : Int((Double(plan.total) * (1 - pow(1 - roll, 3.4))).rounded())
        let tau = t - plan.slam
        let scale: CGFloat
        let tilt: Double
        if tau < 0 {
            scale = 0.84 + 0.14 * CGFloat(1 - pow(1 - roll, 2))
            tilt = 0
        } else if tau < 0.06 {
            scale = 0.98 + (1.25 - 0.98) * CGFloat(tau / 0.06)
            tilt = PoseyTheme.ratingTilt * tau / 0.06 * 1.2
        } else {
            let s = tau - 0.06
            scale = 1 + 0.25 * CGFloat(exp(-s * 11) * cos(s * 28))
            tilt = PoseyTheme.ratingTilt * (1 + 0.2 * exp(-s * 10) * cos(s * 24))
        }
        let landed = tau >= 0
        return VStack(alignment: .leading, spacing: 0) {
            Text("Your score")
                .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .medium))
                .foregroundStyle(PoseyTheme.inkMuted)
                .opacity(clamp(t / 0.3))
            ZStack {
                Text(value.grouped).foregroundStyle(PoseyTheme.ratingShadow)
                    .offset(y: PoseyTheme.ratingShadowY * 1.6)
                    .opacity(landed ? 1 : 0)
                Text(value.grouped).foregroundStyle(PoseyTheme.ink)
            }
            .font(PoseyTheme.displayFont(size: PoseyTheme.resultsScoreSize))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .scaleEffect(scale, anchor: .center)
            .rotationEffect(.degrees(tilt))
            .opacity(t < plan.rollStart ? 0.35 : 1)
            .background {
                ShardBurst(t: t, bursts: plan.bursts)
                    .frame(width: 900, height: 900)
                    .allowsHitTesting(false)
            }
            .accessibilityLabel("Your score \(plan.total.grouped)")
        }
    }

    private func countsCard(t: Double) -> some View {
        let rows: [(String, Int, String, Color)] = [
            ("Perfect", summary.perfect, "", PoseyTheme.perfect),
            ("Good", summary.good, "", PoseyTheme.good),
            ("Miss", summary.miss, "", PoseyTheme.miss),
            ("Longest combo", summary.longestCombo, "×", PoseyTheme.ink),
        ]
        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                let begin = 0.55 + Double(i) * 0.32
                let shown = clamp((t - begin) / 0.15)
                let count = Int((Double(row.1) * Ease.out(clamp((t - begin) / 0.5))).rounded())
                if i > 0 { Rectangle().fill(PoseyTheme.line).frame(height: 1) }
                HStack {
                    Text(row.0)
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                        .foregroundStyle(row.3)
                    Spacer(minLength: PoseyTheme.unit)
                    Text(row.2 + count.grouped)
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(row.3)
                }
                .frame(height: PoseyTheme.unit * 5)
                .opacity(shown)
                .offset(x: (1 - shown) * -PoseyTheme.unit)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.0) \(row.1)")
            }
        }
        .padding(.horizontal, PoseyTheme.unit * 2)
        .background(RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous).fill(PoseyTheme.card))
    }

    private func climb(plan: UnveilPlan, t: Double) -> some View {
        let rise = Ease.out(clamp((t - plan.boardIn) / 0.4))
        let rowH = PoseyTheme.boardRowHeight
        let gap: CGFloat = 6
        let layout = plan.slots(at: t)
        let youRank = plan.firstRank + Int(layout.you.rounded())
        return VStack(alignment: .leading, spacing: PoseyTheme.unit) {
            Text(Ranking.heading(rank: youRank))
                .font(PoseyTheme.bodyFont(size: PoseyTheme.titleSize, weight: .bold))
                .foregroundStyle(PoseyTheme.ink)
                .contentTransition(.numericText(value: Double(-youRank)))
                .animation(.spring(response: 0.25, dampingFraction: 0.8), value: youRank)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            ZStack(alignment: .top) {
                ForEach(layout.rows, id: \.row.id) { entry in
                    BoardRowView(rank: plan.firstRank + Int(entry.slot.rounded()), row: entry.row,
                                 avatarSize: rowH - PoseyTheme.unit * 2)
                        .scaleEffect(entry.row.isYou ? 1 + 0.04 * CGFloat(layout.moving) : 1)
                        .shadow(color: PoseyTheme.ground.opacity(entry.row.isYou ? 0.6 * layout.moving : 0), radius: 10, y: 4)
                        .offset(y: CGFloat(entry.slot) * (rowH + gap))
                        .zIndex(entry.row.isYou ? 1 : 0)
                }
            }
            .frame(height: CGFloat(plan.rowCount) * (rowH + gap) - gap, alignment: .top)
        }
        .opacity(rise)
        .offset(y: (1 - rise) * PoseyTheme.unit * 5)
    }

    private func moveFigure(_ pose: PoseFrame, _ label: String) -> some View {
        VStack(spacing: 6) {
            FittedFigure(pose: pose, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
                .frame(maxWidth: .infinity)
                .frame(minHeight: PoseyTheme.unit * 5, maxHeight: PoseyTheme.moveFigureHeight)
                .padding(.vertical, PoseyTheme.unit)
                .background(RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous).fill(PoseyTheme.card))
            Text(label)
                .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                .foregroundStyle(PoseyTheme.inkMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The plan: times and the compact board

struct UnveilPlan {
    struct Cue { var time: Double; var cue: UnveilCue }

    let total: Int
    let rollStart = 0.3
    let slam = 2.0
    let boardIn = 2.6
    let passStart = 3.0
    let passDuration = 0.28

    /// The compact board: up to three others around you, in final order above and below.
    let above: [BoardRow]
    let below: [BoardRow]
    let you: BoardRow
    let trueRank: Int
    let hasBoard: Bool

    init(total: Int, board: [BoardRow]) {
        self.total = total
        let you = board.first { $0.isYou } ?? BoardRow(id: "you", name: "You", score: total, isYou: true)
        self.you = you
        let others = board.filter { !$0.isYou }.sorted { $0.score > $1.score }
        let allAbove = others.filter { $0.score > you.score }
        let allBelow = others.filter { $0.score <= you.score }
        let nBelow = min(allBelow.count, 3 - min(1, allAbove.count))
        let nAbove = min(allAbove.count, 3 - nBelow)
        above = Array(allAbove.suffix(nAbove))
        below = Array(allBelow.prefix(nBelow))
        trueRank = allAbove.count + 1
        hasBoard = !others.isEmpty
    }

    var rowCount: Int { above.count + below.count + 1 }
    var firstRank: Int { trueRank - above.count }
    var climbEnd: Double { below.isEmpty ? boardIn + 0.4 : passStart + Double(below.count) * passDuration }
    var settle: Double { max(3.8, climbEnd + 0.2) }
    var end: Double { settle + 0.6 }
    var isTop: Bool { hasBoard && trueRank == 1 }

    var cues: [Cue] {
        var c = [Cue(time: rollStart, cue: .roll), Cue(time: slam, cue: .slam)]
        if hasBoard {
            for i in 0..<below.count { c.append(Cue(time: passStart + Double(i) * passDuration + passDuration * 0.45, cue: .rankStep)) }
            if isTop { c.append(Cue(time: climbEnd, cue: .top)) }
        }
        c.append(Cue(time: settle, cue: .settle))
        return c
    }

    var bursts: [ShardBurst.Burst] {
        var b = [ShardBurst.Burst(start: slam, count: 72, power: 1, seed: 7)]
        if isTop { b.append(ShardBurst.Burst(start: climbEnd, count: 96, power: 1.3, seed: 19)) }
        return b
    }

    /// Where every row sits at time t, in slots from the top (fractional while moving).
    func slots(at t: Double) -> (rows: [(row: BoardRow, slot: Double)], you: Double, moving: Double) {
        let n = below.count
        func pass(_ i: Int) -> Double { Ease.back(clamp((t - (passStart + Double(i) * passDuration)) / passDuration)) }
        var rows: [(row: BoardRow, slot: Double)] = []
        for (k, r) in above.enumerated() { rows.append((r, Double(k))) }
        var youSlot = Double(above.count + n)
        var moving = 0.0
        for i in 0..<n {
            let p = pass(i)
            youSlot -= p
            moving = max(moving, sin(min(1, max(0, p)) * .pi))
        }
        // Pass i goes by below[n - 1 - i], who drops one place.
        for (j, r) in below.enumerated() { rows.append((r, Double(above.count + j) + pass(n - 1 - j))) }
        rows.append((you, youSlot))
        return (rows, youSlot, moving)
    }
}

enum Ease {
    static func out(_ p: Double) -> Double { 1 - pow(1 - p, 3) }
    /// A spring-like arrival with a small overshoot.
    static func back(_ p: Double) -> Double {
        let c1 = 1.3, c3 = c1 + 1
        return 1 + c3 * pow(p - 1, 3) + c1 * pow(p - 1, 2)
    }
}

private func clamp(_ x: Double) -> Double { min(1, max(0, x)) }

// MARK: - Shards

/// Small rounded shards thrown out from behind the score, with gravity and spin, gone in about 1.2 s.
/// Deterministic: the same seed gives the same burst.
struct ShardBurst: View {
    struct Burst { var start: Double; var count: Int; var power: Double; var seed: UInt64 }
    struct Shard {
        var x0, y0, vx, vy, spin, angle, life, w, h: Double
        var colour: Int
    }

    var t: Double
    var bursts: [Burst]

    private static var cache: [UInt64: [Shard]] = [:]

    var body: some View {
        Canvas { context, size in
            let origin = CGPoint(x: size.width / 2, y: size.height / 2)
            let colours = [PoseyTheme.perfect, PoseyTheme.good, PoseyTheme.silhouette]
            let gravity = 1500.0
            for burst in bursts {
                let tau = t - burst.start
                guard tau >= 0, tau < 1.4 else { continue }
                for s in Self.shards(burst) where tau < s.life {
                    let x = s.x0 + s.vx * tau
                    let y = s.y0 + s.vy * tau + 0.5 * gravity * tau * tau
                    let fade = 1 - pow(tau / s.life, 3)
                    var c = context
                    c.opacity = fade
                    c.translateBy(x: origin.x + x, y: origin.y + y)
                    c.rotate(by: .radians(s.angle + s.spin * tau))
                    let rect = CGRect(x: -s.w / 2, y: -s.h / 2, width: s.w, height: s.h)
                    c.fill(Path(roundedRect: rect, cornerRadius: s.h * 0.45), with: .color(colours[s.colour]))
                }
            }
        }
    }

    @MainActor private static func shards(_ b: Burst) -> [Shard] {
        let key = b.seed &* 1000 &+ UInt64(b.count)
        if let hit = cache[key] { return hit }
        var rng = SplitMix(seed: b.seed)
        let list = (0..<b.count).map { i -> Shard in
            // Mostly upward and outward, from along the width of the number.
            let angle = -Double.pi / 2 + (rng.next() - 0.5) * Double.pi * 1.5
            let speed = (380 + rng.next() * 520) * b.power
            return Shard(x0: (rng.next() - 0.5) * 260, y0: (rng.next() - 0.5) * 30,
                         vx: cos(angle) * speed, vy: sin(angle) * speed,
                         spin: (rng.next() - 0.5) * 24, angle: rng.next() * .pi,
                         life: 0.75 + rng.next() * 0.45,
                         w: (5 + rng.next() * 6) * (0.8 + 0.2 * b.power), h: 2.5 + rng.next() * 2.5,
                         colour: i % 3)
        }
        cache[key] = list
        return list
    }
}

private struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }
}

#Preview("Results unveil") {
    ResultsScreen(summary: PoseySamples.summary, bestPose: PoseySamples.poses[3], worstPose: PoseySamples.waistUpPoses[7],
                  board: PoseySamples.board, onChallenge: {}, onAgain: {}, onPickAnother: {})
}

#Preview("Results unveil, top") {
    ResultsScreen(summary: PoseySamples.summary, bestPose: PoseySamples.poses[3], worstPose: PoseySamples.poses[6],
                  board: PoseySamples.board.filter { $0.id != "maya" }, onChallenge: {}, onAgain: {}, onPickAnother: {})
}
#endif
