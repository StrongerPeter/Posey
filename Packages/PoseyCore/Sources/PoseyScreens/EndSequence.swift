#if canImport(UIKit)
import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import PoseyCore
import PoseyDesign

/// Every time in the end sequence, in seconds from the start of its page. Tune the pacing here.
/// Now: score 4.5 + 0.7, podium 5.6 + 0.7, card 1.8 + 0.7 held (the app records 1.5 more), about 15.5 s in the video.
enum EndTiming {
    /// How long a finished page sits before the cut to the next.
    static let dwell = 0.7
    /// The pink wipe between pages; the page changes at its midpoint.
    static let wipe = 0.5

    /// Page 1: the score.
    enum Score {
        static let figureRise = (start: 0.1, length: 0.7)
        static let rollStart = 0.5
        /// The roll is as long as the `roll` sound (1.76 s), so the sound ends on the slam.
        static let slam = 2.26
        /// The stickers wait for the slam to settle, then land one by one.
        static let chipsStart = 2.96
        static let chipGap = 0.28
        static let chipLength = 0.34
        static let duration = 4.5
    }

    /// Page 2: the podium. `rise` is when a block starts up, `land` when its photo hits it (the `rank` sound).
    enum Podium {
        static let third = (rise: 0.4, land: 1.1)
        static let second = (rise: 1.7, land: 2.4)
        /// Everything dims and a beam waits over the empty first place.
        static let pause = (start: 3.0, end: 3.6)
        static let first = (rise: 3.6, land: 4.3)
        static let riseLength = (others: 0.5, first: 0.4)
        static let dropLength = (others: 0.3, first: 0.35)
        /// Each block's score counts up after its landing.
        static let countUp = 0.7
        static let heading = 4.6
        /// Your own row, when you are not in the top three.
        static let youRow = 4.9
        static let duration = (onPodium: 5.6, offPodium: 6.0)
    }

    /// Page 3: the share card. (start, length) for each piece.
    enum Card {
        static let figure = (start: 0.0, length: 0.6)
        static let band = (start: 0.15, length: 0.25)
        static let beat = (start: 0.5, length: 0.3)
        static let wordmark = (start: 1.0, length: 0.3)
        static let qr = (start: 1.2, length: 0.35)
        static let code = (start: 1.45, length: 0.25)
        static let duration = 1.8
        /// The finished card is held this long before `cardShown` (which starts the recording's last 1.5 s).
        static let hold = 0.7
    }
}

/// Moments in the end sequence, for sound. Each fires once per sequence.
public enum EndCue: Sendable, Hashable { case roll, slam, podiumStep, podiumTop, cardShown, settle }

/// What the app shows after a dance: three story pages with a segmented bar at the top.
/// 1. Your score: the roll, the slam with shards, the counts as stickers. 2. Friends on a podium, 3rd, 2nd, then 1st
/// after a pause. 3. Your own clip in a tall window with Posey dancing over you, "Beat 8,420" and a QR code for `link`
/// (stays). Pages advance by themselves; tap the right half to finish a page's animation and then skip, the left half
/// to go back and replay. Until `takeReady` is true nothing but the pages and the segments is on screen (the screen is
/// being recorded); then the "Remove silhouette" switch and one button come up over the foot of the video. Removing the
/// silhouette is Pro: it opens the paywall, and once Pro, Posey breaks off the dancer. Until the clip arrives the page
/// shows the dance video (`heroURL`) with Posey dancing on it, so the big video is never empty.
public struct EndSequence: View {
    public var summary: ScoreSummary
    public var bestPose: PoseFrame?
    public var board: [BoardRow]
    public var youImage: UIImage?
    public var code: String
    public var link: URL
    public var takeReady: Bool
    /// The player's best seconds, camera only (no puppet), with the song. Nil until it is ready.
    public var clipURL: URL?
    /// For a time into the clip: the pose and fit that were on screen then, normalised to the screen.
    public var clipPose: (Double) -> (PoseFrame, PoseFit)?
    /// Width over height of the screen during the dance; the video window takes this shape.
    public var screenAspect: Double
    public var isPro: Bool
    /// True while the app's share sheet is up: the clip pauses.
    public var sharing: Bool
    public var onCue: (EndCue) -> Void
    /// The paywall's purchase went through: the app sets Pro.
    public var onPurchase: () -> Void
    /// Hidden: a long press on the wordmark, to demo the paywall again.
    public var onResetPro: () -> Void
    /// True to share the clean clip (Pro, overlay off); false for the take with Posey on it.
    public var onShare: (Bool) -> Void
    public var onPractise: (() -> Void)?
    public var onAgain: () -> Void
    public var onPickAnother: () -> Void
    /// The paywall's hero: the dance video and the dancer's pose at a time into it.
    public var heroURL: URL?
    public var heroPose: ((Double) -> PoseFrame?)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var pageStart = Date()
    @State private var completed = false
    @State private var epoch = 0
    @State private var fired: Set<String> = []
    /// The sequence arrives with the wipe already covering the screen, so the dance cuts to pink, not to an empty page.
    @State private var wipeStart: Date? = Date().addingTimeInterval(-EndTiming.wipe / 2)
    @State private var cardDone = false
    @State private var actionsIn = false
    @StateObject private var clip = LoopingClip()
    @State private var overlayOn = true
    @State private var overlaySwitched: Date?
    @State private var paywallUp = false
    @State private var removeAfterPurchase = false
    @State private var qr: UIImage?
    /// When the replay behind the score page started to show (it fades up over 0.5 s from here).
    @State private var replayAt: Date?

    public init(summary: ScoreSummary, bestPose: PoseFrame?, board: [BoardRow], youImage: UIImage? = nil,
                code: String, link: URL, takeReady: Bool,
                clipURL: URL? = nil, clipPose: @escaping (Double) -> (PoseFrame, PoseFit)? = { _ in nil },
                screenAspect: Double = 9.0 / 19.5, isPro: Bool = false, sharing: Bool = false,
                onCue: @escaping (EndCue) -> Void = { _ in },
                onPurchase: @escaping () -> Void = {}, onResetPro: @escaping () -> Void = {},
                onShare: @escaping (Bool) -> Void,
                onPractise: (() -> Void)? = nil,
                onAgain: @escaping () -> Void, onPickAnother: @escaping () -> Void,
                heroURL: URL? = nil, heroPose: ((Double) -> PoseFrame?)? = nil) {
        self.summary = summary; self.bestPose = bestPose; self.board = board; self.youImage = youImage
        self.code = code; self.link = link; self.takeReady = takeReady
        self.clipURL = clipURL; self.clipPose = clipPose; self.screenAspect = screenAspect
        self.isPro = isPro; self.sharing = sharing
        self.onCue = onCue; self.onPurchase = onPurchase; self.onResetPro = onResetPro; self.onShare = onShare
        self.onPractise = onPractise; self.onAgain = onAgain; self.onPickAnother = onPickAnother
        self.heroURL = heroURL; self.heroPose = heroPose
    }

