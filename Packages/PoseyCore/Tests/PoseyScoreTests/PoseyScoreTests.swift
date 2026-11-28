import XCTest
@testable import PoseyScore

final class PoseMatchTests: XCTestCase {
    func testIdenticalIsOne() {
        let f = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[3]))
        XCTAssertEqual(PoseMatch.accuracy(reference: f, live: f, referenceAspect: Synth.aspect, liveAspect: Synth.aspect)!, 1, accuracy: 1e-9)
    }

    func testSizeAndPositionDoNotMatter() {
        let r = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[5]))
        let l = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[5], cx: 0.3, top: 0.5, size: 0.6))
        XCTAssertEqual(PoseMatch.accuracy(reference: r, live: l, referenceAspect: Synth.aspect, liveAspect: Synth.aspect)!, 1, accuracy: 1e-9)
    }

    func testAspectIsCorrected() {
        // Same body drawn into a 9:19.5 screen frame: normalised coordinates differ, true directions do not.
        let r = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[1], aspect: 9.0 / 16.0))
        let l = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[1], aspect: 9.0 / 19.5))
        XCTAssertEqual(PoseMatch.accuracy(reference: r, live: l)!, 1, accuracy: 1e-9)
    }

    func testNilWithFewerThanTwoLimbs() {
        let full = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[0]))
        var j = full.joints
        for k in [Joint.leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftWrist, .rightWrist] { j[k] = nil }
        let headOnly = PoseFrame(time: 0, joints: j) // neck + nose: one limb
        XCTAssertNil(PoseMatch.accuracy(reference: full, live: headOnly))
        XCTAssertNil(PoseMatch.accuracy(reference: PoseFrame(time: 0, joints: [:]), live: full))
    }

    func testMissingWristsAreSkippedNotPunished() {
        let r = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[2]))
        var j = r.joints
        j[.leftWrist] = nil
        j[.rightWrist] = JointPoint(x: 0.1, y: 0.1, confidence: 0.1) // below minConfidence
        let a = PoseMatch.accuracy(reference: r, live: PoseFrame(time: 0, joints: j), referenceAspect: Synth.aspect, liveAspect: Synth.aspect)
        XCTAssertEqual(a!, 1, accuracy: 1e-9)
    }

    func testLowConfidenceLegsAreIgnored() {
        var rj = Synth.joints(Synth.poses[2]), lj = rj
        rj[.leftHip] = JointPoint(x: 0.55, y: 0.6, confidence: 0.35); rj[.leftKnee] = JointPoint(x: 0.55, y: 0.8, confidence: 0.35)
        lj[.leftHip] = JointPoint(x: 0.55, y: 0.6, confidence: 0.35); lj[.leftKnee] = JointPoint(x: 0.9, y: 0.6, confidence: 0.35)
        let a = PoseMatch.accuracy(reference: PoseFrame(time: 0, joints: rj), live: PoseFrame(time: 0, joints: lj),
                                   referenceAspect: Synth.aspect, liveAspect: Synth.aspect)
        XCTAssertEqual(a!, 1, accuracy: 1e-9)
        // Confident legs do count.
        for k in [Joint.leftHip, .leftKnee] { rj[k]!.confidence = 0.9; lj[k]!.confidence = 0.9 }
        let b = PoseMatch.accuracy(reference: PoseFrame(time: 0, joints: rj), live: PoseFrame(time: 0, joints: lj),
                                   referenceAspect: Synth.aspect, liveAspect: Synth.aspect)
        XCTAssertLessThan(b!, 0.95)
    }
}

final class MoveFinderTests: XCTestCase {
    func testSensibleMoves() {
        let tl = Synth.timeline()
        let moves = MoveFinder.moves(in: tl)
        XCTAssertGreaterThanOrEqual(moves.count, 10)
        XCTAssertLessThanOrEqual(moves.count, 22)
        XCTAssertGreaterThanOrEqual(moves.first!.time, 0.5)
        for (i, m) in moves.enumerated() { XCTAssertEqual(m.index, i) }
        for (a, b) in zip(moves, moves.dropFirst()) {
            let gap = b.time - a.time
            XCTAssertGreaterThanOrEqual(gap, 0.45 - 1e-9)
            XCTAssertLessThanOrEqual(gap, 1.0 + 0.05)
        }
        // Most found moves sit on a held pose (speed zero): within 0.15 s of a hold start or inside a hold.
        let onHold = moves.filter { m in
            let a = Synth.pose(at: m.time - 0.05), b = Synth.pose(at: m.time + 0.05)
            return abs(a.lu - b.lu) + abs(a.ru - b.ru) < 1
        }
        XCTAssertGreaterThanOrEqual(Double(onHold.count) / Double(moves.count), 0.7)
    }

