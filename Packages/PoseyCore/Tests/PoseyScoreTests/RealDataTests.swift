import XCTest
@testable import PoseyScore

/// Runs on the Vision spike's real joint data from the demo clip, if present.
/// Override the path with POSEY_TIMELINE_JSON.
final class RealDataTests: XCTestCase {
    static var path: String {
        ProcessInfo.processInfo.environment["POSEY_TIMELINE_JSON"]
            ?? (NSHomeDirectory() + "/Developer/Codex/posey/Spike/out/timeline.json")
    }

    /// The spike's format: {fps, width, height, frames: [{t, joints: {name: {x, y, c}}}]}, origin LOWER-left.
    static func loadTimeline() throws -> PoseTimeline {
        guard let data = FileManager.default.contents(atPath: path) else { throw XCTSkip("no real timeline at \(path)") }
        let obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        let fps = (obj["fps"] as? NSNumber)?.doubleValue ?? 30
        let w = (obj["width"] as? NSNumber)?.doubleValue ?? 720, h = (obj["height"] as? NSNumber)?.doubleValue ?? 1280
        let raw = obj["frames"] as! [[String: Any]]
        var frames: [PoseFrame] = []
        for f in raw {
            let t = (f["t"] as? NSNumber)?.doubleValue ?? Double(frames.count) / fps
            var joints: [Joint: JointPoint] = [:]
            for (name, v) in (f["joints"] as? [String: [String: Any]]) ?? [:] {
                guard let j = Joint(rawValue: name),
                      let x = (v["x"] as? NSNumber)?.doubleValue, let y = (v["y"] as? NSNumber)?.doubleValue else { continue }
                let c = (v["c"] as? NSNumber)?.doubleValue ?? 0
                joints[j] = JointPoint(x: x, y: 1 - y, confidence: c) // flip to top-left origin
            }
            frames.append(PoseFrame(time: t, joints: joints))
        }
        frames.sort { $0.time < $1.time }
        return PoseTimeline(duration: (frames.last?.time ?? 0) + 1 / fps, frameRate: fps, aspect: w / h, frames: frames)
    }

    func playReal(_ tl: PoseTimeline, _ moves: [Move], delay: Double = 0, live: (PoseFrame) -> PoseFrame = { $0 }) -> ScoreSummary {
        var config = ScoringConfig(); config.liveAspect = tl.aspect
        let scorer = DanceScorer(timeline: tl, moves: moves, config: config)
        // Feed the raw frames (not blended) as the live camera would, delayed.
        for f in tl.frames {
            var l = live(f); l.time = f.time + delay
            _ = scorer.ingest(l)
        }
        return scorer.finish()
    }

    func testRealClip() throws {
        let tl = try Self.loadTimeline()
        let moves = MoveFinder.moves(in: tl)
        let gaps = zip(moves, moves.dropFirst()).map { $1.time - $0.time }
        let lastBody = tl.frames.last(where: { PoseMatch.isScorable($0) })!.time

        let selfPlay = playReal(tl, moves)
        let late = playReal(tl, moves, delay: 0.15)
        let tooLate = playReal(tl, moves, delay: 0.30)
        let mirrored = playReal(tl, moves) { Synth.mirrored($0) }
        // The first pose with at least three arm limbs seen, held still for the whole song.
        let armLimbs: [Segment] = [.leftUpperArm, .rightUpperArm, .leftForearm, .rightForearm]
        let still = tl.frames.first(where: { f in armLimbs.filter { f.ends($0) != nil }.count >= 3 })!
        let frozen = playReal(tl, moves) { PoseFrame(time: $0.time, joints: still.joints) }
        let sides = playReal(tl, moves) { f in
            // Arms hanging down, from this frame's own shoulders.
            var j = f.joints
            for (s, e, w) in [(Joint.leftShoulder, Joint.leftElbow, Joint.leftWrist), (.rightShoulder, .rightElbow, .rightWrist)] {
                guard let sp = f.joints[s] else { continue }
                j[e] = JointPoint(x: sp.x, y: sp.y + 0.15, confidence: 0.9)
                j[w] = JointPoint(x: sp.x, y: sp.y + 0.28, confidence: 0.9)
            }
            return PoseFrame(time: f.time, joints: j)
        }
        // Wrong-move check: each move's reference pose scored against every other move's.
        let held = PoseHold.fill(tl)
        let refs = moves.map { held.frame(at: $0.time) }
        var pairs = 0, wrongPerfect = 0
        for i in refs.indices { for j in refs.indices where i != j {
            guard let a = PoseMatch.accuracy(reference: refs[i], live: refs[j], referenceAspect: tl.aspect, liveAspect: tl.aspect) else { continue }
            pairs += 1; if a >= ScoringConfig().perfectAt { wrongPerfect += 1 }
        } }
        let wrongRate = pairs > 0 ? Double(wrongPerfect) / Double(pairs) : 0
        let restAccs = refs.map { PoseMatch.accuracy(reference: $0, live: MoveFinder.restPose(like: $0), referenceAspect: tl.aspect, liveAspect: tl.aspect) ?? -1 }

        func line(_ name: String, _ s: ScoreSummary) -> String {
            let mean = s.events.isEmpty ? 0 : s.events.map(\.accuracy).reduce(0, +) / Double(s.events.count)
            return "\(name): P\(s.perfect) G\(s.good) M\(s.miss) total \(s.total) longest \(s.longestCombo) meanAcc \(String(format: "%.2f", mean))"
        }
        print("""
        REAL DATA: \(tl.frames.count) frames, aspect \(String(format: "%.4f", tl.aspect)), last scorable body at \(String(format: "%.2f", lastBody)) s
        moves: \(moves.count), first \(String(format: "%.2f", moves.first?.time ?? -1)) s, last \(String(format: "%.2f", moves.last?.time ?? -1)) s, gaps min \(String(format: "%.2f", gaps.min() ?? 0)) max \(String(format: "%.2f", gaps.max() ?? 0))
        times: \(moves.map { String(format: "%.2f", $0.time) }.joined(separator: " "))
        \(line("self-play", selfPlay))
        \(line("self-play 150 ms late", late))
        \(line("self-play 300 ms late", tooLate))
        \(line("mirrored", mirrored))
        \(line("frozen first pose (t=\(String(format: "%.2f", still.time)))", frozen))
        \(line("arms at sides", sides))
        wrong-move Perfect: \(String(format: "%.1f", wrongRate * 100))% of \(pairs) pairs
        rest accuracy per move: \(restAccs.map { String(format: "%.2f", $0) }.joined(separator: " "))
        """)

        let n = moves.count
        XCTAssertGreaterThanOrEqual(n, 14)
        XCTAssertLessThanOrEqual(n, 32)
        XCTAssertTrue(moves.allSatisfy { $0.time >= 0.5 && $0.time <= lastBody })
        XCTAssertTrue(gaps.allSatisfy { $0 >= 0.45 - 1e-9 && $0 <= MoveFinder.restGap + 0.05 })
        XCTAssertEqual(selfPlay.perfect, n)
        XCTAssertEqual(late.perfect, n)
        XCTAssertLessThan(tooLate.perfect, n)
        XCTAssertLessThanOrEqual(sides.perfect, 3)
        XCTAssertGreaterThanOrEqual(Double(sides.miss) / Double(n), 0.6)
        XCTAssertLessThanOrEqual(frozen.perfect, 4)
        XCTAssertLessThan(wrongRate, 0.15)
        XCTAssertLessThan(mirrored.total, selfPlay.total / 2)
    }
}
