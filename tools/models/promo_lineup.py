# 宣传图：全部能开的载具排在一起（用户 12-03「你做一张宣传图 要所有载具排在一起的」）——Blender 无界面渲
#   /usr/local/bin/blender -b --factory-startup -P tools/models/promo_lineup.py -- <清单.json> <输出.png> [w=2560] [h=1440] [samples=64] [tex=1024]
#   清单：{ "veh": [[文件, 键], …], "air": [[文件, 键], …] }（科技树里用到的原模型，同 ImportedMeta / ImportedAir 的 alias）
#   摆法：沙漠上，地面车排四排（小的在前、大的在后，统一斜 32° 朝向镜头左前方）；直升机两排悬停在车后上方；固定翼三排编队飞在最上面
#   （大轰炸机在正中最后一排）。模型都是游戏里的尺度（格），飞机藏起落架。黄昏的天空（Nishita）+ 太阳。字另外用 PIL 加（promo_text.py）
import bpy, json, math, os, sys
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
pos = [a for a in argv if '=' not in a]
opt = dict(a.split('=', 1) for a in argv if '=' in a)
LIST, OUT = pos[0], pos[1]
W, H = int(opt.get('w', 2560)), int(opt.get('h', 1440))
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
L = json.load(open(LIST, encoding='utf-8'))

HELI = {'ah1s', 'ah1w', 'ah1z', 'ah64_v2', 'ch47', 'ka52', 'ka58', 'mi24', 'mi28', 'mi8', 'nh90', 'oh58d', 'rah66', 'tiger', 'uh1n', 'uh60', 'z10', 'z10w', 'z21', 'z8', 'z9w'}
BIG = {'b2_v4', 'h6k_v4'}

bpy.ops.wm.read_factory_settings(use_empty=True)
scn = bpy.context.scene


def load(path, hide_gear=False):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.data.objects if o not in before]
    root = bpy.data.objects.new('G_' + os.path.basename(path), None)
    scn.collection.objects.link(root)
    for o in new:
        if o.parent is None:
            o.parent = root
    meshes = [o for o in new if o.type == 'MESH']
    if hide_gear:
        for o in meshes:
            if '__Gear' in o.name:
                o.hide_render = True
    bpy.context.view_layer.update()
    mn, mx = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in meshes:
        if o.hide_render:
            continue
        for c in o.bound_box:
            p = o.matrix_world @ Vector(c)
            mn = Vector(map(min, mn, p))
            mx = Vector(map(max, mx, p))
    return root, mn, mx


