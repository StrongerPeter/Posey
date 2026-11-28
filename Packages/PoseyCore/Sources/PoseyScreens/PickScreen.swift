#if canImport(UIKit)
import SwiftUI
import UIKit
import AVFoundation
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import PoseyCore
import PoseyDesign

/// One dance in the Trending grid: the video, who made it, and how often it is played (a ready-made label).
public struct TrendingDance: Identifiable, Hashable {
    public var id: String { item.id }
    public var item: DanceItem
    public var creator: String
    public var plays: String
    public init(item: DanceItem, creator: String, plays: String) {
        self.item = item; self.creator = creator; self.plays = plays
    }
}

/// Posey's home, laid out as a feed with one clear way in. Top to bottom: the wordmark (and a Pro sticker); the
/// number 1 trending dance as a large featured card that plays a muted preview, with a "Dance this" button; a pink
/// ticker band; the other trending dances as two staggered columns with big rank numbers; then "Your dances" (a
/// sideways row with "Add from Photos" first, or one full-width "Add a dance from Photos" row when there are none).
/// Adding opens the video picker, copies the picked movie into Documents/Dances and calls `onAdd` with that file URL.
public struct PickScreen: View {
    public var items: [DanceItem]
    public var trending: [TrendingDance]
    public var isPro: Bool
    public var onPick: (DanceItem) -> Void
    public var onAdd: (URL) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: PhotosPickerItem?
    @State private var isCopying = false
    @State private var copyFailed = false
    @State private var appeared = false

    public init(items: [DanceItem], trending: [TrendingDance] = [], isPro: Bool = false,
                onPick: @escaping (DanceItem) -> Void, onAdd: @escaping (URL) -> Void) {
        self.items = items; self.trending = trending; self.isPro = isPro; self.onPick = onPick; self.onAdd = onAdd
    }

    private static let rowTileWidth: CGFloat = 132
    private static let gap = PoseyTheme.unit * 1.5
    /// The right-hand column of "Also trending" starts this much lower, so the pair does not read as a grid.
    private static let stagger = PoseyTheme.unit * 5
    private static let headingSize = PoseyTheme.unit * 2.75

    private var rest: [(rank: Int, dance: TrendingDance)] {
        trending.dropFirst().enumerated().map { (rank: $0.offset + 2, dance: $0.element) }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.horizontal, PoseyTheme.margin)
                    .padding(.top, PoseyTheme.unit)
                    .padding(.bottom, PoseyTheme.unit * 3)

                if let first = trending.first {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        onPick(first.item)
                    } label: {
                        FeaturedCard(dance: first, appeared: appeared)
                    }
                    .buttonStyle(PressStyle())
                    .padding(.horizontal, PoseyTheme.margin)
                    .modifier(Entrance(shown: appeared, order: 0, rise: PoseyTheme.unit * 4, scale: 0.94))
                    .zIndex(1)

