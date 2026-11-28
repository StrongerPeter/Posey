#if canImport(UIKit)
import SwiftUI
import UIKit
import AVFoundation
import PoseyCore
import PoseyDesign

// MARK: - The player's clip, looping

/// A short clip that loops for ever. `time` is seconds into the current pass.
@MainActor
final class LoopingClip: ObservableObject {
    let player = AVQueuePlayer()
    @Published private(set) var ready = false
    private var looper: AVPlayerLooper?
    private var url: URL?
    private var status: NSKeyValueObservation?

    init(volume: Float = 0.5) {
        player.volume = volume
        player.isMuted = volume == 0
    }

    func load(_ url: URL?) {
        guard let url, url != self.url else { return }
        self.url = url
        ready = false
        player.removeAllItems()
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        status = player.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            guard player.timeControlStatus == .playing else { return }
            Task { @MainActor in self?.ready = true }
        }
    }

    func play() { if url != nil { player.play() } }
    func pause() { player.pause() }

    var time: Double {
        let s = player.currentTime().seconds
        return s.isFinite ? max(0, s) : 0
    }
}

private struct ClipLayer: UIViewRepresentable {
    let player: AVPlayer

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

/// The player's clip filling its frame (which must have the screen's shape), with Posey dancing over them exactly as
/// in the live dance. `overlayOn` and `switchedAt` drive the puppet's exit and return: switching off, Posey swells,
/// blurs and breaks into shards; switching on, Posey snaps back. Without a clip it shows the pink figure on a card.
struct DancerWindow: View {
    @ObservedObject var clip: LoopingClip
    var clipPose: (Double) -> (PoseFrame, PoseFit)?
    var placeholder: PoseFrame
    var overlayOn: Bool
    var switchedAt: Date?

    static let leave = 0.6
    static let arrive = 0.4