    private var podium: PodiumModel { PodiumModel(board: board, total: summary.total) }
    private var pose: PoseFrame { bestPose ?? PoseySamples.poses[3] }
    private static let dwell = EndTiming.dwell
    private static let wipeLength = EndTiming.wipe

    private func duration(_ page: Int) -> Double {
        switch page {
        case 0: ScorePage.duration
        case 1: podium.duration
        default: ShareWindow.duration
        }
    }

    private var showActions: Bool { page == 2 && takeReady && cardDone }

    public var body: some View {
        TimelineView(.animation) { context in
            let now = context.date
            let t = (completed || reduceMotion) ? 1000 : now.timeIntervalSince(pageStart)
            ZStack(alignment: .top) {
                PoseyTheme.ground.ignoresSafeArea()
                VStack(spacing: 0) {
                    segments(t: t)
                        .padding(.horizontal, PoseyTheme.margin)
                        .padding(.top, PoseyTheme.unit)
                        .padding(.bottom, PoseyTheme.unit * 2)
                        .zIndex(2)
                    pageView(t: t, now: now)
                        .id(page)
                        .transition(reduceMotion ? .opacity : .identity)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                // Once the card has landed its own controls take the touches.
                tapZones.allowsHitTesting(!(page == 2 && cardDone))
                if let wipeStart, !reduceMotion { Wipe(w: now.timeIntervalSince(wipeStart), length: Self.wipeLength) }
            }
        }
        .task(id: "\(page)-\(epoch)-\(completed)") { await drive() }
        .task {
            // The second half of the arriving wipe.
            try? await Task.sleep(for: .seconds(Self.wipeLength / 2))
            wipeStart = nil
        }
        .task(id: link) { qr = QRCode.image(for: link) }
        .task(id: "\(page)-\(clipURL?.absoluteString ?? "")-\(heroURL?.absoluteString ?? "")-\(paywallUp)-\(sharing)") {
            if page == 0 {
                // The replay behind the score: the player's clip once it has been cut.
                if let clipURL { clip.load(clipURL); clip.play(); return }
                #if DEBUG
                // No camera in the simulator: the dance video stands in, arriving a second in like a real clip.
                if heroURL != nil {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    clip.load(heroURL, range: PaywallScreen.heroRange)
                    clip.play()
                }
                #endif
                return
            }
            guard page == 2 else { clip.pause(); return }
            if let clipURL { clip.load(clipURL) } else { clip.load(heroURL, range: PaywallScreen.heroRange) }
            if paywallUp || sharing { clip.pause() } else { clip.play() }
        }
        .onDisappear { clip.pause() }
        .onChange(of: clip.ready) { _, ready in
            if ready, page == 0, replayAt == nil { replayAt = Date() }
            if !ready { replayAt = nil }
        }
        .onChange(of: page) { _, now in replayAt = (now == 0 && clip.ready) ? Date() : nil }
        #if DEBUG
        // Debug only, for screen recordings: `-poseyEndPaywall` turns "Remove silhouette" on about 2 s after the share
        // card lands, which opens the paywall.
        .task(id: page == 2 && cardDone) {
            guard page == 2, cardDone, !isPro, ProcessInfo.processInfo.arguments.contains("-poseyEndPaywall") else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled, overlayOn { setOverlay(false) }
        }
        #endif
        .onChange(of: isPro) { _, pro in
            guard pro else { setOverlay(true); return }
            paywallUp = false
            guard removeAfterPurchase else { return }
            removeAfterPurchase = false
            // Wait for the sheet to leave, then Posey breaks off the dancer.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.55))
                setOverlay(false)
            }
        }
        .sheet(isPresented: $paywallUp) {
            PaywallScreen(clipURL: clipURL, clipPose: clipPose, placeholder: pose, screenAspect: screenAspect,
                          heroURL: heroURL, heroPose: heroPose, onPurchase: onPurchase, onClose: { paywallUp = false })
                .presentationDetents([.large])
                .presentationDragIndicator(.hidden)
                .presentationBackground(PoseyTheme.ground)
        }
        .onChange(of: showActions) { _, show in
            guard show else { actionsIn = false; return }
            withAnimation(reduceMotion ? .easeOut(duration: PoseyTheme.standard) : .spring(response: 0.5, dampingFraction: 0.8)) {
                actionsIn = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.5))
                fire("settle", .settle)
            }
        }
    }

    // MARK: Pieces

    private func segments(t: Double) -> some View {
        HStack(spacing: PoseyTheme.unit / 2) {
            ForEach(0..<3, id: \.self) { i in
                let fill: Double = i < page ? 1 : (i > page ? 0 :
                    (i == 2 ? min(1, t / (ShareWindow.duration + EndTiming.Card.hold)) : min(1, t / (duration(i) + Self.dwell))))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(PoseyTheme.line)
                        Capsule().fill(PoseyTheme.ink).frame(width: proxy.size.width * fill)
                    }
                }
                .frame(height: PoseyTheme.progressHeight)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func pageView(t: Double, now: Date) -> some View {
        switch page {
        // The replay behind the score once the clip is in; until then the best move in the silhouette, waist up.
        case 0:
            let replay = replayAt.map { reduceMotion ? 1 : clamp(now.timeIntervalSince($0) / 0.5) } ?? 0
            ZStack {
                if replay > 0 {
                    ReplayBackdrop(clip: clip, pose: { cardPose(aspect: $0) }, t: t, slam: ScorePage.slam,
                                   length: ScorePage.duration + Self.dwell)
                        .opacity(replay)
                }
                ScorePage(summary: summary, pose: bestPose ?? PoseySamples.poses[3], t: t, replay: replay)
            }
        case 1: PodiumPage(model: podium, youImage: youImage, t: t)
        default: cardPage(t: t)
        }
    }

    private var tapZones: some View {
        HStack(spacing: 0) {
            Color.clear.contentShape(Rectangle()).onTapGesture { back() }
                .accessibilityLabel("Back").accessibilityAddTraits(.isButton)
            Color.clear.contentShape(Rectangle()).onTapGesture { forward() }
                .accessibilityLabel("Next").accessibilityAddTraits(.isButton)
        }
        .ignoresSafeArea()
    }

    private func cardPage(t: Double) -> some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let below = PoseyTheme.buttonHeight + Self.overlayRowHeight + PoseyTheme.unit * 2.5 + proxy.safeAreaInsets.bottom + PoseyTheme.unit
            let enter = Ease.back(min(1, max(0, (t - EndTiming.Card.figure.start) / EndTiming.Card.figure.length)))
            ZStack(alignment: .top) {
                // The video, big: edge to edge under the segments and down past the home indicator.
                ShareWindow(clip: clip, clipPose: cardPose(aspect: Double(w / max(1, h + proxy.safeAreaInsets.bottom))),
                            score: summary.total, pose: pose, code: code, qr: qr,
                            overlayOn: overlayOn, switchedAt: overlaySwitched, t: t,
                            bottomInset: actionsIn ? below : proxy.safeAreaInsets.bottom,
                            onWordmarkHold: { removeAfterPurchase = false; onResetPro() })
                    .frame(width: w, height: h + proxy.safeAreaInsets.bottom)
                    .scaleEffect(0.94 + 0.06 * enter, anchor: .top)
                    .opacity(min(1, max(0, t / 0.15)))
                    .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard) : .spring(response: 0.5, dampingFraction: 0.85), value: actionsIn)
                chrome
                    .frame(maxWidth: .infinity, alignment: .topTrailing)
                    .opacity(actionsIn ? 1 : 0)
                    .allowsHitTesting(actionsIn)
                actions
                    .padding(.bottom, PoseyTheme.unit)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(actionsIn ? 1 : 0)
                    .offset(y: actionsIn ? 0 : PoseyTheme.unit * 6)
                    .allowsHitTesting(actionsIn)
            }
            .frame(maxWidth: .infinity)
        }
        .ignoresSafeArea(edges: .bottom)
    }

    /// The player's clip and its poses; until it arrives, the dance video with the dancer's own poses, fitted the
    /// way the clip layer fills the window (aspect fill).
    private func cardPose(aspect: Double) -> (Double) -> (PoseFrame, PoseFit)? {
        guard clipURL == nil, heroURL != nil, let heroPose else { return clipPose }
        let video = 9.0 / 16
        let fit = aspect < video
            ? PoseFit(scaleX: video / aspect, scaleY: 1, offsetX: (1 - video / aspect) / 2, offsetY: 0)
            : PoseFit(scaleX: 1, scaleY: aspect / video, offsetX: 0, offsetY: (1 - aspect / video) / 2)
        return { t in heroPose(t).map { ($0, fit) } }
    }

    private static let overlayRowHeight: CGFloat = 52

    /// Small round buttons in the window's top corner: practise, go again, close.
    private var chrome: some View {
        HStack(spacing: PoseyTheme.unit) {
            if let onPractise { iconButton("tortoise.fill", label: "Practise the hard part", action: onPractise) }
            iconButton("arrow.counterclockwise", label: "Go again", action: onAgain)
            iconButton("xmark", label: "Close", action: onPickAnother)
        }
        .padding(PoseyTheme.unit * 1.5)
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(PoseyTheme.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(PoseyTheme.cardOverVideo))
                .contentShape(Circle())
        }
        .buttonStyle(PressableIcon())
        .accessibilityLabel(label)
    }

    private var actions: some View {
        VStack(spacing: PoseyTheme.unit * 1.5) {
            HStack(spacing: PoseyTheme.unit * 1.25) {
                FittedFigure(pose: pose, tint: PoseyTheme.silhouette, opacity: 1)
                    .frame(width: 26, height: 30)
                    .opacity(overlayOn ? 1 : 0.35)
                Text("Remove silhouette")
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(PoseyTheme.ink)
                if !isPro {
                    Label("Pro", systemImage: "lock.fill")
                        .font(PoseyTheme.bodyFont(size: 11, weight: .bold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(PoseyTheme.onAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(PoseyTheme.accent))
                        .transition(.scale.combined(with: .opacity))
                }
                Spacer(minLength: PoseyTheme.unit)
                // On removes the silhouette: the inverse of `overlayOn`.
                Toggle("Remove silhouette", isOn: Binding(get: { !overlayOn }, set: { setOverlay(!$0) }))
                    .labelsHidden()
                    .tint(PoseyTheme.accent)
            }
            .padding(.leading, PoseyTheme.unit * 2)
            .padding(.trailing, PoseyTheme.unit * 1.5)
            .frame(height: Self.overlayRowHeight)
            .background(Capsule(style: .continuous).fill(PoseyTheme.cardOverVideo))
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isPro)

            Button("Share to TikTok") { onShare(isPro && !overlayOn) }
                .buttonStyle(PoseyButtonStyle(.primary))
        }
        .padding(.horizontal, PoseyTheme.margin)
    }

    /// Free players keep Posey on their video; switching it off is Pro.
    private func setOverlay(_ on: Bool) {
        if !on && !isPro {
            removeAfterPurchase = true
            paywallUp = true
            return
        }
        guard on != overlayOn else { return }
        overlaySwitched = Date()
        overlayOn = on
        UIImpactFeedbackGenerator(style: on ? .medium : .rigid).impactOccurred()
    }

    // MARK: Driving

    private struct Cue { var time: Double; var key: String; var cue: EndCue; var heavy: Bool }

    private func cues(_ page: Int) -> [Cue] {
        switch page {
        case 0:
            return [Cue(time: ScorePage.rollStart, key: "roll", cue: .roll, heavy: false),
                    Cue(time: ScorePage.slam, key: "slam", cue: .slam, heavy: true)]
        case 1:
            var list = podium.places.sorted { $0.place > $1.place }.map {
                Cue(time: PodiumModel.land($0.place), key: "step\($0.place)", cue: .podiumStep, heavy: $0.place == 1)
            }
            if podium.youRank == 1 { list.append(Cue(time: PodiumModel.land(1) + 0.01, key: "top", cue: .podiumTop, heavy: true)) }
            return list
        default:
            return []
        }
    }

    @MainActor private func drive() async {
        let page = self.page
        if reduceMotion {
            if page == 2 { cardDone = true; fire("card", .cardShown); return }
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled else { return }
            go(page + 1)
            return
        }
        let heavy = UIImpactFeedbackGenerator(style: .heavy)
        let medium = UIImpactFeedbackGenerator(style: .medium)
        heavy.prepare(); medium.prepare()
        if !completed {
            for cue in cues(page) {
                let wait = cue.time - Date().timeIntervalSince(pageStart)
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                if !fired.contains("\(page)-\(cue.key)") { (cue.heavy ? heavy : medium).impactOccurred() }
                fire("\(page)-\(cue.key)", cue.cue)
            }
            let rest = duration(page) - Date().timeIntervalSince(pageStart)
            if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
            guard !Task.isCancelled else { return }
        }
        if page == 2 {
            // Let the finished card be read before the recording starts to close.
            if !completed && !cardDone { try? await Task.sleep(for: .seconds(EndTiming.Card.hold)) }
            guard !Task.isCancelled else { return }
            cardDone = true
            fire("card", .cardShown)
            return
        }
        try? await Task.sleep(for: .seconds(Self.dwell))
        guard !Task.isCancelled else { return }
        go(page + 1)
    }

    private func fire(_ key: String, _ cue: EndCue) {
        guard !fired.contains(key) else { return }
        fired.insert(key)
        onCue(cue)
    }

    private func forward() {
        guard wipeStart == nil else { return }
        if !completed && !reduceMotion { completed = true }
        else if page < 2 { go(page + 1) }
    }

    private func back() {
        guard wipeStart == nil else { return }
        if page > 0 { go(page - 1) } else { start(0) }
    }

    private func go(_ next: Int) {
        guard next >= 0, next <= 2, wipeStart == nil else { return }
        if reduceMotion {
            withAnimation(.easeInOut(duration: PoseyTheme.standard)) { start(next) }
            return
        }
        wipeStart = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.wipeLength / 2))
            start(next)
            try? await Task.sleep(for: .seconds(Self.wipeLength / 2))
            wipeStart = nil
        }
    }

    private func start(_ next: Int) {
        page = next
        pageStart = Date()
        completed = false
        epoch += 1
        if next != 2 { cardDone = false; actionsIn = false }
    }
}

