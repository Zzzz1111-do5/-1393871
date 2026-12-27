"""看烘焙好的内嵌模型（models/embed/*.bin）：软件渲染一张图，光照照游戏里阿哈加尔白天那一套（背面剔除、太阳影子都有）。
  python embed_view.py out.png veh_ztz99a2 [yaw=35] [pitch=12] [dist=1] [w=1280] [h=720] [turret=0] [clay=1] [at=x,y,z] ；几个模型用逗号隔开 = 拼成一张表"""
import sys, os, numpy as np, numba as nb
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import embed as e
@nb.njit(cache=True)
def raster(S, Z, W, A, C, buf, w, h, persp):
    """S [n,3,3] 屏幕 x y 和 1/z；A [n,3,k] 要插值的；逆时针为正面"""
    k = A.shape[2]
    for t in range(len(S)):
        x0, y0, z0 = S[t, 0]; x1, y1, z1 = S[t, 1]; x2, y2, z2 = S[t, 2]; ar = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if ar >= -1e-9 or min(z0, z1, z2) <= 0: continue
        a = max(int(min(x0, x1, x2)), 0); b = min(int(max(x0, x1, x2)) + 1, w - 1); c = max(int(min(y0, y1, y2)), 0); d = min(int(max(y0, y1, y2)) + 1, h - 1)
        for y in range(c, d + 1):
            for x in range(a, b + 1):
                px, py = x + 0.5, y + 0.5; u = ((x1 - px) * (y2 - py) - (x2 - px) * (y1 - py)) / ar; v = ((x2 - px) * (y0 - py) - (x0 - px) * (y2 - py)) / ar; q = 1 - u - v
                if u < 0 or v < 0 or q < 0: continue
                z = u * z0 + v * z1 + q * z2
                if z > Z[y, x]:
                    Z[y, x] = z
                    for j in range(k): buf[y, x, j] = ((u * A[t, 0, j] * z0 + v * A[t, 1, j] * z1 + q * A[t, 2, j] * z2) / z) if persp else u * A[t, 0, j] + v * A[t, 1, j] + q * A[t, 2, j]
def rgb(*c): return e.srgb2lin(np.array(c) / 255)
SUNC = rgb(255, 231, 201) * 2.0; OAMB = rgb(191, 181, 191); SKYU, SKYS = 0.3 * np.array([.25, .6, 1.0]), 0.3 * np.array([.36, .69, 1.05])
def grade(c):
    x = np.maximum(c, 0) * 2 ** -0.55; y = np.interp(x, [0, .05, .15, .33, .64, 1.15, 1.92, 4, 10], [0, .05, .153, .332, .604, .76, .823, .90, .97]); s = e.lin2srgb(y); s = (s - 0.5) * 1.1 + 0.5; l = (s * [.2126, .7152, .0722]).sum(-1, keepdims=True); return np.clip((l + (s - l) * 0.72) * np.array([1, 245 / 255, 248 / 255]), 0, 1)
def scene(path, turret=0.0, clay=False):
    r = e.load(path); kind = r["kind"]; info = e.meta(kind)["m"].get(r["key"], {}); T = []; piv = e.vec(info["tur"]) if info.get("tur") else np.zeros(3)
    for nm, p in r["parts"].items():
        m = e.read5(r["meshes"][p["mesh"]]); t = np.array([1, 1, 1.]) if p.get("flip") else np.array([-1., 1, -1]); V = m["V"] * t + np.array(p["c"]); N = m["N"] * t; C = e.srgb2lin(m["C"][:, :3] / 255.) * e.MATK[kind]
        if turret and e.re.match(r"^(Turret|Gun|Rws)", p["g"]): V = e.rotY(V, piv, turret); N = e.rotY(N, np.zeros(3), turret)
        if clay: C[:] = 0.35
        T.append((V[m["F"]], N[m["F"]], C[m["F"]], p.get("a")))
    return r, T
