#!/usr/bin/env python3
"""正片流水线：一个渲染进程按顺序出底图，合成跟在后面（最多 COMPS 个镜头同时合成），出完一镜压成近无损小段、删中间文件。
FILM=… PY=… python3 run2.py k01 s01 …   （已经有 clip/<镜头>.mp4 的跳过；断了重跑会接着来；合成被内存挤掉的自动续上）
队列也可以写在 $FILM/log2/queue.txt 里（一行一个或空格隔开）：跑着的时候改这个文件就能插队"""
import os, subprocess, sys, time, glob, shutil, threading
F = os.environ["FILM"]; PY = os.environ["PY"]; D = os.path.dirname(os.path.abspath(__file__)); TH = os.environ.get("TH", "2"); COMPS = int(os.environ.get("COMPS", "2"))
for d in ("r2", "c2", "clip", "log2"): os.makedirs(f"{F}/{d}", exist_ok=True)
QF = f"{F}/log2/queue.txt"
def say(s, err=False): open(f"{F}/log2/{'err' if err else 'done'}.txt", "a").write(time.strftime("%H:%M ")+s+"\n"); print(s, flush=True)
def need(k): return int(subprocess.run([PY, D+"/shots2.py", "n", k], capture_output=True, text=True).stdout.split()[-1])
def alive(what): return subprocess.run(["pgrep", "-f", what], capture_output=True).returncode == 0
class Wait:
    """接管上一个流水线留下来还在跑的进程"""
    def __init__(s, what): s.w = what; s.returncode = 0
    def poll(s): return None if alive(s.w) else 0
def comp(k): os.makedirs(f"{F}/r2/{k}", exist_ok=True); os.makedirs(f"{F}/c2/{k}", exist_ok=True); return Wait(f"fx2.py {k} ") if alive(f"fx2.py {k} ") else subprocess.Popen([PY, D+"/fx2.py", k, "--watch", "--th", TH], stdout=open(f"{F}/log2/{k}.c.log", "a"), stderr=subprocess.STDOUT, env=dict(os.environ, MALLOC_ARENA_MAX="2"))
def count(k): return len([q for q in glob.glob(f"{F}/c2/{k}/[0-9]*.png") if ".tmp." not in q])
run = []; tries = {}; lock = threading.Lock()      # run：[(镜头, 合成进程, 开始时间)]
def tidy():
    """底图留着（特效要改的时候不用重渲），磁盘紧了再从最早的开始删"""
    for d in sorted(glob.glob(f"{F}/r2/*/kept"), key=os.path.getmtime):
        if shutil.disk_usage(F).free > 9e9: break
        shutil.rmtree(os.path.dirname(d), True)
def finish(k, p, t0):
    """合成进程退了：齐了就压片，不齐就续跑"""
    n, w = count(k), need(k); c = f"{F}/clip/{k}.mp4"
    if n != w:
        tries[k] = tries.get(k, 0)+1; say(f"{k} 合成 {n}/{w}，第 {tries[k]} 次续跑", True)
        if tries[k] < 8: return comp(k)
        return None
    r = subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "24", "-i", f"{F}/c2/{k}/%04d.png", "-c:v", "libx264", "-preset", "medium", "-crf", "7", "-pix_fmt", "yuv444p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", c+".tmp.mp4"])
    if r.returncode: say(k+" 压片出错", True); return None
    os.replace(c+".tmp.mp4", c); shutil.rmtree(f"{F}/c2/{k}", True); open(f"{F}/r2/{k}/kept", "w").write("x"); tidy(); say(f"{k} 好了 {n} 帧 {(time.time()-t0)/60:.0f} 分钟"); return None
def watch():
    """一直看着合成进程（渲染那边在忙的时候也管）"""
    while True:
        for q in run[:]:
            if q[1].poll() is not None:
                p = finish(*q)
                with lock:
                    i = run.index(q)
                    if p is None: run.pop(i)
                    else: run[i] = (q[0], p, q[2])
        time.sleep(1)
def room(limit):
    while len(run) > limit: time.sleep(1)
def render(k):
    if alive(f"stage.py {k} "):
        while alive(f"stage.py {k} "): time.sleep(1)
        return 0
    return subprocess.run([PY, D+"/stage.py", k, "--w", "1920"], stdout=open(f"{F}/log2/{k}.r.log", "a"), stderr=subprocess.STDOUT).returncode
def patch(k):
    """只重出一镜里的几帧，接回原来那段：s13@128-157（后面可以跟 ,变量=值 给合成用）"""
    q, *ev = k.split(","); sh, r = q.split("@"); a, b = map(int, r.split("-")); fl = f"list(range({a},{b+1}))"; s_, c_, o_ = [f"{F}/{d}/{sh}_p" for d in ("r2", "c2", "c2/old")]; env = dict(os.environ, **dict(e.split("=") for e in ev)); t0 = time.time()
    for d in (s_, c_, o_): shutil.rmtree(d, True); os.makedirs(d)
    if subprocess.run([PY, D+"/stage.py", sh, "--w", "1920", "--frames", fl, "--out", s_], stdout=open(f"{F}/log2/{sh}_p.r.log", "a"), stderr=subprocess.STDOUT).returncode: say(k+" 补帧渲染出错", True); return
    subprocess.run([PY, D+"/fx2.py", sh, "--src", s_, "--out", c_, "--frames", fl, "--th", "4"], stdout=open(f"{F}/log2/{sh}_p.c.log", "a"), stderr=subprocess.STDOUT, env=env); c = f"{F}/clip/{sh}.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", c, "-start_number", "0", o_+"/%04d.png"]); n = 0
    for i in range(a, b+1):
        if os.path.exists(f"{c_}/{i:04d}.png"): shutil.copy(f"{c_}/{i:04d}.png", f"{o_}/{i:04d}.png"); n += 1
    if n != b-a+1: say(f"{k} 补帧只有 {n}", True); return
    if not subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "24", "-i", o_+"/%04d.png", "-c:v", "libx264", "-preset", "medium", "-crf", "7", "-pix_fmt", "yuv444p", "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", c+".tmp.mp4"]).returncode: os.replace(c+".tmp.mp4", c); say(f"{k} 补好了 {n} 帧 {(time.time()-t0)/60:.0f} 分钟")
    for d in (s_, c_, o_): shutil.rmtree(d, True)
if len(sys.argv) > 1: open(QF, "w").write("\n".join(sys.argv[1:])+"\n")
threading.Thread(target=watch, daemon=True).start(); seen = {}
while True:
    k = next((k for k in open(QF).read().split() if not os.path.exists(f"{F}/clip/{k}.mp4") and seen.get(k, 0) < 2 and k not in [q[0] for q in run]), None)
    if k is None:
        if run: time.sleep(2); continue
        break
    if "@" in k: seen[k] = 9; room(COMPS-1); patch(k); continue
    room(COMPS-1); t0 = time.time(); d = f"{F}/r2/{k}/done"; whole = os.path.exists(d) and count(k) and not alive(f"stage.py {k} "); seen[k] = seen.get(k, 0)+1; tries.pop(k, None)
    if os.path.exists(d) and not whole: os.remove(d)
    with lock: run.append((k, comp(k), t0))
    if not whole:
        for a in range(4):
            r = render(k)
            if not r: break
            say(f"{k} 渲染出错 {r}，第 {a+1} 次", True); t1 = time.time()
            while time.time()-t1 < 900 and [q for q in run if q[0] != k]: time.sleep(2)      # 多半是内存不够：等别的镜头合成完再来
    open(d, "w").write("x")
room(0); say("这一批完了")