    func testNoMovesWhereThereIsNoBody() {
        var tl = Synth.timeline()
        for i in tl.frames.indices where tl.frames[i].time < 0.1 || tl.frames[i].time > 8.0 { tl.frames[i].joints = [:] }
        let moves = MoveFinder.moves(in: tl)
        XCTAssertFalse(moves.isEmpty)
        XCTAssertTrue(moves.allSatisfy { $0.time <= 8.0 && $0.time >= 0.5 })
    }

    func testEmptyTimeline() {
        XCTAssertTrue(MoveFinder.moves(in: PoseTimeline(duration: 0, frameRate: 30, aspect: 0.56, frames: [])).isEmpty)
    }
}

final class DanceScorerTests: XCTestCase {
    func playThrough(delay: Double = 0, config: ScoringConfig = Synth.selfConfig(), live: (PoseFrame) -> PoseFrame = { $0 }) -> ScoreSummary {
        let tl = Synth.timeline()
        let moves = MoveFinder.moves(in: tl)
        let scorer = DanceScorer(timeline: tl, moves: moves, config: config)
        let streamed = Synth.play(scorer, until: tl.duration) { t in
            var f = live(tl.frame(at: t - delay)); f.time = t; return f
        }
        let s = scorer.finish()
        XCTAssertEqual(s.events.count, moves.count)
        XCTAssertGreaterThan(streamed.count, moves.count - 3, "most moves are decided while playing, not at finish")
        return s
    }

    func testSelfPlayIsAllPerfect() {
        let s = playThrough()
        XCTAssertEqual(s.perfect, s.events.count)
        XCTAssertEqual(s.longestCombo, s.events.count)
    }

    func testLateBy150msIsStillAllPerfect() {
        let s = playThrough(delay: 0.15)
        XCTAssertEqual(s.perfect, s.events.count)
    }

    func testLateBy300msIsNotAllPerfect() {
        // Moves exactly where each synthetic pose arrives (its hold starts), so lateness can't hide in a hold.
        let tl = Synth.timeline()
        let moves = (1..<Synth.poses.count).map { Move(index: $0 - 1, time: 0.8 + Double($0 - 1) * 0.75 + 0.4) }
        func score(_ delay: Double) -> ScoreSummary {
            let scorer = DanceScorer(timeline: tl, moves: moves, config: Synth.selfConfig())
            _ = Synth.play(scorer, until: tl.duration) { t in var f = tl.frame(at: t - delay); f.time = t; return f }
            return scorer.finish()
        }
        XCTAssertEqual(score(0.15).perfect, moves.count)
        let late = score(0.30)
        XCTAssertLessThan(late.perfect, moves.count / 2, "\(late.perfect)/\(moves.count)")
    }

    func testRatingIsDecidedSoonAfterTheMove() {
        let tl = Synth.timeline()
        let moves = MoveFinder.moves(in: tl)
        let scorer = DanceScorer(timeline: tl, moves: moves, config: Synth.selfConfig())
        let m = moves[3]
        var t = 0.0
        while t <= m.time + 0.17 { XCTAssertTrue(scorer.ingest(PoseFrame(time: t, joints: tl.frame(at: t).joints)).allSatisfy { $0.moveIndex < 3 }); t += 1.0 / 60 }
        let e = scorer.ingest(PoseFrame(time: m.time + 0.19, joints: tl.frame(at: m.time + 0.19).joints))
        XCTAssertEqual(e.map(\.moveIndex), [3])
    }

    func testAspectConvertedLiveIsAllPerfect() {
        // Live poses normalised to a 9:19.5 screen with the default config.
        let s = playThrough(config: ScoringConfig()) { f in
            var j: [Joint: JointPoint] = [:]
            for (k, p) in f.joints { j[k] = JointPoint(x: (p.x - 0.5) * (9.0 / 16.0) / (9.0 / 19.5) + 0.5, y: p.y, confidence: p.confidence) }
            return PoseFrame(time: f.time, joints: j)
        }
        XCTAssertEqual(s.perfect, s.events.count)
    }

