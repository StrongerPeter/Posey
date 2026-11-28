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

    /// `range` loops only that stretch of the video (seconds); `time` stays in the video's own seconds.
    func load(_ url: URL?, range: ClosedRange<Double>? = nil) {
        guard let url, url != self.url else { return }
        self.url = url
        ready = false
        player.removeAllItems()
        if let range {
            let span = CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: 600),
                                   end: CMTime(seconds: range.upperBound, preferredTimescale: 600))
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url), timeRange: span)
        } else {
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        }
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

/// Example prices for the demo. Nothing is charged: there is no StoreKit product behind these yet. With StoreKit
/// they come from each `Product`'s `displayPrice`, its subscription period and its introductory offer.
public enum PaywallPrices {
    public static let yearly = "£29.99"
    public static let yearlyPerWeek = "£0.58"
    public static let weekly = "£3.99"
    public static let trialDays = 3
    /// Terms of Use: Apple's standard licence agreement. Privacy: a placeholder until Posey has its own page.
    public static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    public static let privacy = URL(string: "https://example.com/privacy")!
}

/// Posey Pro: take Posey off your videos. The hero is the dance video with Posey dancing on the dancer and a wipe line
/// sweeping across it, Posey on one side and gone on the other; the player can drag it too. Without a dance video it
/// falls back to the player's own clip. The purchase is simulated: the button
/// shows a short confirm state, then a "You're Pro" beat, then calls `onPurchase`.
public struct PaywallScreen: View {
    public var clipURL: URL?
    public var clipPose: (Double) -> (PoseFrame, PoseFit)?
    public var placeholder: PoseFrame
    public var screenAspect: Double
    /// The dance video, and the dancer's pose at a time into it (normalised to the video, origin top left).
    public var heroURL: URL?
    public var heroPose: ((Double) -> PoseFrame?)?
    public var onPurchase: () -> Void
    public var onClose: () -> Void

    /// The stretch of the dance video that loops in the hero, in seconds.
    static let heroRange = 1.0...6.6

    enum Plan { case yearly, weekly }
    enum Phase { case choosing, confirming, done }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @StateObject private var clip = LoopingClip(volume: 0)
    @State private var plan = Plan.yearly
    @State private var phase = Phase.choosing
    @State private var shown = false
    @State private var openedAt = Date()
    @State private var doneAt: Date?
    @State private var restoreNote = false

    public init(clipURL: URL?, clipPose: @escaping (Double) -> (PoseFrame, PoseFit)? = { _ in nil },
                placeholder: PoseFrame = PoseySamples.poses[3], screenAspect: Double = 9.0 / 19.5,
                heroURL: URL? = nil, heroPose: ((Double) -> PoseFrame?)? = nil,
                onPurchase: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.clipURL = clipURL; self.clipPose = clipPose; self.placeholder = placeholder
        self.screenAspect = screenAspect; self.heroURL = heroURL; self.heroPose = heroPose
        self.onPurchase = onPurchase; self.onClose = onClose
    }

    public var body: some View {
        GeometryReader { outer in
            content(safeTop: outer.safeAreaInsets.top)
        }
    }

