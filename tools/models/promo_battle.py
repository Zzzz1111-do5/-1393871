# 宣传图（第三张，自己设计的）：交战的一瞬间——低机位贴着一辆 99A 开炮（炮口火球），远处一辆 T-90M 中弹爆炸，
#   中景两架武装直升机（阿帕奇、卡-52）低空掠过、一枚导弹拖着烟飞向敌车，头顶歼-20、苏-57 拉着尾迹飞过；逆光的黄昏沙漠
#   /usr/local/bin/blender -b --factory-startup -P tools/models/promo_battle.py -- <输出.png> [w=2560] [h=1440] [samples=96] [tex=1024]
import bpy, math, os, random, sys
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
pos = [a for a in argv if '=' not in a]
opt = dict(a.split('=', 1) for a in argv if '=' in a)
OUT = pos[0]
W, H = int(opt.get('w', 2560)), int(opt.get('h', 1440))
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
random.seed(3)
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


def emis(name, col, strength):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type != 'OUTPUT_MATERIAL':
            nt.nodes.remove(n)
    e = nt.nodes.new('ShaderNodeEmission')
    e.inputs['Color'].default_value = (*col, 1)
    e.inputs['Strength'].default_value = strength
    nt.links.new(e.outputs[0], nt.nodes['Material Output'].inputs['Surface'])
    return m


def smoke_mat(name, col, alpha):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*col, 1)
    b.inputs['Roughness'].default_value = 1
    b.inputs['Alpha'].default_value = alpha
    m.blend_method = 'BLEND'
    return m


def ball(loc, r, m, sq=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=24, ring_count=12, radius=r, location=loc)
    o = bpy.context.object
    o.scale = sq
    bpy.ops.object.shade_smooth()
    o.data.materials.append(m)
    o.visible_shadow = False
    return o


def light(loc, col, energy, r=2.0):
    L = bpy.data.lights.new('pt', 'POINT')
    L.color, L.energy, L.shadow_soft_size = col, energy, r
    o = bpy.data.objects.new('pt', L)
    o.location = loc
    scn.collection.objects.link(o)


# ---------------------------------------------------------------- 主角：99A，车头朝 −Y 偏右（冲着远处的敌车），炮口火球
tank, tobjs = load('veh/ztz99a2.glb')
YAW_T = float(opt.get('yaw', -104.0))
put(tank, tobjs, 0, 0, 0, YAW_T)
gmn, gmx = bbox(tobjs, lambda o: '__Gun' in o.name)
fwd = Vector((math.sin(math.radians(-YAW_T)), math.cos(math.radians(-YAW_T)), 0)) * -1
fwd = (Matrix.Rotation(math.radians(YAW_T), 3, 'Z') @ Vector((0, 1, 0))).normalized()
gc = (gmn + gmx) / 2
tip = gc + fwd * (max((gmx - gmn).x, (gmx - gmn).y) / 2)
fire1, fire2 = emis('fireW', (1.0, 0.85, 0.55), 60), emis('fireO', (1.0, 0.42, 0.08), 25)
ball(tip + fwd * 2.2, 1.3, fire1, (1, 1, 1))
ball(tip + fwd * 4.5, 2.2, fire2, (1.2, 1.2, 0.9))
for i in range(8):   # 炮口两边甩出去的火舌
    a = math.radians(-70 + i * 20)
    side = Matrix.Rotation(a, 3, 'Z') @ fwd
    ball(tip + fwd * 1.5 + side * 2.2, 0.6, fire2, (1, 1, 0.7))
light(tip + fwd * 4, (1.0, 0.6, 0.25), 6e4, 3)
dust = smoke_mat('dust', (0.45, 0.32, 0.2), 0.16)
for i in range(14):   # 炮口冲击波掀起来的沙尘（贴地一圈）
    a = random.uniform(0, 2 * math.pi)
    r = random.uniform(4, 16)
    ball(tip + Vector((math.cos(a) * r, math.sin(a) * r, -tip.z + random.uniform(0.5, 2.5))) + fwd * 4, random.uniform(1.5, 3.2), dust, (1, 1, 0.5))

