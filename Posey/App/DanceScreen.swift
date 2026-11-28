import SwiftUI
import PoseyCore
import PoseyDesign
import PoseyScreens
import PoseyCamera

/// The camera with the silhouette over the person, and the score on top.
struct DanceScreen: View {
    @ObservedObject var run: DanceRun
    var onQuit: () -> Void

    var body: some View {
        ZStack {
            CameraPreview(camera: run.camera)
                .ignoresSafeArea()

            TimelineView(.animation) { _ in
                let t = max(0, run.songTime)
                let sinceEvent = t - run.lastEventAt
                let lit = sinceEvent >= 0 && sinceEvent < 0.4 ? run.lastEvent?.rating : nil
                let pose = run.dance.timeline.frame(at: min(t, run.endTime))
                ZStack {
                    silhouette(time: t, pose: pose, lit: lit)
                        .ignoresSafeArea()
                    DanceHUD(score: run.score, combo: run.combo, lastEvent: run.lastEvent,
                             progress: run.progress, upcoming: run.upcoming(after: t))
                }
            }

            if case .countdown(let n) = run.phase {
                CountdownOverlay(count: n)
            }
            if run.cameraDenied {
                Text("Allow the camera in Settings to dance.")
                    .font(PoseyTheme.bodyFont(size: 18))
                    .foregroundStyle(PoseyTheme.ink)
                    .padding()
            }
        }
        .overlay(alignment: .topLeading) {
            Button(action: onQuit) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(PoseyTheme.ink)
                    .frame(width: 36, height: 36)
                    .background(.black.opacity(0.35), in: Circle())
            }
            .padding(.leading, 16)
            .padding(.top, 64)
            .opacity(run.phase == .dancing ? 0 : 1)
            .accessibilityLabel("Close")
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    @ViewBuilder private func silhouette(time: Double, pose: PoseFrame, lit: Rating?) -> some View {
        let tint: Color = {
            switch lit {
            case .perfect: return PoseyTheme.perfect
            case .good: return PoseyTheme.good
            default: return PoseyTheme.silhouette
            }
        }()
        let mood: PoseyMood = lit == .perfect ? .happy : (lit == .miss ? .sad : .neutral)
        if let masks = run.dance.silhouette {
            SilhouetteCutout(masks: masks, time: time, pose: pose, fit: run.fit, tint: tint,
                             opacity: PoseyTheme.silhouetteOpacity, mood: mood)
        } else {
            SilhouetteFigure(pose: pose, fit: run.fit, tint: tint, opacity: PoseyTheme.silhouetteOpacity, mood: mood)
        }
    }
}
