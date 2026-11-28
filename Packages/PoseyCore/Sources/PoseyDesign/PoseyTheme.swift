import SwiftUI

/// Posey's design tokens for the 28 Nov 2026 demo. Names only: no views.
/// One dark look everywhere (the app does not follow the iPhone's light/dark setting):
/// set `.preferredColorScheme(.dark)` at the root.
///
/// Decided by Peter: silhouette, ratings, ground/card/ink, typefaces, primary button,
/// the rating word treatment, radii and spacing, a moves lane along the bottom, and the
/// Results, board and challenge card layouts.
/// Posey has no face: the mascot is the pink silhouette itself (eyes were dropped).
///
/// HOW POSEY IS DRAWN (decided by Peter, 28 Nov): a puppet, not a cut-out of the dancer.
/// Vision's body-pose joints from the video drive body parts (head, torso, upper and lower
/// arms, mitten hands, thighs, shins, feet) drawn as tapered capsules between joints.
/// All parts are drawn into ONE mask, lightly blurred and thresholded so the joins round
/// off, and the fill, edge and shading are applied once to that united shape. The same
/// rig, frozen, makes the moves-lane pictograms. Hair and clothes are deliberately lost.
/// The body's proportions are the "B Mascot" set below (chosen by Peter).
/// Still placeholder (marked "placeholder" below): type and HUD sizes, the soft shadow
/// on the score and combo, durations, the moves lane's sizes.
public enum PoseyTheme {

    // MARK: Silhouette (Posey) — decided

    /// Posey pink. The silhouette's fill and edge, and the app's accent.
    public static let silhouette = Color(hex: 0xFF4F8B)
    /// Fill opacity over live camera video (the body's gradient is drawn at this opacity).
    public static let silhouetteOpacity: Double = 0.70
    /// A solid edge in `silhouette` at full opacity. No glow.
    public static let silhouetteEdgeWidth: CGFloat = 2
    /// On a Miss the fill dims to this, then returns to `silhouetteOpacity`.
    public static let silhouetteMissOpacity: Double = 0.30
    /// Fill opacity at the peak of a Perfect or Good flash (the fill takes the rating colour).
    public static let silhouetteFlashOpacity: Double = 0.80

    // MARK: Posey's body, "B Mascot" — decided (as shown on the design page)
    // Every size is a fraction of the dancer's shoulder width (left shoulder joint to right
    // shoulder joint), so Posey scales with the person. A part is a tapered capsule between
    // two joints: a circle of the first radius at one joint, a circle of the second at the
    // other, and the straight sides joining them.
    //   Torso: chest (midpoint of the shoulders, moved down 0.2) to pelvis, bodyChest → bodyWaist.
    //   Shoulder bar and hip bar: shoulder to shoulder at bodyShoulder; hip to hip at 0.9 × bodyHip.
    //   Arms: shoulder → elbow (bodyShoulder → bodyElbow), elbow → wrist (bodyElbow → bodyWrist),
    //         then a mitten: a circle of bodyHand, centred 0.55 × bodyHand past the wrist.
    //   Legs: hip → knee (bodyHip → bodyKnee), knee → ankle (bodyKnee → bodyAnkle), then a shoe:
    //         a capsule of bodyFootRadius from the ankle, bodyFootLength outward (left foot left).
    //         Hips, knees and ankles are each moved outward by bodyLegSpread × 0.6, 0.8 and 1.0.
    //   Head: a circle of bodyHead centred on the head joint, raised by bodyHeadLift; neck bodyNeck.
    // Draw every part white into one mask, blur by bodyFillet and threshold at 50%, then finish.

    public static let bodyHead: CGFloat = 0.60
    public static let bodyHeadLift: CGFloat = 0.105
    public static let bodyNeck: CGFloat = 0.175
    public static let bodyChest: CGFloat = 0.45
    public static let bodyWaist: CGFloat = 0.40
    public static let bodyShoulder: CGFloat = 0.25
    public static let bodyElbow: CGFloat = 0.2125
    public static let bodyWrist: CGFloat = 0.1875
    public static let bodyHand: CGFloat = 0.25
    public static let bodyHip: CGFloat = 0.2875
    public static let bodyKnee: CGFloat = 0.2375
    public static let bodyAnkle: CGFloat = 0.20
    public static let bodyFootLength: CGFloat = 0.35
    public static let bodyFootRadius: CGFloat = 0.2125
    public static let bodyLegSpread: CGFloat = 0.125
    /// Blur radius before the threshold that rounds the joins into one shape.
    public static let bodyFillet: CGFloat = 0.05