    func testArmsAtSidesIsMostlyMiss() {
        let s = playThrough { f in PoseFrame(time: f.time, joints: Synth.joints(.atSides)) }
        XCTAssertGreaterThanOrEqual(Double(s.miss) / Double(s.events.count), 0.7, "\(s.perfect)/\(s.good)/\(s.miss)")
        XCTAssertEqual(s.perfect, 0)
    }

    func testMirroredScoresClearlyWorse() {
        let orig = playThrough()
        let mirr = playThrough { Synth.mirrored($0) }
        let mean = { (s: ScoreSummary) in s.events.map(\.accuracy).reduce(0, +) / Double(s.events.count) }
        XCTAssertLessThan(mean(mirr), mean(orig) - 0.3, "mirrored mean \(mean(mirr))")
        XCTAssertLessThan(mirr.total, orig.total / 3)
    }

    func testMissingWristsDoNotCrashAndAreNotPunished() {
        // All wrists gone: forearms are skipped, the rest still matches.
        let none = playThrough { f in var f = f; f.joints[.leftWrist] = nil; f.joints[.rightWrist] = nil; return f }
        XCTAssertEqual(none.perfect, none.events.count)
        // Wrists flickering in and out (long gaps, beyond the hold) still all Perfect.
        let flicker = playThrough { f in
            var f = f
            if Int(f.time * 3) % 2 == 0 { f.joints[.rightWrist] = nil }
            if Int(f.time * 5) % 3 == 0 { f.joints[.leftWrist]?.confidence = 0.05 }
            return f
        }
        XCTAssertEqual(flicker.perfect, flicker.events.count)
        // Reference with wrists missing everywhere and live with no body at all: no crash, all Miss.
        var tl = Synth.timeline()
        for i in tl.frames.indices { tl.frames[i].joints[.leftWrist] = nil }
        let scorer = DanceScorer(timeline: tl, moves: MoveFinder.moves(in: tl), config: Synth.selfConfig())
        _ = Synth.play(scorer, until: tl.duration) { PoseFrame(time: $0, joints: [:]) }
        XCTAssertNil(scorer.liveAccuracy)
        let s = scorer.finish()
        XCTAssertEqual(s.miss, s.events.count)
        XCTAssertEqual(s.total, 0)
        XCTAssertTrue(s.events.allSatisfy { $0.accuracy == 0 })
    }

    func testComboAndPoints() {
        // A still reference; moves at 1...8 s. Plan: P P P P P G P M.
        let a = Synth.poses[0]
        let frames = (0..<300).map { PoseFrame(time: Double($0) / 30, joints: Synth.joints(a)) }
        let tl = PoseTimeline(duration: 10, frameRate: 30, aspect: Synth.aspect, frames: frames)
        var good = a; good.lf += 40; good.rf += 40; good.ru += 30
        let goodFrame = PoseFrame(time: 0, joints: Synth.joints(good))
        let goodAcc = PoseMatch.accuracy(reference: frames[0], live: goodFrame, referenceAspect: Synth.aspect, liveAspect: Synth.aspect)!
        XCTAssert(goodAcc >= ScoringConfig().goodAt && goodAcc < ScoringConfig().perfectAt, "good pose accuracy \(goodAcc)")

        let plan: [Rating] = [.perfect, .perfect, .perfect, .perfect, .perfect, .good, .perfect, .miss]
        let moves = plan.indices.map { Move(index: $0, time: Double($0 + 1)) }
        let config = Synth.selfConfig()
        let scorer = DanceScorer(timeline: tl, moves: moves, config: config)
        _ = Synth.play(scorer, until: 9.5) { t in
            let k = Int((t - config.latency).rounded()) - 1
            let r = (0..<plan.count).contains(k) ? plan[k] : .miss
            switch r {
            case .perfect: return PoseFrame(time: t, joints: Synth.joints(a))
            case .good: return PoseFrame(time: t, joints: Synth.joints(good))
            case .miss: return PoseFrame(time: t, joints: Synth.joints(.atSides))
            }
        }
        let s = scorer.finish()
        XCTAssertEqual(s.events.map(\.rating), plan)
        XCTAssertEqual(s.events.map(\.combo), [1, 2, 3, 4, 5, 6, 7, 0])
        XCTAssertEqual(s.events.map(\.points), [300, 300, 300, 600, 600, 100, 600, 0])
        XCTAssertEqual(s.total, 2800)
        XCTAssertEqual(s.events.last!.total, 2800)
        XCTAssertEqual(s.longestCombo, 7)
        XCTAssertEqual(s.perfect, 6); XCTAssertEqual(s.good, 1); XCTAssertEqual(s.miss, 1)
        XCTAssertEqual(s.worstMove?.rating, .miss)
        XCTAssertEqual(s.bestMove?.rating, .perfect)
        // finish is idempotent and later ingests are ignored.
        XCTAssertEqual(scorer.finish(), s)
        XCTAssertTrue(scorer.ingest(PoseFrame(time: 20, joints: Synth.joints(a))).isEmpty)
    }

