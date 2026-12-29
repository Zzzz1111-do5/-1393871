"""把第二部片子的画面时间、机位、每辆车离镜头多远、每一声炮从哪来，导成 JSON 给混音用（混音的 Python 里没有 bpy）。
FILM=… python cues.py out.json"""
import bpy, sys, os, json, math, numpy as np; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import shots2, battle as B, fx2
from battle import UN, EV
R = 6.0; F3 = lambda p: [round(float(x), 1) for x in p]; o = dict(rate=R, shots=[], ev=[], sam=B.SAM, arty=B.ARTY, helo=B.HELO, drhit=B.DRHIT, burst=B.BURST, lase=fx2.LASE, kadown=B.KADOWN, kapos=F3(UN["KA1"].p(B.KADOWN)), hq=[[B.HQ[0], F3(fx2.msl_hq(0).P(0)), B.KADOWN], [B.HQ[1], F3(fx2.msl_hq(1).P(0)), B.HQ2[0]]], hq2=F3(fx2.msl_hq(1).P(99)), msl=[[e["T"], e["Th"], F3(e["muz"]), F3(e["hit"]), e["at"]] for e in B.MSL], smoke={k: u.smoke for k, u in UN.items() if getattr(u, "smoke", None)}); t0 = 0.0
def rel(C, p): d = np.asarray(p, float)-C[:3, 3]; r = float(np.linalg.norm(d)); return round(r, 1), round(float(d@C[:3, 0])/max(r, 1e-6), 3), round(float(-(d@C[:3, 2]))/max(r, 1e-6), 3)
for k in shots2.ORDER:
    S = shots2.SH[k]; n = max(2, int(S.dur*R)+1); ts = np.linspace(0, S.dur-1e-3, n); C = [np.array(S.cam(t)[0]) for t in ts]; q = dict(name=k, t0=round(t0, 3), dur=S.dur, T0=S.T0, rate=S.rate, sight=S.sight and dict(fam=S.sight["fam"], uid=S.sight["uid"]), own=S.own, u={}, air={}, map=S.map)
    if S.map: q["cam"] = [[0, 0, 0]]; q["right"] = [[1, 0, 0]]; o["shots"].append(q); t0 += S.dur; continue
    for uid, u in UN.items():
        if hasattr(u, "legs"):
            G = [u.gnd(S.T(t)) for t in ts]; P = [rel(c, (g[0], g[1], g[3]+1.2)) for c, g in zip(C, G)]
            if min(p[0] for p in P) > 1500: continue
            q["u"][uid] = dict(d=[p[0] for p in P], p=[p[1] for p in P], v=[round(abs(u.v(S.T(t))), 2) for t in ts], dead=u.dead[0] if u.dead else None, kind=u.kind)
        elif uid in ("DRONE", "Z1", "Z2", "Z3", "Z4", "KA1", "KA2"):
            if (uid[0] == "Z" and not 330 < S.T(S.dur) < 420) or (uid[0] == "K" and not 78 < S.T(S.dur) < 112): continue
            P = [rel(c, np.array(u.pose(S.T(t)))[:3, 3]) for c, t in zip(C, ts)]
            if min(p[0] for p in P) < 2500: q["air"][uid] = dict(d=[p[0] for p in P], p=[p[1] for p in P])
    q["cam"] = [[round(float(x), 2) for x in c[:3, 3]] for c in C[:: max(1, n//8)]]; q["right"] = [[round(float(x), 3) for x in c[:3, 0]] for c in C[:: max(1, n//8)]]; o["shots"].append(q); t0 += S.dur
for e in EV: o["ev"].append(dict(T=e["T"], Th=e["Th"], who=e["who"], at=e["at"] if isinstance(e["at"], str) else None, res=e["res"], muz=[round(float(x), 1) for x in e["muz"]], hit=[round(float(x), 1) for x in e["hit"]]))
o["dead"] = {k: [u.dead[0], u.dead[1], [round(float(x), 1) for x in u.pos(u.dead[0])]] for k, u in UN.items() if getattr(u, "dead", None)}; o["land"] = {k: [round(u.dead[0]+B.tossdata(u)["tl"], 3), [round(float(x), 1) for x in B.tossdata(u)["at"]]] for k, u in UN.items() if getattr(u, "dead", None) and u.dead[1] == "cook"}; o["total"] = t0; json.dump(o, open(sys.argv[1], "w")); print("镜头", len(o["shots"]), "事件", len(o["ev"]), "总长", round(t0, 2))
