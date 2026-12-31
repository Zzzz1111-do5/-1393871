"""配乐用的乐器：真弦乐、真铜管 + 合成的低频、冲击"""
import sys; from snd import *
BT = 2/3; B = lambda b: b*BT; R = np.random.RandomState(1)
D1, A1, D2, A2, D3 = 26, 33, 38, 45, 50
# ---------------------------------------------------------------- 乐器
def marc(k, m, d=0.17, n=3, seed=0, bright=1.0):
    """一组人短促地拉同一个音：几层叠起来，起音差几毫秒、音高差几分"""
    r = np.random.RandomState(seed+m*7); o = np.zeros((2, int((d+0.14)*SR)), np.float32)
    for i in range(n): x = note(k, m, d+0.10, r.uniform(-9, 9), alt=i % 3); x = env(x, [(0, 0), (0.004, 1), (d*0.55, 0.85), (d, 0.32), (d+0.10, 0)]); j = int(r.uniform(0, 0.014)*SR); x = pan(x, r.uniform(-0.5, 0.5), 0.8); o[:, j:j+x.shape[1]] += x[:, :o.shape[1]-j]
    return flt(o/n**0.7, None, 5200*bright)
def sus(k, ms, d, a=0.4, rl=0.8, n=2, lp=(1200, 1200), seed=0):
    """长音：几个声部一起；lp 从暗到亮"""
    r = np.random.RandomState(seed+3); o = np.zeros((2, int((d+rl)*SR)), np.float32)
    for m in ms:
        for i in range(n): x = note(k, m, d+rl, r.uniform(-7, 7), alt=i % 2); o[:, :x.shape[1]] += pan(x, r.uniform(-0.55, 0.55), 0.8)
    a_, b_ = flt(o, None, lp[0]), flt(o, None, lp[1]); f = np.clip(np.arange(o.shape[1])/SR/max(d, .01), 0, 1)**1.6; o = a_*(1-f)+b_*f; return env(o/(len(ms)*n)**0.6, [(0, 0), (a, 1), (d, 1), (d+rl, 0)])
def saw(f, d, n=7, det=0.012, seed=0):
    t = T(d); r = np.random.RandomState(seed); o = np.zeros((2, len(t)), np.float32)
    for i in range(n): q = f*(1+det*(i/(n-1)*2-1)); ph = (q*t+r.rand()) % 1; k = np.arange(1, 2); w = 2*ph-1; o += np.stack([w*math.cos((i/(n-1))*math.pi/2), w*math.sin((i/(n-1))*math.pi/2)]).astype(np.float32)
    return o/n**0.5
def sweep(x, pts, q=2):
    """滤波器跟着时间开合（分段近似）"""
    L = [90, 180, 360, 700, 1400, 2800, 5600, 11000]; Y = [flt(x, None, l, q) for l in L]; t = np.arange(x.shape[1])/SR; f = np.interp(t, [p[0] for p in pts], np.log2([p[1] for p in pts])); g = np.clip((f-math.log2(L[0]))/(math.log2(L[-1])-math.log2(L[0]))*(len(L)-1), 0, len(L)-1.001); i = g.astype(int); w = (g-i).astype(np.float32); Y = np.stack(Y); j = np.arange(x.shape[1]); return Y[i, :, j].T*(1-w)+Y[i+1, :, j].T*w
def sub(f0, f1, d, tau, gl=0.12): t = T(d); f = f1+(f0-f1)*np.exp(-t/gl); return st(fade(sat(np.sin(2*math.pi*np.cumsum(f)/SR)*np.exp(-t/tau), 1.6), 0.002, 0.2))
def braam(ms, d=1.9, g=1.0, bend=-0.5, seed=0):
    """预告片那种铜管轰鸣：真长号大号 + 锯齿波，过载，往下塌一点"""
    r = np.random.RandomState(seed); n = int((d+1.4)*SR); o = np.zeros((2, n), np.float32)
    for m in ms:
        for k in ("tuba", "btbn", "tbn"):
            H = have(k)
            if not H[0]-3 <= m <= H[-1]+3: continue
            for i in range(2): x = note(k, m, d+1.2, r.uniform(-14, 14), alt=i); o[:, :x.shape[1]] += pan(x, r.uniform(-0.7, 0.7), 0.7)*0.8
        s = saw(440*2**((m-69)/12), d+1.3, 7, 0.011, seed+m); o[:, :s.shape[1]] += s*0.55
    t = np.arange(n)/SR; o = sat(o*0.42, 2.6); o = sweep(o, [(0, 260), (0.07, 5200), (0.5, 2600), (d, 900), (d+1.3, 220)]); o = peq(peq(o, 190, 3), 900, 3.5, 1.2); w = np.interp(t, [0, d*0.7, d+1.3], [0, 0, bend/12]); i = np.cumsum(2**w); o = o[:, np.minimum(i.astype(int), n-1)]; o = env(o, [(0, 0), (0.018, 1), (0.25, 0.86), (d, 0.62), (d+1.35, 0)])
    low = sub(440*2**((min(ms)-69)/12)*1.6, 440*2**((min(ms)-69)/12), d+1.2, d*0.75, 0.05); return add(o*0.9, low*0.75)*g
