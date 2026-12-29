# 全面大战场——宣传片（12-12 用户「看最新版 给我生成一个极其牛逼大宣传片」）：Blender Cycles 逐帧渲（游戏里的真模型，沙漠夕阳，
#   同 tools/promo/promo_scene.py 的 desert 宣传图），每个镜头一个进程、一帧一张 PNG（已有的跳过：断了接着渲）；
#   字幕、调色、配乐在 tools/trailer/blender_post.py 里合成成片
#   用法（仓库根目录，Blender 当 Python 模块用：pip install bpy）：
#     python tools/trailer/blender_trailer.py <镜头名> <输出目录> [宽 高 采样]
#   镜头：dunes advance fire jet helis boom hero（顺序同成片）
import math, os, random, sys
import bpy
from mathutils import Vector, Matrix, Euler

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SHOT = sys.argv[1]
OUTDIR = sys.argv[2]
RW = int(sys.argv[3]) if len(sys.argv) > 3 else 1280
RH = int(sys.argv[4]) if len(sys.argv) > 4 else 720
SPP = int(sys.argv[5]) if len(sys.argv) > 5 else 16

# promo_scene.py 当库用（不跑它的 __main__）
_lib = os.path.join(REPO, "tools", "promo", "promo_scene.py")
_argv = sys.argv
sys.argv = [_lib, "--", "desert", "/dev/null", "final", str(RW), str(RH)]
L = {"__name__": "lib", "__file__": _lib}
exec(compile(open(_lib, encoding="utf-8").read(), _lib, "exec"), L)
sys.argv = _argv
L["render"] = lambda path: None
S = L["S"]
FPS = 24
N = {"dunes": 108, "advance": 120, "fire": 96, "jet": 96, "helis": 120, "boom": 132, "hero": 180}


def V(*a):
    return Vector(a)


def look(ob, loc, tgt, roll=0.0):
    ob.location = loc
    q = (tgt - loc).to_track_quat("-Z", "Y")
    ob.rotation_euler = (q @ Euler((0, 0, roll)).to_quaternion()).to_euler()


def world(az=-24.0, el=3.2):
    sc = L["reset"]()
    terr = L["Terrain"](size=6000, n=420, flat_r=90, hill_r=520, hill_amp=18, mtn_r=1500, mtn_amp=110, craters=())
    terr.build(L["sand_material"]())
    L["sky"](elev_deg=el, azim_deg=az, strength=0.5, dust=4.0, air=1.6, sun_str=4.2, sun_temp=3000, sun_size=1.4)
    return sc, terr


def settings(sc):
    sc.render.resolution_x, sc.render.resolution_y = RW, RH
    sc.render.use_persistent_data = True
    sc.render.image_settings.color_depth = "8"
    cy = sc.cycles
    cy.samples = SPP
    cy.adaptive_threshold = 0.06
    cy.volume_step_rate = 3.0
    cy.max_bounces, cy.diffuse_bounces, cy.glossy_bounces, cy.transmission_bounces = 4, 2, 1, 2
    cy.transparent_max_bounces = 8
    sc.view_settings.exposure = -0.2


def new_objs(fn, *a, **k):
    before = set(bpy.data.objects)
    r = fn(*a, **k)
    return r, [o for o in bpy.data.objects if o not in before]


def hinge(objs, pivot, parent=None, name="Hinge"):
    # 一个空物体当转轴：objs 挂到它下面（保持位置），它挂在 parent（车 / 飞机的根）下面、朝向同根（不带缩放）
    h = L["link"](bpy.data.objects.new(name, None))
    bpy.context.view_layer.update()
    if parent:
        h.parent = parent
        rot = parent.matrix_world.to_3x3().normalized().to_4x4()
        h.matrix_world = Matrix.Translation(pivot) @ rot
    else:
        h.location = pivot
    bpy.context.view_layer.update()
    for o in objs:
        mw = o.matrix_world.copy()
        o.parent = h
        o.matrix_world = mw
    bpy.context.view_layer.update()
    return h


def bbox_center(objs):
    pts = [o.matrix_world @ Vector(c) for o in objs if o.type == "MESH" for c in o.bound_box]
    return sum(pts, Vector()) / max(1, len(pts))


def parts(objs, key):
    return [o for o in objs if o.type == "MESH" and ("__" + key) in o.name]


