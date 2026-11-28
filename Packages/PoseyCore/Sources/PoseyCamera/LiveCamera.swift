#if canImport(UIKit)
import AVFoundation
import Combine
import CoreMedia
import Foundation
import PoseyCore
import UIKit
import Vision

// PoseyCamera: owned by the Camera lane.
//
// Mirroring approach: the video-data connection is itself rotated to portrait (90°) and MIRRORED, exactly like
// the preview layer's connection. So Vision analyses the very image the user sees (upright, mirrored), its joint
// names are already the as-shown names, and the only conversions are: Vision's bottom-left origin to top-left,
// and the aspect-fill crop from the camera buffer to the preview view's bounds (see `ScreenMapper`).

/// Live front camera with body pose at camera frame rate.
@MainActor public final class LiveCamera: ObservableObject {
    /// Latest body pose, in as-shown-on-screen space. nil when nobody is seen.
    @Published public private(set) var pose: PoseFrame?
    /// Called on the main actor for every analysed frame (also when no body: joints empty).
    public var onPose: ((PoseFrame) -> Void)?
    /// Frames per second actually analysed, for a debug readout.
    @Published public private(set) var analysedFPS: Double = 0

    let worker = CaptureWorker()
    weak var previewView: CameraPreviewView?

    private var wantsRunning = false
    private var configured = false
    private var startTask: Task<Bool, Never>?
    private var observers: [NSObjectProtocol] = []
    private var fpsWindowStart = CACurrentMediaTime()
    private var fpsCount = 0

    public init() {
        worker.setViewAspect(LiveCamera.defaultViewAspect())
        worker.deliver = { [weak self] frame in
            // Called on the capture queue: one light hop to main per analysed frame.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.receive(frame) }
            }
        }
        let center = NotificationCenter.default
        let session = worker.session
        observers.append(center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pose = nil }
        })
        observers.append(center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeIfWanted() }
        })
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.resumeIfWanted() }
        })
    }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
        worker.stopRunning()
    }

    /// Asks for camera permission if needed, configures the front camera and starts it. false if denied or unavailable.
    public func start() async -> Bool {
        if let startTask { return await startTask.value }   // a start already in flight: share its result
        wantsRunning = true
        let task = Task<Bool, Never> { @MainActor in
            guard await LiveCamera.cameraPermission() else { return false }
            if !configured {
                configured = await worker.configure()
                guard configured else { return false }
            }
            guard wantsRunning else { return false }          // stop() was called while we waited
            await worker.startRunning()
            guard wantsRunning else { worker.stopRunning(); return false }
            previewView?.configureConnection()
            return worker.session.isRunning
        }
        startTask = task
        let ok = await task.value
        startTask = nil
        if !ok { wantsRunning = false }
        return ok
    }

    public func stop() {
        wantsRunning = false
        // Finish a clean take rather than lose it; stopCleanRecording() hands back its URL afterwards.
        if worker.hasCleanTake {
            let worker = self.worker
            cleanFinish = Task { await worker.endCleanTake() }
        }
        worker.stopRunning()
        pose = nil
        analysedFPS = 0
        fpsCount = 0
    }

    /// A clean take that stop() finished, waiting for stopCleanRecording() to collect it.
    private var cleanFinish: Task<URL?, Never>?

    /// Starts writing the upright, mirrored camera picture to a temporary movie file. false if it could not start
    /// (camera not running yet, already recording, or the writer failed). Silent: the app adds the song afterwards.
    public func startCleanRecording() -> Bool {
        cleanFinish = nil   // an uncollected earlier take is left in the temp directory
        return worker.beginCleanTake()
    }

    /// Stops and returns the movie (nil if nothing was recording or it failed). Safe to call when not recording.
    public func stopCleanRecording() async -> URL? {
        if let finish = cleanFinish {
            cleanFinish = nil
            return await finish.value
        }
        return await worker.endCleanTake()
    }

    /// The app sets this to return the current song time. Called on the capture queue at the moment a frame was
    /// captured (corrected for pipeline lag) to stamp PoseFrame.time.
    public func setClock(_ clock: (@Sendable () -> Double)?) {
        worker.setClock(clock)
    }

    /// The preview reports its size here on layout; the crop maths needs it.
    func previewDidLayout(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        worker.setViewAspect(Double(size.width / size.height))
    }

    private func resumeIfWanted() {
        guard wantsRunning, configured else { return }
        Task { @MainActor in
            await worker.startRunning()
            previewView?.configureConnection()
        }
    }

    private func receive(_ frame: PoseFrame) {
        guard wantsRunning else { return }
        pose = frame.joints.isEmpty ? nil : frame
        onPose?(frame)
        fpsCount += 1
        let now = CACurrentMediaTime()
        let elapsed = now - fpsWindowStart
        if elapsed >= 1 {
            analysedFPS = Double(fpsCount) / elapsed
            fpsCount = 0
            fpsWindowStart = now
        }
    }

    private static func cameraPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    private static func defaultViewAspect() -> Double {
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
        if let b = screen?.bounds, b.width > 0, b.height > 0 {
            return Double(min(b.width, b.height) / max(b.width, b.height))   // portrait
        }
        return 440.0 / 956.0   // iPhone Pro Max portrait points
    }
}