    var body: some View {
        TimelineView(.animation) { context in
            let since = switchedAt.map { context.date.timeIntervalSince($0) } ?? 1000
            let live = clip.ready ? clipPose(clip.time) : nil
            GeometryReader { proxy in
                let size = proxy.size
                let heart = live.map { Self.heart($0.0, $0.1) } ?? UnitPoint(x: 0.5, y: 0.45)
                ZStack {
                    PoseyTheme.card
                    ClipLayer(player: clip.player).opacity(clip.ready ? 1 : 0)
                    Group {
                        if let live {
                            SilhouetteFigure(pose: live.0, fit: live.1, tint: PoseyTheme.silhouette,
                                             opacity: PoseyTheme.silhouetteOpacity)
                        } else if !clip.ready {
                            FittedFigure(pose: placeholder, tint: PoseyTheme.silhouette,
                                         opacity: PoseyTheme.silhouetteFlashOpacity, framing: .steady)
                                .padding(.horizontal, size.width * 0.08)
                                .padding(.top, size.height * 0.1)
                                .padding(.bottom, size.height * 0.36)
                        }
                    }
                    .modifier(PuppetSwitch(on: overlayOn, since: since, anchor: heart))

                    if !overlayOn, since < 1.4 {
                        ShardBurst(t: since, bursts: [ShardBurst.Burst(start: 0.12, count: 90, power: 1.0, seed: 41)])
                            .frame(width: 900, height: 900)
                            .position(x: heart.x * size.width, y: heart.y * size.height)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .animation(.easeOut(duration: PoseyTheme.standard), value: clip.ready)
    }

    /// The middle of the puppet's chest, in the window's unit space.
    private static func heart(_ pose: PoseFrame, _ fit: PoseFit) -> UnitPoint {
        let picks: [Joint] = [.leftShoulder, .rightShoulder, .root]
        let points = picks.compactMap { pose.joints[$0] }.map { fit.apply($0) }
        guard !points.isEmpty else { return UnitPoint(x: 0.5, y: 0.45) }
        let x = points.map(\.x).reduce(0, +) / Double(points.count)
        let y = points.map(\.y).reduce(0, +) / Double(points.count)
        return UnitPoint(x: min(1, max(0, x)), y: min(1, max(0, y)))
    }
}

private struct PuppetSwitch: ViewModifier {
    var on: Bool
    var since: Double
    var anchor: UnitPoint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let k = min(1, max(0, since / (on ? DancerWindow.arrive : DancerWindow.leave)))
        if reduceMotion {
            content.opacity(on ? k : 1 - k)
        } else if on {
            content
                .scaleEffect(1.14 - 0.14 * Ease.back(k), anchor: anchor)
                .opacity(min(1, k * 2.5))
        } else {
            // A quick swell, then gone: the shards carry the rest.
            content
                .scaleEffect(1 + 0.1 * Ease.out(k), anchor: anchor)
                .blur(radius: 16 * k * k)
                .opacity(1 - Ease.out(min(1, k * 1.25)))
        }
    }
}

// MARK: - Paywall

/// Example prices for the demo. Nothing is charged: there is no StoreKit product behind these yet.
public enum PaywallPrices {
    public static let yearly = "£29.99"
    public static let yearlyPerWeek = "£0.58"
    public static let weekly = "£3.99"
    public static let trialDays = 3
}

/// Posey Pro: remove the puppet from your videos. The hero is the player's own clip, with Posey coming and going.
/// The purchase is simulated: Continue shows a short confirm state and calls `onPurchase`.
public struct PaywallScreen: View {
    public var clipURL: URL?
    public var clipPose: (Double) -> (PoseFrame, PoseFit)?
    public var placeholder: PoseFrame
    public var screenAspect: Double
    public var onPurchase: () -> Void
    public var onClose: () -> Void

    private enum Plan { case yearly, weekly }
    private enum Phase { case choosing, working, done }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var clip = LoopingClip(volume: 0)
    @State private var plan = Plan.yearly
    @State private var phase = Phase.choosing
    @State private var heroOn = true
    @State private var heroSwitched: Date?
    @State private var shown = false

    public init(clipURL: URL?, clipPose: @escaping (Double) -> (PoseFrame, PoseFit)? = { _ in nil },
                placeholder: PoseFrame = PoseySamples.poses[3], screenAspect: Double = 9.0 / 19.5,
                onPurchase: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.clipURL = clipURL; self.clipPose = clipPose; self.placeholder = placeholder
        self.screenAspect = screenAspect; self.onPurchase = onPurchase; self.onClose = onClose
    }

    public var body: some View {
        GeometryReader { proxy in
            let heroH = min(proxy.size.height * 0.44, 400)
            let heroW = heroH * min(0.75, max(0.3, screenAspect))
            VStack(spacing: 0) {
                HStack {
                    Text("Posey Pro")
                        .font(PoseyTheme.displayFont(size: PoseyTheme.labelSize))
                        .foregroundStyle(PoseyTheme.onAccent)
                        .padding(.horizontal, PoseyTheme.unit * 1.25)
                        .padding(.vertical, PoseyTheme.unit * 0.6)
                        .background(Capsule().fill(PoseyTheme.accent))
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(PoseyTheme.inkMuted)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(PoseyTheme.card))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Close")
                    .offset(x: 6)
                }
                .padding(.top, PoseyTheme.unit)

                // The pitch in one picture: your clip on the left, the promise beside it.
                HStack(alignment: .center, spacing: PoseyTheme.unit * 2.5) {
                    hero(width: heroW, height: heroH)
                    VStack(alignment: .leading, spacing: PoseyTheme.unit * 2.5) {
                        Text("Dance like you nailed it")
                            .font(PoseyTheme.displayFont(size: 26))
                            .foregroundStyle(PoseyTheme.ink)
                            .lineSpacing(-2)
                            .minimumScaleFactor(0.7)
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: PoseyTheme.unit * 1.75) {
                            benefit("Remove Posey from your videos", at: 0)
                            benefit("Unlimited dances", at: 1)
                            benefit("Practise at any speed", at: 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, PoseyTheme.unit)

                Spacer(minLength: PoseyTheme.unit * 2)

                VStack(spacing: PoseyTheme.unit) {
                    planCard(.yearly, title: "Yearly", detail: "\(PaywallPrices.trialDays) days free, then \(PaywallPrices.yearly) a year",
                             price: PaywallPrices.yearlyPerWeek, per: "a week", tag: "Best value")
                    planCard(.weekly, title: "Weekly", detail: "No free trial",
                             price: PaywallPrices.weekly, per: "a week", tag: nil)
                }

                Text(plan == .yearly
                     ? "\(PaywallPrices.trialDays) days free, then \(PaywallPrices.yearly) a year. Cancel any time."
                     : "\(PaywallPrices.weekly) a week. Cancel any time.")
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                    .foregroundStyle(PoseyTheme.inkMuted)
                    .padding(.top, PoseyTheme.unit * 1.5)
                    .contentTransition(.opacity)

                Button(action: buy) {
                    ZStack {
                        Text("Continue").opacity(phase == .choosing ? 1 : 0)
                        ProgressView().tint(PoseyTheme.onAccent).opacity(phase == .working ? 1 : 0)
                        Label("You're in", systemImage: "checkmark")
                            .labelStyle(.titleAndIcon)
                            .opacity(phase == .done ? 1 : 0)
                            .scaleEffect(phase == .done ? 1 : 0.6)
                    }
                }
                .buttonStyle(PoseyButtonStyle(.primary))
                .allowsHitTesting(phase == .choosing)
                .padding(.top, PoseyTheme.unit * 1.5)

                HStack(spacing: PoseyTheme.unit * 2) {
                    // Demo: nothing to restore until real purchases exist.
                    Button("Restore") {}
                    Text("Terms · Privacy")
                }
                .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                .foregroundStyle(PoseyTheme.inkMuted)
                .buttonStyle(.plain)
                .frame(height: 40)
            }
            .padding(.horizontal, PoseyTheme.margin)
        }
        .background(PoseyTheme.ground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: plan)
        .sensoryFeedback(.success, trigger: phase == .done)
        .task {
            clip.load(clipURL)
            clip.play()
            withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.8).delay(0.15)) { shown = true }
            // Posey comes and goes on the hero for as long as the sheet is up.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(heroOn ? 1.8 : 2.4))
                guard !Task.isCancelled else { break }
                heroSwitched = Date()
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { heroOn.toggle() }
            }
        }
        .onDisappear { clip.pause() }
    }

    private func hero(width: CGFloat, height: CGFloat) -> some View {
        DancerWindow(clip: clip, clipPose: clipPose, placeholder: placeholder, overlayOn: heroOn, switchedAt: heroSwitched)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous))
            .overlay(alignment: .bottom) {
                Sticker(text: heroOn ? "With Posey" : "Just you",
                        fill: heroOn ? PoseyTheme.silhouette : PoseyTheme.perfect, ink: PoseyTheme.onAccent,
                        tilt: heroOn ? -5 : 4)
                    .scaleEffect(0.8)
                    .offset(y: PoseyTheme.unit * 1.5)
                    .id(heroOn)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
            .rotationEffect(.degrees(-2))
            .padding(.bottom, PoseyTheme.unit * 2.5)
            .scaleEffect(shown ? 1 : 0.9)
            .opacity(shown ? 1 : 0)
    }

