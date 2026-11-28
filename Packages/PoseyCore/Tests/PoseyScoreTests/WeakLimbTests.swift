import XCTest
@testable import PoseyScore

final class WeakLimbTests: XCTestCase {
    let a = Synth.aspect

    /// Rotates the right wrist 90 degrees about the right elbow, in true proportions.
    func bendRightForearm(_ f: PoseFrame) -> PoseFrame {
        var f = f
        guard let e = f.joints[.rightElbow], let w = f.joints[.rightWrist] else { return f }
        let dx = (w.x - e.x) * a, dy = w.y - e.y
        f.joints[.rightWrist] = JointPoint(x: e.x + (-dy) / a, y: e.y + dx, confidence: w.confidence)
        return f
    }

    func play(_ scorer: DanceScorer, _ tl: PoseTimeline, live: (PoseFrame) -> PoseFrame = { $0 }) -> ScoreSummary {
        _ = Synth.play(scorer, until: tl.duration) { t in var f = live(tl.frame(at: t)); f.time = t; return f }
        return scorer.finish()
    }

    func testLimbsUseTheSameMathsAsAccuracy() {
        let r = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[3]))
        let l = PoseFrame(time: 0, joints: Synth.joints(Synth.poses[7]))
        let limbs = PoseMatch.limbs(reference: r, live: l, referenceAspect: a, liveAspect: a)
        XCTAssertEqual(Set(limbs.keys), Set(Limb.allCases))
        let weights: [Limb: Double] = [.leftUpperArm: 2, .leftForearm: 2, .rightUpperArm: 2, .rightForearm: 2, .shoulders: 1, .head: 1]
        let mean = limbs.map { $0.value * weights[$0.key]! }.reduce(0, +) / 10
        XCTAssertEqual(mean, PoseMatch.accuracy(reference: r, live: l, referenceAspect: a, liveAspect: a)!, accuracy: 1e-12)
        var noWrist = l; noWrist.joints[.leftWrist] = nil
        XCTAssertNil(PoseMatch.limbs(reference: r, live: noWrist, referenceAspect: a, liveAspect: a)[.leftForearm])
    }

    func testSelfPlayHasNoWeakLimbs() {
        let tl = Synth.timeline()
        let scorer = DanceScorer(timeline: tl, moves: MoveFinder.moves(in: tl), config: Synth.selfConfig())
        let s = play(scorer, tl)
        XCTAssertFalse(s.events.isEmpty)
        XCTAssertTrue(s.events.allSatisfy { $0.weakLimbs.isEmpty })
        XCTAssertEqual(scorer.liveLimbs.count, 6)
    }

    func testWrongRightForearmIsNamedFirst() {
        let tl = Synth.timeline()
        let scorer = DanceScorer(timeline: tl, moves: MoveFinder.moves(in: tl), config: Synth.selfConfig())
        let s = play(scorer, tl, live: bendRightForearm)
        XCTAssertFalse(s.events.isEmpty)
        for e in s.events { XCTAssertEqual(e.weakLimbs.first, .rightForearm, "move \(e.moveIndex)"); XCTAssertLessThanOrEqual(e.weakLimbs.count, 2) }
        XCTAssertTrue(s.events.allSatisfy { $0.rating != .miss }) // one limb of weight 2 in 10 wrong: accuracy 0.80
        XCTAssertLessThan(scorer.liveLimbs[.rightForearm]!, 0.6)
        XCTAssertEqual(scorer.liveLimbs[.leftForearm]!, 1, accuracy: 1e-9)
    }

    func testUnjudgedMissPointsAtTheReferenceArms() {
        let tl = Synth.timeline()
        let scorer = DanceScorer(timeline: tl, moves: MoveFinder.moves(in: tl), config: Synth.selfConfig())
        let s = play(scorer, tl) { PoseFrame(time: $0.time, joints: [:]) }
        XCTAssertTrue(s.events.allSatisfy { $0.rating == .miss && $0.weakLimbs == [.leftUpperArm, .leftForearm] })
        XCTAssertTrue(scorer.liveLimbs.isEmpty)
    }

    func testResetThenReplayMatchesAFreshScorer() {
        let tl = Synth.timeline()
        let moves = MoveFinder.moves(in: tl)
        let fresh = play(DanceScorer(timeline: tl, moves: moves, config: Synth.selfConfig()), tl, live: bendRightForearm)
        let scorer = DanceScorer(timeline: tl, moves: moves, config: Synth.selfConfig())
        _ = play(scorer, tl) // a perfect first pass
        scorer.reset()
        XCTAssertEqual(scorer.summary.events.count, 0)
        XCTAssertNil(scorer.liveAccuracy)
        XCTAssertEqual(scorer.currentCombo, 0)
        XCTAssertEqual(play(scorer, tl, live: bendRightForearm), fresh)
        // Time jumping back without reset() does not crash and keeps scoring.
        let jumper = DanceScorer(timeline: tl, moves: moves, config: Synth.selfConfig())
        _ = Synth.play(jumper, until: 5) { t in var f = tl.frame(at: t); f.time = t; return f }
        _ = Synth.play(jumper, until: tl.duration) { t in var f = tl.frame(at: t); f.time = t; return f }
        XCTAssertEqual(jumper.finish().events.count, moves.count)
    }
}
