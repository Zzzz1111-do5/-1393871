# 宣发封面（12-16 用户「你帮我上传发布以及宣发封面你自己做」「宣发图不要带文字」「太粗糙了」）：不带任何字的成图——Roblox 的游戏图标 + 缩略图
#   主视觉：黄昏逆光，一辆 99A 迎着镜头冲过来（镜头在它左前方、贴地），履带后面扬起被太阳照透的沙尘；后面跟着两辆 99A；
#   远处地平线上两柱燃烧的黑烟、两架直-10 低空压过来、高空一对歼-20 拉着尾迹；沙面有风吹的沙纹和起伏；浅景深（焦点在主车上）
#   烟、尘、火都是体积（不是半透明球）；调色：AgX + 雾（远处偏暖）+ 光晕 + 轻微色散 + 暗角
#   /usr/local/bin/blender -b --factory-startup -P tools/models/promo_cover.py -- <输出.png> [shot=hero|icon] [w=] [h=] [samples=128] [tex=2048]
#   其余可调：cang cdist ch（镜头从车头方向往左转几度、多远、多高）、cx cy cz / tx ty tz（直接给镜头位置、看向）、lens fstop shift ev saz sunoff sel
import bpy, math, os, random, sys
from mathutils import Matrix, Vector, Euler

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
pos = [a for a in argv if '=' not in a]
opt = dict(a.split('=', 1) for a in argv if '=' in a)
OUT = pos[0]
SHOT = opt.get('shot', 'hero')
W, H = int(opt.get('w', 1024 if SHOT == 'icon' else 1920)), int(opt.get('h', 1024 if SHOT == 'icon' else 1080))
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
random.seed(11)
bpy.ops.wm.read_factory_settings(use_empty=True)
scn = bpy.context.scene


def load(rel, hide_gear=False):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, 'models', rel))
    new = [o for o in bpy.data.objects if o not in before]
    root = bpy.data.objects.new('G_' + rel, None)
    scn.collection.objects.link(root)
    for o in new:
        if o.parent is None:
            o.parent = root
        if hide_gear and '__Gear' in o.name:
            o.hide_render = True
    return root, [o for o in new if o.type == 'MESH']


def bbox(objs, pred=None):
    bpy.context.view_layer.update()
    mn, mx = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in objs:
        if o.hide_render or (pred and not pred(o)):
            continue
        for c in o.bound_box:
            p = o.matrix_world @ Vector(c)
            mn = Vector(map(min, mn, p))
            mx = Vector(map(max, mx, p))
    return mn, mx


def put(root, objs, x, y, z, yaw, pitch=0.0, roll=0.0):
    mn, mx = bbox(objs)
    c = Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
    root.matrix_world = (Matrix.Translation(Vector((x, y, z))) @ Matrix.Rotation(math.radians(yaw), 4, 'Z')
                         @ Matrix.Rotation(math.radians(pitch), 4, 'X') @ Matrix.Rotation(math.radians(roll), 4, 'Y') @ Matrix.Translation(-c))


def heading(yaw):   # 模型的车头是 +Y：转 yaw 度以后车头朝哪
    return (Matrix.Rotation(math.radians(yaw), 3, 'Z') @ Vector((0, 1, 0))).normalized()


def vol_mat(name, col, density, noise=1.6, emit=None, emit_k=0.0, aniso=0.25, edge=0.45, lo=0.36, hi=0.74):
    # 体积：密度 = 底数 × 噪声（对象坐标，lo～hi 映射到 0～1）× 球形衰减（物体坐标长度 edge～1 → 1～0）
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type != 'OUTPUT_MATERIAL':
            nt.nodes.remove(n)
    out = nt.nodes['Material Output']
    pv = nt.nodes.new('ShaderNodeVolumePrincipled')
    pv.inputs['Color'].default_value = (*col, 1)
    pv.inputs['Anisotropy'].default_value = aniso
    tc = nt.nodes.new('ShaderNodeTexCoord')
    nz = nt.nodes.new('ShaderNodeTexNoise')
    nz.inputs['Scale'].default_value = noise
    nz.inputs['Detail'].default_value = 9
    nz.inputs['Roughness'].default_value = 0.6
    nz.inputs['Distortion'].default_value = 0.4
    nt.links.new(tc.outputs['Object'], nz.inputs['Vector'])
    mr = nt.nodes.new('ShaderNodeMapRange')
    mr.inputs['From Min'].default_value, mr.inputs['From Max'].default_value = lo, hi
    mr.clamp = True
    nt.links.new(nz.outputs['Fac'], mr.inputs['Value'])
    ln = nt.nodes.new('ShaderNodeVectorMath')
    ln.operation = 'LENGTH'
    nt.links.new(tc.outputs['Object'], ln.inputs[0])
    fo = nt.nodes.new('ShaderNodeMapRange')
    fo.interpolation_type = 'SMOOTHSTEP'
    fo.inputs['From Min'].default_value, fo.inputs['From Max'].default_value = edge * 0.85, 0.85   # 外面一层是 0：逆光里也看不出球的边
    fo.inputs['To Min'].default_value, fo.inputs['To Max'].default_value = 1.0, 0.0
    fo.clamp = True
    nt.links.new(ln.outputs['Value'], fo.inputs['Value'])
    mul = nt.nodes.new('ShaderNodeMath')
    mul.operation = 'MULTIPLY'
    nt.links.new(mr.outputs['Result'], mul.inputs[0])
    nt.links.new(fo.outputs['Result'], mul.inputs[1])
    dn = nt.nodes.new('ShaderNodeMath')
    dn.operation = 'MULTIPLY'
    dn.inputs[1].default_value = density
    nt.links.new(mul.outputs[0], dn.inputs[0])
    nt.links.new(dn.outputs[0], pv.inputs['Density'])
    if emit:
        pv.inputs['Emission Color'].default_value = (*emit, 1)
        sq = nt.nodes.new('ShaderNodeMath')
        sq.operation = 'MULTIPLY'
        nt.links.new(mul.outputs[0], sq.inputs[0])
        nt.links.new(fo.outputs['Result'], sq.inputs[1])
        es = nt.nodes.new('ShaderNodeMath')
        es.operation = 'MULTIPLY'
        es.inputs[1].default_value = emit_k
        nt.links.new(sq.outputs[0], es.inputs[0])
        nt.links.new(es.outputs[0], pv.inputs['Emission Strength'])
    nt.links.new(pv.outputs[0], out.inputs['Volume'])
    return m


