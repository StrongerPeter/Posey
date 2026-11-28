#if canImport(UIKit)
import SwiftUI
import UIKit
import PoseyCore
import PoseyDesign

/// "Learning the moves": the scanning screen, shown while Vision reads the dance video.
/// The video frame being read sits on a tilted card. When the dancer is first seen, Posey is built on them limb by
/// limb, then follows them for the rest of the read while the video fades back and Posey takes over. Each time the
/// dancer reaches a clearly new pose it is caught: the card snaps, a pictogram drops into the tray and a notch is
/// left on the progress bar. Progress shown is the real progress. All motion is a function of elapsed time; under
/// Reduce Motion everything simply appears.
public struct LearningScreen: View {
    public var progress: Double
    public var pose: PoseFrame?
    /// The video frame Vision is reading.
    public var frame: CGImage?
    public var frameIndex: Int
    public var frameCount: Int
    /// Width over height of the video. Used until a frame arrives; after that the frame's own shape is used.
    public var aspect: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    /// Seconds after `start` at which a dancer was first seen.
    @State private var foundAt: Double?
    @State private var caught: [Caught] = []

    public init(progress: Double, pose: PoseFrame?, frame: CGImage? = nil, frameIndex: Int = 0, frameCount: Int = 0,
                aspect: Double = 9.0 / 16.0) {
        self.progress = progress; self.pose = pose; self.frame = frame
        self.frameIndex = frameIndex; self.frameCount = frameCount; self.aspect = aspect
    }

    struct Caught: Identifiable, Equatable {
        var id: Int
        var pose: PoseFrame
        var at: Double
        var progress: Double
    }

    private var clamped: Double { min(1, max(0, progress)) }
    private var percent: Int { Int((clamped * 100).rounded()) }
    private var cardAspect: Double {
        if let frame, frame.height > 0 { return Double(frame.width) / Double(frame.height) }
        return aspect > 0 ? aspect : 9.0 / 16.0
    }