# ---------------------------------------------------------------- 远处的敌车：T-90M 中弹，火球 + 黑烟柱
enemy, eobjs = load('veh/t90m.glb')
EX, EY = 560, -170
put(enemy, eobjs, EX, EY, 0, 30)
emn, emx = bbox(eobjs)
ec = (emn + emx) / 2
ball(ec + Vector((0, 0, 4)), 9, fire2, (1.3, 1.3, 1))
ball(ec + Vector((0, 0, 3)), 5, fire1)
light(ec + Vector((0, 0, 8)), (1.0, 0.5, 0.2), 6e5, 8)
blk = smoke_mat('smoke', (0.06, 0.05, 0.045), 0.4)
for i in range(40):
    h = 8 + i * 4
    ball(ec + Vector((random.uniform(-7, 7) + i * 1.5, random.uniform(-7, 7) - i * 0.8, h)), random.uniform(5, 9) + i * 0.5, blk, (1, 1, 0.8))

# ---------------------------------------------------------------- 武装直升机：阿帕奇、卡-52；一枚导弹拖着烟飞向敌车
h1, h1o = load('air/ah64.glb')
put(h1, h1o, 230, -110, 30, -110, pitch=-10, roll=6)
h2, h2o = load('air/ka52.glb')
put(h2, h2o, 310, -210, 48, -105, pitch=-8, roll=-5)
m0 = Vector((245, -112, 27))
m1 = Vector((EX - 10, EY + 60, 12))
trail = smoke_mat('trail', (0.85, 0.83, 0.8), 0.32)
for i in range(40):
    u = i / 39 * 0.72
    p = m0.lerp(m1, u) + Vector((0, 0, math.sin(u * math.pi) * 18))
    ball(p, 1.2 + u * 1.6, trail)
ball(m0.lerp(m1, 0.73) + Vector((0, 0, math.sin(0.73 * math.pi) * 18)), 1.1, fire1)

# ---------------------------------------------------------------- 头顶：歼-20、苏-57 掠过，拉白色尾迹
for f, x, y, z, yaw, roll in (('air/j20.glb', 150, -120, 95, -120, 30), ('air/su57.glb', 185, -150, 82, -118, 28)):
    r, o = load(f, hide_gear=True)
    put(r, o, x, y, z, yaw, pitch=6, roll=roll)
    mn, mx = bbox(o)
    c = (mn + mx) / 2
    back = Matrix.Rotation(math.radians(yaw), 3, 'Z') @ Vector((0, -1, 0))
    con = smoke_mat('con', (0.95, 0.95, 0.95), 0.18)
    for side in (-1, 1):
        sv = Matrix.Rotation(math.radians(yaw), 3, 'Z') @ Vector((1, 0, 0)) * side * 9
        for i in range(90):
            ball(c + sv * 0.6 + back * (12 + i * 3), 0.55 + i * 0.03, con)

# ---------------------------------------------------------------- 地面、沙丘、天空
bpy.ops.mesh.primitive_plane_add(size=12000, location=(0, -2000, 0))
gnd = bpy.context.object
m = bpy.data.materials.new('sand')
m.use_nodes = True
nt = m.node_tree
b = nt.nodes['Principled BSDF']
b.inputs['Roughness'].default_value = 0.95
tc = nt.nodes.new('ShaderNodeTexCoord')
nz = nt.nodes.new('ShaderNodeTexNoise')
nz.inputs['Scale'].default_value = 0.03
nz.inputs['Detail'].default_value = 8
nt.links.new(tc.outputs['Object'], nz.inputs['Vector'])
ramp = nt.nodes.new('ShaderNodeValToRGB')
ramp.color_ramp.elements[0].color = (0.30, 0.19, 0.10, 1)
ramp.color_ramp.elements[1].color = (0.52, 0.35, 0.19, 1)
nt.links.new(nz.outputs['Fac'], ramp.inputs['Fac'])
nt.links.new(ramp.outputs['Color'], b.inputs['Base Color'])
bump = nt.nodes.new('ShaderNodeBump')
bump.inputs['Strength'].default_value = 0.4
nt.links.new(nz.outputs['Fac'], bump.inputs['Height'])
nt.links.new(bump.outputs['Normal'], b.inputs['Normal'])
gnd.data.materials.append(m)
for i in range(12):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=1, location=(-2600 + i * 480 + random.uniform(-150, 150), -2000 - random.uniform(0, 1200), -random.uniform(10, 40)))
    d = bpy.context.object
    d.scale = (random.uniform(500, 900), random.uniform(260, 420), random.uniform(80, 170))
    bpy.ops.object.shade_smooth()
    d.data.materials.append(m)

