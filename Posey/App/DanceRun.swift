import SwiftUI
import AVFoundation
import QuartzCore
import os
import PoseyCore
import PoseyScore
import PoseyCamera

/// One play of one dance: music, camera, scoring and the take recording.
@MainActor
final class DanceRun: ObservableObject {
    enum Phase: Equatable { case preparing, countdown(Int), dancing, finished }

    let dance: LearnedDance
    let moves: [Move]
    let camera = LiveCamera()
    private let scorer: DanceScorer
    private let player: AVPlayer
    private let recorder = TakeRecorder()
    private let anchor = OSAllocatedUnfairLock<Double?>(initialState: nil)
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var recording = false
    private var runTask: Task<Void, Never>?

    @Published private(set) var phase: Phase = .preparing
    @Published private(set) var score = 0
    @Published private(set) var combo = 0
    @Published private(set) var lastEvent: ScoreEvent?
    @Published private(set) var lastEventAt: Double = -10
    @Published private(set) var fit: PoseFit
    @Published private(set) var cameraDenied = false
    private(set) var summary: ScoreSummary?
    private(set) var takeURL: URL?
    var onFinished: ((ScoreSummary) -> Void)?

    /// The dance ends when the dancer leaves the frame, not when the file ends.
    let endTime: Double

    init(dance: LearnedDance, moves: [Move], screenAspect: Double) {
        self.dance = dance
        self.moves = moves
        var config = ScoringConfig()
        config.liveAspect = screenAspect
        self.scorer = DanceScorer(timeline: dance.timeline, moves: moves, config: config)
        self.liveAspect = screenAspect
        self.player = AVPlayer(url: dance.videoURL)
        let lastBody = dance.timeline.frames.last(where: { $0.seen(.leftShoulder) != nil && $0.seen(.rightShoulder) != nil })?.time
        self.endTime = min(dance.timeline.duration, (lastBody ?? dance.timeline.duration) + 0.3)
        self.fit = DanceRun.restingFit(videoAspect: dance.timeline.aspect, screenAspect: screenAspect)
    }

    /// The video laid over the screen as aspect-fill, used until the person is found.
    static func restingFit(videoAspect: Double, screenAspect: Double) -> PoseFit {
        let scaleX = max(1, videoAspect / screenAspect)
        let scaleY = max(1, screenAspect / videoAspect)
        return PoseFit(scaleX: scaleX, scaleY: scaleY, offsetX: (1 - scaleX) / 2, offsetY: (1 - scaleY) / 2)
    }

    /// Song time now. Before the music starts it is negative during the countdown.
    var songTime: Double {
        guard let a = anchor.withLock({ $0 }) else { return 0 }
        return CACurrentMediaTime() - a
    }

    func start(record: Bool) {
        runTask = Task { [weak self] in await self?.run(record: record) }
    }

    private func run(record: Bool) async {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        guard await camera.start() else { cameraDenied = true; return }
        if record {
            do { try await recorder.start(); recording = true } catch { recording = false }
        }
        let lock = anchor
        camera.setClock { [lock] in
            guard let a = lock.withLock({ $0 }) else { return -1 }
            return CACurrentMediaTime() - a
        }
        camera.onPose = { [weak self] pose in self?.took(pose) }
        _ = await player.preroll(atRate: 1)
        for n in stride(from: 3, through: 1, by: -1) {
            phase = .countdown(n)
            SoundBoard.shared.play(.count)
            try? await Task.sleep(nanoseconds: 800_000_000)
            if Task.isCancelled { return }
        }
        phase = .dancing
        SoundBoard.shared.play(.go)
        anchor.withLock { $0 = CACurrentMediaTime() }
        player.play()
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.phase == .dancing else { return }
                let t = time.seconds
                if self.player.timeControlStatus == .playing, t > 0.05 {
                    self.anchor.withLock { $0 = CACurrentMediaTime() - t }
                }
                if t >= self.endTime { self.finish() }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
    }

    private func took(_ pose: PoseFrame) {
        guard phase == .dancing || phase != .finished else { return }
        let reference = dance.timeline.frame(at: max(0, pose.time))
        if let next = PoseFitter.fit(reference: reference, live: pose, previous: fit, referenceAspect: dance.timeline.aspect, liveAspect: liveAspect) {
            fit = next
        }
        guard phase == .dancing, pose.time >= 0 else { return }
        for event in scorer.ingest(pose) { apply(event) }
    }

    var liveAspect: Double = 9.0 / 19.5

    private func apply(_ event: ScoreEvent) {
        score = event.total
        combo = event.combo
        lastEvent = event
        lastEventAt = event.time
        SoundBoard.shared.play(for: event)
    }

    private func finish() {
        guard phase == .dancing else { return }
        phase = .finished
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        let result = scorer.finish()
        summary = result
        score = result.total
        Task { [weak self] in
            // Hold a beat on the last rating before the end sequence takes over. The recording keeps running.
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard let self else { return }
            self.camera.stop()
            self.onFinished?(result)
        }
    }

    /// Stops the take recording (it runs on through the end sequence) and returns the movie.
    func finishRecording() async -> URL? {
        guard recording else { return nil }
        recording = false
        let url = try? await recorder.stop()
        takeURL = url
        return url
    }

    func cancel() {
        runTask?.cancel()
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        camera.onPose = nil
        camera.stop()
        if recording { Task { _ = try? await recorder.stop() } }
        phase = .finished
    }

    /// The timeline as Posey is drawn from it: short dropouts held, then smoothed so the puppet does not jitter.
    private(set) lazy var drawTimeline: PoseTimeline = DanceRun.smoothed(PoseHold.fill(dance.timeline))

    /// Each move's reference pose, for the moves lane.
    private(set) lazy var movePoses: [PoseFrame] = moves.map { drawTimeline.frame(at: $0.time) }

    /// A light weighted average over neighbouring frames (1-2-3-2-1), joint by joint, over frames where the joint is seen.
    static func smoothed(_ timeline: PoseTimeline) -> PoseTimeline {
        let frames = timeline.frames
        let weights: [(Int, Double)] = [(-2, 1), (-1, 2), (0, 3), (1, 2), (2, 1)]
        var out = frames
        for i in frames.indices {
            var joints: [Joint: JointPoint] = [:]
            for (joint, here) in frames[i].joints {
                var x = 0.0, y = 0.0, total = 0.0
                for (offset, weight) in weights {
                    let j = i + offset
                    guard frames.indices.contains(j), let p = frames[j].seen(joint) else { continue }
                    x += p.x * weight; y += p.y * weight; total += weight
                }
                joints[joint] = total > 0 && here.confidence >= PoseFrame.minConfidence
                    ? JointPoint(x: x / total, y: y / total, confidence: here.confidence) : here
            }
            out[i].joints = joints
        }
        return PoseTimeline(duration: timeline.duration, frameRate: timeline.frameRate, aspect: timeline.aspect, frames: out)
    }

    /// The usual time between moves: the lane travels one gap in this long.
    private(set) lazy var secondsPerGap: Double = {
        let gaps = zip(moves.dropFirst(), moves).map { $0.time - $1.time }.sorted()
        return gaps.isEmpty ? 0.8 : max(0.4, gaps[gaps.count / 2])
    }()

    var progress: Double { endTime > 0 ? min(1, max(0, songTime / endTime)) : 0 }
}
