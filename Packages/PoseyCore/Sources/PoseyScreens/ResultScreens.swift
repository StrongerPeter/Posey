#if canImport(UIKit)
import SwiftUI
import UIKit
import PoseyCore
import PoseyDesign

// MARK: - Results

/// The score, Perfect / Good / Miss counts, longest combo, best and toughest move as mini figures, and three buttons:
/// Challenge a friend (primary), Go again, Pick another.
public struct ResultsScreen: View {
    public var summary: ScoreSummary
    public var bestPose: PoseFrame?
    public var worstPose: PoseFrame?
    public var onChallenge: () -> Void
    public var onAgain: () -> Void
    public var onPickAnother: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    public init(summary: ScoreSummary, bestPose: PoseFrame?, worstPose: PoseFrame?,
                onChallenge: @escaping () -> Void, onAgain: @escaping () -> Void, onPickAnother: @escaping () -> Void) {
        self.summary = summary; self.bestPose = bestPose; self.worstPose = worstPose
        self.onChallenge = onChallenge; self.onAgain = onAgain; self.onPickAnother = onPickAnother
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PoseyTheme.unit * 4) {
                // The hero: the score.
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your score")
                        .font(PoseyTheme.bodyFont(size: 17))
                        .foregroundStyle(PoseyTheme.ink.opacity(0.7))
                    CountingNumber(value: shown)
                        .font(PoseyTheme.displayFont(size: 96))
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Your score \(summary.total.grouped)")
                .padding(.top, PoseyTheme.unit * 3)

                HStack(alignment: .top, spacing: 0) {
                    count(summary.perfect, "Perfect", PoseyTheme.perfect)
                    count(summary.good, "Good", PoseyTheme.good)
                    count(summary.miss, "Miss", PoseyTheme.miss)
                    count(summary.longestCombo, "Best combo", PoseyTheme.ink, prefix: "×")
                }

                if bestPose != nil || worstPose != nil {
                    HStack(spacing: PoseyTheme.unit * 1.5) {
                        if let bestPose {
                            moveCard(pose: bestPose, label: "Best move", event: summary.bestMove,
                                     tint: PoseyTheme.perfect, mood: .happy)
                        }
                        if let worstPose {
                            moveCard(pose: worstPose, label: "Toughest move", event: summary.worstMove,
                                     tint: PoseyTheme.miss, mood: .sad)
                        }
                    }
                }
            }
            .padding(.horizontal, PoseyTheme.unit * 3)
            .padding(.bottom, PoseyTheme.unit * 3)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: PoseyTheme.unit * 1.25) {
                Button("Challenge a friend", action: onChallenge)
                    .buttonStyle(PoseyButtonStyle(.primary))
                HStack(spacing: PoseyTheme.unit * 1.25) {
                    Button("Go again", action: onAgain).buttonStyle(PoseyButtonStyle(.secondary))
                    Button("Pick another", action: onPickAnother).buttonStyle(PoseyButtonStyle(.secondary))
                }
            }
            .padding(.horizontal, PoseyTheme.unit * 3)
            .padding(.top, PoseyTheme.unit * 1.5)
            .padding(.bottom, PoseyTheme.unit)
            .background(PoseyTheme.ground)
        }
        .background(PoseyTheme.ground.ignoresSafeArea())
        .onAppear {
            if reduceMotion { shown = Double(summary.total) } else {
                withAnimation(.easeOut(duration: 1.1)) { shown = Double(summary.total) }
            }
        }
        .onChange(of: summary.total) { _, new in shown = Double(new) }
    }

    private func count(_ n: Int, _ label: String, _ colour: Color, prefix: String = "") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(prefix + n.grouped)
                .font(PoseyTheme.displayFont(size: 30))
                .monospacedDigit()
                .foregroundStyle(colour)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(PoseyTheme.bodyFont(size: 14))
                .foregroundStyle(PoseyTheme.ink.opacity(0.65))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func moveCard(pose: PoseFrame, label: String, event: ScoreEvent?, tint: Color, mood: PoseyMood) -> some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        return VStack(alignment: .leading, spacing: PoseyTheme.unit) {
            FittedFigure(pose: pose, tint: tint, opacity: 0.85, mood: mood)
                .frame(maxWidth: .infinity)
                .frame(height: 190)
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(PoseyTheme.bodyFont(size: 15))
                    .foregroundStyle(PoseyTheme.ink.opacity(0.7))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let event {
                    Text(event.rating.word)
                        .font(PoseyTheme.displayFont(size: 22))
                        .foregroundStyle(event.rating.colour)
                }
            }
        }
        .padding(PoseyTheme.unit * 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(PoseyTheme.card))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Challenge

