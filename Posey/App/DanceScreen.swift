import SwiftUI
import PoseyCore
import PoseyDesign
import PoseyScreens
import PoseyCamera

/// The camera with the silhouette over the person, and the score on top.
struct DanceScreen: View {
    @ObservedObject var run: DanceRun
    var target: Int? = nil
    var onQuit: () -> Void

    var body: some View {
        ZStack {
            CameraPreview(camera: run.camera)
                .ignoresSafeArea()

            TimelineView(.animation) { _ in
                let t = max(0, run.songTime)
                let sinceEvent = t - run.lastEventAt
                let lit = sinceEvent >= 0 && sinceEvent < PoseyTheme.silhouetteFlash ? run.lastEvent?.rating : nil
                let pose = run.dance.timeline.frame(at: min(t, run.endTime))
                ZStack {
                    silhouette(time: t, pose: pose, lit: lit)
                        .ignoresSafeArea()
                    DanceHUD(score: run.score, combo: run.combo, lastEvent: run.lastEvent,
                             progress: run.progress, lane: lane(at: t), secondsPerGap: run.secondsPerGap)
                }
            }

            if case .countdown(let n) = run.phase {
                CountdownOverlay(count: n)
                if let target {
                    Text("Beat \(target.formatted(.number))")
                        .font(PoseyTheme.displayFont(size: PoseyTheme.titleSize))
                        .foregroundStyle(PoseyTheme.ink)
                        .shadow(color: PoseyTheme.videoShadow, radius: PoseyTheme.videoShadowRadius, y: PoseyTheme.videoShadowY)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 120)
                }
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

    private func lane(at t: Double) -> [LaneMove] {
        var out: [LaneMove] = []
        for (i, move) in run.moves.enumerated() where move.time > t - 0.15 {
            out.append(LaneMove(id: move.index, pose: run.movePoses[i], previousPose: i > 0 ? run.movePoses[i - 1] : nil, secondsUntil: move.time - t))
            if out.count == 7 { break }
        }
        return out
    }

    @ViewBuilder private func silhouette(time: Double, pose: PoseFrame, lit: Rating?) -> some View {
        let tint: Color = lit == .perfect ? PoseyTheme.perfect : (lit == .good ? PoseyTheme.good : PoseyTheme.silhouette)
        let opacity: Double = {
            switch lit {
            case .perfect, .good: return PoseyTheme.silhouetteFlashOpacity
            case .miss: return PoseyTheme.silhouetteMissOpacity
            case nil: return PoseyTheme.silhouetteOpacity
            }
        }()
        let mood: PoseyMood = .neutral
        if let masks = run.dance.silhouette {
            SilhouetteCutout(masks: masks, time: time, pose: pose, fit: run.fit, tint: tint,
                             opacity: opacity, mood: mood)
        } else {
            SilhouetteFigure(pose: pose, fit: run.fit, tint: tint, opacity: opacity, mood: mood)
        }
    }
}