    // Finish, applied once to the united shape.
    /// Fill: a vertical gradient from the top of the head to the feet, at `silhouetteOpacity`.
    public static let bodyGradientTop = Color(hex: 0xFFB3CC)
    public static let bodyGradientBottom = Color(hex: 0xE5246B)
    /// Inner shade: this colour, strongest at the edge and fading inward over about
    /// 0.125 of shoulder width.
    public static let bodyShade = Color(hex: 0xB3154F)
    public static let bodyShadeOpacity: Double = 0.38
    /// A thin near-white line just inside the pink edge (`silhouetteEdgeWidth` outside it).
    public static let bodyRim = Color(hex: 0xFFF1F5)
    public static let bodyRimOpacity: Double = 0.90
    public static let bodyRimWidth: CGFloat = 1.5
    // On Perfect and Good the fill and the outer edge take the rating colour at
    // `silhouetteFlashOpacity` and the shade is hidden; the rim stays. On Miss the gradient
    // drops to `silhouetteMissOpacity`. Moves-lane pictograms are the same body in solid
    // `silhouette` pink with no finish.

    // MARK: Ratings — decided
    // The word always shows with the colour, so colour is never the only signal.
    // Miss is white, not red, so the set is safe for red-green colour blindness.

    /// Perfect: mint. The silhouette flashes this colour.
    public static let perfect = Color(hex: 0x2EE6A6)
    /// Good: amber. The silhouette flashes this colour.
    public static let good = Color(hex: 0xFFC53D)
    /// Miss: a quiet white word; the silhouette does not flash, it dims.
    public static let miss = Color(hex: 0xF6F4EF)
    /// Opacity of the Miss word (Perfect and Good are at 1).
    public static let missWordOpacity: Double = 0.85

    // MARK: Surfaces (non-camera screens) — decided

    /// Primary text and icons.
    public static let ink = Color(hex: 0xF6F4EF)
    /// Secondary text.
    public static let inkMuted = Color(hex: 0xF6F4EF).opacity(0.62)
    /// Screen background.
    public static let ground = Color(hex: 0x0E0D12)
    /// Cards, rows, the coming-up strip.
    public static let card = Color(hex: 0x1B1A22)
    /// Hairlines and the empty part of progress bars.
    public static let line = Color(hex: 0xF6F4EF).opacity(0.12)

    // MARK: Accent and primary button — decided

    /// Primary button fill. The same pink as Posey.
    public static let accent = silhouette
    /// Text and icons on `accent` (contrast about 6:1).
    public static let onAccent = Color(hex: 0x0E0D12)
    /// The primary button is a capsule this tall, label `buttonFont`.
    public static let buttonHeight: CGFloat = 56
    /// Scale while pressed.
    public static let buttonPressedScale: CGFloat = 0.97

    // MARK: Rating word — decided
    // "Perfect", "Good", "Miss" in sentence case, `displayFont`, in the rating's colour,
    // with a solid copy in `ratingShadow` drawn behind it, offset down, no blur.
    // The whole word is tilted anticlockwise.

    public static let ratingShadow = Color(hex: 0x0E0D12)
    /// The hard shadow's offset below the word. No blur.
    public static let ratingShadowY: CGFloat = 3
    /// Tilt in degrees (negative is anticlockwise).
    public static let ratingTilt: Double = -6

    // MARK: Over camera — placeholder

    /// Score and combo drawn straight on the camera get this soft shadow
    /// so they read on a bright room.
    public static let videoShadow = Color.black.opacity(0.45)
    public static let videoShadowRadius: CGFloat = 6
    public static let videoShadowY: CGFloat = 2
    /// Card fill when a card sits over the camera.
    public static let cardOverVideo = Color(hex: 0x0E0D12).opacity(0.72)