def shake(f, f0, amp, decay=10.0):
    if f < f0:
        return Vector()
    k = amp * math.exp(-(f - f0) / decay)
    r = random.Random(f * 7919)
    return V(r.uniform(-1, 1), r.uniform(-1, 1), r.uniform(-1, 1)) * k


def heli(terr, loc, yaw):
    hr, ho = L["import_model"]("air", "z10")
    hr.location = loc
    hr.rotation_euler = Euler((math.radians(-7), 0, math.radians(yaw)), "YXZ")
    bpy.context.view_layer.update()
    rot = parts(ho, "Rotor")
    trot = parts(ho, "TRotor")
    rot = [o for o in rot if o not in trot]
    hm = hinge(rot, bbox_center(rot), hr, "MainRotor") if rot else None
    ht = hinge(trot, bbox_center(trot), hr, "TailRotor") if trot else None
    return hr, hm, ht


def jet_with_ab(loc, heading, bank, pitch):
    jr, made = new_objs(L["jet"], "j20", loc, heading, bank_deg=bank, pitch_deg=pitch)
    bpy.context.view_layer.update()
    for o in made:
        if o.name.startswith("AB"):
            mw = o.matrix_world.copy()
            o.parent = jr
            o.matrix_world = mw
    return jr


# ---------------------------------------------------------------- 镜头
def shot_dunes(sc, terr):
    # 开场：贴着沙丘往夕阳飞，远处一根黑烟柱
    cam = L["camera"](V(0, -60, 3), V(0, 100, 3), lens=28)
    sd = V(math.sin(math.radians(-24)), math.cos(math.radians(-24)), 0)
    far = sd * 1300 + V(220, 0, 0)
    far.z = float(terr.h(far.x, far.y))
    for k in range(6):
        L["volume_blob"]("FarSmoke%d" % k, far + V(k * 8, 0, 20 + k * 32), 18 + k * 7, color=(0.06, 0.05, 0.045), density=1.4 - k * 0.15,
                         noise_scale=0.8, stretch=(0.7, 0.7, 1.2))
    L["fireball"]("FarFire", far + V(0, 0, 6), 9, None, temp=1800, strength=6, rough=0.7)
    L["fill_light"](cam, 0.35, color=(1.0, 0.8, 0.62))

    def upd(f, t):
        p = V(-30 + 40 * t, -80 + 140 * t, 0)
        p.z = float(terr.h(p.x, p.y)) + 1.6 + 1.4 * t + 0.25 * math.sin(f * 0.11)
        look(cam, p, p + sd * 200 + V(0, 0, 8 - 3 * t), roll=0.03 * math.sin(f * 0.05))
    return upd


def shot_advance(sc, terr):
    # 99A 从沙丘那头冲过来，扬起一路沙尘；镜头贴地往后退
    tk, tko = L["import_model"]("veh", "ztz99a2")
    L["dirty_up"](tko, 0.35)
    dust = [L["volume_blob"]("Dust%d" % k, V(0, 0, 0), 2.2 + k * 1.4, color=(0.62, 0.47, 0.3), density=0.55 - k * 0.07, noise_scale=1.4,
                             stretch=(1.4, 1.0, 0.6)) for k in range(5)]
    cam = L["camera"](V(-5, 0, 1.3), V(0, 100, 2), lens=35)
    L["fill_light"](cam, 0.45, color=(1.0, 0.8, 0.62))

    def upd(f, t):
        y = 210 - 196 * t ** 0.85   # 冲到镜头跟前（最后 14 米）
        x = 5 + 4 * math.sin(t * 1.4)
        L["place"](tk, terr, x, y, 180 + 10 * math.cos(t * 1.4))
        bpy.context.view_layer.update()
        for k, d in enumerate(dust):
            q = V(x, y + 7 + k * 5.5, 0)
            q.z = float(terr.h(q.x, q.y)) + 1.0 + k * 0.6
            d.location = q
        cp = V(-5, -4 - 2 * t, 0)
        cp.z = float(terr.h(cp.x, cp.y)) + 1.1
        tg = V(x, y, float(terr.h(x, y)) + 2.0)
        look(cam, cp, tg + V(0, 0, 0.3 * math.sin(f * 0.3)))
    return upd


