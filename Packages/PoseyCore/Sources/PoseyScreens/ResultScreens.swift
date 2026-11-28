#if canImport(UIKit)
import SwiftUI
import UIKit
import PoseyCore
import PoseyDesign

// MARK: - Results

/// "Your score" and the score; one card with Perfect / Good / Miss / Longest combo; Best move and Needs work figures;
/// then Challenge a friend, with Go again and Pick another as quiet actions under it.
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
            VStack(alignment: .leading, spacing: PoseyTheme.unit * 3) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your score")
                        .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .medium))
                        .foregroundStyle(PoseyTheme.inkMuted)
                    CountingNumber(value: shown)
                        .font(PoseyTheme.displayFont(size: PoseyTheme.resultsScoreSize))
                        .foregroundStyle(PoseyTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Your score \(summary.total.grouped)")
                .padding(.top, PoseyTheme.unit * 3)

                VStack(spacing: 0) {
                    countRow("Perfect", summary.perfect.grouped, PoseyTheme.perfect)
                    hairline
                    countRow("Good", summary.good.grouped, PoseyTheme.good)
                    hairline
                    countRow("Miss", summary.miss.grouped, PoseyTheme.miss)
                    hairline
                    countRow("Longest combo", "×\(summary.longestCombo)", PoseyTheme.ink)
                }
                .padding(.horizontal, PoseyTheme.unit * 2)
                .background(RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous).fill(PoseyTheme.card))

                if bestPose != nil || worstPose != nil {
                    HStack(alignment: .top, spacing: PoseyTheme.unit * 2) {
                        if let bestPose { moveFigure(bestPose, "Best move") }
                        if let worstPose { moveFigure(worstPose, "Needs work") }
                    }
                }
            }
            .padding(.horizontal, PoseyTheme.margin)
            .padding(.bottom, PoseyTheme.unit * 3)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: PoseyTheme.unit) {
                Button("Challenge a friend", action: onChallenge)
                    .buttonStyle(PoseyButtonStyle(.primary))
                HStack(spacing: PoseyTheme.unit * 3) {
                    Button("Go again", action: onAgain).buttonStyle(PoseyButtonStyle(.quiet))
                    Button("Pick another", action: onPickAnother).buttonStyle(PoseyButtonStyle(.quiet))
                }
            }
            .padding(.horizontal, PoseyTheme.margin)
            .padding(.top, PoseyTheme.unit * 2)
            .background(PoseyTheme.ground)
        }
        .background(PoseyTheme.ground.ignoresSafeArea())
        .onAppear {
            if reduceMotion { shown = Double(summary.total) } else {
                withAnimation(.easeOut(duration: PoseyTheme.standard * 3)) { shown = Double(summary.total) }
            }
        }
        .onChange(of: summary.total) { _, new in shown = Double(new) }
    }

    private var hairline: some View {
        Rectangle().fill(PoseyTheme.line).frame(height: 1)
    }

    private func countRow(_ name: String, _ value: String, _ colour: Color) -> some View {
        HStack {
            Text(name)
                .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                .foregroundStyle(colour)
            Spacer(minLength: PoseyTheme.unit)
            Text(value)
                .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(PoseyTheme.ink)
        }
        .frame(minHeight: PoseyTheme.boardRowHeight)
        .accessibilityElement(children: .combine)
    }

    private func moveFigure(_ pose: PoseFrame, _ label: String) -> some View {
        VStack(spacing: PoseyTheme.unit) {
            FittedFigure(pose: pose, tint: PoseyTheme.silhouette, opacity: PoseyTheme.silhouetteOpacity)
                .frame(maxWidth: .infinity)
                .frame(height: PoseyTheme.moveFigureHeight)
                .padding(.vertical, PoseyTheme.unit * 2)
                .background(RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous).fill(PoseyTheme.card))
            Text(label)
                .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .medium))
                .foregroundStyle(PoseyTheme.inkMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Challenge

/// The challenge card (9:16): the take's last frame frozen and dimmed, "Beat 8,420" across the middle, "posey" bottom
/// left and the code bottom right. Share and See the board under it; Done top right.
public struct ChallengeScreen: View {
    public var score: Int
    public var code: String
    public var pose: PoseFrame?
    public var videoURL: URL?
    public var onShare: () -> Void
    public var onBoard: () -> Void
    public var onDone: () -> Void

    @State private var frame: UIImage?

    public init(score: Int, code: String, pose: PoseFrame?, videoURL: URL?,
                onShare: @escaping () -> Void, onBoard: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.score = score; self.code = code; self.pose = pose; self.videoURL = videoURL
        self.onShare = onShare; self.onBoard = onBoard; self.onDone = onDone
    }

    public var body: some View {
        VStack(spacing: PoseyTheme.unit * 2) {
            HStack {
                Spacer()
                Button("Done", action: onDone).buttonStyle(PoseyButtonStyle(.quiet))
            }
            card
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: PoseyTheme.unit) {
                Button(action: onShare) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(PoseyButtonStyle(.primary))
                Button("See the board", action: onBoard)
                    .buttonStyle(PoseyButtonStyle(.secondary))
            }
        }
        .padding(.horizontal, PoseyTheme.margin)
        .padding(.bottom, PoseyTheme.unit)
        .background(PoseyTheme.ground.ignoresSafeArea())
        .task(id: videoURL) {
            guard let videoURL else { frame = nil; return }
            frame = await VideoThumbs.shared.lastFrame(videoURL)
        }
    }

    private var card: some View {
        Color.clear
            .aspectRatio(9.0 / 16.0, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    // Sizes are written for a 1080 x 1920 card; scale them to this one.
                    let s = proxy.size.width / 1080
                    ZStack {
                        PoseyTheme.ground
                        if let frame {
                            Image(uiImage: frame).resizable().scaledToFill()
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .clipped()
                        } else {
                            FittedFigure(pose: pose ?? PoseySamples.poses[3], tint: PoseyTheme.silhouette,
                                         opacity: PoseyTheme.silhouetteOpacity, framing: .steady)
                                .padding(PoseyTheme.endCardMargin * s)
                        }
                        PoseyTheme.endCardDim
                        HardShadowText(text: "Beat \(score.grouped)",
                                       font: PoseyTheme.displayFont(size: PoseyTheme.endCardBeatSize * s),
                                       colour: PoseyTheme.ink,
                                       shadowY: PoseyTheme.ratingShadowY * max(1, s * 2))
                            .padding(.horizontal, PoseyTheme.endCardMargin * s)
                        VStack {
                            Spacer()
                            HStack(alignment: .lastTextBaseline) {
                                Text("posey")
                                    .font(PoseyTheme.displayFont(size: PoseyTheme.endCardCodeSize * s))
                                    .foregroundStyle(PoseyTheme.silhouette)
                                Spacer(minLength: PoseyTheme.unit)
                                Text(code.uppercased())
                                    .font(PoseyTheme.displayFont(size: PoseyTheme.endCardCodeSize * s))
                                    .foregroundStyle(PoseyTheme.ink)
                            }
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        }
                        .padding(PoseyTheme.endCardMargin * s)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: PoseyTheme.radius, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Beat \(score.grouped). Code \(code.map(String.init).joined(separator: " "))")
    }
}

// MARK: - Board

/// The friends board for this dance, highest first: rank, name, score. Your row is filled and named "You".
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
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.titleSize, weight: .bold))
                    .foregroundStyle(PoseyTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, PoseyTheme.unit * 3)
                VStack(spacing: PoseyTheme.unit) {
                    ForEach(ranked, id: \.row.id) { entry in
                        row(entry.rank, entry.row)
                    }
                }
            }
            .padding(.horizontal, PoseyTheme.margin)
            .padding(.bottom, PoseyTheme.unit * 3)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: PoseyTheme.unit) {
                Button("Go again", action: onAgain).buttonStyle(PoseyButtonStyle(.primary))
                Button("Done", action: onDone).buttonStyle(PoseyButtonStyle(.quiet))
            }
            .padding(.horizontal, PoseyTheme.margin)
            .padding(.top, PoseyTheme.unit * 2)
            .background(PoseyTheme.ground)
        }
        .background(PoseyTheme.ground.ignoresSafeArea())
    }

    private func row(_ rank: Int, _ row: BoardRow) -> some View {
        HStack(spacing: PoseyTheme.unit * 2) {
            Text("\(rank)")
                .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(PoseyTheme.inkMuted)
                .frame(minWidth: PoseyTheme.unit * 3, alignment: .leading)
            Text(row.isYou ? "You" : row.name)
                .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: row.isYou ? .bold : .regular))
                .foregroundStyle(PoseyTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: PoseyTheme.unit)
            Text(row.score.grouped)
                .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(PoseyTheme.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, PoseyTheme.unit * 2)
        .frame(minHeight: PoseyTheme.boardRowHeight)
        .background(RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
            .fill(row.isYou ? PoseyTheme.boardYouFill : PoseyTheme.card))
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
