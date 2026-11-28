import SwiftUI
import AVFoundation
import QuartzCore
import os
import PoseyCore
import PoseyScore
import PoseyCamera

/// One play of one dance: music, camera, scoring and the take recording.
/// With `practice` set it loops that stretch at half speed with no score and no recording.
@MainActor
final class DanceRun: ObservableObject {
    enum Phase: Equatable { case preparing, framing(ready: Bool), countdown(Int), dancing, finished }

    /// Where the song is, so any thread can turn "now" into song time.
    private struct Clock { var host: Double; var song: Double; var rate: Double }

    let dance: LearnedDance
    let moves: [Move]
    let practice: ClosedRange<Double>?
    let camera = LiveCamera()
    let player: AVPlayer
    private var scorer: DanceScorer
    private let config: ScoringConfig
    private let recorder = TakeRecorder()
    private let clock = OSAllocatedUnfairLock<Clock?>(initialState: nil)
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var recording = false
    private var runTask: Task<Void, Never>?
    private var framedSince: Double?
    private var recordStartHost: Double?
    private var danceStartHost: Double?
    private var danceEndHost: Double?
    private var cleanStartHost: Double?
    private var fitLog: [(time: Double, fit: PoseFit)] = []
    /// A 5 s clip of the camera with nothing drawn on it and the song as its sound, once it has been made.
    @Published private(set) var clipURL: URL?
    /// Song time at which that clip starts.
    private(set) var clipStart: Double = 0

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
    var onClip: ((URL) -> Void)?
    var liveAspect: Double

    /// The dance ends when the dancer leaves the frame, not when the file ends.
    let endTime: Double
    /// How far ahead of the music Posey is drawn, so you can follow rather than react.
    let puppetLead = 0.2
    var rate: Double { practice == nil ? 1 : 0.5 }