def drum(f=64, d=1.1, tau=0.30, slap=0.5, seed=0, n=5):
    """一排大鼓一起砸：每面鼓音高、时间都差一点"""
    r = np.random.RandomState(seed); L = int((d+0.05)*SR); o = np.zeros((2, L), np.float32); t = T(d)
    for i in range(n):
        q = f*r.uniform(0.92, 1.09); y = 0
        for k, a, dc in ((1, 1, 1), (1.59, .5, .55), (2.14, .30, .42), (2.65, .16, .32), (3.5, .08, .22)): fr = q*k*(1+0.55*np.exp(-t/0.018)); y = y+a*np.sin(2*math.pi*np.cumsum(fr)/SR+r.rand()*0.4)*np.exp(-t/(tau*dc))
        z = flt(noise(d, seed*31+i, 1)[0], 180, 3800)*np.exp(-t/0.012)*slap*7+flt(noise(d, seed*37+i, 1)[0], 60, 420)*np.exp(-t/0.09)*slap*2.2; x = pan(sat((y+z)*0.6, 1.8), r.uniform(-0.7, 0.7)); j = int(abs(r.normal(0, 0.006))*SR); o[:, j:j+x.shape[1]] += x[:, :L-j]
    return fade(o/n**0.6, 0.0005, 0.05)
def tick(seed=0, f=5200): x = noise(0.06, seed, 1)[0]; return fade(flt(x, f, None)*np.exp(-T(0.06)/0.008)*4, 0.0002, 0.01)
def snare(seed=0): x = noise(0.22, seed)*np.exp(-T(0.22)/0.055); y = np.sin(2*math.pi*np.cumsum(190*(1+0.5*np.exp(-T(0.22)/0.01)))/SR)*np.exp(-T(0.22)/0.05); return fade(sat(flt(x, 900, 9500)*3.2+y*0.5, 1.5), 0.0004, 0.03)
def impact(size=1.0, seed=0, metal=0.6):
    """大冲击：低频下坠 + 鼓 + 大锣 + 金属 + 一口气"""
    x = add(sub(105, 29, 3.2, 0.95*size, 0.10)*1.0, drum(50, 1.8, 0.45, 0.9, seed, 8)*0.95); g = flt(fx("gong_40tamtam_ff"), 45, 3200)[:, :int(4.5*SR)]; x = add(x, env(pk(g), [(0, 1), (0.4, 0.7), (4.5, 0)])*0.42); c = fx("cym_15orchcrash_bandaturka_ff")[:, :int(3*SR)]; x = add(x, env(pk(rs(c, 0.72)), [(0, 1), (3, 0)])*0.22*metal); a = pk(rs(fx("gong_thaigong_D4_ff"), 0.5)); x = add(x, flt(a, 200, 5000)[:, :int(2.5*SR)]*0.20*metal); n = noise(0.5, seed+9)*np.exp(-T(0.5)/0.05); return add(x, sat(flt(n, 70, 6500)*5, 2)*0.55)
def riser(d, seed=0, lo=300, hi=9000):
    t = T(d); n = noise(d, seed); o = np.zeros_like(n); k = 14
    for i in range(k): f = lo*(hi/lo)**(i/(k-1)); w = np.exp(-((t/d*(k-1)-i)/1.6)**2); o += flt(n, f*0.75, f*1.35)*w.astype(np.float32)
    s = sum(np.sin(2*math.pi*np.cumsum(m*2**(t/d*1.0))/SR+m) for m in (146.8, 147.9, 220, 221.6, 293.6))*0.05; return env(add(o*2.2, s), [(0, 0), (d*0.5, 0.25), (d*0.92, 0.9), (d-0.005, 1), (d, 0)])
def rcym(d, k="cym_16chinese_mallet_ff"): x = fx(k)[:, :int(d*SR)][:, ::-1].copy(); return fade(pk(x), 0.05, 0.004)
def bowed(k, d, r=0.5): x = rs(fx(k), r); return fade(pk(x[:, :int(d*SR)]), 1.2, 1.2)
