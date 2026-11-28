// PoseyScore: owned by the Score lane.
//
// Rates a live performance against a reference PoseTimeline, Just Dance style.
// Pure Swift (Foundation only). Everything works in the SPACE RULE space of Contracts.swift:
// normalised 0...1, origin top-left, y down, as shown on screen.
import Foundation
@_exported import PoseyCore

public struct ScoringConfig: Sendable {
    /// Seconds BEFORE a move that still count (players run early: the on-screen figure leads the music).
    public var window: Double = 0.25
    /// Seconds AFTER a move that still count. Kept short so the rating lands on the move, not the next one:
    /// a move is decided once live time passes move.time + lateWindow + latency.
    public var lateWindow: Double = 0.10
    /// Live frames arrive late; shift them earlier by this much.
    public var latency: Double = 0.08
    /// Accuracy at or above this is Perfect. With PoseMatch's angle curve (full marks to 8 degrees, zero at 65),
    /// 0.80 is roughly an average limb error of 20 degrees. MoveFinder skips rest poses, so standing still stays low.
    public var perfectAt: Double = 0.80
    /// Accuracy at or above this is Good (roughly 28 degrees of average limb error).
    public var goodAt: Double = 0.65
    public var perfectPoints = 300, goodPoints = 100
    /// Every N combo adds +1 to the Perfect multiplier.
    public var comboStep = 4
    /// Width / height of the reference frames. nil means use `timeline.aspect`.
    public var referenceAspect: Double? = nil
    /// Width / height of the space live poses are normalised in (the screen, about 9:19.5 on an iPhone).
    public var liveAspect: Double = 9.0 / 19.5
    /// A live joint that drops out is held at its last good value for up to this many seconds.
    public var liveHold: Double = 0.2
    public init() {}
}

// MARK: - Shared geometry

struct Vec {
    var x: Double, y: Double
    var length: Double { (x * x + y * y).squareRoot() }
}

/// The segments PoseMatch compares (internal; `Limb` in Contracts.swift is the public, arms-shoulders-head subset).
enum Segment: CaseIterable {
    case leftUpperArm, rightUpperArm, leftForearm, rightForearm
    case shoulderLine, head
    case leftThigh, rightThigh, leftShin, rightShin

    var limb: Limb? {
        switch self {
        case .leftUpperArm: return .leftUpperArm
        case .leftForearm: return .leftForearm
        case .rightUpperArm: return .rightUpperArm
        case .rightForearm: return .rightForearm
        case .shoulderLine: return .shoulders
        case .head: return .head
        default: return nil
        }
    }

    var isArm: Bool {
        switch self {
        case .leftUpperArm, .rightUpperArm, .leftForearm, .rightForearm: return true
        default: return false
        }
    }

    var weight: Double {
        switch self {
        // Forearms carry most of this clip's moves (the upper arms hang down much of the time), so they weigh as much.
        case .leftUpperArm, .rightUpperArm, .leftForearm, .rightForearm: return 2.0
        case .shoulderLine, .head: return 1.0
        case .leftThigh, .rightThigh, .leftShin, .rightShin: return 0.75
        }
    }
}

/// Hips, knees and ankles are guessed under clothing at low confidence: only trust them at this level or above.
let legConfidence = 0.6
let legJoints: Set<Joint> = [.root, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle]

extension PoseFrame {
    func usable(_ j: Joint) -> JointPoint? {
        guard let p = seen(j) else { return nil }
        if legJoints.contains(j), p.confidence < legConfidence { return nil }
        return p
    }

    var hasBody: Bool { joints.values.contains { $0.confidence >= PoseFrame.minConfidence } }

