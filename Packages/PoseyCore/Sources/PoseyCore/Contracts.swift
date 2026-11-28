import Foundation

// The shapes every part of Posey shares. Owned by the orchestrator: lanes read this file, they do not edit it.
//
// SPACE RULE (the one thing every lane must get right)
// Every PoseFrame is in "as shown on screen" space:
//   x and y are normalised 0...1, origin TOP-LEFT, y grows DOWNWARD, in the upright image as the viewer sees it.
//   The reference video is used exactly as it plays (the demo clip is already selfie-mirrored; do not flip it).
//   The live front camera is shown mirrored, so its poses must be reported in that mirrored, as-shown space.
// Joint names are Vision's names for the image it analysed. The live lane must end up with the same naming
// the reference gets, which means: analyse the image as shown (mirrored), or analyse unmirrored and then
// flip x AND swap left/right names. With that rule, scoring compares same-named joints and the person
// copies the silhouette like a mirror.

public enum Joint: String, CaseIterable, Codable, Sendable, Hashable {
    case nose, neck
    case leftShoulder, rightShoulder
    case leftElbow, rightElbow
    case leftWrist, rightWrist
    case root
    case leftHip, rightHip
    case leftKnee, rightKnee
    case leftAnkle, rightAnkle
}

public struct JointPoint: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    /// 0...1 from Vision. Below `PoseFrame.minConfidence` a joint is treated as not seen.
    public var confidence: Double
    public init(x: Double, y: Double, confidence: Double) {
        self.x = x; self.y = y; self.confidence = confidence
    }
}

public struct PoseFrame: Codable, Sendable, Equatable {
    public static let minConfidence = 0.3

    /// Seconds. For the reference: time in the video. For live frames: the song time the frame was captured at.
    public var time: Double
    public var joints: [Joint: JointPoint]

    public init(time: Double, joints: [Joint: JointPoint]) {
        self.time = time; self.joints = joints
    }

    /// The joint if it was seen with enough confidence.
    public func seen(_ joint: Joint) -> JointPoint? {
        guard let p = joints[joint], p.confidence >= PoseFrame.minConfidence else { return nil }
        return p
    }
}

public struct PoseTimeline: Codable, Sendable {
    public var duration: Double
    public var frameRate: Double
    /// Width divided by height of the upright video, e.g. 0.5625 for 720x1280.
    public var aspect: Double
    /// Sorted by time. A frame with no body has an empty `joints`.
    public var frames: [PoseFrame]

    public init(duration: Double, frameRate: Double, aspect: Double, frames: [PoseFrame]) {
        self.duration = duration; self.frameRate = frameRate; self.aspect = aspect; self.frames = frames
    }

    /// The pose at any time, blended between the two nearest frames. Joints missing from either neighbour are dropped.
    public func frame(at time: Double) -> PoseFrame {
        guard let first = frames.first, let last = frames.last else { return PoseFrame(time: time, joints: [:]) }
        if time <= first.time { return PoseFrame(time: time, joints: first.joints) }
        if time >= last.time { return PoseFrame(time: time, joints: last.joints) }
        var lo = 0, hi = frames.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if frames[mid].time <= time { lo = mid } else { hi = mid }
        }
        let a = frames[lo], b = frames[hi]
        let span = b.time - a.time
        let t = span > 0 ? (time - a.time) / span : 0
        var out: [Joint: JointPoint] = [:]
        for (joint, pa) in a.joints {
            guard let pb = b.joints[joint] else { continue }
            out[joint] = JointPoint(x: pa.x + (pb.x - pa.x) * t, y: pa.y + (pb.y - pa.y) * t, confidence: min(pa.confidence, pb.confidence))
        }
        return PoseFrame(time: time, joints: out)
    }
}

/// One scored moment of the dance.
public struct Move: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public var index: Int
    public var time: Double
    public init(index: Int, time: Double) { self.index = index; self.time = time }
}

public enum Rating: String, Codable, Sendable, CaseIterable {
    case perfect, good, miss
}

