#if canImport(UIKit)
import SwiftUI
import PoseyCore
import PoseyDesign

/// "Learning the moves": Posey, a progress bar and a percentage. `pose` animates the figure if given; without one,
/// Posey drifts slowly through the sample moves (held still under Reduce Motion).
public struct LearningScreen: View {
    public var progress: Double
    public var pose: PoseFrame?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(progress: Double, pose: PoseFrame?) {
        self.progress = progress; self.pose = pose
    }

    private var clamped: Double { min(1, max(0, progress)) }

    public var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: PoseyTheme.unit * 2)
            figure
                .frame(maxWidth: .infinity)
                .frame(minHeight: 240, maxHeight: 460)
            Spacer(minLength: PoseyTheme.unit * 3)
            VStack(alignment: .leading, spacing: PoseyTheme.unit * 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Learning the moves")
                        .font(PoseyTheme.displayFont(size: 30))
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: PoseyTheme.unit)
                    Text("\(Int((clamped * 100).rounded()))%")
                        .font(PoseyTheme.bodyFont(size: 20))
                        .monospacedDigit()
                        .foregroundStyle(PoseyTheme.ink.opacity(0.7))
                        .contentTransition(.numericText(value: clamped))
                }
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(PoseyTheme.line)
                        Capsule().fill(PoseyTheme.accent)
                            .frame(width: max(8, proxy.size.width * clamped))
                    }
                }
                .frame(height: 8)
            }
            .padding(.horizontal, PoseyTheme.unit * 3)
            .padding(.bottom, PoseyTheme.unit * 6)
            .animation(.easeOut(duration: 0.3), value: clamped)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Learning the moves")
            .accessibilityValue("\(Int((clamped * 100).rounded())) percent")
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

#Preview("Learning") {
    LearningScreen(progress: 0.62, pose: nil)
}

#Preview("Learning with pose") {
    LearningScreen(progress: 0.18, pose: PoseySamples.waistUpPoses[6])
}
#endif
