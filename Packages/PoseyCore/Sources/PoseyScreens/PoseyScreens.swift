#if canImport(UIKit)
import SwiftUI
import UIKit
import PoseyCore
import PoseyDesign

// PoseyScreens: owned by the Screens lane. Shared pieces for every screen.

/// One dance video in the pick grid.
public struct DanceItem: Identifiable, Hashable {
    public let id: String
    public var title: String
    public var url: URL
    public var isSample: Bool
    public init(id: String, title: String, url: URL, isSample: Bool) {
        self.id = id; self.title = title; self.url = url; self.isSample = isSample
    }
}

/// One row of the friends board.
public struct BoardRow: Identifiable, Hashable {
    public let id: String
    public var name: String
    public var score: Int
    public var isYou: Bool
    /// A photo in the app's main bundle (`UIImage(named:)`). Nil or missing: the person's initial.
    public var imageName: String?
    public init(id: String, name: String, score: Int, isYou: Bool, imageName: String? = nil) {
        self.id = id; self.name = name; self.score = score; self.isYou = isYou; self.imageName = imageName
    }
}

/// A round photo from the main bundle, or the person's initial on `card`. The "You" row shows "Y".
struct Avatar: View {
    var name: String
    var imageName: String?
    var isYou: Bool = false
    var size: CGFloat

    var body: some View {
        let image = isYou ? nil : AvatarImages.image(imageName)
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                PoseyTheme.card
                Text(isYou ? "Y" : String(name.prefix(1)).uppercased())
                    .font(PoseyTheme.bodyFont(size: size * 0.42, weight: .bold))
                    .foregroundStyle(isYou ? PoseyTheme.silhouette : PoseyTheme.ink)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

/// Bundle photos, loaded once.
@MainActor enum AvatarImages {
    private static var cache: [String: UIImage] = [:]
    private static var missing: Set<String> = []
    static func image(_ name: String?) -> UIImage? {
        guard let name, !name.isEmpty, !missing.contains(name) else { return nil }
        if let hit = cache[name] { return hit }
        guard let image = UIImage(named: name) else { missing.insert(name); return nil }
        cache[name] = image
        return image
    }
}

/// Posey's buttons. Primary: a pink capsule `buttonHeight` tall. Secondary: the same capsule in `card`.
/// Quiet: text only, in `inkMuted`. All sink to `buttonPressedScale` under the finger.
public struct PoseyButtonStyle: ButtonStyle {
    public enum Kind: Sendable { case primary, secondary, quiet }
    public var kind: Kind
    public init(_ kind: Kind = .primary) { self.kind = kind }

    public func makeBody(configuration: Configuration) -> some View {
        PoseyButtonBody(kind: kind, label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct PoseyButtonBody<Label: View>: View {
    let kind: PoseyButtonStyle.Kind
    let label: Label
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = Capsule(style: .continuous)
        label
            .font(kind == .quiet ? PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .medium) : PoseyTheme.buttonFont)
            .foregroundStyle(kind == .primary ? PoseyTheme.onAccent : (kind == .quiet ? PoseyTheme.inkMuted : PoseyTheme.ink))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, PoseyTheme.unit * 3)
            .frame(maxWidth: kind == .quiet ? nil : .infinity, minHeight: kind == .quiet ? 44 : PoseyTheme.buttonHeight)
            .background {
                switch kind {
                case .primary: shape.fill(PoseyTheme.accent)
                case .secondary: shape.fill(PoseyTheme.card)
                case .quiet: EmptyView()
                }
            }
            .contentShape(shape)
            .scaleEffect(isPressed && !reduceMotion ? PoseyTheme.buttonPressedScale : 1)
            .opacity(isEnabled ? (isPressed && (reduceMotion || kind == .quiet) ? 0.6 : 1) : 0.5)
            .animation(.easeOut(duration: PoseyTheme.quick), value: isPressed)
    }
}

/// Plain press feedback for tiles.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct PressBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        label
            .scaleEffect(isPressed && !reduceMotion ? PoseyTheme.buttonPressedScale : 1)
            .opacity(isPressed && reduceMotion ? 0.7 : 1)
            .animation(.easeOut(duration: PoseyTheme.quick), value: isPressed)
    }
}

/// A whole number that counts up (or down) to its value when animated.
struct CountingNumber: View, Animatable {
    var value: Double
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        Text(Int(value.rounded()).formatted(.number))
            .monospacedDigit()
    }
}

extension Int {
    var grouped: String { formatted(.number) }
}

extension Rating {
    var word: String {
        switch self {
        case .perfect: "Perfect"
        case .good: "Good"
        case .miss: "Miss"
        }
    }
    var colour: Color {
        switch self {
        case .perfect: PoseyTheme.perfect
        case .good: PoseyTheme.good
        case .miss: PoseyTheme.miss
        }
    }
}

extension View {
    /// The soft shadow for type drawn straight on the camera.
    func overVideo() -> some View {
        shadow(color: PoseyTheme.videoShadow, radius: PoseyTheme.videoShadowRadius, x: 0, y: PoseyTheme.videoShadowY)
    }
}

/// The rating word treatment: a solid `ratingShadow` copy behind, offset down, no blur, the whole tilted.
struct HardShadowText: View {
    var text: String
    var font: Font
    var colour: Color
    var shadowY: CGFloat = PoseyTheme.ratingShadowY
    var tilt: Bool = true

    var body: some View {
        ZStack {
            Text(text).foregroundStyle(PoseyTheme.ratingShadow).offset(y: shadowY)
            Text(text).foregroundStyle(colour)
        }
        .font(font)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .rotationEffect(.degrees(tilt ? PoseyTheme.ratingTilt : 0))
    }
}

/// 3, 2, 1 before the music starts. 0 shows "Go"; a negative count shows nothing. Transparent background.
public struct CountdownOverlay: View {
    public var count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(count: Int) { self.count = count }

    public var body: some View {
        ZStack {
            if count >= 0 {
                // No token for the countdown size: four rating words tall.
                HardShadowText(text: count == 0 ? "Go" : "\(count)",
                               font: PoseyTheme.displayFont(size: PoseyTheme.ratingWordSize * (count == 0 ? 2.6 : 4)),
                               colour: count == 0 ? PoseyTheme.silhouette : PoseyTheme.ink,
                               shadowY: PoseyTheme.ratingShadowY * 3)
                    // The hard shadow plus the soft video shadow, so it reads over a bright room.
                    .overVideo()
                    .shadow(color: PoseyTheme.videoShadow, radius: PoseyTheme.videoShadowRadius * 3)
                    .id(count)
                    .transition(reduceMotion
                        ? .opacity
                        : .asymmetric(insertion: .scale(scale: PoseyTheme.ratingPopScale * 1.3).combined(with: .opacity),
                                      removal: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? .easeOut(duration: PoseyTheme.standard) : .spring(response: 0.32, dampingFraction: 0.62), value: count)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(count > 0 ? "\(count)" : "Go")
    }
}

#Preview("Countdown") {
    struct Demo: View {
        @State var count = 3
        var body: some View {
            CountdownOverlay(count: count)
                .background(PoseyTheme.card)
                .task {
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(1))
                        count = count <= 0 ? 3 : count - 1
                    }
                }
        }
    }
    return Demo()
}
#endif
