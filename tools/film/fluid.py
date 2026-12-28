"""烟火流体模拟（numba + FFT 投影）：车尾扬尘、残骸黑烟、炮口焰、弹药殉爆火柱、烟幕弹。
x/y 周期边界（四周有缓冲层），z=0 是地面（镜像边界），顶上吸收。字段：速度 3 + 热量 H + 烟 D + 反应度 Y（火焰）+ 沙尘 S。
用法：FILM=<工作目录> python fluid.py trail|wreck|muzzle|cookoff|screen"""
import numpy as np, numba as nb, scipy.fft as sf, os, sys, time, math
F = os.environ.get("FILM", "."); TH = int(os.environ.get("TH", "4")); nb.set_num_threads(TH)
U, V, W, H, D, Y, S = range(7)

@nb.njit(cache=True, fastmath=True, inline="always")
def _samp(q, x, y, z, nx, ny, nz, nf, out):
    i = int(np.floor(x)); j = int(np.floor(y)); fx = x-i; fy = y-j
    if z < 0: z = 0.0
    if z > nz-1.001: z = nz-1.001
    k = int(z); fz = z-k; i0 = i % nx; i1 = (i+1) % nx; j0 = j % ny; j1 = (j+1) % ny; k1 = k+1
    a = (1-fx)*(1-fy)*(1-fz); b = fx*(1-fy)*(1-fz); c = (1-fx)*fy*(1-fz); d = fx*fy*(1-fz); e = (1-fx)*(1-fy)*fz; f = fx*(1-fy)*fz; g = (1-fx)*fy*fz; h = fx*fy*fz
    for m in range(nf): out[m] = a*q[k,j0,i0,m]+b*q[k,j0,i1,m]+c*q[k,j1,i0,m]+d*q[k,j1,i1,m]+e*q[k1,j0,i0,m]+f*q[k1,j0,i1,m]+g*q[k1,j1,i0,m]+h*q[k1,j1,i1,m]
    return i0, i1, j0, j1, k, k1

@nb.njit(cache=True, fastmath=True, parallel=True)
def advect(q, vel, s, out):
    nz, ny, nx, nf = q.shape
    for k in nb.prange(nz):
        b = np.zeros(nf, np.float32)
        for j in range(ny):
            for i in range(nx):
                # 二阶回溯
                u = vel[k,j,i,0]*s; v = vel[k,j,i,1]*s; w = vel[k,j,i,2]*s; o = np.zeros(3, np.float32); _samp(vel, i-u*0.5, j-v*0.5, k-w*0.5, nx, ny, nz, 3, o)
                _samp(q, i-o[0]*s, j-o[1]*s, k-o[2]*s, nx, ny, nz, nf, b)
                for m in range(nf): out[k,j,i,m] = b[m]

@nb.njit(cache=True, fastmath=True, parallel=True)
def correct(q, q1, q2, vel, s, out):
    nz, ny, nx, nf = q.shape
    for k in nb.prange(nz):
        for j in range(ny):
            for i in range(nx):
                u = vel[k,j,i,0]*s; v = vel[k,j,i,1]*s; w = vel[k,j,i,2]*s; o = np.zeros(3, np.float32); _samp(vel, i-u*0.5, j-v*0.5, k-w*0.5, nx, ny, nz, 3, o)
                x = i-o[0]*s; y = j-o[1]*s; z = min(max(k-o[2]*s, 0.0), nz-1.001); a = int(np.floor(x)); b = int(np.floor(y)); c = int(z); i0 = a % nx; i1 = (a+1) % nx; j0 = b % ny; j1 = (b+1) % ny; c1 = c+1
                for m in range(nf):
                    r = q1[k,j,i,m]+0.5*(q[k,j,i,m]-q2[k,j,i,m]); lo = 1e9; hi = -1e9
                    for kk in (c, c1):
                        for jj in (j0, j1):
                            for ii in (i0, i1):
                                t = q[kk,jj,ii,m]
                                if t < lo: lo = t
                                if t > hi: hi = t
                    out[k,j,i,m] = q1[k,j,i,m] if (r < lo or r > hi) else r

