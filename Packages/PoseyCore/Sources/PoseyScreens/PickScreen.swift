#if canImport(UIKit)
import SwiftUI
import UIKit
import AVFoundation
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import PoseyCore
import PoseyDesign

/// A grid of dance videos (9:16 tiles, two columns) with an "Add from Photos" tile first. The add tile opens the
/// video picker, copies the picked movie into Documents/Dances and calls `onAdd` with that file URL.
public struct PickScreen: View {
    public var items: [DanceItem]
    public var onPick: (DanceItem) -> Void
    public var onAdd: (URL) -> Void

    @State private var selection: PhotosPickerItem?
    @State private var isCopying = false
    @State private var copyFailed = false

    public init(items: [DanceItem], onPick: @escaping (DanceItem) -> Void, onAdd: @escaping (URL) -> Void) {
        self.items = items; self.onPick = onPick; self.onAdd = onAdd
    }

    private let columns = [
        GridItem(.flexible(), spacing: PoseyTheme.unit * 1.5),
        GridItem(.flexible(), spacing: PoseyTheme.unit * 1.5),
    ]

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PoseyTheme.unit * 3) {
                PoseyWordmark(size: PoseyTheme.titleSize)
                    .padding(.top, PoseyTheme.unit)
                Text("Pick a dance")
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.titleSize, weight: .bold))
                    .foregroundStyle(PoseyTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, PoseyTheme.unit * 2)

                LazyVGrid(columns: columns, spacing: PoseyTheme.unit * 1.5) {
                    addTile
                    ForEach(items) { item in
                        Button { onPick(item) } label: { DanceTile(item: item) }
                            .buttonStyle(PressStyle())
                    }
                }
            }
            .padding(.horizontal, PoseyTheme.margin)
            .padding(.bottom, PoseyTheme.unit * 4)
        }
        .scrollIndicators(.hidden)
        .background(PoseyTheme.ground.ignoresSafeArea())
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

    private var addTile: some View {
        PhotosPicker(selection: $selection, matching: .videos, preferredItemEncoding: .current) {
            let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
            Color.clear
                .aspectRatio(9.0 / 16.0, contentMode: .fit)
                .overlay {
                    VStack(spacing: PoseyTheme.unit * 2) {
                        ZStack {
                            Circle().fill(PoseyTheme.accent)
                            if isCopying {
                                ProgressView().tint(PoseyTheme.onAccent)
                            } else {
                                Image(systemName: "plus")
                                    .font(PoseyTheme.bodyFont(size: PoseyTheme.titleSize, weight: .semibold))
                                    .foregroundStyle(PoseyTheme.onAccent)
                            }
                        }
                        .frame(width: 64, height: 64)
                        Text(isCopying ? "Adding" : (copyFailed ? "Try another" : "Add from Photos"))
                            .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .medium))
                            .foregroundStyle(PoseyTheme.ink)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(PoseyTheme.unit * 2)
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

/// One 9:16 dance tile: the video's frame, its title and length, and a Sample tag when it is a sample.
private struct DanceTile: View {
    let item: DanceItem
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
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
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
                .padding(PoseyTheme.unit * 1.5)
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

#Preview("Pick") {
    PickScreen(items: [
        DanceItem(id: "a", title: "Apple shuffle", url: URL(fileURLWithPath: "/tmp/a.mov"), isSample: true),
        DanceItem(id: "b", title: "Renegade", url: URL(fileURLWithPath: "/tmp/b.mov"), isSample: true),
        DanceItem(id: "c", title: "Saturday night in the kitchen", url: URL(fileURLWithPath: "/tmp/c.mov"), isSample: false),
    ], onPick: { _ in }, onAdd: { _ in })
}
#endif
