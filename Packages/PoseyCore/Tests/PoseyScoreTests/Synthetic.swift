import Foundation
@testable import PoseyScore

/// An upper-body figure built in true proportions (units of frame height), stored normalised for `aspect`.
/// Left joints sit on the screen's right (selfie view). Angles in degrees, screen space (0 = right, 90 = down).
struct ArmPose {
    var lu: Double, lf: Double, ru: Double, rf: Double, tilt: Double
    static func lerp(_ a: ArmPose, _ b: ArmPose, _ t: Double) -> ArmPose {
        func m(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return ArmPose(lu: m(a.lu, b.lu), lf: m(a.lf, b.lf), ru: m(a.ru, b.ru), rf: m(a.rf, b.rf), tilt: m(a.tilt, b.tilt))
    }
    static let atSides = ArmPose(lu: 90, lf: 90, ru: 90, rf: 90, tilt: 0)
}

enum Synth {
    static let aspect = 9.0 / 16.0

    static let poses: [ArmPose] = [
        .init(lu: 0, lf: 0, ru: -90, rf: -90, tilt: 0),
        .init(lu: -45, lf: -90, ru: 180, rf: 180, tilt: 5),
        .init(lu: -90, lf: -90, ru: 135, rf: 90, tilt: -5),
        .init(lu: 45, lf: -45, ru: -135, rf: -135, tilt: 0),
        .init(lu: 0, lf: -90, ru: 180, rf: -90, tilt: 8),
        .init(lu: -60, lf: -120, ru: 200, rf: 150, tilt: -8),
        .init(lu: 30, lf: 90, ru: -100, rf: -60, tilt: 0),
        .init(lu: -120, lf: -150, ru: 160, rf: 220, tilt: 4),
        .init(lu: 0, lf: 60, ru: -45, rf: -45, tilt: -4),
        .init(lu: -30, lf: 30, ru: 210, rf: 150, tilt: 6),
        .init(lu: 60, lf: -30, ru: -150, rf: -100, tilt: 0),
        .init(lu: -90, lf: 0, ru: 180, rf: -90, tilt: -6),
        .init(lu: 20, lf: -70, ru: -110, rf: -170, tilt: 3),
    ]

    static func joints(_ p: ArmPose, aspect: Double = aspect, cx: Double = 0.5, top: Double = 0.33, size: Double = 1) -> [Joint: JointPoint] {
        func dir(_ deg: Double) -> (Double, Double) { (cos(deg * .pi / 180), sin(deg * .pi / 180)) }
        let c = cx * aspect // true x of centre
        let neck = (c, top * 1.0)
        let ls = (c + 0.09 * size, top + 0.01 * size), rs = (c - 0.09 * size, top + 0.01 * size)
        func add(_ a: (Double, Double), _ deg: Double, _ len: Double) -> (Double, Double) {
            let d = dir(deg); return (a.0 + d.0 * len * size, a.1 + d.1 * len * size)
        }
        let le = add(ls, p.lu, 0.13), lw = add(le, p.lf, 0.12)
        let re = add(rs, p.ru, 0.13), rw = add(re, p.rf, 0.12)
        let nose = add(neck, -90 + p.tilt, 0.08)
        func jp(_ t: (Double, Double)) -> JointPoint { JointPoint(x: t.0 / aspect, y: t.1, confidence: 0.9) }
        return [.neck: jp(neck), .nose: jp(nose), .leftShoulder: jp(ls), .rightShoulder: jp(rs),
                .leftElbow: jp(le), .rightElbow: jp(re), .leftWrist: jp(lw), .rightWrist: jp(rw)]
    }

    /// Holds each pose 0.35 s, then moves to the next over 0.4 s. First hold runs to 0.8 s. About 10 s at 30 fps.
    static func pose(at t: Double) -> ArmPose {
        let first = 0.8, step = 0.75, hold = 0.35
        if t < first { return poses[0] }
        let k = Int((t - first) / step)
        if k >= poses.count - 1 { return poses[poses.count - 1] }
        let local = t - first - Double(k) * step
        // Arrive at pose k+1 at the start of its hold: move during the first 0.4 s of the step, then hold.
        let move = step - hold
        if local >= move { return poses[k + 1] }
        let u = local / move
        return ArmPose.lerp(poses[k], poses[k + 1], u * u * (3 - 2 * u))
    }

    static func timeline(duration: Double = 10.2) -> PoseTimeline {
        let fps = 30.0
        let frames = (0..<Int(duration * fps)).map { i -> PoseFrame in
            let t = Double(i) / fps
            return PoseFrame(time: t, joints: joints(pose(at: t)))
        }
        return PoseTimeline(duration: duration, frameRate: fps, aspect: aspect, frames: frames)
    }

    /// Plays live frames at `fps`, each made by `make(songTime)`.
    static func play(_ scorer: DanceScorer, until end: Double, fps: Double = 30, make: (Double) -> PoseFrame) -> [ScoreEvent] {
        var events: [ScoreEvent] = []
        var t = 0.013
        while t < end { events += scorer.ingest(make(t)); t += 1 / fps }
        return events
    }

    static func mirrored(_ f: PoseFrame) -> PoseFrame {
        func swap(_ j: Joint) -> Joint {
            let r = j.rawValue
            if r.hasPrefix("left") { return Joint(rawValue: "right" + r.dropFirst(4))! }
            if r.hasPrefix("right") { return Joint(rawValue: "left" + r.dropFirst(5))! }
            return j
        }
        var out: [Joint: JointPoint] = [:]
        for (j, p) in f.joints { out[swap(j)] = JointPoint(x: 1 - p.x, y: p.y, confidence: p.confidence) }
        return PoseFrame(time: f.time, joints: out)
    }

    static func selfConfig() -> ScoringConfig {
        var c = ScoringConfig(); c.liveAspect = aspect; return c
    }
}
