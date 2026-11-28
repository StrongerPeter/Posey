#!/usr/bin/env python3
"""Generate Posey's sound effects with the ElevenLabs sound-generation API.
Reads ELEVENLABS_API_KEY from ~/Developer/Codex/stronger-coach-sounds/.env.local. Never prints the key."""
import json, pathlib, ssl, sys, urllib.request, urllib.error

ENV = pathlib.Path.home() / "Developer/Codex/stronger-coach-sounds/.env.local"
OUT = pathlib.Path(__file__).resolve().parent.parent / "build" / "sounds-raw"
TLS = ssl.create_default_context(cafile="/etc/ssl/cert.pem")
STYLE = " Clean, modern arcade rhythm game sound effect, no voice, no music bed, dry, close, no reverb tail."
SOUNDS = {
    "perfect": (0.6, "A bright, glassy two-note chime rising a fifth, sparkling and satisfying, very short."),
    "good": (0.5, "A single soft warm marimba blip, pleasant and short."),
    "miss": (0.5, "A soft muted low thud, like a felt mallet on a dull drum, gentle, not harsh."),
    "combo4": (0.9, "A quick rising three-note sparkle arpeggio with a small shimmer, playful reward."),
    "combo8": (1.1, "A rising five-note crystal arpeggio with a bright shimmer burst at the top, bigger reward."),
    "combo12": (1.4, "A fast rising glittering arpeggio ending in a big bright shimmering burst and a punchy sub hit, jackpot reward."),
    "roll": (1.8, "A fast ticking score counter that accelerates and rises in pitch into a riser, building tension, ends abruptly."),
    "slam": (1.2, "A heavy punchy impact hit with a deep sub thump and a bright metallic shimmer on top, a score landing."),
    "rank": (0.5, "A short quick upward whoosh with a soft pop at the end, one step up a leaderboard."),
    "top": (1.8, "A triumphant short bright fanfare sting with sparkles and a shimmering burst, winner."),
    "count": (0.5, "A single clean short electronic countdown beep, mid pitch."),
    "go": (0.7, "A single clean bright electronic start beep, higher pitch and longer, energetic."),
}

def key():
    for line in ENV.read_text().splitlines():
        if line.startswith("ELEVENLABS_API_KEY="):
            return line.split("=", 1)[1].strip().strip('"').strip("'")
    sys.exit("no key")

def main():
    k = key()
    OUT.mkdir(parents=True, exist_ok=True)
    only = set(sys.argv[1:])
    for name, (seconds, prompt) in SOUNDS.items():
        if only and name not in only:
            continue
        body = json.dumps({"text": prompt + STYLE, "duration_seconds": seconds, "prompt_influence": 0.6}).encode()
        req = urllib.request.Request("https://api.elevenlabs.io/v1/sound-generation?output_format=mp3_44100_128", data=body,
                                     headers={"xi-api-key": k, "Content-Type": "application/json", "User-Agent": "sound-effects/1.0"})
        try:
            with urllib.request.urlopen(req, timeout=120, context=TLS) as r:
                (OUT / f"{name}.mp3").write_bytes(r.read())
            print("ok", name)
        except urllib.error.HTTPError as e:
            print("FAILED", name, e.code, e.read()[:300].decode("utf-8", "replace"))

main()