@nb.njit(cache=True, fastmath=True, parallel=True)
def confine(q, eps, h, dt, tmp):
    """涡量约束：把小尺度卷曲补回来"""
    nz, ny, nx, nf = q.shape; c = 0.5/h
    for k in nb.prange(nz):
        k0 = max(k-1, 0); k1 = min(k+1, nz-1)
        for j in range(ny):
            j0 = (j-1) % ny; j1 = (j+1) % ny
            for i in range(nx):
                i0 = (i-1) % nx; i1 = (i+1) % nx
                a = (q[k,j1,i,2]-q[k,j0,i,2]-q[k1,j,i,1]+q[k0,j,i,1])*c; b = (q[k1,j,i,0]-q[k0,j,i,0]-q[k,j,i1,2]+q[k,j,i0,2])*c; d = (q[k,j,i1,1]-q[k,j,i0,1]-q[k,j1,i,0]+q[k,j0,i,0])*c
                tmp[k,j,i,0] = a; tmp[k,j,i,1] = b; tmp[k,j,i,2] = d; tmp[k,j,i,3] = np.sqrt(a*a+b*b+d*d)
    for k in nb.prange(nz):
        k0 = max(k-1, 0); k1 = min(k+1, nz-1)
        for j in range(ny):
            j0 = (j-1) % ny; j1 = (j+1) % ny
            for i in range(nx):
                i0 = (i-1) % nx; i1 = (i+1) % nx; gx = tmp[k,j,i1,3]-tmp[k,j,i0,3]; gy = tmp[k,j1,i,3]-tmp[k,j0,i,3]; gz = tmp[k1,j,i,3]-tmp[k0,j,i,3]; l = 1/(np.sqrt(gx*gx+gy*gy+gz*gz)+1e-5); gx *= l; gy *= l; gz *= l
                a = tmp[k,j,i,0]; b = tmp[k,j,i,1]; d = tmp[k,j,i,2]; m = tmp[k,j,i,3]; lim = min(1.0, 60.0/(m+1e-5)); e = eps*h*dt*lim
                q[k,j,i,0] += e*(gy*d-gz*b); q[k,j,i,1] += e*(gz*a-gx*d); q[k,j,i,2] += e*(gx*b-gy*a)

