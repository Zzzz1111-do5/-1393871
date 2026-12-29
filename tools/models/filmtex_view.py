"""看烘好的贴图模型：软件渲染，光照照游戏里阿哈加尔白天那一套（太阳影子、法线贴图、粗糙度反光都有）。
  python filmtex_view.py out.jpg veh_ztz99a2 [yaw=35 pitch=12 dist=1 w=1280 h=720 turret=0 at=x,y,z fov=30 cols=2 yaws=a/b]；名字前面加 orig: = 原模型原贴图"""
import sys, os, re, numpy as np, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import embed as e, embed_view as v, filmtex as ft
def film(name):
    d = f"{ft.OUT}/{name}"; b, mats = e.load_glb(d + "/model.glb"); sz = cv2.imread(d + "/c.jpg").shape[0]; L = lambda f, c=True: cv2.resize(cv2.imread(f"{d}/{f}.jpg", 1 if c else 0), (sz, sz), interpolation=cv2.INTER_LINEAR); c = e.srgb2lin(L("c")[..., ::-1].astype(np.float32) / 255); n = L("n")[..., ::-1].astype(np.float32) / 127.5 - 1; r = L("r", False).astype(np.float32)[..., None] / 255; m = L("m", False).astype(np.float32)[..., None] / 255; T = np.concatenate([c, n, r, m], 2); kind, key = name.split("_", 1); info = e.meta(kind)["m"][ft.SAME.get(key, (key,))[0]]; out = []
    for nm, ps in b.items():
        p = info["parts"].get(nm.split("__", 1)[1], {})
        if p.get("k") in ("cav", "int", "era"): continue
        for q in ps: F = q["F"]; out.append(dict(P=q["P"][F], N=q["N"][F], UV=q["UV"][F], g=p.get("g", ""), tex=q["mat"] == 0, rgb=mats[q["mat"]]["rgb"], a=p.get("a")))
    return info, T, out
def mips(T):
    r = [T]
    while T.shape[0] > 8: T = cv2.resize(T[..., :4], None, fx=.5, fy=.5, interpolation=cv2.INTER_AREA), cv2.resize(T[..., 4:], None, fx=.5, fy=.5, interpolation=cv2.INTER_AREA); T = np.concatenate(T, 2); r.append(T)
    return r