    /// Neck if seen, else the midpoint of both shoulders.
    func neckPoint() -> JointPoint? {
        if let n = seen(.neck) { return n }
        guard let l = seen(.leftShoulder), let r = seen(.rightShoulder) else { return nil }
        return JointPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2, confidence: min(l.confidence, r.confidence))
    }

    func ends(_ limb: Segment) -> (JointPoint, JointPoint)? {
        func pair(_ a: Joint, _ b: Joint) -> (JointPoint, JointPoint)? {
            guard let pa = usable(a), let pb = usable(b) else { return nil }
            return (pa, pb)
        }
        switch limb {
        case .leftUpperArm: return pair(.leftShoulder, .leftElbow)
        case .rightUpperArm: return pair(.rightShoulder, .rightElbow)
        case .leftForearm: return pair(.leftElbow, .leftWrist)
        case .rightForearm: return pair(.rightElbow, .rightWrist)
        case .shoulderLine: return pair(.leftShoulder, .rightShoulder)
        case .head:
            guard let n = neckPoint(), let nose = seen(.nose) else { return nil }
            return (n, nose)
        case .leftThigh: return pair(.leftHip, .leftKnee)
        case .rightThigh: return pair(.rightHip, .rightKnee)
        case .leftShin: return pair(.leftKnee, .leftAnkle)
        case .rightShin: return pair(.rightKnee, .rightAnkle)
        }
    }

    /// Direction of a limb in true proportions (x scaled by width/height), or nil if not seen / degenerate.
    func direction(_ limb: Segment, aspect: Double) -> Vec? {
        guard let (a, b) = ends(limb) else { return nil }
        let v = Vec(x: (b.x - a.x) * aspect, y: b.y - a.y)
        return v.length > 1e-6 ? v : nil
    }
}

// MARK: - Holding joints across short dropouts

public enum PoseHold {
    /// Holds each joint at its last good value across dropouts of up to `maxFrames` frames.
    /// Never holds into or across a frame with no body at all (the dancer gone).
    public static func fill(_ timeline: PoseTimeline, maxFrames: Int = 6) -> PoseTimeline {
        var out = timeline
        var last: [Joint: (JointPoint, Int)] = [:]
        for i in out.frames.indices {
            let f = out.frames[i]
            guard f.hasBody else { last.removeAll(); continue }
            var joints = f.joints
            for j in Joint.allCases {
                if let p = f.seen(j) {
                    last[j] = (p, i)
                } else if let (p, at) = last[j], i - at <= maxFrames {
                    joints[j] = p
                }
            }
            out.frames[i].joints = joints
        }
        return out
    }
}

// MARK: - PoseMatch

public enum PoseMatch {
    /// Angle error (degrees) that still counts as a full match: Vision jitter and body shape differences.
    public static let fullMatchAngle = 8.0
    /// Angle error (degrees) at which a limb no longer matches at all.
    public static let noMatchAngle = 65.0

    /// 0...1 match between two poses, or nil when fewer than two limbs can be compared, or no arm limb can
    /// (shoulders and head alone barely move, so they must never earn a Perfect on their own), or the live
    /// pose shows fewer than half the arm limbs the reference shows (one visible arm must not stand for four).
    /// Compares limb directions (not positions) in true proportions, so body size, where the person stands
    /// and the two frames' shapes do not matter. Limbs not seen in both poses are skipped, never punished.
    /// Arms weigh most, then the shoulder line and head; legs only when seen at confidence 0.6+ in both.
    public static func accuracy(reference: PoseFrame, live: PoseFrame,
                                referenceAspect: Double = 9.0 / 16.0,
                                liveAspect: Double = 9.0 / 19.5) -> Double? {
        compare(reference: reference, live: live, referenceAspect: referenceAspect, liveAspect: liveAspect).accuracy
    }

    /// Per-limb similarity (0...1) for each arm limb, the shoulder line and the head that both poses show,
    /// with exactly the maths of `accuracy`. Legs are not reported. Empty when nothing is comparable.
    public static func limbs(reference: PoseFrame, live: PoseFrame,
                             referenceAspect: Double = 9.0 / 16.0,
                             liveAspect: Double = 9.0 / 19.5) -> [Limb: Double] {
        compare(reference: reference, live: live, referenceAspect: referenceAspect, liveAspect: liveAspect).limbs
    }

