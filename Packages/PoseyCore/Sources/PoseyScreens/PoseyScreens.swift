#if canImport(UIKit)
import SwiftUI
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
    public init(id: String, name: String, score: Int, isYou: Bool) {
        self.id = id; self.name = name; self.score = score; self.isYou = isYou
    }
}

/// Posey's two buttons: primary (filled accent) and secondary (quiet). Both sink a little under the finger.
public struct PoseyButtonStyle: ButtonStyle {
    public enum Kind: Sendable { case primary, secondary }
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
            .font(kind == .primary ? PoseyTheme.displayFont(size: 19) : PoseyTheme.bodyFont(size: 17))
            .foregroundStyle(kind == .primary ? PoseyTheme.onAccent : PoseyTheme.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, PoseyTheme.unit * 3)
            .frame(maxWidth: .infinity, minHeight: kind == .primary ? 60 : 54)
            .background {
                if kind == .primary {
                    shape.fill(PoseyTheme.accent)
                } else {
                    shape.fill(PoseyTheme.card).overlay(shape.strokeBorder(PoseyTheme.line, lineWidth: 1))
                }
            }
            .contentShape(shape)
            .scaleEffect(isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(isEnabled ? (isPressed && reduceMotion ? 0.75 : 1) : 0.5)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isPressed)
    }
}

/// Plain press feedback for tiles and text buttons.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        PressBody(label: configuration.label, isPressed: configuration.isPressed, scale: scale)
    }
}

private struct PressBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        label
            .scaleEffect(isPressed && !reduceMotion ? scale : 1)
            .opacity(isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isPressed)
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

/// A soft dark shadow that keeps type readable over live video.
extension View {
    func overVideo(_ radius: CGFloat = 8) -> some View {
        shadow(color: PoseyTheme.ground.opacity(0.55), radius: radius, x: 0, y: 1)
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
                Text(count == 0 ? "Go" : "\(count)")
                    .font(PoseyTheme.displayFont(size: count == 0 ? 150 : 220))
                    .monospacedDigit()
                    .foregroundStyle(count == 0 ? PoseyTheme.accent : PoseyTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .overVideo(24)
                    .id(count)
                    .transition(reduceMotion
                        ? .opacity
                        : .asymmetric(insertion: .scale(scale: 1.6).combined(with: .opacity),
                                      removal: .scale(scale: 0.7).combined(with: .opacity)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.35, dampingFraction: 0.7), value: count)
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
                .background(PoseyTheme.ground)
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
