#if canImport(UIKit)
import Foundation
import PoseyCore

/// Sample poses and data for previews and for driving screens before real data exists.
/// Poses are in a 9:16 portrait frame, full body, centred.
public enum PoseySamples {
    /// Base, arms out, hip, win, squat, point, hair, lean.
    public static let poses: [PoseFrame] = {
        let named = ["base", "out", "hip", "win", "squat", "point", "hair", "lean"]
        return named.enumerated().map { i, name in frame(sketch(name), time: Double(i) * 0.76) }
    }()

    /// The same poses seen from the waist up: no hips, knees or ankles, and lower confidence on the torso's end.
    public static let waistUpPoses: [PoseFrame] = poses.map { pose in
        var p = pose
        for j in [Joint.root, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle] { p.joints[j] = nil }
        return p
    }

    public static let summary: ScoreSummary = {
        let pattern: [Rating] = [.perfect, .perfect, .good, .perfect, .perfect, .perfect, .miss, .perfect, .perfect, .good,
                                 .perfect, .perfect, .perfect, .perfect, .perfect, .perfect, .perfect, .perfect, .good, .miss,
                                 .perfect, .good, .perfect, .perfect, .good, .perfect, .miss, .perfect]
        let accuracy: [Rating: Double] = [.perfect: 0.94, .good: 0.74, .miss: 0.31]
        var events: [ScoreEvent] = []
        var combo = 0, total = 0, longest = 0
        for (i, r) in pattern.enumerated() {
            combo = r == .miss ? 0 : combo + 1
            longest = max(longest, combo)
            let points = r == .perfect ? 300 * (1 + combo / 8) : r == .good ? 150 : 0
            total += points
            events.append(ScoreEvent(moveIndex: i, time: Double(i) * 0.76 + 1, rating: r,
                                     accuracy: accuracy[r]! - Double(i % 3) * 0.01, points: points, combo: combo, total: total))
        }
        let best = events.max { $0.accuracy < $1.accuracy }
        let worst = events.min { $0.accuracy < $1.accuracy }
        return ScoreSummary(total: total,
                            perfect: pattern.filter { $0 == .perfect }.count,
                            good: pattern.filter { $0 == .good }.count,
                            miss: pattern.filter { $0 == .miss }.count,
                            longestCombo: longest, bestMove: best, worstMove: worst, events: events)
    }()

    /// Friends' photos are app-bundle images "friend-1" to "friend-4". With the sample summary (7,950) you come 2nd.
    public static let board: [BoardRow] = [
        BoardRow(id: "maya", name: "Maya", score: 12_860, isYou: false, imageName: "friend-1"),
        BoardRow(id: "sadie", name: "Sadie", score: 7_420, isYou: false, imageName: "friend-2"),
        BoardRow(id: "you", name: "You", score: summary.total, isYou: true),
        BoardRow(id: "lena", name: "Lena", score: 6_150, isYou: false, imageName: "friend-3"),
        BoardRow(id: "ana", name: "Ana", score: 4_380, isYou: false, imageName: "friend-4"),
    ]

    /// A pose between two others, for animating samples.
    public static func blend(_ a: PoseFrame, _ b: PoseFrame, _ t: Double) -> PoseFrame {
        var out: [Joint: JointPoint] = [:]
        for (joint, pa) in a.joints {
            guard let pb = b.joints[joint] else { continue }
            out[joint] = JointPoint(x: pa.x + (pb.x - pa.x) * t, y: pa.y + (pb.y - pa.y) * t, confidence: min(pa.confidence, pb.confidence))
        }
        return PoseFrame(time: a.time + (b.time - a.time) * t, joints: out)
    }

    // MARK: - Sketches (a 200-wide drawing, feet at 250)

    private static let base: [String: (Double, Double)] = [
        "head": (100, 48), "neck": (100, 72), "lSh": (80, 80), "rSh": (120, 80), "lEl": (74, 115), "rEl": (126, 115),
        "lHa": (72, 148), "rHa": (128, 148), "pelvis": (100, 150), "lHip": (88, 152), "rHip": (112, 152),
        "lKn": (86, 200), "rKn": (114, 200), "lFt": (84, 250), "rFt": (116, 250),
    ]

    private static func sketch(_ name: String) -> [String: (Double, Double)] {
        let over: [String: (Double, Double)]
        switch name {
        case "out": over = ["lEl": (56, 82), "lHa": (30, 84), "rEl": (144, 82), "rHa": (170, 84)]
        case "hip": over = ["head": (97, 48), "rEl": (144, 112), "rHa": (117, 142), "pelvis": (104, 150), "lHip": (92, 152),
                            "rHip": (116, 152), "rKn": (122, 200), "rFt": (128, 250)]
        case "win": over = ["lEl": (62, 58), "lHa": (56, 26), "rEl": (138, 58), "rHa": (144, 26), "lKn": (82, 200),
                            "rKn": (118, 200), "lFt": (76, 250), "rFt": (124, 250)]
        case "hair": over = ["head": (104, 50), "neck": (102, 73), "rEl": (142, 58), "rHa": (116, 38), "lHa": (75, 146),
                             "lKn": (92, 200), "lFt": (96, 250)]
        case "point": over = ["rEl": (146, 66), "rHa": (172, 44), "lEl": (66, 112), "lHa": (86, 140), "lKn": (80, 200), "lFt": (72, 250)]
        case "squat": over = ["head": (100, 68), "neck": (100, 92), "lSh": (80, 100), "rSh": (120, 100), "lEl": (62, 120),
                              "rEl": (138, 120), "lHa": (76, 142), "rHa": (124, 142), "pelvis": (100, 170), "lHip": (88, 172),
                              "rHip": (112, 172), "lKn": (66, 205), "rKn": (134, 205), "lFt": (72, 250), "rFt": (128, 250)]
        case "lean": over = ["head": (82, 54), "neck": (88, 76), "lSh": (70, 86), "rSh": (108, 80), "lEl": (54, 108),
                             "lHa": (42, 126), "rEl": (130, 100), "rHa": (150, 80), "lKn": (94, 200), "rKn": (122, 198),
                             "lFt": (92, 250), "rFt": (110, 250)]
        default: over = [:]
        }
        return base.merging(over) { _, new in new }
    }

    private static let names: [String: Joint] = [
        "head": .nose, "neck": .neck, "lSh": .leftShoulder, "rSh": .rightShoulder, "lEl": .leftElbow, "rEl": .rightElbow,
        "lHa": .leftWrist, "rHa": .rightWrist, "pelvis": .root, "lHip": .leftHip, "rHip": .rightHip,
        "lKn": .leftKnee, "rKn": .rightKnee, "lFt": .leftAnkle, "rFt": .rightAnkle,
    ]

    private static func frame(_ sketch: [String: (Double, Double)], time: Double) -> PoseFrame {
        // Figure about 62% of the frame's height, centred, in a 9:16 frame.
        let u = 0.62 / 222.0
        var joints: [Joint: JointPoint] = [:]
        for (key, xy) in sketch {
            guard let joint = names[key] else { continue }
            joints[joint] = JointPoint(x: 0.5 + (xy.0 - 100) * u / 0.5625, y: 0.19 + (xy.1 - 28) * u, confidence: 0.9)
        }
        return PoseFrame(time: time, joints: joints)
    }
}
#endif