    /// One pass that gives both the overall accuracy and the per-limb similarities.
    static func compare(reference: PoseFrame, live: PoseFrame, referenceAspect: Double, liveAspect: Double)
        -> (accuracy: Double?, limbs: [Limb: Double]) {
        var sum = 0.0, weights = 0.0, count = 0, arms = 0, referenceArms = 0
        var limbs: [Limb: Double] = [:]
        for seg in Segment.allCases {
            guard let r = reference.direction(seg, aspect: referenceAspect) else { continue }
            if seg.isArm { referenceArms += 1 }
            guard let l = live.direction(seg, aspect: liveAspect) else { continue }
            if seg.isArm { arms += 1 }
            let s = similarity(r, l)
            if let limb = seg.limb { limbs[limb] = s }
            sum += s * seg.weight
            weights += seg.weight
            count += 1
        }
        // A live frame showing under half the arm limbs the reference shows is too thin to judge: nil, not a low score.
        guard count >= 2, arms >= 1, 2 * arms >= referenceArms, weights > 0 else { return (nil, limbs) }
        return (sum / weights, limbs)
    }

    static func similarity(_ r: Vec, _ l: Vec) -> Double {
        let dot = r.x * l.x + r.y * l.y
        let cross = r.x * l.y - r.y * l.x
        let angle = atan2(abs(cross), dot) * 180 / .pi
        return min(1, max(0, 1 - (angle - fullMatchAngle) / (noMatchAngle - fullMatchAngle)))
    }

    /// True when the pose has at least two comparable limbs, one of them an arm.
    static func isScorable(_ frame: PoseFrame) -> Bool {
        var n = 0, arms = 0
        for limb in Segment.allCases where frame.ends(limb) != nil {
            n += 1
            if limb.isArm { arms += 1 }
            if n >= 2, arms >= 1 { return true }
        }
        return false
    }
}

// MARK: - MoveFinder

