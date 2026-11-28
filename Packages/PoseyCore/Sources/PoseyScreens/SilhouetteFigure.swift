#if canImport(UIKit)
import SwiftUI
import PoseyCore
import PoseyDesign

/// Kept so callers compile. Posey has no face any more: every mood draws the same figure.
public enum PoseyMood: Sendable, Hashable {
    case neutral, happy, sad
}

/// Posey drawn from a pose, mapped onto the view's full size (after `fit`). Use this over the camera.
/// A translucent fill at `opacity` with a solid `silhouetteEdgeWidth` edge in the tint at full opacity, no glow.
/// Limbs whose joints are not seen are not drawn; when the hips are not seen (a waist-up pose) the torso runs down
/// from the neck to a point estimated from shoulder width. The caller decides tint and opacity (flashes, dims).
public struct SilhouetteFigure: View {
    public var pose: PoseFrame
    public var fit: PoseFit
    public var tint: Color
    public var opacity: Double
    public var mood: PoseyMood

    public init(pose: PoseFrame, fit: PoseFit = .identity, tint: Color, opacity: Double, mood: PoseyMood = .neutral) {
        self.pose = pose; self.fit = fit; self.tint = tint; self.opacity = opacity; self.mood = mood
    }

    public var body: some View {
        Canvas { context, size in
            let fit = self.fit
            let geometry = FigureGeometry.make(pose, fallbackUnit: min(size.width, size.height) * 0.15) { p in
                let q = fit.apply(p)
                return CGPoint(x: q.x * size.width, y: q.y * size.height)
            }
            guard let geometry else { return }
            FigureGeometry.draw(geometry, in: context, tint: tint, opacity: opacity, edge: PoseyTheme.silhouetteEdgeWidth)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Posey drawn from a pose but sized and centred to its own frame, whatever the pose's position in the video.
/// `.bounds` (the default) frames the figure on its own drawn bounding box: right for still figures (pictograms,
/// best move and needs work), whether the pose is full body or upper body. `.steady` scales from shoulder width and
/// centres on the neck, so an animating sequence keeps one size and does not jump as arms go up and down.
/// Below full opacity it gets the same solid edge as the silhouette.
public struct FittedFigure: View {
    public enum Framing: Sendable, Hashable { case bounds, steady }

    public var pose: PoseFrame
    public var tint: Color
    public var opacity: Double
    public var mood: PoseyMood
    public var framing: Framing
    /// Width over height of the space the pose was measured in. 9:16 for a portrait video.
    public var sourceAspect: Double

    public init(pose: PoseFrame, tint: Color, opacity: Double, mood: PoseyMood = .neutral,
                framing: Framing = .bounds, sourceAspect: Double = 9.0 / 16.0) {
        self.pose = pose; self.tint = tint; self.opacity = opacity; self.mood = mood
        self.framing = framing; self.sourceAspect = sourceAspect
    }

    public var body: some View {
        Canvas { context, size in
            guard let framed = FigureGeometry.framed(pose, in: size, framing: framing, aspect: sourceAspect) else { return }
            FigureGeometry.draw(framed.geometry, in: context, tint: tint, opacity: opacity, edge: PoseyTheme.silhouetteEdgeWidth)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The dancer's real cut-out, tinted: a fill at `opacity` with a solid `silhouetteEdgeWidth` edge in the tint.
/// Fills its frame (the full screen). The mask for `time` is drawn into the rectangle the video frame maps to under
/// `fit` (x from offsetX to offsetX + scaleX, y from offsetY to offsetY + scaleY, in units of the view's size).
/// `pose` and `mood` are kept for callers; Posey has no face, so nothing is drawn from them.
public struct SilhouetteCutout: View {
    public var masks: SilhouetteMasks
    public var time: Double
    public var pose: PoseFrame
    public var fit: PoseFit
    public var tint: Color
    public var opacity: Double
    public var mood: PoseyMood

    @State private var cache = MaskImageCache()

    public init(masks: SilhouetteMasks, time: Double, pose: PoseFrame, fit: PoseFit, tint: Color, opacity: Double, mood: PoseyMood = .neutral) {
        self.masks = masks; self.time = time; self.pose = pose; self.fit = fit
        self.tint = tint; self.opacity = opacity; self.mood = mood
    }

    public var body: some View {
        let masks = self.masks, fit = self.fit, cache = self.cache
        let index = masks.index(at: time)
        Canvas { context, size in
            guard let index, let image = cache.image(masks, index) else { return }
            let rect = CGRect(x: fit.offsetX * size.width, y: fit.offsetY * size.height,
                              width: fit.scaleX * size.width, height: fit.scaleY * size.height)
            var resolved = context.resolve(Image(decorative: image, scale: 1).renderingMode(.template).interpolation(.medium))
            resolved.shading = .color(tint)
            // Edge: the mask dilated by drawing it at eight offsets, with the mask itself punched out of the middle.
            let e = PoseyTheme.silhouetteEdgeWidth
            if e > 0 && opacity < 1 {
                context.drawLayer { layer in
                    let d = e * 0.7071
                    for (dx, dy) in [(e, 0), (-e, 0), (0, e), (0, -e), (d, d), (-d, d), (d, -d), (-d, -d)] {
                        layer.draw(resolved, in: rect.offsetBy(dx: dx, dy: dy))
                    }
                    var punch = layer
                    punch.blendMode = .destinationOut
                    punch.draw(resolved, in: rect)
                }
            }
            var fill = context
            fill.opacity = opacity
            fill.draw(resolved, in: rect)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Grey-plus-alpha CGImages of the masks, built once per frame index.
final class MaskImageCache {
    private var key = ""
    private var images: [Int: CGImage] = [:]

    func image(_ masks: SilhouetteMasks, _ index: Int) -> CGImage? {
        let k = "\(masks.width)x\(masks.height)x\(masks.frames.count)x\(masks.frameRate)"
        if k != key { key = k; images.removeAll() }
        if let hit = images[index] { return hit }
        guard index >= 0, index < masks.frames.count else { return nil }
        let w = masks.width, h = masks.height
        let data = masks.frames[index]
        guard w > 0, h > 0, data.count >= w * h else { return nil }
        // Grey plus alpha, premultiplied (grey = alpha), so a template draw tints exactly the dancer.
        var bytes = [UInt8](repeating: 0, count: w * h * 2)
        data.withUnsafeBytes { (src: UnsafeRawBufferPointer) in
            for i in 0..<(w * h) {
                let a = src[i]
                bytes[i * 2] = a
                bytes[i * 2 + 1] = a
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 16, bytesPerRow: w * 2,
                                  space: CGColorSpaceCreateDeviceGray(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        if images.count > 900 { images.removeAll() }
        images[index] = image
        return image
    }
}

// MARK: - Geometry

struct FigureGeometry {
    struct Bone { var a: CGPoint; var b: CGPoint; var width: CGFloat }

    var bones: [Bone]
    var head: CGPoint
    var headRadius: CGFloat
    /// Shoulder width: every size is a multiple of it.
    var unit: CGFloat
    var neck: CGPoint
    var hasLegs: Bool

    /// Maps a point from the space the geometry was made in to the view.
    struct Transform {
        var scale: CGFloat
        var origin: CGPoint
        var target: CGPoint
        func apply(_ p: CGPoint) -> CGPoint {
            CGPoint(x: (p.x - origin.x) * scale + target.x, y: (p.y - origin.y) * scale + target.y)
        }
    }

    static func make(_ pose: PoseFrame, fallbackUnit: CGFloat, map: (JointPoint) -> CGPoint) -> FigureGeometry? {
        func p(_ j: Joint) -> CGPoint? { pose.seen(j).map(map) }
        let ls = p(.leftShoulder), rs = p(.rightShoulder)
        let nose = p(.nose)
        guard let neck = p(.neck) ?? mid(ls, rs) else { return nil }

        // Down the body: perpendicular to the shoulder line, pointing down the screen.
        var down = CGVector(dx: 0, dy: 1)
        if let ls, let rs {
            let s = CGVector(dx: rs.x - ls.x, dy: rs.y - ls.y)
            let len = hypot(s.dx, s.dy)
            if len > 0.0001 {
                var d = CGVector(dx: -s.dy / len, dy: s.dx / len)
                if d.dy < 0 { d = CGVector(dx: -d.dx, dy: -d.dy) }
                // Shoulders nearly vertical (a bad frame): fall back to screen down.
                if d.dy >= 0.35 { down = d }
            }
        }
        let up = CGVector(dx: -down.dx, dy: -down.dy)

        let lh = p(.leftHip), rh = p(.rightHip)
        let seenPelvis = p(.root) ?? mid(lh, rh) ?? lh ?? rh

        // Shoulder width, with floors so a side-on dancer (shoulders overlapping) does not shrink to a stick.
        var unit: CGFloat = 0
        if let ls, let rs { unit = max(unit, dist(ls, rs)) }
        if let nose { unit = max(unit, dist(neck, nose) * 1.2) }
        if let seenPelvis { unit = max(unit, dist(neck, seenPelvis) * 0.4) }
        if unit < 0.0001 { unit = fallbackUnit }

        let pelvis = seenPelvis ?? CGPoint(x: neck.x + down.dx * unit * 1.45, y: neck.y + down.dy * unit * 1.45)

        var bones: [Bone] = []
        func bone(_ a: CGPoint?, _ b: CGPoint?, _ k: CGFloat) {
            guard let a, let b else { return }
            bones.append(Bone(a: a, b: b, width: unit * k))
        }
        bone(neck, pelvis, 0.9)
        if ls != nil && rs != nil { bone(ls, rs, 0.55) } else { bone(neck, ls ?? rs, 0.55) }
        if lh != nil && rh != nil { bone(lh, rh, 0.6) }
        let le = p(.leftElbow), re = p(.rightElbow)
        bone(ls, le, 0.375); bone(le, p(.leftWrist), 0.35)
        bone(rs, re, 0.375); bone(re, p(.rightWrist), 0.35)
        let lk = p(.leftKnee), rk = p(.rightKnee)
        bone(lh, lk, 0.475); bone(lk, p(.leftAnkle), 0.425)
        bone(rh, rk, 0.475); bone(rk, p(.rightAnkle), 0.425)
        let hasLegs = (lh != nil && lk != nil) || (rh != nil && rk != nil)

        let head: CGPoint
        if let nose {
            head = CGPoint(x: nose.x + up.dx * unit * 0.08, y: nose.y + up.dy * unit * 0.08)
        } else {
            head = CGPoint(x: neck.x + up.dx * unit * 0.62, y: neck.y + up.dy * unit * 0.62)
        }
        return FigureGeometry(bones: bones, head: head, headRadius: unit * 0.5, unit: unit, neck: neck, hasLegs: hasLegs)
    }

    /// The pose sized into `size`, plus the transform from the pose's aspect space (x * aspect, y) to the view.
    static func framed(_ pose: PoseFrame, in size: CGSize, framing: FittedFigure.Framing, aspect: Double,
                       padding: CGFloat = 0.06) -> (geometry: FigureGeometry, transform: Transform)? {
        let a = CGFloat(aspect)
        guard let source = make(pose, fallbackUnit: 0.1, map: { CGPoint(x: $0.x * a, y: $0.y) }) else { return nil }
        let w = size.width, h = size.height
        let t: Transform
        switch framing {
        case .bounds:
            let box = source.bounds
            guard box.width > 0, box.height > 0 else { return nil }
            let pad = min(w, h) * padding
            let k = min((w - pad * 2) / box.width, (h - pad * 2) / box.height)
            t = Transform(scale: k, origin: CGPoint(x: box.midX, y: box.midY), target: CGPoint(x: w / 2, y: h / 2))
        case .steady:
            // Extents in shoulder widths from the neck: up about 2.3, out about 2.3 each side,
            // down about 4.6 for a full body, about 1.9 for an upper body.
            let target: CGFloat
            let neck: CGPoint
            if source.hasLegs {
                target = min(w / 4.8, h / 7.1)
                neck = CGPoint(x: w / 2, y: (h - target * 7.0) / 2 + target * 2.35)
            } else {
                target = min(w / 4.8, h / 4.5)
                neck = CGPoint(x: w / 2, y: (h - target * 4.3) / 2 + target * 2.35)
            }
            t = Transform(scale: target / source.unit, origin: source.neck, target: neck)
        }
        return (source.transformed(t), t)
    }

    /// The drawn extent: limbs with their thickness and the head.
    var bounds: CGRect {
        var box = CGRect(x: head.x - headRadius, y: head.y - headRadius, width: headRadius * 2, height: headRadius * 2)
        for b in bones {
            let r = b.width / 2
            box = box.union(CGRect(x: min(b.a.x, b.b.x) - r, y: min(b.a.y, b.b.y) - r,
                                   width: abs(b.a.x - b.b.x) + r * 2, height: abs(b.a.y - b.b.y) + r * 2))
        }
        return box
    }

    func transformed(_ t: Transform) -> FigureGeometry {
        var g = self
        g.bones = bones.map { Bone(a: t.apply($0.a), b: t.apply($0.b), width: $0.width * t.scale) }
        g.head = t.apply(head); g.headRadius = headRadius * t.scale; g.unit = unit * t.scale; g.neck = t.apply(neck)
        return g
    }

    private static func shape(_ g: FigureGeometry, grow: CGFloat, in layer: GraphicsContext, tint: Color) {
        for b in g.bones {
            var path = Path()
            path.move(to: b.a)
            path.addLine(to: b.b)
            layer.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: b.width + grow * 2, lineCap: .round, lineJoin: .round))
        }
        let r = g.headRadius + grow
        layer.fill(Path(ellipseIn: CGRect(x: g.head.x - r, y: g.head.y - r, width: r * 2, height: r * 2)), with: .color(tint))
    }

    /// The fill is drawn opaque into one layer and the opacity applied once, so overlapping limbs do not darken.
    /// Below full opacity, a solid edge `edge` wide sits just outside the fill.
    static func draw(_ g: FigureGeometry, in context: GraphicsContext, tint: Color, opacity: Double, edge: CGFloat) {
        if edge > 0 && opacity < 1 {
            context.drawLayer { layer in
                shape(g, grow: edge, in: layer, tint: tint)
                var punch = layer
                punch.blendMode = .destinationOut
                shape(g, grow: 0, in: punch, tint: tint)
            }
        }
        var fill = context
        fill.opacity = opacity
        fill.drawLayer { layer in shape(g, grow: 0, in: layer, tint: tint) }
    }
}

private func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
    guard let a, let b else { return nil }
    return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
}

private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

#Preview("Over camera") {
    ZStack {
        PoseyTheme.card.ignoresSafeArea()
        SilhouetteFigure(pose: PoseySamples.poses[3], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
            .ignoresSafeArea()
    }
}

#Preview("Fitted: waist up, flash, miss") {
    HStack(spacing: 0) {
        FittedFigure(pose: PoseySamples.waistUpPoses[1], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
        FittedFigure(pose: PoseySamples.poses[2], tint: PoseyTheme.perfect, opacity: PoseyTheme.silhouetteFlashOpacity)
        FittedFigure(pose: PoseySamples.poses[4], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteMissOpacity)
    }
    .frame(height: 300)
    .background(PoseyTheme.ground)
}
#endif