class Sim:
    def __init__(s, lo, hi, h, wind=(0, 0, 0), nf=7, seed=0):
        s.h = h; s.lo = np.array(lo, float); n = [sf.next_fast_len(int(round((b-a)/h)), real=True) for a, b in zip(lo, hi)]; s.nx, s.ny, s.nz = n; s.nf = nf; s.rng = np.random.RandomState(seed)
        s.q = np.zeros((s.nz, s.ny, s.nx, nf), np.float32); s.a = np.zeros_like(s.q); s.b = np.zeros_like(s.q); s.t4 = np.zeros((s.nz, s.ny, s.nx, 4), np.float32); s.wind = np.array(wind, np.float32); s.q[..., :3] = s.wind; s.t = 0.0
        s.X = (s.lo[0]+(np.arange(s.nx)+0.5)*h).astype(np.float32); s.Yc = (s.lo[1]+(np.arange(s.ny)+0.5)*h).astype(np.float32); s.Z = (s.lo[2]+(np.arange(s.nz)+0.5)*h).astype(np.float32); s.ZZ, s.YY, s.XX = np.meshgrid(s.Z, s.Yc, s.X, indexing="ij", sparse=True)
        kx = 2*np.pi*np.fft.rfftfreq(s.nx, h); ky = 2*np.pi*np.fft.fftfreq(s.ny, h); kz = np.pi*np.arange(s.nz)/(s.nz*h); s.kx = kx.astype(np.float32)[None, None]; s.ky = ky.astype(np.float32)[None, :, None]; s.kz = kz.astype(np.float32)[:, None, None]; k2 = s.kx**2+s.ky**2+s.kz**2; k2[0, 0, 0] = 1; s.ik2 = 1/k2; s.div = None
        # 缓冲层：四边 + 顶
        def edge(n, w): i = np.arange(n); d = np.minimum(i, n-1-i); return np.clip(1-d/w, 0, 1)
        m = 6; s.side = np.maximum(edge(s.nx, m)[None, None], edge(s.ny, m)[None, :, None]).astype(np.float32)**2; tz = np.clip((np.arange(s.nz)-(s.nz-1-14))/14, 0, 1).astype(np.float32); s.top = tz[:, None, None]
        s.noise_c = None; print("SIM", s.nx, s.ny, s.nz, round(s.nx*s.ny*s.nz/1e6, 2), "M cells", flush=True)
    def noise(s, f, t, k=0):
        """时空噪声（-1..1），用来打散发射源"""
        if s.noise_c is None: s.noise_c = np.random.RandomState(5).rand(32, 32, 32, 32).astype(np.float32)*2-1
        def ax(c, r): c = c*f+r; i = np.floor(c).astype(int); u = c-i; return i % 32, (u*u*(3-2*u)).astype(np.float32)
        ix, fx = ax(s.X, 3.7*k); iy, fy = ax(s.Yc, 1.3*k); iz, fz = ax(s.Z, 0.7*k); T = t+11.3*k; it = int(np.floor(T)); ft = T-it; n = s.noise_c; g = n[:, :, :, it % 32]*(1-ft)+n[:, :, :, (it+1) % 32]*ft
        g = g[:, :, ix]*(1-fx)+g[:, :, (ix+1) % 32]*fx; g = g[:, iy]*(1-fy)[None, :, None]+g[:, (iy+1) % 32]*fy[None, :, None]; return g[iz]*(1-fz)[:, None, None]+g[(iz+1) % 32]*fz[:, None, None]
    def project(s, D=None):
        w = TH; q = s.q
        with sf.set_workers(w):
            fu = sf.dct(sf.rfft2(q[..., 0], axes=(1, 2)).view(np.float32).reshape(s.nz, s.ny, -1, 2), 2, axis=0); fv = sf.dct(sf.rfft2(q[..., 1], axes=(1, 2)).view(np.float32).reshape(s.nz, s.ny, -1, 2), 2, axis=0); fw = sf.dst(sf.rfft2(q[..., 2], axes=(1, 2)).view(np.float32).reshape(s.nz, s.ny, -1, 2), 2, axis=0)
            c = lambda a: np.ascontiguousarray(a).view(np.complex64)[..., 0]
            fu, fv, fw = c(fu), c(fv), c(fw); wz = np.zeros_like(fw); wz[1:] = fw[:-1]; dv = 1j*s.kx*fu+1j*s.ky*fv+s.kz*wz
            if D is not None: dv = dv-c(sf.dct(sf.rfft2(D.astype(np.float32), axes=(1, 2)).view(np.float32).reshape(s.nz, s.ny, -1, 2), 2, axis=0))
            p = (-dv*s.ik2).astype(np.complex64); p[0, 0, 0] = 0; fu -= 1j*s.kx*p; fv -= 1j*s.ky*p; fw[:-1] += (s.kz*p)[1:]
            r = lambda a: a.astype(np.complex64)[..., None].view(np.float32)
            iv = lambda a, f: sf.irfft2(np.ascontiguousarray(f(r(a), 2, axis=0)).view(np.complex64)[..., 0], s=(s.ny, s.nx), axes=(1, 2))
            q[..., 0] = iv(fu, sf.idct); q[..., 1] = iv(fv, sf.idct); q[..., 2] = iv(fw, sf.idst)
    def step(s, dt, buoy=6.0, weight=0.0, eps=0.25, cool=0.5, burn=1.2, soot=2.0, diss=0.0, src=None, force=None, solid=None, sdiss=0.0, settle=0.0, sponge=4.0, div=None, drag=0.0):
        q = s.q
        if src: src(s, dt)
        q[..., W] += dt*(buoy*q[..., H]-weight*(q[..., D]+q[..., S]))
        if eps > 0: confine(q, eps, s.h, dt, s.t4)
        if force: force(s, dt)
        k = np.clip(s.side*sponge*dt*6, 0, 1)[..., None]; q[..., :3] += (s.wind-q[..., :3])*k; q[..., 3:] *= 1-k
        E = None if div is None else div(s); T = -s.top*np.maximum(q[..., W], 0)/(14*s.h)*2.2; E = T if E is None else E+T; q[..., 3:] *= (1-np.clip(s.top*dt*8, 0, 1))[..., None]
        if solid is not None: q[solid, :3] = 0
        s.project(E)
        if solid is not None: q[solid, :3] = 0
        vel = np.ascontiguousarray(q[..., :3]); sc = dt/s.h; advect(q, vel, sc, s.a); advect(s.a, vel, -sc, s.b); out = np.empty_like(q); correct(q, s.a, s.b, vel, sc, out); s.q = q = out
        if settle > 0: q[..., S] = q[..., S]+(np.concatenate([q[1:, ..., S], np.zeros_like(q[:1, ..., S])])-q[..., S])*min(1, settle*dt/s.h)
        q[..., H] *= np.exp(-cool*dt); y0 = q[..., Y].copy(); q[..., Y] = np.maximum(0, y0-burn*dt); q[..., D] += soot*(y0-q[..., Y])*(y0 < 0.6); q[..., D] *= np.exp(-diss*dt); q[..., S] *= np.exp(-sdiss*dt)
        if drag > 0: q[..., :3] += (s.wind-q[..., :3])*(1-np.exp(-drag*dt))
        s.t += dt
    def save(s, name, i):
        o = f"{F}/sim/{name}"; os.makedirs(o, exist_ok=True); q = s.q; r = {}
        for k, c in (("d", D), ("y", Y), ("s", S)):
            a = np.maximum(q[..., c], 0); m = float(a.max()); r[k] = np.clip(np.sqrt(a/max(m, 1e-6))*255+0.5, 0, 255).astype(np.uint8); r[k+"m"] = m     # 平方根编码，淡的地方不断层
        if i == 0 or not os.path.exists(o+"/info.npz"): np.savez(o+"/info.npz", lo=s.lo, h=s.h)
        np.savez_compressed(f"{o}/{i:04d}.npz", **r)

def ss(a, b, x): t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)

