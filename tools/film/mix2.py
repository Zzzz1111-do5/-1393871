"""第二部片子的声音：没有台词。每一声都从 cues.py 导出的战场时间表来：离镜头多远就晚多久到（每秒 343 米）、小多少、闷多少。
瞄准镜里听到的是车里的声音。FILM=… audio/venv/bin/python mix2.py out.wav [stems=1] [nomus=1]"""
import sys, os, json, math, numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import mix as M; from mix import *
Q = json.load(open(A+"/cues2.json")); TITLE = 4.6; TT = Q["total"]+TITLE; M.T = TT; M.N = int(SR*(TT+6)); M.BUS = {k: np.zeros((2, M.N), np.float32) for k in ("amb", "veh", "fx", "mus")}; BUS = M.BUS
SH = Q["shots"]; C = 343.0; at = lambda k: next(s for s in SH if s["name"] == k)
def D01(d): return float(np.clip(math.log10(max(d, 8)/8)/math.log10(2800/8), 0, 1))       # 距离 → 0（脸上）～1（近三公里）
def where(s, T, P):
    """这一刻某处离镜头多远、偏左还是偏右"""
    k = int(np.clip((T-s["T0"])/s["rate"]/s["dur"]*len(s["cam"]), 0, len(s["cam"])-1)); c = np.array(s["cam"][k]); r = np.array(s["right"][k]); v = np.array(P)-c; d = float(np.linalg.norm(v)); return d, float(v@r)/max(d, 1e-6)
def shots_at(T, before=0.4):
    return [s for s in SH if s["T0"]-before <= T < s["T0"]+s["dur"]*s["rate"]]
# ---------------------------------------------------------------- 一声一声
def inside(fn):
    """车里听：先正常放到临时轨道，再闷掉、套上车厢"""
    keep = M.BUS["fx"]; M.BUS["fx"] = np.zeros_like(keep); fn(); x = M.BUS["fx"]; M.BUS["fx"] = keep; i = np.flatnonzero(np.abs(x).max(0) > 1e-5)
    if not len(i): return
    a, b = max(0, i[0]-100), min(M.N, i[-1]+int(0.5*SR)); y = np.stack([flt(c, 24, 620) for c in x[:, a:b]])*db(-3); y = y+wet(y, "cabin", -9)[:, :y.shape[1]]; keep[:, a:b] += y.astype(np.float32)
def gun(s, T, P, seed, own=False):
    d, p = where(s, T, P); t = s["t0"]+(T-s["T0"])/s["rate"]+(0 if own else d/C); k = D01(d)
    if s["sight"]:
        if own:
            put("fx", thump(92, 26, 1.5, .24, .05), t, -1.5); put("fx", fade(nz(flt(noise(.7, seed+40), 40, 700)*np.exp(-tt(.7)/.055)), .001, .2), t, -5, 0, .5); put("fx", wet(nz(flt(noise(.5, seed+41), 80, 1400)*np.exp(-tt(.5)/.05)), "cabin", -8), t); clank(t+.06, -13, .1, 8, .5, 3200); clank(t+.20, -20, -.1, 1, .6, 4200, "cabin")
            loader(t+1.25)
        elif d < 900: inside(lambda: cannon(t, max(k, .25), p, seed, -4))
        return
    cannon(t, k, p, seed, 2.5-7.0*k, 1)
    if k < .35: put("fx", fade(nz(rec("GUNCano_Big_cannon", .25, 2.4, .9, 30, 5000)), .002, .8), t, -9-22*k, p, .6); put("fx", fade(grains(1.5, 260, seed+71, 1500, 9000, [(0, .2), (.3, 1), (1.5, 0)]), .02, .3), t+.12, -15-20*k, p, .9)
def loader(t):
    """自动装弹机：电机一转、推杆一送、炮闩一合"""
    for a, d, g, r in ((0, .95, -23, .72), (1.75, .85, -24, .88), (2.95, .55, -25, .8)): put("fx", fade(nz(rec("MOTRSrvo", 8.6+a, 8.6+a+d*r, r, 120, 5200)), .05, .12), t+a, g, .12, .4, 3)
    for a, w, g in ((1.05, 2, -19), (1.62, 8, -21), (2.62, 3, -18), (3.52, 7, -15)): clank(t+a, g, .1, w, .62, 4200, "cabin")
def supersonic(t, p, g=-8, seed=0):
    """穿甲弹从头上过去：先是一记脆响，后面才是炮声"""
    put("fx", crack(.10, seed, 1500, .004), t, g, p, .4, seed); put("fx", crack(.07, seed+1, 2600, .003), t+.011, g-5, p, .4, seed+1); put("fx", wet(nz(flt(noise(.25, seed+2), 300, 2600)*np.exp(-tt(.25)/.02)), "desert", g-14), t+.02); whoosh(t-.14, .30, 700, 5200, g-10, p-.3, p+.3, seed, .55)