    public var body: some View {
        Group {
            if reduceMotion {
                content(t: Scan.settled, tickerT: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    let t = context.date.timeIntervalSince(start)
                    content(t: t, tickerT: t)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PoseyTheme.ground.ignoresSafeArea())
        .onChange(of: pose, initial: true) { _, new in note(new) }
    }

    // MARK: What has been found

    /// Called for every pose reported: marks the first sighting, and catches a pose when it is clearly new.
    private func note(_ pose: PoseFrame?) {
        guard let pose, Scan.hasBody(pose) else { return }
        let now = Date().timeIntervalSince(start)
        guard let foundAt else { self.foundAt = now; return }
        // Nothing is caught until Posey has been built.
        guard reduceMotion || now >= foundAt + Scan.lock else { return }
        if let last = caught.last {
            guard now - last.at >= Scan.catchGap, Scan.distance(pose, last.pose, aspect: cardAspect) >= Scan.catchDistance else { return }
        }
        caught.append(Caught(id: caught.count, pose: pose, at: now, progress: clamped))
    }

    // MARK: Layout

    private func content(t: Double, tickerT: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Learning\nthe moves")
                .font(PoseyTheme.displayFont(size: 34))
                .foregroundStyle(PoseyTheme.ink)
                .lineSpacing(-4)
                .fixedSize(horizontal: false, vertical: true)
                .minimumScaleFactor(0.7)
                .padding(.top, PoseyTheme.unit * 2)
                .padding(.horizontal, PoseyTheme.margin)

            card(t: t)
                .padding(.horizontal, PoseyTheme.margin + PoseyTheme.unit * 3)
                .padding(.vertical, PoseyTheme.unit * 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    // Clipped to the screen's width so the oversized ticker never widens the layout.
                    Color.clear.overlay {
                        Ticker(text: "WATCH · COPY · DANCE · ", t: tickerT, speed: 40,
                               font: PoseyTheme.displayFont(size: 64), colour: PoseyTheme.line)
                            .frame(width: 900)
                            .rotationEffect(.degrees(PoseyTheme.ratingTilt))
                    }
                    .clipped()
                }

            footer(t: t)
                .padding(.horizontal, PoseyTheme.margin)
                .padding(.bottom, PoseyTheme.unit * 3)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Learning the moves")
        .accessibilityValue(frameCount > 0 ? "\(percent) percent. Frame \(min(frameIndex, frameCount)) of \(frameCount)" : "\(percent) percent")
    }

    // MARK: The card

    private func card(t: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        let sinceFound = foundAt.map { t - $0 }
        let built = sinceFound.map { Scan.clamp(($0 - Scan.lock) / 0.25) } ?? 0
        let catchAge = caught.last.map { max(0, t - $0.at) } ?? Scan.settled
        let lockAge = sinceFound.map { $0 - Scan.lock } ?? -1
        // The snap: a short punch on every catch and when Posey locks on.
        let punch = 0.03 * exp(-catchAge * 10) + (lockAge >= 0 ? 0.05 * exp(-lockAge * 9) * cos(lockAge * 22) : 0)
        let flash = max(exp(-catchAge * 7), lockAge >= 0 ? exp(-lockAge * 5) : 0)
        let body = pose.flatMap { Scan.hasBody($0) ? $0 : nil }

        return Color.clear
            .aspectRatio(CGFloat(cardAspect), contentMode: .fit)
            .overlay {
                ZStack {
                    PoseyTheme.card
                    if let frame {
                        // The dancer fades back as Posey takes over.
                        FrameImage(image: frame).equatable()
                            .opacity(0.9 - 0.45 * clamped)
                    }
                    if let body, let sinceFound {
                        PuppetLayer(pose: Scan.revealed(body, age: sinceFound), opacity: 0.55 + 0.35 * clamped).equatable()
                            .opacity(0.35 + 0.65 * built)
                        Canvas { context, size in Scan.drawJoints(body, age: sinceFound, in: context, size: size) }
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(PoseyTheme.line, lineWidth: 1))
            .overlay(shape.strokeBorder(PoseyTheme.ink, lineWidth: 3).opacity(min(1, flash)))
            .background {
                // Hard offset shadow in Posey pink: it grows in as the dancer is found.
                shape.fill(PoseyTheme.silhouette)
                    .offset(x: PoseyTheme.unit * built, y: PoseyTheme.unit * built)
            }
            .background {
                if let foundAt {
                    ShardBurst(t: t, bursts: [ShardBurst.Burst(start: foundAt + Scan.lock, count: 46, power: 0.9, seed: 11)])
                        .frame(width: 900, height: 900)
                }
            }
            .overlay(alignment: .topLeading) {
                chip(t: t).offset(x: -PoseyTheme.unit * 2, y: -PoseyTheme.unit * 2)
            }
            .scaleEffect(1 + punch)
            .rotationEffect(.degrees(PoseyTheme.ratingTilt / 3))
            .transaction { $0.animation = nil }
    }

    /// The status sticker on the card's corner. It pops each time its words change.
    private func chip(t: Double) -> some View {
        let sinceFound = foundAt.map { t - $0 }
        let text: String, pink: Bool, since: Double
        if clamped >= 1 {
            (text, pink, since) = ("Got it", true, Scan.settled)
        } else if let s = sinceFound, s >= Scan.lock + 1.4 {
            (text, pink, since) = ("Copying the moves", false, s - Scan.lock - 1.4)
        } else if let s = sinceFound, s >= Scan.lock {
            (text, pink, since) = ("Dancer found", true, s - Scan.lock)
        } else if frame != nil || pose != nil {
            (text, pink, since) = ("Finding the dancer", false, Scan.settled)
        } else {
            (text, pink, since) = ("Opening the video", false, Scan.settled)
        }
        let pop = 0.7 + 0.3 * Ease.back(Scan.clamp(since / 0.28))
        return Text(text)
            .font(PoseyTheme.displayFont(size: 15))
            .foregroundStyle(PoseyTheme.onAccent)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, PoseyTheme.unit * 1.5)
            .padding(.vertical, PoseyTheme.unit)
            .background {
                Capsule().fill(PoseyTheme.ratingShadow).offset(y: PoseyTheme.ratingShadowY + 1)
                Capsule().fill(pink ? PoseyTheme.silhouette : PoseyTheme.ink)
            }
            .scaleEffect(pop)
            .rotationEffect(.degrees(PoseyTheme.ratingTilt))
    }

    // MARK: Percentage, tray and bar

    private func footer(t: Double) -> some View {
        VStack(alignment: .leading, spacing: PoseyTheme.unit * 2) {
            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: PoseyTheme.unit) {
                    ZStack {
                        Text("\(percent)%").foregroundStyle(PoseyTheme.silhouette)
                            .offset(x: PoseyTheme.ratingShadowY, y: PoseyTheme.ratingShadowY + 1)
                        Text("\(percent)%").foregroundStyle(PoseyTheme.ink)
                    }
                    .font(PoseyTheme.displayFont(size: 52))
                    .lineLimit(1)
                    .fixedSize()
                    .rotationEffect(.degrees(PoseyTheme.ratingTilt), anchor: .bottomLeading)
                    Text(frameCount > 0 ? "Frame \(min(frameIndex, frameCount).grouped) of \(frameCount.grouped)" : " ")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize))
                        .monospacedDigit()
                        .foregroundStyle(PoseyTheme.inkMuted)
                        .lineLimit(1)
                }
                .zIndex(1)
                Spacer(minLength: PoseyTheme.unit)
                VStack(alignment: .trailing, spacing: PoseyTheme.unit) {
                    tray(t: t)
                    Text(caught.isEmpty ? " " : (caught.count == 1 ? "1 pose caught" : "\(caught.count.grouped) poses caught"))
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize))
                        .monospacedDigit()
                        .foregroundStyle(PoseyTheme.inkMuted)
                        .lineLimit(1)
                }
            }
            bar
        }
    }

    /// The poses caught so far, newest on the right. A new one drops in from the card and the rest step left.
    private func tray(t: Double) -> some View {
        let slot = Scan.pictogram.width + PoseyTheme.unit
        let newestAge = caught.last.map { max(0, t - $0.at) } ?? Scan.settled
        let step = 1 - Ease.out(Scan.clamp(newestAge / 0.3))
        let tilts: [Double] = [-5, 4, -3, 6]
        return ZStack(alignment: .trailing) {
            ForEach(caught.suffix(5)) { item in
                let rank = Double(caught.count - 1 - item.id)
                let shown = rank == 0 ? 0 : rank - step
                let drop = rank == 0 ? Ease.back(Scan.clamp(newestAge / 0.4)) : 1
                Pictogram(pose: item.pose, aspect: cardAspect).equatable()
                    .rotationEffect(.degrees(tilts[item.id % tilts.count]))
                    .scaleEffect(1 + 1.3 * (1 - drop))
                    .offset(x: -shown * slot - 30 * (1 - drop), y: -150 * (1 - drop))
                    .opacity(Scan.clamp((3.6 - shown) / 0.6) * (rank == 0 ? Scan.clamp(newestAge / 0.1) : 1))
                    .zIndex(rank == 0 ? 1 : 0)
            }
        }
        .frame(width: slot * 3.5, height: Scan.pictogram.height, alignment: .trailing)
    }

    /// Real progress, with a notch where each pose was caught.
    private var bar: some View {
        let height = PoseyTheme.unit * 1.5
        return GeometryReader { proxy in
            let w = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(PoseyTheme.line)
                Capsule().fill(PoseyTheme.silhouette)
                    .frame(width: max(height, w * clamped))
                    .animation(reduceMotion ? nil : .linear(duration: PoseyTheme.quick), value: clamped)
                ForEach(caught) { item in
                    Circle().fill(PoseyTheme.onAccent)
                        .frame(width: height / 2, height: height / 2)
                        .offset(x: min(w - height * 0.75, max(height / 4, w * item.progress - height * 0.75)))
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - Pieces

/// The video frame. Equatable on the image itself so it is only redrawn when a new frame arrives.
private struct FrameImage: View, Equatable {
    let image: CGImage
    static func == (a: FrameImage, b: FrameImage) -> Bool { a.image === b.image }
    var body: some View {
        Image(decorative: image, scale: 1).resizable().scaledToFill()
    }
}

/// Posey over the frame. Equatable so the (costly) figure is only redrawn when the pose changes, not every tick.
private struct PuppetLayer: View, Equatable {
    let pose: PoseFrame
    let opacity: Double
    var body: some View {
        SilhouetteFigure(pose: pose, fit: .identity, tint: PoseyTheme.silhouette, opacity: opacity)
    }
}

/// One caught pose, as a small card.
private struct Pictogram: View, Equatable {
    let pose: PoseFrame
    let aspect: Double
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
        FittedFigure(pose: pose, tint: PoseyTheme.silhouette, opacity: 1, framing: .bounds, sourceAspect: aspect)
            .frame(width: Scan.pictogram.width, height: Scan.pictogram.height)
            .background(shape.fill(PoseyTheme.card))
            .overlay(shape.strokeBorder(PoseyTheme.line, lineWidth: 1))
    }
}

/// Timings and the small sums behind the scan.
private enum Scan {
    /// A time long after everything has finished animating (used under Reduce Motion).
    static let settled = 1_000.0
    /// Seconds between one joint being found and the next.
    static let jointStep = 0.085
    /// The order Posey is built in: head and shoulders, hips, arms, then legs.
    static let order: [Joint] = [.neck, .nose, .leftShoulder, .rightShoulder, .root, .leftHip, .rightHip,
                                 .leftElbow, .rightElbow, .leftWrist, .rightWrist,
                                 .leftKnee, .rightKnee, .leftAnkle, .rightAnkle]
    /// Seconds from first seeing the dancer to Posey being whole.
    static let lock = Double(order.count) * jointStep + 0.1
    /// A pose is caught when it is at least this far (in shoulder widths, averaged over the arms and head) from the
    /// last one caught, and at least `catchGap` seconds after it.
    static let catchDistance = 0.55
    static let catchGap = 0.5
    static let pictogram = CGSize(width: PoseyTheme.pictogramWidth, height: PoseyTheme.pictogramHeight)

    static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }

    static func hasBody(_ pose: PoseFrame) -> Bool {
        pose.seen(.leftShoulder) != nil && pose.seen(.rightShoulder) != nil
    }

    /// The pose with only the joints found so far, so Posey is drawn limb by limb.
    static func revealed(_ pose: PoseFrame, age: Double) -> PoseFrame {
        guard age < lock else { return pose }
        let n = max(0, Int(age / jointStep))
        let known = Set(order.prefix(n))
        return PoseFrame(time: pose.time, joints: pose.joints.filter { known.contains($0.key) })
    }

    private static let bones: [(Joint, Joint)] = [
        (.neck, .nose), (.leftShoulder, .rightShoulder), (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist), (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .rightHip), (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
    ]

    /// The joints as pins: each lands big and settles small, a little before its limb is drawn.
    static func drawJoints(_ pose: PoseFrame, age: Double, in context: GraphicsContext, size: CGSize) {
        var landed: [Joint: Double] = [:]
        for (i, joint) in order.enumerated() {
            let since = age - (Double(i) * jointStep - jointStep * 0.6)
            if since >= 0 { landed[joint] = since }
        }
        func pt(_ j: Joint) -> CGPoint? {
            guard landed[j] != nil else { return nil }
            return pose.seen(j).map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        }
        var lines = Path()
        for (a, b) in bones {
            guard let p = pt(a), let q = pt(b) else { continue }
            lines.move(to: p); lines.addLine(to: q)
        }
        context.stroke(lines, with: .color(PoseyTheme.ink.opacity(0.45)), lineWidth: 1.5)
        for joint in order {
            guard let p = pt(joint), let since = landed[joint] else { continue }
            let r = 2.5 + 6 * exp(-since * 9)
            let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            context.fill(dot, with: .color(PoseyTheme.ink))
            context.stroke(dot, with: .color(PoseyTheme.ground), lineWidth: 1)
        }
    }

    /// How different two poses are: the average distance moved by the wrists, elbows and head, measured from the
    /// neck (so walking across the frame does not count), in shoulder widths.
    static func distance(_ a: PoseFrame, _ b: PoseFrame, aspect: Double) -> Double {
        func point(_ f: PoseFrame, _ j: Joint) -> CGPoint? { f.seen(j).map { CGPoint(x: $0.x * aspect, y: $0.y) } }
        func centre(_ f: PoseFrame) -> (CGPoint, Double)? {
            guard let l = point(f, .leftShoulder), let r = point(f, .rightShoulder) else { return nil }
            let width = hypot(l.x - r.x, l.y - r.y)
            guard width > 0.0001 else { return nil }
            return (CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2), width)
        }
        guard let (ca, wa) = centre(a), let (cb, wb) = centre(b) else { return 0 }
        var total = 0.0, count = 0
        for joint in [Joint.leftWrist, .rightWrist, .leftElbow, .rightElbow, .nose, .leftKnee, .rightKnee] {
            guard let p = point(a, joint), let q = point(b, joint) else { continue }
            total += hypot((p.x - ca.x) / wa - (q.x - cb.x) / wb, (p.y - ca.y) / wa - (q.y - cb.y) / wb)
            count += 1
        }
        return count >= 2 ? total / Double(count) : 0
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