    private func content(safeTop: CGFloat) -> some View {
        ZStack(alignment: .top) {
            PoseyTheme.ground.ignoresSafeArea()
            VStack(spacing: 0) {
                // Full bleed under the status bar and the close button, fading into the ground at its foot.
                PaywallHero(clip: clip, clipPose: clipPose, placeholder: placeholder, screenAspect: screenAspect,
                            dancePose: heroURL == nil ? nil : heroPose, startAt: openedAt.addingTimeInterval(0.2), doneAt: doneAt, labelsTop: safeTop + 58)
                    .ignoresSafeArea(edges: .top)
                    .opacity(shown ? 1 : 0)
                    .scaleEffect(shown || reduceMotion ? 1 : 1.08, anchor: .top)
                    .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard)
                               : .spring(response: 0.7, dampingFraction: 0.9), value: shown)
                VStack(spacing: 0) {
                    promise
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, -56)
                    benefits
                        .padding(.top, PoseyTheme.unit * 2)
                    plans
                        .padding(.top, PoseyTheme.unit * 2.5)
                        .modifier(Rise(on: shown, delay: 0.62, y: 28))
                    Group {
                        termsLine
                        buyButton
                        footer
                    }
                    .modifier(Rise(on: shown, delay: 0.78, y: 28))
                }
                .padding(.horizontal, PoseyTheme.margin)
            }
            topBar
                .padding(.horizontal, PoseyTheme.margin)

            if phase == .done, let doneAt { ProMoment(start: doneAt) }
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: plan)
        .sensoryFeedback(.success, trigger: phase == .done)
        .task {
            openedAt = Date()
            if let heroURL { clip.load(heroURL, range: Self.heroRange) } else { clip.load(clipURL) }
            clip.play()
            shown = true
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-poseyPaywallState"), i + 1 < args.count {
                switch args[i + 1] {
                case "weekly": try? await Task.sleep(for: .seconds(2)); withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { plan = .weekly }
                case "purchased": try? await Task.sleep(for: .seconds(3.2)); buy()
                default: break
                }
            }
            // For screen recordings: tap the button after about 6 s.
            if args.contains("-poseyPaywallAutoBuy") {
                try? await Task.sleep(for: .seconds(6))
                buy()
            }
            #endif
        }
        .onDisappear { clip.pause() }
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack(spacing: PoseyTheme.unit) {
            PoseyWordmark(size: 22)
            Text("Pro")
                .font(PoseyTheme.displayFont(size: PoseyTheme.labelSize))
                .foregroundStyle(PoseyTheme.onAccent)
                .padding(.horizontal, PoseyTheme.unit)
                .padding(.vertical, 4)
                .background {
                    Capsule().fill(PoseyTheme.ratingShadow).offset(y: 2)
                    Capsule().fill(PoseyTheme.accent)
                }
                .rotationEffect(.degrees(-6))
            Spacer()
            // Visible from the first frame, never delayed.
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(PoseyTheme.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(PoseyTheme.card))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
            .offset(x: 6)
        }
        .frame(height: 44)
        .accessibilityElement(children: .contain)
    }

    /// The promise, set like a rating word: display type, a hard shadow, a slight tilt. It overlaps the hero's foot.
    private var promise: some View {
        let words = Text("Dance like\n") + Text("you nailed it").foregroundColor(PoseyTheme.accent)
        return ZStack {
            Text("Dance like\nyou nailed it")
                .foregroundStyle(PoseyTheme.ratingShadow)
                .offset(y: PoseyTheme.ratingShadowY + 1)
            words.foregroundStyle(PoseyTheme.ink)
        }
        .font(PoseyTheme.displayFont(size: 30))
        .multilineTextAlignment(.center)
        .lineSpacing(-4)
        .minimumScaleFactor(0.7)
        .lineLimit(2)
        .rotationEffect(.degrees(-4))
        .scaleEffect(shown || reduceMotion ? 1 : 1.7)
        .opacity(shown ? 1 : 0)
        .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard).delay(0.2)
                   : .spring(response: 0.38, dampingFraction: 0.62).delay(0.32), value: shown)
        .accessibilityElement()
        .accessibilityLabel("Dance like you nailed it")
        .accessibilityAddTraits(.isHeader)
    }

    private var benefits: some View {
        VStack(alignment: .leading, spacing: PoseyTheme.unit * 1.25) {
            benefit("Remove the silhouette from your videos", at: 0)
            benefit("Share to TikTok with no watermark", at: 1)
            benefit("Unlimited dances", at: 2)
        }
        .frame(maxWidth: .infinity)
    }

    private func benefit(_ text: String, at index: Int) -> some View {
        HStack(spacing: PoseyTheme.unit * 1.25) {
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .black))
                .foregroundStyle(PoseyTheme.onAccent)
                .frame(width: 20, height: 20)
                .background(Circle().fill(PoseyTheme.perfect))
            Text(text)
                .font(PoseyTheme.bodyFont(size: 16, weight: .semibold))
                .foregroundStyle(PoseyTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .modifier(Rise(on: shown, delay: 0.45 + Double(index) * 0.07, y: 12))
    }

    private var plans: some View {
        VStack(spacing: PoseyTheme.unit * 1.25) {
            PlanCard(title: "Yearly", tag: "Best value",
                     note: "\(PaywallPrices.trialDays) days free · \(PaywallPrices.yearlyPerWeek) a week",
                     price: PaywallPrices.yearly, period: "per year", selected: plan == .yearly) { choose(.yearly) }
            PlanCard(title: "Weekly", tag: nil, note: "No free trial",
                     price: PaywallPrices.weekly, period: "per week", selected: plan == .weekly) { choose(.weekly) }
        }
        .allowsHitTesting(phase == .choosing)
        .opacity(phase == .choosing ? 1 : 0.6)
    }

    private var termsLine: some View {
        Text(plan == .yearly
             ? "\(PaywallPrices.trialDays) days free, then \(PaywallPrices.yearly) per year. Renews automatically. Cancel anytime."
             : "\(PaywallPrices.weekly) per week. Renews automatically. Cancel anytime.")
            .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
            .foregroundStyle(PoseyTheme.inkMuted)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.9)
            .frame(maxWidth: .infinity, minHeight: 36)
            .padding(.top, PoseyTheme.unit * 1.5)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: PoseyTheme.quick), value: plan)
    }

    private var buyButton: some View {
        Button(action: buy) {
            ZStack {
                Text(plan == .yearly ? "Start free trial" : "Continue")
                    .contentTransition(.opacity)
                    .opacity(phase == .choosing ? 1 : 0)
                HStack(spacing: PoseyTheme.unit) {
                    ProgressView().tint(PoseyTheme.onAccent)
                    Text("Confirming")
                }
                .opacity(phase == .confirming ? 1 : 0)
                Label("You're Pro", systemImage: "checkmark")
                    .opacity(phase == .done ? 1 : 0)
            }
            .animation(.easeOut(duration: PoseyTheme.quick), value: phase)
            .animation(.easeOut(duration: PoseyTheme.quick), value: plan)
        }
        .buttonStyle(PaywallButtonStyle(shine: phase == .choosing))
        .allowsHitTesting(phase == .choosing)
        .padding(.top, PoseyTheme.unit * 1.25)
        .sensoryFeedback(.impact(weight: .light), trigger: phase == .confirming)
    }

    private var footer: some View {
        HStack(spacing: PoseyTheme.unit * 2.5) {
            Button(restoreNote ? "Nothing to restore" : "Restore purchases") { restore() }
            Button("Terms of Use") { openURL(PaywallPrices.terms) }
            Button("Privacy Policy") { openURL(PaywallPrices.privacy) }
        }
        .font(PoseyTheme.bodyFont(size: 12, weight: .medium))
        .foregroundStyle(PoseyTheme.inkMuted)
        .buttonStyle(.plain)
        .lineLimit(1)
        .minimumScaleFactor(0.9)
        .frame(height: 40)
        .animation(.easeOut(duration: PoseyTheme.quick), value: restoreNote)
    }

    // MARK: Actions

    private func choose(_ which: Plan) {
        withAnimation(reduceMotion ? .easeOut(duration: PoseyTheme.quick) : .spring(response: 0.3, dampingFraction: 0.62)) { plan = which }
    }

    private func restore() {
        // Demo: nothing to restore until real purchases exist. With StoreKit: `AppStore.sync()`, then re-read entitlements.
        restoreNote = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            restoreNote = false
        }
    }

    private func buy() {
        guard phase == .choosing else { return }
        // A real purchase goes here: StoreKit 2 `Product.purchase()` for the chosen plan, or a paywall SDK's
        // purchase call (Adapty: `Adapty.makePurchase(product:)`); set Pro from the verified result, not from a timer.
        phase = .confirming
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.0))
            doneAt = Date()
            phase = .done
            try? await Task.sleep(for: .seconds(reduceMotion ? 1.2 : 1.9))
            onPurchase()
        }
    }
}

