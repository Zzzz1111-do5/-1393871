"""一镜到底的配乐：D 小调，102 拍。python score4.py → $S/aud/score4.npz（分轨）、score4.wav
0 黑场 · 2 炉口 · 7 8 9 三锤 · 14 车削 · 21 铜环 · 25 弹尖 · 29 喷漆 · 31 红圈 · 35 拉开 · 37 抱爪合上 · 41 落进箱里 · 43 扣锁 · 48 合盖 · 49 炮管外侧 · 59 开火 · 69 打中 · 73 殉爆、炮塔飞起 · 81 炮塔砸下来 · 93 黑场"""
from inst import *
END = 102*BT; OFF = 0; bus = {k: Bus(END) for k in ("low", "str", "brs", "prc", "hit", "atm")}
def put(b, x, t, g=0, p=0, w=1.0, rv=None): bus[b].put(x if rv is None else wet(x, *rv), B(t+OFF), g, p, w)
hz = lambda m: 440*2**((m-69)/12)
# ================================================================ 一　生产线（0～41 拍）：炉火、三锤、车床的节拍，一层层往上垒
put("atm", sus("bass", [D1, D2], B(46), 3.0, .4, 2, (150, 520), 1), 0, -15, rv=("huge", -14)); put("atm", bowed("gong_40tamtam_bow", 9, .5), 0, -19, -.3, rv=("huge", -10)); put("atm", bowed("gong_22tamtam_bow", 8, .42), 11, -22, .35, rv=("huge", -10))
put("hit", impact(.9, 11, .5), 2, -8, rv=("huge", -13))
for b, g, s_ in ((7, -1.0, 1.05), (8, -1.0, 1.05), (9, .5, 1.25)): put("hit", impact(s_, int(b*10), .9), b, g, rv=("huge", -12))      # 锻压三锤
for b, g, s_ in ((13, -13, .6), (17, -10, .8), (21.5, -9, .8), (25.3, -10, .7), (27, -8, .85), (29, -9, .8), (33, -7, .95), (35, -3.5, 1.1), (37, -6, .95), (41, -5, 1.0), (43, -9, .8), (45, -4, 1.1)): put("hit", impact(s_, int(b*10), .35), b, g, rv=("huge", -15))
CH = [(38, (50, 53, 57)), (36, (48, 53, 57)), (34, (50, 53, 58)), (31, (50, 55, 58)), (38, (50, 53, 57)), (34, (50, 53, 58)), (31, (50, 55, 58)), (33, (49, 52, 57))]      # Dm Dm/C Bb Gm Dm Bb Gm A
for i, b in enumerate(np.arange(3, 7)): put("low", sub(62, 37, .7, .16, .03), b, -16+.7*i)
def ost(t0, i0, bars, g0, g1, hi=0, six=False, k0=0, skip=0):
    P = [0, 0, 7, 0, 3, 0, 5, 7] if not six else [0, 0, 12, 0, 7, 0, 3, 0, 0, 7, 12, 0, 10, 0, 7, 3]; q = len(P)
    for b in range(bars):
        r, ch = CH[(b+i0) % len(CH)]; mi = 4 if r in (34, 33) else 3
        for i, p in enumerate(P):
            if b*4+i*4/q < skip: continue
            p = mi if p == 3 else p; t = t0+b*4+i*4/q; f = (b+i/q)/bars; v = g0+(g1-g0)*f+(2.0 if i % (q//4) == 0 else 0)+R.uniform(-1, 1); m = r+12+p; d = .15 if not six else .11
            put("str", marc("cello", m if m >= 36 else m+12, d, 3, i+b*16+k0), t, v-7, -.25); put("str", marc("bass", r+p if r+p >= 28 else r+p+12, d+.03, 2, i+k0), t, v-8, .2)
            if hi and b >= bars-hi: put("str", marc("violin", m+24, d*.9, 3, i+b*8+k0, 1.6), t, v-12+4*f, .35)
def clank(seed, f=1.0):
    """铁碰铁：几个不成谐的泛音 + 一下硬头"""
    r = np.random.RandomState(seed); t = T(.9); o = sum(np.sin(2*math.pi*q*f*r.uniform(.985, 1.015)*t+r.rand()*6)*np.exp(-t*(7+q/260))*a for q, a in ((412, .6), (689, .8), (1123, 1), (1790, .7), (2840, .5), (4310, .3))); return pan(fade(sat(o*.5+flt(noise(.9, seed, 1)[0], 1500, 9000)*np.exp(-t/.006)*5, 1.6), .0003, .1), r.uniform(-.5, .5))
for b in range(13, 45):      # 车床、压爪的铁响，跟着拍子
    f = (b-13)/31; put("prc", clank(b, (1, .84)[b % 2]), b, -23+6.5*f, rv=("steel", -9)); put("prc", clank(b+99, 1.31), b+.5, -28+6.5*f, rv=("steel", -8))
    if b >= 21: [put("prc", clank(b*7+i, 1.6), b+i/4, -31+6*f, rv=("steel", -8)) for i in (1, 3)]
ost(13, 1, 8, -13, .5, hi=3)
for b in range(8):
    r, ch = CH[(b+1) % 8]; f = b/7; t = 13+b*4
    if b >= 1: put("brs", sus("tbn", ch, B(3.8), B(2.4), .4, 2, (320, 600+1500*f), b), t, -20+10*f, rv=("hall", -10)); put("brs", sus("tuba", [r if r >= 26 else r+12, r+12], B(3.8), B(1.4), .4, 1, (240, 480+560*f), b), t, -18+8*f, rv=("hall", -12))
    put("low", sub(80, hz(r-12) if r-12 >= 24 else hz(r), 1.6, .7, .05), t, -12+4.5*f)
    for q, v in (((0, 0), (2, -5)) if b < 1 else ((0, 0), (1.5, -7), (2, -4), (3.5, -6)) if b < 3 else ((0, 0), (.75, -8), (1.5, -5), (2, -2), (2.75, -8), (3.5, -4)) if b < 5 else ((0, 0), (.5, -9), (.75, -7), (1.5, -4), (2, -1), (2.5, -8), (2.75, -6), (3, -6), (3.5, -3), (3.75, -6))): put("prc", drum(66 if q % 1 == 0 else 84, 1.0, .26, .5, int(b*40+q*8), 5 if q % 1 == 0 else 3), t+q, -14.5+5.5*f+v, rv=("hall", -13))
for t, d, m in ((25, 2, 62), (27, 2, 69), (29, 2.5, 67), (31.5, 1.5, 65), (33, 2, 65), (35, 1, 62), (36, 1, 64), (37, 3.8, 64), (41, 2, 65), (43, 1.9, 69)): put("brs", sus("tbn", [m, m-12], B(d)*.96, .10, .25, 3, (900, 2600), int(t)), t, -10, -.1, rv=("hall", -9)); put("str", sus("violin", [m+12], B(d)*.96, .15, .3, 3, (1800, 5200), int(t)+3), t, -17+(5 if t >= 35 else 0), .2, rv=("hall", -9))      # 主题
put("hit", riser(B(3.0), 7, 250, 7000), 32.0, -14); put("hit", riser(B(3.0), 8), 44.95, -11); put("hit", rcym(B(1.8)), 46.1, -9); put("hit", impact(1.2, 64, .4), 48, -1.0, rv=("huge", -9))      # 合盖
put("low", sub(80, hz(33), 1.6, .9, .05), 45, -8); put("str", env(sus("cello", [45, 46], B(3.0), B(2.8), .05, 3, (300, 3000), 15), [(0, .1), (B(2.95), 1), (B(3.0), 0)]), 45, -13, rv=("hall", -11)); put("brs", env(sus("btbn", [33, 45], B(3.0), B(2.6), .05, 2, (180, 1100), 16), [(0, .1), (B(2.95), 1), (B(3.0), 0)]), 45, -15, rv=("hall", -11))      # 最后三拍：盖子慢慢压下来，只剩低音往上顶
OFF = 15      # 生产线加长了，从这里往后整体挪
# ================================================================ 二　炮管外侧（34～44 拍）：几乎没有声音
put("atm", sus("bass", [D1], B(9.4), 2.5, .05, 2, (150, 330), 4), 34, -13); put("str", env(sus("violin", [86, 87], B(9.4), 3.0, .05, 2, (4200, 9000), 9), [(0, .1), (B(6), .5), (B(9.3), 1), (B(9.4), 0)]), 34, -23, rv=("hall", -8))
for i in range(6): put("prc", drum(60, 1.1, .30, .55, 610+i, 6), 38+i, -15+1.7*i, rv=("hall", -13)); put("prc", drum(72, .8, .22, .5, 640+i, 4), 38.75+i, -23+1.9*i, .2, rv=("hall", -13)) if i < 5 else None      # 冲锋：一下下往前顶
for i in range(9): f = i/8; put("low", sub(66, 38, .6, .15, .03), 35+i, -14+5*f); put("low", sub(60, 36, .5, .12, .03), 35.30+i, -19+5*f); put("prc", tick(i, 7000), 35+i, -24+4*f, .2, rv=("steel", -8)); put("prc", tick(i+9, 7600), 35.5+i, -28+4*f, -.2, rv=("steel", -8))
put("str", env(sus("cello", [50, 51], B(4.4), B(4.2), .05, 3, (400, 4600), 12), [(0, .05), (B(4.4), 1), (B(4.45), 0)]), 39.0, -13, rv=("hall", -11)); put("brs", env(sus("btbn", [D2, D2+1], B(4.4), B(4.0), .05, 2, (200, 1700), 13), [(0, .05), (B(4.4), 1), (B(4.45), 0)]), 39.0, -15, rv=("hall", -11)); put("hit", riser(B(3.4), 8, 250, 9000), 40.0, -15)
# ================================================================ 三　开火、跟飞、打中（44～57 拍）
put("hit", impact(1.6, 64, .8), 44, 1.0, rv=("huge", -10)); put("brs", braam([D1, D2, A2, D3], 1.6, seed=1), 44.02, -4.5, rv=("huge", -11)); put("hit", rcym(B(1.2)), 45.8, -9); put("hit", riser(B(1.5), 14, 300, 9000), 45.5, -13)
CH[:] = [(38, (50, 53, 57)), (34, (50, 53, 58)), (33, (49, 52, 57))]
for n_, (t, r, ch, L) in enumerate(((47, 38, (50, 53, 57), 4), (51, 33, (49, 52, 57), 2))):
    put("brs", sus("tbn", [c-12 for c in ch], B(L-.2), B(L*.6), .2, 2, (500, 2200), n_+40), t, -9, rv=("hall", -10)); put("low", sub(95, hz(max(r-12, 24)), 1.8, .8, .05), t, -5)
    for i in range(L*4):
        p = (0, 0, 7, 0, 3, 0, 0, 5, 0, 0, 7, 0, 10, 7, 5, 3)[i % 16]; v = -5+.2*(i+n_*16)+(2 if i % 4 == 0 else 0)+R.uniform(-1, 1); mm = r+12+p; put("str", marc("cello", mm if mm >= 36 else mm+12, .11, 3, i+n_*16+900), t+i/4, v, -.25); put("str", marc("bass", r+p if r+p >= 28 else r+p+12, .13, 2, i+950), t+i/4, v-1, .2); put("str", marc("violin", mm+24, .10, 3, i+n_*16+500, 1.6), t+i/4, v-7, .35); put("prc", tick(i+n_*16+300), t+i/4, -21+(3 if i % 4 == 0 else 0), .4*(-1)**i)
        put("prc", drum(60 if i % 8 in (0, 3, 6) else 90, .9, .24 if i % 8 in (0, 3, 6) else .13, .7, n_*16+i+70, 7 if i % 8 in (0, 3, 6) else 3), t+i/4, (-6 if i % 8 in (0, 3, 6) else -14)+.12*(i+n_*16), rv=("hall", -14))
for b, g in ((47, -4), (49, -7), (51, -4), (52, -7)): put("hit", impact(.8, int(b)+300, .7), b, g, rv=("huge", -16))
put("hit", rcym(B(1.0)), 53.0, -7); put("str", env(sus("violin", [81, 82, 86, 87], B(1.0), B(.9), .03, 3, (3000, 9000), 31), [(0, .1), (B(.98), 1), (B(1.0), 0)]), 53, -13, rv=("hall", -9))
put("hit", impact(1.7, 90, 1.0), 54, 2.5, rv=("huge", -9)); put("str", env(sus("violin", [93, 94], B(2.9), .02, .05, 2, (6000, 9000), 33), [(0, 1), (B(2.0), .5), (B(2.8), .9), (B(2.9), 0)]), 54.03, -19, rv=("hall", -7)); put("low", sub(46, 25, 2.2, 1.1, .7), 54.1, -4); put("atm", sus("bass", [D1, D1+1], B(2.8), .3, .05, 2, (150, 420), 34), 54.1, -10); put("hit", rcym(B(1.4)), 55.6, -8)
# ================================================================ 四　殉爆、炮塔在天上（73～81 拍）→ 砸下来 → 坦克营压上去（81～93 拍）
OFF = 0; put("hit", impact(1.8, 122, 1.0), 73, 3.0, rv=("huge", -9)); put("brs", braam([D1, D2, A2, D3, 53], 1.9, seed=5), 73.02, -4.5, rv=("huge", -10))
W = [(38, (50, 53, 57)), (34, (50, 53, 58)), (38, (50, 53, 57)), (41, (48, 53, 57)), (36, (48, 52, 55))]; CH[:] = W; ost(73, 0, 2, -3.5, 0, hi=2, six=True, k0=400); ost(81, 2, 1, .5, 1.5, hi=1, six=True, k0=700, skip=1); ost(85, 3, 2, 2, 3, hi=2, six=True, k0=800)
def bar(b, t, f, w=1.0, skip=0):
    """一小节：长号短促的和弦、低频、鼓"""
    r, ch = W[b]; g0 = 20*math.log10(w)
    for q, v in ((0, 0), (.75, -5), (1.5, -3), (2, -1), (2.75, -5), (3.5, -2)):
        if q >= skip: put("brs", env(add(sus("tbn", ch, .16, .012, .16, 3, (3800, 3200), int(t+q)), sus("btbn", [r, r+7], .16, .012, .18, 3, (2600, 2200), int(t+q))), [(0, 1), (.4, .6)]), t+q, -9+v+1.5*f+g0, rv=("hall", -12))
    if not skip: put("low", sub(95, hz(max(r-12, 24)), 1.4, .55, .04), t, -5+g0)
    put("low", sub(90, hz(max(r-12, 24)), .9, .35, .04), t+2, -8+g0); put("brs", sus("tuba", [r if r >= 26 else r+12, r+12], B(3.9-skip), .05, .3, 1, (700, 900), b+60), t+skip, -10+g0, rv=("hall", -12))
    for i in range(16):
        q = i/4; s = (0, 6, 10) if b % 2 == 0 else (0, 3, 8, 11, 14)
        if q < skip: continue
        put("prc", drum(60 if i in s else 92, .9, .24 if i in s else .13, .7, b*16+i, 7 if i in s else 3), t+q, (-5 if i in s else -14)+1.5*f+g0, rv=("hall", -14)); put("prc", tick(b*16+i+99), t+q, -20+(3 if i % 4 == 0 else 0)+g0, .5*(-1)**i)
    for q in (1, 3): put("prc", snare(b*4+q), t+q, -10+1.5*f+g0, .1, rv=("hall", -13)) if q >= skip else None
bar(0, 73, 0, .72); bar(1, 77, .3, .82); bar(2, 81, .6, 1.0, 1.0); bar(3, 85, .8); bar(4, 89, 1.0); [put("prc", snare(120+i), 92+i/4-3, -17+i*.4, .2) for i in range(16)]
for t, d, m in ((73, 3.6, 62), (77, 2, 65), (79, 1.9, 69), (82, 1, 69), (83, 2, 70), (85, 2, 72), (87, 1, 69), (88, 1, 72), (89, 2, 74), (91, 2, 76)): g = -3 if t < 81 else 0; put("brs", sus("tbn", [m-12, m if m <= 74 else m-12], B(d)*.97, .05, .22, 3, (2400, 4200), int(t)), t, -6.5+g, 0, rv=("hall", -9)); put("str", sus("violin", [m+12, m], B(d)*.98, .05, .25, 4, (5200, 8000), int(t)+9), t, -9+g, .1, rv=("hall", -9))
put("hit", riser(B(3.4), 34, 250, 11000), 77.5, -9); put("hit", rcym(B(1.6)), 79.3, -8); put("str", env(sus("violin", [81, 82, 86, 87], B(3.0), B(2.8), .03, 3, (3000, 9000), 35), [(0, .1), (B(2.95), 1), (B(3.0), 0)]), 77.9, -15, rv=("hall", -9))      # 炮塔往下掉
put("hit", impact(1.9, 141, 1.0), 81, 3.0, rv=("huge", -8)); put("low", sub(52, 24, 2.4, .9, .5), 81.02, -2)      # 砸下来，别的都让开一拍
for b, g in ((85, -3), (89, -.5)): put("hit", impact(1.0 if b < 89 else 1.5, b, .9), b, g, rv=("huge", -14)); put("prc", env(pk(fx("cym_15orchcrash_bandaturka_ff"))[:, :int(3*SR)], [(0, 1), (3, 0)]), b, -13, .2)
for b in (83, 87, 91, 92): put("hit", impact(.7, b+7, .6), b, -8, rv=("huge", -17))
put("hit", riser(B(3.9), 33, 250, 12000), 89.05, -9); put("prc", env(pk(fx("cym_16chinese_mallet_roll"))[:, :int(B(3.9)*SR)], [(0, .1), (B(3.8), 1), (B(3.9), 0)]), 89.05, -13, -.2)
# ================================================================ 五　黑场、片名（93～102 拍，94 拍钢字烧到最亮）
put("hit", impact(1.9, 126, 1.0), 93, 3.5, rv=("huge", -7)); put("brs", braam([D1, D2, A2, D3], 2.6, bend=-1, seed=12), 93, -3, rv=("huge", -8)); put("atm", sus("bass", [D1, D2], B(8.0), 1.0, 2.6, 2, (260, 150), 90), 93.5, -15, rv=("huge", -13)); put("hit", impact(1.1, 131, .35), 94, -5, rv=("huge", -10)); [put("str", sus("cello", [m], B(d)*.98, .35, .5, 4, (700, 1900), int(t*2)), t, -15, -.1, rv=("huge", -8)) or put("brs", sus("tbn", [m], B(d)*.98, .40, .5, 2, (380, 900), int(t*3)), t, -19, .1, rv=("huge", -8)) for t, d, m in ((95.5, 1.5, 50), (97, 1.5, 57), (98.5, .75, 55), (99.25, .75, 53), (100, 1.8, 50))]      # 主题最后一句，压得很低
O = {k: v.x for k, v in bus.items()}; TG = dict(low=-19.5, str=-19.0, brs=-18.0, prc=-18.5, hit=-17.0, atm=-29.0)
for k in O: L = lufs(O[k]); O[k] = O[k]*db(TG[k]-L); print(k, "原", round(L, 1), "→", TG[k], "峰", round(20*math.log10(np.abs(O[k]).max()+1e-9), 1))
O["hit"] = comp(O["hit"], -14, 3.0, .002, .20); np.savez(S+"/aud/score4.npz", **O); mx = sum(O.values()); mx = comp(shelf(peq(mx, 280, -1.5, .8), 7000, 1.5), -16, 2.0, .02, .25); print("合起来", round(lufs(mx), 1), "峰", round(20*math.log10(np.abs(mx).max()), 1))
import soundfile as sf; y = limit(mx*db(-15-lufs(mx))); sf.write(S+"/aud/score4.wav", y.T, SR); n = int(BT*4*SR); print("每四拍响度", [round(20*math.log10(np.sqrt((y[:, a:a+n]**2).mean())+1e-9)) for a in range(0, y.shape[1]-n, n)])
