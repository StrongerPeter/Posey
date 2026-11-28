#if canImport(UIKit)
import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins
import PoseyCore
import PoseyDesign

/// Moments in the end sequence, for sound. Each fires once per sequence.
public enum EndCue: Sendable, Hashable { case roll, slam, podiumStep, podiumTop, cardShown, settle }

/// What the app shows after a dance: three story pages with a segmented bar at the top.
/// 1. Your score: the roll, the slam with shards, the counts as stickers. 2. Friends on a podium, 3rd, 2nd, then 1st
/// after a pause. 3. The share card with a QR code for `link` (stays). Pages advance by themselves; tap the right half
/// to finish a page's animation and then skip, the left half to go back and replay. Until `takeReady` is true nothing
/// but the pages and the segments is on screen (the screen is being recorded); then the card makes room for actions.
public struct EndSequence: View {
    public var summary: ScoreSummary
    public var bestPose: PoseFrame?
    public var board: [BoardRow]
    public var youImage: UIImage?
    public var code: String
    public var link: URL
    public var takeReady: Bool
    public var onCue: (EndCue) -> Void
    public var onShare: (UIImage?) -> Void
    public var onBoard: () -> Void
    public var onAgain: () -> Void
    public var onPickAnother: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var pageStart = Date()
    @State private var completed = false
    @State private var epoch = 0
    @State private var fired: Set<String> = []
    @State private var wipeStart: Date?
    @State private var cardDone = false
    @State private var actionsIn = false
    @State private var copied = false
    @State private var qr: UIImage?

    public init(summary: ScoreSummary, bestPose: PoseFrame?, board: [BoardRow], youImage: UIImage? = nil,
                code: String, link: URL, takeReady: Bool,
                onCue: @escaping (EndCue) -> Void = { _ in },
                onShare: @escaping (UIImage?) -> Void,
                onBoard: @escaping () -> Void, onAgain: @escaping () -> Void, onPickAnother: @escaping () -> Void) {
        self.summary = summary; self.bestPose = bestPose; self.board = board; self.youImage = youImage
        self.code = code; self.link = link; self.takeReady = takeReady; self.onCue = onCue; self.onShare = onShare
        self.onBoard = onBoard; self.onAgain = onAgain; self.onPickAnother = onPickAnother
    }

    private var podium: PodiumModel { PodiumModel(board: board, total: summary.total) }
    private var pose: PoseFrame { bestPose ?? PoseySamples.poses[3] }
    private static let dwell = 0.6
    private static let wipeLength = 0.5

