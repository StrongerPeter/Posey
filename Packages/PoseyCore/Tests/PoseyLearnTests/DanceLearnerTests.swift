// PoseyLearn: owned by the Learn lane.
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import PoseyCore
import UniformTypeIdentifiers
import XCTest
@testable import PoseyLearn

final class DanceLearnerTests: XCTestCase {
    static let demo = URL(fileURLWithPath: NSHomeDirectory() + "/Developer/Codex/posey/Samples/demo-dance.mp4")
    static let outDir = URL(fileURLWithPath: NSHomeDirectory() + "/Developer/Codex/posey/Spike/out")
    /// Optional rotated copy (made with ffmpeg -display_rotation 90 -c copy). Set POSEY_ROTATED_CLIP to test it.
    static let rotated = ProcessInfo.processInfo.environment["POSEY_ROTATED_CLIP"].map { URL(fileURLWithPath: $0) }

    func testOrientationMapping() {
        XCTAssertEqual(DanceLearner.orientation(for: .identity), .up)
        XCTAssertEqual(DanceLearner.orientation(for: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)), .right)
        XCTAssertEqual(DanceLearner.orientation(for: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1920)), .left)
        XCTAssertEqual(DanceLearner.orientation(for: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1920, ty: 1080)), .down)
    }

    func testMaskCleanerThresholdAndBlend() {
        var cleaner = MaskCleaner(width: 2, height: 1)
        let faint = Self.grayImage([60, 255], width: 2, height: 1)  // 0.24 alpha -> 0; full -> 255
        let first = [UInt8](cleaner.clean(faint, hasBody: true))
        XCTAssertEqual(first[0], 0)
        XCTAssertGreaterThan(first[1], 160)  // 65% of 255 blended with an empty previous
        XCTAssertLessThan(first[1], 170)
        let second = [UInt8](cleaner.clean(faint, hasBody: true))
        XCTAssertGreaterThan(second[1], 215)
        XCTAssertEqual([UInt8](cleaner.clean(faint, hasBody: false)), [0, 0])
    }

    func testLearnDemoClip() async throws {
        guard FileManager.default.fileExists(atPath: Self.demo.path) else { throw XCTSkip("demo clip missing") }
        await DanceLearner.warmUp()
        let start = Date()
        let calls = Counter()
        let dance = try await DanceLearner().learn(videoURL: Self.demo) { _ in calls.bump() }
        let seconds = Date().timeIntervalSince(start)
        let tl = dance.timeline
        print(String(format: "LEARN demo: %d frames in %.2f s (%.1f ms/frame), %d progress calls, aspect %.4f, fps %.2f, duration %.2f",
                     tl.frames.count, seconds, seconds * 1000 / Double(tl.frames.count), calls.value, tl.aspect, tl.frameRate, tl.duration))

        XCTAssertEqual(tl.frames.count, 450, accuracy: 3)
        XCTAssertEqual(tl.aspect, 720.0 / 1280.0, accuracy: 0.001)
        XCTAssertEqual(tl.frameRate, 30, accuracy: 0.1)
        XCTAssertEqual(tl.duration, 15, accuracy: 0.1)
        XCTAssertEqual(zip(tl.frames, tl.frames.dropFirst()).filter { $0.time >= $1.time }.count, 0, "times sorted")
        XCTAssertLessThan(seconds, 20)
        XCTAssertLessThan(calls.value, 120)

        let core = Array(tl.frames[1...431])
        let withBody = core.filter { !$0.joints.isEmpty }
        XCTAssertGreaterThanOrEqual(Double(withBody.count) / Double(core.count), 0.95)
        let shoulders = withBody.filter { $0.seen(.leftShoulder) != nil && $0.seen(.rightShoulder) != nil }
        XCTAssertGreaterThanOrEqual(Double(shoulders.count) / Double(withBody.count), 0.90)
        let topDown = shoulders.filter { f in
            guard let n = f.seen(.nose) else { return false }
            return n.y < f.seen(.leftShoulder)!.y && n.y < f.seen(.rightShoulder)!.y
        }
        XCTAssertGreaterThanOrEqual(Double(topDown.count) / Double(shoulders.count), 0.9, "nose above shoulders (y down)")

        let sil = try XCTUnwrap(dance.silhouette)
        print("LEARN mask size \(sil.width)x\(sil.height)")
        XCTAssertEqual(sil.frames.count, tl.frames.count)
        XCTAssertEqual(sil.width, 192); XCTAssertEqual(sil.height, 256)
        XCTAssertTrue(sil.frames.allSatisfy { $0.count == sil.width * sil.height })
        let bodyless = tl.frames.indices.filter { tl.frames[$0].joints.isEmpty }
        print("LEARN frames with no body: \(bodyless)")
        XCTAssertFalse(bodyless.isEmpty, "the clip's tail has no body")
        XCTAssertTrue(bodyless.allSatisfy { i in sil.frames[i].allSatisfy { $0 == 0 } }, "no body -> empty mask")

        let (hits, total) = Self.jointsOnMask(dance)
        print(String(format: "LEARN alignment: %d of %d body frames have nose+shoulders on the mask (%.1f%%)", hits, total, 100 * Double(hits) / Double(total)))
        XCTAssertGreaterThanOrEqual(Double(hits) / Double(total), 0.85)

        try Self.dump(dance, picks: [30, 90, 150, 210, 270, 330, 390, 425], to: Self.outDir.appendingPathComponent("learn-check.jpg"))

        // Cache round trip: same frames and masks, fast.
        let t0 = Date()
        let cached = try XCTUnwrap(DanceLearner().cached(for: Self.demo))
        print(String(format: "LEARN cache read %.0f ms", Date().timeIntervalSince(t0) * 1000))
        XCTAssertEqual(cached.timeline.frames, tl.frames)
        XCTAssertEqual(cached.timeline.aspect, tl.aspect)
        XCTAssertEqual(cached.silhouette?.frames, sil.frames)
        XCTAssertEqual(cached.silhouette?.width, sil.width)
        XCTAssertEqual(cached.silhouette?.frameRate, sil.frameRate)
    }

    func testOnFrameReports() async throws {
        guard FileManager.default.fileExists(atPath: Self.demo.path) else { throw XCTSkip("demo clip missing") }
        await DanceLearner.warmUp()
        for silhouette in [false, true] {
            var t0 = Date()
            _ = try await DanceLearner().learn(videoURL: Self.demo, silhouette: silhouette) { _ in }
            let plain = Date().timeIntervalSince(t0)
            let box = FrameBox()
            t0 = Date()
            let dance = try await DanceLearner().learn(videoURL: Self.demo, silhouette: silhouette, progress: { _ in }) { box.add($0) }
            let watched = Date().timeIntervalSince(t0)
            let frames = box.frames
            print(String(format: "LEARN onFrame silhouette=%@: %d reports, %.2f s with vs %.2f s without (%+.1f%%), image %dx%d",
                         "\(silhouette)", frames.count, watched, plain, 100 * (watched / plain - 1),
                         frames.first?.image?.width ?? 0, frames.first?.image?.height ?? 0))
            XCTAssertLessThan(watched, plain * 1.15 + 0.3)
            XCTAssertGreaterThanOrEqual(frames.count, Int(watched * 6))
            XCTAssertLessThanOrEqual(frames.count, Int(watched * 13) + 2)
            XCTAssertEqual(frames.last?.index, dance.timeline.frames.count - 1, "last frame always reported")
            XCTAssertEqual(frames.first?.count ?? 0, 450, accuracy: 3)
            XCTAssertEqual(frames.map(\.index), frames.map(\.index).sorted())
            for f in frames {
                let img = try XCTUnwrap(f.image)
                XCTAssertGreaterThan(img.height, img.width, "upright portrait")
                XCTAssertEqual(max(img.width, img.height), 320, accuracy: 2)
                XCTAssertEqual(f.pose, dance.timeline.frames[f.index])
            }
            let withNose = frames.filter { $0.pose.seen(.nose) != nil && $0.pose.seen(.leftShoulder) != nil }
            XCTAssertGreaterThan(withNose.count, frames.count / 2)
            XCTAssertTrue(withNose.allSatisfy { $0.pose.seen(.nose)!.y < $0.pose.seen(.leftShoulder)!.y })
            if silhouette, let f = frames.first(where: { $0.index >= 150 }) { try Self.writeJPEG(f.image!, "learn-onframe.jpg") }
        }
    }

    func testPoseOnlyCacheEntry() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("posey-cache-\(UUID().uuidString).bin")
        try Data((0..<200_000).map { _ in UInt8.random(in: 0...255) }).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let tl = PoseTimeline(duration: 1, frameRate: 30, aspect: 0.5625,
                              frames: [PoseFrame(time: 0, joints: [.nose: JointPoint(x: 0.5, y: 0.2, confidence: 0.9)]), PoseFrame(time: 1.0 / 30, joints: [:])])
        LearnCache.store(LearnedDance(videoURL: file, timeline: tl, silhouette: nil))
        let back = try XCTUnwrap(DanceLearner().cached(for: file))
        XCTAssertEqual(back.timeline.frames, tl.frames)
        XCTAssertNil(back.silhouette)
        XCTAssertEqual(back.videoURL, file)
    }

    func testCacheMissForUnknownFile() {
        XCTAssertNil(DanceLearner().cached(for: URL(fileURLWithPath: "/nonexistent/clip.mp4")))
    }

    func testCancellation() async throws {
        guard FileManager.default.fileExists(atPath: Self.demo.path) else { throw XCTSkip("demo clip missing") }
        let task = Task { try await DanceLearner().learn(videoURL: Self.demo) { _ in } }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        do { _ = try await task.value; XCTFail("expected cancellation") } catch is CancellationError {}
    }

    func testLearnRotatedClip() async throws {
        guard let url = Self.rotated, FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("no rotated clip") }
        let rotated = try await DanceLearner().learn(videoURL: url) { _ in }
        print(String(format: "LEARN rotated: %d frames, aspect %.4f, mask %dx%d", rotated.timeline.frames.count,
                     rotated.timeline.aspect, rotated.silhouette!.width, rotated.silhouette!.height))
        XCTAssertEqual(rotated.timeline.aspect, 1280.0 / 720.0, accuracy: 0.001)
        let (hits, total) = Self.jointsOnMask(rotated)
        print("LEARN rotated alignment: \(hits) of \(total)")
        XCTAssertGreaterThanOrEqual(Double(hits) / Double(total), 0.85)
        // Plays rotated 90 deg counter-clockwise: the head is to the LEFT of the shoulders on screen.
        let sideways = rotated.timeline.frames.filter { f in
            guard let n = f.seen(.nose), let l = f.seen(.leftShoulder), let r = f.seen(.rightShoulder) else { return false }
            return n.x < l.x && n.x < r.x
        }.count
        let seen = rotated.timeline.frames.filter { $0.seen(.nose) != nil && $0.seen(.leftShoulder) != nil && $0.seen(.rightShoulder) != nil }.count
        print("LEARN rotated: nose left of shoulders in \(sideways) of \(seen)")
        XCTAssertGreaterThan(Double(sideways) / Double(max(1, seen)), 0.8)
        try Self.dump(rotated, picks: [30, 150, 270, 390], to: Self.outDir.appendingPathComponent("learn-check-rotated.jpg"))
    }

    // MARK: Helpers

    final class FrameBox: @unchecked Sendable {
        private let lock = NSLock(); private var list: [LearnFrame] = []
        func add(_ f: LearnFrame) { lock.lock(); list.append(f); lock.unlock() }
        var frames: [LearnFrame] { lock.lock(); defer { lock.unlock() }; return list }
    }

    static func writeJPEG(_ image: CGImage, _ name: String) throws {
        let url = outDir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0
        func bump() { lock.lock(); n += 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return n }
    }

    static func maskValue(_ sil: SilhouetteMasks, _ i: Int, _ p: JointPoint) -> UInt8 {
        let x = min(sil.width - 1, max(0, Int(p.x * Double(sil.width))))
        let y = min(sil.height - 1, max(0, Int(p.y * Double(sil.height))))
        return sil.frames[i][y * sil.width + x]
    }

    /// Frames with a body where the nose and both shoulders (when seen) all land on mask pixels above 128.
    static func jointsOnMask(_ dance: LearnedDance) -> (Int, Int) {
        let sil = dance.silhouette!
        var hits = 0, total = 0
        for (i, f) in dance.timeline.frames.enumerated() {
            let pts = [Joint.nose, .leftShoulder, .rightShoulder].compactMap { f.seen($0) }
            guard !pts.isEmpty else { continue }
            total += 1
            if pts.allSatisfy({ maskValue(sil, i, $0) > 128 }) { hits += 1 }
        }
        return (hits, total)
    }

    static func grayImage(_ bytes: [UInt8], width: Int, height: Int) -> CGImage {
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    /// A strip of frames: the upright video frame dimmed, the cleaned mask in pink, joints on top (green = seen).
    static func dump(_ dance: LearnedDance, picks: [Int], to url: URL) throws {
        let sil = dance.silhouette!
        let tl = dance.timeline
        let cellH = 480, cellW = Int((Double(cellH) * tl.aspect).rounded())
        let ctx = CGContext(data: nil, width: cellW * picks.count, height: cellH, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 0.08, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: cellH))

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: dance.videoURL))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero; generator.requestedTimeToleranceAfter = .zero

        for (k, i) in picks.enumerated() where i < tl.frames.count {
            let cell = CGRect(x: k * cellW, y: 0, width: cellW, height: cellH)
            if let frame = try? generator.copyCGImage(at: CMTime(seconds: tl.frames[i].time, preferredTimescale: 600), actualTime: nil) {
                ctx.setAlpha(0.45); ctx.draw(frame, in: cell); ctx.setAlpha(1)
            }
            // Mask rows run from the top; CGImage rows do too, so it draws upright.
            let mask = grayImage([UInt8](sil.frames[i]), width: sil.width, height: sil.height)
            ctx.saveGState()
            ctx.clip(to: cell, mask: mask)
            ctx.setFillColor(CGColor(red: 0.95, green: 0.27, blue: 0.5, alpha: 0.75)); ctx.fill(cell)
            ctx.restoreGState()
            for (_, p) in tl.frames[i].joints {
                // Contract y is top-down; CG is bottom-up.
                let pt = CGPoint(x: cell.minX + p.x * Double(cellW), y: Double(cellH) * (1 - p.y))
                let c: CGColor = p.confidence >= 0.3 ? CGColor(red: 0.1, green: 0.95, blue: 0.3, alpha: 1) : CGColor(red: 1, green: 0.85, blue: 0, alpha: 0.8)
                ctx.setFillColor(c); ctx.fillEllipse(in: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10))
            }
            if let n = tl.frames[i].seen(.nose) { // nose ringed in white so up/down is unmistakable
                let pt = CGPoint(x: cell.minX + n.x * Double(cellW), y: Double(cellH) * (1 - n.y))
                ctx.setStrokeColor(CGColor(gray: 1, alpha: 1)); ctx.setLineWidth(2)
                ctx.strokeEllipse(in: CGRect(x: pt.x - 9, y: pt.y - 9, width: 18, height: 18))
            }
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        print("LEARN wrote \(url.path)")
    }
}