public enum MoveFinder {
    /// The moments worth scoring: where the dancer hits and briefly holds a pose.
    /// Still moments right after real movement (local minima of smoothed upper-body speed), at least `minGap`
    /// apart, on DISTINCTIVE poses: a pose close to arms-hanging rest (accuracy above `restLimit`) is skipped,
    /// as is a second move on the same held pose. Stretches longer than `maxGap` get their stillest distinctive
    /// frame; a stretch of nothing but rest is left unscored up to `restGap`, then gets its least rest-like frame.
    /// Nothing in the first 0.5 s, and nothing where the reference pose has fewer than two comparable limbs.
    public static func moves(in timeline: PoseTimeline, minGap: Double = 0.45, maxGap: Double = 1.0) -> [Move] {
        let frames = PoseHold.fill(timeline).frames
        let n = frames.count
        guard n >= 3 else { return [] }
        let aspect = timeline.aspect > 0 ? timeline.aspect : 9.0 / 16.0
        let start = 0.5

        var scorable = [Bool](repeating: false, count: n)
        for i in 0..<n { scorable[i] = PoseMatch.isScorable(frames[i]) }
        guard let lastScorable = scorable.lastIndex(of: true) else { return [] }
        let end = frames[lastScorable].time

        // 1. Raw speed (true-proportion units per second) from wrists and elbows; shoulders/nose if those are absent.
        let primary: [Joint] = [.leftWrist, .rightWrist, .leftElbow, .rightElbow]
        let fallback: [Joint] = [.leftShoulder, .rightShoulder, .nose]
        var raw = [Double?](repeating: nil, count: n)
        for i in 1..<n {
            let a = frames[i - 1], b = frames[i]
            let dt = b.time - a.time
            guard dt > 1e-6 else { continue }
            func speed(_ joints: [Joint]) -> Double? {
                var total = 0.0, k = 0
                for j in joints {
                    guard let pa = a.seen(j), let pb = b.seen(j) else { continue }
                    let dx = (pb.x - pa.x) * aspect, dy = pb.y - pa.y
                    total += (dx * dx + dy * dy).squareRoot()
                    k += 1
                }
                return k > 0 ? total / Double(k) / dt : nil
            }
            raw[i] = speed(primary) ?? speed(fallback)
        }
        let firstKnown = raw.compactMap { $0 }.first ?? 0
        var filled = [Double](repeating: firstKnown, count: n)
        var last = firstKnown
        for i in 0..<n { if let v = raw[i] { last = v }; filled[i] = last }
        // Clip outliers (a joint jumping when Vision loses or swaps it) at 4x the median.
        let median = filled.sorted()[n / 2]
        if median > 0 { for i in 0..<n { filled[i] = min(filled[i], median * 4) } }

        // 2. Smooth: centred moving average of about 0.17 s.
        let fps = timeline.frameRate > 0 ? timeline.frameRate : 30
        let half = max(1, Int((fps * 0.085).rounded()))
        var speed = [Double](repeating: 0, count: n)
        var prefix = [Double](repeating: 0, count: n + 1)
        for i in 0..<n { prefix[i + 1] = prefix[i] + filled[i] }
        for i in 0..<n {
            let lo = max(0, i - half), hi = min(n - 1, i + half)
            speed[i] = (prefix[hi + 1] - prefix[lo]) / Double(hi - lo + 1)
        }

        // 3. How rest-like each frame is: accuracy against the same body with both arms hanging straight down.
        //    Low = distinctive. Rest moments are not worth scoring: standing still would score them.
        var restAcc = [Double](repeating: 1, count: n)
        for i in 0..<n where scorable[i] {
            restAcc[i] = PoseMatch.accuracy(reference: frames[i], live: restPose(like: frames[i]),
                                            referenceAspect: aspect, liveAspect: aspect) ?? 1
        }
        func distinctive(_ i: Int) -> Bool { scorable[i] && restAcc[i] <= restLimit }

        // 4. Candidate hits: still moments right after real movement, on a distinctive pose.
        let lookBack = max(minGap, 0.6)
        var candidates: [(index: Int, score: Double)] = []
        var back = 0
        for i in 1..<(n - 1) {
            let t = frames[i].time
            guard t >= start, t <= end, distinctive(i) else { continue }
            guard speed[i] < speed[i - 1], speed[i] <= speed[i + 1] else { continue }
            while frames[back].time < t - lookBack { back += 1 }
            var peak = 0.0
            for k in back..<i { peak = max(peak, speed[k]) }
            guard peak >= speed[i] * 1.5 + 0.02 else { continue }
            // Mostly distinctiveness, a little for how sharp the hit is.
            let sharp = min(1, (peak - speed[i]) / max(peak, 1e-6))
            candidates.append((i, (1 - restAcc[i]) + 0.25 * sharp))
        }
        candidates.sort { $0.score > $1.score }
        var chosen: [Int] = []
        for c in candidates {
            let t = frames[c.index].time
            var ok = true
            for k in chosen {
                let dt = abs(frames[k].time - t)
                if dt < minGap { ok = false; break }
                // Two moves on the same held pose close together: keep only the first one chosen.
                if dt < 1.2, let a = PoseMatch.accuracy(reference: frames[k], live: frames[c.index],
                                                         referenceAspect: aspect, liveAspect: aspect), a > samePose {
                    ok = false; break
                }
            }
            if ok { chosen.append(c.index) }
        }
        var result = chosen.map { frames[$0].time }

        // 5. Fill long stretches: prefer the stillest distinctive frame; in rest stretches allow up to restGap,
        //    and only past that score the least rest-like frame available.
        func pick(_ lo: Double, _ hi: Double, allowRest: Bool) -> Double? {
            var best: (t: Double, cost: Double)? = nil
            for i in 0..<n where scorable[i] {
                let t = frames[i].time
                guard t >= lo, t <= hi else { continue }
                if !allowRest && !distinctive(i) { continue }
                // Distinctive: stillest wins. Rest fallback: least rest-like wins.
                let cost = allowRest ? restAcc[i] : speed[i] + 0.5 * restAcc[i] * (median + 0.01)
                if best == nil || cost < best!.cost { best = (t, cost) }
            }
            return best?.t
        }
        func fill(_ a: Double, _ b: Double, aIsMove: Bool, bIsMove: Bool, depth: Int) {
            guard b - a > maxGap, depth < 64 else { return }
            let lo = aIsMove ? a + minGap : a
            let hi = bIsMove ? b - minGap : b
            guard lo <= hi else { return }
            var t = pick(lo, hi, allowRest: false)
            if t == nil, b - a > restGap { t = pick(lo, hi, allowRest: true) }
            guard let t else { return }
            result.append(t)
            fill(a, t, aIsMove: aIsMove, bIsMove: true, depth: depth + 1)
            fill(t, b, aIsMove: true, bIsMove: bIsMove, depth: depth + 1)
        }
        let sortedChosen = result.sorted()
        let anchors: [(Double, Bool)] = [(start, false)] + sortedChosen.map { ($0, true) } + [(end, false)]
        for k in 0..<(anchors.count - 1) {
            fill(anchors[k].0, anchors[k + 1].0, aIsMove: anchors[k].1, bIsMove: anchors[k + 1].1, depth: 0)
        }
        result.sort()
        return result.enumerated().map { Move(index: $0.offset, time: $0.element) }
    }