// MARK: - The cut between pages

/// A tilted pink panel that sweeps up over the screen, carrying the wordmark; the page changes while it covers.
private struct Wipe: View {
    var w: Double
    var length: Double

    var body: some View {
        GeometryReader { proxy in
            let h = proxy.size.height
            let p = min(1, max(0, w / length))
            // Fast in, a held cover, fast out.
            let eased = p < 0.5 ? 0.5 * Ease.out(p * 2) : 0.5 + 0.5 * pow((p - 0.5) * 2, 2.2)
            let y = (1 - eased * 2) * h * 1.35
            ZStack {
                PoseyTheme.silhouette
                PoseyWordmark(size: proxy.size.width * 0.3, ink: PoseyTheme.onAccent, oval: PoseyTheme.ink)
            }
            .frame(width: proxy.size.width * 1.6, height: h * 1.5)
            .rotationEffect(.degrees(PoseyTheme.ratingTilt))
            .position(x: proxy.size.width / 2, y: h / 2 + y)
        }
        .ignoresSafeArea()
        .allowsHitTesting(true)
    }
}

// MARK: - Page 1: score

/// The replay behind the score, set like a poster: the clip full-bleed in the screen's shape (so the poses line up as on
/// page 3), slowly pushing in, a little desaturated under a soft pink wash, with the ground strong at the top behind the
/// number and at the foot, clear in the middle where the dancer is. The silhouette dances over the player at its own
/// pink and flashes mint on the slam.
struct ReplayBackdrop: View {
    @ObservedObject var clip: LoopingClip
    /// For the window's aspect: a time into the clip gives the pose and its fit, normalised to the window.
    var pose: (Double) -> (Double) -> (PoseFrame, PoseFit)?
    var t: Double
    var slam: Double
    var length: Double

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let live = clip.ready ? pose(Double(size.width / max(1, size.height)))(clip.time) : nil
            let tau = t - slam
            let flash = tau >= 0 && tau < 0.4
            ZStack {
                PoseyTheme.ground
                ClipLayer(player: clip.player)
                    .saturation(0.72)
                    .overlay {
                        LinearGradient(colors: [PoseyTheme.silhouette.opacity(0.26), PoseyTheme.ground.opacity(0.3)],
                                       startPoint: .top, endPoint: .bottom)
                            .blendMode(BlendMode.softLight)
                    }
                if let live {
                    SilhouetteFigure(pose: live.0, fit: live.1, tint: flash ? PoseyTheme.perfect : PoseyTheme.silhouette,
                                     opacity: flash ? PoseyTheme.silhouetteFlashOpacity : PoseyTheme.silhouetteOpacity)
                }
            }
            .frame(width: size.width, height: size.height)
            .scaleEffect(1 + 0.06 * clamp(t / length))
            .overlay {
                LinearGradient(stops: [.init(color: PoseyTheme.ground.opacity(0.94), location: 0),
                                       .init(color: PoseyTheme.ground.opacity(0.78), location: 0.3),
                                       .init(color: PoseyTheme.ground.opacity(0), location: 0.5),
                                       .init(color: PoseyTheme.ground.opacity(0), location: 0.64),
                                       .init(color: PoseyTheme.ground.opacity(0.88), location: 0.9),
                                       .init(color: PoseyTheme.ground, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ScorePage: View {
    static let rollStart = EndTiming.Score.rollStart
    static let slam = EndTiming.Score.slam
    static let duration = EndTiming.Score.duration

    var summary: ScoreSummary
    var pose: PoseFrame
    var t: Double
    /// 0 to 1 as the replay fades up behind the page: the Peek figure and the ghost ticker fade out, the band drops.
    var replay: Double = 0

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let tau = t - Self.slam
            ZStack(alignment: .topLeading) {
                // Faint ticker behind the figure, clear of the digits.
                Ticker(text: "PERFECT · GOOD · PERFECT · STREAK · ", t: t, speed: 60,
                       font: PoseyTheme.displayFont(size: 64), colour: PoseyTheme.line)
                    .frame(width: w + 300)
                    .rotationEffect(.degrees(PoseyTheme.ratingTilt))
                    .position(x: w / 2, y: h * 0.72)
                    .opacity(1 - replay)

                // The pink band slams in with the number, between the stickers and the figure's head.
                let band = tau < 0 ? 0 : 1 - exp(-tau * 14) * cos(tau * 18)
                Ticker(text: "STREAK \(summary.longestCombo) · YOUR SCORE \(summary.total.grouped) · ", t: t, speed: -90,
                       font: PoseyTheme.displayFont(size: 34), colour: PoseyTheme.onAccent)
                    .padding(.vertical, PoseyTheme.unit * 1.5)
                    .frame(width: w + 300)
                    .background(PoseyTheme.silhouette)
                    .rotationEffect(.degrees(-PoseyTheme.ratingTilt * 0.7))
                    .scaleEffect(x: 1, y: max(0, band))
                    .position(x: w / 2, y: h * (0.5 + 0.32 * Ease.out(replay)))

                // Posey as in the game, holding the best move, rising from the bottom edge with a spring as the score
                // rolls; the edge crops it at the waist. It flashes mint on the slam, like a Perfect.
                let rise = Ease.back(clamp((t - Self.rollStart + 0.1) / 0.9))
                let flash = tau >= 0 && tau < PoseyTheme.silhouetteFlash * 1.4
                SilhouetteFigure(pose: pose, fit: Self.waistUp(pose, width: w, height: h),
                                 tint: flash ? PoseyTheme.perfect : PoseyTheme.silhouette,
                                 opacity: flash ? PoseyTheme.silhouetteFlashOpacity : PoseyTheme.silhouetteOpacity)
                    .frame(width: w, height: h)
                    .offset(y: (1 - rise) * h * 0.5)
                    .opacity(clamp((t - Self.rollStart + 0.1) / 0.2) * (1 - replay))
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: PoseyTheme.unit) {
                    Text("Your score")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                        .foregroundStyle(PoseyTheme.inkMuted)
                        .opacity(clamp(t / 0.25))
                    SlamNumber(total: summary.total, t: t, rollStart: Self.rollStart, slam: Self.slam,
                               size: PoseyTheme.resultsScoreSize * 2.2)
                        .frame(width: w - PoseyTheme.margin * 2, alignment: .leading)
                        .zIndex(1)
                    chips(t: t)
                        .padding(.top, PoseyTheme.unit * 2)
                }
                .padding(.horizontal, PoseyTheme.margin)
                .padding(.top, PoseyTheme.unit * 2)
            }
        }
    }

    /// A fit for a pose normalised to a 9:16 video so that, in a page `width` x `height`, the shoulders are about
    /// half the page wide, centred, and the hips sit just below the bottom edge (no hip bar or legs on screen).
    static func waistUp(_ pose: PoseFrame, width: CGFloat, height: CGFloat) -> PoseFit {
        let j = pose.joints
        guard let ls = j[.leftShoulder], let rs = j[.rightShoulder] else { return .identity }
        let hipY = [j[.leftHip], j[.rightHip], j[.root]].compactMap { $0?.y }.max() ?? (max(ls.y, rs.y) + 0.22)
        let span = max(0.02, abs(ls.x - rs.x))
        let sx = 0.4 / span
        let sy = sx * Double(width) / (9.0 / 16 * Double(height))
        let cx = (ls.x + rs.x) / 2
        return PoseFit(scaleX: sx, scaleY: sy, offsetX: 0.5 - cx * sx, offsetY: 1.1 - hipY * sy)
    }

    private func chips(t: Double) -> some View {
        let items: [(String, Color, Color, Double)] = [
            ("\(summary.perfect.grouped) Perfect", PoseyTheme.perfect, PoseyTheme.onAccent, -7),
            ("\(summary.good.grouped) Good", PoseyTheme.good, PoseyTheme.onAccent, 5),
            ("\(summary.miss.grouped) Miss", PoseyTheme.miss, PoseyTheme.onAccent, -3),
            ("\(summary.longestCombo) streak", PoseyTheme.silhouette, PoseyTheme.onAccent, 7),
        ]
        return VStack(alignment: .leading, spacing: PoseyTheme.unit * 1.5) {
            ForEach(0..<2, id: \.self) { r in
                HStack(spacing: PoseyTheme.unit * 1.5) {
                    ForEach(0..<2, id: \.self) { c in
                        let i = r * 2 + c
                        let p = clamp((t - (EndTiming.Score.chipsStart + Double(i) * EndTiming.Score.chipGap)) / EndTiming.Score.chipLength)
                        Sticker(text: items[i].0, fill: items[i].1, ink: items[i].2, tilt: items[i].3)
                            .scaleEffect(max(0.001, Ease.back(p)))
                            .opacity(p > 0 ? 1 : 0)
                    }
                }
                .padding(.leading, r == 1 ? PoseyTheme.unit * 3 : 0)
            }
        }
    }
}

/// The number that rolls up, slams with a punch and takes the hard shadow and tilt, with shards behind it.
struct SlamNumber: View {
    var total: Int
    var t: Double
    var rollStart: Double
    var slam: Double
    var size: CGFloat
    var bursts: [ShardBurst.Burst]? = nil

    var body: some View {
        let roll = clamp((t - rollStart) / (slam - rollStart))
        let value = t >= slam ? total : Int((Double(total) * (1 - pow(1 - roll, 3.4))).rounded())
        let tau = t - slam
        let scale: CGFloat
        let tilt: Double
        if tau < 0 {
            scale = 0.82 + 0.14 * CGFloat(1 - pow(1 - roll, 2))
            tilt = 0
        } else if tau < 0.06 {
            scale = 0.96 + (1.25 - 0.96) * CGFloat(tau / 0.06)
            tilt = PoseyTheme.ratingTilt * tau / 0.06 * 1.2
        } else {
            let s = tau - 0.06
            scale = 1 + 0.25 * CGFloat(exp(-s * 11) * cos(s * 28))
            tilt = PoseyTheme.ratingTilt * (1 + 0.2 * exp(-s * 10) * cos(s * 24))
        }
        return ZStack {
            Text(value.grouped).foregroundStyle(PoseyTheme.ratingShadow)
                .offset(y: PoseyTheme.ratingShadowY * 2)
                .opacity(tau >= 0 ? 1 : 0)
            Text(value.grouped).foregroundStyle(PoseyTheme.ink)
        }
        .font(PoseyTheme.displayFont(size: size))
        .lineLimit(1)
        .minimumScaleFactor(0.3)
        .scaleEffect(scale)
        .rotationEffect(.degrees(tilt))
        .opacity(t < rollStart ? 0.3 : 1)
        .background {
            ShardBurst(t: t, bursts: bursts ?? [ShardBurst.Burst(start: slam, count: 80, power: 1.1, seed: 7)])
                .frame(width: 900, height: 900)
                .allowsHitTesting(false)
        }
        .accessibilityLabel("Your score \(total.grouped)")
    }
}

/// A tilted sticker chip with a hard shadow.
struct Sticker: View {
    var text: String
    var fill: Color
    var ink: Color
    var tilt: Double

    var body: some View {
        Text(text)
            .font(PoseyTheme.displayFont(size: 20))
            .foregroundStyle(ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, PoseyTheme.unit * 1.75)
            .padding(.vertical, PoseyTheme.unit * 1.1)
            .background {
                Capsule().fill(PoseyTheme.ratingShadow).offset(y: PoseyTheme.ratingShadowY + 1)
                Capsule().fill(fill)
            }
            .rotationEffect(.degrees(tilt))
    }
}

/// Words sliding sideways forever. `speed` in points per second; negative runs the other way.
struct Ticker: View {
    var text: String
    var t: Double
    var speed: CGFloat
    var font: Font
    var colour: Color
    @State private var segment: CGFloat = 0

    var body: some View {
        let moved = abs(CGFloat(t) * speed)
        let m = segment > 0 ? moved.truncatingRemainder(dividingBy: segment) : 0
        let offset = speed >= 0 ? -m : (segment > 0 ? m - segment : 0)
        HStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { _ in Text(text) }
        }
        .font(font)
        .foregroundStyle(colour)
        .lineLimit(1)
        .fixedSize()
        .background(alignment: .leading) {
            Text(text).font(font).fixedSize().hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { segment = $0 }
        }
        .offset(x: offset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .accessibilityHidden(true)
    }
}

// MARK: - Page 2: podium

struct PodiumModel {
    struct Place { var row: BoardRow; var place: Int }

    let places: [Place]
    let you: BoardRow
    let youRank: Int
    let toBeat: (name: String, gap: Int)?
    let names: [String]

    init(board: [BoardRow], total: Int) {
        var rows = board
        if !rows.contains(where: { $0.isYou }) { rows.append(BoardRow(id: "you", name: "You", score: total, isYou: true)) }
        let ranked = Ranking.ranked(rows)
        places = ranked.prefix(3).map { Place(row: $0.row, place: $0.rank) }
        let me = ranked.first { $0.row.isYou }!
        you = me.row
        youRank = me.rank
        if me.rank > 3, let third = ranked.first(where: { $0.rank == 3 }) {
            toBeat = (third.row.name, max(1, third.row.score - me.row.score))
        } else {
            toBeat = nil
        }
        names = places.map { $0.row.name.uppercased() }
    }

    var youOnPodium: Bool { youRank <= 3 }
    var accentPlace: Int { youOnPodium ? youRank : 1 }

    private static func slot(_ place: Int) -> (rise: Double, land: Double) {
        place == 3 ? EndTiming.Podium.third : (place == 2 ? EndTiming.Podium.second : EndTiming.Podium.first)
    }
    static func rise(_ place: Int) -> Double { slot(place).rise }
    static func land(_ place: Int) -> Double { slot(place).land }
    static let pause = EndTiming.Podium.pause
    static let heading = EndTiming.Podium.heading
    static let row = EndTiming.Podium.youRow
    var duration: Double { youOnPodium ? EndTiming.Podium.duration.onPodium : EndTiming.Podium.duration.offPodium }
}

struct PodiumPage: View {
    var model: PodiumModel
    var youImage: UIImage?
    var t: Double

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let gap = PoseyTheme.unit
            let blockW = (w - PoseyTheme.margin * 2 - gap * 2) / 3
            // The drum-roll: everything dims while first place waits.
            let dimIn = clamp((t - PodiumModel.pause.start) / 0.25)
            let dimOut = clamp((t - PodiumModel.land(1)) / 0.3)
            let dim = dimIn * (1 - dimOut)
            ZStack(alignment: .topLeading) {
                Ticker(text: model.names.joined(separator: " · ") + " · ", t: t, speed: 50,
                       font: PoseyTheme.displayFont(size: 64), colour: PoseyTheme.line)
                    .frame(width: w + 300)
                    .rotationEffect(.degrees(PoseyTheme.ratingTilt))
                    .position(x: w / 2, y: h * 0.24)

                // A beam over the empty first place during the pause.
                LinearGradient(colors: [PoseyTheme.silhouette.opacity(0.4), PoseyTheme.silhouette.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: blockW * 1.9, height: h)
                    // Soft sides, so it reads as light and not as a panel.
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.5),
                                                 .init(color: .clear, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .blur(radius: 14)
                    .position(x: w / 2, y: h / 2)
                    .opacity(dim)

                heading
                    .padding(.horizontal, PoseyTheme.margin)
                    .padding(.top, PoseyTheme.unit * 2)

                ForEach(model.places, id: \.row.id) { place in
                    let col: CGFloat = place.place == 2 ? 0 : (place.place == 1 ? 1 : 2)
                    let x = PoseyTheme.margin + blockW / 2 + col * (blockW + gap)
                    let height = max(PoseyTheme.boardRowHeight * 2.3, h * (place.place == 1 ? 0.56 : (place.place == 2 ? 0.42 : 0.30)))
                    PodiumBlock(place: place, accent: place.place == model.accentPlace, youImage: youImage,
                                width: blockW, height: height, t: t, isTopYou: place.place == 1 && place.row.isYou)
                        .position(x: x, y: h - height / 2)
                        .opacity(place.place == 1 ? 1 : 1 - 0.55 * dim)
                }

                if !model.youOnPodium { youRow(w: w).position(x: w / 2, y: h - PoseyTheme.boardRowHeight * 0.9) }
            }
        }
    }

    private var heading: some View {
        let p = clamp((t - PodiumModel.heading) / 0.35)
        let text = model.youRank == 1 ? "You're top" : "You're \(Ranking.ordinal(model.youRank))"
        return ZStack(alignment: .topLeading) {
            Text("Your friends")
                .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                .foregroundStyle(PoseyTheme.inkMuted)
                .opacity(clamp(t / 0.25) * (1 - p))
            HardShadowText(text: text, font: PoseyTheme.displayFont(size: PoseyTheme.titleSize * 1.7),
                           colour: model.youRank == 1 ? PoseyTheme.silhouette : PoseyTheme.ink,
                           shadowY: PoseyTheme.ratingShadowY * 1.5)
                .scaleEffect(p > 0 ? 1 + 0.6 * (1 - Ease.back(p)) : 0.001, anchor: .leading)
                .opacity(p > 0 ? 1 : 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func youRow(w: CGFloat) -> some View {
        let p = Ease.back(clamp((t - PodiumModel.row) / 0.45))
        return HStack(spacing: PoseyTheme.unit * 1.5) {
            YouAvatar(image: youImage, size: PoseyTheme.boardRowHeight - PoseyTheme.unit)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.you.name)
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .bold))
                    .foregroundStyle(PoseyTheme.ink)
                if let beat = model.toBeat {
                    Text("\(beat.gap.grouped) to beat \(beat.name)")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                        .foregroundStyle(PoseyTheme.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: PoseyTheme.unit)
            Text(model.you.score.grouped)
                .font(PoseyTheme.displayFont(size: 20))
                .foregroundStyle(PoseyTheme.ink)
        }
        .padding(.horizontal, PoseyTheme.unit * 1.5)
        .frame(width: w - PoseyTheme.margin * 2, height: PoseyTheme.boardRowHeight + PoseyTheme.unit * 2)
        .background {
            RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous).fill(PoseyTheme.card)
            RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous).strokeBorder(PoseyTheme.accent, lineWidth: 2)
        }
        .offset(y: (1 - p) * 220)
        .opacity(t >= PodiumModel.row ? 1 : 0)
    }
}