// MARK: - Entrance

private struct Rise: ViewModifier {
    var on: Bool
    var delay: Double
    var y: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(on ? 1 : 0)
            .offset(y: on || reduceMotion ? 0 : y)
            .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard).delay(delay * 0.5)
                       : .spring(response: 0.55, dampingFraction: 0.82).delay(delay), value: on)
    }
}

// MARK: - Hero: the player's clip with a wipe line

/// The clip at the screen's shape (so the puppet sits where it sat in the dance), cropped to the hero's frame around
/// the body. Left of the wipe line Posey is gone; right of it Posey is on. The line sweeps across and back on a loop,
/// and follows a finger when dragged. With Reduce Motion, Posey cross-fades instead and the line stays hidden.
private struct PaywallHero: View {
    @ObservedObject var clip: LoopingClip
    var clipPose: (Double) -> (PoseFrame, PoseFit)?
    var placeholder: PoseFrame
    var screenAspect: Double
    /// The dance video's poses. When set, the hero shows the whole 9:16 dance video, Posey dancing on the dancer.
    var dancePose: ((Double) -> PoseFrame?)?
    var startAt: Date
    var doneAt: Date?
    /// Where the With Posey / Just you labels sit, below the close button.
    var labelsTop: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: Double?
    @State private var handoff: (from: Double, at: Date)?
    @State private var dragEpoch = 0

