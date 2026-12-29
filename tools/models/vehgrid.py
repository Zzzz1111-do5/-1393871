"""带刻度的三视图：给载具加细节时定位置用（单位米，x 右、y 上、z 前为负——和模型坐标一样，只是除以 2.8）。
  python vehgrid.py ztz99a2 输出.jpg [views=top,left,front,rear,right] [w=1500] [box=x0,x1,y0,y1,z0,z1] [g=Turret] [det=1]"""
import sys, os, re, numpy as np, numba as nb, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import embed as e
S = 1/2.8
@nb.njit(cache=True)
def ras(X, Y, Z, C, img, zb):
    H, W = zb.shape
    for i in range(X.shape[0]):
        x0, x1, x2 = X[i]; y0, y1, y2 = Y[i]; d = (x1-x0)*(y2-y0)-(x2-x0)*(y1-y0)
        if abs(d) < 1e-9: continue
        for y in range(max(0, int(min(y0, y1, y2))), min(H-1, int(max(y0, y1, y2))+1)+1):
            for x in range(max(0, int(min(x0, x1, x2))), min(W-1, int(max(x0, x1, x2))+1)+1):
                a = ((x1-x)*(y2-y)-(x2-x)*(y1-y))/d; b = ((x2-x)*(y0-y)-(x0-x)*(y2-y))/d; c = 1-a-b
                if a < -1e-4 or b < -1e-4 or c < -1e-4: continue
                z = a*Z[i, 0]+b*Z[i, 1]+c*Z[i, 2]
                if z > zb[y, x]: zb[y, x] = z; img[y, x] = C[i]
VIEW = dict(top=(0, 2, 1, 1, 1, 1), left=(2, 1, 0, 1, -1, -1), right=(2, 1, 0, -1, -1, 1), front=(0, 1, 2, -1, -1, -1), rear=(0, 1, 2, 1, -1, 1))      # 横轴、竖轴、深度轴、各自正负
def model(key, det=False):
    kind = "veh"; info = e.meta(kind)["m"][key]; b, mats = e.load_glb(e.glb_of(kind, key)); P = []; G = []
    for nm, ps in b.items():
        p = info["parts"].get(nm.split("__", 1)[1]) if "__" in nm else None
        if p is None or p.get("old") or p.get("k") in ("cav", "int", "inside", "era"): continue
        for q in ps: F = q["F"]; P.append(q["P"][F]); G += [p.get("g", "")]*len(F)
    return info, np.concatenate(P)*S, np.array(G)
def view(P, name, w, box, G=None, ex=None):
    a, b, c, sa, sb, sc = VIEW[name]; n = np.cross(P[:, 1]-P[:, 0], P[:, 2]-P[:, 0]); n /= np.linalg.norm(n, axis=1, keepdims=True)+1e-12; lo, hi = box; k = (w-60)/(hi[a]-lo[a]); h = int((hi[b]-lo[b])*k)+60; img = np.full((h, w, 3), 235, np.uint8); zb = np.full((h, w), -1e9)
    X = 40+((P[..., a]-lo[a]) if sa > 0 else (hi[a]-P[..., a]))*k; Y = 20+((P[..., b]-lo[b]) if sb > 0 else (hi[b]-P[..., b]))*k; Z = P[..., c]*sc
    L = np.array([0.35, 0.75, -0.55]); L /= np.linalg.norm(L); s = np.abs(n@L)*0.55+0.35+0.10*n[:, 1]; col = np.clip(np.stack([s*205, s*215, s*225], 1), 0, 255)
    if ex is not None: col[ex] = np.clip(np.stack([s[ex]*90, s[ex]*150, s[ex]*255], 1), 0, 255)
    ok = ((P.max(1) > lo) & (P.min(1) < hi)).all(1); ras(X[ok], Y[ok], Z[ok], col[ok].astype(np.uint8), img, zb)
    st = 0.5 if hi[a]-lo[a] > 3.2 else 0.2 if hi[a]-lo[a] > 1.2 else 0.1
    for v in np.arange(np.ceil(lo[a]/st)*st, hi[a], st): x = int(40+((v-lo[a]) if sa > 0 else (hi[a]-v))*k); cv2.line(img, (x, 20), (x, h-40), (150, 90, 40) if abs(v) < 1e-6 else (190, 170, 150), 1); cv2.putText(img, f"{v:.1f}", (x-12, h-24), 0, 0.42, (0, 0, 160), 1, cv2.LINE_AA)
    for v in np.arange(np.ceil(lo[b]/st)*st, hi[b], st): y = int(20+((v-lo[b]) if sb > 0 else (hi[b]-v))*k); cv2.line(img, (40, y), (w-20, y), (150, 90, 40) if abs(v) < 1e-6 else (190, 170, 150), 1); cv2.putText(img, f"{v:.1f}", (4, y+4), 0, 0.42, (0, 0, 160), 1, cv2.LINE_AA)
    cv2.putText(img, f"{name}  -> {'xyz'[a]}  ^ {'xyz'[b]}", (50, 16), 0, 0.5, (0, 0, 0), 1, cv2.LINE_AA); return img
if __name__ == "__main__":
    key, out = sys.argv[1:3]; o = dict(a.split("=", 1) for a in sys.argv[3:]); info, P, G = model(key); ok = np.ones(len(P), bool)
    if "g" in o: ok = np.array([re.match(o["g"], g) is not None for g in G])
    if "hide" in o: ok &= np.array([re.match(o["hide"], g) is None for g in G])
    P = P[ok]; lo, hi = P.reshape(-1, 3).min(0)-0.05, P.reshape(-1, 3).max(0)+0.05
    if "box" in o: q = [float(x) if x else None for x in o["box"].split(",")]; lo = np.array([lo[i] if q[2*i] is None else q[2*i] for i in range(3)]); hi = np.array([hi[i] if q[2*i+1] is None else q[2*i+1] for i in range(3)])
    I = [view(P, v, int(o.get("w", 1500)), (lo, hi)) for v in o.get("views", "top,left").split(",")]; w = max(i.shape[1] for i in I); cv2.imwrite(out, np.vstack([cv2.copyMakeBorder(i, 0, 0, 0, w-i.shape[1], cv2.BORDER_CONSTANT, value=(255, 255, 255)) for i in I]), [1, 88]); print(key, "组", sorted(set(G))[:40], "范围", lo.round(2), hi.round(2))