/// One podium step: the block rises, the avatar drops on it with a squash, the score counts up.
struct PodiumBlock: View {
    var place: PodiumModel.Place
    var accent: Bool
    var youImage: UIImage?
    var width: CGFloat
    var height: CGFloat
    var t: Double
    var isTopYou: Bool

    var body: some View {
        let first = place.place == 1
        let rise = Ease.back(clamp((t - PodiumModel.rise(place.place))
                                   / (first ? EndTiming.Podium.riseLength.first : EndTiming.Podium.riseLength.others)))
        let land = PodiumModel.land(place.place)
        let dropStart = land - (first ? EndTiming.Podium.dropLength.first : EndTiming.Podium.dropLength.others)
        let drop = clamp((t - dropStart) / (land - dropStart))
        let tau = t - land
        let squash = tau >= 0 ? 0.22 * exp(-tau * 8) * cos(tau * 26) : 0
        let avatar = width * 0.64
        let count = Int((Double(place.row.score) * Ease.out(clamp(tau / EndTiming.Podium.countUp))).rounded())
        let bleed: CGFloat = 80
        let fg = accent ? PoseyTheme.onAccent : PoseyTheme.ink

        return ZStack(alignment: .top) {
            // The block, rising from below and running off the bottom of the screen; the place number sits whole inside it.
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
                    .fill(accent ? PoseyTheme.accent : PoseyTheme.card)
                VStack(spacing: 2) {
                    Text(place.row.name)
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .bold))
                        .foregroundStyle(fg)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(count.grouped)
                        .font(PoseyTheme.displayFont(size: 17))
                        .foregroundStyle(fg)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .opacity(tau >= 0 ? 1 : 0)
                }
                .padding(.top, PoseyTheme.unit * 1.5)
                .padding(.horizontal, PoseyTheme.unit)
                Text("\(place.place)")
                    .font(PoseyTheme.displayFont(size: width * 0.95))
                    .foregroundStyle(fg.opacity(accent ? 0.9 : 0.16))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(height: width * 0.8)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, bleed + PoseyTheme.unit * 1.5)
            }
            .frame(width: width, height: height + bleed)
            .clipShape(RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous))
            .offset(y: (1 - rise) * (height + bleed + 60))

            // The avatar falls (gravity), lands with a squash.
            Group {
                if place.row.isYou {
                    YouAvatar(image: youImage, size: avatar)
                } else {
                    Avatar(name: place.row.name, imageName: place.row.imageName, size: avatar)
                }
            }
            .overlay(Circle().strokeBorder(PoseyTheme.ink, lineWidth: 3))
            .scaleEffect(x: 1 + squash, y: 1 - squash, anchor: .bottom)
            .background {
                if isTopYou {
                    ShardBurst(t: t, bursts: [ShardBurst.Burst(start: land, count: 110, power: 1.4, seed: 23)])
                        .frame(width: 900, height: 900)
                        .allowsHitTesting(false)
                }
            }
            .offset(y: -avatar - PoseyTheme.unit / 2 - (1 - drop * drop) * 700)
            .opacity(drop > 0 ? 1 : 0)
        }
        .frame(width: width, height: height, alignment: .top)
    }
}