    // One loop: hold with Posey, sweep Posey off, hold clean, sweep Posey back.
    static let period = 5.4
    static let sweepOff = (start: 0.9, length: 1.5)
    static let sweepOn = (start: 3.9, length: 0.9)

    static func smooth(_ x: Double) -> Double { let c = min(1, max(0, x)); return c * c * (3 - 2 * c) }

    static func auto(_ t: Double) -> Double {
        guard t > 0 else { return 0 }
        let p = t.truncatingRemainder(dividingBy: period)
        if p < sweepOff.start { return 0 }
        if p < sweepOff.start + sweepOff.length { return smooth((p - sweepOff.start) / sweepOff.length) }
        if p < sweepOn.start { return 1 }
        if p < sweepOn.start + sweepOn.length { return 1 - smooth((p - sweepOn.start) / sweepOn.length) }
        return 0
    }

    private func wipe(at now: Date) -> Double {
        let auto = Self.auto(now.timeIntervalSince(startAt))
        var x = auto
        if let dragX { x = dragX } else if let handoff {
            let k = now.timeIntervalSince(handoff.at) / 0.6
            if k < 1 { x = handoff.from + (auto - handoff.from) * Self.smooth(k) }
        }
        if let doneAt { x = max(x, Self.smooth(now.timeIntervalSince(doneAt) / 0.45)) }
        return x
    }

