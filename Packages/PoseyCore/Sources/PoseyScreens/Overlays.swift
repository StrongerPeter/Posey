#if canImport(UIKit)
import SwiftUI
import PoseyCore
import PoseyDesign

/// The rating word over the camera: pops in to `ratingPopScale`, settles to 1, holds, fades, each time
/// `lastEvent?.moveIndex` changes. Reduce Motion: fade only. A fixed slot, so nothing moves when the word appears.
struct RatingPop: View {
    var lastEvent: ScoreEvent?
    var alignment: Alignment = .center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rating: Rating?
    @State private var scale: CGFloat = 1
    @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            if let rating {
                HardShadowText(text: rating.word, font: PoseyTheme.displayFont(size: PoseyTheme.ratingWordSize), colour: rating.colour)
                    .opacity(rating == .miss ? PoseyTheme.missWordOpacity : 1)
                    .scaleEffect(scale, anchor: alignment == .leading ? .leading : .center)
                    .opacity(opacity)
                    .overVideo()
            }
        }
        .frame(maxWidth: .infinity, minHeight: PoseyTheme.ratingWordSize * 1.6, alignment: alignment)
        .accessibilityHidden(true)
        .task(id: lastEvent?.moveIndex) { await pop() }
    }

    @MainActor private func pop() async {
        guard let event = lastEvent else { return }
        rating = event.rating
        if reduceMotion {
            scale = 1
            withAnimation(.easeOut(duration: PoseyTheme.ratingPopIn)) { opacity = 1 }
            try? await Task.sleep(for: .seconds(PoseyTheme.ratingPopIn + PoseyTheme.ratingHold))
        } else {
            scale = 0.6
            opacity = 0
            withAnimation(.easeOut(duration: PoseyTheme.ratingPopIn)) {
                scale = PoseyTheme.ratingPopScale
                opacity = 1
            }
            try? await Task.sleep(for: .seconds(PoseyTheme.ratingPopIn))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: PoseyTheme.ratingPopIn)) { scale = 1 }
            try? await Task.sleep(for: .seconds(PoseyTheme.ratingHold))
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeIn(duration: PoseyTheme.ratingFadeOut)) { opacity = 0 }
    }
}

/// Shown over the camera before the countdown: a rounded head-and-arms guide in faint `ink` that turns `perfect`
/// mint when `ready`, and one line at the top third: `hint` while not ready, "Got you" when ready.
public struct FramingOverlay: View {
    public var ready: Bool
    public var hint: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(ready: Bool, hint: String) {
        self.ready = ready; self.hint = hint
    }

    public var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let colour = ready ? PoseyTheme.perfect : PoseyTheme.ink.opacity(0.9)
            let inset: CGFloat = ready && !reduceMotion ? 40 : 28
            let frame = CGRect(x: inset, y: h * 0.22 + (inset - 28), width: w - inset * 2, height: h * 0.56 - (inset - 28) * 2)
            ZStack {
                CornerBrackets(length: min(frame.width, frame.height) * 0.16, radius: PoseyTheme.radius)
                    .stroke(colour, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .shadow(color: PoseyTheme.videoShadow, radius: PoseyTheme.videoShadowRadius, x: 0, y: PoseyTheme.videoShadowY)

                // Posey waits in the frame, breathing; turns mint and fades out when ready.
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: ready || reduceMotion)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let breath = reduceMotion || ready ? 1 : 1 + 0.015 * (1 - cos(2 * .pi * t / 1.6))
                    FittedFigure(pose: PoseySamples.waistUpPoses[1], tint: ready ? PoseyTheme.perfect : PoseyTheme.silhouette,
                                 opacity: PoseyTheme.silhouetteMissOpacity, framing: .steady)
                        .frame(width: frame.width, height: frame.height * 0.7)
                        .scaleEffect(breath)
                }
                .position(x: frame.midX, y: frame.midY)
                .opacity(ready ? 0 : 1)
                .animation(.easeOut(duration: 0.25), value: ready)