/// Your face: the given photo, or a pink circle with Posey in it.
struct YouAvatar: View {
    var image: UIImage?
    var size: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                PoseyTheme.silhouette
                FittedFigure(pose: PoseySamples.poses[3], tint: PoseyTheme.onAccent, opacity: 1)
                    .padding(size * 0.12)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

// MARK: - Page 3: the share window

private struct PressableIcon: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.easeOut(duration: PoseyTheme.quick), value: configuration.isPressed)
    }
}

/// The story window: the player's clip with Posey over them, "Beat 8,420" across the lower third, the wordmark
/// bottom left and the QR code with the dance code as one sticker bottom right. Sizes are written for a window
/// 390 points wide and scale with it. Elements land in sequence over `duration`; at a large `t` it is finished.
struct ShareWindow: View {
    static let duration = EndTiming.Card.duration

    @ObservedObject var clip: LoopingClip
    var clipPose: (Double) -> (PoseFrame, PoseFit)?
    var score: Int
    var pose: PoseFrame
    var code: String
    var qr: UIImage?
    var overlayOn: Bool
    var switchedAt: Date?
    var t: Double
    /// Room kept at the foot for the controls laid over the video.
    var bottomInset: CGFloat = 0
    var onWordmarkHold: () -> Void = {}

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let ui = w / 390
            let c = EndTiming.Card.self
            let scrim = clamp((t - c.band.start) / c.band.length)
            let beat = clamp((t - c.beat.start) / c.beat.length)
            let beatScale = beat <= 0 ? 0 : 1 + 0.9 * pow(1 - beat, 2) + 0.06 * sin(beat * .pi)
            let brand = Ease.out(clamp((t - c.wordmark.start) / c.wordmark.length))
            let tile = Ease.back(clamp((t - c.qr.start) / c.qr.length))
            let line = clamp((t - c.code.start) / c.code.length)
            ZStack(alignment: .bottom) {
                DancerWindow(clip: clip, clipPose: clipPose, placeholder: pose, overlayOn: overlayOn, switchedAt: switchedAt)

                // Ground rising from the bottom so the words read on any room.
                LinearGradient(colors: [PoseyTheme.ground.opacity(0), PoseyTheme.ground.opacity(0.86)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: h * 0.44 + bottomInset)
                    .opacity(scrim)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 20 * ui) {
                    HardShadowText(text: "Beat \(score.grouped)", font: PoseyTheme.displayFont(size: 54 * ui),
                                   colour: PoseyTheme.ink, shadowY: max(PoseyTheme.ratingShadowY, 5 * ui))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .scaleEffect(max(0.001, beatScale), anchor: .leading)
                        .opacity(beat > 0 ? 1 : 0)
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 6 * ui) {
                            PoseyWordmark(size: 36 * ui)
                                .contentShape(Rectangle())
                                .onLongPressGesture(minimumDuration: 1.2, perform: onWordmarkHold)
                            Text("Scan to play")
                                .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize * ui, weight: .semibold))
                                .foregroundStyle(PoseyTheme.ink)
                                .opacity(line)
                        }
                        .shadow(color: PoseyTheme.videoShadow, radius: PoseyTheme.videoShadowRadius, y: PoseyTheme.videoShadowY)
                        .offset(x: (1 - brand) * -w * 0.7)
                        Spacer(minLength: 0)
                        qrSticker(width: 96 * ui, ui: ui, line: line)
                            .scaleEffect(max(0.001, tile), anchor: .bottomTrailing)
                    }
                }
                .padding(.horizontal, 22 * ui)
                .padding(.bottom, 24 * ui + bottomInset)
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }

    /// The QR code and the dance code on one light tile: the tile's own margin is the code's quiet zone.
    private func qrSticker(width: CGFloat, ui: CGFloat, line: Double) -> some View {
        VStack(spacing: 3 * ui) {
            ZStack {
                if let qr {
                    Image(uiImage: qr).interpolation(.none).resizable().aspectRatio(1, contentMode: .fit)
                }
            }
            .frame(width: width - 16 * ui, height: width - 16 * ui)
            Text(code.uppercased())
                .font(PoseyTheme.displayFont(size: 15 * ui))
                .tracking(2 * ui)
                .foregroundStyle(PoseyTheme.ground)
                .opacity(line)
        }
        .padding(.top, 8 * ui)
        .padding(.bottom, 5 * ui)
        .frame(width: width)
        .background {
            RoundedRectangle(cornerRadius: 14 * ui, style: .continuous).fill(PoseyTheme.ratingShadow).offset(y: 4 * ui)
            RoundedRectangle(cornerRadius: 14 * ui, style: .continuous).fill(PoseyTheme.ink)
        }
        .rotationEffect(.degrees(3))
        .accessibilityLabel("Dance code \(code)")
    }
}

