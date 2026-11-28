// Posey Vision spike: pose + person segmentation on every frame of a clip.
// Build: swiftc -O spike.swift -o spike   Run: ./spike <video> <outDir>
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision
import VideoToolbox

let args = CommandLine.arguments
let videoURL = URL(fileURLWithPath: args.count > 1 ? args[1] : "../Samples/demo-dance.mp4")
let outDir = URL(fileURLWithPath: args.count > 2 ? args[2] : "out")
let fm = FileManager.default

let jointNames: [HumanBodyPoseObservation.JointName] = [
    .nose, .leftEye, .rightEye, .leftEar, .rightEar, .neck,
    .leftShoulder, .rightShoulder, .leftElbow, .rightElbow, .leftWrist, .rightWrist,
    .root, .leftHip, .rightHip, .leftKnee, .rightKnee, .leftAnkle, .rightAnkle,
]
// (a, b, side) side: 0 centre, 1 subject-left, 2 subject-right
let bones: [(HumanBodyPoseObservation.JointName, HumanBodyPoseObservation.JointName, Int)] = [
    (.neck, .nose, 0), (.nose, .leftEye, 1), (.nose, .rightEye, 2), (.leftEye, .leftEar, 1), (.rightEye, .rightEar, 2),
    (.neck, .leftShoulder, 1), (.neck, .rightShoulder, 2),
    (.leftShoulder, .leftElbow, 1), (.leftElbow, .leftWrist, 1),
    (.rightShoulder, .rightElbow, 2), (.rightElbow, .rightWrist, 2),
    (.neck, .root, 0), (.root, .leftHip, 1), (.root, .rightHip, 2),
    (.leftHip, .leftKnee, 1), (.leftKnee, .leftAnkle, 1), (.rightHip, .rightKnee, 2), (.rightKnee, .rightAnkle, 2),
]

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

func writeJPEG(_ image: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
    CGImageDestinationFinalize(dest)
}