world = bpy.data.worlds.new('W')
scn.world = world
world.use_nodes = True
wn = world.node_tree
sky = wn.nodes.new('ShaderNodeTexSky')
sky.sky_type = 'NISHITA'
SUN_EL, SUN_AZ = 4.0, float(opt.get('saz', 100.0))   # 太阳在敌车后面偏左：逆光
sky.sun_elevation = math.radians(SUN_EL)
sky.sun_rotation = math.radians(SUN_AZ)
sky.dust_density = 4.0
sky.air_density = 1.8
wn.links.new(sky.outputs['Color'], wn.nodes['Background'].inputs['Color'])
wn.nodes['Background'].inputs['Strength'].default_value = 0.45
sun = bpy.data.lights.new('sun', 'SUN')
sun.energy, sun.color, sun.angle = 3.5, (1.0, 0.7, 0.45), math.radians(1.5)
so = bpy.data.objects.new('sun', sun)
so.rotation_euler = (math.radians(90 - SUN_EL), 0, math.radians(SUN_AZ + 90))
scn.collection.objects.link(so)

# ---------------------------------------------------------------- 镜头：贴地、在 99A 左前方往上仰
cam = bpy.data.cameras.new('cam')
cam.lens = float(opt.get('lens', 18))
cam.clip_end = 20000
co = bpy.data.objects.new('cam', cam)
scn.collection.objects.link(co)
scn.camera = co
eye = Vector((float(opt.get('cx', -6)), float(opt.get('cy', 30)), float(opt.get('cz', 2.6))))
tgt = Vector((float(opt.get('tx', 150)), float(opt.get('ty', -150)), float(opt.get('tz', 36))))
co.location = eye
co.rotation_euler = (tgt - eye).to_track_quat('-Z', 'Y').to_euler()

world.mist_settings.start, world.mist_settings.depth, world.mist_settings.falloff = 350, 2600, 'QUADRATIC'
bpy.context.view_layer.use_pass_mist = True
scn.use_nodes = True
ct = scn.node_tree
for nd in list(ct.nodes):
    ct.nodes.remove(nd)
rl = ct.nodes.new('CompositorNodeRLayers')
mix = ct.nodes.new('CompositorNodeMixRGB')
mix.inputs[2].default_value = (0.9, 0.66, 0.42, 1)
mul = ct.nodes.new('CompositorNodeMath')
mul.operation = 'MULTIPLY'
mul.inputs[1].default_value = 0.25
ct.links.new(rl.outputs['Mist'], mul.inputs[0])
ct.links.new(mul.outputs[0], mix.inputs[0])
ct.links.new(rl.outputs['Image'], mix.inputs[1])
glare = ct.nodes.new('CompositorNodeGlare')   # 火球、炮口光晕
glare.glare_type = 'FOG_GLOW'
glare.threshold = 1.2
glare.size = 8
ct.links.new(mix.outputs[0], glare.inputs[0])
comp = ct.nodes.new('CompositorNodeComposite')
ct.links.new(glare.outputs[0], comp.inputs['Image'])

scn.render.engine = 'CYCLES'
scn.cycles.device = 'CPU'
scn.cycles.samples = int(opt.get('samples', 96))
scn.cycles.use_denoising = True
scn.cycles.max_bounces = 4
scn.render.use_simplify = True
scn.cycles.texture_limit_render = opt.get('tex', '1024')
scn.render.resolution_x, scn.render.resolution_y = W, H
scn.view_settings.view_transform = 'AgX'
try:
    scn.view_settings.look = 'AgX - Punchy'
except Exception:
    pass
scn.view_settings.exposure = float(opt.get('ev', 0.0))
scn.render.filepath = OUT
bpy.ops.render.render(write_still=True)
print('渲好了', OUT)
