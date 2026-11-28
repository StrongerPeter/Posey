#if canImport(UIKit)
import SwiftUI
import UIKit
import PoseyCore
import PoseyDesign

// ResultsScreen and its score unveil live in ScoreUnveil.swift.

// MARK: - Challenge

/// The challenge card (9:16): the take's last frame frozen and dimmed, "Beat 8,420" across the middle, "posey" bottom
/// left and the code bottom right. Under it a "Send to" row of friends (tap to pick), then Share (its label names who
/// is picked) and See the board; Done top right. Picking is view state only: `onShare` is what is called.
public struct ChallengeScreen: View {
    public var score: Int
    public var code: String
    public var pose: PoseFrame?
    public var videoURL: URL?
    public var friends: [BoardRow]
    public var onShare: () -> Void
    public var onBoard: () -> Void
    public var onDone: () -> Void

    @State private var frame: UIImage?
    @State private var picked: [String] = []

    public init(score: Int, code: String, pose: PoseFrame?, videoURL: URL?, friends: [BoardRow] = [],
                onShare: @escaping () -> Void, onBoard: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.score = score; self.code = code; self.pose = pose; self.videoURL = videoURL; self.friends = friends
        self.onShare = onShare; self.onBoard = onBoard; self.onDone = onDone
    }

    private var others: [BoardRow] { friends.filter { !$0.isYou } }

    private var shareLabel: String {
        let chosen = others.filter { picked.contains($0.id) }
        switch chosen.count {
        case 0: return "Share"
        case 1: return "Send to \(Self.firstName(chosen[0].name))"
        default: return "Send to \(chosen.count) friends"
        }
    }