def fire_mat(name, k, density=0.7, noise=2.4, lo=0.3, hi=0.82, edge=0.1):
    # 炮口火光：热度 = 湍流噪声 × 球形衰减（外面一层是 0）；颜色按热度走色带（白 → 黄 → 橙 → 暗红 → 烟），发光 ∝ 热度³（中间亮得发白、边上暗红带烟）
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type != 'OUTPUT_MATERIAL':
            nt.nodes.remove(n)
    out = nt.nodes['Material Output']
    pv = nt.nodes.new('ShaderNodeVolumePrincipled')
    pv.inputs['Color'].default_value = (0.07, 0.055, 0.045, 1)
    pv.inputs['Anisotropy'].default_value = 0.1
    tc = nt.nodes.new('ShaderNodeTexCoord')
    oi = nt.nodes.new('ShaderNodeObjectInfo')
    rnd = nt.nodes.new('ShaderNodeVectorMath')
    rnd.operation = 'SCALE'
    nt.links.new(oi.outputs['Random'], rnd.inputs['Scale'])
    rnd.inputs[0].default_value = (37.0, 53.0, 71.0)
    ofs = nt.nodes.new('ShaderNodeVectorMath')
    ofs.operation = 'ADD'
    nt.links.new(tc.outputs['Object'], ofs.inputs[0])
    nt.links.new(rnd.outputs['Vector'], ofs.inputs[1])
    nz = nt.nodes.new('ShaderNodeTexNoise')
    nz.inputs['Scale'].default_value = noise
    nz.inputs['Detail'].default_value = 12
    nz.inputs['Roughness'].default_value = 0.66
    nz.inputs['Distortion'].default_value = 0.9
    nt.links.new(ofs.outputs['Vector'], nz.inputs['Vector'])
    mr = nt.nodes.new('ShaderNodeMapRange')
    mr.inputs['From Min'].default_value, mr.inputs['From Max'].default_value = lo, hi
    mr.clamp = True
    nt.links.new(nz.outputs['Fac'], mr.inputs['Value'])
    ln = nt.nodes.new('ShaderNodeVectorMath')
    ln.operation = 'LENGTH'
    nt.links.new(tc.outputs['Object'], ln.inputs[0])
    fo = nt.nodes.new('ShaderNodeMapRange')
    fo.interpolation_type = 'SMOOTHSTEP'
    fo.inputs['From Min'].default_value, fo.inputs['From Max'].default_value = edge, 0.85
    fo.inputs['To Min'].default_value, fo.inputs['To Max'].default_value = 1.0, 0.0
    fo.clamp = True
    nt.links.new(ln.outputs['Value'], fo.inputs['Value'])
    heat = nt.nodes.new('ShaderNodeMath')
    heat.operation = 'MULTIPLY'
    nt.links.new(mr.outputs['Result'], heat.inputs[0])
    nt.links.new(fo.outputs['Result'], heat.inputs[1])
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    cr = ramp.color_ramp
    cr.elements[0].position, cr.elements[0].color = 0.0, (0.05, 0.02, 0.01, 1)
    cr.elements[1].position, cr.elements[1].color = 1.0, (1.0, 0.96, 0.85, 1)
    for pos_, col_ in ((0.22, (0.45, 0.06, 0.01, 1)), (0.45, (1.0, 0.30, 0.03, 1)), (0.7, (1.0, 0.62, 0.14, 1)), (0.86, (1.0, 0.86, 0.5, 1))):
        e_ = cr.elements.new(pos_)
        e_.color = col_
    nt.links.new(heat.outputs[0], ramp.inputs['Fac'])
    nt.links.new(ramp.outputs['Color'], pv.inputs['Emission Color'])
    p3 = nt.nodes.new('ShaderNodeMath')
    p3.operation = 'POWER'
    p3.inputs[1].default_value = 3.0
    nt.links.new(heat.outputs[0], p3.inputs[0])
    ek = nt.nodes.new('ShaderNodeMath')
    ek.operation = 'MULTIPLY'
    ek.inputs[1].default_value = k
    nt.links.new(p3.outputs[0], ek.inputs[0])
    nt.links.new(ek.outputs[0], pv.inputs['Emission Strength'])
    sq = nt.nodes.new('ShaderNodeMath')
    sq.operation = 'SQRT'
    nt.links.new(heat.outputs[0], sq.inputs[0])
    dk = nt.nodes.new('ShaderNodeMath')
    dk.operation = 'MULTIPLY'
    dk.inputs[1].default_value = density
    nt.links.new(sq.outputs[0], dk.inputs[0])
    nt.links.new(dk.outputs[0], pv.inputs['Density'])
    nt.links.new(pv.outputs[0], out.inputs['Volume'])
    return m


def blob(loc, size, m, rot=None):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=1, location=loc)
    o = bpy.context.object
    o.scale = size if isinstance(size, (tuple, list, Vector)) else (size, size, size)
    o.rotation_euler = rot or Euler((random.uniform(0, 6.28), random.uniform(0, 6.28), random.uniform(0, 6.28)))
    o.data.materials.append(m)
    return o


def alpha_mat(name, col, alpha):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*col, 1)
    b.inputs['Roughness'].default_value = 1
    b.inputs['Alpha'].default_value = alpha
    m.blend_method = 'BLEND'
    return m


def ball(loc, r, m):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=8, radius=r, location=loc)
    o = bpy.context.object
    bpy.ops.object.shade_smooth()
    o.data.materials.append(m)
    o.visible_shadow = False
    return o


DUST = vol_mat('dust', (0.80, 0.60, 0.40), 0.34, noise=2.6, aniso=0.35, edge=0.25, lo=0.44, hi=0.78)        # 履带扬起的沙尘：逆光里往前散射（发亮）
DUST_LO = vol_mat('dustLo', (0.78, 0.58, 0.38), 0.2, noise=2.2, aniso=0.35, edge=0.2, lo=0.42, hi=0.8)
SMOKE = vol_mat('smoke', (0.075, 0.068, 0.062), 0.95, noise=3.8, aniso=0.25, edge=0.3, lo=0.5, hi=0.8)   # 深灰褐（不是纯黑）、里面一团团翻滚               # 燃烧的黑烟
FIRE = vol_mat('fire', (1.0, 0.5, 0.2), 0.3, noise=1.8, emit=(1.0, 0.4, 0.06), emit_k=60.0, edge=0.2)