enum QRCode {
    /// Dark modules in `ground`, light in `ink`, medium error correction (bigger modules, easier to scan from a
    /// video), one pixel per module (scale with `.none`).
    static func image(for url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage else { return nil }
        let colour = CIFilter.falseColor()
        colour.inputImage = code
        colour.color0 = CIColor(color: UIColor(PoseyTheme.ground))
        colour.color1 = CIColor(color: UIColor(PoseyTheme.ink))
        guard let out = colour.outputImage,
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private func clamp(_ x: Double) -> Double { min(1, max(0, x)) }

// MARK: - Previews

private struct LoopingPage<Content: View>: View {
    var length: Double
    @ViewBuilder var content: (Double) -> Content
    @State private var start = Date()
    var body: some View {
        TimelineView(.animation) { context in
            content(context.date.timeIntervalSince(start).truncatingRemainder(dividingBy: length))
        }
        .background(PoseyTheme.ground.ignoresSafeArea())
    }
}

#Preview("End sequence") {
    struct Demo: View {
        @State var ready = false
        var body: some View {
            EndSequence(summary: PoseySamples.summary, bestPose: PoseySamples.poses[3], board: PoseySamples.board,
                        code: "K7Q2", link: URL(string: "https://posey.app/d/K7Q2")!, takeReady: ready,
                        onShare: { _ in }, onPractise: {}, onAgain: {}, onPickAnother: {})
                .task { try? await Task.sleep(for: .seconds(17)); ready = true }
        }
    }
    return Demo()
}

#Preview("Page 1: score") {
    LoopingPage(length: 6) { t in ScorePage(summary: PoseySamples.summary, pose: PoseySamples.poses[3], t: t) }
}

