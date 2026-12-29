"""配乐：D 小调，90 拍（一拍 16 帧）。真弦乐、真铜管 + 合成的低频、冲击。python score.py → $S/aud/score.npz（分轨）"""
import sys; from snd import *
BT = 2/3; END = 132*BT; B = lambda b: b*BT
bus = {k: Bus(END) for k in ("low", "str", "brs", "prc", "hit", "atm")}; R = np.random.RandomState(1)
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
OFF = 0
def put(b, x, t, g=0, p=0, w=1.0, rv=None): bus[b].put(x if rv is None else wet(x, *rv), B(t+OFF), g, p, w)
# ================================================================ 一　钢（0～20 拍）
put("atm", sus("bass", [D1, D2], B(18.5), 4.0, 1.2, 2, (180, 420), 1), 0, -17, rv=("huge", -14)); put("atm", bowed("gong_40tamtam_bow", 9, 0.5), 0.5, -21, -0.3, rv=("huge", -10)); put("atm", bowed("gong_22tamtam_bow", 8, 0.42), 7, -22, 0.35, rv=("huge", -10))
for b, g, s_ in ((2, -12, .7), (5, -11, .8), (8, -10, .85), (11, -9, .9), (14, -10, .85), (16, -9, .95)): put("hit", impact(s_, int(b*10), 0.35), b, g-3, rv=("huge", -15))
for i, b in enumerate(np.arange(5, 17.5, 2.0)): put("low", sub(62, 37, 0.7, 0.16, 0.03), b, -15+0.6*i); put("low", sub(58, 36, 0.6, 0.13, 0.03), b+0.28, -19+0.6*i)
hv = add(sus("violin", [81, 82], B(8.5), B(7.5), 0.06, 2, (2500, 7000), 5), sus("violin", [74, 75], B(8.5), B(7.8), 0.06, 2, (1500, 6000), 6)); put("str", env(hv, [(0, 0.05), (B(8.4), 1), (B(8.5), 0)]), 9.5, -19, rv=("hall", -9)); put("hit", rcym(B(2.0), "cym_16chinese_mallet_ff"), 18.0, -13); put("hit", riser(B(3.0), 3), 17.0, -19)
# ================================================================ 二　集结（20～52 拍）
OFF = -6
CH = [(38, (50, 53, 57)), (36, (48, 53, 57)), (34, (50, 53, 58)), (31, (50, 55, 58)), (38, (50, 53, 57)), (36, (48, 53, 57)), (34, (50, 53, 58)), (33, (49, 52, 57))]      # Dm Dm/C Bb Gm | Dm Dm/C Bb A
def ost(t0, bars, g0, g1, hi=False, full=False, sixteen=False):
    P = [0, 0, 7, 0, 3, 0, 5, 7] if not sixteen else [0, 0, 12, 0, 7, 0, 3, 0, 0, 7, 12, 0, 10, 0, 7, 3]
    for b in range(bars):
        r, ch = CH[b % 8]; q = len(P); mi = 3 if ch != (49, 52, 57) and r not in (34,) else 4
        for i, p in enumerate(P):
            p = mi if p == 3 else p; t = t0+b*4+i*4/q; f = (b+i/q)/bars; v = g0+(g1-g0)*f+(2.0 if i % (q//4) == 0 else 0)+R.uniform(-1, 1); m = r+12+p; d = 0.15 if not sixteen else 0.11
            put("str", marc("cello", m if m >= 36 else m+12, d, 3, i+b*16), t, v-7, -0.25); put("str", marc("bass", r+p if r+p >= 28 else r+p+12, d+0.03, 2, i), t, v-8, 0.2)
            if hi and (b >= bars//2 or full): put("str", marc("violin", m+24, d*0.9, 3, i+b*8, 1.6), t, v-12+4*f, 0.35)
ost(26, 8, -5, 1, hi=True)
for b in range(8):
    r, ch = CH[b]; f = b/7; t = 26+b*4
    if b >= 1: put("brs", sus("tbn", ch, B(3.7), B(2.2), 0.5, 2, (380, 700+1500*f), b), t, -17+6*f, rv=("hall", -10)); put("brs", sus("tuba", [r if r >= 26 else r+12, r+12], B(3.7), B(1.4), 0.5, 1, (260, 500+500*f), b), t, -15+5*f, rv=("hall", -12))
    put("low", sub(80, 440*2**((r-12-69)/12) if r-12 >= 24 else 440*2**((r-69)/12), 1.6, 0.7, 0.05), t, -9+2*f)
    for q, v in (((0, 0), (1.5, -7), (2, -4), (3.5, -6)) if b < 2 else ((0, 0), (0.75, -8), (1.5, -5), (2, -2), (2.75, -8), (3.5, -4)) if b < 4 else ((0, 0), (0.5, -9), (0.75, -7), (1.5, -4), (2, -1), (2.5, -8), (2.75, -6), (3, -6), (3.5, -3), (3.75, -6))): put("prc", drum(66 if q % 1 == 0 else 84, 1.0, 0.26, 0.5, int(b*40+q*8), 5 if q % 1 == 0 else 3), t+q, -11+3*f+v, rv=("hall", -13))
    for i in range(8 if b < 4 else 16): put("prc", tick(b*16+i), t+i*(0.5 if b < 4 else 0.25), -25+4*f+(3 if i % 4 == 0 else 0), 0.4*(-1)**i)
TH = [(42, 2, 62), (44, 2, 69), (46, 2.5, 67), (48.5, 1.5, 65), (50, 2, 65), (52, 1, 62), (53, 1, 64), (54, 3.4, 64)]      # 主题：D A | G F | F D E | E
for t, d, m in TH: put("brs", sus("tbn", [m, m-12], B(d)*0.96, 0.10, 0.25, 3, (900, 2600), int(t)), t, -9.5, -0.1, rv=("hall", -9))
for b, s, g in ((26, 1.0, -5), (30, .7, -10), (33, .7, -10), (36, .7, -10), (38, .8, -8), (42, .75, -9), (45, .8, -9), (48, .7, -10), (50, .75, -9), (52, .8, -9), (54, 1.0, -6)): put("hit", impact(s, int(b), .5), b, g, rv=("huge", -16))
put("hit", riser(B(4.0), 8), 54.0, -11); put("hit", rcym(B(2.0)), 56.0, -8)
# ================================================================ 三　伏击（52～76 拍）
OFF = 0
put("hit", impact(.9, 58, .3), 52, -8, rv=("huge", -11)); put("str", env(sus("violin", [86, 87], B(5.0), 1.0, 0.05, 2, (5000, 9000), 9), [(0, .15), (B(4), .6), (B(4.9), 1), (B(5), 0)]), 52.05, -20, rv=("hall", -8)); put("atm", sus("bass", [D1], B(5), 0.8, 0.05, 2, (160, 300), 4), 52, -14)
for i in range(5): put("low", sub(66, 38, 0.6, 0.15, 0.03), 52+i, -11+0.8*i); put("low", sub(60, 36, 0.5, 0.12, 0.03), 52.30+i, -16+0.8*i); put("prc", tick(i, 7000), 52+i, -20, 0.2, rv=("steel", -8)); put("prc", tick(i+9, 7600), 52.5+i, -25, -0.2, rv=("steel", -8))
put("str", env(sus("cello", [50, 51], B(2.4), B(2.2), 0.05, 3, (500, 4200), 12), [(0, .1), (B(2.4), 1), (B(2.45), 0)]), 54.55, -13, rv=("hall", -11))
put("hit", impact(1.3, 64, .8), 57, 1.0, rv=("huge", -11)); put("brs", braam([D1, D2, A2, D3], 1.7, seed=1), 57.02, -5, rv=("huge", -11))
CB = [(60, 38, (50, 53, 57)), (64, 34, (50, 53, 58)), (68, 31, (50, 55, 58))]
for n_, (t, r, ch) in enumerate(CB):
    f = n_/2; put("brs", sus("tbn", [c-12 for c in ch], B(3.6), B(2.6), 0.3, 2, (320, 1100+500*n_), n_+40), t, -13+2*f, rv=("hall", -10)); put("low", sub(95, 440*2**((max(r-12, 24)-69)/12), 1.8, 0.8, 0.05), t, -6)
    for i in range(16):
        p = (0, 0, 7, 0, 3, 0, 0, 5, 0, 0, 7, 0, 10, 7, 5, 3)[i]; v = -9+3*f+(2 if i % 4 == 0 else 0)+R.uniform(-1, 1); mm = r+12+p; put("str", marc("cello", mm if mm >= 36 else mm+12, 0.11, 3, i+n_*16+900), t+i/4, v, -.25); put("str", marc("bass", r+p if r+p >= 28 else r+p+12, 0.13, 2, i+950), t+i/4, v-1, .2); put("prc", tick(i+n_*16+300), t+i/4, -22+(3 if i % 4 == 0 else 0), .4*(-1)**i)
    for q, v in ((0, 0), (0.75, -6), (1.5, -4), (2.5, -3), (3, -6), (3.5, -4)): put("prc", drum(60 if q in (0, 2.5) else 80, 1.0, .26, .6, int(t*10+q*8), 7 if q in (0, 2.5) else 4), t+q, -7+v+2*f, rv=("hall", -13))
for b, s_, g in ((60, .8, -7), (62, .7, -9), (65, .8, -7), (67, .7, -9), (69, .8, -7)): put("hit", impact(s_, int(b)+300, .6), b, g, rv=("huge", -16))
put("hit", impact(1.6, 90, 1.0), 72, 2.5, rv=("huge", -9)); put("brs", braam([D1, D2, A2, D3, 53], 1.9, seed=5), 72.02, -3.5, rv=("huge", -10)); put("hit", rcym(B(1.5)), 74.5, -8); put("hit", riser(B(1.5), 21), 74.5, -11)
# ================================================================ 四　全面开战（76～108 拍）
OFF = -18
W = [(38, (50, 53, 57)), (34, (50, 53, 58)), (41, (48, 53, 57)), (36, (48, 52, 55)), (38, (50, 53, 57)), (34, (50, 53, 58)), (31, (50, 55, 58)), (33, (49, 52, 57))]; CH[:] = W; ost(94, 7, 1, 3, hi=True, full=True, sixteen=True)
for b in range(7):
    r, ch = W[b]; f = b/6; t = 94+b*4
    for q, v in ((0, 0), (0.75, -5), (1.5, -3), (2, -1), (2.75, -5), (3.5, -2)): put("brs", env(add(sus("tbn", ch, 0.16, 0.012, 0.16, 3, (3800, 3200), int(t+q)), sus("btbn", [r, r+7], 0.16, 0.012, 0.18, 3, (2600, 2200), int(t+q))), [(0, 1), (.4, .6)]), t+q, -7+v+1.5*f, rv=("hall", -12))
    put("low", sub(95, 440*2**((max(r-12, 24)-69)/12), 1.4, 0.55, 0.04), t, -5); put("low", sub(90, 440*2**((max(r-12, 24)-69)/12), 0.9, 0.35, 0.04), t+2, -8)
    for i in range(16):
        q = i/4; s = (0, 6, 10) if b % 2 == 0 else (0, 3, 8, 11, 14); put("prc", drum(60 if i in s else 92, 0.9, 0.24 if i in s else .13, 0.7, b*16+i, 7 if i in s else 3), t+q, (-5 if i in s else -14)+1.5*f, rv=("hall", -14)); put("prc", tick(b*16+i+99), t+q, -20+(3 if i % 4 == 0 else 0), .5*(-1)**i)
    for q in (1, 3): put("prc", snare(b*4+q), t+q, -10+1.5*f, .1, rv=("hall", -13))
    if b >= 5: [put("prc", snare(b*40+i), t+i/4, -17+i*.3, .2) for i in range(16)]
T2 = [(94, 2, 62), (96, 2, 69), (98, 2.5, 70), (100.5, 1.5, 69), (102, 2, 72), (104, 2, 69), (106, 3, 67), (109, 1, 65), (110, 2, 74), (112, 2, 77), (114, 2.5, 77), (116.5, 1.5, 74), (118, 2, 74), (120, 2, 70)]
for t, d, m in T2: put("brs", sus("tbn", [m-12, m if m <= 74 else m-12], B(d)*0.97, 0.05, 0.22, 3, (2400, 4200), int(t)), t, -7, 0, rv=("hall", -9)); put("str", sus("violin", [m+12, m], B(d)*0.98, 0.05, 0.25, 4, (5200, 8000), int(t)+9), t, -9.5, .1, rv=("hall", -9))
for b in range(94, 122, 4): put("hit", impact(1.0, b, .9), b, -3.5, rv=("huge", -15)); put("prc", env(pk(fx("cym_15orchcrash_bandaturka_ff"))[:, :int(3*SR)], [(0, 1), (3, 0)]), b, -14, .2)
for b in (96, 100, 104, 108, 110, 112, 114, 116, 118, 119, 120, 121): put("hit", impact(.7, b, .6), b, -8, rv=("huge", -17))
put("hit", riser(B(4.0), 33, 250, 12000), 118, -8); [put("prc", drum(70+i, 0.5, 0.15, .8, i, 6), 118+i/4 if i < 8 else 120+(i-8)/6, -10+i*.25, rv=("hall", -15)) for i in range(20)]
put("hit", impact(1.5, 122, 1.0), 122, 1.5, rv=("huge", -10)); put("brs", braam([D1, D2, A2, D3, 57, 62], 2.4, bend=0, seed=9), 122, -3.5, rv=("huge", -10)); put("str", env(sus("violin", [74, 77, 81, 86], B(3.9), 0.02, 0.05, 3, (7000, 9000), 77), [(0, .8), (B(3.9), 1), (B(3.95), 0)]), 122, -8, rv=("hall", -9)); put("prc", env(pk(fx("cym_16chinese_mallet_roll"))[:, :int(B(3.95)*SR)], [(0, .1), (B(3.9), 1), (B(3.95), 0)]), 122, -9); [put("prc", drum(62, 0.6, 0.18, .7, 200+i, 6), 122.5+i/6, -13+i*.3, rv=("hall", -15)) for i in range(20)]
# ================================================================ 五　片名（108～126 拍）
OFF = -18
put("hit", impact(1.8, 126, 1.0), 126, 3.0, rv=("huge", -8)); put("brs", braam([D1, D2, A2, D3], 2.8, bend=-1, seed=12), 126, -3, rv=("huge", -9)); put("hit", impact(1.0, 129, .8), 129.5, -5, rv=("huge", -10)); put("atm", sus("bass", [D1, D2], B(11), 1.5, 1.5, 2, (260, 160), 90), 127, -16, rv=("huge", -13)); put("atm", bowed("gong_22tamtam_bow", 7, .4), 130, -21, .2, rv=("huge", -9))
for t, d, m in ((131, 2, 62), (133, 1, 65), (134, 2, 64), (136, 2.6, 57)): put("str", sus("cello", [m], B(d), 0.35, 0.7, 2, (1400, 1900), int(t)), t, -15, -.1, rv=("huge", -7))
O = {k: v.x for k, v in bus.items()}; TG = dict(low=-19.5, str=-19.0, brs=-18.0, prc=-18.5, hit=-17.5, atm=-30.0)
for k in O: L = lufs(O[k]); O[k] = O[k]*db(TG[k]-L); print(k, "原", round(L, 1), "→", TG[k], "峰", round(20*math.log10(np.abs(O[k]).max()+1e-9), 1))
O["hit"] = comp(O["hit"], -14, 3.0, .002, .20); np.savez(S+"/aud/score.npz", **O); mx = sum(O.values()); mx = comp(shelf(peq(mx, 280, -1.5, .8), 7000, 1.5), -16, 2.0, .02, .25); print("合起来", round(lufs(mx), 1), "峰", round(20*math.log10(np.abs(mx).max()), 1))
import soundfile as sf; y = limit(mx*db(-15-lufs(mx))); sf.write(S+"/aud/score.wav", y.T, SR); n = int(BT*4*SR); print("每小节响度", [round(20*math.log10(np.sqrt((y[:, a:a+n]**2).mean())+1e-9)) for a in range(0, y.shape[1]-n, n)])
