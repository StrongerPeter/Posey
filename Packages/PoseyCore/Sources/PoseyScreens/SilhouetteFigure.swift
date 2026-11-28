#if canImport(UIKit)
import SwiftUI
import UIKit
import CoreText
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
    /// Parts to light: each is drawn in its colour on top of the body (inside its shape) with a soft glow around it.
    public var limbGlow: [Limb: Color]

    public init(pose: PoseFrame, fit: PoseFit = .identity, tint: Color, opacity: Double, mood: PoseyMood = .neutral,
                limbGlow: [Limb: Color] = [:]) {
        self.pose = pose; self.fit = fit; self.tint = tint; self.opacity = opacity; self.mood = mood
        self.limbGlow = limbGlow
    }

    public var body: some View {
        Canvas { context, size in
            let fit = self.fit
            let geometry = FigureGeometry.make(pose, fallbackUnit: min(size.width, size.height) * 0.15) { p in
                let q = fit.apply(p)
                return CGPoint(x: q.x * size.width, y: q.y * size.height)
            }
            guard let geometry else { return }
            FigureGeometry.drawLive(geometry, in: context, tint: tint, opacity: opacity, edge: PoseyTheme.silhouetteEdgeWidth)
            if !limbGlow.isEmpty { FigureGeometry.drawGlow(geometry, limbGlow, in: context) }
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
            // Small figures (pictograms, avatars) stay crisp: the united shape, solid, no finish.
            let finish = size.height >= 80
            FigureGeometry.draw(framed.geometry, in: context, tint: tint, opacity: opacity,
                                edge: finish ? PoseyTheme.silhouetteEdgeWidth : 0, finish: finish)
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

// MARK: - The puppet ("B Mascot", slimmed after the first phone recordings)

/// Tuning for the puppet, all in shoulder widths or as opacities. Departures from the theme's B Mascot set,
/// agreed with Peter after the 28 Nov recordings (the body hid the dancer).
enum PuppetTuning {
    // Proportions, in shoulder widths (shoulder joint to shoulder joint). A person, not the B Mascot: Peter agreed
    // to depart from the theme's body tokens after seeing the first phone recordings ("too glob like").
    /// Head radius, and how far its centre sits above the nose.
    static let head: CGFloat = 0.29
    static let headLift: CGFloat = 0.06
    static let neck: CGFloat = 0.10
    /// The shoulder bar's radius at each shoulder joint (the widest point of the body).
    static let shoulder: CGFloat = 0.14
    /// Torso: a tapered capsule from the chest (this far below the shoulders' midpoint) to the waist.
    static let chestDrop: CGFloat = 0.36
    static let chest: CGFloat = 0.38
    static let waist: CGFloat = 0.28
    /// With no hips seen, the pelvis sits this far below the shoulders' midpoint.
    static let pelvisDrop: CGFloat = 1.6
    static let hipBar: CGFloat = 0.15
    static let estimatedHipHalfWidth: CGFloat = 0.3
    /// Arms: upper arm at the shoulder and elbow, forearm to the wrist, then a small paddle of a hand.
    static let upperArm: CGFloat = 0.10
    static let elbow: CGFloat = 0.078
    static let wrist: CGFloat = 0.06
    static let handLength: CGFloat = 0.18
    static let handBase: CGFloat = 0.065
    static let handTip: CGFloat = 0.08
    /// The torso's sides: a tapered capsule from each shoulder joint to the waist, so the shoulders are the widest
    /// point and the torso narrows like a person's (at the shoulder, at the waist, and the waist's half-width).
    static let flank: CGFloat = 0.17
    static let flankWaist: CGFloat = 0.12
    static let waistHalfWidth: CGFloat = 0.14
    /// With no hips seen, the bottom of the torso fades out over this band around the guessed pelvis.
    static let fadeStart: CGFloat = -0.25
    static let fadeEnd: CGFloat = 0.3
    /// Legs (when seen): thigh, knee, ankle, and a foot.
    static let thigh: CGFloat = 0.17
    static let knee: CGFloat = 0.12
    static let ankle: CGFloat = 0.08
    static let foot: CGFloat = 0.08
    static let footLength: CGFloat = 0.3
    /// Blur radius before the 50% threshold that rounds the joins: small, so limbs stay distinct.
    static let fillet: CGFloat = 0.02

    // Finish over video.
    /// Live silhouette fill at the normal opacity (0.70): ghosted head, neck and torso; solid arms and hands.
    static let liveBody: Double = 0.22
    static let liveArms: Double = 0.80
    /// On a Perfect or Good flash (at `silhouetteFlashOpacity`): the body stays see-through.
    static let flashBody: Double = 0.40
    static let flashArms: Double = 0.85
    /// A clear window for the face at the head's centre, and how soft its edge is.
    static let faceWindow: CGFloat = 0.21
    static let faceFeather: CGFloat = 0.05
    /// Gaps narrower than about twice this are closed before the outline is found (no edge around small holes).
    static let closing: CGFloat = 0.05
    /// The lit wrong limb: its own capsule at this opacity, with a tight glow.
    static let litLimb: Double = 0.9
    static let litGlowBlur: CGFloat = 0.05
    static let litGlowOpacity: Double = 0.5
    /// Lane pictograms: arms drawn this much thicker so they read at 58 pt.
    static let pictogramArmGrow: CGFloat = 0.035
}

/// Posey's body for one pose: tapered capsules and circles, every size a fraction of shoulder width.
/// Drawn united (blur + threshold) with the finish applied once.
struct FigureGeometry {
    /// A tapered capsule: a circle of `ra` at `a`, one of `rb` at `b`, and the straight sides joining them.
    struct Capsule { var a: CGPoint; var ra: CGFloat; var b: CGPoint; var rb: CGFloat }

    var parts: [Capsule]
    /// The parts that make up each scored limb (only limbs whose joints were seen).
    var limbs: [Limb: [Capsule]] = [:]
    /// Shoulder width: every size is a multiple of it.
    var unit: CGFloat
    var neck: CGPoint
    var hasLegs: Bool
    /// The arms and mittens (drawn solid over the ghosted body), the head's centre, the chest, and whether real
    /// hips were used.
    var armParts: [Capsule] = []
    var head: CGPoint = .zero
    var chest: CGPoint = .zero
    var hipsSeen = false
    /// The pelvis, and the body's down direction (for the fade at a guessed waist).
    var pelvis: CGPoint = .zero
    var down = CGVector(dx: 0, dy: 1)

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
        typealias T = PoseyTheme
        func p(_ j: Joint) -> CGPoint? { pose.seen(j).map(map) }
        /// Hips and legs need more certainty: the demo dancer is mostly waist up.
        func sure(_ j: Joint) -> CGPoint? {
            guard let q = pose.joints[j], q.confidence >= 0.5 else { return nil }
            return map(q)
        }
        let ls = p(.leftShoulder), rs = p(.rightShoulder)
        let nose = p(.nose)
        guard let neck = p(.neck) ?? mid(ls, rs) else { return nil }

        // Body axes: across the shoulders (left to right as seen) and down the body.
        var across = CGVector(dx: 1, dy: 0)
        var down = CGVector(dx: 0, dy: 1)
        if let ls, let rs {
            let s = CGVector(dx: rs.x - ls.x, dy: rs.y - ls.y)
            let len = hypot(s.dx, s.dy)
            if len > 0.0001 {
                var d = CGVector(dx: -s.dy / len, dy: s.dx / len)
                if d.dy < 0 { d = CGVector(dx: -d.dx, dy: -d.dy) }
                if d.dy >= 0.35 {
                    down = d
                    across = CGVector(dx: d.dy, dy: -d.dx)
                }
            }
        }
        let up = CGVector(dx: -down.dx, dy: -down.dy)
        func move(_ q: CGPoint, _ v: CGVector, _ k: CGFloat) -> CGPoint { CGPoint(x: q.x + v.dx * k, y: q.y + v.dy * k) }

        var lh = sure(.leftHip), rh = sure(.rightHip)
        let hipsSeen = lh != nil && rh != nil
        if !hipsSeen { lh = nil; rh = nil }

        // Shoulder width, with floors so a side-on dancer does not collapse to a stick.
        var sw: CGFloat = 0
        if let ls, let rs { sw = max(sw, dist(ls, rs)) }
        if let nose { sw = max(sw, dist(neck, nose) * 1.2) }
        if let lh, let rh { sw = max(sw, dist(neck, mid(lh, rh)!) * 0.4) }
        if sw < 0.0001 { sw = fallbackUnit }

        typealias P = PuppetTuning
        let shoulderMid = mid(ls, rs) ?? neck
        let chest = move(shoulderMid, down, P.chestDrop * sw)
        let pelvis: CGPoint
        if let lh, let rh {
            pelvis = mid(lh, rh)!
        } else {
            pelvis = move(shoulderMid, down, P.pelvisDrop * sw)
            lh = move(pelvis, across, -P.estimatedHipHalfWidth * sw)
            rh = move(pelvis, across, P.estimatedHipHalfWidth * sw)
        }

        var parts: [Capsule] = []
        var limbs: [Limb: [Capsule]] = [:]
        func cap(_ a: CGPoint?, _ ra: CGFloat, _ b: CGPoint?, _ rb: CGFloat, _ limb: Limb? = nil) {
            guard let a, let b else { return }
            let c = Capsule(a: a, ra: ra * sw, b: b, rb: rb * sw)
            parts.append(c)
            if let limb { limbs[limb, default: []].append(c) }
        }

        // Head, neck, shoulders, torso, hips.
        let head = nose.map { move($0, up, P.headLift * sw) } ?? move(neck, up, 0.55 * sw)
        cap(head, P.head, head, P.head, .head)
        cap(shoulderMid, P.neck, head, P.neck)
        if let ls, let rs { cap(ls, P.shoulder, rs, P.shoulder, .shoulders) }
        else { cap(neck, P.shoulder, ls ?? rs, P.shoulder) }
        cap(chest, P.chest, pelvis, P.waist)
        if let ls, let rs {
            cap(ls, P.flank, move(pelvis, across, -P.waistHalfWidth * sw), P.flankWaist)
            cap(rs, P.flank, move(pelvis, across, P.waistHalfWidth * sw), P.flankWaist)
        }
        // A hip bar only for real hips: a guessed one bulges like a skirt.
        if hipsSeen { cap(lh!, P.hipBar, rh!, P.hipBar) }

        // Arms: only between seen joints; a hand only when the wrist is seen.
        let arms: [(CGPoint?, Joint, Joint, Limb, Limb)] = [
            (ls, .leftElbow, .leftWrist, .leftUpperArm, .leftForearm),
            (rs, .rightElbow, .rightWrist, .rightUpperArm, .rightForearm),
        ]
        for (s, e, w, upper, fore) in arms {
            guard let s, let elbow = p(e) else { continue }
            cap(s, P.upperArm, elbow, P.elbow, upper)
            guard let wrist = p(w) else { continue }
            cap(elbow, P.elbow, wrist, P.wrist, fore)
            let d = dist(elbow, wrist)
            if d > 0.0001 {
                let dir = CGVector(dx: (wrist.x - elbow.x) / d, dy: (wrist.y - elbow.y) / d)
                cap(move(wrist, dir, 0.04 * sw), P.handBase, move(wrist, dir, P.handLength * sw), P.handTip, fore)
            }
        }

        // Legs: only with both hips seen, and only between sure joints. Otherwise stop at the hips.
        var hasLegs = false
        if hipsSeen {
            for (hip, k, a) in [(lh!, Joint.leftKnee, Joint.leftAnkle), (rh!, Joint.rightKnee, Joint.rightAnkle)] {
                guard let knee = sure(k) else { continue }
                cap(hip, P.thigh, knee, P.knee)
                hasLegs = true
                guard let ankle = sure(a) else { continue }
                cap(knee, P.knee, ankle, P.ankle)
                let side: CGFloat = ((ankle.x - pelvis.x) * across.dx + (ankle.y - pelvis.y) * across.dy) >= 0 ? 1 : -1
                cap(ankle, P.foot, CGPoint(x: ankle.x + side * P.footLength * sw, y: ankle.y), P.foot)
            }
        }
        let armParts = [Limb.leftUpperArm, .leftForearm, .rightUpperArm, .rightForearm].flatMap { limbs[$0] ?? [] }
        return FigureGeometry(parts: parts, limbs: limbs, unit: sw, neck: neck, hasLegs: hasLegs,
                              armParts: armParts, head: head, chest: chest, hipsSeen: hipsSeen,
                              pelvis: pelvis, down: down)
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
            let box = source.bounds(grow: 0)
            guard box.width > 0, box.height > 0 else { return nil }
            let pad = min(w, h) * padding
            let k = min((w - pad * 2) / box.width, (h - pad * 2) / box.height)
            t = Transform(scale: k, origin: CGPoint(x: box.midX, y: box.midY), target: CGPoint(x: w / 2, y: h / 2))
        case .steady:
            // Extents in shoulder widths from the neck: up about 2.4, out about 2.4 each side,
            // down about 4.8 for a full body, about 2.2 for an upper body.
            let target: CGFloat
            let neck: CGPoint
            if source.hasLegs {
                target = min(w / 5.0, h / 7.4)
                neck = CGPoint(x: w / 2, y: (h - target * 7.2) / 2 + target * 2.4)
            } else {
                target = min(w / 5.0, h / 4.9)
                neck = CGPoint(x: w / 2, y: (h - target * 4.6) / 2 + target * 2.4)
            }
            t = Transform(scale: target / source.unit, origin: source.neck, target: neck)
        }
        return (source.transformed(t), t)
    }

    func bounds(grow: CGFloat) -> CGRect {
        var box = CGRect.null
        for c in parts {
            box = box.union(CGRect(x: c.a.x - c.ra - grow, y: c.a.y - c.ra - grow, width: (c.ra + grow) * 2, height: (c.ra + grow) * 2))
            box = box.union(CGRect(x: c.b.x - c.rb - grow, y: c.b.y - c.rb - grow, width: (c.rb + grow) * 2, height: (c.rb + grow) * 2))
        }
        return box
    }

    func transformed(_ t: Transform) -> FigureGeometry {
        var g = self
        func map(_ c: Capsule) -> Capsule { Capsule(a: t.apply(c.a), ra: c.ra * t.scale, b: t.apply(c.b), rb: c.rb * t.scale) }
        g.parts = parts.map(map)
        g.limbs = limbs.mapValues { $0.map(map) }
        g.armParts = armParts.map(map)
        g.unit = unit * t.scale
        g.neck = t.apply(neck)
        g.head = t.apply(head)
        g.chest = t.apply(chest)
        g.pelvis = t.apply(pelvis)
        return g
    }

    // MARK: Drawing

    /// Every part in white, radii grown by `grow` (negative shrinks), as separate fills so overlaps never cancel.
    private func fillParts(_ l: GraphicsContext, grow: CGFloat) {
        Self.fill(parts, in: l, grow: grow, colour: .white)
    }

    static func fill(_ capsules: [Capsule], in l: GraphicsContext, grow: CGFloat, colour: Color) {
        for c in capsules {
            let ra = max(0, c.ra + grow), rb = max(0, c.rb + grow)
            l.fill(Path(ellipseIn: CGRect(x: c.a.x - ra, y: c.a.y - ra, width: ra * 2, height: ra * 2)), with: .color(colour))
            let d = dist(c.a, c.b)
            guard d > 0.0001 else { continue }
            l.fill(Path(ellipseIn: CGRect(x: c.b.x - rb, y: c.b.y - rb, width: rb * 2, height: rb * 2)), with: .color(colour))
            guard d > abs(ra - rb) else { continue }
            // Outer tangents of the two circles.
            let alpha = atan2(c.b.y - c.a.y, c.b.x - c.a.x)
            let theta = acos((ra - rb) / d)
            func at(_ o: CGPoint, _ r: CGFloat, _ ang: CGFloat) -> CGPoint { CGPoint(x: o.x + r * cos(ang), y: o.y + r * sin(ang)) }
            var hull = Path()
            hull.move(to: at(c.a, ra, alpha + theta))
            hull.addLine(to: at(c.b, rb, alpha + theta))
            hull.addLine(to: at(c.b, rb, alpha - theta))
            hull.addLine(to: at(c.a, ra, alpha - theta))
            hull.closeSubpath()
            l.fill(hull, with: .color(colour))
        }
    }

    /// The united shape in one colour, drawn into `context`: the parts blurred by the fillet and thresholded at 50%,
    /// then closed (grown by `closing`, blurred and thresholded high to shrink back) so narrow gaps between an arm
    /// and the body fill in and the outline is one clean outer contour.
    private func united(_ context: GraphicsContext, grow: CGFloat, colour: Color, blend: GraphicsContext.BlendMode = .normal) {
        var c = context
        c.blendMode = blend
        let fillet = PuppetTuning.fillet * unit
        let k = PuppetTuning.closing * unit
        if k >= 1 {
            // Erode by about k: a blur of k / 1.2 thresholded at 0.88 moves a straight edge in by about k.
            c.addFilter(.alphaThreshold(min: 0.88, color: colour))
            c.addFilter(.blur(radius: k / 1.2))
            c.drawLayer { outer in
                var inner = outer
                inner.addFilter(.alphaThreshold(min: 0.5, color: .white))
                if fillet >= 0.4 { inner.addFilter(.blur(radius: fillet)) }
                inner.drawLayer { l in fillParts(l, grow: grow + k) }
            }
        } else {
            c.addFilter(.alphaThreshold(min: 0.5, color: colour))
            if fillet >= 0.4 { c.addFilter(.blur(radius: fillet)) }
            c.drawLayer { l in fillParts(l, grow: grow) }
        }
    }

    /// The live silhouette over video: a ghosted head, neck and torso with a clear face window, solid arms and
    /// mittens, and the solid edge round the united outline. `opacity` is read relative to the normal 0.70 (or to
    /// `silhouetteFlashOpacity` on a flash), so the flash and the Miss dim still work.
    static func drawLive(_ g: FigureGeometry, in context: GraphicsContext, tint: Color, opacity: Double, edge: CGFloat) {
        guard !g.parts.isEmpty else { return }
        typealias P = PuppetTuning
        let pink = tint == PoseyTheme.silhouette
        let k = pink ? opacity / PoseyTheme.silhouetteOpacity : opacity / PoseyTheme.silhouetteFlashOpacity
        let bodyA = min(1, (pink ? P.liveBody : P.flashBody) * k)
        let armA = min(1, (pink ? P.liveArms : P.flashArms) * k)
        let box = g.bounds(grow: 0).insetBy(dx: -4, dy: -4)
        let shading: GraphicsContext.Shading = pink
            ? .linearGradient(Gradient(colors: [PoseyTheme.bodyGradientTop, PoseyTheme.bodyGradientBottom]),
                              startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY))
            : .color(tint)

        context.drawLayer { whole in
        whole.drawLayer { l in
            g.united(l, grow: 0, colour: .white)
            var pour = l
            pour.blendMode = .sourceIn
            pour.drawLayer { p in
                var body = p
                body.opacity = bodyA
                body.fill(Path(box), with: shading)
                // The face window: a soft clear ellipse at the head's centre (arms drawn after it stay solid).
                var face = p
                face.blendMode = .destinationOut
                face.addFilter(.blur(radius: max(1, P.faceFeather * g.unit)))
                let r = P.faceWindow * g.unit
                face.fill(Path(ellipseIn: CGRect(x: g.head.x - r, y: g.head.y - r * 1.15, width: r * 2, height: r * 2.3)),
                          with: .color(.white))
                // Arms over the body: alpha so that body + arms reaches armA.
                var arms = p
                arms.opacity = max(0, min(1, (armA - bodyA) / max(0.001, 1 - bodyA)))
                // One layer, opacity applied once, so overlapping capsules do not darken at the joints.
                arms.drawLayer { a in fill(g.armParts, in: a, grow: 0, colour: pink ? PoseyTheme.silhouette : tint) }
            }
        }

        if edge > 0 {
            whole.drawLayer { l in
                g.united(l, grow: edge, colour: tint)
                g.united(l, grow: 0, colour: .white, blend: .destinationOut)
            }
        }
        if !g.hipsSeen { fadeGuessedWaist(g, in: whole) }
        }
    }

    /// A moves-lane pictogram: the body in pink at half strength, the arms and mittens in solid `ink` with a thin
    /// `ground` outline so their positions pop. With no hips seen the figure is cut flat at the waist.
    static func drawPictogram(_ g: FigureGeometry, in context: GraphicsContext, clipBelow: CGFloat?) {
        var c = context
        if let y = clipBelow { c.clip(to: Path(CGRect(x: -1000, y: -1000, width: 4000, height: y + 1000))) }
        var body = c
        body.opacity = 0.65
        g.united(body, grow: 0, colour: PoseyTheme.silhouette)
        let arm = PuppetTuning.pictogramArmGrow * g.unit
        fill(g.armParts, in: c, grow: arm + max(1, 0.05 * g.unit), colour: PoseyTheme.ground)
        fill(g.armParts, in: c, grow: arm, colour: PoseyTheme.ink)
    }

    /// The pictogram framed to fill `size`: head to waist when the hips were not seen, the whole body otherwise.
    /// Returns the geometry and, for a waist-up pose, the y to cut at.
    static func framedPictogram(_ pose: PoseFrame, in size: CGSize, aspect: Double) -> (geometry: FigureGeometry, cut: CGFloat?, transform: Transform)? {
        let a = CGFloat(aspect)
        guard let source = make(pose, fallbackUnit: 0.1, map: { CGPoint(x: $0.x * a, y: $0.y) }) else { return nil }
        var box = source.bounds(grow: 0)
        var cut: CGFloat?
        if !source.hipsSeen {
            let waist = source.chest.y + 0.85 * source.unit
            cut = waist
            box = CGRect(x: box.minX, y: box.minY, width: box.width, height: max(0.01, min(box.maxY, waist) - box.minY))
        }
        guard box.width > 0, box.height > 0 else { return nil }
        let pad = min(size.width, size.height) * 0.04
        let k = min((size.width - pad * 2) / box.width, (size.height - pad * 2) / box.height)
        let t = Transform(scale: k, origin: CGPoint(x: box.midX, y: box.midY), target: CGPoint(x: size.width / 2, y: size.height / 2))
        return (source.transformed(t), cut.map { t.apply(CGPoint(x: 0, y: $0)).y }, t)
    }

    /// Lights limbs on top of the body: exactly the limb's own capsules (no growth) in its colour, with a tight glow
    /// (a blur of about 0.05 shoulder width at half strength). The capsules are part of the body, so nothing lands
    /// outside the united shape except that glow.
    static func drawGlow(_ g: FigureGeometry, _ glow: [Limb: Color], in context: GraphicsContext) {
        let lit = glow.compactMap { limb, colour in g.limbs[limb].map { ($0, colour) } }
        guard !lit.isEmpty else { return }
        var halo = context
        halo.opacity = PuppetTuning.litGlowOpacity
        halo.addFilter(.blur(radius: max(1, PuppetTuning.litGlowBlur * g.unit)))
        halo.drawLayer { l in
            for (caps, colour) in lit { fill(caps, in: l, grow: 0, colour: colour) }
        }
        var limb = context
        limb.opacity = PuppetTuning.litLimb
        limb.drawLayer { l in
            for (caps, colour) in lit { fill(caps, in: l, grow: 0, colour: colour) }
        }
    }

    /// Draws Posey. `finish` false: the united shape in solid `tint` at `opacity` (pictograms).
    /// With `finish`: the fill at `opacity` (the body gradient for Posey pink, or the flash colour), the inner shade
    /// (pink only), a near-white rim just inside, and a solid `edge` outside in the tint, all applied once.
    static func draw(_ g: FigureGeometry, in context: GraphicsContext, tint: Color, opacity: Double, edge: CGFloat, finish: Bool = true) {
        guard !g.parts.isEmpty else { return }
        if !finish {
            var c = context
            c.opacity = opacity
            g.united(c, grow: 0, colour: tint)
            return
        }
        let pink = tint == PoseyTheme.silhouette
        let box = g.bounds(grow: 0)

        context.drawLayer { whole in
        // Fill: the gradient (or flash colour) poured into the united shape.
        var fill = whole
        fill.opacity = opacity
        fill.drawLayer { l in
            g.united(l, grow: 0, colour: .white)
            var pour = l
            pour.blendMode = .sourceIn
            let shading: GraphicsContext.Shading = pink
                ? .linearGradient(Gradient(colors: [PoseyTheme.bodyGradientTop, PoseyTheme.bodyGradientBottom]),
                                  startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY))
                : .color(tint)
            pour.fill(Path(box.insetBy(dx: -4, dy: -4)), with: shading)
            // (The inner shade is dropped: it made the slimmer figure read as a blob again.)
        }

        // (The theme's near-white rim is dropped: after the closing it broke up on slim arms.)

        // Edge: solid, outside the shape, at full strength.
        if edge > 0 {
            whole.drawLayer { l in
                g.united(l, grow: edge, colour: tint)
                g.united(l, grow: 0, colour: .white, blend: .destinationOut)
            }
        }
        if !g.hipsSeen { fadeGuessedWaist(g, in: whole) }
        }
    }

    /// With guessed hips the torso has no real bottom: fade it out instead of ending in a round blob.
    static func fadeGuessedWaist(_ g: FigureGeometry, in context: GraphicsContext) {
        typealias P = PuppetTuning
        var fade = context
        fade.blendMode = .destinationOut
        let a = CGPoint(x: g.pelvis.x + g.down.dx * P.fadeStart * g.unit, y: g.pelvis.y + g.down.dy * P.fadeStart * g.unit)
        let b = CGPoint(x: g.pelvis.x + g.down.dx * P.fadeEnd * g.unit, y: g.pelvis.y + g.down.dy * P.fadeEnd * g.unit)
        fade.fill(Path(g.bounds(grow: g.unit)), with: .linearGradient(Gradient(colors: [.clear, .white]), startPoint: a, endPoint: b))
    }
}