    /// A candidate whose accuracy against the rest pose is above this is a rest moment, not a move.
    public static let restLimit = 0.7
    /// Longest stretch left unscored when it holds nothing but rest poses.
    public static let restGap = 1.6
    /// Two poses this similar within 1.2 s count as one held pose.
    static let samePose = 0.92

    /// The same body (shoulders, neck, nose) with both arms hanging straight down.
    static func restPose(like f: PoseFrame) -> PoseFrame {
        var j: [Joint: JointPoint] = [:]
        for k in [Joint.neck, .nose, .leftShoulder, .rightShoulder] { if let p = f.seen(k) { j[k] = p } }
        for (s, e, w) in [(Joint.leftShoulder, Joint.leftElbow, Joint.leftWrist), (.rightShoulder, .rightElbow, .rightWrist)] {
            guard let sp = f.seen(s) else { continue }
            j[e] = JointPoint(x: sp.x, y: sp.y + 0.12, confidence: 1)
            j[w] = JointPoint(x: sp.x, y: sp.y + 0.24, confidence: 1)
        }
        return PoseFrame(time: f.time, joints: j)
    }
}

// MARK: - PoseFitter

public enum PoseFitter {
    public static let minScale = 0.25
    public static let maxScale = 4.0
    /// Share of the previous fit kept each call (smoothing).
    public static let keepPrevious = 0.6

    /// Where to draw the reference so it sits on the live person. Smoothed against `previous`.
    /// A uniform pixel scale from shoulder width in true proportions, anchored on the shoulder midpoint;
    /// falls back to neck-to-nose anchored on the neck. Returns `previous` when neither can be measured.
    /// The result keeps scaleY / scaleX = liveAspect / referenceAspect, so the figure is never stretched.
    public static func fit(reference: PoseFrame, live: PoseFrame, previous: PoseFit?,
                           referenceAspect: Double = 9.0 / 16.0, liveAspect: Double = 9.0 / 19.5) -> PoseFit? {
        guard let raw = rawFit(reference: reference, live: live, ra: referenceAspect, la: liveAspect) else { return previous }
        guard let p = previous else { return raw }
        let k = keepPrevious
        return PoseFit(scaleX: p.scaleX * k + raw.scaleX * (1 - k),
                       scaleY: p.scaleY * k + raw.scaleY * (1 - k),
                       offsetX: p.offsetX * k + raw.offsetX * (1 - k),
                       offsetY: p.offsetY * k + raw.offsetY * (1 - k))
    }

    static func rawFit(reference r: PoseFrame, live l: PoseFrame, ra: Double, la: Double) -> PoseFit? {
        func make(_ r1: JointPoint, _ r2: JointPoint, _ l1: JointPoint, _ l2: JointPoint,
                  anchorRef: (Double, Double), anchorLive: (Double, Double)) -> PoseFit? {
            // Lengths in units of each frame's height (true proportions).
            let rd = hypot((r2.x - r1.x) * ra, r2.y - r1.y)
            let ld = hypot((l2.x - l1.x) * la, l2.y - l1.y)
            guard rd > 1e-4, ld > 1e-4 else { return nil }
            let sy = min(maxScale, max(minScale, ld / rd))
            let sx = sy * ra / la
            return PoseFit(scaleX: sx, scaleY: sy,
                           offsetX: anchorLive.0 - anchorRef.0 * sx, offsetY: anchorLive.1 - anchorRef.1 * sy)
        }
        if let rl = r.seen(.leftShoulder), let rr = r.seen(.rightShoulder),
           let ll = l.seen(.leftShoulder), let lr = l.seen(.rightShoulder),
           let f = make(rl, rr, ll, lr,
                        anchorRef: ((rl.x + rr.x) / 2, (rl.y + rr.y) / 2),
                        anchorLive: ((ll.x + lr.x) / 2, (ll.y + lr.y) / 2)) {
            return f
        }
        if let rn = r.neckPoint(), let rnose = r.seen(.nose), let ln = l.neckPoint(), let lnose = l.seen(.nose) {
            return make(rn, rnose, ln, lnose, anchorRef: (rn.x, rn.y), anchorLive: (ln.x, ln.y))
        }
        return nil
    }
}