    var body: some View {
        TimelineView(.animation) { context in
            let now = context.date
            let x = wipe(at: now)
            let live = clip.ready && dancePose == nil ? clipPose(clip.time) : nil
            let dancer = clip.ready ? dancePose?(clip.time) : nil
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                let fullH = w / CGFloat(min(0.75, max(0.3, screenAspect)))
                let top = min(max(0, fullH * 0.02), max(0, fullH - h))
                // Dance mode: the 9:16 video whole, as tall as the hero, centred; its blurred self fills the sides.
                let danceW = min(w, h * 9 / 16)
                let span = dancePose != nil ? (left: (w - danceW) / 2, width: danceW) : (left: 0, width: w)
                Group {
                    if dancePose != nil {
                        ZStack {
                            PoseyTheme.card
                            ClipLayer(player: clip.player)
                                .blur(radius: 28)
                                .opacity(clip.ready ? 0.5 : 0)
                            ZStack {
                                ClipLayer(player: clip.player).opacity(clip.ready ? 1 : 0)
                                if let dancer {
                                    SilhouetteFigure(pose: dancer, fit: .identity, tint: PoseyTheme.silhouette,
                                                     opacity: PoseyTheme.silhouetteOpacity)
                                        .opacity(reduceMotion ? 1 - x : 1)
                                        .mask(alignment: .trailing) {
                                            Rectangle().frame(width: reduceMotion ? danceW : max(0, danceW * (1 - x)))
                                        }
                                }
                            }
                            .frame(width: danceW, height: danceW * 16 / 9)
                        }
                        .frame(width: w, height: h)
                    } else {
                        ZStack(alignment: .topLeading) {
                            ZStack {
                                PoseyTheme.card
                                ClipLayer(player: clip.player).opacity(clip.ready ? 1 : 0)
                                puppet(live: live, w: w, h: fullH)
                                    .opacity(reduceMotion ? 1 - x : 1)
                                    .mask(alignment: .trailing) {
                                        Rectangle().frame(width: reduceMotion ? w : max(0, w * (1 - x)))
                                    }
                            }
                            .frame(width: w, height: fullH)
                            .offset(y: -top)
                        }
                        .frame(width: w, height: h, alignment: .topLeading)
                    }
                }
                .clipped()
                .overlay { if !reduceMotion { Sparks(t: now.timeIntervalSince(startAt), dragging: dragX != nil, done: doneAt != nil)
                        .frame(width: span.width).offset(x: span.left).frame(width: w, alignment: .leading) } }
                .overlay { labels(x: x, w: w) }
                .overlay { if !reduceMotion { line(x: x, w: span.width, h: h).offset(x: span.left) } }
                .overlay {
                    // The top darkens a little under the status bar and close button; the foot fades into the ground.
                    LinearGradient(stops: [.init(color: PoseyTheme.ground.opacity(0.55), location: 0),
                                           .init(color: PoseyTheme.ground.opacity(0), location: 0.2),
                                           .init(color: PoseyTheme.ground.opacity(0), location: 0.6),
                                           .init(color: PoseyTheme.ground, location: 0.97)],
                                   startPoint: .top, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(drag(left: span.left, width: span.width))
            }
        }
        .animation(.easeOut(duration: PoseyTheme.standard), value: clip.ready)
        .accessibilityElement()
        .accessibilityLabel("The dance with the silhouette, then without")
        .accessibilityAddTraits(.isImage)
    }

    @ViewBuilder private func puppet(live: (PoseFrame, PoseFit)?, w: CGFloat, h: CGFloat) -> some View {
        if let live {
            SilhouetteFigure(pose: live.0, fit: live.1, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
        } else {
            FittedFigure(pose: placeholder, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteFlashOpacity, framing: .steady)
                .padding(.horizontal, w * 0.08)
                .padding(.top, h * 0.1)
                .padding(.bottom, h * 0.36)
        }
    }

    private func labels(x: Double, w: CGFloat) -> some View {
        let left = min(1, max(0, (x - 0.18) / 0.22))
        let right = min(1, max(0, (0.82 - x) / 0.22))
        return ZStack(alignment: .top) {
            HStack {
                Sticker(text: "Just you", fill: PoseyTheme.perfect, ink: PoseyTheme.onAccent, tilt: -5)
                    .scaleEffect(0.66 + 0.06 * left, anchor: .topLeading)
                    .opacity(left)
                Spacer()
                Sticker(text: "With silhouette", fill: PoseyTheme.silhouette, ink: PoseyTheme.onAccent, tilt: 5)
                    .scaleEffect(0.66 + 0.06 * right, anchor: .topTrailing)
                    .opacity(right)
            }
            .padding(.horizontal, PoseyTheme.margin - 4)
            .padding(.top, labelsTop)
            Color.clear
        }
        .allowsHitTesting(false)
    }

    private func line(x: Double, w: CGFloat, h: CGFloat) -> some View {
        let edge = dragX != nil ? 1 : min(1, max(0, min(x, 1 - x) / 0.04))
        let lx = CGFloat(x) * w
        return ZStack {
            Rectangle()
                .fill(PoseyTheme.ink)
                .frame(width: 3, height: h)
                .shadow(color: PoseyTheme.silhouette.opacity(0.9), radius: 10)
                .position(x: lx, y: h / 2)
            ZStack {
                Circle().fill(PoseyTheme.ratingShadow).offset(y: PoseyTheme.ratingShadowY)
                Circle().fill(PoseyTheme.ink)
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 14, weight: .heavy))
                    .foregroundStyle(PoseyTheme.onAccent)
            }
            .frame(width: 40, height: 40)
            .scaleEffect(dragX != nil ? 1.12 : 1)
            .position(x: lx, y: h * 0.5)
        }
        .opacity(edge)
        .allowsHitTesting(false)
    }