def sandhit(s, T, P, seed, big=1.0):
    d, p = where(s, T, P); t = s["t0"]+(T-s["T0"])/s["rate"]; k = D01(d)
    if s["sight"] and d > 1200: return
    if d < 400: supersonic(t-.02, p, -7-16*k, seed)
    boom(t+d/C, .78*big, k, p, seed, -1.5-4*k);
    if d < 200: put("fx", fade(grains(2.6, 330, seed+91, 1800, 10500, [(0, 0), (.4, 1), (2.6, 0)]), .05, .6), t+d/C+.25, -15-10*k, p, 1)
def armor(s, T, P, seed, res):
    d, p = where(s, T, P); t = s["t0"]+(T-s["T0"])/s["rate"]+d/C; k = D01(d)
    if s["sight"] and d > 1200: return
    if k < .45: put("fx", crack(.12, seed+80, 1600, .005), t, -4-14*k, p, .4); clank(t, -6-14*k, p, 2, .60, 9000); clank(t+.012, -7-14*k, p, 8, .5, 5000); put("fx", thump(130, 45, .6, .12, .04), t, -5-10*k, p); put("fx", fade(grains(.7, 420, seed+81, 3000, 14000, [(0, 1), (.7, 0)]), .001, .2), t+.01, -12-14*k, p, 1)
    if res == "era": boom(t+.004, .8, max(k, .08), p, seed, .5)
    else:
        boom(t+.03, .7, k, p, seed, -4)
        if k < .45: put("fx", fade(grains(1.9, 520, seed+82, 2600, 13000, [(0, 1), (.5, .55), (1.9, 0)]), .002, .5), t+.05, -17-14*k, p, .9); rush(t+.22, 2.6, p, p, -11-12*k, seed+7, 1.25, 1.5)      # 火花落一地、舱口往外喷火
def cook(s, T, P, seed):
    d, p = where(s, T, P); t = s["t0"]+(T-s["T0"])/s["rate"]+d/C; k = D01(d); boom(t, 1.55, k, p, seed, 2.0-3*k); put("fx", fade(shape(nz(rec("R09-60", 1, 4.6, .68, 34, 5200-4200*k)), [(0, 0), (.12, 1), (.9, .85), (2.6, .4), (5.0, 0)]), .02, .6), t+.05, -9-9*k, p, .9, seed)
def tubefire(d, seed, f0=60, f1=1500, a=.02, tau=.7):
    return nz(flt(noise(d, seed), f0, f1)*np.minimum(1, tt(d)/a)*np.exp(-tt(d)/tau)*(1+.35*flt(noise(d, seed+1), 6, 22)*6))
def rush(t, d, p0, p1, g, seed, f=1.0, tau=.8): put("fx", fade(tubefire(d, seed, 55*f, 2400*f, .015, tau), .003, .3), t, g, np.linspace(p0, p1, int(d*SR)), .8, seed); put("fx", crack(.12, seed+3, 700, .012), t, g-1, p0, .5, seed+3); put("fx", thump(88, 30, 1.0, .22, .06), t, g+1, p0)
# ---------------------------------------------------------------- 连续的：发动机、履带、风
def spread(key, n_, bus, base_, near, p_, v_, vk, seed, w=.6, rolloff=1.0, lpk=None, fadeio=.05):
    """一条循环声，按每个镜头里离车多远、开多快给音量；镜头切换处硬切（40 毫秒交叉）"""
    pass
def curve(s, xs): t = np.linspace(0, s["dur"], len(xs)); q = np.arange(int(s["dur"]*SR))/SR; return np.interp(q, t, xs)
LOOPS = {}; VG = dict(k01=-13, c01=8, s04=5, s02=3, s35=-3, s21=-3)      # 每镜车辆声单独加减：藏着的车熄着火；坦克连出来要有分量
def lp_(name, f):
    if name not in LOOPS: LOOPS[name] = f()
    return LOOPS[name]
def cabin(s, i):
    """态势图：车里的声音——风扇、闷着的发动机，图上每多一个标号轻轻响一下"""
    n = int(s["dur"]*SR); f = lp_("fan", lambda: loop(rec("G10-06", 3, 30, rate=0.7, hp=40, lp=900), 12)); eng = lp_("cab", lambda: loop(rec("G15-20", 11, 29, rate=.74, hp=30, lp=380), 12)); put("amb", fade(rn(f[:n], -31), .03, .04), s["t0"], 0, 0, .6); put("veh", fade(rn(eng[:n], -30), .03, .04), s["t0"], 0, 0, .4); put("amb", fade(flt(noise(s["dur"], 11+i), 900, 5200)*db(-52), .02, .03), s["t0"], 0, 0, .8)
    for j, t in enumerate([.25+.085*q for q in range(17)] if s["map"] == "m1" else [.25+.13*q for q in range(6)]): put("fx", fade(nz(flt(noise(.03, 700+j), 1800, 5200)*np.exp(-tt(.03)/.004)), .0004, .008), s["t0"]+t, -33-2*(j % 3), .15, .3, j)
    clank(s["t0"]+(1.9 if s["map"] == "m1" else 1.25), -31, .1, 1, 1.6, 6000, "cabin")