def shot_fire(sc, terr):
    # 炮塔转过来、开炮：炮口焰一闪、炮口烟冲出去、车身一顿、镜头震
    tk, tko = L["import_model"]("veh", "ztz99a2")
    L["place"](tk, terr, 0, 30, 90)   # 车头朝 −X（画面左）
    L["dirty_up"](tko, 0.35)
    bpy.context.view_layer.update()
    x0, x1, y0, y1, z0, z1 = L["model_extent"](tk, tko)
    tur = parts(tko, "Turret") + parts(tko, "Gun")
    piv = bbox_center(parts(tko, "Turret"))
    th = hinge(tur, piv, tk, "Tur")
    _, fl = new_objs(L["tank_fire"], tk, (0.0, y1, z1 * 0.78), (0.0, y1 + 30, z1 * 0.78), scale=0.9, light=4000, smoke=False)
    flash = list(fl)
    # 炮口烟：几团往前冲、变大
    muz = L["world_point"](tk, (0.0, y1, z1 * 0.78))
    gdir = (L["world_point"](tk, (0.0, y1 + 30, z1 * 0.78)) - muz).normalized()
    smk = [L["volume_blob"]("MzS%d" % k, muz, 1.0, color=(0.55, 0.48, 0.4), density=0.9, noise_scale=1.6) for k in range(4)]
    dust = L["volume_blob"]("MzGround", muz + V(0, 0, -2.0), 1.0, color=(0.66, 0.5, 0.32), density=0.35, noise_scale=1.2, stretch=(2.2, 2.0, 0.45))
    cam = L["camera"](V(9, 22, 3.6), V(-10, 30, 3.2), lens=30)
    L["fill_light"](cam, 0.5, color=(1.0, 0.8, 0.62))
    F0 = 52
    base = tk.matrix_world.copy()

    def upd(f, t):
        a = math.radians(38) * max(0.0, 1 - f / 40.0) ** 2   # 炮塔从 38° 转回正前
        th.rotation_euler = (0, 0, a)
        on = F0 <= f <= F0 + 2
        for o in flash:
            o.hide_render = not on
        rec = 0.35 * math.exp(-max(0, f - F0) / 4.0) if f >= F0 else 0.0
        tk.matrix_world = Matrix.Translation(-gdir * rec) @ base
        for k, s in enumerate(smk):
            if f < F0:
                s.hide_render = True
                continue
            s.hide_render = False
            u = (f - F0) / 30.0
            s.location = muz + gdir * (2.0 + (k + 1) * 3.2 * (1 - math.exp(-u * 3))) + V(0, 0, 0.6 * u)
            sz = (0.6 + k * 0.5) * (1 + 2.5 * u)
            s.scale = (sz * 1.3, sz, sz * 0.8)
        dust.hide_render = f < F0
        u = max(0, f - F0) / 30.0
        dust.scale = (3 + 5 * u, 3 + 4 * u, 0.8 + 0.6 * u)
        cp = V(9 - 1.5 * t, 22 - 3 * t, 3.6) + shake(f, F0, 0.18, 7)
        look(cam, cp, V(-12, 30, 3.0) + shake(f, F0, 0.4, 7))
    return upd


def shot_jet(sc, terr):
    # 歼-20 贴着头顶冲过去、开着加力，镜头跟着甩
    cam = L["camera"](V(0, 0, 1.6), V(-300, 170, 30), lens=32)
    L["fill_light"](cam, 0.4, color=(1.0, 0.8, 0.62))
    def path(s):   # 从左前方斜着冲过来，贴着镜头前面四五十米横穿到右后方
        return V(-330 + 560 * s, 170 - 210 * s, 34 - 14 * s)
    jr = jet_with_ab(path(0), -60, -20, -2)

    def upd(f, t):
        p = path(t)
        d = path(min(1, t + 0.01)) - path(max(0, t - 0.01))
        hd = math.degrees(math.atan2(-d.x, d.y))
        jr.location = p
        jr.rotation_euler = Euler((math.radians(-2), math.radians(-25 - 40 * t), math.radians(hd)), "YXZ")
        c = V(0, 0, float(terr.h(0, 0)) + 1.6)
        lag = max(0.0, t - 0.02)   # 镜头追着飞机，晚一点点（甩过去的感觉）；离得最近那一下震
        look(cam, c + shake(f, 52, 0.06, 9), path(lag) + V(0, 0, 2), roll=0.05 - 0.1 * t)
    return upd