    private func drag(left: CGFloat, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                dragEpoch += 1
                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                    dragX = min(1, max(0, Double((value.location.x - left) / max(1, width))))
                }
            }
            .onEnded { _ in
                let epoch = dragEpoch
                Task { @MainActor in
                    // Leave it where the finger left it for a moment, then glide back into the loop.
                    try? await Task.sleep(for: .seconds(2.5))
                    guard epoch == dragEpoch, let from = dragX else { return }
                    handoff = (from, Date())
                    dragX = nil
                }
            }
    }
}

/// Pink, mint and amber flecks thrown off the wipe line as it takes Posey away.
private struct Sparks: View {
    var t: Double
    var dragging: Bool
    var done: Bool

    var body: some View {
        Canvas { context, size in
            guard !dragging, !done, t > 0 else { return }
            let p = t.truncatingRemainder(dividingBy: PaywallHero.period)
            let start = PaywallHero.sweepOff.start, length = PaywallHero.sweepOff.length
            let colours = [PoseyTheme.silhouette, PoseyTheme.perfect, PoseyTheme.good, PoseyTheme.bodyGradientTop]
            let count = 26
            for i in 0..<count {
                let r1 = Self.rand(i, 1), r2 = Self.rand(i, 2), r3 = Self.rand(i, 3)
                let born = start + length * (0.08 + 0.84 * Double(i) / Double(count))
                let age = p - born
                guard age > 0, age < 0.7 else { continue }
                let x0 = PaywallHero.smooth((born - start) / length) * size.width
                let y0 = (0.18 + 0.62 * r1) * size.height
                let vx = -(60 + 110 * r2), vy = -(40 + 90 * r3)
                let x = x0 + vx * age
                let y = y0 + vy * age + 260 * age * age
                let fade = 1 - age / 0.7
                var c = context
                c.opacity = fade
                c.translateBy(x: x, y: y)
                c.rotate(by: .radians(r2 * 6 + age * 9 * (r3 - 0.5)))
                let w = 4 + 4 * r3, h = 8 + 6 * r1
                c.fill(Path(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: w * 0.45),
                       with: .color(colours[i % colours.count]))
            }
        }
        .allowsHitTesting(false)
    }

    static func rand(_ i: Int, _ salt: Int) -> Double {
        var z = UInt64(i &* 2_654_435_761 &+ salt &* 40_503) &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) % 10_000) / 10_000
    }
}

// MARK: - Plans

