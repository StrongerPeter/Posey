import subprocess, os, json, sys
SCORE=sys.argv[1] if len(sys.argv)>1 else "score-sim.mov"
SCORE_SS=float(sys.argv[2]) if len(sys.argv)>2 else 5.8
NAME=sys.argv[3] if len(sys.argv)>3 else "posey-demo-FINAL-v6.mp4"
C=os.path.dirname(os.path.abspath(__file__)); os.chdir(C)
H=os.path.expanduser("~")
T4=H+"/Downloads/Posey takes/posey-take-80CDC10D-83C6-4B21-8CDB-C3BA76E1F275.mp4"
TT=H+"/Downloads/ScreenRecording_11-28-2026 15-06-03_1.MP4"
SK=H+"/Developer/Codex/posey/Spike/out-davfa3/frames_overlay/%04d.jpg"
MUSIC=H+"/Downloads/CA7RIEL-Paco-Amoroso-SnapYT.App.mp4"
SND=H+"/Developer/Codex/posey/Posey/Resources/Sounds/"
OUT=H+"/Downloads/Posey takes/"+NAME
enc=["-c:v","libx264","-preset","veryfast","-crf","18","-c:a","aac","-ar","48000","-ac","2"]
files=[]; starts=[]; clock=[0.0]
def seg(inp,ss,t,pre=None):
    out="v16/s%02d.mp4"%(len(files)+1); files.append(out); starts.append(clock[0]); clock[0]+=t
    fc=("[0:v]scale=-2:1620,crop=746:1620,setsar=1,fps=30,format=yuv420p[s];[s][2:v]alphamerge[scr];"
        "[3:v]format=yuv420p[b];[b][4:v]alphamerge[body];[body][scr]overlay=18:18:shortest=1[ph];"
        "[1:v][ph]overlay=x=(W-w)/2:y=236:shortest=1,format=yuv420p[o]")
    cmd=["ffmpeg","-v","error","-y"]+(pre or ["-ss",str(ss),"-t",str(t)])+["-i",inp,
         "-f","lavfi","-i","color=c=0x0E0D12:s=1080x1920:r=30","-loop","1","-i","v8/mscreen.png",
         "-f","lavfi","-i","color=c=0x2A2833:s=782x1656:r=30","-loop","1","-i","v8/mbody.png",
         "-f","lavfi","-i","anullsrc=r=48000:cl=stereo","-filter_complex",fc,"-map","[o]","-map","5:a","-t",str(t)]+enc+[out]
    subprocess.run(cmd,check=True)