def shot_helis(sc, terr):
    # 两架直-10 贴着沙丘低空横穿，旋翼转着；镜头跟着摇
    cam = L["camera"](V(0, 0, 2.2), V(0, 100, 10), lens=50)
    L["fill_light"](cam, 0.45, color=(1.0, 0.8, 0.62))
    hs = [heli(terr, V(-150, 80, 14), -90), heli(terr, V(-175, 100, 19), -90)]

    def upd(f, t):
        for k, (hr, hm, ht) in enumerate(hs):
            x = -150 - 25 * k + 290 * t
            y = 80 + 20 * k
            z = float(terr.h(x, y)) + 12 + 6 * k + 1.5 * math.sin(f * 0.07 + k)
            hr.location = V(x, y, z)
            hr.rotation_euler = Euler((math.radians(-8), math.radians(3 * math.sin(f * 0.05 + k)), math.radians(-90)), "YXZ")
            if hm:
                hm.rotation_euler = (0, 0, f * math.radians(41))
            if ht:
                ht.rotation_euler = (f * math.radians(73), 0, 0)
        mid = V(-162 + 290 * t, 90, float(terr.h(0, 90)) + 15)
        c = V(-20 + 30 * t, 0, float(terr.h(0, 0)) + 2.2)
        look(cam, c, mid)
    return upd


def shot_boom(sc, terr):
    # 远处敌方 T-90M 被打中：火球炸开、炮塔掀上天、黑烟柱往上冲，沙尘一圈散开
    tk, tko = L["import_model"]("veh", "t90m")
    L["place"](tk, terr, 6, 95, 205)
    L["dirty_up"](tko, 0.6)
    bpy.context.view_layer.update()
    tur = parts(tko, "Turret") + parts(tko, "Gun") + parts(tko, "RwsGun")
    piv = bbox_center(parts(tko, "Turret"))
    th = hinge(tur, piv, None, "TurToss")
    p0 = th.location.copy()
    g = V(6, 95, float(terr.h(6, 95)))
    # 火球：体积火（同残骸着火那种，不是发光的实心球）——里面亮、外面一圈黑烟卷着
    fb = L["volume_blob"]("Boom", g + V(0, 0, 2.5), 1.0, color=(0.09, 0.06, 0.04), density=3.0, noise_scale=1.5, fire=40, fire_temp=1900)
    fb2 = L["volume_blob"]("Boom2", g + V(0, 0, 4), 1.0, color=(0.06, 0.05, 0.045), density=2.2, noise_scale=1.2, fire=9, fire_temp=1300)
    smoke = [L["volume_blob"]("Col%d" % k, g, 1.0, color=(0.05, 0.045, 0.04), density=2.0 - k * 0.2, noise_scale=1.1) for k in range(7)]
    ring = L["volume_blob"]("Ring", g, 1.0, color=(0.5, 0.4, 0.28), density=0.3, noise_scale=1.3, stretch=(1, 1, 0.25))
    fire = L["volume_blob"]("WreckFire", g + V(0, 0, 2.5), 3.0, color=(0.05, 0.04, 0.035), density=3.5, noise_scale=1.5, fire=6, fire_temp=1400)
    _, pls = new_objs(L["point_light"], g + V(0, 0, 4), 60000, (1.0, 0.5, 0.15), 3)
    cam = L["camera"](V(-14, 0, 1.6), V(6, 95, 6), lens=40)
    L["fill_light"](cam, 0.45, color=(1.0, 0.8, 0.62))
    F0 = 22

    def upd(f, t):
        u = (f - F0) / FPS   # 炸了多少秒
        hit = f >= F0
        for o in (fb, fb2, ring, fire):
            o.hide_render = not hit
        for o in pls:
            o.hide_render = not hit
            if o.type == "LIGHT":
                o.data.energy = 60000 * math.exp(-max(0, u) * 2.0) + 6000
        if hit:
            r1 = 1 + 6 * (1 - math.exp(-u * 7))
            fb.scale = (r1, r1, r1 * 0.85)
            fb.hide_render = u > 0.6
            r2 = 2 + 6 * (1 - math.exp(-u * 3))
            fb2.scale = (r2, r2, r2 * 0.8)
            fb2.location = g + V(0, 0, 4 + 6 * u)
            fb2.hide_render = u > 1.4
            ring.scale = (3 + 22 * (1 - math.exp(-u * 2.5)),) * 2 + (1.5 + 2 * u,)
            # 炮塔：往上飞、翻滚，落回来
            tt = min(u, 2.4)
            th.location = p0 + V(2.5 * tt, -1.2 * tt, 16 * tt - 4.9 * tt * tt * 1.4)
            th.rotation_euler = (1.6 * tt, -0.9 * tt, 0.7 * tt)
        else:
            th.location = p0
            th.rotation_euler = (0, 0, 0)
        for k, s in enumerate(smoke):
            if not hit or u < 0.15 + k * 0.12:
                s.hide_render = True
                continue
            s.hide_render = False
            a = u - (0.15 + k * 0.12)
            s.location = g + V(1.2 * k + 1.5 * a, 0, 4 + k * 4.5 + 5 * a)
            sz = 3 + k * 1.3 + 3.5 * a
            s.scale = (sz * 0.8, sz * 0.8, sz)
        c = V(-14 + 3 * t, 0 + 8 * t, float(terr.h(0, 0)) + 1.6) + shake(f, F0 + 5, 0.22, 10)
        look(cam, c, V(6, 95, 8 + 2 * t))
    return upd


