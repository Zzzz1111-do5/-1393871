"""第二部片子用的烟尘模拟（接着 fluid.py 的求解器）：
ribbon  行军纵队身后两百米长的尘带（坐标系跟着车走）
column  烧着的坦克上空一百多米高、被风吹斜的黑烟柱（远景用；近处的火和烟还是 fluid.wreck）
heburst 榴弹打在沙地上：一束束往上喷的沙柱，再塌下来铺开
graze   穿甲弹擦着沙脊打过去：顺着弹道方向的一扇沙
wall    几辆车一起放的烟幕，从空爆到连成墙、被风慢慢带走，八十秒
launch  防空导弹离筒：往后下方喷的尾焰把地上的沙和烟卷起来
用法：FILM=<工作目录> python fluid2.py ribbon column …"""
from fluid import *

def blobs(s):
    def blob(x, y, z, R, f):
        i0, i1 = [int((c-s.lo[0])/s.h) for c in (x-2.5*R, x+2.5*R)]; j0, j1 = [int((c-s.lo[1])/s.h) for c in (y-2.5*R, y+2.5*R)]; k0, k1 = [int(c/s.h) for c in (z-2.5*R, z+2.5*R)]; sl = (slice(max(k0, 0), max(k1+2, 1)), slice(max(j0, 0), max(j1+2, 1)), slice(max(i0, 0), max(i1+2, 1)))
        if min(s.X[sl[2]].size, s.Yc[sl[1]].size, s.Z[sl[0]].size) == 0: return
        f(sl, np.exp(-((s.X[sl[2]]-x)**2+(s.Yc[sl[1]][:, None]-y)**2+(s.Z[sl[0]][:, None, None]-z)**2)/R**2).astype(np.float32))
    return blob
def log(n, i, s, c=S): print(n, i, "max", round(float(s.q[..., c].max()), 2), "sum", round(float(s.q[..., c].sum()*s.h**3)), "W", round(float(s.q[..., W].max()), 1), flush=True)