    public var body: some View {
        VStack(spacing: PoseyTheme.unit * 2) {
            HStack {
                Spacer()
                Button("Done", action: onDone).buttonStyle(PoseyButtonStyle(.quiet))
            }
            card
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if !others.isEmpty { sendTo }
            VStack(spacing: PoseyTheme.unit) {
                Button(action: onShare) {
                    Label(shareLabel, systemImage: picked.isEmpty ? "square.and.arrow.up" : "paperplane.fill")
                        .contentTransition(.opacity)
                }
                .buttonStyle(PoseyButtonStyle(.primary))
                .animation(.easeOut(duration: PoseyTheme.quick), value: shareLabel)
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

    private var sendTo: some View {
        VStack(alignment: .leading, spacing: PoseyTheme.unit) {
            Text("Send to")
                .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: .semibold))
                .foregroundStyle(PoseyTheme.inkMuted)
            ScrollView(.horizontal) {
                HStack(spacing: PoseyTheme.unit * 2) {
                    ForEach(others) { friend in
                        friendButton(friend)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func friendButton(_ friend: BoardRow) -> some View {
        let on = picked.contains(friend.id)
        let size = PoseyTheme.buttonHeight
        return Button {
            if let i = picked.firstIndex(of: friend.id) { picked.remove(at: i) } else { picked.append(friend.id) }
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            VStack(spacing: 6) {
                Avatar(name: friend.name, imageName: friend.imageName, size: size)
                    .padding(4)
                    .overlay(Circle().strokeBorder(PoseyTheme.accent, lineWidth: on ? 2.5 : 0))
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            Image(systemName: "checkmark")
                                .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize - 2, weight: .heavy))
                                .foregroundStyle(PoseyTheme.onAccent)
                                .frame(width: 22, height: 22)
                                .background(Circle().fill(PoseyTheme.accent))
                                .overlay(Circle().strokeBorder(PoseyTheme.ground, lineWidth: 2))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                Text(Self.firstName(friend.name))
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.labelSize, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? PoseyTheme.ink : PoseyTheme.inkMuted)
                    .lineLimit(1)
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: on)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(friend.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private static func firstName(_ name: String) -> String {
        String(name.split(separator: " ").first ?? Substring(name))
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

/// The friends board for this dance, highest first: rank, photo, name, score. Your row is filled and named "You".
/// On appear the rows rise in one after another and your row pulses once.
public struct BoardScreen: View {
    public var rows: [BoardRow]
    public var onAgain: () -> Void
    public var onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var pulse = false

    public init(rows: [BoardRow], onAgain: @escaping () -> Void, onDone: @escaping () -> Void) {
        self.rows = rows; self.onAgain = onAgain; self.onDone = onDone
    }

    private var ranked: [(rank: Int, row: BoardRow)] { Ranking.ranked(rows) }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: PoseyTheme.unit * 3) {
                Text(Ranking.heading(rows))
                    .font(PoseyTheme.bodyFont(size: PoseyTheme.titleSize, weight: .bold))
                    .foregroundStyle(PoseyTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, PoseyTheme.unit * 3)
                VStack(spacing: PoseyTheme.unit) {
                    ForEach(Array(ranked.enumerated()), id: \.element.row.id) { i, entry in
                        BoardRowView(rank: entry.rank, row: entry.row, avatarSize: PoseyTheme.boardRowHeight - PoseyTheme.unit * 2)
                            .overlay {
                                if entry.row.isYou {
                                    RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
                                        .strokeBorder(PoseyTheme.accent, lineWidth: 2)
                                        .opacity(pulse ? 1 : 0)
                                }
                            }
                            .scaleEffect(entry.row.isYou && pulse && !reduceMotion ? 1.03 : 1)
                            .opacity(shown ? 1 : 0)
                            .offset(y: shown || reduceMotion ? 0 : PoseyTheme.unit * 3)
                            .animation(reduceMotion
                                       ? .easeOut(duration: PoseyTheme.standard)
                                       : .spring(response: 0.42, dampingFraction: 0.8).delay(Double(i) * 0.04),
                                       value: shown)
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
        .task {
            shown = true
            let youIndex = Double(ranked.firstIndex { $0.row.isYou } ?? 0)
            try? await Task.sleep(for: .seconds(0.35 + youIndex * 0.04))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: PoseyTheme.quick)) { pulse = true }
            try? await Task.sleep(for: .seconds(PoseyTheme.standard))
            withAnimation(.easeOut(duration: PoseyTheme.standard * 2)) { pulse = false }
        }
    }
}

/// One board row: rank, photo, name, score in fixed-width digits; your row filled with `boardYouFill`.
struct BoardRowView: View {
    var rank: Int
    var row: BoardRow
    var avatarSize: CGFloat

    var body: some View {
        HStack(spacing: PoseyTheme.unit * 1.5) {
            Text("\(rank)")
                .font(PoseyTheme.bodyFont(size: PoseyTheme.bodySize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(row.isYou ? PoseyTheme.ink : PoseyTheme.inkMuted)
                .frame(minWidth: PoseyTheme.unit * 2.5, alignment: .leading)
                .contentTransition(.numericText(value: Double(rank)))
            Avatar(name: row.name, imageName: row.imageName, isYou: row.isYou, size: avatarSize)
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
        .padding(.horizontal, PoseyTheme.unit * 1.5)
        .frame(height: PoseyTheme.boardRowHeight)
        .background(RoundedRectangle(cornerRadius: PoseyTheme.radiusSmall, style: .continuous)
            .fill(row.isYou ? PoseyTheme.boardYouFill : PoseyTheme.card))
        .accessibilityElement(children: .combine)
    }
}

enum Ranking {
    static func ranked(_ rows: [BoardRow]) -> [(rank: Int, row: BoardRow)] {
        // Ties: you go first, so a draw counts as a win.
        rows.sorted { $0.score != $1.score ? $0.score > $1.score : ($0.isYou && !$1.isYou) }
            .enumerated().map { (rank: $0.offset + 1, row: $0.element) }
    }

    static func heading(_ rows: [BoardRow]) -> String {
        guard let you = ranked(rows).first(where: { $0.row.isYou }) else { return "The board" }
        return heading(rank: you.rank)
    }

    static func heading(rank: Int) -> String {
        rank <= 1 ? "You're top" : "You're \(ordinal(rank))"
    }

    static func ordinal(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

#Preview("Challenge") {
    ChallengeScreen(score: PoseySamples.summary.total, code: "K7Q2", pose: PoseySamples.poses[3], videoURL: nil,
                    friends: PoseySamples.board, onShare: {}, onBoard: {}, onDone: {})
}

#Preview("Board") {
    BoardScreen(rows: PoseySamples.board, onAgain: {}, onDone: {})
}
#endif