func rgbContext(_ w: Int, _ h: Int) -> CGContext {
    CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

/// Draws a mask CGImage scaled to w x h into an 8-bit gray buffer (row 0 = top).
func maskBytes(_ mask: CGImage, _ w: Int, _ h: Int) -> [UInt8] {
    var buf = [UInt8](repeating: 0, count: w * h)
    buf.withUnsafeMutableBytes { raw in
        let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(mask, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return buf
}

struct JointOut: Codable { let x: Double; let y: Double; let c: Double }
struct FrameOut: Codable {
    let i: Int; let t: Double; let bodies: Int
    let poseMs: Double; let segBalancedMs: Double; let segAccurateMs: Double
    let maskAreaBalanced: Double; let maskIoUPrevBalanced: Double
    let maskAreaAccurate: Double; let maskIoUPrevAccurate: Double
    let joints: [String: JointOut]
}
struct Timeline: Codable {
    let video: String; let width: Int; let height: Int; let fps: Double
    let coordinateNote: String
    let maskSizeBalanced: [Int]; let maskSizeAccurate: [Int]
    let frames: [FrameOut]
}

@main struct Spike {
    static func main() async throws {
        for sub in ["frames_overlay", "frames_sil_balanced", "frames_sil_accurate"] {
            try? fm.removeItem(at: outDir.appendingPathComponent(sub))
            try fm.createDirectory(at: outDir.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        let asset = AVURLAsset(url: videoURL)
        let track = try await asset.loadTracks(withMediaType: .video).first!
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let fps = Double(try await track.load(.nominalFrameRate))
        print("naturalSize \(size) fps \(fps) preferredTransform \(transform) identity=\(transform.isIdentity)")

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        reader.startReading()

        let W = Int(size.width), H = Int(size.height)
        let poseReq = DetectHumanBodyPoseRequest()
        // Stateful: one instance per quality, reused across frames (temporal smoothing).
        let segBal = GeneratePersonSegmentationRequest()
        segBal.qualityLevel = .balanced
        let segAcc = GeneratePersonSegmentationRequest()
        segAcc.qualityLevel = .accurate

        var frames: [FrameOut] = []
        var prevBal: [UInt8]? = nil, prevAcc: [UInt8]? = nil
        var maskSizeBal = [0, 0], maskSizeAcc = [0, 0]
        var idx = 0
        let pink = CGColor(red: 0xF2 / 255.0, green: 0x45 / 255.0, blue: 0x7F / 255.0, alpha: 1)
        let dark = CGColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1)

        func iou(_ a: [UInt8], _ b: [UInt8]) -> Double {
            var inter = 0, uni = 0
            for k in 0..<a.count { let x = a[k] > 127, y = b[k] > 127; if x && y { inter += 1 }; if x || y { uni += 1 } }
            return uni == 0 ? 1 : Double(inter) / Double(uni)
        }
        func area(_ a: [UInt8]) -> Double { Double(a.reduce(0) { $0 + ($1 > 127 ? 1 : 0) }) / Double(a.count) }

        func silhouette(_ mask: CGImage, to url: URL) {
            let ctx = rgbContext(W, H)
            ctx.setFillColor(dark); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: 0, width: W, height: H), mask: mask) // soft mask, scaled
            ctx.setFillColor(pink.copy(alpha: 0.7)!); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            ctx.restoreGState()
            writeJPEG(ctx.makeImage()!, to: url)
        }

        while let sample = output.copyNextSampleBuffer() {
            guard let pb = CMSampleBufferGetImageBuffer(sample) else { continue }
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds

            var t0 = now()
            let poses = try await poseReq.perform(on: pb, orientation: .up)
            let poseMs = (now() - t0) * 1000
            t0 = now()
            let bal = try await segBal.perform(on: pb, orientation: .up)
            let balMs = (now() - t0) * 1000
            t0 = now()
            let acc = try await segAcc.perform(on: pb, orientation: .up)
            let accMs = (now() - t0) * 1000

            let balImg = try bal.cgImage, accImg = try acc.cgImage
            maskSizeBal = [balImg.width, balImg.height]; maskSizeAcc = [accImg.width, accImg.height]
            let mb = maskBytes(balImg, W / 4, H / 4), ma = maskBytes(accImg, W / 4, H / 4)
            let iouB = prevBal.map { iou($0, mb) } ?? 1, iouA = prevAcc.map { iou($0, ma) } ?? 1
            prevBal = mb; prevAcc = ma

            // Best body = highest observation confidence
            let body = poses.max(by: { $0.confidence < $1.confidence })
            var joints: [String: JointOut] = [:]
            if let body {
                for n in jointNames {
                    if let j = body.joint(for: n) {
                        joints[n.rawValue] = JointOut(x: Double(j.location.x), y: Double(j.location.y), c: Double(j.confidence))
                    }
                }
            }
            frames.append(FrameOut(i: idx, t: t, bodies: poses.count, poseMs: poseMs, segBalancedMs: balMs, segAccurateMs: accMs,
                                   maskAreaBalanced: area(mb), maskIoUPrevBalanced: iouB,
                                   maskAreaAccurate: area(ma), maskIoUPrevAccurate: iouA, joints: joints))

            // Overlay frame
            var cg: CGImage?
            VTCreateCGImageFromCVPixelBuffer(pb, options: nil, imageOut: &cg)
            let ctx = rgbContext(W, H)
            ctx.draw(cg!, in: CGRect(x: 0, y: 0, width: W, height: H))
            // CGContext origin is lower-left, same as Vision normalized points.
            func P(_ n: HumanBodyPoseObservation.JointName) -> (CGPoint, Double)? {
                guard let j = joints[n.rawValue] else { return nil }
                return (CGPoint(x: j.x * Double(W), y: j.y * Double(H)), j.c)
            }
            ctx.setLineCap(.round)
            for (a, b, side) in bones {
                guard let pa = P(a), let pb2 = P(b), pa.1 > 0.05, pb2.1 > 0.05 else { continue }
                let col: CGColor = side == 1 ? CGColor(red: 0.2, green: 0.6, blue: 1, alpha: 0.9)
                    : side == 2 ? CGColor(red: 1, green: 0.55, blue: 0.1, alpha: 0.9) : CGColor(gray: 1, alpha: 0.8)
                ctx.setStrokeColor(col); ctx.setLineWidth(6)
                ctx.move(to: pa.0); ctx.addLine(to: pb2.0); ctx.strokePath()
            }
            for n in jointNames {
                guard let p = P(n) else { continue }
                let c = p.1
                let col = c >= 0.6 ? CGColor(red: 0.1, green: 0.9, blue: 0.2, alpha: 1)
                    : c >= 0.3 ? CGColor(red: 1, green: 0.85, blue: 0, alpha: 1) : CGColor(red: 1, green: 0.1, blue: 0.1, alpha: 1)
                let r: CGFloat = 11
                ctx.setFillColor(col); ctx.fillEllipse(in: CGRect(x: p.0.x - r, y: p.0.y - r, width: 2 * r, height: 2 * r))
                ctx.setStrokeColor(CGColor(gray: 0, alpha: 1)); ctx.setLineWidth(2)
                ctx.strokeEllipse(in: CGRect(x: p.0.x - r, y: p.0.y - r, width: 2 * r, height: 2 * r))
            }
            let name = String(format: "%04d.jpg", idx)
            writeJPEG(ctx.makeImage()!, to: outDir.appendingPathComponent("frames_overlay/\(name)"))
            silhouette(balImg, to: outDir.appendingPathComponent("frames_sil_balanced/\(name)"))
            silhouette(accImg, to: outDir.appendingPathComponent("frames_sil_accurate/\(name)"))
            idx += 1
            if idx % 50 == 0 { print("frame \(idx) pose \(Int(poseMs))ms bal \(Int(balMs))ms acc \(Int(accMs))ms") }
        }
        print("reader status \(reader.status.rawValue) frames \(idx)")

        let tl = Timeline(video: videoURL.lastPathComponent, width: W, height: H, fps: fps,
                          coordinateNote: "x,y normalised 0..1 of the displayed frame, origin LOWER-LEFT (Vision convention; y up). c = joint confidence. Joints absent from a frame are omitted. left/right are as Vision labels them on the image as given (no un-mirroring).",
                          maskSizeBalanced: maskSizeBal, maskSizeAccurate: maskSizeAcc, frames: frames)
        let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
        try enc.encode(tl).write(to: outDir.appendingPathComponent("timeline.json"))
        print("mask sizes balanced \(maskSizeBal) accurate \(maskSizeAcc)")
    }
}