// MARK: - DanceScorer

/// Rates a live performance move by move. Not thread-safe: create, feed and read it on one thread
/// (the main thread is fine; each ingest is a binary search plus a few dozen limb comparisons at most).
public final class DanceScorer {
    public let timeline: PoseTimeline
    public let moves: [Move]
    public let config: ScoringConfig

    private let held: PoseTimeline
    private let referenceAspect: Double
    private let referencePoses: [PoseFrame]
    private var buffer: [PoseFrame] = []
    private var lastGood: [Joint: (JointPoint, Double)] = [:]
    private var next = 0
    private var combo = 0
    private var events: [ScoreEvent] = []
    private var total = 0
    private var longest = 0
    private var finished = false
    private var cachedLiveAccuracy: Double?
    private var cachedLiveLimbs: [Limb: Double] = [:]
    private var lastTime = -Double.infinity

    public init(timeline: PoseTimeline, moves: [Move], config: ScoringConfig = .init()) {
        self.timeline = timeline
        let held = PoseHold.fill(timeline)
        let sorted = moves.sorted { $0.time < $1.time }
        self.held = held
        self.moves = sorted
        self.config = config
        self.referenceAspect = config.referenceAspect ?? (timeline.aspect > 0 ? timeline.aspect : 9.0 / 16.0)
        self.referencePoses = sorted.map { held.frame(at: $0.time) }
    }

    /// Feed every live pose; `live.time` is the song time it was captured at. Returns any moves that just got decided.
    public func ingest(_ incoming: PoseFrame) -> [ScoreEvent] {
        guard !finished else { return [] }
        if incoming.time < lastTime {
            // Time went backwards (a seek, or a new pass without reset()): forget anything from "the future".
            buffer.removeAll { $0.time > incoming.time }
            lastGood = lastGood.filter { $0.value.1 <= incoming.time }
        }
        lastTime = incoming.time
        let live = hold(incoming)
        let now = PoseMatch.compare(reference: held.frame(at: live.time - config.latency), live: live,
                                    referenceAspect: referenceAspect, liveAspect: config.liveAspect)
        cachedLiveAccuracy = now.accuracy
        cachedLiveLimbs = now.limbs
        buffer.append(live)
        var decided: [ScoreEvent] = []
        while next < moves.count, live.time > moves[next].time + config.lateWindow + config.latency {
            decided.append(decide(next))
            next += 1
        }
        prune()
        return decided
    }

    /// Call when the song ends: decides any moves still open (as Miss if nothing matched) and returns the summary.
    public func finish() -> ScoreSummary {
        if !finished {
            while next < moves.count { _ = decide(next); next += 1 }
            finished = true
            buffer.removeAll()
        }
        return summary
    }

    public var summary: ScoreSummary {
        var p = 0, g = 0, m = 0
        var best: ScoreEvent?, worst: ScoreEvent?
        for e in events {
            switch e.rating { case .perfect: p += 1; case .good: g += 1; case .miss: m += 1 }
            if best == nil || e.accuracy > best!.accuracy { best = e }
            if worst == nil || e.accuracy < worst!.accuracy { worst = e }
        }
        return ScoreSummary(total: total, perfect: p, good: g, miss: m, longestCombo: longest,
                            bestMove: best, worstMove: worst, events: events)
    }

    /// 0...1 match right now between the latest live pose and the reference at that time, for a live glow. nil if unknown.
    public var liveAccuracy: Double? { cachedLiveAccuracy }