def place(root, mn, mx, x, y, z, yaw, pitch=0.0, roll=0.0):
    # 包围盒底面中心挪到 (x, y, z)，再绕它转（模型朝 +Y）
    c = Vector(((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, mn.z))
    root.matrix_world = (Matrix.Translation(Vector((x, y, z))) @ Matrix.Rotation(math.radians(yaw), 4, 'Z')
                         @ Matrix.Rotation(math.radians(pitch), 4, 'X') @ Matrix.Rotation(math.radians(roll), 4, 'Y') @ Matrix.Translation(-c))


YAW = 28.0   # 车头朝镜头左前方
# ---------------------------------------------------------------- 地面车：五排（小的在前、大的在后；镜头在高处往下看，后排露得出来）
gv = []
for f, k in L['veh']:
    r, mn, mx = load(os.path.join(ROOT, 'models', 'veh', f))
    gv.append((r, mn, mx, (mx - mn).x * (mx - mn).y))
gv.sort(key=lambda t: t[3])
cuts = [0, 9, 19, 29, 39, len(gv)]
for ri in range(5):
    row = gv[cuts[ri]:cuts[ri + 1]]
    xs, x = [], 0.0
    for (r, mn, mx, _) in row:
        w = max((mx - mn).x, (mx - mn).y * 0.55)
        xs.append(x + w / 2)
        x += w + 13
    off = x / 2 + (ri % 2) * 10 - 48   # 镜头朝 −Y：世界 +X 在画面左边
    for j, ((r, mn, mx, _), xc) in enumerate(zip(row, xs)):
        place(r, mn, mx, xc - off, -ri * 46 + ((j * 7) % 5 - 2) * 2, 0, YAW + ((j * 13) % 7 - 3))
# ---------------------------------------------------------------- 直升机：两排悬停在车队后上方
hv, jv = [], []
for f, k in L['air']:
    heli = k in HELI
    r, mn, mx = load(os.path.join(ROOT, 'models', 'air', f), hide_gear=not heli)
    (hv if heli else jv).append((r, mn, mx, k))
hv.sort(key=lambda t: (t[2] - t[1]).y)
for ri, row in enumerate([hv[0::2], hv[1::2]]):
    n = len(row)
    span = 360 + ri * 80
    for i, (r, mn, mx, k) in enumerate(row):
        u = (i + 0.5) / n - 0.5
        place(r, mn, mx, u * span, -215 - ri * 60 - abs(u) * 30, 48 + ri * 34 + abs(u) * 26 + (i % 2) * 5, YAW * 0.5, pitch=-7, roll=u * 10)
# ---------------------------------------------------------------- 固定翼：三个楔形编队（轰炸机领着最高那一队）
big = [t for t in jv if t[3] in BIG]
small = [t for t in jv if t[3] not in BIG]
small.sort(key=lambda t: (t[2] - t[1]).x)
groups = [small[0:8], small[8:16], small[16:]]
GC = [(-190, -330, 128), (190, -360, 150), (0, -470, 205)]
for gi, row in enumerate(groups):
    cx, cy, cz = GC[gi]
    for i, (r, mn, mx, k) in enumerate(row):
        side = (i % 2) * 2 - 1
        rank = (i + 1) // 2
        place(r, mn, mx, cx + side * rank * 40, cy - rank * 34, cz + rank * 10 - side * 3, YAW * 0.35, pitch=5, roll=side * 6)
for i, (r, mn, mx, k) in enumerate(big):
    place(r, mn, mx, (i * 2 - 1) * 120, -720, 300 + i * 18, YAW * 0.25, pitch=3)

# ---------------------------------------------------------------- 地面、天空、太阳、镜头
bpy.ops.mesh.primitive_plane_add(size=12000, location=(0, -2000, 0))
gnd = bpy.context.object
m = bpy.data.materials.new('sand')
m.use_nodes = True
nt = m.node_tree
b = nt.nodes['Principled BSDF']
b.inputs['Base Color'].default_value = (0.48, 0.32, 0.18, 1)
b.inputs['Roughness'].default_value = 0.95
tc = nt.nodes.new('ShaderNodeTexCoord')
nz = nt.nodes.new('ShaderNodeTexNoise')
nz.inputs['Scale'].default_value = 0.02
nz.inputs['Detail'].default_value = 8
nt.links.new(tc.outputs['Object'], nz.inputs['Vector'])
bump = nt.nodes.new('ShaderNodeBump')
bump.inputs['Strength'].default_value = 0.35
nt.links.new(nz.outputs['Fac'], bump.inputs['Height'])
nt.links.new(bump.outputs['Normal'], b.inputs['Normal'])
ramp = nt.nodes.new('ShaderNodeValToRGB')
ramp.color_ramp.elements[0].color = (0.36, 0.23, 0.12, 1)
ramp.color_ramp.elements[1].color = (0.58, 0.40, 0.23, 1)
nt.links.new(nz.outputs['Fac'], ramp.inputs['Fac'])
nt.links.new(ramp.outputs['Color'], b.inputs['Base Color'])
gnd.data.materials.append(m)
# 远处的沙丘（压掉一条直直的地平线）：压扁的球，同样的沙子材质
import random
random.seed(7)
for i in range(14):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48, ring_count=24, radius=1, location=(-3200 + i * 480 + random.uniform(-150, 150), -2300 - random.uniform(0, 1400), -random.uniform(10, 40)))
    d = bpy.context.object
    d.scale = (random.uniform(500, 900), random.uniform(260, 420), random.uniform(70, 160))
    d.rotation_euler = (0, 0, math.radians(random.uniform(-25, 25)))
    bpy.ops.object.shade_smooth()
    d.data.materials.append(m)

