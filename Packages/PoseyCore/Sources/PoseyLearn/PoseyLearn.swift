// PoseyLearn: owned by the Learn lane.
// Turns a saved dance video into a pose timeline and one silhouette mask per frame.
import AVFoundation
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import PoseyCore
import Vision

public enum LearnError: Error { case noVideoTrack, cannotRead, noBodyFound }

/// What the learner is looking at right now, for the learning screen.
public struct LearnFrame: @unchecked Sendable {
    /// Frame number, from 0.
    public let index: Int
    /// Estimated total frames (duration x frame rate, rounded).
    public let count: Int
    /// The frame's pose exactly as stored in the timeline (top-left origin, upright).
    public let pose: PoseFrame
    /// A small upright copy of the video frame (longest side about 320 px), matching `pose`.
    public let image: CGImage?
}

public final class DanceLearner {
    /// Size of each silhouette mask is the Vision mask divided by this (384x512 -> 192x256).
    static let maskDownscale = 2
    /// Soft threshold on the mask alpha: below `lo` is background, above `hi` is dancer.
    static let thresholdLo = 0.3, thresholdHi = 0.6
    /// Share of the current frame when blending with the previous cleaned mask.
    static let blendCurrent = 0.65
    /// Fewer than this share of frames with a body throws `noBodyFound`.
    static let minBodyShare = 0.10

    public init() {}

    // MARK: Learn

    /// Reads the whole video once. `progress` is called with 0...1 (on any thread; at most about 20 times a second).
    /// `silhouette: false` skips segmentation.
    /// `onFrame`, when set, is called at most about 12 times a second (wall clock) and always for the last frame,
    /// on whatever thread is running. Thumbnails are only made for the frames reported.
    public func learn(videoURL: URL, silhouette: Bool = true, progress: @escaping @Sendable (Double) -> Void,
                      onFrame: (@Sendable (LearnFrame) -> Void)? = nil) async throws -> LearnedDance {
        let asset = AVURLAsset(url: videoURL)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw LearnError.noVideoTrack }
        let naturalSize = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let nominalFPS = Double(try await track.load(.nominalFrameRate))
        let duration = try await asset.load(.duration).seconds

        let orientation = Self.orientation(for: transform)
        let upright = naturalSize.applying(transform)
        let uprightW = abs(upright.width), uprightH = abs(upright.height)
        guard uprightW > 0, uprightH > 0 else { throw LearnError.cannotRead }
        let aspect = Double(uprightW / uprightH)

