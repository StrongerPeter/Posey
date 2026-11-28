import SwiftUI
import PoseyCore
import PoseyLearn
import PoseyScore
import PoseyScreens

@MainActor
final class AppModel: ObservableObject {
    enum Stage { case pick, learning, dancing, end, board }

    @Published var stage: Stage = .pick
    @Published var items: [DanceItem] = []
    /// The trending grid. Bundled example dances; the creator names and play counts are placeholders.
    @Published var trending: [TrendingDance] = []
    @Published var learnProgress: Double = 0
    /// The video frame Vision is reading right now, for the learning screen.
    @Published var learnFrame: LearnFrame?
    private(set) var learnAspect: Double = 9.0 / 16.0
    @Published var run: DanceRun?
    @Published var summary: ScoreSummary?
    @Published var takeURL: URL?
    @Published var takeReady = false
    /// Pro removes Posey from shared videos. The purchase is simulated in this demo build.
    @Published var isPro = UserDefaults.standard.bool(forKey: "posey.isPro") {
        didSet { UserDefaults.standard.set(isPro, forKey: "posey.isPro") }
    }
    /// The clean five-second clip of the last run, once made.
    @Published var clipURL: URL?
    /// Set when the app was opened from a friend's link: the score to beat.
    @Published var target: Int?
    @Published var errorText: String?
    @Published var recordTakes = true

    private(set) var dance: LearnedDance?
    private(set) var moves: [Move] = []
    private var learned: [URL: (LearnedDance, [Move])] = [:]
    private let learner = DanceLearner()
    private var learnTask: Task<Void, Never>?
    let code = AppModel.makeCode()
    var screenAspect: Double = 9.0 / 19.5

    init() {
        // Bundled example dances for the trending grid. Creator handles are the ones on the videos' own watermarks.
        let bundled: [(file: String, title: String, creator: String)] = [
            ("trend-polka", "Polka dot bounce", "@victoriajaimes"),
            ("demo-dance", "Original New York", "@tiktok"),
            ("trend-shirt", "Mirror check", "@jtroj_"),
        ]
        trending = bundled.compactMap { entry in
            guard let url = Bundle.main.url(forResource: entry.file, withExtension: "mp4") else { return nil }
            return TrendingDance(item: DanceItem(id: entry.file, title: entry.title, url: url, isSample: false), creator: entry.creator, plays: "on TikTok")
        }
        Task.detached(priority: .utility) { await DanceLearner.warmUp() }
    }

    static func makeCode() -> String {
        let letters = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
        return String((0..<4).map { _ in letters.randomElement()! })
    }

    func add(_ url: URL) {
        let item = DanceItem(id: UUID().uuidString, title: "Your dance", url: url, isSample: false)
        items.append(item)
        pick(item)
    }