def orig(kind, key):
    """原模型（带贴图）摆成同样的三角形表，用来并排对比"""
    info, S, G, mats = e.collect(kind, key); T = []
    for q in G:
        m = S["G"] == q["id"]
        if not m.any(): continue
        P = S["P"][m]; W, i = e.weld(P.reshape(-1, 3), 0.002); F = i.reshape(-1, 3); fn, fa = e.fnormal(W, F); N = e.corner_normals(F, fn, fa, len(W), 38); UV = S["UV"][m]; M = S["M"][m]
        for k in np.unique(M):
            j = M == k; X = np.concatenate([UV[j], np.zeros((j.sum(), 3, 1))], 2); a = 0.35 if q["clear"] else None; T.append((P[j], N[j], X, a, mats[k])); T.append((P[j][:, ::-1], -N[j][:, ::-1], X[:, ::-1], a, mats[k]))
    return dict(nv=0, nt=len(S["P"]), err=0), T
def render(path, w=1280, h=720, yaw=35, pitch=12, dist=1.0, turret=0, clay=False, at=None, fov=30, sun=(58, 21), ss=2, ground=True):
    r, T = path if isinstance(path, tuple) else scene(path, turret, clay); P = np.concatenate([t[0] for t in T if not t[3]]); lo, hi = P.reshape(-1, 3).min(0), P.reshape(-1, 3).max(0); cen = (lo + hi) / 2 if at is None else np.array(at, float); R = np.linalg.norm(hi - lo) / 2; D = R / np.tan(np.radians(fov / 2)) * dist * 0.92
    a, b = np.radians(yaw), np.radians(pitch); fw = -np.array([np.sin(a) * np.cos(b), np.sin(b), -np.cos(a) * np.cos(b)]); eye = cen - fw * D; rt = np.cross(fw, [0, 1, 0]); rt /= np.linalg.norm(rt); up = np.cross(rt, fw); W, H = w * ss, h * ss; f = W / 2 / np.tan(np.radians(fov / 2)) / (W / H if W < H else 1)
    sa, se = np.radians(sun[0]), np.radians(sun[1]); sd = np.array([np.sin(sa) * np.cos(se), np.sin(se), -np.cos(sa) * np.cos(se)]); sr = np.cross(sd, [0, 1, 0]); sr /= np.linalg.norm(sr); su = np.cross(sr, sd); SM = 1536; sc = SM / (R * 3.2); g = lo[1]
    def proj(V): q = V - eye; z = q @ fw; return np.stack([W / 2 + f * (q @ rt) / z, H / 2 - f * (q @ up) / z, 1 / np.maximum(z, 1e-3) * (z > 0.05)], -1)
    def sproj(V): q = V - cen; return np.stack([SM / 2 + (q @ sr) * -sc, SM / 2 - (q @ su) * sc, 500 + (q @ sd)], -1)
    Zs = np.zeros((SM, SM)); dm = np.zeros((SM, SM, 1)); s1 = sproj(P); raster(s1, Zs, None, np.zeros((len(P), 3, 1)), None, dm, SM, SM, False); raster(s1[:, ::-1], Zs, None, np.zeros((len(P), 3, 1)), None, dm, SM, SM, False)
    img = np.zeros((H, W, 3)); Z = np.zeros((H, W)); buf = np.zeros((H, W, 9)); lay = [t for t in T if not t[3]]; A = [np.concatenate([t[1], t[2], t[0]], -1) for t in lay]
    if ground: B = R * 14; q = np.array([[-B, g, -B], [B, g, -B], [B, g, B], [-B, g, B]]) + cen * [1, 0, 1]; gp = q[[[0, 2, 1], [0, 3, 2]]]; ga = np.concatenate([np.broadcast_to([0., 1, 0], gp.shape), np.broadcast_to(rgb(224, 186, 130) * .69, gp.shape), gp], -1)
    n = 24
    if ground:      # 地面切细，免得一个顶点在镜头后面整块不画
        u = np.linspace(-B, B, 97); X, Y = np.meshgrid(u, u); G = np.stack([X + cen[0], np.full_like(X, g), Y + cen[2]], -1); q = np.stack([G[:-1, :-1], G[1:, :-1], G[1:, 1:], G[:-1, 1:]], 2).reshape(-1, 4, 3); gp = q[:, [[0, 1, 2], [0, 2, 3]]].reshape(-1, 3, 3); ga = np.concatenate([np.broadcast_to([0., 1, 0], gp.shape), np.broadcast_to(rgb(224, 186, 130) * .69, gp.shape), gp], -1); raster(proj(gp), Z, None, ga, None, buf, W, H, True)
    for t, a in zip(lay, A):
        if len(t) < 5: raster(proj(t[0]), Z, None, a, None, buf, W, H, True); continue
        Z2 = Z.copy(); raster(proj(t[0]), Z2, None, a, None, buf, W, H, True); m = Z2 > Z; Z = Z2; mt = t[4]; uv = buf[m][:, 3:5]
        if len(uv): buf[m, 3:6] = (mt["tex"].get(uv, np.full(len(uv), 0.0))[:, :3] if mt["tex"] is not None else 1) * mt["rgb"]
    def lit(buf, hit):
        N = buf[..., :3] / (np.linalg.norm(buf[..., :3], axis=-1, keepdims=True) + 1e-9); q = sproj(buf[..., 6:9]); nl = np.maximum(N @ sd, 0); sh = 0
        for dx, dy in ((-.7, -.7), (.7, -.7), (-.7, .7), (.7, .7), (0, 0)): x = np.clip(q[..., 0] + dx * 1.6, 0, SM - 1).astype(int); y = np.clip(q[..., 1] + dy * 1.6, 0, SM - 1).astype(int); sh = sh + (Zs[y, x] < q[..., 2] + 0.12 + 0.12 * (1 - nl)) / 5.0
        u = np.clip(N[..., 1:2], -1, 1); am = OAMB + SKYU * np.maximum(u, 0) + SKYS * (1 - np.abs(u)); return buf[..., 3:6] * (SUNC * (nl * sh)[..., None] + am)
    sky = np.array([.20, .25, .33]); y = np.linspace(0, 1, H)[:, None, None]; bg = np.broadcast_to(sky * (1 - y) + np.array([.30, .29, .27]) * y, (H, W, 3)); hit = (Z > 0)[..., None]; img = np.where(hit, lit(buf, hit), bg)
    if ground: fz = np.clip(1 - np.exp(-(1 / np.maximum(Z, 1e-6) - D * 1.5) / (D * 6)), 0, 1)[..., None] * hit; img = img * (1 - fz) + np.array([.42, .37, .29]) * fz
    for t in T:
        if t[3] and len(t) < 5: Z2 = Z.copy(); b2 = np.zeros((H, W, 9)); raster(proj(t[0]), Z2, None, np.concatenate([t[1], t[2], t[0]], -1), None, b2, W, H, True); m = (Z2 > Z)[..., None]; img = np.where(m, img * (1 - t[3]) + lit(b2, m) * t[3], img)
    o = grade(img); return r, (o.reshape(h, ss, w, ss, 3).mean((1, 3)) * 255 + 0.5).astype(np.uint8)