# ---------------------------------------------------------------- 主角：99A 开炮的一瞬间
#   炮管后坐 1 格、车体被后坐力顶得车头微微抬起；炮口：白热的芯（往前拉长）→ 橙色火球 → 前头暗红带烟的一团，两边、上面甩出火舌；
#   外面一圈灰褐色炮烟；炮口冲击波砸到地上：炮口下面、前面掀起一大圈沙尘；后坐力把车身上的浮土震起来（车身、炮塔上一层尘），履带边上一圈
YAW = float(opt.get('yaw', 140.0))
FWD = heading(YAW)
SIDE = Vector((-FWD.y, FWD.x, 0))
hero, hobjs = load('veh/ztz99a2.glb')
put(hero, hobjs, 6, 0, 0, YAW, pitch=float(opt.get('rock', 0.8)))
hmn, hmx = bbox(hobjs)
HC = (hmn + hmx) / 2
for o in hobjs:   # 炮管后坐
    if '__Gun' in o.name:
        o.matrix_world = Matrix.Translation(-FWD * 1.0) @ o.matrix_world
gmn, gmx = bbox(hobjs, lambda o: '__Gun' in o.name)
gc = (gmn + gmx) / 2
glen = max((gmx - gmn).x, (gmx - gmn).y)
TIP = gc + FWD * (glen / 2 + 0.3)
TIP.z = gmx.z - (gmx.z - gmn.z) * 0.5
print('主车包围盒', tuple(round(v, 1) for v in hmn), tuple(round(v, 1) for v in hmx), '炮口', tuple(round(v, 1) for v in TIP), '车头', tuple(round(v, 2) for v in FWD))
ROT = Euler((0, 0, math.radians(YAW)))   # 局部 +Y 对着炮口方向
FK = float(opt.get('fire', 1.0))
FJET = fire_mat('fJet', 2600 * FK, density=2.0, noise=3.8, lo=0.3, hi=0.62)
for i, (d_, r_) in enumerate(((0.8, 0.65), (1.7, 0.85), (2.9, 1.1), (4.2, 1.4))):   # 炮口喷出去的一束：贴着炮口最白最亮
    blob(TIP + FWD * d_, (r_, r_ * 1.6, r_), FJET if i < 2 else fire_mat('fJet%d' % i, (1500 - i * 300) * FK, density=1.8, noise=3.6, lo=0.34, hi=0.62), rot=ROT)
FBALL = fire_mat('fBall', 300 * FK, density=1.6, noise=3.4, lo=0.42, hi=0.62)
for (d_, sz_) in ((4.4, (2.8, 3.4, 2.5)), (6.2, (2.4, 2.9, 2.2)), (5.2, (2.0, 2.4, 2.1))):   # 火球：几团叠着、边界翻卷
    blob(TIP + FWD * d_ + Vector((0, 0, random.uniform(-0.4, 0.6))) + SIDE * random.uniform(-0.8, 0.8), sz_, FBALL, rot=Euler((random.uniform(-0.4, 0.4), random.uniform(-0.4, 0.4), math.radians(YAW))))
blob(TIP + FWD * 8.4, (3.0, 2.9, 2.7), fire_mat('fFront', 50 * FK, density=1.4, noise=3.2, lo=0.45, hi=0.66), rot=ROT)
FPET = fire_mat('fPetal', 320 * FK, noise=3.2)
for s_ in (-1, 1):   # 两边甩出来的火舌（往外斜 35°）
    blob(TIP + FWD * 0.9 + SIDE * s_ * 2.3 + Vector((0, 0, 0.2)), (1.5, 2.3, 1.3), FPET, rot=Euler((0, 0, math.radians(YAW - s_ * 35))))
blob(TIP + FWD * 0.9 + Vector((0, 0, 1.8)), (1.3, 2.0, 1.5), FPET, rot=Euler((math.radians(30), 0, math.radians(YAW))))
RING = vol_mat('muzzleRing', (0.42, 0.38, 0.34), 0.7, noise=3.4, aniso=0.2, edge=0.25, lo=0.42, hi=0.8)
up_ = Vector((0, 0, 1))
for i in range(12):   # 炮口冲击波推出来的一圈烟环（绕着炮管轴线）
    a = i / 12 * 2 * math.pi
    rv = SIDE * math.cos(a) + up_ * math.sin(a)
    blob(TIP + FWD * 1.6 + rv * 3.6, (1.4, 1.1, 1.4), RING)
L0 = bpy.data.lights.new('flash', 'POINT')
L0.color, L0.energy, L0.shadow_soft_size = (1.0, 0.6, 0.28), 6e4 * FK, 3.5
lo0 = bpy.data.objects.new('flash', L0)
lo0.location = TIP + FWD * 5
scn.collection.objects.link(lo0)
L1 = bpy.data.lights.new('flashLow', 'POINT')   # 贴地照亮掀起来的沙尘
L1.color, L1.energy, L1.shadow_soft_size = (1.0, 0.55, 0.25), 1.5e4 * FK, 6
lo1 = bpy.data.objects.new('flashLow', L1)
lo1.location = Vector((TIP.x, TIP.y, 2.0)) + FWD * 7
scn.collection.objects.link(lo1)
GUNSMOKE = vol_mat('gunSmoke', (0.50, 0.44, 0.38), 0.6, noise=2.8, aniso=0.3, edge=0.25, lo=0.42, hi=0.78)
for i in range(6):   # 炮烟：火球前头、偏上一团团往前翻（不挡火光）
    u = i / 5
    blob(TIP + FWD * (14 + u * 18) + SIDE * random.uniform(-3, 3) + Vector((0, 0, 1.5 + u * 3)),
         Vector((1, 1.2, 0.85)) * (3.5 + u * 5), GUNSMOKE)
BLAST = vol_mat('blastDust', (0.52, 0.38, 0.25), 0.45, noise=3.2, aniso=0.25, edge=0.2, lo=0.46, hi=0.78)
G0 = Vector((TIP.x, TIP.y, 0)) + FWD * 4
for i in range(16):   # 冲击波砸在炮口下面的地上：贴地一圈往外翻的沙尘（前面多一点）
    a = i / 16 * 2 * math.pi
    dirv = Vector((math.cos(a), math.sin(a), 0))
    fw = max(0.0, dirv.dot(FWD))
    r = random.uniform(3, 7) + fw * 6
    blob(G0 + dirv * r + Vector((0, 0, random.uniform(0.6, 1.6) + fw)),
         (random.uniform(3, 5) + fw * 2, random.uniform(3, 5) + fw * 2, random.uniform(1.0, 1.8) + fw), BLAST)
