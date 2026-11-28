#if canImport(UIKit)
import SwiftUI
import UIKit
import PoseyCore
import PoseyDesign

/// DEBUG: real video frames with the live silhouette over them, flashes, a lit limb, lane pictograms and fitted
/// figures, for judging the puppet by eye in the simulator. Loads `frames.json` and JPEGs from a folder on the Mac
/// (the simulator reads it by absolute path). Page with `-poseyGalleryPage N` (0, 1, 2).
public struct PuppetGallery: View {
    public init() {}

    static let folder = URL(fileURLWithPath: "/Users/pgill1/Developer/Codex/posey/Spike/gallery/")

    struct Sample: Identifiable {
        let id: Int
        let image: UIImage
        let aspect: Double
        let pose: PoseFrame
    }

    @State private var samples: [Sample] = []

    private var page: Int {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-poseyGalleryPage"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
        return 0
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Puppet gallery · page \(page)")
                .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .semibold))
                .foregroundStyle(PoseyTheme.inkMuted)
            if samples.isEmpty {
                Text("No frames at \(Self.folder.path)").foregroundStyle(PoseyTheme.ink)
            } else if page < 2 {
                let slice = Array(samples.dropFirst(page * 4).prefix(4))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(slice) { s in cell(s, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity, glow: [:]) }
                }
            } else if page >= 3 {
                // Close up, as the player stands: shoulders about 45% of the width.
                ForEach([page == 3 ? 2 : 5, page == 3 ? 4 : 7].filter { $0 < samples.count }, id: \.self) { i in
                    closeUp(samples[i])
                }
            } else {
                HStack(spacing: 6) {
                    cell(samples[0], tint: PoseyTheme.perfect, opacity: PoseyTheme.silhouetteFlashOpacity, glow: [:])
                    cell(samples[min(3, samples.count - 1)], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity,
                         glow: [.rightForearm: PoseyTheme.miss, .leftUpperArm: PoseyTheme.good])
                }
                // Lane strips on real data: each pictogram's arrows come from the previous gallery frame's pose.
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 22) {
                        ForEach(Array(samples.enumerated()).filter { $0.offset >= 1 && ($0.offset - 1) / 4 == row }, id: \.offset) { i, s in
                            LanePictogram(move: LaneMove(id: s.id, pose: s.pose, previousPose: samples[i - 1].pose, secondsUntil: 1),
                                          emphasis: i % 4 == 1 ? 1 : 0.55)
                                .frame(width: Lane.cellWidth, height: Lane.cellHeight)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PoseyTheme.laneFill)
                }
                HStack(spacing: 6) {
                    ForEach(samples.suffix(3)) { s in
                        FittedFigure(pose: s.pose, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
                            .frame(height: 140)
                            .background(PoseyTheme.card)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PoseyTheme.ground.ignoresSafeArea())
        .task { samples = Self.load() }
    }

    private func cell(_ s: Sample, tint: Color, opacity: Double, glow: [Limb: Color]) -> some View {
        Image(uiImage: s.image)
            .resizable()
            .aspectRatio(CGFloat(s.aspect), contentMode: .fit)
            .overlay {
                SilhouetteFigure(pose: s.pose, fit: .identity, tint: tint, opacity: opacity, limbGlow: glow)
            }
            .clipped()
    }

    private func closeUp(_ s: Sample) -> some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let ls = s.pose.joints[.leftShoulder], rs = s.pose.joints[.rightShoulder]
            // In view units: image width maps to 1, height to (w / aspect) / h.
            let imageH = (w / CGFloat(s.aspect)) / h
            let sw = ls.flatMap { l in rs.map { r in hypot(l.x - r.x, (l.y - r.y) * Double(imageH) * Double(h / w)) } } ?? 0.3
            let k = 0.45 / max(0.05, sw)
            let cx = ((ls?.x ?? 0.5) + (rs?.x ?? 0.5)) / 2, cy = ((ls?.y ?? 0.3) + (rs?.y ?? 0.3)) / 2
            let fit = PoseFit(scaleX: k, scaleY: k * Double(imageH), offsetX: 0.5 - cx * k, offsetY: 0.35 - cy * k * Double(imageH))
            ZStack(alignment: .topLeading) {
                Image(uiImage: s.image).resizable()
                    .frame(width: w * fit.scaleX, height: h * fit.scaleY)
                    .offset(x: w * fit.offsetX, y: h * fit.offsetY)
                SilhouetteFigure(pose: s.pose, fit: fit, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
                    .frame(width: w, height: h)
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .clipped()
        }
        .frame(height: 400)
    }

    static func load() -> [Sample] {
        struct J: Decodable { var x: Double; var y: Double; var c: Double }
        struct F: Decodable { var image: String; var aspect: Double; var joints: [String: J] }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("frames.json")),
              let frames = try? JSONDecoder().decode([F].self, from: data) else { return [] }
        return frames.enumerated().compactMap { i, f in
            guard let image = UIImage(contentsOfFile: folder.appendingPathComponent(f.image).path) else { return nil }
            var joints: [Joint: JointPoint] = [:]
            for (name, j) in f.joints {
                if let joint = Joint(rawValue: name) { joints[joint] = JointPoint(x: j.x, y: j.y, confidence: j.c) }
            }
            return Sample(id: i, image: image, aspect: f.aspect, pose: PoseFrame(time: 0, joints: joints))
        }
    }
}
#endif