/// The challenge card: "Beat 8,420", the dance code, Posey over a frame of the video, and buttons: Share and See the
/// board. Done sits top right.
public struct ChallengeScreen: View {
    public var score: Int
    public var code: String
    public var pose: PoseFrame?
    public var videoURL: URL?
    public var onShare: () -> Void
    public var onBoard: () -> Void
    public var onDone: () -> Void

    @State private var thumb: UIImage?

    public init(score: Int, code: String, pose: PoseFrame?, videoURL: URL?,
                onShare: @escaping () -> Void, onBoard: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.score = score; self.code = code; self.pose = pose; self.videoURL = videoURL
        self.onShare = onShare; self.onBoard = onBoard; self.onDone = onDone
    }

    public var body: some View {
        VStack(spacing: PoseyTheme.unit * 2) {
            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .font(PoseyTheme.bodyFont(size: 17))
                    .foregroundStyle(PoseyTheme.ink.opacity(0.8))
                    .padding(.vertical, PoseyTheme.unit)
                    .padding(.leading, PoseyTheme.unit * 2)
                    .contentShape(Rectangle())
                    .buttonStyle(PressStyle(scale: 0.94))
            }
            card
                .frame(maxHeight: .infinity)
            VStack(spacing: PoseyTheme.unit * 1.25) {
                Button(action: onShare) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PoseyButtonStyle(.primary))
                Button("See the board", action: onBoard)
                    .buttonStyle(PoseyButtonStyle(.secondary))
            }
        }
        .padding(.horizontal, PoseyTheme.unit * 3)
        .padding(.bottom, PoseyTheme.unit)
        .background(PoseyTheme.ground.ignoresSafeArea())
        .task(id: videoURL) {
            guard let videoURL else { thumb = nil; return }
            thumb = await VideoThumbs.shared.load(videoURL).image
        }
    }

    private var card: some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius * 1.4, style: .continuous)
        return Color.clear
            .aspectRatio(4.0 / 5.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                ZStack {
                    PoseyTheme.card
                    if let thumb {
                        Image(uiImage: thumb).resizable().scaledToFill()
                            .opacity(0.45)
                    }
                    LinearGradient(colors: [PoseyTheme.ground.opacity(0.1), PoseyTheme.ground.opacity(0.9)],
                                   startPoint: .top, endPoint: .bottom)
                }
            }
            .overlay {
                VStack(alignment: .leading, spacing: PoseyTheme.unit) {
                    Text("Posey")
                        .font(PoseyTheme.displayFont(size: 20))
                        .foregroundStyle(PoseyTheme.accent)
                    FittedFigure(pose: pose ?? PoseySamples.poses[3], tint: PoseyTheme.silhouette,
                                 opacity: PoseyTheme.silhouetteOpacity + 0.2, mood: .happy)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Text("Beat \(score.grouped)")
                        .font(PoseyTheme.displayFont(size: 60))
                        .monospacedDigit()
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    HStack(spacing: PoseyTheme.unit * 1.5) {
                        Text("Code")
                            .font(PoseyTheme.bodyFont(size: 15))
                            .foregroundStyle(PoseyTheme.ink.opacity(0.7))
                        Text(code.uppercased())
                            .font(PoseyTheme.displayFont(size: 26))
                            .monospacedDigit()
                            .tracking(6)
                            .foregroundStyle(PoseyTheme.ink)
                            .padding(.horizontal, PoseyTheme.unit * 2)
                            .padding(.vertical, PoseyTheme.unit * 0.75)
                            .overlay(Capsule().strokeBorder(PoseyTheme.ink.opacity(0.35), lineWidth: 1.5))
                    }
                }
                .padding(PoseyTheme.unit * 3)
            }
            .clipShape(shape)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Beat \(score.grouped). Code \(code.map(String.init).joined(separator: " "))")
    }
}

