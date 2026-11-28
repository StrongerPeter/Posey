import json, pathlib, ssl, sys, urllib.request, urllib.error, base64, os
ENV=pathlib.Path.home()/"Developer/Codex/stronger-coach-sounds/.env.local"
TLS=ssl.create_default_context(cafile="/etc/ssl/cert.pem")
OUT=pathlib.Path(__file__).resolve().parent/"tts"
SECTIONS=[
 "Every day, millions of dance videos are uploaded to TikTok. Posey turns them into a game. Save the latest trending dance, and drop it into the app.",
 "Step in frame, follow the silhouette, and hit the moves. Posey scores you like you're playing Just Dance.",
 "Hit every move, and see if you can beat your friends.",
 "Apple's Vision framework scores your dancing thirty times a second, all on device. Nothing is uploaded, so there's zero LLM cost.",
 "Posey is inherently viral. Every dance ends in a video you can share on TikTok, and a deep link lets your friends compete to beat you in the same dance.",
 "Sharing is free with the silhouette on, which builds in k-factor with Gen Z. Posey Pro removes it, so you look like you nailed the trend.",
 "Download Posey.",
]
def key():
    for line in ENV.read_text().splitlines():
        if line.startswith("ELEVENLABS_API_KEY="): return line.split("=",1)[1].strip().strip('"').strip("'")
    sys.exit("no key")
def call(path, k, body=None):
    h={"xi-api-key":k,"User-Agent":"voiceover/1.0"}; data=None
    if body is not None: h["Content-Type"]="application/json"; data=json.dumps(body).encode()
    return urllib.request.urlopen(urllib.request.Request("https://api.elevenlabs.io"+path,data=data,headers=h),timeout=120,context=TLS)
k=key()
voices=json.load(call("/v1/voices",k))["voices"]
names={v["name"].split(" ")[0]:v for v in voices}
print("voices:", ", ".join(sorted("%s(%s)"%(v["name"].split(" - ")[0], (v.get("labels") or {}).get("accent","?")) for v in voices))[:900])
want=sys.argv[1] if len(sys.argv)>1 else None
pick=None
for n in ([want] if want else [])+["George","Daniel","Will","Liam","Brian","Charlie"]:
    if n in names: pick=names[n]; break
pick=pick or voices[0]
print("using:", pick["name"])
EXTRA={6:"Download Posey, and nail the trend.",7:"Every free share is an advert. Every Pro share is a subscription."}
for i,text in EXTRA.items():
    try:
        r=json.load(call("/v1/text-to-speech/%s/with-timestamps?output_format=mp3_44100_128"%pick["voice_id"],k,
            {"text":text,"model_id":"eleven_multilingual_v2","voice_settings":{"stability":0.42,"similarity_boost":0.75,"style":0.25,"speed":1.1}}))
    except urllib.error.HTTPError as e:
        print("FAILED",i,e.code,e.read()[:300].decode("utf-8","replace")); sys.exit(1)
    (OUT/("s%d.mp3"%i)).write_bytes(base64.b64decode(r["audio_base64"]))
    al=r["alignment"]; json.dump({"text":text,"chars":al["characters"],"start":al["character_start_times_seconds"],"end":al["character_end_times_seconds"]},open(OUT/("s%d.json"%i),"w"))
    print("ok",i,"%.2fs"%al["character_end_times_seconds"][-1])
