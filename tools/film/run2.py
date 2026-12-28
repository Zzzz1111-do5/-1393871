#!/usr/bin/env python3
"""正片流水线：一个渲染进程按顺序出底图，合成跟在后面（最多两个镜头同时合成），出完一镜压成近无损小段、删中间文件。
FILM=… PY=… python3 run2.py k01 s01 …   （已经有 clip/<镜头>.mp4 的跳过；断了重跑会接着来）"""
import os, subprocess, sys, time, glob, shutil
F = os.environ["FILM"]; PY = os.environ["PY"]; D = os.path.dirname(os.path.abspath(__file__)); TH = os.environ.get("TH", "2")
for d in ("r2", "c2", "clip", "log2"): os.makedirs(f"{F}/{d}", exist_ok=True)
def say(s, err=False): open(f"{F}/log2/{'err' if err else 'done'}.txt", "a").write(s+"\n"); print(s, flush=True)
def need(k): return int(subprocess.run([PY, D+"/shots2.py", "n", k], capture_output=True, text=True).stdout.split()[-1])
def start(k): os.makedirs(f"{F}/r2/{k}", exist_ok=True); os.makedirs(f"{F}/c2/{k}", exist_ok=True); return subprocess.Popen([PY, D+"/fx2.py", k, "--watch", "--th", TH], stdout=open(f"{F}/log2/{k}.c.log", "a"), stderr=subprocess.STDOUT)
def finish(k, p, t0):
    n = len([q for q in glob.glob(f"{F}/c2/{k}/[0-9]*.png") if ".tmp" not in q]); w = need(k); c = f"{F}/clip/{k}.mp4"
    if p.returncode or n != w: say(f"{k} 合成 {n}/{w} 码 {p.returncode}", True); return
    r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "24", "-i", f"{F}/c2/{k}/%04d.png", "-c:v", "libx264", "-preset", "medium", "-crf", "7", "-pix_fmt", "yuv444p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", c+".tmp.mp4"])
    if r.returncode: say(k+" 压片出错", True); return
    os.replace(c+".tmp.mp4", c); shutil.rmtree(f"{F}/r2/{k}", True); shutil.rmtree(f"{F}/c2/{k}", True); say(f"{k} 好了 {n} 帧 {(time.time()-t0)/60:.0f} 分钟")
run = []      # [(镜头, 合成进程, 开始时间)]
def reap(limit):
    """合成完的收尾；还在跑的多于 limit 个就等"""
    while True:
        for q in run[:]:
            if q[1].poll() is not None: run.remove(q); finish(*q)
        if len(run) <= limit: return
        time.sleep(1)
for k in sys.argv[1:]:
    if os.path.exists(f"{F}/clip/{k}.mp4"): continue
    reap(1); t0 = time.time(); d = f"{F}/r2/{k}/done"
    if os.path.exists(d): os.remove(d)
    run.append((k, start(k), t0)); r = subprocess.run([PY, D+"/stage.py", k, "--w", "1920"], stdout=open(f"{F}/log2/{k}.r.log", "a"), stderr=subprocess.STDOUT)
    if r.returncode: say(f"{k} 渲染出错 {r.returncode}", True)
    open(d, "w").write("x")
reap(0); say("这一批完了")
