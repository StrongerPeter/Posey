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

/// Posey's home: the wordmark (and a Pro chip), "Your dances" as a sideways row with "Add from Photos" first, and
/// "Trending" as a two-column grid that scrolls with the page. The add tile opens the video picker, copies the picked
/// movie into Documents/Dances and calls `onAdd` with that file URL. The first trending tile plays a muted preview.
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
    private let columns = [
        GridItem(.flexible(), spacing: PoseyTheme.unit * 1.5, alignment: .top),
        GridItem(.flexible(), spacing: PoseyTheme.unit * 1.5, alignment: .top),
    ]

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PoseyTheme.unit * 4) {
                header
                    .padding(.horizontal, PoseyTheme.margin)
                    .padding(.top, PoseyTheme.unit)

                VStack(alignment: .leading, spacing: PoseyTheme.unit * 1.5) {
                    heading("Your dances").padding(.horizontal, PoseyTheme.margin)
                    yourDances
                }

                if !trending.isEmpty {
                    VStack(alignment: .leading, spacing: PoseyTheme.unit * 1.5) {
                        heading("Trending")
                        LazyVGrid(columns: columns, spacing: PoseyTheme.unit * 1.5) {
                            ForEach(Array(trending.enumerated()), id: \.element.id) { i, dance in
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    onPick(dance.item)
                                } label: {
                                    TrendingTile(dance: dance, rank: i + 1, preview: i == 0)
                                }
                                .buttonStyle(PressStyle())
                                .opacity(appeared ? 1 : 0)
                                .offset(y: appeared || reduceMotion ? 0 : PoseyTheme.unit * 3)
                                .animation(reduceMotion
                                           ? .easeOut(duration: PoseyTheme.standard)
                                           : .spring(response: 0.45, dampingFraction: 0.82).delay(0.08 + Double(i) * 0.04),
                                           value: appeared)
                            }
                        }
                    }
                    .padding(.horizontal, PoseyTheme.margin)
                }
            }
            .padding(.bottom, PoseyTheme.unit * 4)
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
                Text("Pro")
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .bold))
                    .foregroundStyle(PoseyTheme.onAccent)
                    .padding(.horizontal, PoseyTheme.unit * 1.25)
                    .padding(.vertical, PoseyTheme.unit / 2)
                    .background(Capsule().fill(PoseyTheme.accent))
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(PoseyTheme.bodyFont(size: PoseyTheme.titleSize, weight: .bold))
            .foregroundStyle(PoseyTheme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var yourDances: some View {
        if items.isEmpty {
            HStack(spacing: PoseyTheme.unit * 2) {
                addTile.frame(width: Self.rowTileWidth)
                Text("Add a dance from Photos")
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .medium))
                    .foregroundStyle(PoseyTheme.inkMuted)
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, PoseyTheme.margin)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: PoseyTheme.unit * 1.5) {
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

    private var addTile: some View {
        PhotosPicker(selection: $selection, matching: .videos, preferredItemEncoding: .current) {
            let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
            Color.clear
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .overlay {
                    VStack(spacing: PoseyTheme.unit * 1.5) {
                        ZStack {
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
                .overlay(shape.strokeBorder(PoseyTheme.line, style: StrokeStyle(lineWidth: PoseyTheme.hitFrameLine, dash: [PoseyTheme.unit * 0.75, PoseyTheme.unit * 0.75])))
                .contentShape(shape)
        }
        .buttonStyle(PressStyle())
        .disabled(isCopying)
        .accessibilityLabel(isCopying ? "Adding video" : "Add from Photos")
    }
}

/// A Trending tile: the video's frame (the first one plays a muted loop), a rank badge with the hard shadow,
/// a "Hot" chip on number 1, and the title, creator and plays over a bottom gradient.
private struct TrendingTile: View {
    let dance: TrendingDance
    let rank: Int
    let preview: Bool
    @State private var thumb: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        Color.clear
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
            .overlay {
                ZStack {
                    PoseyTheme.card
                    if let thumb {
                        Image(uiImage: thumb).resizable().scaledToFill().transition(.opacity)
                    } else {
                        FittedFigure(pose: PoseySamples.poses[rank % PoseySamples.poses.count],
                                     tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteMissOpacity)
                            .padding(PoseyTheme.unit * 3)
                    }
                    if preview { MutedLoop(url: dance.item.url) }
                }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [PoseyTheme.ground.opacity(0), PoseyTheme.ground.opacity(0.9)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dance.item.title)
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.leading)
                    Text("\(handle) · \(dance.plays)")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize))
                        .foregroundStyle(PoseyTheme.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(PoseyTheme.unit * 1.5)
            }
            .overlay(alignment: .topLeading) {
                HardShadowText(text: "\(rank)", font: PoseyTheme.displayFont(size: PoseyTheme.titleSize * 1.15), colour: PoseyTheme.ink)
                    .padding(.horizontal, PoseyTheme.unit * 1.5)
                    .padding(.top, PoseyTheme.unit)
            }
            .overlay(alignment: .topTrailing) {
                if rank == 1 {
                    Text("Hot")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .bold))
                        .foregroundStyle(PoseyTheme.onAccent)
                        .padding(.horizontal, PoseyTheme.unit)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(PoseyTheme.accent))
                        .rotationEffect(.degrees(-PoseyTheme.ratingTilt))
                        .padding(PoseyTheme.unit * 1.25)
                }
            }
            .clipShape(shape)
            .contentShape(shape)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(rank). \(dance.item.title)")
            .accessibilityValue("\(handle), \(dance.plays)")
            .accessibilityAddTraits(.isButton)
            .task(id: dance.item.url) {
                let loaded = await VideoThumbs.shared.load(dance.item.url)
                withAnimation(.easeOut(duration: PoseyTheme.standard)) { thumb = loaded.image }
            }
    }

    private var handle: String { dance.creator.hasPrefix("@") ? dance.creator : "@" + dance.creator }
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