#Preview("Page 2: podium, you 2nd") {
    LoopingPage(length: 7.5) { t in PodiumPage(model: PodiumModel(board: PoseySamples.board, total: PoseySamples.summary.total), youImage: nil, t: t) }
}

#Preview("Page 2: podium, you top") {
    LoopingPage(length: 7.5) { t in
        PodiumPage(model: PodiumModel(board: PoseySamples.board.filter { $0.id != "maya" }, total: PoseySamples.summary.total), youImage: nil, t: t)
    }
}

#Preview("Page 2: you 4th") {
    LoopingPage(length: 7.5) { t in
        PodiumPage(model: PodiumModel(board: PoseySamples.board.map { var r = $0; if r.isYou { r.score = 5_000 }; return r },
                                      total: 5_000), youImage: nil, t: t)
    }
}

#Preview("Page 3: window") {
    LoopingPage(length: 4.5) { t in
        ShareWindow(clip: LoopingClip(), clipPose: { _ in nil }, score: PoseySamples.summary.total,
                    pose: PoseySamples.poses[3], code: "K7Q2",
                    qr: QRCode.image(for: URL(string: "posey://d/K7Q2?beat=8420")!), overlayOn: true, switchedAt: nil, t: t)
            .aspectRatio(9.0 / 19.5, contentMode: .fit)
    }
}
#endif