    func testLiveAccuracy() {
        let tl = Synth.timeline()
        let scorer = DanceScorer(timeline: tl, moves: [], config: Synth.selfConfig())
        XCTAssertNil(scorer.liveAccuracy)
        _ = scorer.ingest(PoseFrame(time: 3.08, joints: tl.frame(at: 3.0).joints))
        XCTAssertEqual(scorer.liveAccuracy!, 1, accuracy: 1e-6)
        _ = scorer.ingest(PoseFrame(time: 3.2, joints: Synth.joints(.atSides)))
        XCTAssertLessThan(scorer.liveAccuracy!, 0.5)
    }
}

final class PoseFitterTests: XCTestCase {
    let ra = 9.0 / 16.0, la = 9.0 / 19.5

    func transformed(_ f: PoseFrame, _ fit: PoseFit) -> PoseFrame {
        PoseFrame(time: f.time, joints: f.joints.mapValues { fit.apply($0) })
    }

    func testMapsScaledAndShiftedCopyBack() {
        let r = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[4]))
        let s = 0.7
        let truth = PoseFit(scaleX: s * ra / la, scaleY: s, offsetX: 0.12, offsetY: 0.2)
        let live = transformed(r, truth)
        let fit = PoseFitter.fit(reference: r, live: live, previous: nil, referenceAspect: ra, liveAspect: la)!
        XCTAssertEqual(fit.scaleX, truth.scaleX, accuracy: 1e-9)
        XCTAssertEqual(fit.scaleY, truth.scaleY, accuracy: 1e-9)
        XCTAssertEqual(fit.offsetX, truth.offsetX, accuracy: 1e-9)
        XCTAssertEqual(fit.offsetY, truth.offsetY, accuracy: 1e-9)
        XCTAssertEqual(fit.scaleY / fit.scaleX, la / ra, accuracy: 1e-9)
        for (j, p) in r.joints {
            let q = fit.apply(p)
            XCTAssertEqual(q.x, live.joints[j]!.x, accuracy: 1e-9); XCTAssertEqual(q.y, live.joints[j]!.y, accuracy: 1e-9)
        }
    }

    func testSmoothingConvergesAndFallbacks() {
        let r = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[0]))
        let truth = PoseFit(scaleX: 1.2 * ra / la, scaleY: 1.2, offsetX: -0.1, offsetY: 0.05)
        let live = transformed(r, truth)
        var fit: PoseFit? = .identity
        fit = PoseFitter.fit(reference: r, live: live, previous: fit, referenceAspect: ra, liveAspect: la)
        XCTAssertNotEqual(fit!.scaleY, 1.2, accuracy: 0.05, "one step only moves part way")
        for _ in 0..<60 { fit = PoseFitter.fit(reference: r, live: live, previous: fit, referenceAspect: ra, liveAspect: la) }
        XCTAssertEqual(fit!.scaleY, 1.2, accuracy: 1e-3)
        XCTAssertEqual(fit!.offsetX, -0.1, accuracy: 1e-3)

        // Neck/nose fallback when shoulders are missing.
        var noShoulders = live.joints; noShoulders[.leftShoulder] = nil; noShoulders[.rightShoulder] = nil
        let nf = PoseFitter.fit(reference: r, live: PoseFrame(time: 0, joints: noShoulders), previous: nil, referenceAspect: ra, liveAspect: la)!
        XCTAssertEqual(nf.scaleY, 1.2, accuracy: 1e-6)
        XCTAssertEqual(nf.offsetY, 0.05, accuracy: 1e-6)

        // Nothing to measure: previous comes back unchanged.
        let empty = PoseFrame(time: 0, joints: [:])
        XCTAssertNil(PoseFitter.fit(reference: r, live: empty, previous: nil))
        XCTAssertEqual(PoseFitter.fit(reference: r, live: empty, previous: truth), truth)
    }
}