    // MARK: Type — decided (system fonts, nothing bundled)

    /// Score, combo, rating words, big results numbers: SF Pro Expanded Black,
    /// fixed-width numerals.
    public static func displayFont(size: CGFloat) -> Font {
        Font.system(size: size, weight: .black).width(.expanded).monospacedDigit()
    }

    /// Everything else: SF Pro.
    public static func bodyFont(size: CGFloat) -> Font {
        Font.system(size: size, weight: .regular)
    }

    /// SF Pro at another weight (labels, buttons).
    public static func bodyFont(size: CGFloat, weight: Font.Weight) -> Font {
        Font.system(size: size, weight: weight)
    }

    /// Primary button label.
    public static let buttonFont = Font.system(size: 17, weight: .semibold)

    // Sizes — placeholder
    public static let scoreSize: CGFloat = 40
    public static let comboSize: CGFloat = 28
    public static let ratingWordSize: CGFloat = 44
    public static let resultsScoreSize: CGFloat = 72
    public static let titleSize: CGFloat = 28
    public static let bodySize: CGFloat = 17
    public static let labelSize: CGFloat = 13

    // MARK: Moves lane — decided (Peter approved the look on the design page; sizes may need tuning on a phone)
    // A dark band along the bottom of the dance screen. Each coming move is a small
    // pictogram of the silhouette's pose in solid `silhouette` pink. Pictograms enter
    // from the right and travel left at a steady speed, one `laneGap` per beat, and each
    // reaches the hit frame at the left exactly on its beat, then disappears.
    // Every pictogram carries one or two arrows in `laneArrow` showing which way the
    // arms, legs or body move to get into that pose. The progress line sits under the lane.

    /// The band's fill over the camera.
    public static let laneFill = Color(hex: 0x0E0D12).opacity(0.72)
    /// Height of the row the pictograms travel along.
    public static let laneHeight: CGFloat = 74
    /// One pictogram's size.
    public static let pictogramWidth: CGFloat = 46
    public static let pictogramHeight: CGFloat = 62
    /// Distance between pictograms: the distance travelled in one beat.
    public static let laneGap: CGFloat = 78
    /// A pictogram grows to this scale as it arrives in the hit frame.
    public static let pictogramHitScale: CGFloat = 1.2
    /// The hit frame: an outline at the lane's left edge, `radiusSmall` corners.
    public static let hitFrame = Color(hex: 0xF6F4EF)
    public static let hitFrameWidth: CGFloat = 54
    public static let hitFrameLine: CGFloat = 2
    /// Direction arrows on a pictogram: `laneArrow` with a thin `ground` outline so
    /// they read where they cross the pink.
    public static let laneArrow = Color(hex: 0xF6F4EF)
    /// Arrow line thickness, as a fraction of the pictogram's width.
    public static let laneArrowLine: CGFloat = 0.05

    // MARK: Results, board and challenge card — layouts decided, sizes placeholder
    // Results: "Your score" label, the score in `displayFont(size: resultsScoreSize)`, one
    //   card with rows Perfect / Good / Miss / Longest combo (rating names in their colours,
    //   counts right-aligned), then two pose figures side by side labelled "Best move" and
    //   "Needs work" (tap to replay), then the primary button "Challenge a friend".
    // Board: one row per person: rank, name, score right-aligned in fixed-width digits.
    //   The player's own row is filled with `boardYouFill` and named "You". No avatars.
    // Challenge card (9:16, the share video's last frame): the take's last camera frame,
    //   frozen, with the pink silhouette still on it, dimmed by `endCardDim`. "Beat 8,420"
    //   across the middle in `displayFont`, `ink`, with the rating word's hard shadow and
    //   tilt. Bottom left "posey" in `displayFont`, `silhouette` pink; bottom right the code.