                    // The band is far wider than the screen. Give it a screen-wide slot and draw it over that, so its
                    // width never takes part in the column's layout (which pushed everything else off screen).
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: PoseyTheme.unit * 8.5)
                        .overlay { band }
                        .padding(.top, PoseyTheme.unit * 2.5)
                        .zIndex(2)
                }

                if !rest.isEmpty {
                    section("Also trending") { alsoTrending.padding(.horizontal, PoseyTheme.margin) }
                        .padding(.top, PoseyTheme.unit * 3)
                }

                section("Your dances") { yourDances }
                    .padding(.top, trending.isEmpty ? 0 : PoseyTheme.unit * 5)
                    .modifier(Entrance(shown: appeared, order: 4, rise: PoseyTheme.unit * 3))
            }
            // Pin the column to the screen's width. Without this a child wider than the screen (the ticker band, the
            // sideways row) widens the whole column, and the featured card grows to several screens wide.
            .containerRelativeFrame(.horizontal)
            .padding(.bottom, PoseyTheme.unit * 5)
        }
        .scrollIndicators(.hidden)
        .background(PoseyTheme.ground.ignoresSafeArea())
        .onAppear { appeared = true }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            isCopying = true
            copyFailed = false
            Task { @MainActor in
                let movie = try? await item.loadTransferable(type: PickedMovie.self)
                isCopying = false
                selection = nil
                if let movie { onAdd(movie.url) } else { copyFailed = true }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            PoseyWordmark(size: PoseyTheme.titleSize)
            Spacer(minLength: PoseyTheme.unit)
            if isPro {
                Sticker(text: "Pro", fill: PoseyTheme.accent, ink: PoseyTheme.onAccent, tilt: -PoseyTheme.ratingTilt)
                    .scaleEffect(0.8, anchor: .trailing)
                    .accessibilityLabel("Posey Pro")
            }
        }
    }

    /// The pink band under the featured dance: what Posey is, in three beats, sliding sideways. Still under Reduce Motion.
    private var band: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            Ticker(text: "PICK A DANCE · COPY THE MOVES · BEAT YOUR FRIENDS · ",
                   t: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600),
                   speed: 36, font: PoseyTheme.displayFont(size: PoseyTheme.bodySize), colour: PoseyTheme.onAccent)
                .padding(.vertical, PoseyTheme.unit * 1.25)
                .background(PoseyTheme.accent)
        }
        .padding(.horizontal, -PoseyTheme.unit * 5)
        .rotationEffect(.degrees(PoseyTheme.ratingTilt / 2))
        .scaleEffect(x: 1, y: appeared ? 1 : 0)
        .opacity(appeared ? 1 : 0)
        .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard)
                   : .spring(response: 0.4, dampingFraction: 0.6).delay(0.3), value: appeared)
        .padding(.vertical, PoseyTheme.unit * 1.5)
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: PoseyTheme.unit * 2) {
            Text(title)
                .font(PoseyTheme.displayFont(size: Self.headingSize))
                .foregroundStyle(PoseyTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, PoseyTheme.margin)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// Two columns, the right one starting lower. Ranks run left, right, left, right.
    private var alsoTrending: some View {
        HStack(alignment: .top, spacing: Self.gap) {
            ForEach(0..<2, id: \.self) { column in
                VStack(spacing: Self.gap + PoseyTheme.unit) {
                    ForEach(rest.filter { ($0.rank - 2) % 2 == column }, id: \.dance.id) { entry in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            onPick(entry.dance.item)
                        } label: {
                            RankedTile(dance: entry.dance, rank: entry.rank)
                        }
                        .buttonStyle(PressStyle())
                        .modifier(Entrance(shown: appeared, order: entry.rank, rise: PoseyTheme.unit * 4))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
                .padding(.top, column == 1 ? Self.stagger : PoseyTheme.unit * 1.5)
            }
        }
    }

    @ViewBuilder private var yourDances: some View {
        if items.isEmpty {
            addRow.padding(.horizontal, PoseyTheme.margin)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: Self.gap) {
                    addTile.frame(width: Self.rowTileWidth)
                    ForEach(items) { item in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            onPick(item)
                        } label: { DanceTile(item: item, compact: true) }
                            .buttonStyle(PressStyle())
                            .frame(width: Self.rowTileWidth)
                    }
                }
            }
            .contentMargins(.horizontal, PoseyTheme.margin, for: .scrollContent)
            .scrollIndicators(.hidden)
        }
    }

    private var addLabel: String { isCopying ? "Adding" : (copyFailed ? "Try another video" : "Add a dance from Photos") }

    private var addBadge: some View {
        ZStack {
            Circle().fill(PoseyTheme.ratingShadow).offset(y: PoseyTheme.ratingShadowY)
            Circle().fill(PoseyTheme.accent)
            if isCopying {
                ProgressView().tint(PoseyTheme.onAccent)
            } else {
                Image(systemName: "plus")
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize * 1.3, weight: .bold))
                    .foregroundStyle(PoseyTheme.onAccent)
            }
        }
        .frame(width: PoseyTheme.unit * 6, height: PoseyTheme.unit * 6)
    }

    private var dash: StrokeStyle {
        StrokeStyle(lineWidth: PoseyTheme.hitFrameLine, dash: [PoseyTheme.unit * 0.75, PoseyTheme.unit * 0.75])
    }

    /// With no dances of your own yet: one full-width row.
    private var addRow: some View {
        PhotosPicker(selection: $selection, matching: .videos, preferredItemEncoding: .current) {
            let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
            HStack(spacing: PoseyTheme.unit * 2) {
                addBadge
                Text(addLabel)
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                    .foregroundStyle(PoseyTheme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(PoseyTheme.unit * 2)
            .background(shape.fill(PoseyTheme.card))
            .overlay(shape.strokeBorder(PoseyTheme.line, style: dash))
            .contentShape(shape)
        }
        .buttonStyle(PressStyle())
        .disabled(isCopying)
        .accessibilityLabel(isCopying ? "Adding video" : "Add a dance from Photos")
    }

    /// With dances of your own: the first tile of the row.
    private var addTile: some View {
        PhotosPicker(selection: $selection, matching: .videos, preferredItemEncoding: .current) {
            let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
            Color.clear
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .overlay {
                    VStack(spacing: PoseyTheme.unit * 1.5) {
                        addBadge
                        Text(isCopying ? "Adding" : (copyFailed ? "Try another" : "Add from Photos"))
                            .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .semibold))
                            .foregroundStyle(PoseyTheme.ink)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(PoseyTheme.unit * 1.5)
                }
                .background(shape.fill(PoseyTheme.card))
                .overlay(shape.strokeBorder(PoseyTheme.line, style: dash))
                .contentShape(shape)
        }
        .buttonStyle(PressStyle())
        .disabled(isCopying)
        .accessibilityLabel(isCopying ? "Adding video" : "Add from Photos")
    }
}