def ribbon(frames=240, pre=420):
    """+x 是车头方向；顶风开，相对风速 13 米每秒"""
    s = Sim((-214, -27, 0), (9, 27, 25), 0.66, wind=(-13.0, 1.0, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ; ay = np.abs(Y_)
    rear = np.exp(-((X+5.2)/1.5)**2-((ay-1.4)/0.8)**2)*(Z < 1.6)
    def src(s, dt):
        g = 0.75+0.55*math.sin(s.t*2.1)*math.sin(s.t*0.83+1)+0.35*math.sin(s.t*5.3+2); n = np.clip(g+0.9*s.noise(0.55, s.t*4)+0.5*s.noise(1.1, s.t*8, 1), 0, 2.6); q = s.q; q[..., S] += dt*n*11.0*rear; k = np.clip(rear*dt*9, 0, 1); q[..., W] += k*(6.4*(0.75+1.0*s.noise(0.5, s.t*3, 2))-q[..., W]); q[..., V] += k*(np.sign(Y_)*2.2+3.4*s.noise(0.5, s.t*3, 3)-q[..., V]); q[..., U] += k*(-10-q[..., U])
    fall = np.exp(np.minimum(0, X+6)/70)
    def force(s, dt):
        q = s.q; g = dt*np.clip(q[..., S]*3.0, 0, 1)*(0.35+0.65*fall); q[..., U] += g*(s.noise(0.16, s.t*0.8, 4)*13+s.noise(0.42, s.t*1.8, 7)*9); q[..., V] += g*(s.noise(0.16, s.t*0.8, 5)*15+s.noise(0.42, s.t*1.8, 8)*10); q[..., W] += g*(s.noise(0.16, s.t*0.8, 6)*13+s.noise(0.42, s.t*1.8, 9)*9+2.3)
    for i in range(-pre, frames):
        s.step(1/20, buoy=0, eps=0.40, src=src, force=force, settle=0.05, sdiss=0.045, drag=0.10)
        if i >= 0: s.save("ribbon", i)
        if i % 60 == 0: log("ribbon", i, s)

def column(frames=330, pre=430):
    """风小一点、火旺一点：烟先直着往上冲，五六十米以上才被风带歪"""
    s = Sim((-20, -36, 0), (108, 36, 172), 1.06, wind=(2.2, 0, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ; sh = (0.45+0.75*np.clip(Z/90, 0, 1)); s.q[..., U] = 2.2*sh; e = np.exp(-((X**2+Y_**2)/2.7**2)**2)*(Z < 3.4)
    def src(s, dt):
        g = 0.95+0.25*math.sin(s.t*0.9)+0.2*math.sin(s.t*2.3+1); n = np.clip(g+0.6*s.noise(0.45, s.t*1.8), 0.25, 1.9); k = np.clip(e*dt*9*n, 0, 1); q = s.q; q[..., H] += k*(1.25-q[..., H]); q[..., W] += k*(8.0-q[..., W]); q[..., D] += dt*4.6*e*n
    def force(s, dt):
        q = s.q; q[..., U] += (2.2*sh-q[..., U])*min(1, dt*0.08); g = dt*np.clip(q[..., D]*3.0, 0, 1); q[..., U] += g*(s.noise(0.075, s.t*0.35, 4)*3.4+s.noise(0.21, s.t*0.9, 7)*3.0); q[..., V] += g*(s.noise(0.075, s.t*0.35, 5)*3.4+s.noise(0.21, s.t*0.9, 8)*3.0); q[..., W] += g*(s.noise(0.075, s.t*0.35, 6)*2.6+s.noise(0.21, s.t*0.9, 9)*2.8)
    for i in range(-pre, frames):
        s.step(1/12, buoy=17.0, eps=0.36, cool=0.050, diss=0.010, burn=0, soot=0, src=src, force=force)
        if i >= 0: s.save("column", i)
        if i % 60 == 0: log("column", i, s, D)

def _burst(name, s, jets, frames, ball, ring, fire=0.0, settle=0.7, weight=1.2, sd=0.30, buoy=5.0, divk=260.0):
    """沙地爆炸 / 弹着的公共部分：jets = [(x,y,z, vx,vy,vz, 半径, 寿命, 强度)]"""
    blob = blobs(s); X, Y_, Z = s.XX, s.YY, s.ZZ; r = np.sqrt(X**2+Y_**2)+1e-3
    nz_ = None
    def src(s, dt):
        nonlocal nz_
        q = s.q; nz_ = np.broadcast_to(np.clip(0.75+1.3*s.noise(1.5, s.t*5, 6), 0.05, 2.2), q.shape[:3])
        if s.t < 0.07:
            k = np.clip(ball*dt*45, 0, 1); n = np.clip(0.8+1.1*s.noise(1.0, 0.4, 2), 0.1, 2.0); q[..., S] += k*n*3.2
            if fire > 0: q[..., Y] += k*(fire-q[..., Y]); q[..., H] += k*(1-q[..., H]); q[..., D] += k*0.7
        if ring > 0 and s.t < 0.5: g = np.exp(-(Z/0.5)**2)*np.exp(-((r-1.5-13*s.t)/1.1)**2)*math.exp(-s.t/0.22); q[..., S] += dt*g*16*np.clip(0.7+s.noise(0.9, s.t*4, 3), 0, 2); k = np.clip(g*dt*30, 0, 1); q[..., U] += k*(ring*X/r-q[..., U]); q[..., V] += k*(ring*Y_/r-q[..., V]); q[..., W] += k*(1.8-q[..., W])
        for x, y, z, u, v, w, R, life, a in jets:
            if s.t > life: continue
            c = 1.25; f = (1-math.exp(-c*s.t))/c; px, py, pz = x+u*f, y+v*f, z+w*f-4.9*s.t*s.t*0.8; vv = math.exp(-c*s.t); R1 = R*(1+1.5*s.t)
            if pz < 0.1: continue
            def em(sl, g, a=a): k = np.clip(g*dt*16*vv, 0, 1); b = q[sl]; b[..., S] += g*dt*30*a*(1-s.t/life)*vv**1.7*nz_[sl]; b[..., U] += k*(u*vv-b[..., U]); b[..., V] += k*(v*vv-b[..., V]); b[..., W] += k*(w*vv-7.8*s.t-b[..., W])
            blob(px, py, pz, R1, em)
    def div(s): return ball*np.float32(divk*np.exp(-(s.t/0.045)**2))*np.clip(0.8+1.2*s.noise(1.2, 0.3, 5), 0, 2) if s.t < 0.16 else None
    def force(s, dt): q = s.q; g = dt*np.clip(q[..., S]+q[..., D], 0, 1)*(0.30+math.exp(-s.t/0.9)); [q.__setitem__((..., c), q[..., c]+g*(s.noise(0.55, s.t*2, 4+c)*17+s.noise(1.4, s.t*4, 8+c)*15)) for c in (U, V, W)]
    for i in range(frames):
        m = 9 if i < 5 else 5 if i < 14 else 2
        for j in range(m): s.step(1/24/m, buoy=buoy, weight=weight, eps=0.42, cool=1.6, burn=6.0, soot=1.0, src=src, div=div if s.t < 0.16 else None, force=force, settle=settle, sdiss=sd if s.t > 1.2 else 0.12, diss=0.25, drag=0.5)
        s.save(name, i)
        if i % 20 == 0: log(name, i, s)

def heburst(frames=130):
    s = Sim((-15, -15, 0), (15, 15, 27), 0.22, wind=(-1.4, 0.3, 0)); R = np.random.RandomState(4); J = []
    for i in range(95):
        k = i/95; a = R.uniform(0, 6.283); el = math.radians(R.uniform(58, 88) if k < 0.55 else R.uniform(34, 60) if k < 0.8 else R.uniform(12, 34)); v = R.uniform(20, 46)*(1.0 if k < 0.55 else 0.75 if k < 0.8 else 0.62); J.append((0.8*math.cos(a)*R.rand(), 0.8*math.sin(a)*R.rand(), 0.3, v*math.cos(el)*math.cos(a), v*math.cos(el)*math.sin(a), v*math.sin(el), R.uniform(0.16, 0.42), R.uniform(0.55, 1.5), R.uniform(0.35, 1.5)))
    ball = np.exp(-(((s.XX**2+s.YY**2)/1.3**2+(s.ZZ/1.0)**2))**1.2).astype(np.float32)*np.clip(0.6+1.6*s.noise(0.9, 0.2, 11), 0.05, 2.0).astype(np.float32); _burst("heburst", s, J, frames, ball, 15.0, fire=1.2, divk=330.0)

def graze(frames=110):
    s = Sim((-7, -9, 0), (33, 9, 14), 0.21, wind=(-1.0, 0.5, 0)); R = np.random.RandomState(9); J = []
    for i in range(30): a = R.normal(0, 0.17); el = math.radians(abs(R.normal(17, 11))+3); v = R.uniform(20, 58); J.append((R.uniform(-0.5, 3.5), R.normal(0, 0.25), 0.25, v*math.cos(el)*math.cos(a), v*math.cos(el)*math.sin(a), v*math.sin(el), R.uniform(0.25, 0.55), R.uniform(0.45, 1.15), R.uniform(0.5, 1.4)))
    for i in range(6): a = R.uniform(0, 6.283); J.append((0, 0, 0.3, 4*math.cos(a), 4*math.sin(a), R.uniform(9, 17), 0.45, 0.9, 1.0))
    ball = np.exp(-(((s.XX-1.0)/2.2)**2+(s.YY/0.8)**2+((s.ZZ-0.3)/0.8)**2)**1.5).astype(np.float32); _burst("graze", s, J, frames, ball, 0.0, fire=0.0, divk=170.0, weight=0.9)

def wall(frames=480):
    """三辆车面朝 -y 放的烟；6 帧每秒存。x 是墙的方向"""
    s = Sim((-128, -66, 0), (92, 30, 27), 0.76, wind=(-2.3, 0.6, 0)); r = np.random.RandomState(6); B = []; P = []; blob = blobs(s)
    for c, (cx, t1) in enumerate(((-46, 0.5), (0, 0.0), (47, 0.9))):
        for i, a in enumerate(np.linspace(-48, 48, 12)): a = math.radians(a+r.uniform(-3, 3)); R = r.uniform(36, 43); B.append((cx+R*math.sin(a), -R*math.cos(a)+r.uniform(-2, 2), r.uniform(4, 6.5), t1+0.03*(i % 6)))
    for b in B:
        for k in range(5): P.append((b[0]+r.normal(0, 3.2), b[1]+r.normal(0, 3.0), b[3]+r.uniform(0.6, 1.4), r.uniform(18, 48), r.uniform(0.6, 1.4), r.uniform(0, 9)))
    def src(s, dt):
        q = s.q
        for x, y, z, t0 in B:
            t = s.t-t0
            if 0 <= t < 0.25: blob(x, y, z, 1.7, lambda sl, g: q[sl].__setitem__((..., D), q[sl][..., D]+g*dt*22))
        for x, y, t0, life, a, ph in P:
            t = s.t-t0
            if 0 <= t < life:
                a2 = a*(1-t/life)**0.6*(0.7+0.4*math.sin(s.t*1.3+ph))
                def em(sl, g, a2=a2): b = q[sl]; b[..., D] += g*dt*2.3*a2; k = np.clip(g*dt*4, 0, 1); b[..., W] += k*(2.6*a2-b[..., W])
                blob(x, y, 0.7, 1.3, em)
    def div(s):
        E = np.zeros(s.q.shape[:3], np.float32); on = False
        for x, y, z, t0 in B:
            t = s.t-t0
            if 0 <= t < 0.25: on = True; blob(x, y, z, 1.7, lambda sl, g: E.__setitem__(sl, E[sl]+g*26*np.exp(-(t/0.12)**2)))
        return E if on else None
    def force(s, dt): q = s.q; e = 0.22+0.8*math.exp(-s.t/2.5); g = dt*np.clip(q[..., D]*1.8, 0, 1)*e; q[..., U] += g*(s.noise(0.14, s.t*0.6, 4)*11+s.noise(0.42, s.t*1.4, 7)*9); q[..., V] += g*(s.noise(0.14, s.t*0.6, 5)*11+s.noise(0.42, s.t*1.4, 8)*9); q[..., W] += g*(s.noise(0.14, s.t*0.6, 6)*8+s.noise(0.42, s.t*1.4, 9)*8)
    n = 0
    for i in range(frames*2):
        m = 3 if i < 14 else 1
        for j in range(m): s.step(1/12/m, buoy=0, weight=0.05, eps=0.42, src=src, force=force, div=div if s.t < 1.8 else None, diss=0.045, drag=0.10)
        if i % 2 == 1: s.save("wall", n); n += 1
        if i % 80 == 0: log("wall", i, s, D)

def launch(frames=150):
    """+x 是发射方向，筒口离地 3.6 米、仰角 38 度；两发，隔 1.1 秒"""
    s = Sim((-22, -11, 0), (14, 11, 16), 0.24, wind=(1.2, 0.6, 0)); X, Y_, Z = s.XX, s.YY, s.ZZ; el = math.radians(38); dx, dz = math.cos(el), math.sin(el); box = np.broadcast_to((np.abs(Y_) < 1.3) & (((X > -4.8) & (X < 0.5) & (Z > 0.5) & (Z < 1.35)) | ((X > 1.4) & (X < 4.6) & (Z > 0.5) & (Z < 2.5))), s.q.shape[:3]); blob = blobs(s)
    def src(s, dt):
        q = s.q
        for t0, y0 in ((0.0, -0.9), (1.1, 0.9)):
            t = s.t-t0
            if 0 <= t < 0.30:       # 离筒：尾焰往后下方砸
                a = math.exp(-(t/0.20)**2); bx, bz = -2.5*dx, 3.9-2.5*dz
                def em(sl, g): b = q[sl]; k = np.clip(g*dt*110*a, 0, 1); b[..., U] += k*(-85*dx-b[..., U]); b[..., W] += k*(-85*dz-b[..., W]); b[..., D] += k*(3.2-b[..., D]); b[..., Y] += k*(1.0-b[..., Y]); b[..., H] += k*(1-b[..., H])
                blob(bx, y0, bz, 0.55, em)
            if 0 <= t < 0.22:       # 飞出去的那一段
                d = 1.0+620*t*t+18*t
                for u in (0, 0.33, 0.66): dd = d-u*4; blob(dd*dx, y0, 3.9+dd*dz, 0.42, lambda sl, g: q[sl].__setitem__((..., D), q[sl][..., D]+g*dt*26))
        sp = np.sqrt(q[1:4, ..., U]**2+q[1:4, ..., V]**2).mean(0); n = np.clip(0.7+1.0*s.noise(1.1, s.t*2, 7)[0], 0, 2.2); e = np.clip(sp-2.5, 0, 14)*n*dt; q[0:2, ..., S] += e*3.4; q[0:4, ..., W] += e*6.0
    def force(s, dt): q = s.q; g = dt*np.clip(q[..., S]+q[..., D], 0, 1)*(0.35+math.exp(-(s.t % 1.1)/0.5)); [q.__setitem__((..., c), q[..., c]+g*(s.noise(0.6, s.t*2, 4+c)*18+s.noise(1.5, s.t*4, 8+c)*14)) for c in (U, V, W)]
    for i in range(frames):
        f = (i/24) % 1.1 if i/24 < 2.2 else 9; m = 12 if f < 0.35 else 4 if f < 0.8 else 2
        for j in range(m): s.step(1/24/m, buoy=3.0, weight=0.15, eps=0.42, cool=1.4, burn=7.0, soot=0.3, src=src, force=force, solid=box, settle=0.25, sdiss=0.12, diss=0.12, drag=0.5)
        s.save("launch", i)
        if i % 20 == 0: log("launch", i, s, D)

if __name__ == "__main__":
    for k in sys.argv[1:]: t = time.time(); globals()[k](); print("DONE", k, round(time.time()-t), "s", flush=True)