world = bpy.data.worlds.new('W')
scn.world = world
world.use_nodes = True
wn = world.node_tree
sky = wn.nodes.new('ShaderNodeTexSky')
sky.sky_type = 'NISHITA'
SUN_EL, SUN_AZ = 7.0, 128.0
sky.sun_elevation = math.radians(SUN_EL)
sky.sun_rotation = math.radians(SUN_AZ)
sky.altitude = 200
sky.air_density = 1.6
sky.dust_density = 3.0
wn.links.new(sky.outputs['Color'], wn.nodes['Background'].inputs['Color'])
wn.nodes['Background'].inputs['Strength'].default_value = 0.5
sun = bpy.data.lights.new('sun', 'SUN')
sun.energy = 4.2
sun.color = (1.0, 0.78, 0.55)
sun.angle = math.radians(1.2)
so = bpy.data.objects.new('sun', sun)
so.rotation_euler = (math.radians(90 - SUN_EL), 0, math.radians(SUN_AZ + 90))
scn.collection.objects.link(so)

cam = bpy.data.cameras.new('cam')
cam.lens = float(opt.get('lens', 24))
cam.clip_end = 20000
co = bpy.data.objects.new('cam', cam)
scn.collection.objects.link(co)
scn.camera = co
eye = Vector((float(opt.get('cx', 0)), float(opt.get('cy', 150)), float(opt.get('cz', 40))))
tgt = Vector((0, -250, float(opt.get('tz', 74))))
co.location = eye
co.rotation_euler = (tgt - eye).to_track_quat('-Z', 'Y').to_euler()

scn.render.engine = 'CYCLES'
scn.cycles.device = 'CPU'
scn.cycles.samples = int(opt.get('samples', 64))
scn.cycles.use_denoising = True
scn.cycles.max_bounces = 4
scn.render.use_simplify = True
scn.cycles.texture_limit_render = opt.get('tex', '1024')
scn.render.resolution_x, scn.render.resolution_y = W, H
vt = [v.identifier for v in scn.view_settings.bl_rna.properties['view_transform'].enum_items]
scn.view_settings.view_transform = 'AgX' if 'AgX' in vt else 'Filmic'
try:
    scn.view_settings.look = 'AgX - Punchy'
except Exception:
    pass
scn.view_settings.exposure = float(opt.get('ev', -0.15))
# 远处偏暖灰的大气雾：Mist 通道在合成里混一层（体积雾太慢）
world.mist_settings.start = 320
world.mist_settings.depth = 2600
world.mist_settings.falloff = 'QUADRATIC'
bpy.context.view_layer.use_pass_mist = True
scn.use_nodes = True
ct = scn.node_tree
for nd in list(ct.nodes):
    ct.nodes.remove(nd)
rl = ct.nodes.new('CompositorNodeRLayers')
mix = ct.nodes.new('CompositorNodeMixRGB')
mix.inputs[2].default_value = (0.86, 0.72, 0.56, 1)
mul = ct.nodes.new('CompositorNodeMath')
mul.operation = 'MULTIPLY'
mul.inputs[1].default_value = float(opt.get('haze', 0.32))
ct.links.new(rl.outputs['Mist'], mul.inputs[0])
ct.links.new(mul.outputs[0], mix.inputs[0])
ct.links.new(rl.outputs['Image'], mix.inputs[1])
comp = ct.nodes.new('CompositorNodeComposite')
ct.links.new(mix.outputs[0], comp.inputs['Image'])
scn.render.image_settings.file_format = 'PNG'
scn.render.filepath = OUT
bpy.ops.render.render(write_still=True)
print('渲好了', OUT, len(gv), '辆车', len(hv), '架直升机', len(jv), '架固定翼')