private func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
    guard let a, let b else { return nil }
    return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
}

private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

// MARK: - Wordmark

/// "posey" in `displayFont`, `ink`, with the o replaced by a solid `silhouette` oval the size of the font's own o,
/// sitting on the baseline. Straight: no tilt, no shadow.
public struct PoseyWordmark: View {
    public var size: CGFloat
    var ink: Color
    var oval: Color

    public init(size: CGFloat) {
        self.init(size: size, ink: PoseyTheme.ink, oval: PoseyTheme.silhouette)
    }

    init(size: CGFloat, ink: Color, oval: Color) {
        self.size = size; self.ink = ink; self.oval = oval
    }

    public var body: some View {
        let o = Self.oSize(size)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("p")
            Ellipse().fill(oval)
                .frame(width: o.width, height: o.height)
                .padding(.horizontal, PoseyTheme.wordmarkOGap * size)
            Text("sey")
        }
        .font(PoseyTheme.displayFont(size: size))
        .foregroundStyle(ink)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(PoseyTheme.wordmark)
    }

    /// The o's ink width and the x-height of SF Pro Expanded Black, or the theme's fallback fractions.
    static func oSize(_ size: CGFloat) -> CGSize {
        let font = UIFont.systemFont(ofSize: size, weight: .black, width: .expanded)
        let ct = font as CTFont
        var chars: [UniChar] = Array("o".utf16)
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        if CTFontGetGlyphsForCharacters(ct, &chars, &glyphs, chars.count), glyphs[0] != 0 {
            var rect = CGRect.zero
            CTFontGetBoundingRectsForGlyphs(ct, .horizontal, &glyphs, &rect, 1)
            if rect.width > 0, font.xHeight > 0 {
                return CGSize(width: rect.width, height: font.xHeight)
            }
        }
        return CGSize(width: PoseyTheme.wordmarkOWidth * size, height: PoseyTheme.wordmarkOHeight * size)
    }
}

#Preview("Over camera, a limb lit") {
    ZStack {
        PoseyTheme.card.ignoresSafeArea()
        SilhouetteFigure(pose: PoseySamples.waistUpPoses[3], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity,
                         limbGlow: [.rightForearm: PoseyTheme.good, .leftUpperArm: PoseyTheme.miss])
            .ignoresSafeArea()
    }
}

#Preview("Fitted: full, flash, miss, pictogram") {
    VStack {
        HStack(spacing: 0) {
            FittedFigure(pose: PoseySamples.poses[1], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
            FittedFigure(pose: PoseySamples.poses[2], tint: PoseyTheme.perfect, opacity: PoseyTheme.silhouetteFlashOpacity)
            FittedFigure(pose: PoseySamples.waistUpPoses[4], tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteMissOpacity)
        }
        .frame(height: 300)
        HStack {
            ForEach(1..<6, id: \.self) { i in
                FittedFigure(pose: PoseySamples.waistUpPoses[i], tint: PoseyTheme.silhouette, opacity: 1)
                    .frame(width: PoseyTheme.pictogramWidth, height: PoseyTheme.pictogramHeight)
            }
        }
        PoseyWordmark(size: 44)
    }
    .background(PoseyTheme.ground)
}
#endif
