#if canImport(UIKit)
import SwiftUI
import PoseyCore
import PoseyDesign

/// The rating word over the camera: pops in to `ratingPopScale`, settles to 1, holds, fades, each time
/// `lastEvent?.moveIndex` changes. Reduce Motion: fade only. A fixed slot, so nothing moves when the word appears.
struct RatingPop: View {
    var lastEvent: ScoreEvent?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rating: Rating?
    @State private var scale: CGFloat = 1
    @State private var opacity: Double = 0

    var body: some View {
        ZStack {
            if let rating {
                HardShadowText(text: rating.word, font: PoseyTheme.displayFont(size: PoseyTheme.ratingWordSize), colour: rating.colour)
                    .opacity(rating == .miss ? PoseyTheme.missWordOpacity : 1)
                    .scaleEffect(scale)
                    .opacity(opacity)
                    .overVideo()
            }
        }
        .frame(maxWidth: .infinity, minHeight: PoseyTheme.ratingWordSize * 1.6)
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
            let colour = ready ? PoseyTheme.perfect : PoseyTheme.ink.opacity(0.55)
            ZStack {
                GuideOutline()
                    .stroke(colour, style: StrokeStyle(lineWidth: ready ? 4 : 3, lineCap: .round, lineJoin: .round,
                                                       dash: ready ? [] : [PoseyTheme.unit * 1.5, PoseyTheme.unit]))
                    .frame(width: w * 0.86, height: h * 0.62)
                    .position(x: w / 2, y: h * 0.62)
                    .overVideo()
                    .scaleEffect(ready && !reduceMotion ? 1.02 : 1)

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
                    .position(x: w / 2, y: h / 3 - PoseyTheme.unit * 6)
            }
            .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard) : .spring(response: 0.4, dampingFraction: 0.6), value: ready)
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(ready ? "Got you" : hint)
    }
}

/// A rounded head-and-shoulders-and-raised-arms outline, drawn in its frame (head at the top centre).
private struct GuideOutline: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        let cx = r.midX
        // Head.
        let head = w * 0.13
        p.addEllipse(in: CGRect(x: cx - head, y: r.minY + h * 0.12, width: head * 2, height: head * 2.3))
        // Shoulders and arms out to the sides, then down the body's sides to the bottom.
        let top = r.minY + h * 0.12 + head * 2.3 + h * 0.04
        p.move(to: CGPoint(x: r.minX + w * 0.04, y: top + h * 0.02))
        p.addCurve(to: CGPoint(x: cx - w * 0.16, y: top),
                   control1: CGPoint(x: r.minX + w * 0.04, y: top - h * 0.06),
                   control2: CGPoint(x: cx - w * 0.3, y: top))
        p.addLine(to: CGPoint(x: cx + w * 0.16, y: top))
        p.addCurve(to: CGPoint(x: r.maxX - w * 0.04, y: top + h * 0.02),
                   control1: CGPoint(x: cx + w * 0.3, y: top),
                   control2: CGPoint(x: r.maxX - w * 0.04, y: top - h * 0.06))
        p.move(to: CGPoint(x: cx - w * 0.22, y: top + h * 0.02))
        p.addCurve(to: CGPoint(x: cx - w * 0.2, y: r.maxY),
                   control1: CGPoint(x: cx - w * 0.26, y: top + h * 0.25),
                   control2: CGPoint(x: cx - w * 0.2, y: r.maxY - h * 0.2))
        p.move(to: CGPoint(x: cx + w * 0.22, y: top + h * 0.02))
        p.addCurve(to: CGPoint(x: cx + w * 0.2, y: r.maxY),
                   control1: CGPoint(x: cx + w * 0.26, y: top + h * 0.25),
                   control2: CGPoint(x: cx + w * 0.2, y: r.maxY - h * 0.2))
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
            RatingPop(lastEvent: lastEvent)
                .padding(.top, PoseyTheme.unit * 2)
                .allowsHitTesting(false)
            Spacer(minLength: 0)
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