if __name__ == "__main__":
    import cv2
    out, names = sys.argv[1], sys.argv[2].split(","); o = dict(a.split("=") for a in sys.argv[3:]); w, h = int(o.get("w", 1280)), int(o.get("h", 720)); kw = dict(yaw=float(o.get("yaw", 35)), pitch=float(o.get("pitch", 12)), dist=float(o.get("dist", 1)), turret=float(o.get("turret", 0)), clay="clay" in o, at=[float(x) for x in o["at"].split(",")] if "at" in o else None, fov=float(o.get("fov", 30)), ss=int(o.get("ss", 2))); ims = []
    for n in names:
        for y in o.get("yaws", str(kw["yaw"])).split("/"):
            r, im = render(orig(*n[5:].split("_", 1)) if n.startswith("orig:") else f"{e.OUT}/{n}.bin", w, h, **{**kw, "yaw": float(y)}); im = im[..., ::-1].copy(); cv2.putText(im, f"{n} v{r['nv']} t{r['nt']} e{r['err']}", (8, 20), 0, 0.5, (255, 255, 255), 1, cv2.LINE_AA); ims.append(im)
    c = int(o.get("cols", min(3, len(ims)))); ims += [np.zeros_like(ims[0])] * (-len(ims) % c); cv2.imwrite(out, np.concatenate([np.concatenate(ims[i:i + c], 1) for i in range(0, len(ims), c)]), [cv2.IMWRITE_JPEG_QUALITY, 90])