/// Maps a Vision point in the (upright, mirrored) buffer to the preview view's top-left normalised space,
/// undoing the aspect-fill crop.
struct ScreenMapper {
    /// Buffer width / height (upright), e.g. 1080/1920.
    var imageAspect: Double
    /// Preview view width / height.
    var viewAspect: Double

    func map(_ p: CGPoint) -> (x: Double, y: Double) {
        let u = Double(p.x)
        let vDown = 1 - Double(p.y)                 // Vision origin is bottom-left; ours is top-left
        if imageAspect > viewAspect {
            // Image wider than the view: fills the height, cropped left and right.
            let k = imageAspect / viewAspect        // displayed image width / view width (> 1)
            return ((u - 0.5) * k + 0.5, vDown)
        } else {
            // Image taller than the view: fills the width, cropped top and bottom.
            let k = viewAspect / imageAspect        // displayed image height / view height (>= 1)
            return (u, (vDown - 0.5) * k + 0.5)
        }
    }
}

/// Everything that runs off the main actor: the session, the capture queue and Vision.
final class CaptureWorker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "posey.camera.session")
    private let captureQueue = DispatchQueue(label: "posey.camera.capture", qos: .userInteractive)
    private let output = AVCaptureVideoDataOutput()
    /// The front camera, once configured. Read on the main thread to build the rotation coordinator.
    private(set) var device: AVCaptureDevice?
    /// The rotation that makes this phone's front camera upright in portrait. 90 on older iPhones; newer front
    /// cameras differ, so the preview asks the system (AVCaptureDevice.RotationCoordinator) and sets this.
    nonisolated(unsafe) static var portraitAngle: CGFloat = 90

    /// Re-applies the upright, mirrored transform to the frames sent for body tracking.
    func applyAngle() {
        sessionQueue.async {
            if let c = self.output.connection(with: .video) { CaptureWorker.makePortraitMirrored(c) }
        }
    }
    private let request = VNDetectHumanBodyPoseRequest()

    private let lock = NSLock()
    private var clock: (@Sendable () -> Double)?
    private var viewAspect: Double = 9.0 / 19.5
    private var busy = false

    /// Set once by LiveCamera before the session runs; called on the capture queue.
    var deliver: ((PoseFrame) -> Void)?

    func setClock(_ c: (@Sendable () -> Double)?) { lock.lock(); clock = c; lock.unlock() }
    func setViewAspect(_ a: Double) { lock.lock(); viewAspect = a; lock.unlock() }

    func configure() async -> Bool {
        await withCheckedContinuation { cont in
            sessionQueue.async { cont.resume(returning: self.configureNow()) }
        }
    }

    private func configureNow() -> Bool {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        // 16:9 at 30 fps. 1080p looks right full screen; Vision downsamples internally, so it costs about the same.
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        self.device = device

        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.setSampleBufferDelegate(self, queue: captureQueue)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)

        if let c = output.connection(with: .video) {
            CaptureWorker.makePortraitMirrored(c)
        }

        // Lock 30 fps if the active format allows it.
        if (try? device.lockForConfiguration()) != nil {
            let fps30 = CMTime(value: 1, timescale: 30)
            if device.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= 30 && $0.maxFrameRate >= 30 }) {
                device.activeVideoMinFrameDuration = fps30
                device.activeVideoMaxFrameDuration = fps30
            }
            device.unlockForConfiguration()
        }
        return true
    }

    /// Upright portrait and mirrored: the same transform for the data output and the preview layer.
    nonisolated(unsafe) static var logTick = 0

    static func makePortraitMirrored(_ c: AVCaptureConnection) {
        let angle = portraitAngle
        if c.isVideoRotationAngleSupported(angle), c.videoRotationAngle != angle {
            c.videoRotationAngle = angle
        }
        if c.isVideoMirroringSupported {
            if c.automaticallyAdjustsVideoMirroring { c.automaticallyAdjustsVideoMirroring = false }
            if !c.isVideoMirrored { c.isVideoMirrored = true }
        }
    }

    func startRunning() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            sessionQueue.async {
                if !self.session.isRunning { self.session.startRunning() }
                cont.resume()
            }
        }
    }

    func stopRunning() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    // MARK: Capture queue

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Stamp the song time first, corrected back to the moment the frame was captured.
        lock.lock()
        let clock = self.clock
        let viewAspect = self.viewAspect
        if busy { lock.unlock(); return }   // never queue up (the delegate is serial, so this is belt and braces)
        busy = true
        lock.unlock()
        defer { lock.lock(); busy = false; lock.unlock() }

        var time = 0.0
        if let clock {
            var lag = 0.0
            if let sync = session.synchronizationClock {
                let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                let now = CMClockGetTime(sync)
                if pts.isValid, now.isValid {
                    lag = CMTimeGetSeconds(CMTimeSubtract(now, pts))
                }
            }
            if !lag.isFinite || lag < 0 || lag > 0.25 { lag = 0 }
            time = clock() - lag
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let w = Double(CVPixelBufferGetWidth(pixelBuffer))
        CaptureWorker.logTick += 1
        if CaptureWorker.logTick % 90 == 1 { print("POSEY buffer \(CVPixelBufferGetWidth(pixelBuffer))x\(CVPixelBufferGetHeight(pixelBuffer)) angle=\(connection.videoRotationAngle) mirrored=\(connection.isVideoMirrored)") }
        let h = Double(CVPixelBufferGetHeight(pixelBuffer))
        guard w > 0, h > 0 else { return }
        lastWidth = Int(w); lastHeight = Int(h)
        appendClean(sampleBuffer, width: Int(w), height: Int(h))

        // The buffer is already upright and mirrored (connection rotation + mirroring), so orientation is .up.
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        var joints: [PoseyCore.Joint: PoseyCore.JointPoint] = [:]
        if (try? handler.perform([request])) != nil, let bodies = request.results, !bodies.isEmpty {
            let mapper = ScreenMapper(imageAspect: w / h, viewAspect: viewAspect)
            if let body = CaptureWorker.largest(bodies, width: w, height: h),
               let points = try? body.recognizedPoints(.all) {
                for (visionName, joint) in CaptureWorker.jointMap {
                    guard let p = points[visionName], p.confidence > 0 else { continue }
                    let s = mapper.map(p.location)
                    joints[joint] = JointPoint(x: s.x, y: s.y, confidence: Double(p.confidence))
                }
            }
        }
        deliver?(PoseFrame(time: time, joints: joints))
    }

    // MARK: Clean recording (AVAssetWriter fed from this delegate: the buffers are already upright and mirrored)

    private final class CleanTake {
        let writer: AVAssetWriter
        let input: AVAssetWriterInput
        let url: URL
        let width: Int
        let height: Int
        var started = false
        init(writer: AVAssetWriter, input: AVAssetWriterInput, url: URL, width: Int, height: Int) {
            self.writer = writer; self.input = input; self.url = url; self.width = width; self.height = height
        }
    }

    // Capture queue only.
    private var take: CleanTake?
    private var lastWidth = 0
    private var lastHeight = 0

    var hasCleanTake: Bool { captureQueue.sync { take != nil } }

    func beginCleanTake() -> Bool {
        captureQueue.sync {
            guard take == nil, session.isRunning, lastWidth > 0, lastHeight > 0 else { return false }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("posey-clean-\(UUID().uuidString)")
                .appendingPathExtension("mp4")
            guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return false }
            let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: lastWidth,
                AVVideoHeightKey: lastHeight,
            ])
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { return false }
            writer.add(input)
            guard writer.startWriting() else {
                print("POSEY clean take could not start: \(String(describing: writer.error))")
                return false
            }
            take = CleanTake(writer: writer, input: input, url: url, width: lastWidth, height: lastHeight)
            return true
        }
    }

    /// Called on the capture queue for every delivered frame, before Vision, so tracking is never held up by it.
    private func appendClean(_ sampleBuffer: CMSampleBuffer, width: Int, height: Int) {
        guard let take, take.writer.status == .writing else { return }
        guard width == take.width, height == take.height else { return }   // rotation changed mid-take: skip
        if !take.started {
            take.writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            take.started = true
        }
        if take.input.isReadyForMoreMediaData {
            _ = take.input.append(sampleBuffer)
        }
    }

    func endCleanTake() async -> URL? {
        let finished: CleanTake? = captureQueue.sync {
            let t = take
            take = nil
            return t
        }
        guard let t = finished else { return nil }
        guard t.started, t.writer.status == .writing else {
            t.writer.cancelWriting()
            try? FileManager.default.removeItem(at: t.url)
            return nil
        }
        t.input.markAsFinished()
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            t.writer.finishWriting { cont.resume() }
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: t.url.path)[.size] as? NSNumber)?.intValue ?? 0
        guard t.writer.status == .completed, size > 0 else {
            print("POSEY clean take failed: status=\(t.writer.status.rawValue) error=\(String(describing: t.writer.error)) size=\(size)")
            return nil
        }
        return t.url
    }

    /// The body with the biggest extent of confident points, in pixels.
    private static func largest(_ bodies: [VNHumanBodyPoseObservation], width: Double, height: Double) -> VNHumanBodyPoseObservation? {
        if bodies.count == 1 { return bodies[0] }
        var best: VNHumanBodyPoseObservation?
        var bestArea = -1.0
        for body in bodies {
            guard let points = try? body.recognizedPoints(.all) else { continue }
            var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
            for p in points.values where p.confidence > 0.1 {
                let x = Double(p.location.x) * width, y = Double(p.location.y) * height
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
            let area = maxX > minX && maxY > minY ? (maxX - minX) * (maxY - minY) : 0
            if area > bestArea { bestArea = area; best = body }
        }
        return best
    }

    private static let jointMap: [VNHumanBodyPoseObservation.JointName: PoseyCore.Joint] = [
        .nose: .nose, .neck: .neck,
        .leftShoulder: .leftShoulder, .rightShoulder: .rightShoulder,
        .leftElbow: .leftElbow, .rightElbow: .rightElbow,
        .leftWrist: .leftWrist, .rightWrist: .rightWrist,
        .root: .root,
        .leftHip: .leftHip, .rightHip: .rightHip,
        .leftKnee: .leftKnee, .rightKnee: .rightKnee,
        .leftAnkle: .leftAnkle, .rightAnkle: .rightAnkle,
    ]
}
#endif
