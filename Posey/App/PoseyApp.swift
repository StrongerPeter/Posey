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
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var sharing = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                PoseyTheme.ground.ignoresSafeArea()
                content
            }
            .onAppear { model.screenAspect = geo.size.width / max(1, geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom) }
        }
        .sheet(isPresented: $sharing) {
            ShareSheet(items: shareItems)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.stage {
        case .pick:
            PickScreen(items: model.items, onPick: { model.pick($0) }, onAdd: { model.add($0) })
        case .learning:
            LearningScreen(progress: model.learnProgress, pose: nil)
        case .dancing:
            if let run = model.run {
                DanceScreen(run: run, onQuit: { model.backToPick() })
            }
        case .results:
            if let summary = model.summary {
                ResultsScreen(summary: summary, bestPose: model.bestPose, worstPose: model.worstPose, board: model.board,
                              onCue: { SoundBoard.shared.play(cue: $0) },
                              onChallenge: { model.stage = .challenge },
                              onAgain: { model.startDance() },
                              onPickAnother: { model.backToPick() })
            }
        case .challenge:
            ChallengeScreen(score: model.summary?.total ?? 0, code: model.code, pose: model.bestPose, videoURL: model.takeURL, friends: model.friends,
                            onShare: { sharing = true },
                            onBoard: { model.stage = .board },
                            onDone: { model.stage = .results })
        case .board:
            BoardScreen(rows: model.board, onAgain: { model.startDance() }, onDone: { model.backToPick() })
        }
    }

    private var shareItems: [Any] {
        let score = (model.summary?.total ?? 0).formatted(.number)
        var items: [Any] = ["Beat \(score) on Posey. Dance code \(model.code)"]
        if let url = model.takeURL { items.insert(url, at: 0) }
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