def vehicles():
    near = lp_("near", lambda: loop(rec("VEHMil_Army_tank", 10.5, 50, rate=.80, hp=30, lp=7000), 40)); far = lp_("far", lambda: loop(rec("G15-26", 11, 120, rate=.72, hp=30, lp=700), 60)); trk = lp_("trk", lambda: loop(rec("G15-24", 10, 45, rate=.86, hp=180, lp=8500), 40)); trk2 = lp_("trk2", lambda: loop(rec("G15-23", 12, 70, rate=.80, hp=120, lp=6000), 50)); idle = lp_("idle", lambda: loop(rec("G15-20", 30, 75, rate=.78, hp=30, lp=2600), 40)); sub = lp_("sub", lambda: flt(noise(40, 21), 28, 85)*(1+.5*np.sin(2*math.pi*np.cumsum(23+2*np.sin(tt(40)*.7))/SR)).astype(np.float32))
    near, far, trk, trk2, idle, sub = [rn(x, 0) for x in (near, far, trk, trk2, idle, sub)]
    for i, s in enumerate(SH):
        if s["map"]: cabin(s, i); continue
        n = int(s["dur"]*SR); mixd = np.zeros((2, n), np.float32); rs = np.random.RandomState(i+3)
        for uid, u in s["u"].items():
            d = np.array(u["d"]); v = np.array(u["v"]);
            if d.min() > 900: continue
            Tn = s["T0"]+np.linspace(0, s["dur"], len(d))*s["rate"]; live = np.ones(len(d)) if u["dead"] is None else np.clip((u["dead"]-Tn)/.6+1, 0, 1); dd = curve(s, np.maximum(d, 4)); vv = curve(s, v); pn = curve(s, u["p"]); lv = curve(s, live); g = lv*(7.0/np.maximum(dd, 6.5))**1.05; o = rs.randint(0, 18*SR); own = s["own"] == uid or (s["name"] == "s06" and uid == "101");
            def add(x, a): y = x[o:o+n]*a; mixd[0] += y*np.sqrt(np.clip((1-pn*.8)/2, 0, 1)).astype(np.float32); mixd[1] += y*np.sqrt(np.clip((1+pn*.8)/2, 0, 1)).astype(np.float32)
            f = np.clip(vv/8, 0, 1.2); wheel = u["kind"] in ("pantsir", "brdm2")
            add(near, g*(.03+.97*f**1.3)*db(-13)); add(idle, g*(1-.55*np.minimum(f, 1))*db(-24)); add(sub, g*(.22+.8*f)*db(-17))
            if not wheel: add(trk, g*f**1.4*db(-14)); add(trk2, g*f**1.2*db(-18))
            if own: add(near, lv*(.14+.6*f)*db(-22)); add(trk, lv*f*db(-25))
        if s["sight"]: mixd = np.stack([flt(c, 25, 260) for c in mixd])*db(-4)
        D = [min(u["d"]) for u in s["u"].values()]; x = fade(mixd, .03, .04); put("veh", np.tanh(x*db(VG.get(s["name"], 0))*1.2)/1.2, s["t0"], 0)
        mv = sum(1 for u in s["u"].values() if max(u["v"]) > 3 and 250 < min(u["d"]) < 2900)      # 远处一片低低的轰鸣
        if mv and not s["sight"]: put("veh", fade(far[i*SR % (20*SR):][:n]*db(-31+2.5*min(mv, 6)), .05, .05), s["t0"], 0, 0, .8, i)
        if s["sight"]:      # 车里：风扇、稳像、闷着的发动机
            f = lp_("fan", lambda: loop(rec("G10-06", 3, 30, rate=0.7, hp=40, lp=900), 12)); eng = lp_("cab", lambda: loop(rec("G15-20", 11, 29, rate=.74, hp=30, lp=380), 12)); red = s["sight"]["fam"] == "sosna"; put("amb", fade(rn(f[:n], -33), .02, .03), s["t0"], 0, 0, .6); put("veh", fade(rn(eng[:n], -31 if red else -30), .02, .03), s["t0"], 0, 0, .4); put("veh", fade(wet(rn(eng[:n], -33), "cabin", -4)[:, :n], .02, .03), s["t0"]); h = 118 if red else 100; put("amb", fade((np.sin(2*math.pi*h*tt(s["dur"]))*.5+np.sin(2*math.pi*h*4*tt(s["dur"]))*.16).astype(np.float32)*db(-43), .02, .03), s["t0"]); put("amb", fade(flt(noise(s["dur"], 11+i), 900, 5200)*db(-55), .02, .03), s["t0"], 0, 0, .8)