for i in range(5):
    blob(G0 + FWD * random.uniform(8, 18) + SIDE * random.uniform(-5, 5) + Vector((0, 0, random.uniform(1.5, 3.5))),
         Vector((1.2, 1.2, 0.6)) * random.uniform(4, 7), BLAST)
SHAKE = vol_mat('shakeDust', (0.80, 0.62, 0.42), 0.09, noise=4.0, aniso=0.3, edge=0.2, lo=0.48, hi=0.8)
for i in range(12):   # 后坐力震起来的浮土：车身、炮塔上薄薄一层
    p = Vector((HC.x, HC.y, 0)) + FWD * random.uniform(-9, 9) + SIDE * random.uniform(-4.2, 4.2) + Vector((0, 0, hmx.z * random.uniform(0.6, 1.05)))
    blob(p, (random.uniform(2.2, 3.5), random.uniform(2.2, 3.5), random.uniform(1.0, 1.8)), SHAKE)
for i in range(12):   # 履带边上贴地一圈
    a = i / 12 * 2 * math.pi
    p = Vector((HC.x, HC.y, 0)) + FWD * math.cos(a) * 12.5 + SIDE * math.sin(a) * 6.0 + Vector((0, 0, 0.7))
    blob(p, (random.uniform(3, 4.5), random.uniform(3, 4.5), random.uniform(0.9, 1.4)), BLAST)
for i in range(5):   # 刚停下：后面还飘着一点之前开过来扬起的尘
    u = i / 4
    blob(Vector((HC.x, HC.y, 0)) - FWD * (16 + u * 60) + SIDE * (u * 8) + Vector((0, 0, 3 + u * 8)), Vector((1, 1.4, 0.7)) * (6 + u * 12), DUST_LO)

# ---------------------------------------------------------------- 远处：地平线上几柱燃烧的黑烟（底下有火）——按镜头方向摆（主车后面不放）
_ca = float(opt.get('cang', 50 if SHOT == 'icon' else 52))
_cd = float(opt.get('cdist', 42 if SHOT == 'icon' else 44))
EYE0 = Vector((HC.x, HC.y, 0)) + (Matrix.Rotation(math.radians(_ca), 3, 'Z') @ FWD) * _cd
VAZ = math.degrees(math.atan2(HC.y - EYE0.y, HC.x - EYE0.x))
COLS = ((40, 2600, 1.0), (-36, 3300, 1.15))   # 左边一柱、右边一柱（主车在右三分之一：它后面不放）
WIND = Matrix.Rotation(math.radians(VAZ - 90), 3, 'Z') @ Vector((1, 0, 0))   # 风往画面右边吹
for (ang_, dist_, k) in COLS:
    dcol = Matrix.Rotation(math.radians(VAZ + ang_), 3, 'Z') @ Vector((1, 0, 0))
    base_ = Vector((EYE0.x + dcol.x * dist_, EYE0.y + dcol.y * dist_, 0))
    blob(base_ + Vector((0, 0, 5 * k)), Vector((12, 12, 8)) * k, FIRE)
    for i in range(70):   # 一柱烟：底下细、往上一团团翻着变粗，越高被风吹得越斜
        u = i / 69
        h = (4 + u * 420) * k
        w = (4 + u * 36) * k
        off = WIND * ((u ** 2.4) * 210 * k) + Vector((random.uniform(-0.35, 0.35) * w, random.uniform(-0.35, 0.35) * w, 0))
        blob(base_ + off + Vector((0, 0, h)), Vector((1, 1, 0.8)) * w * random.uniform(0.7, 1.2), SMOKE)

def at_view(ang_, dist_, z_=0.0):   # 按镜头方向算位置：离镜头 dist、偏 ang 度（正 = 画面左边）
    d_ = Matrix.Rotation(math.radians(VAZ + ang_), 3, 'Z') @ Vector((1, 0, 0))
    return Vector((EYE0.x + d_.x * dist_, EYE0.y + d_.y * dist_, z_))


# 后面跟着的两辆 99A（左后、右后），各拖一条尘
for (ang_, dist_, yaw) in ((-19, 300, YAW + 4), (-15.5, 600, YAW - 3)):   # 都在主车车尾和画面右边缘之间（-14° ~ -22°），别被切、别叠在一起
    dx, dy, _ = at_view(ang_, dist_)
    r, o = load('veh/ztz99a2.glb')
    put(r, o, dx, dy, -0.4, yaw)
    mn, mx = bbox(o)
    c = (mn + mx) / 2
    f = heading(yaw)
    for i in range(6):
        u = i / 5
        blob(Vector((c.x, c.y, 0)) - f * (10 + u * 80) + Vector((0, 0, 2 + u * 10)), Vector((1.2, 1.5, 0.7)) * (5 + u * 14), DUST_LO)

# ---------------------------------------------------------------- 两架直-10 低空压过来（机头往下压）
for (ang_, dist_, z, yaw, roll) in ((14, 330, 62, YAW + 12, 10), (24, 470, 88, YAW + 8, 6)):
    x, y, _ = at_view(ang_, dist_)
    r, o = load('air/z10.glb')
    put(r, o, x, y, z, yaw, pitch=-12, roll=roll)
    for ob in o:   # 旋翼转着：模型的桨叶直接藏掉，换一张半透明的圆盘（转起来的样子）
        if '__Rotor' in ob.name or '__TRotor' in ob.name:
            ob.hide_render = True
    mn, mx = bbox([ob for ob in o if not ob.hide_render])
    c = (mn + mx) / 2
    bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=19, depth=0.05, location=(c.x, c.y, mx.z - 0.4))
    disc = bpy.context.object
    disc.rotation_euler = (math.radians(-12), 0, math.radians(yaw))
    disc.data.materials.append(alpha_mat('rotor', (0.16, 0.16, 0.16), 0.06))
    disc.visible_shadow = False

# ---------------------------------------------------------------- 高空一对歼-20，拉尾迹
con = alpha_mat('con', (1.0, 0.97, 0.94), 0.16)
for (ang_, dist_, z, yaw) in ((-22, 1700, 520, YAW - 70), (-24, 1760, 505, YAW - 70)):
    x, y, _ = at_view(ang_, dist_)
    r, o = load('air/j20.glb', hide_gear=True)
    put(r, o, x, y, z, yaw, pitch=4, roll=-18)
    mn, mx = bbox(o)
    c = (mn + mx) / 2
    back = -heading(yaw)
    sv = Vector((-back.y, back.x, 0))
    for s in (-1, 1):
        for i in range(150):
            ball(c + sv * s * 6 + back * (30 + i * 9), 1.4 + i * 0.05, con)