/// How a piece arrives when the screen appears: it fades in while rising (and, for the featured card, growing), one
/// after another by `order`. Under Reduce Motion it only fades.
private struct Entrance: ViewModifier {
    var shown: Bool
    var order: Int
    var rise: CGFloat
    var scale: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduceMotion ? 1 : scale)
            .offset(y: shown || reduceMotion ? 0 : rise)
            .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard)
                       : .spring(response: 0.5, dampingFraction: 0.8).delay(0.05 + Double(order) * 0.07), value: shown)
    }
}

private func handle(_ creator: String) -> String { creator.hasPrefix("@") ? creator : "@" + creator }

/// A video's still frame (a faint Posey until it loads), cropped to fill. `top` is how much of the cropped-off height
/// comes off the top (0.5 is a centre crop); lower keeps heads in a card that is squarer than the video.
private struct DanceStill: View {
    let url: URL
    let seed: Int
    var top: CGFloat = 0.5
    var plays = false
    @State private var thumb: UIImage?

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = max(proxy.size.height, w * 16 / 9)
            ZStack {
                PoseyTheme.card
                if let thumb {
                    Image(uiImage: thumb).resizable().scaledToFill().frame(width: w, height: h).clipped().transition(.opacity)
                } else {
                    FittedFigure(pose: PoseySamples.poses[seed % PoseySamples.poses.count],
                                 tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteMissOpacity)
                        .padding(PoseyTheme.unit * 3)
                }
                if plays { MutedLoop(url: url) }
            }
            .frame(width: w, height: h)
            .offset(y: -(h - proxy.size.height) * top)
        }
        .task(id: url) {
            let loaded = await VideoThumbs.shared.load(url)
            withAnimation(.easeOut(duration: PoseyTheme.standard)) { thumb = loaded.image }
        }
    }
}

/// A video's length as a small dark chip, once it is known.
private struct LengthChip: View {
    let url: URL
    @State private var seconds: Double?

    var body: some View {
        ZStack {
            if let seconds {
                Text(DanceTile.format(seconds))
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(PoseyTheme.ink)
                    .padding(.horizontal, PoseyTheme.unit)
                    .padding(.vertical, PoseyTheme.unit / 2)
                    .background(Capsule().fill(PoseyTheme.cardOverVideo))
                    .transition(.opacity)
            }
        }
        .task(id: url) {
            let loaded = await VideoThumbs.shared.load(url)
            withAnimation(.easeOut(duration: PoseyTheme.standard)) { seconds = loaded.duration }
        }
    }
}

