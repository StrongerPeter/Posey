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
                .onOpenURL { model.open($0) }
                .preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var sharing = false
    @State private var shareCard: UIImage?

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
                DanceScreen(run: run, target: model.target, onQuit: { model.quitDance() })
                    .id(ObjectIdentifier(run))
            }
        case .end:
            if let summary = model.summary {
                EndSequence(summary: summary, bestPose: model.bestPose, board: model.board,
                            code: model.code, link: model.link, takeReady: model.takeReady,
                            onCue: { cue in
                                SoundBoard.shared.play(cue: cue)
                                if cue == .cardShown { model.closeTake() }
                            },
                            onShare: { card in shareCard = card; sharing = true },
                            onBoard: { model.stage = .board },
                            onPractise: { model.practise() },
                            onAgain: { model.startDance() },
                            onPickAnother: { model.backToPick() })
            }
        case .board:
            BoardScreen(rows: model.board, onAgain: { model.startDance() }, onDone: { model.stage = .end })
        }
    }

    private var shareItems: [Any] {
        var items: [Any] = []
        if let url = model.takeURL { items.append(url) } else if let shareCard { items.append(shareCard) }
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