private struct PlanCard: View {
    var title: String
    var tag: String?
    var note: String
    var price: String
    var period: String
    var selected: Bool
    var action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        Button(action: action) {
            HStack(spacing: PoseyTheme.unit * 1.5) {
                ZStack {
                    Circle().strokeBorder(selected ? PoseyTheme.accent : PoseyTheme.inkMuted.opacity(0.6), lineWidth: 2)
                    Circle().fill(PoseyTheme.accent).padding(5).scaleEffect(selected ? 1 : 0.001)
                }
                .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: PoseyTheme.unit) {
                        Text(title)
                            .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .bold))
                            .foregroundStyle(PoseyTheme.ink)
                        if let tag {
                            Text(tag)
                                .font(PoseyTheme.displayFont(size: 10))
                                .foregroundStyle(PoseyTheme.onAccent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background {
                                    Capsule().fill(PoseyTheme.ratingShadow).offset(y: 2)
                                    Capsule().fill(PoseyTheme.perfect)
                                }
                                .rotationEffect(.degrees(-4))
                        }
                    }
                    Text(note)
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                        .foregroundStyle(PoseyTheme.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer(minLength: PoseyTheme.unit)
                // The amount billed and its period: the most prominent price on the card.
                VStack(alignment: .trailing, spacing: 1) {
                    Text(price)
                        .font(PoseyTheme.displayFont(size: 20))
                        .foregroundStyle(PoseyTheme.ink)
                    Text(period)
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .semibold))
                        .foregroundStyle(PoseyTheme.ink.opacity(0.85))
                }
            }
            .padding(.horizontal, PoseyTheme.unit * 2)
            .frame(height: 66)
            .background {
                shape.fill(selected ? PoseyTheme.boardYouFill : PoseyTheme.card)
                shape.strokeBorder(selected ? PoseyTheme.accent : PoseyTheme.line, lineWidth: selected ? 2.5 : 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(CardPress())
        .scaleEffect(selected ? 1 : 0.975)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct CardPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Primary button

/// The pink capsule on a darker pink lip: pressed, it sinks onto the lip. A soft shine crosses it now and then.
private struct PaywallButtonStyle: ButtonStyle {
    var shine: Bool
    func makeBody(configuration: Configuration) -> some View {
        PaywallButtonBody(label: configuration.label, pressed: configuration.isPressed, shine: shine)
    }
}

private struct PaywallButtonBody<Label: View>: View {
    let label: Label
    let pressed: Bool
    let shine: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let lip: CGFloat = 4

    var body: some View {
        let shape = Capsule(style: .continuous)
        let sink = pressed && !reduceMotion ? lip - 1 : 0
        label
                .font(PoseyTheme.buttonFont)
                .foregroundStyle(PoseyTheme.onAccent)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: PoseyTheme.buttonHeight)
                .background(shape.fill(PoseyTheme.accent))
                .overlay {
                    if shine && !reduceMotion {
                        TimelineView(.animation) { context in
                            GeometryReader { proxy in
                                let cycle = 3.2, run = 0.9
                                let p = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
                                let k = min(1, p / run)
                                LinearGradient(colors: [.clear, Color.white.opacity(0.45), .clear],
                                               startPoint: .leading, endPoint: .trailing)
                                    .frame(width: 70)
                                    .rotationEffect(.degrees(18))
                                    .offset(x: -100 + (proxy.size.width + 200) * k)
                                    .opacity(p < run ? 1 : 0)
                            }
                        }
                        .clipShape(shape)
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false)
                    }
                }
                .offset(y: sink)
                .opacity(pressed && reduceMotion ? 0.7 : 1)
                .background(shape.fill(PoseyTheme.bodyShade).offset(y: lip))
                .padding(.bottom, lip)
        .contentShape(shape)
        .animation(.spring(response: 0.2, dampingFraction: 0.65), value: pressed)
    }
}

// MARK: - The Pro moment

/// After the purchase: the hero wipes clean, shards break off, "You're Pro" slams in, then the sheet goes.
private struct ProMoment: View {
    var start: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            let land = 0.3
            let k = min(1, max(0, (t - land) / 0.32))
            PoseyTheme.ground.opacity(0.96 * min(1, t / 0.3))
                .ignoresSafeArea()
                // Overlays, so the 900 pt burst never widens the layout.
                .overlay {
                    if !reduceMotion {
                        ShardBurst(t: t, bursts: [ShardBurst.Burst(start: land + 0.12, count: 120, power: 1.4, seed: 29)])
                            .frame(width: 900, height: 900)
                    }
                }
                .overlay {
                    ZStack {
                        Text("You're Pro")
                            .foregroundStyle(PoseyTheme.ratingShadow)
                            .offset(y: PoseyTheme.ratingShadowY + 3)
                        Text("You're Pro")
                            .foregroundStyle(PoseyTheme.onAccent)
                    }
                    .font(PoseyTheme.displayFont(size: 40))
                    .fixedSize()
                    .padding(.horizontal, PoseyTheme.unit * 3)
                    .padding(.vertical, PoseyTheme.unit * 1.75)
                    .background {
                        Capsule().fill(PoseyTheme.ratingShadow).offset(y: 6)
                        Capsule().fill(PoseyTheme.accent)
                    }
                    .rotationEffect(.degrees(-6))
                    .scaleEffect(reduceMotion ? 1 : 2.4 - 1.4 * Ease.back(k))
                    .opacity(reduceMotion ? min(1, max(0, (t - 0.1) / 0.3)) : min(1, k * 3))
                }
                .clipped()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(true)
        .accessibilityElement()
        .accessibilityLabel("You're Pro")
    }
}

#Preview("Paywall") {
    PaywallScreen(clipURL: nil, onPurchase: {}, onClose: {})
}
#endif