    /// Per-limb similarity (0...1) between the latest live pose and the reference at that time; empty if unknown.
    public var liveLimbs: [Limb: Double] { cachedLiveLimbs }

    /// Current combo (moves in a row that were not a Miss).
    public var currentCombo: Int { combo }

    /// Clears all scoring state so the same scorer can score another pass from time 0.
    public func reset() {
        buffer.removeAll()
        lastGood.removeAll()
        next = 0; combo = 0; total = 0; longest = 0
        events.removeAll()
        finished = false
        cachedLiveAccuracy = nil
        cachedLiveLimbs = [:]
        lastTime = -.infinity
    }

    /// Limbs below this similarity are reported as weak on an event.
    public static let weakBelow = 0.6
    static let limbOrder: [Limb] = [.leftUpperArm, .leftForearm, .rightUpperArm, .rightForearm, .shoulders, .head]

    /// Weakest first, arms before shoulders/head on ties, at most two.
    static func weakLimbs(_ sims: [Limb: Double]) -> [Limb] {
        let rank = { (l: Limb) -> Int in limbOrder.firstIndex(of: l) ?? 99 }
        return sims.filter { $0.value < weakBelow }
            .sorted { $0.value != $1.value ? $0.value < $1.value : rank($0.key) < rank($1.key) }
            .prefix(2).map(\.key)
    }

    /// Hold live joints that dropped out for up to `config.liveHold` seconds (not when no body is seen).
    private func hold(_ f: PoseFrame) -> PoseFrame {
        guard f.hasBody else { lastGood.removeAll(); return f }
        var joints = f.joints
        for j in Joint.allCases {
            if let p = f.seen(j) {
                lastGood[j] = (p, f.time)
            } else if let (p, t) = lastGood[j], f.time - t <= config.liveHold, f.time >= t {
                joints[j] = p
            }
        }
        return PoseFrame(time: f.time, joints: joints)
    }

    private func decide(_ i: Int) -> ScoreEvent {
        let move = moves[i]
        let ref = referencePoses[i]
        var best: Double? = nil
        var bestLimbs: [Limb: Double] = [:]
        for f in buffer {
            let dt = f.time - config.latency - move.time
            guard dt >= -config.window, dt <= config.lateWindow else { continue }
            let c = PoseMatch.compare(reference: ref, live: f, referenceAspect: referenceAspect, liveAspect: config.liveAspect)
            if let a = c.accuracy, best == nil || a > best! { best = a; bestLimbs = c.limbs }
        }
        let accuracy = best ?? 0
        let weak: [Limb]
        if best != nil {
            weak = Self.weakLimbs(bestLimbs)
        } else {
            // Nothing could be judged: point at the arms the reference shows here.
            weak = Array(Segment.allCases.filter { $0.isArm && ref.ends($0) != nil }.compactMap(\.limb)
                .sorted { Self.limbOrder.firstIndex(of: $0)! < Self.limbOrder.firstIndex(of: $1)! }.prefix(2))
        }
        let rating: Rating = accuracy >= config.perfectAt ? .perfect : (accuracy >= config.goodAt ? .good : .miss)
        var points = 0
        switch rating {
        case .perfect:
            combo += 1
            points = config.perfectPoints * (1 + combo / max(1, config.comboStep))
        case .good:
            combo += 1 // a streak: only a Miss breaks it; Good points are not multiplied
            points = config.goodPoints
        case .miss:
            combo = 0
        }
        longest = max(longest, combo)
        total += points
        let event = ScoreEvent(moveIndex: move.index, time: move.time, rating: rating, accuracy: accuracy,
                               points: points, combo: combo, total: total, weakLimbs: weak)
        events.append(event)
        return event
    }

    /// Drop live frames that can no longer fall inside any open move's window.
    private func prune() {
        guard next < moves.count else { buffer.removeAll(); return }
        let keepFrom = moves[next].time - config.window + config.latency
        if let firstKeep = buffer.firstIndex(where: { $0.time >= keepFrom }) {
            if firstKeep > 0 { buffer.removeFirst(firstKeep) }
        } else {
            buffer.removeAll()
        }
    }
}
