import subprocess, os, sys
C=os.path.dirname(os.path.abspath(__file__)); os.chdir(C)
H=os.path.expanduser("~")
T4=H+"/Downloads/Posey takes/posey-take-80CDC10D-83C6-4B21-8CDB-C3BA76E1F275.mp4"
TT=H+"/Downloads/ScreenRecording_11-28-2026 15-06-03_1.MP4"
SK=H+"/Developer/Codex/posey/Spike/out-davfa3/frames_overlay/%04d.jpg"
MUSIC=H+"/Downloads/CA7RIEL-Paco-Amoroso-SnapYT.App.mp4"
VO=H+"/Downloads/Golden Eggplant 3.m4a"
SND=H+"/Developer/Codex/posey/Posey/Resources/Sounds/"
F="/System/Library/Fonts/Supplemental/Arial Black.ttf"
OUT=H+"/Downloads/Posey takes/posey-demo-FINAL-v3.mp4"
SCORE=sys.argv[1] if len(sys.argv)>1 else None      # optional simulator recording of the new score page
SCORE_SS=float(sys.argv[2]) if len(sys.argv)>2 else 0
caps={"c1":"Any TikTok dance.","c1b":"Now it's a game.","c2":"Follow the silhouette.","c3":"Beat your friends.","c4":"On-device Vision.",
      "c5":"Share your take.","c6":"Friends play back.","c7":"Free with the silhouette.","c8":"Pro removes it."}
for k,v in caps.items(): open("v8/%s.txt"%k,"w").write(v)
enc=["-c:v","libx264","-preset","veryfast","-crf","18","-c:a","aac","-ar","48000","-ac","2"]
files=[]; starts=[]; clock=[0.0]
def seg(inp,ss,t,cap,pre=None):
    out="v8/s%02d.mp4"%(len(files)+1); files.append(out); starts.append(clock[0]); clock[0]+=t
    fc=("[0:v]scale=-2:1620,crop=746:1620,setsar=1,fps=30,format=yuv420p[s];[s][2:v]alphamerge[scr];"
        "[3:v]format=yuv420p[b];[b][4:v]alphamerge[body];[body][scr]overlay=18:18:shortest=1[ph];"
        "[1:v][ph]overlay=x=(W-w)/2:y=236:shortest=1,"
        "drawtext=fontfile='%s':textfile=v8/%s.txt:x=(w-text_w)/2:y=118-text_h/2:fontsize=62:fontcolor=0xF6F4EF,format=yuv420p[o]")%(F,cap)
    cmd=["ffmpeg","-v","error","-y"]+(pre or ["-ss",str(ss),"-t",str(t)])+["-i",inp,
         "-f","lavfi","-i","color=c=0x0E0D12:s=1080x1920:r=30","-loop","1","-i","v8/mscreen.png",
         "-f","lavfi","-i","color=c=0x2A2833:s=782x1656:r=30","-loop","1","-i","v8/mbody.png",
         "-f","lavfi","-i","anullsrc=r=48000:cl=stereo","-filter_complex",fc,"-map","[o]","-map","5:a","-t",str(t)]+enc+[out]
    subprocess.run(cmd,check=True)
seg(TT,0,5.8,"c1"); seg("pick-sim.mov",5.6,4.9,"c1b")
seg(T4,0.2,3.0,"c2"); seg(T4,8.6,4.3,"c2")
if SCORE: seg(SCORE,SCORE_SS,3.5,"c3")
else: seg(T4,17.2,3.5,"c3")
seg(SK,0,8.7,"c4",pre=["-framerate","30","-start_number","30"])
seg("paywall3-sim.mov",17.2,3.8,"c5"); seg(T4,25.4,1.6,"c5"); seg("end-sim.mov",11.7,5.0,"c6")
seg("paywall3-sim.mov",18.5,2.5,"c7"); seg("paywall3-sim.mov",21.0,11.5,"c8")
files.append("endcard.mp4"); starts.append(clock[0]); clock[0]+=3.0
total=clock[0]
open("list8.txt","w").write("".join("file '%s'\n"%f for f in files))
subprocess.run(["ffmpeg","-v","error","-y","-f","concat","-safe","0","-i","list8.txt"]+enc+["v8/joined.mp4"],check=True)
# Pink wipes at the section changes.
cuts=[starts[2],starts[4],starts[5],starts[6],starts[8],starts[9],starts[11]]
fc="[1:v]split=%d%s;"%(len(cuts),"".join("[p%d]"%i for i in range(len(cuts))))
last="[0:v]"
for i,c in enumerate(cuts):
    fc+="%s[p%d]overlay=x=0:y='H-(t-%.3f)/0.4*2*H':enable='between(t,%.3f,%.3f)'[w%d];"%(last,i,c-0.2,c-0.2,c+0.2,i); last="[w%d]"%i
slam1=starts[4]+0.8; slam2=starts[10]+8.7
fc+=("[2:a]atrim=start=29.3:duration=%.2f,asetpts=PTS-STARTPTS,afade=t=in:d=0.4,afade=t=out:st=%.2f:d=2.2,volume=0.5,aresample=48000[m];"
     "[3:a]highpass=f=80,afftdn=nr=10,acompressor=threshold=-20dB:ratio=3:attack=10:release=150:makeup=2,"
     "equalizer=f=3200:t=q:w=1.2:g=2.5,loudnorm=I=-14:TP=-1.5:LRA=9,aresample=48000,asplit=2[vo1][vo2];"
     "[m][vo2]sidechaincompress=threshold=0.02:ratio=10:attack=15:release=450[md];"
     "[4:a]adelay=%d|%d,volume=0.55[s1];[5:a]adelay=%d|%d,volume=0.5[s2];"
     "[md][vo1][s1][s2]amix=inputs=4:duration=first:normalize=0,alimiter=limit=0.95[a]")%(total,total-2.2,slam1*1000,slam1*1000,slam2*1000,slam2*1000)
subprocess.run(["ffmpeg","-v","error","-y","-i","v8/joined.mp4","-f","lavfi","-i","color=c=0xFF4F8B:s=1080x1920:r=30",
    "-i",MUSIC,"-i",VO,"-i",SND+"slam.m4a","-i",SND+"slam.m4a","-filter_complex",fc,"-map",last,"-map","[a]","-t","%.2f"%total,
    "-c:v","libx264","-preset","fast","-crf","18","-pix_fmt","yuv420p","-c:a","aac","-b:a","192k","-ar","48000",OUT],check=True)
print("cuts",["%.1f"%c for c in cuts],"total %.1f"%total); print(OUT)