        let reader: AVAssetReader
        do { reader = try AVAssetReader(asset: asset) } catch { throw LearnError.cannotRead }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw LearnError.cannotRead }
        reader.add(output)
        guard reader.startReading() else { throw LearnError.cannotRead }
        defer { if reader.status == .reading { reader.cancelReading() } }

        let poseRequest = DetectHumanBodyPoseRequest()
        let segRequest = GeneratePersonSegmentationRequest()
        segRequest.qualityLevel = .balanced

        var frames: [PoseFrame] = []
        var masks: [Data] = []
        var cleaner: MaskCleaner? = nil
        var maskW = 0, maskH = 0
        var bodies = 0
        var lastProgress = 0.0
        let expected = max(1.0, duration * (nominalFPS > 0 ? nominalFPS : 30))
        let estimatedCount = Int(expected.rounded())
        var lastReport = -Double.infinity
        var lastReportedIndex = -1
        var lastPixelBuffer: CVPixelBuffer? = nil
        func report(_ index: Int, _ buffer: CVPixelBuffer) {
            guard let onFrame else { return }
            lastReport = CFAbsoluteTimeGetCurrent(); lastReportedIndex = index
            onFrame(LearnFrame(index: index, count: max(estimatedCount, index + 1), pose: frames[index],
                               image: Self.thumbnail(buffer, orientation: orientation)))
        }
        progress(0)

        do {
        while let sample = output.copyNextSampleBuffer() {
            if Task.isCancelled { reader.cancelReading(); throw CancellationError() }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds

            // Pose and segmentation run side by side on the same buffer (Vision uses different engines for each).
            async let segMask: PixelBufferObservation? = silhouette
                ? try segRequest.perform(on: pixelBuffer, orientation: orientation) : nil
            let observations = try await poseRequest.perform(on: pixelBuffer, orientation: orientation)
            var joints: [PoseyCore.Joint: JointPoint] = [:]
            if let body = observations.max(by: { $0.confidence < $1.confidence }) {
                for (joint, name) in Self.jointMap {
                    guard let j = body.joint(for: name) else { continue }
                    // Vision: origin lower-left, y up. Contract: origin top-left, y down.
                    joints[joint] = JointPoint(x: Double(j.location.x), y: 1 - Double(j.location.y), confidence: Double(j.confidence))
                }
            }
            let hasBody = !joints.isEmpty
            if hasBody { bodies += 1 }
            frames.append(PoseFrame(time: time, joints: joints))

            if let mask = try await segMask {
                if cleaner == nil {
                    maskW = max(1, Int(mask.size.width) / Self.maskDownscale)
                    maskH = max(1, Int(mask.size.height) / Self.maskDownscale)
                    cleaner = MaskCleaner(width: maskW, height: maskH)
                }
                masks.append(try cleaner!.clean(mask, hasBody: hasBody))
            }

            if onFrame != nil {
                lastPixelBuffer = pixelBuffer
                if CFAbsoluteTimeGetCurrent() - lastReport >= 1.0 / 12 { report(frames.count - 1, pixelBuffer) }
            }

            let p = min(1, Double(frames.count) / expected)
            if p - lastProgress >= 0.01 { lastProgress = p; progress(p) }
        }
        } catch {
            // Vision reports a cancelled task as its own requestCancelled error; surface it as CancellationError.
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
        if Task.isCancelled { throw CancellationError() }
        if let lastPixelBuffer, lastReportedIndex != frames.count - 1 { report(frames.count - 1, lastPixelBuffer) }
        guard reader.status == .completed, !frames.isEmpty else { throw LearnError.cannotRead }
        if Double(bodies) < Self.minBodyShare * Double(frames.count) { throw LearnError.noBodyFound }
        progress(1)

        let frameRate = nominalFPS > 0 ? nominalFPS : Double(frames.count) / max(duration, 0.001)
        let timeline = PoseTimeline(duration: duration, frameRate: frameRate, aspect: aspect, frames: frames)
        let sil = silhouette ? SilhouetteMasks(width: maskW, height: maskH, frameRate: frameRate, frames: masks) : nil
        let dance = LearnedDance(videoURL: videoURL, timeline: timeline, silhouette: sil)
        LearnCache.store(dance)
        return dance
    }

    // MARK: Thumbnails

    static let ciContext = CIContext(options: [.cacheIntermediates: false])
    static let thumbnailSide: CGFloat = 320

    /// A small upright copy of a video frame, oriented the same way Vision analysed it.
    static func thumbnail(_ buffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) -> CGImage? {
        let image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
        let extent = image.extent
        let scale = thumbnailSide / max(extent.width, extent.height)
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return ciContext.createCGImage(small, from: small.extent.integral)
    }

    // MARK: Cache

    /// A dance learned earlier from the same video file (same size and same first/last 64 KB), read from Caches.
    /// Its silhouette is nil if the video was only ever learned with `silhouette: false`. Synchronous and fast (tens of ms for a 15 s clip). Nil if never learned or unreadable.
    public func cached(for videoURL: URL) -> LearnedDance? { LearnCache.load(videoURL) }

    // MARK: Warm-up

    /// Runs both requests once on a tiny blank buffer so the first real frame is not slow. Safe to call at app launch.
    public static func warmUp() async {
        var buffer: CVPixelBuffer?
        let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        CVPixelBufferCreate(kCFAllocatorDefault, 256, 256, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer)
        guard let buffer else { return }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            memset(base, 0, CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer))
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        _ = try? await DetectHumanBodyPoseRequest().perform(on: buffer, orientation: .up)
        let seg = GeneratePersonSegmentationRequest()
        seg.qualityLevel = .balanced
        _ = try? await seg.perform(on: buffer, orientation: .up)
    }

    // MARK: Orientation

    /// The EXIF-style orientation that makes Vision analyse the track as it plays (upright).
    /// Vision then reports points and masks in that upright image.
    static func orientation(for t: CGAffineTransform) -> CGImagePropertyOrientation {
        // Only the rotation/flip part matters; round to -1/0/1.
        func r(_ v: CGFloat) -> Int { v > 0.5 ? 1 : (v < -0.5 ? -1 : 0) }
        switch (r(t.a), r(t.b), r(t.c), r(t.d)) {
        case (1, 0, 0, 1): return .up
        case (0, 1, -1, 0): return .right          // stored landscape, plays rotated 90 deg clockwise (iPhone portrait)
        case (0, -1, 1, 0): return .left           // rotated 90 deg counter-clockwise
        case (-1, 0, 0, -1): return .down          // 180
        case (-1, 0, 0, 1): return .upMirrored
        case (1, 0, 0, -1): return .downMirrored
        case (0, 1, 1, 0): return .leftMirrored    // transpose
        case (0, -1, -1, 0): return .rightMirrored // anti-transpose
        default: return .up
        }
    }

    static let jointMap: [(PoseyCore.Joint, HumanBodyPoseObservation.JointName)] = [
        (.nose, .nose), (.neck, .neck),
        (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder),
        (.leftElbow, .leftElbow), (.rightElbow, .rightElbow),
        (.leftWrist, .leftWrist), (.rightWrist, .rightWrist),
        (.root, .root),
        (.leftHip, .leftHip), (.rightHip, .rightHip),
        (.leftKnee, .leftKnee), (.rightKnee, .rightKnee),
        (.leftAnkle, .leftAnkle), (.rightAnkle, .rightAnkle),
    ]
}