def wind():
    w = loop(rec("G55-13", 10.5, 63, hp=70, lp=5200), 90); w2 = loop(rec("G56-14", 5, 110, hp=90, lp=6500), 90); hi = loop(rec("R22-11", 9.3, 47, hp=60, lp=3800), 60); w, w2, hi = rn(w, 0), rn(w2, 0), rn(hi, 0)
    LV = dict(k01=(-22, "w"), p01=(-32, "w"), n02=(-28, "w"), n03=(-30, "w"), h01=(-29, "w"), h02=(-27, "hi"), h03=(-27, "w"), h04=(-29, "w"), h05=(-28, "hi"), h06=(-28, "w"), w01=(-30, "w"), c01=(-29, "w"), c02=(-32, "w"), s01=(-24, "hi"), s02=(-23, "w"), s04=(-26, "w"), s03=(-24, "w"), s05=(-31, "w"), s06=(-27, "w"), s08=(-27, "w"), s11=(-32, "w"), s13=(-31, "w"), s14=(-26, "hi"), s16=(-31, "w"), s18=(-31, "w"), s19=(-27, "hi"), s20=(-22, "hi"), s21=(-32, "w"), s22=(-30, "w"), s23=(-21, "hi"), s24=(-27, "w"), s26=(-30, "w"), s27=(-31, "w"), s29=(-29, "w"), s30=(-31, "w"), s31=(-29, "hi"), s32=(-30, "w"), s33=(-31, "w"), s35=(-26, "w"), s36=(-22, "w"))
    for i, s in enumerate(SH):
        if s["sight"] or s["map"]: continue
        g, k = LV.get(s["name"], (-30, "w")); n = int(s["dur"]*SR); a = {"w": w, "hi": hi}[k]; o = (i*7*SR) % (len(a)-n-1); put("amb", fade(a[o:o+n]*db(g), .06, .06), s["t0"], 0, -.25, .9, i); put("amb", fade(w2[(i*5*SR) % (len(w2)-n-1):][:n]*db(g-5), .06, .06), s["t0"], 0, .35, .9, i+50)
        if s["name"] in ("k01", "s02", "s06", "s36", "h03", "s35"): x = flt(noise(s["dur"], i), 3200, 10500); r = np.random.RandomState(i); q = np.interp(np.arange(len(x)), np.arange(0, len(x)+SR, SR//3), np.convolve(r.rand(len(np.arange(0, len(x)+SR, SR//3))+4), np.ones(3)/3, "same")[:len(np.arange(0, len(x)+SR, SR//3))]); put("amb", fade(rn(x*(q**2.2).astype(np.float32), -38), .1, .1), s["t0"], 0, .1, 1, i)      # 细沙贴着地面跑
def fires():
    """离得近的残骸：火在烧"""
    x = lp_("fire", lambda: rn(loop(rec("R09-60", 1, 8, .8, 60, 7000), 12), 0))
    for i, s in enumerate(SH):
        if s["sight"] or s["map"]: continue
        n = int(s["dur"]*SR); g = np.zeros(n)
        for k, (T0, how, P) in Q["dead"].items():
            if how == "mob": continue
            d, p = where(s, s["T0"], P)
            if d > 260 or s["T0"]+s["dur"] < T0+1 or s["T0"] > T0+1500: continue
            t = s["T0"]+np.arange(n)/SR*s["rate"]; g += np.clip((t-T0-.8)/3, 0, 1)*(9.0/max(d, 7))
        if g.max() > .01: put("fx", fade((x[:n]*np.minimum(g, 1.2)).astype(np.float32), .04, .05), s["t0"], -21, 0, .7, i)
def aircraft():
    for i, s in enumerate(SH):
        for k, a in s["air"].items():
            n = int(s["dur"]*SR); d = curve(s, np.maximum(a["d"], 6)); p = curve(s, a["p"]); t = np.arange(n)/SR
            if k == "DRONE":
                if s["T0"] > Q["drhit"]+20: continue
                T = s["T0"]+t*s["rate"]; ph = 2*math.pi*np.cumsum(np.where(T < Q["drhit"], 98.0, 98*np.exp(-(T-Q["drhit"])/1.1))*(1+.004*np.sin(t*7)))/SR; x = sum(np.sin(ph*h+h*h*.7)/h**.85 for h in range(1, 22))*(.8+.2*np.sin(ph/3)); y = flt(nz(x.astype(np.float32)), 70, 2600)+flt(noise(s["dur"], 61), 200, 3800)[:n]*.10; g = np.clip(26.0/d, 0, 1.1)*np.where(T < Q["drhit"], 1, .5*np.exp(-(T-Q["drhit"])/1.6)); put("fx", fade((y*g).astype(np.float32), .05, .06), s["t0"], -17, p, .5, i)
            else:
                x = lp_("heliA", lambda: rn(loop(rec("G36-20", 30, 39, .86, 35, 7500), 14), 0)); y = lp_("heliB", lambda: rn(loop(rec("G36-22", 7, 50, .80, 35, 6000), 14), 0)); j = {"Z1": 0, "Z2": 1, "Z3": 2, "Z4": 3, "KA1": 4, "KA2": 5}[k]; ph = 2*math.pi*(13.6+.5*j+(3.2 if j > 3 else 0))*t+j; ch = np.maximum(0, np.sin(ph))**6; g = np.clip(24.0/d, 0, 1.3); T = s["T0"]+t*s["rate"]; g = g*np.where(T < Q["kadown"], 1, np.exp(-(T-Q["kadown"])/1.2)) if k == "KA1" else g; put("fx", fade(((x if j % 2 == 0 else y)[j*SR//3:][:n]*g).astype(np.float32), .05, .06), s["t0"], -7-(j % 4)*1.5, p, .6, 5+j); put("fx", fade((nz((flt(noise(s["dur"], 111+j), 45, 520)[:n]*ch).astype(np.float32))*g).astype(np.float32), .05, .06), s["t0"], -4-(j % 4)*1.5, p, .5, 7+j)
# ---------------------------------------------------------------- 按时间表放
def battle():
    for i, e in enumerate(Q["ev"]):
        for s in shots_at(e["T"], 0.05):
            if s["name"] == "s09" and e["who"] != "101": continue
            gun(s, e["T"], e["muz"], i, bool(s["sight"]) and s["sight"]["uid"] == e["who"])
        for s in shots_at(e["Th"], 0.05): (sandhit(s, e["Th"], e["hit"], i+5) if e["res"] == "sand" else armor(s, e["Th"], e["hit"], i+5, e["res"]))
    for k, (T0, how, P) in Q["dead"].items():
        if how == "cook":
            if k in Q.get("land", {}):      # 炮塔砸回地上
                T1, P1 = Q["land"][k]
                for s in shots_at(T1, .05):
                    if not s["sight"]: d, p = where(s, T1, P1); t = s["t0"]+T1-s["T0"]+d/C; q = D01(d); put("fx", thump(58, 24, 1.0, .20, .05), t, -4-16*q, p); clank(t, -11-16*q, p, 9, .42, 3800); clank(t+.39, -17-16*q, p, 4, .5, 4200)
            for s in shots_at(T0, .05):
                if not s["sight"]: cook(s, T0, P, len(k)*3+int(T0) % 7)
                else: d, p = where(s, T0, P); t = s["t0"]+T0-s["T0"]+d/C; inside(lambda: boom(t, 1.5, 1.0, p, 3, -1)) if d < 1200 else None
    s = at("s13")      # 两公里外的命中，声音六秒后才到：落在后面的镜头里，低低的一片
    for j, T in enumerate((1.24, 1.32, 1.33, 1.75)): t = s["t0"]-s["T0"]+T+2000/C; boom(t, 1.3, 1.0, .12*(j-1.5), j+9, -5)
    # 烟幕弹
    for nm, us in (("s11", (("R2", 18), ("R4", 95))),):
        s = at(nm)
        for u, d0 in us:
            T0 = Q["smoke"][u][0]
            for i in range(12):
                t = s["t0"]+T0-s["T0"]+.035*(i % 6)+d0/C; p = .1+.05*i; g = -15-14*(d0 > 50); put("fx", fade(nz(flt(noise(.16, 40+i), 140, 1600)*np.exp(-tt(.16)/.028)), .001, .03), t, g, p, .3, i); put("fx", thump(150, 60, .2, .05, .03), t, g-2, p); t2 = t+.72+((i*.37) % 1)*.22; put("fx", fade(nz(flt(noise(.3, 60+i), 260, 5200)*np.exp(-tt(.3)/.035)), .0008, .05), t2, g-2-(i % 3), .3+.05*i, .5, i); put("fx", wet(nz(flt(noise(.3, 60+i), 260, 2400)*np.exp(-tt(.3)/.035)), "desert", g-14), t2)
        put("fx", fade(nz(rec("R17-01", 1, 5.2, .8, 700, 7000)), .25, 1.4), s["t0"]+3.0, -27, .3, .9, 5)
    s = at("s11"); boom(s["t0"]+3.56-s["T0"]+.05, 1.25, .16, .55, 321, -1); clank(s["t0"]+3.56-s["T0"]+.1, -15, .5, 8, .5, 5000)      # 头车的弹药又炸了一次，就在镜头背后
    # 铠甲箱里的导弹跟着炸
    s = at("p01"); t0 = s["t0"]+1.36-s["T0"]+.06
    for i, (a, g) in enumerate(((0.0, 1.0), (.24, -3), (.55, 0), (1.0, -3))): boom(t0+a, 1.0-.08*i, .06, -.2+.15*i, 310+i, g, sand_=False); clank(t0+a+.03, -11, .1*i, 8, .5, 5000)
    for i, a in enumerate((.30, .80)): put("fx", fade(tubefire(1.7, 330+i, 220, 3800, .02, .9)*(1+.4*np.sin(2*math.pi*9*tt(1.7))).astype(np.float32), .004, .3), t0+a, -10-3*i, np.linspace(-.1, .7-1.2*i, int(1.7*SR)), .7, i)
    s = at("s26"); t0 = s["t0"]+233.04-s["T0"]+120/C      # 第二辆：被炮弹直接命中，一百二十米外
    for i, (a, g) in enumerate(((0.0, 1.5), (.24, -2), (.55, 1), (1.0, -2))): boom(t0+a, 1.25-.08*i, .12, -.35+.08*i, 340+i, g, sand_=False); clank(t0+a+.03, -14, -.3, 8, .5, 5000)
    for i, a in enumerate((.30, .80)): put("fx", fade(tubefire(1.7, 350+i, 220, 3400, .02, .9)*(1+.4*np.sin(2*math.pi*9*tt(1.7))).astype(np.float32), .004, .3), t0+a, -13-3*i, np.linspace(-.3, .6-.9*i, int(1.7*SR)), .7, i)
    s = at("h05"); t = s["t0"]+Q["kadown"]-s["T0"]+210/C      # 上旋翼甩出去：一圈一圈的呼呼声越来越慢；尾梁断开的撕裂声
    x = nz(flt(noise(2.3, 361), 110, 950)); q = np.arange(len(x))/SR; put("fx", fade((x*(.5+.5*np.sin(2*math.pi*(15.3*q-2.1*q*q)))**3*np.exp(-q/1.0)).astype(np.float32), .02, .5), t+.22, -13, np.linspace(0, .35, len(x)), .6, 5); clank(t+.04, -9, .1, 9, .5, 4600); clank(t+.30, -13, .2, 8, .5, 5200); clank(t+.95, -18, .3, 6, .5, 5200)
    # 防空弹离筒、打中侦察机
    s = at("s22")
    for i, T0 in enumerate(Q["sam"]):
        d, p = where(s, T0, [-600, 2690, 4]); t = s["t0"]+T0-s["T0"]
        if t < s["t0"]+s["dur"]: rush(t+d/C, 3.2, p, p-.25, -1.5-i, 160+i*7, 1.0, .75); clank(t+.02, -16, p, 2, .6, 6000)
    s = at("s23"); t = s["t0"]+Q["drhit"]-s["T0"]; rush(t-1.05, 1.1, .5, .1, -13, 175, 1.6, 1.4); whoosh(t-.55, .58, 500, 5200, -10, .5, 0, 176, .95); boom(t+.06, 1.15, .10, 0, 5, 1.0, sand_=False); clank(t+.08, -10, 0, 8, .5, 6000); clank(t+.55, -17, -.3, 7, .5, 5000); put("fx", fade(grains(1.6, 160, 177, 1500, 9000, [(0, .3), (.2, 1), (1.6, 0)]), .01, .5), t+.12, -16, 0, 1)
    # 炮弹落下：每一处、每个看得见的镜头
    for i, (T0, x, y, k) in enumerate(Q["arty"]):
        for s in shots_at(T0, .05):
            if s["sight"] or s["map"]: continue
            d, p = where(s, T0, [x, y, 3])
            if d > 900: continue
            t = s["t0"]+T0-s["T0"]; q = D01(d); whoosh(t-.62, .66, 900, 300, -15-8*q, p*.6, p, 200+i, .92); boom(t+d/C*.55, 1.15*k, max(q*.8, .12), p, 210+i, .5-3*q)
    # 红旗-17：车顶一弹、十几米高点火；卡-52 中弹
    s = at("h03")
    for i, (T0, P, T1) in enumerate(Q["hq"]):
        d, p = where(s, T0, P); t = s["t0"]+T0-s["T0"]+d/C; put("fx", thump(118, 34, .9, .16, .05), t, -4, p); put("fx", fade(nz(flt(noise(.7, 340+i), 90, 2600)*np.exp(-tt(.7)/.11)), .002, .2), t, -9, p, .5, i); clank(t, -15, p, 2, .55, 5000)
        if t+.72 < s["t0"]+s["dur"]: rush(t+.74, 2.8, p, p-.45, -2.0, 350+i*7, 1.15, .8)
    s = at("h05"); d, p = where(s, Q["kadown"], Q["kapos"]); t = s["t0"]+Q["kadown"]-s["T0"]; whoosh(t-.60, .64, 520, 4800, -12, -.6, p, 360, .95); boom(t+d/C*.4, 1.2, .16, p, 361, 1.0, sand_=False); clank(t+d/C*.4+.05, -11, p, 8, .5, 6000); put("fx", fade(nz(flt(noise(3.0, 362), 60, 900)*(1+.7*np.sin(2*math.pi*np.cumsum(np.linspace(9, 4, 3*SR))/SR))).astype(np.float32)*np.interp(tt(3.0), [0, .3, 3], [0, 1, .2]).astype(np.float32), .05, .6), t+.35, -15, p, .6)
    T1 = Q["hq"][1][2]; t = s["t0"]+T1-s["T0"]
    if t < s["t0"]+s["dur"]: d, p = where(s, T1, Q["hq2"]); boom(t+d/C*.5, .9, .55, p, 365, -5)
    # 反坦克导弹：发射、飞来、打中
    for i, (T0, Th, m, q, at_) in enumerate(Q["msl"]):
        for s in shots_at(T0, .02):
            if s["sight"] or s["map"]: continue
            d, p = where(s, T0, m)
            if d < 400: rush(s["t0"]+T0-s["T0"]+d/C, 2.4, p, p-.35, -4-10*D01(d), 230+i*5, 1.3, .55)
        for s in shots_at(Th, .02):
            if s["sight"] or s["map"]: continue
            d, p = where(s, Th, q)
            if d < 700: t = s["t0"]+Th-s["T0"]; whoosh(t-.9, .95, 420, 2600, -12-8*D01(d), .2, p, 240+i, .97); boom(t+d/C*.4, 1.2, max(.10, D01(d)*.7), p, 12+i, 1.0); clank(t+d/C*.4+.02, -11-6*D01(d), p, 8, .5, 5000)
    # BMPT 的点射
    s = at("s33")
    for a, b in Q["burst"]:
        if a > s["T0"]+s["dur"]: continue
        for i in range(int((b-a)*9.5)):
            T0 = a+i/9.5; t = s["t0"]+T0-s["T0"]
            if t > s["t0"]+s["dur"]: break
            t += .42; put("fx", crack(.06, 250+i, 700, .006), t, -13, -.45, .3, i); put("fx", thump(140, 55, .2, .045, .025), t, -11, -.45); put("fx", fade(nz(flt(noise(.25, 270+i), 120, 2200)*np.exp(-tt(.25)/.03)), .0006, .05), t, -12, -.45, .4, i)
        put("fx", wet(nz(flt(noise(b-a, 290), 80, 900)), "desert", -21), s["t0"]+a-s["T0"]+.42)
    # 炮长镜里：换倍率、测距
    for s in SH:
        if not s["sight"]: continue
        for T0 in Q["lase"].get(s["name"], ()):
            if not s["T0"] <= T0 <= s["T0"]+s["dur"]: continue
            t = s["t0"]+T0-s["T0"]; beep(t, 1320, .045, -31); beep(t+.09, 1760, .13, -30)
        z = {"s07": 2.2, "s12": .8}.get(s["name"])
        if z: whoosh(s["t0"]+z-.05, .22, 500, 3600, -27, -.2, .2, 300, .6); clank(s["t0"]+z, -25, 0, 0, 1.3, 6000, "cabin"); clank(s["t0"]+z+.12, -28, .1, 1, 1.5, 7000, "cabin")
        if s["name"] != "s09": put("veh", fade(nz(rec("MOTRSrvo", 10.0, 10.0+1.3, .62, 110, 5200)), .15, .25), s["t0"]+.5, -31, 0, .4, 3)
def mus():
    """配乐：只有低音和脉冲；第一轮炮响之前收干净，让炮声自己说话"""
    def cue(k, m0, t0, a, b, pts, lv, tail=None):
        f = sorted(glob.glob(f"{A}/mus/{k}_s*.wav")); pk = json.load(open(A+"/mus/pick2.json")) if os.path.exists(A+"/mus/pick2.json") else {}
        if not f: print("缺配乐", k); return
        x, r = sf.read(f"{A}/mus/{pk[k]}.wav" if k in pk else f[0], dtype="float32"); x = x.T; n = int((b-a)*SR); i = max(0, int((m0+a-t0)*SR)); L = x.shape[1]; y = np.zeros((2, n), np.float32); j = 0; xf = int(2.5*SR)
        while j < n:       # 不够长：首尾交叉接一遍
            m = min(L-i, n-j); q = x[:, i:i+m].copy()
            if j > 0: w = min(xf, m); q[:, :w] *= np.sin(np.linspace(0, math.pi/2, w))
            if j+m < n and m > xf: q[:, -xf:] *= np.cos(np.linspace(0, math.pi/2, xf))
            y[:, j:j+m] += q; j += max(m-xf if j+m < n else m, SR); i = int(3*SR)
        l = lufs(y)[0]; y = y*db(lv-l)*env(pts, n/SR+.01, a)[:n]; put("mus", fade(y, .02, .04), a)
        if tail is not None: put("mus", wet(y[:, -int(1.2*SR):], "hall", tail), b-1.2)
    t = {s["name"]: s["t0"] for s in SH}; fire = t["s08"]-at("s08")["T0"]
    cue("wait2", 2, 0, 0, fire-.35, [(0, -30), (3, -5), (t["m1"], -3), (t["s05"], -3), (t["s07"], 0), (fire-1.1, 1), (fire-.36, -26)], -24)
    cue("fight2", 6, t["s11"], t["s11"], t["s15"]+1, [(t["s11"], -8), (t["s11"]+2, 0), (t["n02"], 0), (t["s14"], 1), (t["s15"], -6), (t["s15"]+1, -30)], -21)
    cue("stalk2", 2, t["s15"], t["s15"], t["n03"]+.2, [(t["s15"], -12), (t["s15"]+1.5, 0), (t["n03"]+.2, 1)], -25)
    cue("fight2", 24, t["n03"], t["n03"]-.3, t["h06"]+3.4, [(t["n03"]-.3, -14), (t["n03"]+1, -3), (t["s19"], -5), (t["h01"], -3), (t["h03"], 0), (t["h05"], 0), (t["h06"], -5), (t["h06"]+3.4, -24)], -22)
    e28 = t["s28"]+324.0-at("s28")["T0"]
    cue("stalk2", 14, t["s20"], t["s20"]-1, e28, [(t["s20"]-1, -26), (t["s20"]+1, -3), (t["s22"], 0), (t["s22"]+3.3, -9), (t["s26"], -8), (t["s27"], -2), (t["s28"], 0), (e28-.6, 1), (e28, -28)], -23)
    cue("fight2", 20, t["w01"], t["w01"]-.5, t["s34"]+4.4, [(t["w01"]-.5, -20), (t["w01"]+1, -3), (t["s32"], 0), (t["c01"], 1), (t["s33"], 0), (t["s34"], -7), (t["s34"]+4.4, -24)], -21, -8)
    cue("fight2", 6, t["c02"], t["c02"]-.6, t["s35"]+1.5, [(t["c02"]-.6, -20), (t["c02"], 0), (t["s35"], -4), (t["s35"]+1.5, -26)], -21, -8)
    cue("after2", 1, t["s35"], t["s35"]-.5, TT-.3, [(t["s35"]-.5, -30), (t["s35"]+1.8, -3), (t["s36"]+2, 0), (TT-TITLE+1, 0), (TT-.4, -30)], -22)
def main(out, stems=False, nomus=False):
    wind(); vehicles(); fires(); aircraft(); battle(); (None if nomus else mus()); s0 = Q["total"]; put("fx", thump(60, 26, 2.6, .8, .2), s0+.95, -13); n = int(TT*SR)
    e = np.interp(np.arange(M.N)/SR, [0, 1.2, s0-1.6, s0+.2], [0, 1, 1, 0]).astype(np.float32)
    for k in ("amb", "veh"): M.BUS[k] *= e
    B = {k: v[:, :n] for k, v in M.BUS.items()}; fxl = mav((B["fx"]**2).mean(0), .12*SR); duck = np.clip(1-1.3*np.sqrt(np.maximum(fxl, 0)), .32, 1).astype(np.float32); B["mus"] = B["mus"]*duck; B["amb"] = B["amb"]*np.clip(duck*1.15, 0, 1); x = sum(B.values()); l = lufs(x)[0]; x = x*db(-15.0-l); x, gr = limit(x, -1.2); print("响度", round(l, 1), "→", round(lufs(x)[0], 1), "限幅", round(gr, 1), "峰", round(20*math.log10(np.abs(x).max()), 2)); sf.write(out, x.T, SR, subtype="PCM_24")
    if stems: [sf.write(out[:-4]+f"_{k}.wav", (v*db(-15.0-l)).T, SR, subtype="PCM_24") for k, v in B.items()]
if __name__ == "__main__": main(sys.argv[1], "stems=1" in sys.argv, "nomus=1" in sys.argv)