def render(name, w=1280, h=720, yaw=35, pitch=12, dist=1.0, turret=0, at=None, fov=30, sun=(58, 21), ss=2, show=None):
    info, T, B = film(name); M = mips(T); piv = e.vec(info["tur"]) if info.get("tur") else np.zeros(3); op = [b for b in B if b["a"] is None]
    for b in B:
        if turret and re.match(r"^(Turret|Gun|Rws)", b["g"]): b["P"] = e.rotY(b["P"], piv, turret); b["N"] = e.rotY(b["N"], np.zeros(3), turret)
    P = np.concatenate([b["P"] for b in op]); N = np.concatenate([b["N"] for b in op]); UV = np.concatenate([b["UV"] if b["tex"] else b["UV"] * 0 - 1 for b in op]); C = np.concatenate([np.broadcast_to(b["rgb"], b["P"].shape) for b in op]); lo, hi = P.reshape(-1, 3).min(0), P.reshape(-1, 3).max(0); cen = (lo + hi) / 2 if at is None else np.array(at, float); R = np.linalg.norm(hi - lo) / 2; D = R / np.tan(np.radians(fov / 2)) * dist * 0.92
    # 切线：按贴图坐标算
    d1, d2 = P[:, 1] - P[:, 0], P[:, 2] - P[:, 0]; u1, u2 = UV[:, 1] - UV[:, 0], UV[:, 2] - UV[:, 0]; det = u1[:, 0] * u2[:, 1] - u2[:, 0] * u1[:, 1]; det = np.where(np.abs(det) < 1e-14, 1, det)[:, None]; tu = (d1 * u2[:, 1:] - d2 * u1[:, 1:]) / det; tv = -(d2 * u1[:, :1] - d1 * u2[:, :1]) / det; tu /= np.linalg.norm(tu, axis=1, keepdims=True) + 1e-12; tv /= np.linalg.norm(tv, axis=1, keepdims=True) + 1e-12
    a, b = np.radians(yaw), np.radians(pitch); fw = -np.array([np.sin(a) * np.cos(b), np.sin(b), -np.cos(a) * np.cos(b)]); eye = cen - fw * D; rt = np.cross(fw, [0, 1, 0]); rt /= np.linalg.norm(rt); up = np.cross(rt, fw); W, H = w * ss, h * ss; f = W / 2 / np.tan(np.radians(fov / 2)) / (W / H if W < H else 1); sa, se = np.radians(sun[0]), np.radians(sun[1]); sd = np.array([np.sin(sa) * np.cos(se), np.sin(se), -np.cos(sa) * np.cos(se)]); sr = np.cross(sd, [0, 1, 0]); sr /= np.linalg.norm(sr); su = np.cross(sr, sd); SM = 2048; sc = SM / (R * 3.2); g = lo[1]
    def proj(V): q = V - eye; z = q @ fw; return np.stack([W / 2 + f * (q @ rt) / z, H / 2 - f * (q @ up) / z, 1 / np.maximum(z, 1e-3) * (z > 0.05)], -1)
    def sproj(V): q = V - cen; return np.stack([SM / 2 + (q @ sr) * -sc, SM / 2 - (q @ su) * sc, 500 + (q @ sd)], -1)
    Zs = np.zeros((SM, SM)); dm = np.zeros((SM, SM, 1)); s1 = sproj(P); z3 = np.zeros((len(P), 3, 1)); v.raster(s1, Zs, None, z3, None, dm, SM, SM, False); v.raster(s1[:, ::-1], Zs, None, z3, None, dm, SM, SM, False)
    Z = np.zeros((H, W)); k = 18; buf = np.zeros((H, W, k)); rep = lambda x: np.repeat(x[:, None], 3, 1); gc = v.rgb(224, 186, 130) * .69; BB = R * 14; q = np.linspace(-BB, BB, 97); X, Y = np.meshgrid(q, q); G = np.stack([X + cen[0], np.full_like(X, g), Y + cen[2]], -1); q = np.stack([G[:-1, :-1], G[1:, :-1], G[1:, 1:], G[:-1, 1:]], 2).reshape(-1, 4, 3); gp = q[:, [[0, 1, 2], [0, 2, 3]]].reshape(-1, 3, 3); o3 = np.ones_like(gp); lod = np.zeros((len(P), 3, 1)); lod[:] = (np.linalg.norm(u1, axis=1) / (np.linalg.norm(d1, axis=1) + 1e-9))[:, None, None]
    v.raster(proj(gp), Z, None, np.concatenate([o3 * [0, 1, 0], gp, o3[..., :2] * -1, o3 * gc, o3 * [1, 0, 0], o3 * [0, 0, -1], o3[..., :1]], -1), None, buf, W, H, True); v.raster(proj(P), Z, None, np.concatenate([N, P, UV, C, rep(tu), rep(tv), lod], -1), None, buf, W, H, True)
    hit = Z > 0; j = np.where(hit); bf = buf[j]; n = bf[:, :3] / (np.linalg.norm(bf[:, :3], axis=1, keepdims=True) + 1e-9); p = bf[:, 3:6]; uv = bf[:, 6:8]; al = bf[:, 8:11].copy(); ro = np.full(len(p), 0.85); me = np.zeros(len(p)); tx = uv[:, 0] >= 0; px = bf[:, 17] * M[0].shape[0] / (f * Z[j]); lv = np.clip(np.log2(np.maximum(px, 1)) - 0.3, 0, len(M) - 1.01); s = np.zeros((tx.sum(), 8), np.float32); l0 = np.floor(lv[tx]).astype(int); fr = (lv[tx] - l0)[:, None]
    for l in np.unique(l0):
        q = l0 == l
        for d, wt in ((0, 1 - fr[q]), (1, fr[q])): s[q] += ft.sample(M[min(l + d, len(M) - 1)].astype(np.float32), uv[tx][q]) * wt
    al[tx] = s[:, :3]; ro[tx] = s[:, 6]; me[tx] = s[:, 7]; T_, B_ = bf[tx, 11:14], bf[tx, 14:17]; nn = n[tx]; T_ = T_ - nn * (T_ * nn).sum(1, keepdims=True); T_ /= np.linalg.norm(T_, axis=1, keepdims=True) + 1e-9; B2 = np.cross(nn, T_); B2 *= np.sign((B2 * B_).sum(1, keepdims=True)); nn = T_ * s[:, 3:4] + B2 * s[:, 4:5] + nn * s[:, 5:6]; n = n.copy(); n[tx] = nn / (np.linalg.norm(nn, axis=1, keepdims=True) + 1e-9)
    q = sproj(p); nl = np.maximum(n @ sd, 0); sh = 0
    for dx, dy in ((-.7, -.7), (.7, -.7), (-.7, .7), (.7, .7), (0, 0)): x = np.clip(q[:, 0] + dx * 1.6, 0, SM - 1).astype(int); y = np.clip(q[:, 1] + dy * 1.6, 0, SM - 1).astype(int); sh = sh + (Zs[y, x] < q[:, 2] + 0.10 + 0.12 * (1 - nl)) / 5.0
    u = np.clip(n[:, 1:2], -1, 1); am = v.OAMB + v.SKYU * np.maximum(u, 0) + v.SKYS * (1 - np.abs(u)); V = eye - p; V /= np.linalg.norm(V, axis=1, keepdims=True); hv = V + sd; hv /= np.linalg.norm(hv, axis=1, keepdims=True); a2 = np.maximum(ro, 0.08) ** 4; nh = np.maximum((n * hv).sum(1), 0); nv = np.maximum((n * V).sum(1), 0.02); Dg = a2 / (np.pi * ((nh ** 2 * (a2 - 1) + 1) ** 2)); kk = (ro + 1) ** 2 / 8; Gv = 1 / ((nv * (1 - kk) + kk) * (np.maximum(nl, .02) * (1 - kk) + kk)) / 4; F0 = (0.04 * (1 - me))[:, None] + al * me[:, None]; vh = np.maximum((V * hv).sum(1), 0); Fr = F0 + (1 - F0) * ((1 - vh) ** 5)[:, None]; rf = 2 * (n * V).sum(1, keepdims=True) * n - V; ey = np.clip(rf[:, 1:2], -1, 1); env = np.where(ey > 0, np.array([.36, .69, 1.05]) * (1 - ey) + np.array([.25, .6, 1.0]) * ey, np.array([.5, .42, .3]) * 1.0); Fe = F0 + (np.maximum(1 - ro, 0.04)[:, None] - F0).clip(0) * ((1 - nv) ** 5)[:, None]; em = env * 0.32 * Fe * (1 - ro * 0.7)[:, None]
    c = al * (1 - me)[:, None] * (v.SUNC * (nl * sh)[:, None] + am) + v.SUNC * ((nl * sh) * Dg * Gv * np.pi * 0.35)[:, None] * Fr + em
    if show == "albedo": c = al * 1.6
    img = np.zeros((H, W, 3)); y = np.linspace(0, 1, H)[:, None, None]; img[:] = np.array([.20, .25, .33]) * (1 - y) + np.array([.30, .29, .27]) * y; img[j] = c; fz = np.clip(1 - np.exp(-(1 / np.maximum(Z, 1e-6) - D * 1.5) / (D * 6)), 0, 1)[..., None] * hit[..., None]; img = img * (1 - fz) + np.array([.42, .37, .29]) * fz
    for b in B:
        if b["a"] is None: continue
        Z2 = Z.copy(); b2 = np.zeros((H, W, 3)); v.raster(proj(b["P"]), Z2, None, b["N"], None, b2, W, H, True); m = Z2 > Z; img[m] = img[m] * (1 - b["a"]) + np.array(b["rgb"]) * 0.8 * b["a"]
    return dict(nt=len(P)), (v.grade(img).reshape(h, ss, w, ss, 3).mean((1, 3)) * 255 + 0.5).astype(np.uint8)