def trail(frames=150, pre=135, vel=9.0):
    """坦克前进方向 = +x，坐标系跟着车走，风 = -车速"""
    s = Sim((-44, -9.5, 0), (6, 9.5, 10), 0.17, wind=(-vel, 0.9, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ
    box = ((X > -3.7) & (X < 3.5) & (np.abs(Y_) < 1.62) & (Z > 0.35) & (Z < 1.5)) | ((X > -2.2) & (X < 1.6) & (np.abs(Y_) < 1.3) & (Z < 2.2) & (Z > 1.4)); box = np.broadcast_to(box, s.q.shape[:3])
    ay = np.abs(Y_); rear = np.exp(-((X+3.9)/0.45)**2-((ay-1.37)/0.36)**2)*(Z < 1.1); lift = np.exp(-((X+3.3)/0.7)**2-((ay-1.4)/0.4)**2-((Z-0.4)/0.5)**2); side = np.exp(-((ay-1.75)/0.30)**2-((Z)/0.35)**2)*((X > -3.6) & (X < 2.6)); gnd = np.exp(-(Z/0.3)**2)*((X < -3.6))*np.exp(-((ay-1.37)/0.6)**2)*np.exp((X+3.6)/5)
    def src(s, dt):
        n = np.clip(0.55+0.9*s.noise(1.6, s.t*7)+0.6*s.noise(3.7, s.t*13, 1), 0, 2.4); q = s.q; q[..., S] += dt*n*(15.0*rear+5.0*side+1.8*gnd)
        k = np.clip(rear*dt*14, 0, 1); m = 0.7+0.8*s.noise(1.1, s.t*5, 2); q[..., U] += k*((-vel-2.8*m)-q[..., U]); q[..., W] += k*(5.6*np.maximum(m, 0.15)-q[..., W]); q[..., V] += k*(np.sign(Y_)*1.1+2.2*s.noise(1.3, s.t*5, 3)-q[..., V]); k = np.clip(side*dt*7, 0, 1); q[..., V] += k*(np.sign(Y_)*2.0*m-q[..., V]); q[..., W] += k*(0.9*m-q[..., W])
    def force(s, dt):      # 车尾乱流：把一条直带打散成一团一团
        q = s.q; g = dt*np.clip(q[..., S], 0, 1.2)*np.clip((-3.0-X)/2, 0, 1)*np.exp(np.minimum(0, X+3)/14); q[..., U] += g*s.noise(0.62, s.t*2.4, 4)*13; q[..., V] += g*s.noise(0.62, s.t*2.4, 5)*13; q[..., W] += g*(s.noise(0.62, s.t*2.4, 6)*13+2.6)
    for i in range(-pre, frames):
        s.step(1/24, buoy=0, eps=0.45, src=src, force=force, solid=box, settle=0.16, sdiss=0.11, diss=0.1)
        if i >= 0: s.save("trail", i)
        if i % 40 == 0: print("trail", i, "S max", round(float(s.q[..., S].max()), 2), flush=True)

def wreck(frames=200, pre=230):
    """燃烧残骸：火焰贴着车体，黑烟被风吹斜"""
    s = Sim((-7, -8.5, 0), (27, 8.5, 32), 0.22, wind=(2.3, 0, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ
    sh = np.clip(0.55+Z/14, 0.5, 1.7); box = np.broadcast_to((np.abs(X) < 3.2) & (np.abs(Y_) < 1.6) & (Z < 1.3), s.q.shape[:3])
    def em(cx, cy, r, z0, z1): return np.exp(-(((X-cx)**2+(Y_-cy)**2)/r**2)**2)*((Z > z0) & (Z < z1))
    e = em(0.2, 0, 1.0, 1.3, 1.9)+0.7*em(-2.4, 0.3, 0.9, 1.3, 1.8)+0.45*em(1.9, -0.7, 0.55, 1.3, 1.7)
    def src(s, dt):
        n = np.clip(0.75+0.9*s.noise(1.1, s.t*4)+0.5*s.noise(2.7, s.t*9, 1), 0, 1.8); k = np.clip(e*dt*13*n, 0, 1); q = s.q; q[..., Y] += k*(1.0-q[..., Y]); q[..., H] += k*(1.0-q[..., H]); q[..., W] += k*(2.6-q[..., W]); q[..., D] += dt*2.2*e*n
    def force(s, dt): q = s.q; q[..., U] += (2.3*sh-q[..., U])*np.clip(dt*0.10, 0, 1); g = 1.5*dt*np.clip(q[..., D], 0, 1); q[..., U] += g*s.noise(0.55, s.t*1.2, 4)*3; q[..., V] += g*s.noise(0.55, s.t*1.2, 5)*3; q[..., W] += g*s.noise(0.55, s.t*1.2, 6)*2
    for i in range(-pre, frames):
        for k in range(2): s.step(1/48, buoy=17.0, eps=0.33, cool=0.42, burn=1.15, soot=1.9, diss=0.035, src=src, force=force, solid=box)
        if i >= 0: s.save("wreck", i)
        if i % 40 == 0: print("wreck", i, "D", round(float(s.q[..., D].max()), 2), "W", round(float(s.q[..., W].max()), 1), flush=True)

def muzzle():
    """炮口：+x 是炮管方向，炮口在原点上方 2.15 米。先按 1/1500 秒存 90 帧（慢镜头用），再按 1/24 秒存。
    火球由十几个先后点着的团块拼成（炮口气体混进空气后的二次燃烧），边缘才是碎的"""
    s = Sim((-9.0, -6.6, 0), (13.5, 6.6, 9.2), 0.11); X, Y_, Z = s.XX, s.YY, s.ZZ; zz = 2.15; r2 = Y_**2+(Z-zz)**2; barrel = np.broadcast_to(((X < 0) & (X > -5.5) & (r2 < 0.13**2)) | ((X < -2.5) & (np.abs(Y_) < 1.7) & (Z > 0.45) & (Z < 1.45)) | ((X < -5.2) & (np.abs(Y_) < 1.4) & (Z > 1.4) & (Z < 2.3)), s.q.shape[:3])
    core = np.exp(-(r2/0.18**2)**2)*((X > 0) & (X < 0.4)); R = np.random.RandomState(11); B = [(0.45, 0, zz, 0.40, 0.0, 2300)]
    for i in range(15): a = R.uniform(0, 6.283); q = R.uniform(0.15, 0.95); x = R.uniform(0.4, 3.6); B.append((x, q*math.cos(a)*(0.6+x*0.25), zz+q*math.sin(a)*(0.6+x*0.25), R.uniform(0.26, 0.55), 0.0015+x*0.0042+R.uniform(0, 0.007), R.uniform(500, 1300)))
    G = [np.exp(-((((X-x)**2+(Y_-y)**2+(Z-z)**2))/r**2)**1.5).astype(np.float32) for x, y, z, r, t0, k in B]
    def src(s, dt):
        if s.t > 0.045: return
        a = np.exp(-(s.t/0.015)**2); q = s.q; k = np.clip(core*2.5, 0, 1); n = 1+0.5*s.noise(4, s.t*260); q[..., U] += k*(400*a*n-q[..., U]); q[..., V] += k*(150*s.noise(4.5, s.t*300, 1)*a-q[..., V]); q[..., W] += k*(150*s.noise(4.5, s.t*300, 2)*a-q[..., W]); q[..., Y] += k*(1.2-q[..., Y])*(s.t < 0.03); q[..., H] += k*(1-q[..., H]); q[..., D] += k*(0.9-q[..., D])
        m = np.clip(0.75+1.1*s.noise(2.6, 0.7, 9), 0.1, 1.7)
        for g, (x, y, z, r, t0, kk) in zip(G, B):
            if 0 <= s.t-t0 < 0.006: k = np.clip(g*dt*700, 0, 1); q[..., Y] += k*np.maximum(0, 1.25*m-q[..., Y]); q[..., H] += k*(1-q[..., H]); q[..., D] += k*np.maximum(0, 0.8*m-q[..., D])
        hot = np.clip(q[..., Y]*1.6, 0, 1)*dt; [q.__setitem__((..., c), q[..., c]+hot*(5200*s.noise(1.5, s.t*90, 3+c)+3800*s.noise(3.6, s.t*160, 6+c))) for c in (U, V, W)]
    def div(s):
        E = np.zeros(s.q.shape[:3], np.float32); n = np.clip(0.8+1.3*s.noise(2.4, s.t*120, 12), 0.0, 2.2)
        for g, (x, y, z, r, t0, k) in zip(G, B):
            t = s.t-t0
            if 0 <= t < 0.03: E += g*n*np.float32(k*np.exp(-(t/0.008)**2))
        return E
    def dust(s, dt):
        q = s.q; z = 4; sp = np.sqrt(q[1:z, ..., U]**2+q[1:z, ..., V]**2).mean(0); n = np.clip(0.7+1.0*s.noise(1.6, 0.3+s.t*1.5, 7)[0]+0.6*s.noise(3.9, 0.9+s.t*3, 8)[0], 0, 2.4); e = np.clip(sp-2.0, 0, 13)*n*dt; q[0:2, ..., S] += e*2.7; q[0:4, ..., W] += e*9.5
        if s.t > 0.04: g = dt*np.clip(q[..., S]+q[..., D], 0, 1.0)*math.exp(-s.t/0.8); q[..., U] += g*s.noise(0.85, s.t*4, 4)*26; q[..., V] += g*s.noise(0.85, s.t*4, 5)*26; q[..., W] += g*(s.noise(0.85, s.t*4, 6)*24+3.0)
    n = 0
    def go(steps, dt, every, name, **k):
        nonlocal n
        for i in range(steps):
            s.step(dt, src=src, force=dust, div=div if s.t < 0.05 else None, solid=barrel, drag=0 if s.t < 0.012 else 9.0, **k)
            if (i+1) % every == 0: s.save(name, n); n += 1
        print("muzzle", name, n, "t", round(s.t, 3), "Umax", round(float(s.q[..., U].max()), 1), "S", round(float(s.q[..., S].max()), 2), "Y", round(float(s.q[..., Y].sum()), 1), flush=True)
    go(90, 1/1500, 1, "muzzle_slow", buoy=8, eps=0.32, cool=2.0, burn=13.0, soot=0.6, sponge=1); n = 0; s.save("muzzle", 0); n = 1
    dt = 1/24
    for i in range(1, 84):       # 第 i 帧对应 t=0.06+i/24
        m = 12 if i < 4 else (5 if i < 12 else 2)
        for j in range(m): s.step(dt/m, src=None, force=dust, solid=barrel, buoy=6.0, eps=0.34, cool=1.1, burn=9.0 if i < 6 else 4.0, soot=0.35, diss=0.22, sdiss=0.13, settle=0.20, drag=5.0*math.exp(-s.t/0.12)+0.5)
        s.save("muzzle", i)
        if i % 20 == 0: print("muzzle", i, "S", round(float(s.q[..., S].max()), 2), flush=True)

def cookoff(frames=110):
    """弹药殉爆：先炸开，再从座圈喷出火柱"""
    s = Sim((-8, -8, 0), (8, 8, 33), 0.16, wind=(1.2, 0, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ; r2 = X**2+Y_**2; box = np.broadcast_to((np.abs(X) < 3.2) & (np.abs(Y_) < 1.6) & (Z < 1.35), s.q.shape[:3]); jet = np.exp(-(r2/0.85**2)**2)*((Z > 1.35) & (Z < 1.95)); ball = np.exp(-((r2+(Z-2.2)**2)/1.2**2)**2)
    def amp(t): return float(np.interp(t, [0, 0.05, 0.25, 0.6, 1.4, 2.3, 3.2, 4.5], [1.0, 1.0, 0.75, 1.0, 0.9, 0.55, 0.28, 0.2]))
    def src(s, dt):
        a = amp(s.t); n = np.clip(0.9+0.5*s.noise(1.6, s.t*16), 0.3, 1.6); k = np.clip(jet*dt*60, 0, 1); q = s.q; q[..., W] += k*(27*a*n-q[..., W]); q[..., U] += k*(4*s.noise(1.8, s.t*14, 1)-q[..., U]); q[..., V] += k*(4*s.noise(1.8, s.t*14, 2)-q[..., V]); q[..., Y] += k*(1.1*min(1, a*1.4)-q[..., Y]); q[..., H] += k*(1-q[..., H]); q[..., D] += k*(0.45-q[..., D])*0.5
        if s.t < 0.10: k = np.clip(ball*dt*40, 0, 1); q[..., Y] += k*(1.2-q[..., Y]); q[..., H] += k*(1-q[..., H]); q[..., D] += k*0.6
    def div(s): return ball*np.float32(330*np.exp(-(s.t/0.06)**2))+jet*np.float32(7*amp(s.t))
    for i in range(frames):
        m = 10 if i < 6 else 4
        for j in range(m): s.step(1/24/m, buoy=15, eps=0.28, cool=0.45, burn=0.95, soot=1.4, diss=0.05, src=src, div=div, solid=box)
        s.save("cookoff", i)
        if i % 20 == 0: print("cookoff", i, "W", round(float(s.q[..., W].max()), 1), "D", round(float(s.q[..., D].max()), 2), flush=True)

def screen(frames=130):
    """烟幕弹：车前一排空爆，白烟带着下落的碎片拖尾，连成一堵墙。车在原点朝 +x"""
    s = Sim((8, -26, 0), (46, 26, 15), 0.27, wind=(0.5, 1.1, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ; r = np.random.RandomState(3); B = []; P = []
    for i, a in enumerate(np.linspace(-46, 46, 12)): a = np.radians(a+r.uniform(-2, 2)); R = r.uniform(25, 30); B.append((R*np.cos(a), R*np.sin(a), r.uniform(4.0, 6.5), 0.02+0.035*(i % 6)+r.uniform(0, 0.05)))
    for b in B:
        for k in range(16): v = r.randn(3); v = v/np.linalg.norm(v)*r.uniform(5, 13); v[2] = abs(v[2])*0.5-1; P.append((b, v, r.uniform(0.8, 1.6)))
    def blob(x, y, z, R, f):
        i0, i1 = [int((c-s.lo[0])/s.h) for c in (x-2.5*R, x+2.5*R)]; j0, j1 = [int((c-s.lo[1])/s.h) for c in (y-2.5*R, y+2.5*R)]; k0, k1 = [int(c/s.h) for c in (z-2.5*R, z+2.5*R)]; sl = (slice(max(k0, 0), max(k1+2, 1)), slice(max(j0, 0), max(j1+2, 1)), slice(max(i0, 0), max(i1+2, 1))); g = np.exp(-((s.X[sl[2]]-x)**2+(s.Yc[sl[1]][:, None]-y)**2+(s.Z[sl[0]][:, None, None]-z)**2)/R**2); f(sl, g)
    def src(s, dt):
        q = s.q; nz = np.broadcast_to(s.noise(1.3, 0.4, 2), q.shape[:3])
        for x, y, z, t0 in B:
            t = s.t-t0
            if 0 <= t < 0.12: blob(x, y, z, 0.75, lambda sl, g: q[sl].__setitem__((..., D), q[sl][..., D]+g*dt*70*np.clip(0.55+1.6*nz[sl], 0, 2.2)))
        for (x, y, z, t0), v, life in P:
            t = s.t-t0
            if 0 <= t < life:
                k = (1-np.exp(-1.7*t))/1.7; px, py, pz = x+v[0]*k, y+v[1]*k, z+v[2]*k-2.6*t*t
                if pz > 0.2: blob(px, py, max(pz, 0.2), 0.42, lambda sl, g: q[sl].__setitem__((..., D), q[sl][..., D]+g*dt*8.5))
                elif t < life: blob(px, py, 0.3, 0.7, lambda sl, g: q[sl].__setitem__((..., D), q[sl][..., D]+g*dt*3.0))
    def div(s):
        E = np.zeros(s.q.shape[:3], np.float32)
        for x, y, z, t0 in B:
            t = s.t-t0
            if 0 <= t < 0.12: blob(x, y, z, 0.8, lambda sl, g: E.__setitem__(sl, E[sl]+g*110*np.exp(-(t/0.05)**2)))
        return E*np.clip(0.8+1.5*s.noise(1.1, 0.4+s.t*3, 5), 0.0, 2.2)
    def force(s, dt):      # 打散圆球：空爆的烟是一团团撕开的
        q = s.q; g = dt*np.clip(q[..., D]*1.5, 0, 1)*(0.35+math.exp(-s.t/1.2)); q[..., U] += g*(s.noise(0.5, s.t*2.2, 4)*26+s.noise(1.35, s.t*4, 7)*20); q[..., V] += g*(s.noise(0.5, s.t*2.2, 5)*26+s.noise(1.35, s.t*4, 8)*20); q[..., W] += g*(s.noise(0.5, s.t*2.2, 6)*20+s.noise(1.35, s.t*4, 9)*18)
    for i in range(frames):
        m = 6 if i < 14 else 2
        for j in range(m): s.step(1/24/m, buoy=0, weight=-0.10, eps=0.40, src=src, force=force, div=div if s.t < 0.6 else None, diss=0.03)
        s.save("screen", i)
        if i % 20 == 0: print("screen", i, "D", round(float(s.q[..., D].max()), 2), flush=True)

def smoke1(frames=228, h=0.14, name="smoke1"):
    """游戏里的一团烟幕（约 15 米宽、六七米高）：三颗在三四米高炸开，碎片拖着烟洒下来，落地接着冒，慢慢堆成一堵厚墙；五秒以后稳定下来，截一段接成圈"""
    s = Sim((-11.5, -11.5, 0), (11.5, 11.5, 11.5), h, wind=(0.45, 0.2, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ; r = np.random.RandomState(8); B = [(0.3, 0.2, 3.9, 0.0), (3.6, 1.9, 3.1, 0.07), (-3.4, -1.6, 3.3, 0.12)]; P = []
    for b in B:
        for k in range(15): v = r.randn(3); v = v/np.linalg.norm(v)*r.uniform(2.5, 8); v[2] = abs(v[2])*0.7; P.append((b, v, r.uniform(0.7, 1.3), r.uniform(0.5, 1.7), r.uniform(0, 9)))
    def blob(x, y, z, R, f):
        i0, i1 = [int((c-s.lo[0])/s.h) for c in (x-2.5*R, x+2.5*R)]; j0, j1 = [int((c-s.lo[1])/s.h) for c in (y-2.5*R, y+2.5*R)]; k0, k1 = [int(c/s.h) for c in (z-2.5*R, z+2.5*R)]; sl = (slice(max(k0, 0), max(k1+2, 1)), slice(max(j0, 0), max(j1+2, 1)), slice(max(i0, 0), max(i1+2, 1))); g = np.exp(-((s.X[sl[2]]-x)**2+(s.Yc[sl[1]][:, None]-y)**2+(s.Z[sl[0]][:, None, None]-z)**2)/R**2).astype(np.float32); f(sl, g)
    def src(s, dt):
        q = s.q; nz = np.broadcast_to(s.noise(1.3, 0.4, 2), q.shape[:3])
        for x, y, z, t0 in B:
            t = s.t-t0
            if 0 <= t < 0.12: blob(x, y, z, 0.8, lambda sl, g: q[sl].__setitem__((..., D), q[sl][..., D]+g*dt*75*np.clip(0.55+1.6*nz[sl], 0, 2.2)))
        for (x, y, z, t0), v, life, amp, ph in P:
            t = s.t-t0
            if t < 0: continue
            k = (1-np.exp(-1.7*t))/1.7; px, py, pz = x+v[0]*k, y+v[1]*k, z+v[2]*k-2.6*t*t
            if pz > 0.2 and t < life: blob(px, py, max(pz, 0.2), 0.42, lambda sl, g: q[sl].__setitem__((..., D), q[sl][..., D]+g*dt*8.5))
            else:      # 落在地上接着烧：一股一股往外冒
                t1 = min(t, 3.0); k = (1-np.exp(-1.7*min(t1, 1.1)))/1.7; px, py = x+v[0]*k, y+v[1]*k; a = amp*(0.55+0.45*math.sin(s.t*2.1+ph))*(1.0 if t < 3 else 0.8)
                def emit(sl, g, a=a): w = np.clip(g*dt*6, 0, 1); q[sl][..., D] += g*dt*6.5*a; q[sl][..., W] += w*(2.3*a-q[sl][..., W])
                blob(px, py, 0.35, 0.55, emit)
    def div(s):
        E = np.zeros(s.q.shape[:3], np.float32)
        for x, y, z, t0 in B:
            t = s.t-t0
            if 0 <= t < 0.12: blob(x, y, z, 0.85, lambda sl, g: E.__setitem__(sl, E[sl]+g*105*np.exp(-(t/0.05)**2)))
        return E*np.clip(0.8+1.5*s.noise(1.1, 0.4+s.t*3, 5), 0.0, 2.2)
    def force(s, dt):
        q = s.q; e = 0.30+math.exp(-s.t/1.2); g = dt*np.clip(q[..., D]*1.5, 0, 1)*e; q[..., U] += g*(s.noise(0.5, s.t*2.0, 4)*24+s.noise(1.35, s.t*3.6, 7)*18); q[..., V] += g*(s.noise(0.5, s.t*2.0, 5)*24+s.noise(1.35, s.t*3.6, 8)*18); q[..., W] += g*(s.noise(0.5, s.t*2.0, 6)*16+s.noise(1.35, s.t*3.6, 9)*16)
    for i in range(frames):
        m = 6 if i < 14 else 2
        for j in range(m): s.step(1/24/m, buoy=0, weight=0.03, eps=0.46, src=src, force=force, div=div if s.t < 0.6 else None, diss=0.10 if s.t < 2 else 0.24, drag=0.25)
        s.save(name, i)
        if i % 20 == 0: print(name, i, "D", round(float(s.q[..., D].max()), 2), "合计", round(float(s.q[..., D].sum()*s.h**3), 1), flush=True)

def smoke1_lo(): smoke1(228, 0.30, "smoke1_lo")

def downwash(frames=90, pre=70):
    """旋翼下洗：气流砸到地面后向四周铺开，把沙卷起来"""
    s = Sim((-24, -24, 0), (24, 24, 14), 0.34, wind=(1.0, 0.5, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ; r = np.sqrt(X**2+Y_**2); jet = np.exp(-(r/5.6)**6)*((Z > 8.5) & (Z < 11.5))
    def src(s, dt):
        q = s.q; k = np.clip(jet*dt*10, 0, 1); q[..., W] += k*(-15*(0.8+0.6*s.noise(0.35, s.t*2))-q[..., W]); sp = np.sqrt(q[1:4, ..., U]**2+q[1:4, ..., V]**2).mean(0); n = np.clip(0.6+1.1*s.noise(0.55, s.t*1.6, 7)[0]+0.7*s.noise(1.5, s.t*3, 8)[0], 0, 2.6); e = np.clip(sp-3.0, 0, 11)*n*dt; q[0:2, ..., S] += e*1.5; q[0:3, ..., W] += e*2.6
    def force(s, dt): q = s.q; g = dt*np.clip(q[..., S], 0, 1.0); q[..., U] += g*s.noise(0.38, s.t*1.8, 4)*16; q[..., V] += g*s.noise(0.38, s.t*1.8, 5)*16; q[..., W] += g*(s.noise(0.38, s.t*1.8, 6)*15+4.0)
    for i in range(-pre, frames):
        s.step(1/24, buoy=0, eps=0.40, src=src, force=force, settle=0.15, sdiss=0.12)
        if i >= 0: s.save("downwash", i)
        if i % 40 == 0: print("downwash", i, "S", round(float(s.q[..., S].max()), 2), "W", round(float(s.q[..., W].max()), 1), flush=True)

def exhaust(frames=60, pre=6):
    """发动机排烟：从车体左后方的格栅喷出来，轰一脚油门先黑后淡。+x = 车尾方向"""
    s = Sim((-0.8, -2.2, 0), (7.2, 2.2, 5.0), 0.06, wind=(0.5, 0.3, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ; e = np.exp(-((X-0.05)/0.16)**2-(Y_/0.42)**4-((Z-1.35)/0.17)**4)
    def src(s, dt):
        t = s.t-pre/24; a = 0.35+1.0*np.exp(-((t-0.42)/0.30)**2)+0.35*(t > 0.5); n = np.clip(0.8+0.8*s.noise(3.0, s.t*14), 0.1, 1.8); k = np.clip(e*dt*40, 0, 1); q = s.q; q[..., U] += k*(6.5*a*n-q[..., U]); q[..., W] += k*(1.0*a-q[..., W]); q[..., V] += k*(1.4*s.noise(3.4, s.t*12, 1)-q[..., V]); q[..., H] += k*(1.0-q[..., H]); q[..., D] += k*(1.0*a*n-q[..., D])
    for i in range(-pre, frames):
        for j in range(4): s.step(1/96, buoy=5.5, eps=0.28, cool=0.9, diss=0.55, src=src)
        if i >= 0: s.save("exhaust", i)

if __name__ == "__main__":
    for k in sys.argv[1:]: t = time.time(); globals()[k](); print("DONE", k, round(time.time()-t), "s", flush=True)