# ---------------------------------------------------------------- 地面：近处有起伏的网格 + 远处平面，沙纹（风吹的纹路、颜色起伏）
sand = bpy.data.materials.new('sand')
sand.use_nodes = True
nt = sand.node_tree
b = nt.nodes['Principled BSDF']
b.inputs['Roughness'].default_value = 0.92
tc = nt.nodes.new('ShaderNodeTexCoord')
nz = nt.nodes.new('ShaderNodeTexNoise')
nz.inputs['Scale'].default_value = 0.012
nz.inputs['Detail'].default_value = 10
nt.links.new(tc.outputs['Object'], nz.inputs['Vector'])
ramp = nt.nodes.new('ShaderNodeValToRGB')
ramp.color_ramp.elements[0].position = 0.3
ramp.color_ramp.elements[0].color = (0.36, 0.22, 0.11, 1)
ramp.color_ramp.elements[1].position = 0.75
ramp.color_ramp.elements[1].color = (0.62, 0.42, 0.23, 1)
nt.links.new(nz.outputs['Fac'], ramp.inputs['Fac'])
nt.links.new(ramp.outputs['Color'], b.inputs['Base Color'])
mp = nt.nodes.new('ShaderNodeMapping')   # 沙纹顺着风向（斜 30°）
mp.inputs['Rotation'].default_value = (0, 0, math.radians(30))
nt.links.new(tc.outputs['Object'], mp.inputs['Vector'])
wv = nt.nodes.new('ShaderNodeTexWave')
wv.wave_type = 'BANDS'
wv.inputs['Scale'].default_value = 1.5
wv.inputs['Distortion'].default_value = 11.0
wv.inputs['Detail'].default_value = 4.0
wv.inputs['Detail Scale'].default_value = 1.2
wv.inputs['Detail Roughness'].default_value = 0.55
nt.links.new(mp.outputs['Vector'], wv.inputs['Vector'])
fine = nt.nodes.new('ShaderNodeTexNoise')
fine.inputs['Scale'].default_value = 3.0
fine.inputs['Detail'].default_value = 6
nt.links.new(tc.outputs['Object'], fine.inputs['Vector'])
patch = nt.nodes.new('ShaderNodeTexNoise')   # 沙纹一片深一片浅：有的地方几乎平
patch.inputs['Scale'].default_value = 0.025
patch.inputs['Detail'].default_value = 3
nt.links.new(tc.outputs['Object'], patch.inputs['Vector'])
pr = nt.nodes.new('ShaderNodeMapRange')
pr.inputs['From Min'].default_value, pr.inputs['From Max'].default_value = 0.35, 0.7
pr.inputs['To Min'].default_value, pr.inputs['To Max'].default_value = 0.15, 1.0
nt.links.new(patch.outputs['Fac'], pr.inputs['Value'])
wmul = nt.nodes.new('ShaderNodeMath')
wmul.operation = 'MULTIPLY'
nt.links.new(wv.outputs['Fac'], wmul.inputs[0])
nt.links.new(pr.outputs['Result'], wmul.inputs[1])
mix = nt.nodes.new('ShaderNodeMath')
mix.operation = 'MULTIPLY_ADD'
mix.inputs[1].default_value = 0.35
nt.links.new(fine.outputs['Fac'], mix.inputs[0])
nt.links.new(wmul.outputs[0], mix.inputs[2])
bump = nt.nodes.new('ShaderNodeBump')
bump.inputs['Strength'].default_value = 0.22
bump.inputs['Distance'].default_value = 0.35
nt.links.new(mix.outputs[0], bump.inputs['Height'])
nt.links.new(bump.outputs['Normal'], b.inputs['Normal'])
# 近处的沙地：一整块平面，渲染时按像素细分（Cycles 自适应细分），材质里真的置换出——
#   风吹的沙纹（一道道、被噪声扭弯、有的地方几乎平）、细颗粒、缓坡起伏（主车脚下压平）、车后两道车辙（压下去、边上拱起、一格一格的履带板印）
def mathn(nt, op, a=None, b=None, va=None, vb=None):
    n_ = nt.nodes.new('ShaderNodeMath')
    n_.operation = op
    if a is not None:
        nt.links.new(a, n_.inputs[0])
    elif va is not None:
        n_.inputs[0].default_value = va
    if b is not None:
        nt.links.new(b, n_.inputs[1])
    elif vb is not None:
        n_.inputs[1].default_value = vb
    return n_.outputs[0]


def madd(nt, x, m_, add):   # x × m + add
    n_ = nt.nodes.new('ShaderNodeMath')
    n_.operation = 'MULTIPLY_ADD'
    nt.links.new(x, n_.inputs[0])
    n_.inputs[1].default_value = m_
    n_.inputs[2].default_value = add
    return n_.outputs[0]


def smooth(nt, x, e0, e1, inv=False):
    n_ = nt.nodes.new('ShaderNodeMapRange')
    n_.interpolation_type = 'SMOOTHSTEP'
    n_.clamp = True
    n_.inputs['From Min'].default_value, n_.inputs['From Max'].default_value = e0, e1
    n_.inputs['To Min'].default_value, n_.inputs['To Max'].default_value = (1.0, 0.0) if inv else (0.0, 1.0)
    nt.links.new(x, n_.inputs['Value'])
    return n_.outputs['Result']


sandD = bpy.data.materials.new('sandNear')
sandD.use_nodes = True
nt = sandD.node_tree
b = nt.nodes['Principled BSDF']
b.inputs['Roughness'].default_value = 0.95
tc = nt.nodes.new('ShaderNodeTexCoord')
P = tc.outputs['Object']
# 车辙坐标：沿着车开过来的路往后 along、横着 lat
dv = nt.nodes.new('ShaderNodeVectorMath')
dv.operation = 'SUBTRACT'
nt.links.new(P, dv.inputs[0])
dv.inputs[1].default_value = (HC.x, HC.y, 0)
def dotc(vec_out, c):
    n_ = nt.nodes.new('ShaderNodeVectorMath')
    n_.operation = 'DOT_PRODUCT'
    nt.links.new(vec_out, n_.inputs[0])
    n_.inputs[1].default_value = c
    return n_.outputs['Value']