if __name__ == "__main__":
    out, names = sys.argv[1], sys.argv[2].split(","); o = dict(a.split("=") for a in sys.argv[3:]); w, h = int(o.get("w", 1280)), int(o.get("h", 720)); kw = dict(yaw=float(o.get("yaw", 35)), pitch=float(o.get("pitch", 12)), dist=float(o.get("dist", 1)), turret=float(o.get("turret", 0)), at=[float(x) for x in o["at"].split(",")] if "at" in o else None, fov=float(o.get("fov", 30)), ss=int(o.get("ss", 2))); ims = []
    for n in names:
        for y in o.get("yaws", str(kw["yaw"])).split("/"):
            k = {**kw, "yaw": float(y)}; r, im = v.render(v.orig(*n[5:].split("_", 1)), w, h, **k) if n.startswith("orig:") else render(n, w, h, **k, show=o.get("show")); im = im[..., ::-1].copy(); cv2.putText(im, f"{n} {r['nt']}", (8, 20), 0, 0.5, (255, 255, 255), 1, cv2.LINE_AA); ims.append(im)
    c = int(o.get("cols", min(3, len(ims)))); ims += [np.zeros_like(ims[0])] * (-len(ims) % c); cv2.imwrite(out, np.concatenate([np.concatenate(ims[i:i + c], 1) for i in range(0, len(ims), c)]), [cv2.IMWRITE_JPEG_QUALITY, 90])