                Text(ready ? "Got you" : hint)
                    .font(ready ? PoseyTheme.displayFont(size: PoseyTheme.titleSize)
                                : PoseyTheme.bodyFont(size: PoseyTheme.titleSize * 0.8, weight: .bold))
                    .foregroundStyle(ready ? PoseyTheme.perfect : PoseyTheme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, PoseyTheme.margin * 2)
                    .overVideo()
                    .shadow(color: PoseyTheme.videoShadow, radius: PoseyTheme.videoShadowRadius * 2)
                    .contentTransition(.opacity)
                    .frame(width: frame.width)
                    .position(x: frame.midX, y: frame.maxY - frame.height / 6)
            }
            .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard) : .spring(response: 0.4, dampingFraction: 0.6), value: ready)
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(ready ? "Got you" : hint)
    }
}

/// Four rounded viewfinder corners in their frame.
private struct CornerBrackets: Shape {
    var length: CGFloat
    var radius: CGFloat

    func path(in r: CGRect) -> Path {
        var p = Path()
        let l = length, c = min(radius, l)
        // Top left, top right, bottom right, bottom left: each an L with a rounded corner.
        p.move(to: CGPoint(x: r.minX, y: r.minY + l))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + l, y: r.minY), radius: c)
        p.addLine(to: CGPoint(x: r.minX + l, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - l, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + l), radius: c)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + l))
        p.move(to: CGPoint(x: r.maxX, y: r.maxY - l))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - l, y: r.maxY), radius: c)
        p.addLine(to: CGPoint(x: r.maxX - l, y: r.maxY))
        p.move(to: CGPoint(x: r.minX + l, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - l), radius: c)
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - l))
        return p
    }
}

/// Chrome for the half-speed practice loop over the camera: a "Practice · 0.5×" chip, the rating word pop,
/// and a Done button at the bottom. No score, combo or lane.
public struct PracticeBar: View {
    public var lastEvent: ScoreEvent?
    public var onDone: () -> Void

    public init(lastEvent: ScoreEvent?, onDone: @escaping () -> Void) {
        self.lastEvent = lastEvent; self.onDone = onDone
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Practice · 0.5×")
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .semibold))
                    .foregroundStyle(PoseyTheme.ink)
                    .padding(.horizontal, PoseyTheme.unit * 1.5)
                    .padding(.vertical, PoseyTheme.unit * 0.75)
                    .background(Capsule().fill(PoseyTheme.cardOverVideo))
                Spacer()
            }
            .padding(.horizontal, PoseyTheme.margin)
            .padding(.top, PoseyTheme.unit)
            Spacer(minLength: 0)
            // Just above Done, left-aligned: clear of the corner video at the top right.
            RatingPop(lastEvent: lastEvent, alignment: .leading)
                .padding(.horizontal, PoseyTheme.margin)
                .padding(.bottom, PoseyTheme.unit)
                .allowsHitTesting(false)
            Button("Done", action: onDone)
                .buttonStyle(PoseyButtonStyle(.primary))
                .padding(.horizontal, PoseyTheme.margin)
                .padding(.bottom, PoseyTheme.unit)
        }
    }
}

#Preview("Framing") {
    struct Demo: View {
        @State var ready = false
        var body: some View {
            FramingOverlay(ready: ready, hint: "Step back so I can see your arms")
                .background(PoseyTheme.card.ignoresSafeArea())
                .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(2)); ready.toggle() } }
        }
    }
    return Demo()
}

#Preview("Practice") {
    struct Demo: View {
        @State var i = 0
        var body: some View {
            let e = PoseySamples.summary.events[i % PoseySamples.summary.events.count]
            PracticeBar(lastEvent: e, onDone: {})
                .background(PoseyTheme.card.ignoresSafeArea())
                .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); i += 1 } }
        }
    }
    return Demo()
}
#endif