    func pick(_ item: DanceItem) {
        errorText = nil
        if let (dance, moves) = learned[item.url] {
            self.dance = dance; self.moves = moves
            startDance()
            return
        }
        // No disk cache on purpose: learning takes a few seconds and the learning screen is worth seeing.
        learnProgress = 0
        learnFrame = nil
        stage = .learning
        let learner = self.learner
        let url = item.url
        learnTask = Task { [weak self] in
            let result: Result<LearnedDance, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    return .success(try await learner.learn(videoURL: url, silhouette: false, progress: { p in
                        Task { @MainActor [weak self] in self?.learnProgress = p }
                    }, onFrame: { frame in
                        Task { @MainActor [weak self] in
                            self?.learnFrame = frame
                            if let image = frame.image, image.height > 0 { self?.learnAspect = Double(image.width) / Double(image.height) }
                        }
                    }))
                } catch { return .failure(error) }
            }.value
            guard let self, !Task.isCancelled else { return }
            switch result {
            case .success(let dance):
                let moves = MoveFinder.moves(in: dance.timeline)
                self.learned[url] = (dance, moves)
                self.dance = dance; self.moves = moves
                self.startDance()
            case .failure:
                self.errorText = "Couldn't read a dancer in that video."
                self.stage = .pick
            }
        }
    }

    func startDance() {
        guard let dance else { return }
        run?.cancel()
        let run = DanceRun(dance: dance, moves: moves, screenAspect: screenAspect)
        run.liveAspect = screenAspect
        clipURL = nil
        run.onClip = { [weak self] url in self?.clipURL = url }
        run.onFinished = { [weak self] summary in
            self?.summary = summary
            self?.takeURL = nil
            self?.takeReady = false
            self?.stage = .end
        }
        self.run = run
        stage = .dancing
        run.start(record: recordTakes)
    }

    /// Loop the weakest stretch of the last run at half speed.
    func practise() {
        guard let dance, let summary else { return }
        let last = run
        let range = DanceRun.hardestStretch(in: summary.events, end: last?.endTime ?? dance.timeline.duration)
        last?.cancel()
        let run = DanceRun(dance: dance, moves: moves, screenAspect: screenAspect, practice: range)
        self.run = run
        stage = .dancing
        run.start(record: false)
    }

    /// Leaving a practice loop goes back to the end sequence; leaving a dance goes back to the list.
    func quitDance() {
        if run?.practice != nil, summary != nil {
            run?.cancel()
            takeReady = true
            stage = .end
        } else {
            backToPick()
        }
    }

    func backToPick() {
        learnTask?.cancel()
        run?.cancel()
        run = nil
        stage = .pick
    }

    /// The end sequence's share card is on screen: close the recording so it can be shared.
    func closeTake() {
        guard !takeReady, let run, run.practice == nil else { takeReady = true; return }
        Task { [weak self] in
            // Let the finished card sit in the video for a moment.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            let url = await run.finishRecording()
            self?.takeURL = url
            self?.takeReady = true
        }
    }

    func clipPose(_ seconds: Double) -> (PoseFrame, PoseFit)? { run?.clipPose(at: seconds) }

    /// The paywall's hero: the dance video itself, with the dancer's pose at any moment of it (normalised to the video).
    var heroURL: URL? { dance?.videoURL }

    func heroPose(_ seconds: Double) -> PoseFrame? {
        guard let dance else { return nil }
        return (run?.drawTimeline ?? dance.timeline).frame(at: seconds)
    }

    /// The link on the share card: opens Posey on this dance with a score to beat.
    var link: URL {
        URL(string: "posey://d/\(code)?beat=\(summary?.total ?? 0)")!
    }

    /// Opened from a link: remember the score to beat and start the dance.
    func open(_ url: URL) {
        guard url.scheme == "posey" else { return }
        let beat = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "beat" })?.value.flatMap(Int.init)
        target = beat
        if let sample = trending.first?.item ?? items.first { pick(sample) }
    }

    var bestPose: PoseFrame? { summary?.bestMove.flatMap { dance?.timeline.frame(at: $0.time) } }
    var worstPose: PoseFrame? { summary?.worstMove.flatMap { dance?.timeline.frame(at: $0.time) } }

    /// Example friends for the demo board. A real run scores about 4,000 to 4,500, so these put the player second with first in reach.
    let friends: [BoardRow] = [
        BoardRow(id: "f1", name: "Maya", score: 4_600, isYou: false, imageName: "friend-1.jpg"),
        BoardRow(id: "f2", name: "Sadie", score: 2_300, isYou: false, imageName: "friend-2.jpg"),
        BoardRow(id: "f3", name: "Lena", score: 1_500, isYou: false, imageName: "friend-3.jpg"),
        BoardRow(id: "f4", name: "Ana", score: 700, isYou: false, imageName: "friend-4.jpg"),
    ]

    var board: [BoardRow] {
        var rows = friends
        if let target { rows.append(BoardRow(id: "challenger", name: "Challenger", score: target, isYou: false)) }
        return rows + [BoardRow(id: "you", name: "Peter", score: summary?.total ?? 0, isYou: true, imageName: "you.jpg")]
    }
}
