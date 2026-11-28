import SwiftUI
import AVFoundation
import PoseyCore
import PoseyDesign
import PoseyScreens
import PoseyCamera

/// The camera with Posey over the person, the original video in a corner, and the score on top.
struct DanceScreen: View {
    @ObservedObject var run: DanceRun
    var target: Int? = nil
    var onQuit: () -> Void

    private var isPractice: Bool { run.practice != nil }

    var body: some View {
        ZStack {
            CameraPreview(camera: run.camera)
                .ignoresSafeArea()

            TimelineView(.animation) { _ in
                let t = max(0, run.songTime)
                let sinceEvent = (t - run.lastEventAt) / run.rate
                let lit = sinceEvent >= 0 && sinceEvent < PoseyTheme.silhouetteFlash ? run.lastEvent?.rating : nil
                let weak = sinceEvent >= 0 && sinceEvent < 0.7 ? (run.lastEvent?.weakLimbs ?? []) : []
                // Posey leads the music a little so you can follow rather than react.
                let pose = run.drawTimeline.frame(at: min(t + run.puppetLead * run.rate, run.endTime))
                ZStack {
                    // Nothing but the camera and the framing prompt until the person is in frame.
                    if case .framing = run.phase {
                        EmptyView()
                    } else {
                    silhouette(pose: pose, lit: lit, weak: weak)
                        .ignoresSafeArea()
                    if isPractice {
                        PracticeBar(lastEvent: run.lastEvent, onDone: onQuit)
                    } else {
                        DanceHUD(score: run.score, combo: run.combo, lastEvent: run.lastEvent,
                                 progress: run.progress, lane: lane(at: t), secondsPerGap: run.secondsPerGap)
                    }
                    }
                }
            }

            // The original dancer, small, top right under the combo.
            OriginalVideo(player: run.player)
                .aspectRatio(run.dance.timeline.aspect, contentMode: .fit)
                .frame(width: 104)
                .clipShape(RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous).strokeBorder(PoseyTheme.ink.opacity(0.8), lineWidth: 2))
                .shadow(color: PoseyTheme.videoShadow, radius: PoseyTheme.videoShadowRadius, y: PoseyTheme.videoShadowY)
                .padding(.trailing, PoseyTheme.margin)
                .padding(.top, 76)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

            switch run.phase {
            case .framing(let ready):
                FramingOverlay(ready: ready, hint: "Step back so I can see your arms")
            case .countdown(let n):
                CountdownOverlay(count: n)
                if let target {
                    Text("Beat \(target.formatted(.number))")
                        .font(PoseyTheme.displayFont(size: PoseyTheme.titleSize))
                        .foregroundStyle(PoseyTheme.ink)
                        .shadow(color: PoseyTheme.videoShadow, radius: PoseyTheme.videoShadowRadius, y: PoseyTheme.videoShadowY)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 120)
                }
            default:
                EmptyView()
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

    private func silhouette(pose: PoseFrame, lit: Rating?, weak: [Limb]) -> some View {
        let tint: Color = lit == .perfect ? PoseyTheme.perfect : (lit == .good ? PoseyTheme.good : PoseyTheme.silhouette)
        let opacity: Double = {
            switch lit {
            case .perfect, .good: return PoseyTheme.silhouetteFlashOpacity
            case .miss: return PoseyTheme.silhouetteMissOpacity
            case nil: return PoseyTheme.silhouetteOpacity
            }
        }()
        var glow: [Limb: Color] = [:]
        for limb in weak { glow[limb] = PoseyTheme.miss }
        return SilhouetteFigure(pose: pose, fit: run.fit, tint: tint, opacity: opacity, limbGlow: glow)
    }
}

/// The dance video itself, playing from the run's player.
struct OriginalVideo: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}