    public static let boardRowHeight: CGFloat = 56
    public static let boardYouFill = Color(hex: 0xFF4F8B).opacity(0.20)
    /// Best move / Needs work figures on Results.
    public static let moveFigureHeight: CGFloat = 120
    /// Black laid over the frozen frame on the challenge card.
    public static let endCardDim = Color.black.opacity(0.45)
    /// Sizes on a 1080 x 1920 card.
    public static let endCardBeatSize: CGFloat = 132
    public static let endCardCodeSize: CGFloat = 64
    public static let endCardMargin: CGFloat = 72

    // MARK: App icon — decided
    // AppIcon-1024.png beside this file: Posey from the chest up, arms raised, white on
    // solid `silhouette` pink, no lettering. 1024 x 1024, square corners, no transparency.

    // MARK: Wordmark — decided
    // "posey" in lower case, `displayFont`, `ink`, straight (no tilt, no shadow), with the
    // letter o replaced by a solid oval in `silhouette` pink. The oval is the size of the
    // face's own letter o: measure the o's width and the x-height from the font and use
    // those; the fractions below (of the font size) are the fallback, taken from the
    // design page's stand-in face. It sits on the baseline. Set live as text plus a shape,
    // not as an image. Used on the challenge card (bottom left) and at the top of Pick a dance.

    public static let wordmark = "posey"
    public static let wordmarkOWidth: CGFloat = 0.74
    public static let wordmarkOHeight: CGFloat = 0.56
    /// Space either side of the oval, as a fraction of the font size.
    public static let wordmarkOGap: CGFloat = 0.035

    // MARK: Sounds — decided (files in Sounds/ beside this file; original, nothing to license)
    // Percussion with no musical note, so it cannot clash with the song in the video.
    // Mix them UNDER the video's sound at `soundVolume`. A Miss is silent.

    /// Perfect: a clap with a short bright tail. 0.26 s.
    public static let soundPerfect = "perfect.wav"
    /// Good: a soft tick. 0.08 s.
    public static let soundGood = "good.wav"
    /// Every tenth move in a row without a Miss. 0.5 s.
    public static let soundCombo = "combo.wav"
    public static let comboSoundEvery = 10
    /// As each Results row appears. 0.04 s.
    public static let soundCount = "count.wav"
    /// Once, when the Results score lands. 0.66 s.
    public static let soundScore = "score.wav"
    /// Playback volume for all of the above, with the video's sound at 1.
    public static let soundVolume: Float = 0.6

    // MARK: Haptics — decided
    // The phone is propped up during the dance, so there are no haptics there.
    //   Any button ................. UIImpactFeedbackGenerator(style: .light)
    //   Choosing a video ........... UISelectionFeedbackGenerator
    //   Learning the moves done .... UINotificationFeedbackGenerator, .success
    //   During the dance ........... none
    //   Each Results row appears ... UIImpactFeedbackGenerator(style: .soft)
    //   The score lands ............ UIImpactFeedbackGenerator(style: .heavy), then .success
    //   Challenge video saved ...... UINotificationFeedbackGenerator, .success

    // MARK: Shape and spacing — decided (progress height is placeholder)

    /// Cards and thumbnails.
    public static let radius: CGFloat = 20
    /// Small pieces: the hit frame, board rows.
    public static let radiusSmall: CGFloat = 12
    /// Spacing unit. Use multiples: 8, 16, 24, 32.
    public static let unit: CGFloat = 8
    /// Screen side margin.
    public static let margin: CGFloat = 20
    /// The dance progress line's thickness.
    public static let progressHeight: CGFloat = 4

    // MARK: Motion — placeholder (seconds)

    /// Rating word: pops in to `ratingPopScale`, settles to 1, holds, fades.
    public static let ratingPopIn: Double = 0.12
    public static let ratingHold: Double = 0.35
    public static let ratingFadeOut: Double = 0.18
    public static let ratingPopScale: CGFloat = 1.15
    /// Silhouette flash (Perfect, Good) or dim (Miss), there and back.
    public static let silhouetteFlash: Double = 0.30
    /// Buttons and small state changes.
    public static let quick: Double = 0.15
    /// Screen-level changes.
    public static let standard: Double = 0.30
}

private extension Color {
    /// 0xRRGGBB in sRGB.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