/// A body part the scorer compares, so the screen can show which part was off.
public enum Limb: String, Codable, Sendable, CaseIterable, Hashable {
    case leftUpperArm, leftForearm, rightUpperArm, rightForearm, shoulders, head
}

public struct ScoreEvent: Codable, Sendable, Equatable {
    public var moveIndex: Int
    public var time: Double
    public var rating: Rating
    /// 0...1 match between the person and the silhouette at this move.
    public var accuracy: Double
    /// Points this move added, combo multiplier included.
    public var points: Int
    /// Combo after this move.
    public var combo: Int
    /// Running total after this move.
    public var total: Int
    /// The limbs that were clearly off at this move (empty on a clean Perfect, and when nothing could be judged).
    public var weakLimbs: [Limb]
    public init(moveIndex: Int, time: Double, rating: Rating, accuracy: Double, points: Int, combo: Int, total: Int, weakLimbs: [Limb] = []) {
        self.moveIndex = moveIndex; self.time = time; self.rating = rating; self.accuracy = accuracy
        self.points = points; self.combo = combo; self.total = total; self.weakLimbs = weakLimbs
    }
}

public struct ScoreSummary: Codable, Sendable, Equatable {
    public var total: Int
    public var perfect: Int
    public var good: Int
    public var miss: Int
    public var longestCombo: Int
    public var bestMove: ScoreEvent?
    public var worstMove: ScoreEvent?
    public var events: [ScoreEvent]
    public init(total: Int, perfect: Int, good: Int, miss: Int, longestCombo: Int, bestMove: ScoreEvent?, worstMove: ScoreEvent?, events: [ScoreEvent]) {
        self.total = total; self.perfect = perfect; self.good = good; self.miss = miss
        self.longestCombo = longestCombo; self.bestMove = bestMove; self.worstMove = worstMove; self.events = events
    }
}

/// The dancer's cut-out, one small mask per video frame. Each frame is `width * height` bytes, row by row from the
/// TOP, one byte per pixel: 255 = dancer, 0 = background. A mask covers the WHOLE video frame (stretch it over the
/// frame's rectangle; it is not the frame's aspect).
public struct SilhouetteMasks: Sendable {
    public var width: Int
    public var height: Int
    public var frameRate: Double
    public var frames: [Data]
    public init(width: Int, height: Int, frameRate: Double, frames: [Data]) {
        self.width = width; self.height = height; self.frameRate = frameRate; self.frames = frames
    }
    public func index(at time: Double) -> Int? {
        guard !frames.isEmpty else { return nil }
        return min(frames.count - 1, max(0, Int((time * frameRate).rounded())))
    }
}

/// What the Learn lane hands back for one video.
public struct LearnedDance: Sendable {
    public var videoURL: URL
    public var timeline: PoseTimeline
    public var silhouette: SilhouetteMasks?
    public init(videoURL: URL, timeline: PoseTimeline, silhouette: SilhouetteMasks?) {
        self.videoURL = videoURL; self.timeline = timeline; self.silhouette = silhouette
    }
}

/// Where to draw the reference (its poses and its silhouette mask) so it sits on the live person.
/// A reference point (x, y) lands at (x * scaleX + offsetX, y * scaleY + offsetY), all normalised to the SCREEN.
/// The two scales differ because the video (e.g. 9:16) and the screen (e.g. 9:19.5) have different shapes:
/// for an undistorted figure, scaleY / scaleX = screenAspect / videoAspect (aspect = width / height).
public struct PoseFit: Sendable, Equatable {
    public var scaleX: Double
    public var scaleY: Double
    public var offsetX: Double
    public var offsetY: Double
    public init(scaleX: Double, scaleY: Double, offsetX: Double, offsetY: Double) {
        self.scaleX = scaleX; self.scaleY = scaleY; self.offsetX = offsetX; self.offsetY = offsetY
    }
    public static let identity = PoseFit(scaleX: 1, scaleY: 1, offsetX: 0, offsetY: 0)
    public func apply(_ p: JointPoint) -> JointPoint {
        JointPoint(x: p.x * scaleX + offsetX, y: p.y * scaleY + offsetY, confidence: p.confidence)
    }
}