along = dotc(dv.outputs['Vector'], (-FWD.x, -FWD.y, 0))
lat = dotc(dv.outputs['Vector'], (SIDE.x, SIDE.y, 0))
dist = nt.nodes.new('ShaderNodeVectorMath')
dist.operation = 'LENGTH'
nt.links.new(dv.outputs['Vector'], dist.inputs[0])
rut = None
berm = None
for s_ in (-1, 1):
    x = mathn(nt, 'ABSOLUTE', mathn(nt, 'SUBTRACT', lat, vb=s_ * 3.7))
    pr_ = smooth(nt, x, 0.7, 1.5, inv=True)
    bm_ = mathn(nt, 'MULTIPLY', smooth(nt, x, 1.3, 1.8), smooth(nt, x, 1.8, 2.9, inv=True))
    rut = pr_ if rut is None else mathn(nt, 'MAXIMUM', rut, pr_)
    berm = bm_ if berm is None else mathn(nt, 'MAXIMUM', berm, bm_)
amask = mathn(nt, 'MULTIPLY', smooth(nt, along, 7, 11), smooth(nt, along, 300, 380, inv=True))
rut = mathn(nt, 'MULTIPLY', rut, amask)
berm = mathn(nt, 'MULTIPLY', berm, amask)
pads = mathn(nt, 'SINE', mathn(nt, 'MULTIPLY', along, vb=2 * math.pi / 1.15))   # 履带板一格一格（1.15 格一块）
rutH = mathn(nt, 'MULTIPLY', rut, mathn(nt, 'ADD', mathn(nt, 'MULTIPLY', pads, vb=0.06), vb=-0.38))
bermH = mathn(nt, 'MULTIPLY', berm, vb=0.14)
# 沙纹
mp = nt.nodes.new('ShaderNodeMapping')
mp.inputs['Rotation'].default_value = (0, 0, math.radians(30))
nt.links.new(P, mp.inputs['Vector'])
wv = nt.nodes.new('ShaderNodeTexWave')
wv.wave_type = 'BANDS'
wv.wave_profile = 'SAW'
wv.inputs['Scale'].default_value = 2.2
wv.inputs['Distortion'].default_value = 4.0
wv.inputs['Detail'].default_value = 5.0
wv.inputs['Detail Scale'].default_value = 1.4
wv.inputs['Detail Roughness'].default_value = 0.55
nt.links.new(mp.outputs['Vector'], wv.inputs['Vector'])
patch = nt.nodes.new('ShaderNodeTexNoise')
patch.inputs['Scale'].default_value = 0.02
patch.inputs['Detail'].default_value = 3
nt.links.new(P, patch.inputs['Vector'])
pm = smooth(nt, patch.outputs['Fac'], 0.32, 0.68)
pm = madd(nt, pm, 0.9, 0.1)
ripH = mathn(nt, 'MULTIPLY', mathn(nt, 'MULTIPLY', wv.outputs['Fac'], pm), vb=0.12)
mp2 = nt.nodes.new('ShaderNodeMapping')   # 大一点的沙垄（四格左右一道，斜着）
mp2.inputs['Rotation'].default_value = (0, 0, math.radians(52))
nt.links.new(P, mp2.inputs['Vector'])
wv2 = nt.nodes.new('ShaderNodeTexWave')
wv2.wave_type = 'BANDS'
wv2.wave_profile = 'SIN'   # 圆鼓鼓的大沙垄（锯齿形在近处像一级级台阶）
wv2.inputs['Scale'].default_value = 0.24
wv2.inputs['Distortion'].default_value = 4.5
wv2.inputs['Detail'].default_value = 2.0
nt.links.new(mp2.outputs['Vector'], wv2.inputs['Vector'])
ripH = mathn(nt, 'ADD', ripH, mathn(nt, 'MULTIPLY', mathn(nt, 'MULTIPLY', wv2.outputs['Fac'], pm), vb=0.2))
ripH = mathn(nt, 'MULTIPLY', ripH, mathn(nt, 'SUBTRACT', va=1.0, b=rut))   # 车辙里面没有沙纹（压平了）
gr = nt.nodes.new('ShaderNodeTexNoise')   # 细颗粒
gr.inputs['Scale'].default_value = 11.0
gr.inputs['Detail'].default_value = 2
nt.links.new(P, gr.inputs['Vector'])
grH = mathn(nt, 'MULTIPLY', mathn(nt, 'SUBTRACT', gr.outputs['Fac'], vb=0.5), vb=0.045)
und = nt.nodes.new('ShaderNodeTexNoise')   # 缓坡起伏（主车附近压平：车别悬空）
und.inputs['Scale'].default_value = 0.011
und.inputs['Detail'].default_value = 4
nt.links.new(P, und.inputs['Vector'])
undH = mathn(nt, 'MULTIPLY', mathn(nt, 'SUBTRACT', und.outputs['Fac'], vb=0.5), vb=1.8)
undH = mathn(nt, 'MULTIPLY', undH, madd(nt, smooth(nt, dist.outputs['Value'], 22, 70), 0.85, 0.15))
hsum = mathn(nt, 'ADD', mathn(nt, 'ADD', ripH, grH), mathn(nt, 'ADD', undH, mathn(nt, 'ADD', rutH, bermH)))
disp = nt.nodes.new('ShaderNodeDisplacement')
disp.inputs['Midlevel'].default_value = 0.0
disp.inputs['Scale'].default_value = 1.0
nt.links.new(hsum, disp.inputs['Height'])
nt.links.new(disp.outputs['Displacement'], nt.nodes['Material Output'].inputs['Displacement'])
# 颜色：大片深浅、沙纹的脊亮一点、车辙里深一点（翻出来的湿一点的沙）、细颗粒一点点花
cn = nt.nodes.new('ShaderNodeTexNoise')
cn.inputs['Scale'].default_value = 0.012
cn.inputs['Detail'].default_value = 10
nt.links.new(P, cn.inputs['Vector'])
ramp = nt.nodes.new('ShaderNodeValToRGB')
ramp.color_ramp.elements[0].position = 0.3
ramp.color_ramp.elements[0].color = (0.38, 0.235, 0.12, 1)
ramp.color_ramp.elements[1].position = 0.75
ramp.color_ramp.elements[1].color = (0.62, 0.42, 0.23, 1)
nt.links.new(cn.outputs['Fac'], ramp.inputs['Fac'])
lit = nt.nodes.new('ShaderNodeMixRGB')
lit.blend_type = 'SCREEN'
nt.links.new(mathn(nt, 'MULTIPLY', wv.outputs['Fac'], vb=0.3), lit.inputs[0])
nt.links.new(ramp.outputs['Color'], lit.inputs[1])
lit.inputs[2].default_value = (0.95, 0.75, 0.5, 1)
drk = nt.nodes.new('ShaderNodeMixRGB')
drk.blend_type = 'MULTIPLY'
nt.links.new(mathn(nt, 'MULTIPLY', rut, vb=0.55), drk.inputs[0])
nt.links.new(lit.outputs['Color'], drk.inputs[1])
drk.inputs[2].default_value = (0.55, 0.45, 0.38, 1)
grc = nt.nodes.new('ShaderNodeMixRGB')
grc.blend_type = 'OVERLAY'
nt.links.new(mathn(nt, 'MULTIPLY', gr.outputs['Fac'], vb=0.35), grc.inputs[0])
nt.links.new(drk.outputs['Color'], grc.inputs[1])
grc.inputs[2].default_value = (0.35, 0.3, 0.25, 1)
nt.links.new(grc.outputs['Color'], b.inputs['Base Color'])
for attr in ('displacement_method',):
    try:
        setattr(sandD, attr, 'DISPLACEMENT')
    except Exception:
        pass
    try:
        setattr(sandD.cycles, attr, 'DISPLACEMENT')
    except Exception:
        pass