// MARK: Mask cleaning

/// Downscales a Vision mask into 8-bit rows from the top, applies a soft threshold and blends with the previous mask.
struct MaskCleaner {
    let width: Int, height: Int
    private var scratch: [UInt8]
    private var previous: [UInt8]
    private let curve: [UInt8]
    private let context: CGContext

    init(width: Int, height: Int) {
        self.width = width; self.height = height
        scratch = [UInt8](repeating: 0, count: width * height)
        previous = [UInt8](repeating: 0, count: width * height)
        let lo = DanceLearner.thresholdLo, hi = DanceLearner.thresholdHi
        curve = (0..<256).map { i in
            let t = min(1, max(0, (Double(i) / 255 - lo) / (hi - lo)))
            return UInt8((t * t * (3 - 2 * t) * 255).rounded())
        }
        // Owns its memory; row 0 of a CG bitmap context is the TOP of the drawn image.
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.interpolationQuality = .medium
    }

    /// Fast path: reads Vision's 8-bit mask bytes directly (`.cgImage` costs about 11 ms a frame; this about 0.3 ms).
    mutating func clean(_ mask: PixelBufferObservation, hasBody: Bool) throws -> Data {
        guard hasBody else { return empty() }
        let sw = Int(mask.size.width), sh = Int(mask.size.height)
        // The raw path needs one byte per pixel with rows packed at the width (true for Vision's 384x512 and
        // 512x384 masks, checked against .cgImage); anything else goes through CoreGraphics.
        guard mask.pixelFormat == kCVPixelFormatType_OneComponent8, sw % 64 == 0, sw >= width, sh >= height else {
            return clean(try mask.cgImage, hasBody: true)
        }
        let w = width, h = height
        mask.withUnsafePointer { raw in
            let src = raw.assumingMemoryBound(to: UInt8.self)
            let dst = context.data!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<h {
                let y0 = y * sh / h, y1 = min(sh - 1, y0 + 1)
                for x in 0..<w {
                    let x0 = x * sw / w, x1 = min(sw - 1, x0 + 1)
                    let s = Int(src[y0 * sw + x0]) + Int(src[y0 * sw + x1]) + Int(src[y1 * sw + x0]) + Int(src[y1 * sw + x1])
                    dst[y * w + x] = UInt8(truncatingIfNeeded: (s + 2) >> 2)
                }
            }
        }
        return finish()
    }

    mutating func clean(_ mask: CGImage, hasBody: Bool) -> Data {
        guard hasBody else { return empty() }
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
        return finish()
    }

    private mutating func empty() -> Data {
        for i in 0..<previous.count { previous[i] = 0 }
        return Data(count: width * height)
    }

    /// Soft threshold + blend of the downscaled mask sitting in `context`.
    private mutating func finish() -> Data {
        let n = width * height
        let src = context.data!.assumingMemoryBound(to: UInt8.self)
        let a = UInt32((DanceLearner.blendCurrent * 256).rounded()), b = 256 - a
        curve.withUnsafeBufferPointer { lut in
            previous.withUnsafeBufferPointer { prev in
                scratch.withUnsafeMutableBufferPointer { out in
                    for i in 0..<n {
                        let v = (UInt32(lut[Int(src[i])]) * a + UInt32(prev[i]) * b + 128) >> 8
                        out[i] = UInt8(truncatingIfNeeded: min(255, v))
                    }
                }
            }
        }
        swap(&scratch, &previous)
        return Data(previous)
    }
}