sec=[]                                   # start time of each voiceover section
sec.append(clock[0]); seg(TT,0,5.3); seg("pick-sim.mov",5.6,4.3)                       # A
sec.append(clock[0]); seg(T4,0.2,3.0); seg(T4,8.6,4.3)                                 # B
sec.append(clock[0]); seg(SCORE,SCORE_SS,3.6)                                     # C
sec.append(clock[0]); seg(SK,0,8.7,pre=["-framerate","30","-start_number","30"])       # D
sec.append(clock[0]); seg("peter-sim.mov",17.3,3.8); seg("end-sim.mov",11.2,6.0)  # E
sec.append(clock[0]); seg("peter-sim.mov",18.5,2.5); pay=clock[0]; seg("peter-sim.mov",21.0,11.5) # F
sec.append(clock[0]); files.append("endcard.mp4"); starts.append(clock[0]); clock[0]+=3.0                  # G
total=clock[0]-0.1
open("list16.txt","w").write("".join("file '%s'\n"%f for f in files))
subprocess.run(["ffmpeg","-v","error","-y","-f","concat","-safe","0","-i","list16.txt"]+enc+["v16/joined.mp4"],check=True)
# voiceover placement and exact word captions
lead=[0.2,0.35,0.3,0.35,0.35,0.3,0.45]
vo_at=[sec[i]+lead[i] for i in range(7)]
vo_at.append(vo_at[5]+7.75+0.6)   # the extra line, in the gap while the purchase plays
def ts(x): return "%d:%02d:%05.2f"%(int(x//3600),int(x%3600//60),x%60)
ass="""[Script Info]
ScriptType: v4.00+
PlayResX: 1080
PlayResY: 1920
WrapStyle: 2

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Cap,Arial Black,84,&H00EFF4F6,&H008B4FFF,&H00120D0E,&H00120D0E,0,0,0,0,100,100,-1,0,1,5,5,8,40,40,62,1
Style: End,Arial Black,72,&H00120D0E,&H00120D0E,&H00120D0E,&H00000000,0,0,0,0,100,100,-1,0,1,0,0,2,30,30,96,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
"""
for i in range(8):
    a=json.load(open("tts2/s%d.json"%i)); words=[]; cur=""; st=None
    for ch,s,e in zip(a["chars"],a["start"],a["end"]):
        if ch==" ":
            if cur: words.append((cur,st,en)); cur=""; st=None
        else:
            if st is None: st=s
            cur+=ch; en=e
    if cur: words.append((cur,st,en))
    if i==6:   # the end card line sits on the pink card, in dark type, at the bottom
        continue
    lines=[]; line=[]
    for n,w in enumerate(words):
        line.append(w); text=" ".join(x[0] for x in line); nxt=words[n+1][0] if n+1<len(words) else ""
        if w[0][-1] in ".?!," or len(line)>=3 or len(text)+1+len(nxt)>16: lines.append(line); line=[]
    if line: lines.append(line)
    for li,line in enumerate(lines):
        start=vo_at[i]+max(0,line[0][1]-0.08)
        end=vo_at[i]+((lines[li+1][0][1]-0.08) if li+1<len(lines) else line[-1][2]+0.5)
        t=start-vo_at[i]; txt="{\\fad(60,0)\\fscx82\\fscy82\\t(0,120,\\fscx104\\fscy104)\\t(120,200,\\fscx100\\fscy100)}"
        for w,s,e in line:
            if s-t>0.01: txt+="{\\k%d}"%round((s-t)*100)
            txt+="{\\k%d}%s "%(max(1,round((e-s)*100)),w); t=e
        ass+="Dialogue: 0,%s,%s,Cap,,0,0,0,,%s\n"%(ts(start),ts(end),txt.strip())
def chip(text,colour,cx,cy,rot,t0,t1):
    w=int(len(text)*29+70); h=88; r=h//2; x=cx-w//2; y=cy-h//2
    pill="m %d 0 l %d 0 b %d 0 %d %d %d %d l %d %d b 0 %d 0 0 %d 0"%(r,w-r,w,w,h,w-r,h,r,h,h,r)
    out=""
    for dx,dy,col in ((8,8,"&H120D0E&"),(0,0,colour)):
        out+="Dialogue: 2,%s,%s,Chip,,0,0,0,,{\\an7\\fad(90,140)\\move(%d,%d,%d,%d,0,180)\\org(%d,%d)\\frz%d\\1c%s\\bord0\\shad0\\p1}%s{\\p0}\n"%(ts(t0),ts(t1),x+dx,y+dy+26,x+dx,y+dy,cx,cy,rot,col,pill)
    out+="Dialogue: 3,%s,%s,Chip,,0,0,0,,{\\an5\\fad(90,140)\\move(%d,%d,%d,%d,0,180)\\org(%d,%d)\\frz%d\\1c&H120D0E&\\bord0\\shad0}%s\n"%(ts(t0),ts(t1),cx,cy+26,cx,cy,cx,cy,rot,text)
    return out
ass=ass.replace("\n[Events]","Style: Chip,Arial Black,46,&H00120D0E,&H00120D0E,&H00120D0E,&H00000000,0,0,0,0,100,100,0,0,1,0,0,5,0,0,0,1\n\n[Events]")
ass+=chip("On device","&HA6E62E&",740,470,5,sec[3]+1.6,sec[3]+7.6)
ass+=chip("Scan to challenge","&H3DC5FF&",560,1330,-5,sec[4]+1.0,sec[4]+3.6)
ass+=chip("Pro removes it","&H8B4FFF&",350,520,-6,pay+3.0,pay+8.0)
open("captions16.ass","w").write(ass)
cuts=[sec[1],sec[2],sec[3],sec[4],starts[7],sec[5],sec[6]]
fc="[1:v]format=rgba,split=%d%s;"%(len(cuts),"".join("[p%d]"%i for i in range(len(cuts)))); last="[0:v]"
for i,c in enumerate(cuts):
    fc+="%s[p%d]overlay=x=0:y='1920-(t-%.3f)/0.5*4520':enable='between(t,%.3f,%.3f)'[w%d];"%(last,i,c-0.25,c-0.25,c+0.25,i); last="[w%d]"%i
fc+="%sass=captions16.ass[vout];"%last
drop=40.0-sec[1]                                            # the song's drop lands as the dance starts
slam1=sec[2]+0.8; slam2=pay+8.7
vo_in="".join("[%d:a]aresample=48000,adelay=%d|%d[v%d];"%(6+i,vo_at[i]*1000,vo_at[i]*1000,i) for i in range(8))
fc+=vo_in+"".join("[v%d]"%i for i in range(8))+"amix=inputs=8:duration=longest:normalize=0,loudnorm=I=-14:TP=-1.5:LRA=9,aresample=48000,apad,atrim=duration=%.2f,asplit=2[vo1][vo2];"%total
fc+=("[2:a]atrim=start=%.2f:duration=%.2f,asetpts=PTS-STARTPTS,afade=t=in:d=0.4,afade=t=out:st=%.2f:d=0.5,volume=0.5,aresample=48000[m];"
     "[m][vo2]sidechaincompress=threshold=0.02:ratio=10:attack=15:release=450[md];"
     "[4:a]adelay=%d|%d,volume=0.55[s1];[5:a]adelay=%d|%d,volume=0.5[s2];"
     "[md][vo1][s1][s2]amix=inputs=4:duration=first:normalize=0,alimiter=limit=0.95[a]")%(drop,total,total-0.5,slam1*1000,slam1*1000,slam2*1000,slam2*1000)
cmd=["ffmpeg","-v","error","-y","-i","v16/joined.mp4","-loop","1","-framerate","30","-i","wipe.png","-i",MUSIC,
     "-f","lavfi","-i","anullsrc=r=48000:cl=stereo","-i",SND+"slam.m4a","-i",SND+"slam.m4a"]
for i in range(8): cmd+=["-i","tts2/s%d.mp3"%i]
cmd+=["-filter_complex",fc,"-map","[vout]","-map","[a]","-t","%.2f"%total,"-c:v","libx264","-preset","fast","-crf","18","-pix_fmt","yuv420p","-c:a","aac","-b:a","192k","-ar","48000",OUT]
subprocess.run(cmd,check=True)
print("sections",["%.1f"%s for s in sec],"total %.1f"%total); print(OUT)
