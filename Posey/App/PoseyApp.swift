import SwiftUI
import PoseyCore
import PoseyDesign
import PoseyScreens
import PoseyCamera

@main
struct PoseyApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .onOpenURL { url in
                    #if DEBUG
                    if url.host == "end" { model.showSampleEnd(); return }
                    #endif
                    model.open(url)
                }
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var sharing = false
    @State private var shareClean = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                PoseyTheme.ground.ignoresSafeArea()
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-poseyGallery") { PuppetGallery() }
                else if ProcessInfo.processInfo.arguments.contains("-poseyPaywall") {
                    PaywallPreviewRoot(aspect: geo.size.width / max(1, geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom))
                } else { content }
                #else
                content
                #endif
            }
            .onAppear { model.screenAspect = geo.size.width / max(1, geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom) }
            #if DEBUG
            // Debug only, for recording the screens in a simulator: `-poseyEnd` opens the end sequence with the sample
            // result, `-poseyPick` picks the first trending dance (so the scanning screen plays).
            .task {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-poseyEnd") {
                    // The paywall recording starts as a free player, whatever an earlier run bought.
                    if args.contains("-poseyEndPaywall") { model.isPro = false }
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    model.showSampleEnd()
                } else if args.contains("-poseyPick"), let first = model.trending.first?.item {
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    model.pick(first)
                }
            }
            #endif
        }
        .sheet(isPresented: $sharing) {
            ShareSheet(items: shareItems)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.stage {
        case .pick:
            PickScreen(items: model.items, trending: model.trending, isPro: model.isPro, onPick: { model.pick($0) }, onAdd: { model.add($0) })
                #if DEBUG
                // Debug only: hold a finger on the pick screen for 1.5 s to open the end sequence with sample scores.
                .simultaneousGesture(LongPressGesture(minimumDuration: 1.5).onEnded { _ in model.showSampleEnd() })
                #endif
        case .learning:
            LearningScreen(progress: model.learnProgress, pose: model.learnFrame?.pose, frame: model.learnFrame?.image,
                           frameIndex: model.learnFrame?.index ?? 0, frameCount: model.learnFrame?.count ?? 0, aspect: model.learnAspect)
        case .dancing:
            if let run = model.run {
                DanceScreen(run: run, target: model.target, onQuit: { model.quitDance() })
                    .id(ObjectIdentifier(run))
            }
        case .end:
            if let summary = model.summary {
                EndSequence(summary: summary, bestPose: bestPose, board: model.board, youImage: UIImage(named: "you.jpg"),
                            code: model.code, link: model.link, takeReady: model.takeReady,
                            clipURL: clipURL, clipPose: { clipPose($0) },
                            screenAspect: model.screenAspect, isPro: model.isPro, sharing: sharing,
                            onCue: { cue in
                                SoundBoard.shared.play(cue: cue)
                                if cue == .cardShown { model.closeTake() }
                            },
                            onPurchase: { model.isPro = true },
                            onResetPro: { model.isPro = false },
                            onShare: { clean in shareClean = clean; sharing = true },
                            onPractise: { model.practise() },
                            onAgain: { model.startDance() },
                            onPickAnother: { model.backToPick() },
                            heroURL: heroURL, heroPose: heroPose)
            }
        case .board:
            BoardScreen(rows: model.board, onAgain: { model.startDance() }, onDone: { model.stage = .end })
        }
    }

    /// The player's clean clip. In Debug a real take can stand in for it (the simulator has no camera).
    private var clipURL: URL? {
        #if DEBUG
        return DebugClip.url ?? model.clipURL
        #else
        return model.clipURL
        #endif
    }

    private func clipPose(_ seconds: Double) -> (PoseFrame, PoseFit)? {
        #if DEBUG
        if DebugClip.url != nil, let timeline = DebugClip.timeline {
            return (timeline.frame(at: seconds), DanceRun.restingFit(videoAspect: timeline.aspect, screenAspect: model.screenAspect))
        }
        #endif
        return model.clipPose(seconds)
    }

    /// The paywall's hero. In Debug, with no dance learned (the simulator cannot run Vision), the bundled polka video.
    private var heroURL: URL? {
        #if DEBUG
        return model.heroURL ?? DebugHero.url
        #else
        return model.heroURL
        #endif
    }

    private var heroPose: (Double) -> PoseFrame? {
        #if DEBUG
        if model.heroURL == nil { return { DebugHero.pose($0) } }
        #endif
        return { [model] in model.heroPose($0) }
    }

    /// The best move for the score page. In Debug with no dance learned, an open-armed moment of the polka video.
    private var bestPose: PoseFrame? {
        #if DEBUG
        return model.bestPose ?? DebugHero.pose(11.0 / 30)
        #else
        return model.bestPose
        #endif
    }

    private var shareItems: [Any] {
        var items: [Any] = []
        // Pro with the overlay off shares the clean clip; everyone else shares the take with Posey on it.
        if shareClean, let clip = model.clipURL { items.append(clip) } else if let url = model.takeURL { items.append(url) }
        items.append(model.link)
        return items
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#if DEBUG
extension AppModel {
    /// Debug only: the end sequence with sample scores, without dancing (`posey://end`, or a 1.5 s hold on the pick screen).
    func showSampleEnd() {
        run?.cancel()
        run = nil
        // Matches the run used in the demo video: 4,000 with 7 Perfect, 7 Good, 3 Miss and a streak of 6.
        let sample = PoseySamples.summary
        summary = ScoreSummary(total: 4_000, perfect: 7, good: 7, miss: 3, longestCombo: 6,
                               bestMove: sample.bestMove, worstMove: sample.worstMove, events: sample.events)
        takeURL = nil
        takeReady = false
        stage = .end
    }
}
#endif

#if DEBUG
/// Debug only: the bundled polka dance and its poses, read on the Mac into Spike/out-davfa3/timeline.json (Vision
/// cannot run in the simulator). Used by `-poseyPaywall`, and by the end sequence when no dance has been learned.
enum DebugHero {
    static let url = Bundle.main.url(forResource: "trend-polka", withExtension: "mp4")
    static let timeline: PoseTimeline? = load("/Users/pgill1/Developer/Codex/posey/Spike/out-davfa3/timeline.json")

    /// A pose timeline written by the Spike tool on the Mac.
    static func load(_ path: String) -> PoseTimeline? {
        let file = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: file),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fps = root["fps"] as? Double, let raw = root["frames"] as? [[String: Any]] else { return nil }
        let width = root["width"] as? Double ?? 9, height = root["height"] as? Double ?? 16
        let frames = raw.compactMap { f -> PoseFrame? in
            guard let i = f["i"] as? Int, let j = f["joints"] as? [String: [String: Double]] else { return nil }
            var joints: [Joint: JointPoint] = [:]
            for (name, v) in j {
                guard let joint = Joint(rawValue: name), let x = v["x"], let y = v["y"] else { continue }
                // The file's origin is lower left (Vision); poses here are top left.
                joints[joint] = JointPoint(x: x, y: 1 - y, confidence: v["c"] ?? 1)
            }
            return PoseFrame(time: Double(i) / fps, joints: joints)
        }
        guard let last = frames.last else { return nil }
        return PoseTimeline(duration: last.time, frameRate: fps, aspect: width / height, frames: frames)
    }

    static func pose(_ seconds: Double) -> PoseFrame? { timeline?.frame(at: seconds) }
}

/// Debug only: stands in for the player's own clean clip in the simulator, which has no camera.
/// `-poseyClip <movie> -poseyClipPoses <timeline.json>`: a real clean take and the player's own poses in it.
enum DebugClip {
    private static func value(_ name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
    static let url: URL? = value("-poseyClip").map { URL(fileURLWithPath: $0) }
    static let timeline: PoseTimeline? = value("-poseyClipPoses").flatMap { DebugHero.load($0) }
}

/// Debug only: `-poseyPaywall` opens the paywall on its own, with the bundled dance as the hero.
/// Add `-poseyPaywallAutoBuy` to tap the button after about 6 s, or `-poseyPaywallState weekly|purchased`.
private struct PaywallPreviewRoot: View {
    let aspect: Double
    @State private var open = true

    var body: some View {
        ZStack {
            if open {
                PaywallScreen(clipURL: nil, screenAspect: aspect, heroURL: DebugHero.url, heroPose: { DebugHero.pose($0) },
                              onPurchase: { open = false }, onClose: { open = false })
            } else {
                Button("Open the paywall") { open = true }.buttonStyle(PoseyButtonStyle(.secondary)).padding()
            }
        }
    }
}
#endif
