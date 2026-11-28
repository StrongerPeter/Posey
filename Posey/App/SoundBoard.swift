import AVFoundation
import PoseyCore
import PoseyScreens

/// Short sound effects, played over the dance's music.
@MainActor
final class SoundBoard {
    static let shared = SoundBoard()

    enum Sound: String, CaseIterable {
        case perfect, good, miss, combo4, combo8, combo12, roll, slam, rank, top, count, go
    }

    private var players: [Sound: [AVAudioPlayer]] = [:]
    private var next: [Sound: Int] = [:]
    private let volumes: [Sound: Float] = [.perfect: 0.55, .good: 0.4, .miss: 0.35, .combo4: 0.8, .combo8: 0.9, .combo12: 1,
                                           .roll: 0.9, .slam: 1, .rank: 0.8, .top: 1, .count: 0.7, .go: 0.8]

    private init() {
        for sound in Sound.allCases {
            guard let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "m4a") else { continue }
            // Two voices each, so a sound can retrigger before the last one ends.
            let voices = (0..<2).compactMap { _ -> AVAudioPlayer? in
                let player = try? AVAudioPlayer(contentsOf: url)
                player?.volume = volumes[sound] ?? 0.8
                player?.prepareToPlay()
                return player
            }
            players[sound] = voices
        }
    }

    func play(_ sound: Sound) {
        guard let voices = players[sound], !voices.isEmpty else { return }
        let i = (next[sound] ?? 0) % voices.count
        next[sound] = i + 1
        voices[i].currentTime = 0
        voices[i].play()
    }

    /// The sound for one scored move: a combo milestone wins over the plain rating.
    func play(for event: ScoreEvent) {
        // A Miss is silent: over the song a miss sound reads as an error buzz.
        guard event.rating != .miss else { return }
        // Every fourth move in a row without a Miss gets a bigger sound.
        if event.combo > 0, event.combo % 4 == 0 {
            play(event.combo >= 12 ? .combo12 : (event.combo >= 8 ? .combo8 : .combo4))
        } else {
            play(event.rating == .perfect ? .perfect : .good)
        }
    }

    func play(cue: EndCue) {
        switch cue {
        case .roll: play(Sound.roll)
        case .slam: play(Sound.slam)
        case .podiumStep: play(Sound.rank)
        case .podiumTop: play(Sound.top)
        case .cardShown, .settle: break
        }
    }
}