/// The number 1 trending dance: a large 3:4 card on a pink slab, playing a muted preview, with a "No. 1 trending"
/// sticker over its top corner, the title in display type, who made it, and a "Dance this" button. The whole card is
/// one button (the caller wraps it).
private struct FeaturedCard: View {
    let dance: TrendingDance
    let appeared: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay { DanceStill(url: dance.item.url, seed: 3, top: 0.3, plays: true) }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [PoseyTheme.ground.opacity(0), PoseyTheme.ground.opacity(0.92)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 260)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: PoseyTheme.unit) {
                    HardShadowText(text: dance.item.title, font: PoseyTheme.displayFont(size: PoseyTheme.scoreSize),
                                   colour: PoseyTheme.ink, tilt: false)
                    Text("\(handle(dance.creator)) · \(dance.plays)")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .medium))
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    HStack(spacing: PoseyTheme.unit) {
                        Image(systemName: "play.fill")
                        Text("Dance this")
                    }
                    .font(PoseyTheme.buttonFont)
                    .foregroundStyle(PoseyTheme.onAccent)
                    .frame(maxWidth: .infinity)
                    .frame(height: PoseyTheme.buttonHeight)
                    .background {
                        Capsule().fill(PoseyTheme.ratingShadow).offset(y: PoseyTheme.ratingShadowY + 1)
                        Capsule().fill(PoseyTheme.accent)
                    }
                    .padding(.top, PoseyTheme.unit)
                }
                .padding(PoseyTheme.unit * 2)
            }
            .overlay(alignment: .topTrailing) {
                LengthChip(url: dance.item.url).padding(PoseyTheme.unit * 1.5)
            }
            .clipShape(shape)
            .background(shape.fill(PoseyTheme.accent).offset(y: PoseyTheme.unit * 0.75))
            .overlay(alignment: .topLeading) {
                Sticker(text: "No. 1 trending", fill: PoseyTheme.accent, ink: PoseyTheme.onAccent, tilt: PoseyTheme.ratingTilt)
                    .offset(x: -PoseyTheme.unit * 0.75, y: -PoseyTheme.unit * 1.5)
                    .scaleEffect(appeared || reduceMotion ? 1 : 1.7)
                    .opacity(appeared ? 1 : 0)
                    .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard)
                               : .spring(response: 0.32, dampingFraction: 0.55).delay(0.4), value: appeared)
            }
            .padding(.bottom, PoseyTheme.unit * 0.75)
            .contentShape(shape)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Number 1 trending. \(dance.item.title)")
            .accessibilityValue("\(handle(dance.creator)), \(dance.plays)")
            .accessibilityHint("Dance this")
            .accessibilityAddTraits(.isButton)
    }
}

/// One of the other trending dances: a 9:16 still with its length, title and creator, and a big tilted rank number
/// hanging off the top-left corner.
private struct RankedTile: View {
    let dance: TrendingDance
    let rank: Int

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        Color.clear
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
            .overlay { DanceStill(url: dance.item.url, seed: rank) }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [PoseyTheme.ground.opacity(0), PoseyTheme.ground.opacity(0.9)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 150)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: PoseyTheme.unit / 2) {
                    Text(dance.item.title)
                        .font(PoseyTheme.displayFont(size: PoseyTheme.bodySize))
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.leading)
                    Text(handle(dance.creator))
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                        .foregroundStyle(PoseyTheme.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(PoseyTheme.unit * 1.5)
            }
            .overlay(alignment: .topTrailing) {
                LengthChip(url: dance.item.url).padding(PoseyTheme.unit * 1.25)
            }
            .clipShape(shape)
            .overlay(alignment: .topLeading) {
                HardShadowText(text: "\(rank)", font: PoseyTheme.displayFont(size: PoseyTheme.resultsScoreSize * 0.75),
                               colour: PoseyTheme.accent, shadowY: PoseyTheme.ratingShadowY + 1)
                    .fixedSize()
                    .offset(x: PoseyTheme.unit * 0.5, y: -PoseyTheme.unit * 2.5)
            }
            .contentShape(shape)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(rank). \(dance.item.title)")
            .accessibilityValue("\(handle(dance.creator)), \(dance.plays)")
            .accessibilityAddTraits(.isButton)
    }
}

/// A muted, looping video filling its frame. No audio session changes; paused when it leaves the screen.
private struct MutedLoop: UIViewRepresentable {
    let url: URL

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
        var url: URL?
    }

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.playerLayer.videoGravity = .resizeAspectFill
        load(url, into: view)
        return view
    }

    func updateUIView(_ view: PlayerView, context: Context) {
        if view.url != url { load(url, into: view) }
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) {
        view.playerLayer.player?.pause()
        view.looper = nil
        view.playerLayer.player = nil
    }

    private func load(_ url: URL, into view: PlayerView) {
        view.url = url
        let player = AVQueuePlayer()
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        view.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
        view.playerLayer.player = player
        player.play()
    }
}