bpy.ops.mesh.primitive_plane_add(size=1, location=(HC.x, HC.y + 420, 0))
near = bpy.context.object
near.scale = (1700, 1700, 1)
bpy.ops.object.transform_apply(location=True, rotation=False, scale=True)
sub = near.modifiers.new('sub', 'SUBSURF')
sub.subdivision_type = 'SIMPLE'
sub.levels = 0
sub.render_levels = 1
try:
    near.cycles.use_adaptive_subdivision = True
except Exception as e_:
    print('没有自适应细分：', e_)
near.data.materials.append(sandD)

# 网格外面接一块大平面（远处有雾，接缝看不见）
bpy.ops.mesh.primitive_plane_add(size=12000, location=(0, 3000, -2.5))
bpy.context.object.data.materials.append(sand)
# 远处的沙垄：一大块网格置换（近处那头权重 0、越远起伏越大——近处的地不会被它顶穿），轮廓不规则
bpy.ops.mesh.primitive_grid_add(x_subdivisions=320, y_subdivisions=300, size=1, location=(0, 0, 0))
far = bpy.context.object
far.scale = (18000, 15000, 1)
far.location = (0, 1400 + 7500, -3.0)
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
vg = far.vertex_groups.new(name='w')
for v in far.data.vertices:
    yy = v.co.y + far.location.y
    t = min(1.0, max(0.0, (yy - 1500) / 2600))
    vg.add([v.index], t * t * (3 - 2 * t), 'REPLACE')
tx2 = bpy.data.textures.new('ridges', 'CLOUDS')
tx2.noise_scale = 900
tx2.noise_depth = 4
fd = far.modifiers.new('disp', 'DISPLACE')
fd.texture = tx2
fd.texture_coords = 'GLOBAL'
fd.strength = 260
fd.mid_level = 0.42
fd.vertex_group = 'w'
bpy.ops.object.shade_smooth()
far.data.materials.append(sand)

# 贴地一层暖色薄雾（远处的沙丘、烟柱一层层淡出去；太阳那边发亮）
bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 6000, 80))   # 只有贴地 200 格厚：低太阳斜着穿过去只损失两成（太厚了整个画面发黑）
hz = bpy.context.object
hz.scale = (60000, 60000, 200)
hm = bpy.data.materials.new('haze')
hm.use_nodes = True
hn = hm.node_tree
for n_ in list(hn.nodes):
    if n_.type != 'OUTPUT_MATERIAL':
        hn.nodes.remove(n_)
hv = hn.nodes.new('ShaderNodeVolumePrincipled')
hv.inputs['Color'].default_value = (0.95, 0.83, 0.70, 1)
hv.inputs['Density'].default_value = float(opt.get('haze', 0.00012))
hv.inputs['Anisotropy'].default_value = 0.5
hn.links.new(hv.outputs[0], hn.nodes['Material Output'].inputs['Volume'])
hz.data.materials.append(hm)
hz.visible_shadow = False

# 高空几缕薄云（卷云：一大张平面，拉长的噪声当遮罩，被落日照成暖色）
cm = bpy.data.materials.new('cirrus')
cm.use_nodes = True
cn_ = cm.node_tree
for n_ in list(cn_.nodes):
    if n_.type != 'OUTPUT_MATERIAL':
        cn_.nodes.remove(n_)
ctc = cn_.nodes.new('ShaderNodeTexCoord')
cmp_ = cn_.nodes.new('ShaderNodeMapping')
cmp_.inputs['Scale'].default_value = (0.00012, 0.0009, 1)   # 一个方向拉长：一丝一丝
cmp_.inputs['Rotation'].default_value = (0, 0, math.radians(25))
cn_.links.new(ctc.outputs['Object'], cmp_.inputs['Vector'])
cnz = cn_.nodes.new('ShaderNodeTexNoise')
cnz.inputs['Scale'].default_value = 3.0
cnz.inputs['Detail'].default_value = 8
cnz.inputs['Roughness'].default_value = 0.6
cn_.links.new(cmp_.outputs['Vector'], cnz.inputs['Vector'])
crr = cn_.nodes.new('ShaderNodeMapRange')
crr.inputs['From Min'].default_value, crr.inputs['From Max'].default_value = 0.48, 0.76
crr.inputs['To Max'].default_value = 0.75   # 横图里原来几乎看不出来：多一点、浓一点
crr.clamp = True
cn_.links.new(cnz.outputs['Fac'], crr.inputs['Value'])
ctr = cn_.nodes.new('ShaderNodeBsdfTransparent')
cdf = cn_.nodes.new('ShaderNodeBsdfTranslucent')
cdf.inputs['Color'].default_value = (1.0, 0.9, 0.8, 1)
cmx = cn_.nodes.new('ShaderNodeMixShader')
cn_.links.new(crr.outputs['Result'], cmx.inputs['Fac'])
cn_.links.new(ctr.outputs[0], cmx.inputs[1])
cn_.links.new(cdf.outputs[0], cmx.inputs[2])
cn_.links.new(cmx.outputs[0], cn_.nodes['Material Output'].inputs['Surface'])
cm.blend_method = 'BLEND'
bpy.ops.mesh.primitive_plane_add(size=80000, location=(0, 0, 2600))
cl_ = bpy.context.object
cl_.data.materials.append(cm)
cl_.visible_shadow = False

