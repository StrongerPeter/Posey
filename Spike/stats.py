import json, statistics, sys
d = json.load(open(sys.argv[1]))
F = d["frames"]; N = len(F)
names = ["nose","left_eye","right_eye","left_ear","right_ear","neck","left_shoulder","right_shoulder",
         "left_elbow","right_elbow","left_wrist","right_wrist","root","left_hip","right_hip",
         "left_knee","right_knee","left_ankle","right_ankle"]
keys = sorted({k for f in F for k in f["joints"]})
out = []
out.append(f"# Vision spike stats: {d['video']}\n")
out.append(f"{N} frames, {d['width']}x{d['height']} @ {d['fps']} fps. Coordinates: {d['coordinateNote']}\n")
out.append(f"Mask sizes: balanced {d['maskSizeBalanced']}, accurate {d['maskSizeAccurate']} (w,h).\n")
out.append("## Joint confidence\n\n| joint | present | c>0.3 | c>0.6 | median c | longest lost run (c<=0.3) |\n|---|---|---|---|---|---|")
def c(f, k): j = f["joints"].get(k); return j["c"] if j else 0.0
runs = {}
for k in keys:
    cs = [c(f, k) for f in F]
    present = sum(1 for f in F if k in f["joints"] and f["joints"][k]["c"] > 0) / N
    best = cur = 0; start = bs = 0
    for i, v in enumerate(cs):
        if v <= 0.3:
            if cur == 0: start = i
            cur += 1
            if cur > best: best, bs = cur, start
        else: cur = 0
    runs[k] = (best, bs)
    out.append(f"| {k} | {present:.0%} | {sum(v>0.3 for v in cs)/N:.0%} | {sum(v>0.6 for v in cs)/N:.0%} | {statistics.median(cs):.2f} | {best} frames ({best/30:.2f}s) from frame {bs} ({bs/30:.2f}s)" + " |")
out.append("\n## Lost runs for arms (all runs >= 3 frames, c<=0.3)\n")
for k in ["leftElbow","rightElbow","leftWrist","rightWrist"]:
    if k not in keys: continue
    cs = [c(f, k) for f in F]; rs = []; cur = 0
    for i, v in enumerate(cs + [1]):
        if v <= 0.3: cur += 1
        else:
            if cur >= 3: rs.append(f"{i-cur}-{i-1}")
            cur = 0
    out.append(f"- {k}: {sum(v<=0.3 for v in cs)} lost frames; runs: {', '.join(rs) or 'none'}")
out.append("\n## Timing on this Mac (M5 Pro, ms per frame)\n")
for k, lab in [("poseMs","pose"),("segBalancedMs","segmentation .balanced"),("segAccurateMs","segmentation .accurate")]:
    v = [f[k] for f in F]; v2 = v[5:]
    out.append(f"- {lab}: mean {statistics.mean(v2):.1f}, median {statistics.median(v2):.1f}, max {max(v2):.1f} (first frame {v[0]:.0f}, excluded with the first 5)")
out.append("\n## Bodies detected\n")
zero = [f["i"] for f in F if f["bodies"] == 0]; many = [f["i"] for f in F if f["bodies"] > 1]
out.append(f"- zero bodies: {len(zero)} frames {zero[:40]}")
out.append(f"- more than one: {len(many)} frames {many[:40]}")
out.append("\n## Mask stability (mask at 1/4 res, threshold 0.5)\n")
for q in ["Balanced","Accurate"]:
    a = [f["maskArea"+q] for f in F]; iou = [f["maskIoUPrev"+q] for f in F[1:]]
    low = sorted(range(1, N), key=lambda i: F[i]["maskIoUPrev"+q])[:5]
    out.append(f"- {q.lower()}: area mean {statistics.mean(a):.1%} (min {min(a):.1%}, max {max(a):.1%}); frame-to-frame IoU mean {statistics.mean(iou):.3f}, min {min(iou):.3f}; worst frames {[(i, round(F[i]['maskIoUPrev'+q],3)) for i in low]}")
open(sys.argv[2], "w").write("\n".join(out) + "\n")
print("\n".join(out))
