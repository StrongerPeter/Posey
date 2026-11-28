import subprocess, re, sys, os
VO=sys.argv[1]; OUT=sys.argv[2]
SCRIPT=["Every day millions of dance videos are uploaded to TikTok.","Posey turns all those into a game.",
"Save the latest trending dance, and drop it into the app.","Step in frame, follow the silhouette, and hit the moves.",
"Posey scores you like you're playing Just Dance.","Hit every move, and see if you can beat your friends.",
"Apple's Vision framework scores your dancing thirty times a second, all on device.","Nothing is uploaded, so there's zero LLM costs.",
"Posey is inherently viral.","Every dance ends in a video you can share on TikTok.",
"Share it with your friends, and a deep link lets them compete to beat you in the same dance.",
"Sharing to socials is free if you keep the silhouette on, building in k-factor in the Gen Z target market.",
"Posey Pro removes the silhouette, so you can look like you nailed the trend."]
err=subprocess.run(["ffmpeg","-hide_banner","-i",VO,"-af","highpass=f=90,silencedetect=noise=-27dB:d=0.22","-f","null","-"],capture_output=True,text=True).stderr
dur=float(subprocess.check_output(["ffprobe","-v","error","-show_entries","format=duration","-of","csv=p=0",VO]))
sil=[(float(a),float(b)) for a,b in zip(re.findall(r"silence_start: ([0-9.]+)",err),re.findall(r"silence_end: ([0-9.]+)",err))]
speech=[]; t=0.0
for a,b in sil:
    if a-t>0.05: speech.append((t,a))
    t=b
if dur-t>0.05: speech.append((t,dur))
def weight(w):
    n=len(re.findall(r"[aeiouy]+",w.lower())) or 1
    return n+0.6+(0.8 if w[-1] in ".,?!" else 0)
words=[(w,weight(w),si) for si,s in enumerate(SCRIPT) for w in s.split()]
W=sum(w[1] for w in words); T=sum(b-a for a,b in speech)
def real(x):   # position in concatenated speech time -> real time
    for a,b in speech:
        if x<=b-a: return a+x
        x-=b-a
    return speech[-1][1]
# first pass: proportional; then snap sentence starts to the nearest real pause
cum=0; est=[]
for w,wt,si in words: est.append(cum/W*T); cum+=wt
starts_idx=[i for i in range(len(words)) if i==0 or words[i][2]!=words[i-1][2]]
gap_ends=[b for a,b in sil if b-a>=0.38 and b<dur-0.3]
anchors=[]
for i in starts_idx:
    r=real(est[i]); cand=[g for g in gap_ends if abs(g-r)<1.6]
    anchors.append(min(cand,key=lambda g:abs(g-r)) if cand else r)
anchors[0]=speech[0][0]
for k in range(1,len(anchors)):
    if anchors[k]<=anchors[k-1]+0.6: anchors[k]=anchors[k-1]+0.6
times=[]
for k,i in enumerate(starts_idx):
    j=starts_idx[k+1] if k+1<len(starts_idx) else len(words)
    a=anchors[k]; b=(anchors[k+1] if k+1<len(anchors) else speech[-1][1])
    # speech time available inside [a,b]
    segs=[(max(a,s),min(b,e)) for s,e in speech if min(b,e)-max(a,s)>0.02]
    tot=sum(e-s for s,e in segs) or (b-a); ws=sum(words[n][1] for n in range(i,j)); c=0
    def at(x):
        for s,e in segs:
            if x<=e-s: return s+x
            x-=e-s
        return segs[-1][1] if segs else b
    for n in range(i,j):
        st=at(c/ws*tot); c+=words[n][1]; en=at(c/ws*tot); times.append((words[n][0],st,max(en,st+0.08)))
# group into caption lines of up to ~26 characters, breaking at sentence ends
lines=[]; cur=[]
for n,(w,st,en) in enumerate(times):
    cur.append((w,st,en)); text=" ".join(x[0] for x in cur)
    nxt=times[n+1][0] if n+1<len(times) else ""
    if w[-1] in ".?!" or len(text)+1+len(nxt)>26 or (w[-1]=="," and len(text)>14): lines.append(cur); cur=[]
if cur: lines.append(cur)
def ts(x): h=int(x//3600); m=int(x%3600//60); s=x%60; return "%d:%02d:%05.2f"%(h,m,s)
ass="""[Script Info]
ScriptType: v4.00+
PlayResX: 1080
PlayResY: 1920
WrapStyle: 2

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Cap,Arial Black,54,&H008B4FFF,&H00EFF4F6,&H00120D0E,&H00000000,0,0,0,0,100,100,0,0,1,0,0,8,30,30,84,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
for li,line in enumerate(lines):
    start=max(0,line[0][1]-0.12); end=(lines[li+1][0][1]-0.12) if li+1<len(lines) else line[-1][2]+0.6
    end=min(end,line[-1][2]+1.2); t=start; txt=""
    for w,st,en in line:
        lead=max(0,st-t); 
        if lead>0.01: txt+="{\\k%d}"%round(lead*100)
        txt+="{\\k%d}%s "%(max(1,round((en-st)*100)),w); t=en
    ass+="Dialogue: 0,%s,%s,Cap,,0,0,0,,%s\n"%(ts(start),ts(end),txt.strip())
open(OUT,"w").write(ass)
print(len(times),"words,",len(lines),"caption lines; speech %.1f s of %.1f"%(T,dur))
for k,i in enumerate(starts_idx): print("%5.1f  %s"%(anchors[k],SCRIPT[k][:48]))