    init(dance: LearnedDance, moves: [Move], screenAspect: Double, practice: ClosedRange<Double>? = nil) {
        self.dance = dance
        self.practice = practice
        self.moves = practice.map { range in moves.filter { range.contains($0.time) } } ?? moves
        var config = ScoringConfig()
        config.liveAspect = screenAspect
        self.config = config
        self.scorer = DanceScorer(timeline: dance.timeline, moves: self.moves, config: config)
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

    private var startTime: Double { practice?.lowerBound ?? 0 }
    private var stopTime: Double { practice?.upperBound ?? endTime }

    /// Song time now. Before the music starts it sits at the start.
    var songTime: Double {
        guard let c = clock.withLock({ $0 }) else { return startTime }
        return c.song + (CACurrentMediaTime() - c.host) * c.rate
    }

    func start(record: Bool) {
        runTask = Task { [weak self] in await self?.run(record: record) }
    }

    private func run(record: Bool) async {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        guard await camera.start() else { cameraDenied = true; return }
        let lock = clock
        let idle = startTime
        camera.setClock { [lock] in
            guard let c = lock.withLock({ $0 }) else { return idle }
            return c.song + (CACurrentMediaTime() - c.host) * c.rate
        }
        camera.onPose = { [weak self] pose in self?.took(pose) }
        player.currentItem?.audioTimePitchAlgorithm = .timeDomain
        await player.seek(to: CMTime(seconds: startTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)

        // Wait until the camera can see the head and both arms, held for a moment. Give up waiting after a while.
        phase = .framing(ready: false)
        let waitStart = CACurrentMediaTime()
        while !Task.isCancelled {
            let now = CACurrentMediaTime()
            if let since = framedSince, now - since > 0.7 { break }
            if now - waitStart > 20 { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        if Task.isCancelled { return }
        phase = .framing(ready: true)
        try? await Task.sleep(nanoseconds: 500_000_000)

        if record && practice == nil {
            do { try await recorder.start(); recording = true; recordStartHost = CACurrentMediaTime() } catch { recording = false }
        }
        for n in stride(from: 3, through: 1, by: -1) {
            phase = .countdown(n)
            SoundBoard.shared.play(.count)
            try? await Task.sleep(nanoseconds: 800_000_000)
            if Task.isCancelled { return }
        }
        phase = .dancing
        SoundBoard.shared.play(.go)
        danceStartHost = CACurrentMediaTime()
        if practice == nil, camera.startCleanRecording() { cleanStartHost = CACurrentMediaTime() }
        let first = Clock(host: CACurrentMediaTime(), song: startTime, rate: rate)
        clock.withLock { $0 = first }
        player.playImmediately(atRate: Float(rate))
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, self.phase == .dancing else { return }
                let t = time.seconds
                if self.player.timeControlStatus == .playing, t > self.startTime + 0.05 {
                    let now = Clock(host: CACurrentMediaTime(), song: t, rate: self.rate)
                    self.clock.withLock { $0 = now }
                }
                if t >= self.stopTime { self.practice == nil ? self.finish() : self.loop() }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.practice == nil ? self.finish() : self.loop()
            }
        }
    }

    /// Practice: back to the start of the stretch, with a fresh scorer.
    private func loop() {
        guard phase == .dancing else { return }
        scorer = DanceScorer(timeline: dance.timeline, moves: moves, config: config)
        let held = Clock(host: CACurrentMediaTime(), song: startTime, rate: 0)
        clock.withLock { $0 = held }
        player.seek(to: CMTime(seconds: startTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.phase == .dancing else { return }
                let again = Clock(host: CACurrentMediaTime(), song: self.startTime, rate: self.rate)
                self.clock.withLock { $0 = again }
                self.player.playImmediately(atRate: Float(self.rate))
            }
        }
    }

    private func took(_ pose: PoseFrame) {
        guard phase != .finished else { return }
        if case .framing(false) = phase {
            // Not wrists: standing close with arms down, the hands hang below the frame and would never be seen.
            let arms: [Joint] = [.nose, .leftShoulder, .rightShoulder, .leftElbow, .rightElbow]
            var framed = arms.allSatisfy { pose.seen($0) != nil }
            if framed, let l = pose.seen(.leftShoulder), let r = pose.seen(.rightShoulder) {
                // Too close: the shoulders fill the screen and the arms cannot stay in frame.
                framed = abs(l.x - r.x) < 0.5
            }
            if framed { if framedSince == nil { framedSince = CACurrentMediaTime() } } else { framedSince = nil }
        }
        // Fit the pose Posey is DRAWN in (a little ahead of the music) onto the person, so Posey's shoulders always
        // sit on the person's shoulders and only the limbs lead.
        let reference = drawTimeline.frame(at: min(max(0, pose.time) + puppetLead * rate, endTime))
        if let next = PoseFitter.fit(reference: reference, live: pose, previous: fit, referenceAspect: dance.timeline.aspect, liveAspect: liveAspect) {
            fit = next
        }
        guard phase == .dancing else { return }
        if practice == nil { fitLog.append((pose.time, fit)) }
        for event in scorer.ingest(pose) { apply(event) }
    }

    private func apply(_ event: ScoreEvent) {
        score = event.total
        combo = event.combo
        lastEvent = event
        // When the rating was SHOWN, not when the move was: the flash and limb glow are timed from this.
        lastEventAt = songTime
        SoundBoard.shared.play(for: event)
    }

    private func finish() {
        guard phase == .dancing else { return }
        phase = .finished
        danceEndHost = CACurrentMediaTime()
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        let result = scorer.finish()
        summary = result
        score = result.total
        Task { [weak self] in
            guard let self else { return }
            // Close the clean camera recording first, then hold a beat on the last rating.
            let clean = await self.camera.stopCleanRecording()
            try? await Task.sleep(nanoseconds: 150_000_000)
            self.camera.stop()
            self.onFinished?(result)
            if let clean { await self.makeClip(from: clean, summary: result) }
        }
    }

    /// Stops the take recording (it runs on through the end sequence) and returns a short cut of it:
    /// the best five seconds of the dance, then the end sequence.
    func finishRecording() async -> URL? {
        guard recording else { return nil }
        recording = false
        guard let full = try? await recorder.stop() else { return nil }
        // Share the whole run: countdown, dance and end sequence. Keep a copy in Photos too.
        takeURL = full
        Task.detached { try? await TakeRecorder.saveToPhotos(full) }
        return full
    }

    private func shorten(_ url: URL) async -> URL {
        guard let recordStartHost, let danceStartHost, let danceEndHost, let summary else { return url }
        let danceOffset = danceStartHost - recordStartHost
        let best = DanceRun.bestWindow(in: summary.events, length: 5, end: endTime)
        let asset = AVURLAsset(url: url)
        do {
            let duration = try await asset.load(.duration).seconds
            let endStart = max(0, danceEndHost - recordStartHost - 0.4)
            let clipStart = max(0, danceOffset + best)
            let clipEnd = min(clipStart + 5, endStart)
            guard clipEnd - clipStart > 1.5, duration - endStart > 1 else { return url }
            let ranges = [CMTimeRange(start: CMTime(seconds: clipStart, preferredTimescale: 600), end: CMTime(seconds: clipEnd, preferredTimescale: 600)),
                          CMTimeRange(start: CMTime(seconds: endStart, preferredTimescale: 600), end: CMTime(seconds: duration, preferredTimescale: 600))]
            let composition = AVMutableComposition()
            for type in [AVMediaType.video, .audio] {
                guard let source = try await asset.loadTracks(withMediaType: type).first,
                      let track = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                var at = CMTime.zero
                for range in ranges {
                    try track.insertTimeRange(range, of: source, at: at)
                    at = at + range.duration
                }
                if type == .video { track.preferredTransform = try await source.load(.preferredTransform) }
            }
            guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { return url }
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("posey-share-\(UUID().uuidString).mp4")
            try await export.export(to: out, as: .mp4)
            return out
        } catch {
            return url
        }
    }

    /// Cuts the best five seconds out of the clean camera recording and lays the song under it.
    private func makeClip(from clean: URL, summary: ScoreSummary) async {
        guard let cleanStartHost, let danceStartHost else { return }
        let best = DanceRun.bestWindow(in: summary.events, length: 5, end: endTime)
        // The clean recording started a moment after the song did.
        let lag = cleanStartHost - danceStartHost
        let video = AVURLAsset(url: clean), song = AVURLAsset(url: dance.videoURL)
        do {
            let videoDuration = try await video.load(.duration).seconds
            let start = max(0, best - lag)
            let length = min(5, videoDuration - start)
            guard length > 1.5 else { return }
            let composition = AVMutableComposition()
            let range = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: length, preferredTimescale: 600))
            if let source = try await video.loadTracks(withMediaType: .video).first,
               let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try track.insertTimeRange(range, of: source, at: .zero)
                track.preferredTransform = try await source.load(.preferredTransform)
            }
            if let source = try await song.loadTracks(withMediaType: .audio).first,
               let track = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let songRange = CMTimeRange(start: CMTime(seconds: start + lag, preferredTimescale: 600), duration: range.duration)
                try? track.insertTimeRange(songRange, of: source, at: .zero)
            }
            guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { return }
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("posey-clean-\(UUID().uuidString).mp4")
            try await export.export(to: out, as: .mp4)
            clipStart = start + lag
            clipURL = out
            onClip?(out)
        } catch {
            print("POSEY clip failed: \(error)")
        }
    }

    /// What was drawn over the person at a moment of the clean clip: the reference pose and where it sat.
    func clipPose(at seconds: Double) -> (PoseFrame, PoseFit)? {
        guard clipURL != nil, !fitLog.isEmpty else { return nil }
        let t = clipStart + seconds
        var lo = 0, hi = fitLog.count - 1
        while hi - lo > 1 { let mid = (lo + hi) / 2; if fitLog[mid].time <= t { lo = mid } else { hi = mid } }
        let pose = drawTimeline.frame(at: min(t + puppetLead, endTime))
        return (pose, fitLog[abs(fitLog[lo].time - t) <= abs(fitLog[hi].time - t) ? lo : hi].fit)
    }

    /// The start (song time) of the stretch of `length` seconds that scored the most.
    static func bestWindow(in events: [ScoreEvent], length: Double, end: Double) -> Double {
        var best = 0.0, bestPoints = Int.min
        for event in events {
            let start = max(0, min(event.time - 0.6, end - length))
            // Misses count against a stretch, so the clip does not open on a fumble (or the back of a head).
            let points = events.filter { $0.time >= start && $0.time <= start + length }.reduce(0) { $0 + $1.points - ($1.rating == .miss ? 300 : 0) }
            if points > bestPoints { bestPoints = points; best = start }
        }
        return best
    }

    /// The stretch (song time) around the weakest moves, for practice.
    static func hardestStretch(in events: [ScoreEvent], length: Double = 4, end: Double) -> ClosedRange<Double> {
        var best = 0.0, worst = Double.infinity
        for event in events {
            let start = max(0, min(event.time - 1.0, end - length))
            let inside = events.filter { $0.time >= start + 0.5 && $0.time <= start + length }
            guard inside.count >= 2 else { continue }
            let mean = inside.reduce(0) { $0 + $1.accuracy } / Double(inside.count)
            if mean < worst { worst = mean; best = start }
        }
        return best...min(end, best + length)
    }

    func cancel() {
        runTask?.cancel()
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        camera.onPose = nil
        camera.stop()
        if recording { recording = false; Task { _ = try? await recorder.stop() } }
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