// MARK: - Board

/// The friends board for this dance, highest first. The row marked `isYou` is highlighted, and the heading says
/// where you came.
public struct BoardScreen: View {
    public var rows: [BoardRow]
    public var onAgain: () -> Void
    public var onDone: () -> Void

    public init(rows: [BoardRow], onAgain: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.rows = rows; self.onAgain = onAgain; self.onDone = onDone
    }

    private var ranked: [(rank: Int, row: BoardRow)] {
        rows.sorted { $0.score > $1.score }.enumerated().map { (rank: $0.offset + 1, row: $0.element) }
    }

    private var heading: String {
        guard let you = ranked.first(where: { $0.row.isYou }) else { return "The board" }
        return you.rank == 1 ? "You're top" : "You're \(Self.ordinal(you.rank))"
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PoseyTheme.unit * 3) {
                Text(heading)
                    .font(PoseyTheme.displayFont(size: 48))
                    .foregroundStyle(PoseyTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, PoseyTheme.unit * 3)
                VStack(spacing: PoseyTheme.unit) {
                    ForEach(ranked, id: \.row.id) { entry in
                        row(entry.rank, entry.row)
                    }
                }
            }
            .padding(.horizontal, PoseyTheme.unit * 3)
            .padding(.bottom, PoseyTheme.unit * 3)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: PoseyTheme.unit * 1.25) {
                Button("Done", action: onDone).buttonStyle(PoseyButtonStyle(.secondary))
                    .frame(maxWidth: 140)
                Button("Go again", action: onAgain).buttonStyle(PoseyButtonStyle(.primary))
            }
            .padding(.horizontal, PoseyTheme.unit * 3)
            .padding(.top, PoseyTheme.unit * 1.5)
            .padding(.bottom, PoseyTheme.unit)
            .background(PoseyTheme.ground)
        }
        .background(PoseyTheme.ground.ignoresSafeArea())
    }

    private func row(_ rank: Int, _ row: BoardRow) -> some View {
        let shape = RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous)
        let leader = rank == 1
        return HStack(spacing: PoseyTheme.unit * 2) {
            Text("\(rank)")
                .font(PoseyTheme.displayFont(size: 20))
                .monospacedDigit()
                .foregroundStyle(row.isYou ? PoseyTheme.accent : PoseyTheme.ink.opacity(0.5))
                .frame(width: 28, alignment: .leading)
            Text(row.name)
                .font(row.isYou ? PoseyTheme.displayFont(size: 20) : PoseyTheme.bodyFont(size: 19))
                .foregroundStyle(PoseyTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: PoseyTheme.unit)
            Text(row.score.grouped)
                .font(leader || row.isYou ? PoseyTheme.displayFont(size: 22) : PoseyTheme.bodyFont(size: 20))
                .monospacedDigit()
                .foregroundStyle(PoseyTheme.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, PoseyTheme.unit * 2.5)
        .frame(minHeight: 64)
        .background {
            if row.isYou {
                shape.fill(PoseyTheme.accent.opacity(0.16))
                    .overlay(shape.strokeBorder(PoseyTheme.accent, lineWidth: 1.5))
            } else {
                shape.fill(PoseyTheme.card)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private static func ordinal(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

#Preview("Results") {
    ResultsScreen(summary: PoseySamples.summary, bestPose: PoseySamples.poses[3], worstPose: PoseySamples.waistUpPoses[7],
                  onChallenge: {}, onAgain: {}, onPickAnother: {})
}

#Preview("Challenge") {
    ChallengeScreen(score: PoseySamples.summary.total, code: "K7Q2", pose: PoseySamples.poses[3], videoURL: nil,
                    onShare: {}, onBoard: {}, onDone: {})
}

#Preview("Board") {
    BoardScreen(rows: PoseySamples.board, onAgain: {}, onDone: {})
}
#endif
