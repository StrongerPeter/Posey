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

    // Posey's entrance: grows out of the person on 3, bounces on 2 and 1.
    @State private var entrance: CGFloat = 0.2
    @State private var entranceOpacity: Double = 0
    @State private var showGo = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            CameraPreview(camera: run.camera)
                .ignoresSafeArea()

            TimelineView(.animation) { _ in
                let t = max(0, run.songTime)
                let sinceEvent = (t - run.lastEventAt) / run.rate
                let lit = sinceEvent >= 0 && sinceEvent < PoseyTheme.silhouetteFlash ? run.lastEvent?.rating : nil
                let weak = sinceEvent >= 0 && sinceEvent < 0.5 && run.lastEvent?.rating != .perfect ? (run.lastEvent?.weakLimbs ?? []) : []
                // Posey leads the music a little so you can follow rather than react.
                let pose = run.drawTimeline.frame(at: min(t + run.puppetLead * run.rate, run.endTime))
                ZStack {
                    // Nothing but the camera and the framing prompt until the person is in frame.
                    if case .framing = run.phase {
                        EmptyView()
                    } else {
                    silhouette(pose: pose, lit: lit, weak: weak)
                        .scaleEffect(entrance, anchor: chest(of: pose))
                        .opacity(entranceOpacity)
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
                FramingOverlay(ready: ready, hint: "Step into Posey")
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
                if showGo { CountdownOverlay(count: 0) }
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
            .opacity(run.phase == .dancing || run.phase == .finished ? 0 : 1)
            .accessibilityLabel("Close")
        }
        .onChange(of: run.phase) { _, phase in
            switch phase {
            case .countdown(3):
                if reduceMotion {
                    entrance = 1
                    withAnimation(.easeOut(duration: 0.3)) { entranceOpacity = 1 }
                } else {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.62)) { entrance = 1 }
                    withAnimation(.easeOut(duration: 0.25)) { entranceOpacity = 1 }
                }
            case .countdown:
                guard !reduceMotion else { break }
                withAnimation(.easeOut(duration: 0.09)) { entrance = 1.04 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                    withAnimation(.easeIn(duration: 0.09)) { entrance = 1 }
                }
            case .dancing:
                entrance = 1; entranceOpacity = 1
                showGo = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    withAnimation(.easeOut(duration: 0.15)) { showGo = false }
                }
            default:
                break
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }

    /// Where the person's chest is on screen, as a unit point: Posey grows from there.
    private func chest(of pose: PoseFrame) -> UnitPoint {
        guard let l = pose.seen(.leftShoulder), let r = pose.seen(.rightShoulder) else { return .center }
        let a = run.fit.apply(l), b = run.fit.apply(r)
        return UnitPoint(x: min(1, max(0, (a.x + b.x) / 2)), y: min(1, max(0, (a.y + b.y) / 2 + 0.03)))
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
        // Only arms light up: a lit head is a white disc over the person's face.
        for limb in weak where limb != .head && limb != .shoulders { glow[limb] = PoseyTheme.miss }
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