# ---------------------------------------------------------------- 天空和光：太阳在车后面偏左，刚过地平线（逆光、轮廓光）
world = bpy.data.worlds.new('W')
scn.world = world
world.use_nodes = True
wn = world.node_tree
sky = wn.nodes.new('ShaderNodeTexSky')
sky.sky_type = 'NISHITA'
SUN_EL, SUN_AZ = float(opt.get('sel', 5.0)), float(opt.get('saz', 104.0))
sky.sun_elevation = math.radians(SUN_EL)
sky.sun_rotation = math.radians(SUN_AZ)
sky.sun_size = math.radians(2.2)
sky.dust_density = 3.2
sky.air_density = 1.6
wn.links.new(sky.outputs['Color'], wn.nodes['Background'].inputs['Color'])
wn.nodes['Background'].inputs['Strength'].default_value = 0.5
sun = bpy.data.lights.new('sun', 'SUN')
sun.energy, sun.color, sun.angle = 4.2, (1.0, 0.66, 0.40), math.radians(1.2)
so = bpy.data.objects.new('sun', sun)
so.rotation_euler = (math.radians(90 - SUN_EL), 0, math.radians(SUN_AZ + 90))
scn.collection.objects.link(so)
fill = bpy.data.lights.new('fill', 'SUN')   # 镜头这边天空的冷色补光（逆光里车头别全黑）
fill.energy, fill.color, fill.angle = 0.7, (0.55, 0.66, 0.9), math.radians(30)
fo = bpy.data.objects.new('fill', fill)
fo.rotation_euler = (math.radians(62), 0, math.radians(SUN_AZ + 90 + 160))
scn.collection.objects.link(fo)

# ---------------------------------------------------------------- 镜头
cam = bpy.data.cameras.new('cam')
cam.clip_start, cam.clip_end = 0.5, 30000
co = bpy.data.objects.new('cam', cam)
scn.collection.objects.link(co)
scn.camera = co
def around(ang, dist, h):   # 从车头方向往车的左边转 ang 度、离车心 dist、高 h
    d = Matrix.Rotation(math.radians(ang), 3, 'Z') @ FWD
    return Vector((HC.x, HC.y, 0)) + d * dist + Vector((0, 0, h))


if SHOT == 'icon':   # 方图（图标）：同一个开炮瞬间，方形构图——车和炮口火球都在框里，近一点
    e0 = around(float(opt.get('cang', 50)), float(opt.get('cdist', 42)), float(opt.get('ch', 3.4)))
    t0 = Vector((HC.x, HC.y, 4.8)) + FWD * 9.5   # 对准车和火球中间：两样正好撑满方框
    lens0, fs0, sh0 = 30, 11.0, 0.0
else:   # 横图：车在画面右边三分之一，左边让给太阳、尘和远处
    e0 = around(float(opt.get('cang', 52)), float(opt.get('cdist', 44)), float(opt.get('ch', 2.4)))
    t0 = Vector((HC.x, HC.y, 5.0))
    lens0, fs0, sh0 = 30, 11.0, -0.16
eye = Vector((float(opt.get('cx', e0.x)), float(opt.get('cy', e0.y)), float(opt.get('cz', e0.z))))
tgt = Vector((float(opt.get('tx', t0.x)), float(opt.get('ty', t0.y)), float(opt.get('tz', t0.z))))
cam.lens = float(opt.get('lens', lens0))
cam.shift_x = float(opt.get('shift', sh0))
cam.shift_y = float(opt.get('shifty', 0.08 if SHOT == 'icon' else 0.0))   # 方图：地平线往下压一点，近处沙地少占一点
co.location = eye
co.rotation_euler = (tgt - eye).to_track_quat('-Z', 'Y').to_euler()
# 太阳：镜头看过去的方向往左偏 sunoff 度、刚过地平线（逆光：车身一圈轮廓光，尘被照透）
vaz = math.degrees(math.atan2((tgt - eye).y, (tgt - eye).x))
SUN_AZ = float(opt.get('saz', vaz + float(opt.get('sunoff', 20))))
sky.sun_rotation = math.radians(SUN_AZ)
so.rotation_euler = (math.radians(90 - SUN_EL), 0, math.radians(SUN_AZ + 90))
fo.rotation_euler = (math.radians(62), 0, math.radians(SUN_AZ + 90 + 160))
print('镜头方位', round(vaz, 1), '太阳方位', round(SUN_AZ, 1))
cam.dof.use_dof = True   # 浅景深：焦点在主车车头
cam.dof.focus_distance = (Vector((HC.x, HC.y, 4)) + FWD * 8 - eye).length
cam.dof.aperture_fstop = float(opt.get('fstop', fs0))
cam.dof.aperture_blades = 7

# ---------------------------------------------------------------- 合成：远处的暖雾、光晕、轻微色散、暗角
scn.use_nodes = True
ct = scn.node_tree
for nd in list(ct.nodes):
    ct.nodes.remove(nd)
rl = ct.nodes.new('CompositorNodeRLayers')
glare = ct.nodes.new('CompositorNodeGlare')
glare.glare_type = 'FOG_GLOW'
glare.threshold = 2.5
glare.size = 6
glare.mix = -0.75
ct.links.new(rl.outputs['Image'], glare.inputs[0])
ld = ct.nodes.new('CompositorNodeLensdist')
for inp in ld.inputs:   # 名字各版本不一样（Distort / Distortion）
    if inp.name.startswith('Distort'):
        inp.default_value = 0.0
    elif inp.name.startswith('Dispers'):
        inp.default_value = 0.008
ct.links.new(glare.outputs[0], ld.inputs['Image'])
comp = ct.nodes.new('CompositorNodeComposite')
ct.links.new(ld.outputs['Image'], comp.inputs['Image'])

scn.render.engine = 'CYCLES'
scn.cycles.feature_set = 'EXPERIMENTAL'   # 近处沙地按像素细分、真置换
scn.cycles.dicing_rate = float(opt.get('dice', 1.0))
scn.cycles.offscreen_dicing_scale = 6.0
scn.cycles.max_subdivisions = 12
scn.cycles.device = 'CPU'
scn.cycles.samples = int(opt.get('samples', 128))
scn.cycles.use_denoising = True
scn.cycles.max_bounces = 6
scn.cycles.volume_step_rate = float(opt.get('vstep', 2.0))
scn.render.use_simplify = True
scn.cycles.texture_limit_render = opt.get('tex', '2048')
scn.render.resolution_x, scn.render.resolution_y = W, H
scn.view_settings.view_transform = 'AgX'
try:
    scn.view_settings.look = 'AgX - Punchy'
except Exception:
    pass
scn.view_settings.exposure = float(opt.get('ev', 0.15))
scn.render.filepath = OUT
bpy.ops.render.render(write_still=True)
print('渲好了', OUT)