    private func duration(_ page: Int) -> Double {
        switch page {
        case 0: ScorePage.duration
        case 1: podium.duration
        default: ShareCard.duration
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
                    pageView(t: t)
                        .id(page)
                        .transition(reduceMotion ? .opacity : .identity)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                tapZones
                if let wipeStart { Wipe(w: now.timeIntervalSince(wipeStart), length: Self.wipeLength) }
            }
        }
        .task(id: "\(page)-\(epoch)-\(completed)") { await drive() }
        .task(id: link) { qr = QRCode.image(for: link) }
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
                    (i == 2 ? min(1, t / ShareCard.duration) : min(1, t / (duration(i) + Self.dwell))))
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

    @ViewBuilder private func pageView(t: Double) -> some View {
        switch page {
        case 0: ScorePage(summary: summary, pose: pose, t: t)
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
            let w = min(proxy.size.width, proxy.size.height * 9 / 16)
            let h = w * 16 / 9
            let actionsHeight = PoseyTheme.buttonHeight + 44 * 2 + PoseyTheme.unit * 4
            let ready = min(1, (proxy.size.height - actionsHeight) / h)
            ZStack(alignment: .top) {
                ShareCard(score: summary.total, pose: pose, code: code, qr: qr, t: t)
                    .frame(width: w, height: h)
                    .clipShape(RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous))
                    .scaleEffect(actionsIn ? ready : 1, anchor: .top)
                    .frame(maxWidth: .infinity)
                actions
                    .frame(height: actionsHeight, alignment: .bottom)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .opacity(actionsIn ? 1 : 0)
                    .offset(y: actionsIn ? 0 : PoseyTheme.unit * 6)
                    .allowsHitTesting(actionsIn)
                    .zIndex(3)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: PoseyTheme.unit) {
            Button("Share to story") { onShare(renderCard()) }
                .buttonStyle(PoseyButtonStyle(.primary))
            HStack(spacing: PoseyTheme.unit) {
                Button(copied ? "Copied" : "Copy link") {
                    UIPasteboard.general.string = link.absoluteString
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                }
                .buttonStyle(PoseyButtonStyle(.quiet))
                .animation(.easeOut(duration: PoseyTheme.quick), value: copied)
                Button("See the board", action: onBoard).buttonStyle(PoseyButtonStyle(.quiet))
            }
            HStack(spacing: PoseyTheme.unit) {
                Button("Go again", action: onAgain).buttonStyle(PoseyButtonStyle(.quiet))
                Button("Pick another", action: onPickAnother).buttonStyle(PoseyButtonStyle(.quiet))
            }
        }
        .padding(.horizontal, PoseyTheme.margin)
        .background(alignment: .bottom) {
            PoseyTheme.ground.frame(height: 400).offset(y: 300).ignoresSafeArea()
        }
    }

    /// The card at 1080 x 1920, in its final state, without the progress segments.
    @MainActor private func renderCard() -> UIImage? {
        let renderer = ImageRenderer(content:
            ShareCard(score: summary.total, pose: pose, code: code, qr: qr, t: 1000)
                .frame(width: 1080, height: 1920)
                .environment(\.colorScheme, .dark))
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(width: 1080, height: 1920)
        return renderer.uiImage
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
                Text("posey")
                    .font(PoseyTheme.displayFont(size: proxy.size.width * 0.32))
                    .foregroundStyle(PoseyTheme.onAccent)
                    .lineLimit(1)
                    .fixedSize()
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

struct ScorePage: View {
    static let rollStart = 0.25
    static let slam = 1.55
    static let duration = 3.2

    var summary: ScoreSummary
    var pose: PoseFrame
    var t: Double

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let tau = t - Self.slam
            ZStack(alignment: .topLeading) {
                // Faint ticker behind the number.
                Ticker(text: "PERFECT · GOOD · PERFECT · COMBO · ", t: t, speed: 60,
                       font: PoseyTheme.displayFont(size: 64), colour: PoseyTheme.line)
                    .frame(width: w + 300)
                    .rotationEffect(.degrees(PoseyTheme.ratingTilt))
                    .position(x: w / 2, y: h * 0.2)

                // Posey rises in from the bottom right, bleeding off the edge.
                let rise = Ease.back(clamp((t - 0.1) / 0.6))
                FittedFigure(pose: pose, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity, framing: .bounds)
                    .frame(width: w * 0.8, height: h * 0.55)
                    .position(x: w * 0.68, y: h * 0.74 + (1 - rise) * h * 0.4)
                    .opacity(clamp((t - 0.1) / 0.2))

                // The pink band slams in with the number.
                let band = tau < 0 ? 0 : 1 - exp(-tau * 14) * cos(tau * 18)
                Ticker(text: "COMBO ×\(summary.longestCombo) · YOUR SCORE \(summary.total.grouped) · ", t: t, speed: -90,
                       font: PoseyTheme.displayFont(size: 34), colour: PoseyTheme.onAccent)
                    .padding(.vertical, PoseyTheme.unit * 1.5)
                    .frame(width: w + 300)
                    .background(PoseyTheme.silhouette)
                    .rotationEffect(.degrees(-PoseyTheme.ratingTilt * 0.7))
                    .scaleEffect(x: 1, y: max(0, band))
                    .position(x: w / 2, y: h * 0.8)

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

    private func chips(t: Double) -> some View {
        let items: [(String, Color, Color, Double)] = [
            ("\(summary.perfect.grouped) Perfect", PoseyTheme.perfect, PoseyTheme.onAccent, -7),
            ("\(summary.good.grouped) Good", PoseyTheme.good, PoseyTheme.onAccent, 5),
            ("\(summary.miss.grouped) Miss", PoseyTheme.miss, PoseyTheme.onAccent, -3),
            ("×\(summary.longestCombo) combo", PoseyTheme.silhouette, PoseyTheme.onAccent, 7),
        ]
        return VStack(alignment: .leading, spacing: PoseyTheme.unit * 1.5) {
            ForEach(0..<2, id: \.self) { r in
                HStack(spacing: PoseyTheme.unit * 1.5) {
                    ForEach(0..<2, id: \.self) { c in
                        let i = r * 2 + c
                        let p = clamp((t - (1.85 + Double(i) * 0.2)) / 0.32)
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
        names = places.map { $0.row.isYou ? "YOU" : $0.row.name.uppercased() }
    }

    var youOnPodium: Bool { youRank <= 3 }
    var accentPlace: Int { youOnPodium ? youRank : 1 }

    static func rise(_ place: Int) -> Double { place == 3 ? 0.35 : (place == 2 ? 1.15 : 2.55) }
    static func land(_ place: Int) -> Double { place == 1 ? 3.15 : rise(place) + 0.55 }
    static let pause = (start: 1.95, end: 2.55)
    static let heading = 3.3
    static let row = 3.55
    var duration: Double { youOnPodium ? 4.0 : 4.4 }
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
                LinearGradient(colors: [PoseyTheme.silhouette.opacity(0.35), PoseyTheme.silhouette.opacity(0)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(width: blockW * 1.3, height: h)
                    .position(x: w / 2, y: h / 2)
                    .opacity(dim)

                heading
                    .padding(.horizontal, PoseyTheme.margin)
                    .padding(.top, PoseyTheme.unit * 2)

                ForEach(model.places, id: \.row.id) { place in
                    let col: CGFloat = place.place == 2 ? 0 : (place.place == 1 ? 1 : 2)
                    let x = PoseyTheme.margin + blockW / 2 + col * (blockW + gap)
                    let height = max(PoseyTheme.boardRowHeight * 2.3, h * (place.place == 1 ? 0.33 : (place.place == 2 ? 0.25 : 0.19)))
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
                Text("You")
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
        let rise = Ease.back(clamp((t - PodiumModel.rise(place.place)) / (place.place == 1 ? 0.3 : 0.4)))
        let land = PodiumModel.land(place.place)
        let dropStart = land - (place.place == 1 ? 0.3 : 0.25)
        let drop = clamp((t - dropStart) / (land - dropStart))
        let tau = t - land
        let squash = tau >= 0 ? 0.22 * exp(-tau * 8) * cos(tau * 26) : 0
        let avatar = width * 0.64
        let count = Int((Double(place.row.score) * Ease.out(clamp(tau / 0.6))).rounded())
        let bleed: CGFloat = 80
        let fg = accent ? PoseyTheme.onAccent : PoseyTheme.ink

        return ZStack(alignment: .top) {
            // The block, rising from below; the place number bleeds off its bottom.
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
                    .fill(accent ? PoseyTheme.accent : PoseyTheme.card)
                VStack(spacing: 2) {
                    Text(place.row.isYou ? "You" : place.row.name)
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
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .offset(y: width * 0.2)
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

// MARK: - Page 3: the share card

/// The 9:16 story card. Sized from its frame (sizes written for 1080 x 1920 are scaled to it).
/// Elements land in sequence over `duration`; at a large `t` it is the finished card.
struct ShareCard: View {
    static let duration = 1.2

    var score: Int
    var pose: PoseFrame
    var code: String
    var qr: UIImage?
    var t: Double

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let s = w / 1080
            let ui = w / 440
            let fig = Ease.back(clamp(t / 0.45))
            let beat = clamp((t - 0.35) / 0.25)
            let beatScale = beat <= 0 ? 0 : 1 + 0.9 * pow(1 - beat, 2) + 0.06 * sin(beat * .pi)
            let brand = Ease.out(clamp((t - 0.7) / 0.25))
            let tile = Ease.back(clamp((t - 0.85) / 0.3))
            let line = clamp((t - 1.0) / 0.2)
            ZStack(alignment: .topLeading) {
                PoseyTheme.ground

                FittedFigure(pose: pose, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteFlashOpacity, framing: .steady)
                    .frame(width: w * 0.95, height: h * 0.62)
                    .scaleEffect(0.6 + 0.4 * fig)
                    .opacity(clamp(t / 0.15))
                    .position(x: w / 2, y: h * 0.36)

                Ticker(text: "PLAY ME · POSEY · BEAT IT · ", t: t, speed: -80 * ui,
                       font: PoseyTheme.displayFont(size: 46 * ui), colour: PoseyTheme.onAccent)
                    .padding(.vertical, 14 * ui)
                    .frame(width: w + 400 * ui)
                    .background(PoseyTheme.silhouette)
                    .rotationEffect(.degrees(-PoseyTheme.ratingTilt * 0.6))
                    .position(x: w / 2, y: h * 0.6)
                    .opacity(clamp((t - 0.1) / 0.2))

                HardShadowText(text: "Beat \(score.grouped)",
                               font: PoseyTheme.displayFont(size: PoseyTheme.endCardBeatSize * s * 1.1),
                               colour: PoseyTheme.ink, shadowY: max(PoseyTheme.ratingShadowY, 8 * s))
                    .frame(width: w - PoseyTheme.endCardMargin * s)
                    .scaleEffect(max(0.001, beatScale))
                    .opacity(beat > 0 ? 1 : 0)
                    .position(x: w / 2, y: h * 0.52)

                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        Text("posey")
                            .font(PoseyTheme.displayFont(size: PoseyTheme.endCardCodeSize * s * 1.3))
                            .foregroundStyle(PoseyTheme.silhouette)
                            .lineLimit(1)
                            .fixedSize()
                            .offset(x: (1 - brand) * -w * 0.6)
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 10 * s) {
                            qrTile(width: w * 0.3, s: s)
                                .scaleEffect(max(0.001, tile), anchor: .bottomTrailing)
                            Text(code.uppercased())
                                .font(PoseyTheme.displayFont(size: PoseyTheme.endCardCodeSize * s))
                                .foregroundStyle(PoseyTheme.ink)
                                .tracking(6 * s)
                                .opacity(line)
                            Text("Scan to play")
                                .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize * ui, weight: .semibold))
                                .foregroundStyle(PoseyTheme.inkMuted)
                                .opacity(line)
                        }
                    }
                }
                .padding(PoseyTheme.endCardMargin * s)
            }
            .frame(width: w, height: h)
            .clipped()
        }
    }

    private func qrTile(width: CGFloat, s: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: width * 0.1, style: .continuous).fill(PoseyTheme.ink)
            if let qr {
                Image(uiImage: qr).interpolation(.none).resizable().aspectRatio(1, contentMode: .fit)
                    .padding(width * 0.08)
            }
        }
        .frame(width: width, height: width)
        .rotationEffect(.degrees(-PoseyTheme.ratingTilt * 0.4))
    }
}

enum QRCode {
    /// Dark modules in `ground`, light in `ink`, high error correction, one pixel per module (scale with `.none`).
    static func image(for url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "H"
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
                        onShare: { _ in }, onBoard: {}, onAgain: {}, onPickAnother: {})
                .task { try? await Task.sleep(for: .seconds(11)); ready = true }
        }
    }
    return Demo()
}

#Preview("Page 1: score") {
    LoopingPage(length: 4.5) { t in ScorePage(summary: PoseySamples.summary, pose: PoseySamples.poses[3], t: t) }
}

#Preview("Page 2: podium, you 2nd") {
    LoopingPage(length: 5.5) { t in PodiumPage(model: PodiumModel(board: PoseySamples.board, total: PoseySamples.summary.total), youImage: nil, t: t) }
}

#Preview("Page 2: podium, you top") {
    LoopingPage(length: 5.5) { t in
        PodiumPage(model: PodiumModel(board: PoseySamples.board.filter { $0.id != "maya" }, total: PoseySamples.summary.total), youImage: nil, t: t)
    }
}

#Preview("Page 2: you 4th") {
    LoopingPage(length: 5.5) { t in
        PodiumPage(model: PodiumModel(board: PoseySamples.board.map { var r = $0; if r.isYou { r.score = 5_000 }; return r },
                                      total: 5_000), youImage: nil, t: t)
    }
}

#Preview("Page 3: card") {
    LoopingPage(length: 3) { t in
        ShareCard(score: PoseySamples.summary.total, pose: PoseySamples.poses[3], code: "K7Q2",
                  qr: QRCode.image(for: URL(string: "https://posey.app/d/K7Q2")!), t: t)
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
    }
}
#endif