    private func benefit(_ text: String, at index: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: PoseyTheme.unit) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .black))
                .foregroundStyle(PoseyTheme.perfect)
            Text(text)
                .font(PoseyTheme.bodyFont(size: 15, weight: .semibold))
                .foregroundStyle(PoseyTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .opacity(shown ? 1 : 0)
        .offset(x: shown ? 0 : 16)
        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8).delay(0.3 + Double(index) * 0.09), value: shown)
    }

    private func planCard(_ which: Plan, title: String, detail: String, price: String, per: String, tag: String?) -> some View {
        let on = plan == which
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        return Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { plan = which }
        } label: {
            HStack(spacing: PoseyTheme.unit * 1.5) {
                ZStack {
                    Circle().strokeBorder(on ? PoseyTheme.accent : PoseyTheme.line, lineWidth: 2)
                    Circle().fill(PoseyTheme.accent).padding(5).scaleEffect(on ? 1 : 0.001)
                }
                .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: PoseyTheme.unit) {
                        Text(title)
                            .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .bold))
                            .foregroundStyle(PoseyTheme.ink)
                        if let tag {
                            Text(tag)
                                .font(PoseyTheme.bodyFont(size: 11, weight: .bold))
                                .foregroundStyle(PoseyTheme.onAccent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(PoseyTheme.perfect))
                        }
                    }
                    Text(detail)
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                        .foregroundStyle(PoseyTheme.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: PoseyTheme.unit)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(price)
                        .font(PoseyTheme.displayFont(size: 18))
                        .foregroundStyle(PoseyTheme.ink)
                    Text(per)
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                        .foregroundStyle(PoseyTheme.inkMuted)
                }
            }
            .padding(.horizontal, PoseyTheme.unit * 2)
            .frame(height: 68)
            .background {
                shape.fill(on ? PoseyTheme.boardYouFill : PoseyTheme.card)
                shape.strokeBorder(on ? PoseyTheme.accent : Color.clear, lineWidth: 2)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func buy() {
        guard phase == .choosing else { return }
        // A real purchase goes here: StoreKit 2 `Product.purchase()` for the chosen plan, or a paywall SDK's
        // purchase call (Adapty: `Adapty.makePurchase(product:)`); set Pro from the verified result, not from a timer.
        withAnimation(.easeOut(duration: PoseyTheme.quick)) { phase = .working }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.9))
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { phase = .done }
            try? await Task.sleep(for: .seconds(0.8))
            onPurchase()
        }
    }
}

#Preview("Paywall") {
    PaywallScreen(clipURL: nil, onPurchase: {}, onClose: {})
}
#endif