/// One 9:16 dance tile: the video's frame, its title and length, and a Sample tag when it is a sample.
private struct DanceTile: View {
    let item: DanceItem
    var compact = false
    @State private var thumb: UIImage?
    @State private var duration: Double?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        Color.clear
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
            .overlay {
                if let thumb {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    ZStack {
                        PoseyTheme.card
                        FittedFigure(pose: PoseySamples.poses[item.id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % PoseySamples.poses.count],
                                     tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteMissOpacity)
                            .padding(PoseyTheme.unit * 3)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [PoseyTheme.ground.opacity(0), PoseyTheme.ground.opacity(0.85)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 130)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(PoseyTheme.bodyFont(size: compact ? PoseyTheme.labelSize + 2 : PoseyTheme.bodySize, weight: .semibold))
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.leading)
                    if let duration {
                        Text(Self.format(duration))
                            .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize))
                            .monospacedDigit()
                            .foregroundStyle(PoseyTheme.inkMuted)
                    }
                }
                .padding(compact ? PoseyTheme.unit : PoseyTheme.unit * 1.5)
            }
            .overlay(alignment: .topLeading) {
                if item.isSample {
                    Text("Sample")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .semibold))
                        .foregroundStyle(PoseyTheme.ink)
                        .padding(.horizontal, PoseyTheme.unit)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(PoseyTheme.cardOverVideo))
                        .padding(PoseyTheme.unit * 1.25)
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityValue([item.isSample ? "Sample" : nil, duration.map(Self.format)].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(.isButton)
            .task(id: item.url) {
                let loaded = await VideoThumbs.shared.load(item.url)
                withAnimation(.easeOut(duration: PoseyTheme.standard)) {
                    thumb = loaded.image
                    duration = loaded.duration
                }
            }
    }

    static func format(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}

/// Video thumbnails and lengths, made once per URL and kept in memory.
@MainActor final class VideoThumbs {
    static let shared = VideoThumbs()
    private var cache: [URL: (image: UIImage?, duration: Double?)] = [:]

    private var lastFrames: [URL: UIImage] = [:]

    /// A frame about 0.8 s before the end: the take's last moment, for the challenge card.
    func lastFrame(_ url: URL) async -> UIImage? {
        if let hit = lastFrames[url] { return hit }
        let asset = AVURLAsset(url: url)
        guard let d = try? await asset.load(.duration), d.isNumeric else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1080, height: 1920)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = .zero
        let at = CMTime(seconds: max(0, d.seconds - 0.8), preferredTimescale: 600)
        guard let result = try? await generator.image(at: at) else { return nil }
        let image = UIImage(cgImage: result.image)
        lastFrames[url] = image
        return image
    }

    func load(_ url: URL) async -> (image: UIImage?, duration: Double?) {
        if let hit = cache[url] { return hit }
        let asset = AVURLAsset(url: url)
        var duration: Double?
        if let d = try? await asset.load(.duration), d.isNumeric, d.seconds > 0 { duration = d.seconds }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 540, height: 960)
        // A little way in: dance videos often open on black.
        let at = CMTime(seconds: min(1.5, (duration ?? 0) * 0.2), preferredTimescale: 600)
        var image: UIImage?
        if let result = try? await generator.image(at: at) { image = UIImage(cgImage: result.image) }
        let entry = (image: image, duration: duration)
        cache[url] = entry
        return entry
    }
}

/// A picked movie, copied out of the picker's temporary file into the app's Documents/Dances folder.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let fm = FileManager.default
            let base = (try? fm.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
                ?? fm.temporaryDirectory
            let dir = base.appendingPathComponent("Dances", isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = dir.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
            try fm.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

private enum PickPreview {
    static let items = [
        DanceItem(id: "a", title: "Apple shuffle", url: URL(fileURLWithPath: "/tmp/a.mov"), isSample: true),
        DanceItem(id: "b", title: "Renegade", url: URL(fileURLWithPath: "/tmp/b.mov"), isSample: true),
        DanceItem(id: "c", title: "Saturday night in the kitchen", url: URL(fileURLWithPath: "/tmp/c.mov"), isSample: false),
    ]
    static let trending: [TrendingDance] = [
        ("t1", "Hot to go", "maya", "2.1M plays"), ("t2", "Espresso", "sadie.moves", "1.4M plays"),
        ("t3", "Apple", "lena", "980K plays"), ("t4", "Pedro", "ana", "812K plays"),
        ("t5", "Tell me", "jo_dance", "455K plays"), ("t6", "Wiggle wiggle", "kai", "301K plays"),
    ].map { TrendingDance(item: DanceItem(id: $0.0, title: $0.1, url: URL(fileURLWithPath: "/tmp/\($0.0).mov"), isSample: false),
                          creator: $0.2, plays: $0.3) }
}

#Preview("Pick, six trending, Pro") {
    PickScreen(items: PickPreview.items, trending: PickPreview.trending, isPro: true, onPick: { _ in }, onAdd: { _ in })
}

#Preview("Pick, first run, one trending") {
    PickScreen(items: [], trending: Array(PickPreview.trending.prefix(1)), onPick: { _ in }, onAdd: { _ in })
}

#Preview("Pick, three trending") {
    PickScreen(items: PickPreview.items, trending: Array(PickPreview.trending.prefix(3)), onPick: { _ in }, onAdd: { _ in })
}
#endif
