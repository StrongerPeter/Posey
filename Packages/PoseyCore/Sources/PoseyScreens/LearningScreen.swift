#if canImport(UIKit)
import SwiftUI
import UIKit
import PoseyCore
import PoseyDesign

/// "Learning the moves": Posey, a progress bar and a percentage. `pose` animates the figure if given; without one,
/// Posey drifts slowly through the sample moves (held still under Reduce Motion).
public struct LearningScreen: View {
    public var progress: Double
    public var pose: PoseFrame?
    /// The video frame Vision is reading. When given, the screen shows it with the joints and Posey forming on it.
    public var frame: CGImage?
    public var frameIndex: Int
    public var frameCount: Int
    /// Width over height of the video.
    public var aspect: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(progress: Double, pose: PoseFrame?, frame: CGImage? = nil, frameIndex: Int = 0, frameCount: Int = 0,
                aspect: Double = 9.0 / 16.0) {
        self.progress = progress; self.pose = pose; self.frame = frame
        self.frameIndex = frameIndex; self.frameCount = frameCount; self.aspect = aspect
    }

    private var clamped: Double { min(1, max(0, progress)) }
    private var percent: Int { Int((clamped * 100).rounded()) }

    public var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: PoseyTheme.unit * 2)
            if let frame {
                ReadingCard(frame: frame, pose: pose, aspect: aspect, reduceMotion: reduceMotion)
                    .padding(.horizontal, PoseyTheme.margin)
            } else {
                figure
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 240, maxHeight: 460)
            }
            Spacer(minLength: PoseyTheme.unit * 3)
            VStack(alignment: .leading, spacing: PoseyTheme.unit * 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Learning the moves")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.titleSize, weight: .bold))
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: PoseyTheme.unit)
                    if frameCount > 0 {
                        Text("Frame \(min(frameIndex, frameCount).grouped) of \(frameCount.grouped)")
                            .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize))
                            .monospacedDigit()
                            .foregroundStyle(PoseyTheme.inkMuted)
                            .lineLimit(1)
                    } else {
                        Text("\(percent)%")
                            .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(PoseyTheme.inkMuted)
                            .contentTransition(.numericText(value: clamped))
                    }
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(PoseyTheme.line)
                        Capsule().fill(PoseyTheme.ink)
                            .frame(width: max(PoseyTheme.progressHeight, proxy.size.width * clamped))
                    }
                }
                .frame(height: PoseyTheme.progressHeight)
            }
            .padding(.horizontal, PoseyTheme.margin)
            .padding(.bottom, PoseyTheme.unit * 6)
            .animation(.easeOut(duration: PoseyTheme.standard), value: clamped)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Learning the moves")
            .accessibilityValue(frameCount > 0 ? "Frame \(frameIndex) of \(frameCount)" : "\(percent) percent")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PoseyTheme.ground.ignoresSafeArea())
    }

    @ViewBuilder private var figure: some View {
        if let pose {
            FittedFigure(pose: pose, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity, framing: .steady)
        } else if reduceMotion {
            FittedFigure(pose: PoseySamples.poses[3], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity, framing: .steady)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                FittedFigure(pose: Self.drift(at: context.date.timeIntervalSinceReferenceDate),
                             tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity, framing: .steady)
            }
        }
    }

    /// Moves through the samples: a beat of about a second each, eased, holding at each pose.
    private static func drift(at seconds: Double) -> PoseFrame {
        let poses = PoseySamples.poses
        let beat = 1.1
        let n = poses.count
        let step = Int(seconds / beat)
        let phase = (seconds / beat) - Double(step)
        let a = poses[((step % n) + n) % n], b = poses[(((step + 1) % n) + n) % n]
        let t = min(1, phase / 0.6)
        let eased = t * t * (3 - 2 * t)
        return PoseySamples.blend(a, b, eased)
    }
}

/// The video frame being read, dimmed, with the detected joints as dots and lines and Posey forming over them,
/// and a faint scan line sweeping down. Redrawn many times a second: no implicit animation.
private struct ReadingCard: View {
    let frame: CGImage
    let pose: PoseFrame?
    let aspect: Double
    let reduceMotion: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        Color.clear
            .aspectRatio(CGFloat(aspect), contentMode: .fit)
            .overlay {
                ZStack(alignment: .top) {
                    PoseyTheme.card
                    Image(decorative: frame, scale: 1).resizable().scaledToFill().opacity(0.45)
                    if let pose {
                        Canvas { context, size in Self.drawJoints(pose, in: context, size: size) }
                        SilhouetteFigure(pose: pose, fit: .identity, tint: PoseyTheme.silhouette, opacity: 0.55)
                    }
                    if !reduceMotion {
                        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                            GeometryReader { proxy in
                                let t = context.date.timeIntervalSinceReferenceDate / 1.2
                                Rectangle().fill(PoseyTheme.ink.opacity(0.35))
                                    .frame(height: 2)
                                    .offset(y: CGFloat(t - floor(t)) * proxy.size.height)
                            }
                        }
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(PoseyTheme.line, lineWidth: 1))
            .transaction { $0.animation = nil }
            .accessibilityHidden(true)
    }

    private static let bones: [(Joint, Joint)] = [
        (.leftShoulder, .rightShoulder), (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist), (.neck, .nose),
        (.leftHip, .rightHip), (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
    ]

    private static func drawJoints(_ pose: PoseFrame, in context: GraphicsContext, size: CGSize) {
        func pt(_ j: Joint) -> CGPoint? { pose.seen(j).map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) } }
        var lines = Path()
        for (a, b) in bones {
            guard let p = pt(a), let q = pt(b) else { continue }
            lines.move(to: p); lines.addLine(to: q)
        }
        context.stroke(lines, with: .color(PoseyTheme.silhouette), lineWidth: 1.5)
        for j in Joint.allCases {
            guard let p = pt(j) else { continue }
            context.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(PoseyTheme.ink))
        }
    }
}

#Preview("Learning") {
    LearningScreen(progress: 0.62, pose: nil)
}

#Preview("Learning with pose") {
    LearningScreen(progress: 0.18, pose: PoseySamples.waistUpPoses[6])
}
#Preview("Learning, reading a frame") {
    LearningScreen(progress: 0.62, pose: PoseySamples.waistUpPoses[3], frame: PreviewFrame.image,
                   frameIndex: 336, frameCount: 540)
}

private enum PreviewFrame {
    static let image: CGImage = {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 160))
        return r.image { ctx in
            UIColor.darkGray.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 90, height: 160))
        }.cgImage!
    }()
}
#endif