def shot_hero(sc, terr_unused):
    # 收尾：宣传图那一幕，镜头慢慢推进；直升机、歼-20 飞着，99A 开一炮
    _, made = new_objs(L["shot_desert"])
    sc = bpy.context.scene
    settings(sc)
    cam = sc.camera
    c0 = cam.location.copy()
    rot0 = cam.rotation_euler.copy()
    flash = [o for o in made if o.name.split(".")[0] in ("MzCore", "MzOuter") or (o.type == "LIGHT" and o.data.type == "POINT")]
    jr = bpy.data.objects.get("R_j20")
    abs_ = [o for o in made if o.name.startswith("AB")]
    for o in abs_:
        mw = o.matrix_world.copy()
        o.parent = jr
        o.matrix_world = mw
    hel = [o for o in made if o.name.startswith("R_z10")]
    hs = []
    for hr in hel:
        objs = [o for o in hr.children_recursive]
        rot = [o for o in parts(objs, "Rotor") if "__TRotor" not in o.name]
        hs.append((hr, hr.location.copy(), hinge(rot, bbox_center(rot), hr, "MR") if rot else None))
    j0 = jr.location.copy() if jr else None
    jf = (jr.matrix_world.to_3x3() @ Vector((0, 1, 0))).normalized() if jr else None
    F0 = 96

    def upd(f, t):
        cam.location = c0 + V(0, -10 * (1 - t), -0.15 * (1 - t)) + shake(f, F0, 0.06, 8)
        cam.rotation_euler = rot0
        for o in flash:
            o.hide_render = not (F0 <= f <= F0 + 2)
        if jr:
            jr.location = j0 + jf * (-35 + 70 * t)
        for hr, h0, hm in hs:
            hr.location = h0 + V(-6 + 12 * t, 0, 0.6 * math.sin(f * 0.06))
            if hm:
                hm.rotation_euler = (0, 0, f * math.radians(41))
    return upd


SHOTS = {"dunes": shot_dunes, "advance": shot_advance, "fire": shot_fire, "jet": shot_jet, "helis": shot_helis, "boom": shot_boom, "hero": shot_hero}

if __name__ == "__main__":
    out = os.path.join(OUTDIR, SHOT)
    os.makedirs(out, exist_ok=True)
    n = N[SHOT]
    if all(os.path.exists(os.path.join(out, "%04d.png" % f)) for f in range(n)):
        print("已渲完", SHOT)
        sys.exit(0)
    if SHOT == "hero":
        sc = None
        upd = shot_hero(None, None)
        sc = bpy.context.scene
    else:
        sc, terr = world()
        upd = SHOTS[SHOT](sc, terr)
        settings(sc)
    only = os.environ.get("ONLY")   # 调画面：只渲这几帧（逗号分隔）
    frames = [int(x) for x in only.split(",")] if only else range(n)
    for f in frames:
        p = os.path.join(out, "%04d.png" % f)
        if os.path.exists(p) and not only:
            continue
        upd(f, f / (n - 1))
        bpy.context.view_layer.update()
        sc.render.filepath = p
        bpy.ops.render.render(write_still=True)
        print("FRAME", SHOT, f, flush=True)
