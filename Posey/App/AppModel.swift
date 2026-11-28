import SwiftUI
import PoseyCore
import PoseyLearn
import PoseyScore
import PoseyScreens

@MainActor
final class AppModel: ObservableObject {
    enum Stage { case pick, learning, dancing, results, challenge, board }

    @Published var stage: Stage = .pick
    @Published var items: [DanceItem] = []
    @Published var learnProgress: Double = 0
    @Published var run: DanceRun?
    @Published var summary: ScoreSummary?
    @Published var takeURL: URL?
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
        if let url = Bundle.main.url(forResource: "demo-dance", withExtension: "mp4") {
            items = [DanceItem(id: "sample", title: "Sample dance", url: url, isSample: true)]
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
        if let dance = learner.cached(for: item.url) {
            let moves = MoveFinder.moves(in: dance.timeline)
            learned[item.url] = (dance, moves)
            self.dance = dance; self.moves = moves
            startDance()
            return
        }
        learnProgress = 0
        stage = .learning
        let learner = self.learner
        let url = item.url
        learnTask = Task { [weak self] in
            let result: Result<LearnedDance, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    return .success(try await learner.learn(videoURL: url, silhouette: true) { p in
                        Task { @MainActor [weak self] in self?.learnProgress = p }
                    })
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
        run.onFinished = { [weak self] summary, url in
            self?.summary = summary
            self?.takeURL = url
            self?.stage = .results
        }
        self.run = run
        stage = .dancing
        run.start(record: recordTakes)
    }

    func backToPick() {
        learnTask?.cancel()
        run?.cancel()
        run = nil
        stage = .pick
    }

    var bestPose: PoseFrame? { summary?.bestMove.flatMap { dance?.timeline.frame(at: $0.time) } }
    var worstPose: PoseFrame? { summary?.worstMove.flatMap { dance?.timeline.frame(at: $0.time) } }

    /// Example friends for the demo board. Scores sit around a decent run so the climb is worth watching.
    let friends: [BoardRow] = [
        BoardRow(id: "f1", name: "Maya", score: 9_300, isYou: false, imageName: "friend-1.jpg"),
        BoardRow(id: "f2", name: "Sadie", score: 6_100, isYou: false, imageName: "friend-2.jpg"),
        BoardRow(id: "f3", name: "Lena", score: 3_900, isYou: false, imageName: "friend-3.jpg"),
        BoardRow(id: "f4", name: "Ana", score: 1_700, isYou: false, imageName: "friend-4.jpg"),
    ]

    var board: [BoardRow] {
        friends + [BoardRow(id: "you", name: "You", score: summary?.total ?? 0, isYou: true)]
    }
}
