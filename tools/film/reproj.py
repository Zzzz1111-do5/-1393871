"""场景不动、只有镜头在慢慢走的镜头：背景隔几帧渲一张，中间的帧按每个像素的距离重投影出来，两头各取看得见的那一份混合。
误差只在刚露出来的边上，靠另一头补；动的东西（侦察机）另外一小块一小块渲。"""
import numpy as np, numba as nb, cv2, math
MF = 12000.0
def cam(M, ln, w, h): M = np.asarray(M, float); tx = 18.0/ln; return M[:3, 3].copy(), M[:3, 0].copy(), M[:3, 1].copy(), -M[:3, 2].copy(), tx, tx*h/w
def snap(D, Z=None):
    """轮廓上那一圈像素的距离是前后混出来的：归给前面的东西。天线这种比一个像素还细的，混出来的距离整条都不对，用没平均过的那一层（Z）"""
    k = np.ones((3, 3), np.uint8); E = D if Z is None else np.minimum(D, np.where(Z > 0, Z*MF, D)).astype(np.float32); lo = cv2.erode(E, k); hi = cv2.dilate(D, k); return np.where(hi > lo*1.12+0.4, lo, D).astype(np.float32)
@nb.njit(cache=True, fastmath=True, parallel=False)
def _splat(D, ro0, r0, u0, f0, tx, ty, ro1, r1, u1, f1, tx1, ty1, out):
    h, w = D.shape
    for y in range(h):
        v = (1-(y+0.5)/h*2)*ty
        for x in range(w):
            u = ((x+0.5)/w*2-1)*tx; d = D[y, x]; a = f0[0]+r0[0]*u+u0[0]*v; b = f0[1]+r0[1]*u+u0[1]*v; c = f0[2]+r0[2]*u+u0[2]*v; l = d/math.sqrt(a*a+b*b+c*c); X = ro0[0]+a*l-ro1[0]; Y = ro0[1]+b*l-ro1[1]; Z = ro0[2]+c*l-ro1[2]; z = X*f1[0]+Y*f1[1]+Z*f1[2]
            if z < 0.05: continue
            px = ((X*r1[0]+Y*r1[1]+Z*r1[2])/z/tx1*0.5+0.5)*w-0.5; py = (0.5-(X*u1[0]+Y*u1[1]+Z*u1[2])/z/ty1*0.5)*h-0.5; q = math.sqrt(X*X+Y*Y+Z*Z); i = int(math.floor(px)); j = int(math.floor(py))
            for jj in (j, j+1):
                if jj < 0 or jj >= h: continue
                for ii in (i, i+1):
                    if 0 <= ii < w and q < out[jj, ii]: out[jj, ii] = q
@nb.njit(cache=True, fastmath=True, parallel=True)
def _back(D, ro1, r1, u1, f1, tx1, ty1, ro0, r0, u0, f0, tx, ty, mu, mv, dq):
    h, w = D.shape
    for y in nb.prange(h):
        v = (1-(y+0.5)/h*2)*ty1
        for x in range(w):
            u = ((x+0.5)/w*2-1)*tx1; d = D[y, x]; a = f1[0]+r1[0]*u+u1[0]*v; b = f1[1]+r1[1]*u+u1[1]*v; c = f1[2]+r1[2]*u+u1[2]*v; l = d/math.sqrt(a*a+b*b+c*c); X = ro1[0]+a*l-ro0[0]; Y = ro1[1]+b*l-ro0[1]; Z = ro1[2]+c*l-ro0[2]; z = max(X*f0[0]+Y*f0[1]+Z*f0[2], 1e-3)
            mu[y, x] = ((X*r0[0]+Y*r0[1]+Z*r0[2])/z/tx*0.5+0.5)*w-0.5; mv[y, x] = (0.5-(X*u0[0]+Y*u0[1]+Z*u0[2])/z/ty*0.5)*h-0.5; dq[y, x] = math.sqrt(X*X+Y*Y+Z*Z)
def between(A, B, ca, cb, ct, k):
    """A、B：两头的底图 dict(C, M, N, A)；ca、cb、ct：(机位矩阵, 焦距)；k：0～1，离 A 多远"""
    h, w = A["M"].shape; Ka, Kb, Kt = [cam(np.array(m), l, w, h) for m, l in (ca, cb, ct)]; Da, Db = snap(A["M"]*MF, A.get("Z")), snap(B["M"]*MF, B.get("Z")); far = np.float32(MF*0.985); Z = np.full((h, w), 1e9, np.float32)
    _splat(np.where(Da > far, 9e4, Da).astype(np.float32), *Ka, *Kt, Z); _splat(np.where(Db > far, 9e4, Db).astype(np.float32), *Kb, *Kt, Z); hole = Z > 1e8
    if hole.any(): z2 = Z.copy(); z2[hole] = 0; z2 = cv2.dilate(z2, np.ones((5, 5), np.uint8)); Z = np.where(hole, np.where(z2 > 0, z2, 9e4), Z).astype(np.float32)
    out = {}; W = []; S = []
    for q, K, D, kk in ((A, Ka, Da, 1-k), (B, Kb, Db, k)):
        mu, mv, dq = np.empty((h, w), np.float32), np.empty((h, w), np.float32), np.empty((h, w), np.float32); _back(Z, *Kt, *K, mu, mv, dq); ds = cv2.remap(np.where(D > far, 9e4, D).astype(np.float32), mu, mv, cv2.INTER_NEAREST, borderMode=cv2.BORDER_CONSTANT, borderValue=-1); vis = (np.abs(ds-dq) < 0.03*dq+0.25) | ((ds > 5e4) & (dq > 5e4)); vis = cv2.erode(vis.astype(np.uint8), np.ones((2, 2), np.uint8)); ins = (mu > -0.5) & (mu < w-0.5) & (mv > -0.5) & (mv < h-0.5); W.append((vis.astype(np.float32)*kk+1e-3*kk+1e-6)*(ins*1.0+1e-4)); S.append((mu, mv))
    t = W[0]+W[1]; wa, wb = (W[0]/t).astype(np.float32), (W[1]/t).astype(np.float32); a0 = wa > 0.5
    for n in ("C", "N", "A"): x, y = [cv2.remap(q[n], *s, cv2.INTER_CUBIC if n == "C" else cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE) for q, s in ((A, S[0]), (B, S[1]))]; out[n] = np.maximum(x*wa[..., None]+y*wb[..., None], 0) if n != "N" else np.where(a0[..., None], x, y)
    k3 = np.ones((3, 3), np.uint8); e = (cv2.dilate(Z, k3) > cv2.erode(Z, k3)*1.06+0.25).astype(np.float32); e = cv2.GaussianBlur(cv2.dilate(e, k3), (0, 0), 0.8)[..., None]*0.85      # 推出来的轮廓没有抗锯齿：沿着边抹半个像素，和真渲的那些帧一样软（不然隔一帧闪一下）
    for n in ("C", "A"): out[n] = out[n]*(1-e)+cv2.GaussianBlur(out[n], (0, 0), 0.75)*e
    out["M"] = np.minimum(Z/MF, 1.0).astype(np.float32); m = cv2.remap(A["M"], *S[0], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE); m2 = cv2.remap(B["M"], *S[1], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE); out["M"] = np.where(a0, m, m2).astype(np.float32); return out
