# 雪山白天的天空盒：海那边十几到四十公里外一道道雪山（战雷 / 3A 的「远山烘进天空盒」）
#   用户 11-29「战雷怎么做到那么大那么精致的地图还不卡的」「那你就这么做」：几十公里外的山没有视差，画成六张图挂在天空盒上，
#   一点渲染都不花（真的山体模型一座就是几万个三角形）。冰岛外面是海：远处是冷海，海平线上一道道积雪的山脉，中间留几段空的海平线
#   用法（两步）：
#     blender -b -P tools/snow/skyfar.py -- <输出目录> [面的边长，默认 1024] [采样，默认 48]   → <输出目录>/far_ft.png … far_dn.png、预览 far_sheet.png
#     python3 tools/snow/skyfar_pack.py <输出目录> models/snow/skyfar.glb                     → 六张图各贴在一块薄片上（N_farft__Body …）
#   Studio「导入 3D」导入 skyfar.glb 时上传这六张图；Client/SnowLook.lua 读出贴图编号，白天设到 Lighting 的 Sky 上（夜里照旧是银河）
#   用的是本仓库自己的山体模型（models/snow/icy.glb、wmsnow.glb，CC-BY，署名同 models/snow/credits.txt）
#   坐标：Blender 里 1 单位 = 1 格，Z 朝上；Roblox (x, y, z) = Blender (x, −z, y)。天空盒六个面的朝向同 tools/snow/sky.py 的 FACES
import bpy, math, sys, os, random
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
OUT = argv[0] if argv else '/tmp/skyfar'
FACE = int(argv[1]) if len(argv) > 1 else 1024
SAMPLES = int(argv[2]) if len(argv) > 2 else 48
os.makedirs(OUT, exist_ok=True)
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def srgb(c):
    """sRGB 0～255 → 线性"""
    out = []
    for v in c:
        v = v / 255.0
        out.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return out


# ---------------------------------------------------------------- 雾（大气透视）：材质里按到镜头的距离混进雾色
HAZE = srgb((196, 210, 224))    # 海平线附近天空的颜色
FOG_D = 90000.0                 # 雾的特征距离（格）：4 万格外混进三成多，11 万格六成多
FOG_MAX = 0.92


def fogify(mat):
    """把材质的表面着色器和雾色（自发光）按距离混：mix = (1 − e^(−d / FOG_D)) × FOG_MAX"""
    if not mat or not mat.use_nodes:
        return
    nt = mat.node_tree
    out = next((n for n in nt.nodes if n.type == 'OUTPUT_MATERIAL'), None)
    if not out or not out.inputs['Surface'].links:
        return
    src = out.inputs['Surface'].links[0].from_socket
    cam = nt.nodes.new('ShaderNodeCameraData')
    div = nt.nodes.new('ShaderNodeMath')
    div.operation = 'DIVIDE'
    div.inputs[1].default_value = -FOG_D
    nt.links.new(cam.outputs['View Distance'], div.inputs[0])
    ex = nt.nodes.new('ShaderNodeMath')
    ex.operation = 'EXPONENT'
    nt.links.new(div.outputs[0], ex.inputs[0])
    inv = nt.nodes.new('ShaderNodeMath')
    inv.operation = 'SUBTRACT'
    inv.inputs[0].default_value = 1.0
    nt.links.new(ex.outputs[0], inv.inputs[1])
    k = nt.nodes.new('ShaderNodeMath')
    k.operation = 'MULTIPLY'
    k.inputs[1].default_value = FOG_MAX
    nt.links.new(inv.outputs[0], k.inputs[0])
    em = nt.nodes.new('ShaderNodeEmission')
    em.inputs['Color'].default_value = (*HAZE, 1)
    em.inputs['Strength'].default_value = 1.0
    mix = nt.nodes.new('ShaderNodeMixShader')
    nt.links.new(k.outputs[0], mix.inputs['Fac'])
    nt.links.new(src, mix.inputs[1])
    nt.links.new(em.outputs[0], mix.inputs[2])
    nt.links.new(mix.outputs[0], out.inputs['Surface'])


# ---------------------------------------------------------------- 山体模型：各导入一份，藏起来当集合实例的原件
def load(key):
    path = os.path.join(ROOT, 'models', 'snow', key + '.glb')
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    objs = [o for o in bpy.data.objects if o not in before]
    col = bpy.data.collections.new('src_' + key)
    for o in objs:
        for c in list(o.users_collection):
            c.objects.unlink(o)
        col.objects.link(o)
    lo, hi = Vector((1e18, 1e18, 1e18)), Vector((-1e18, -1e18, -1e18))
    for o in objs:
        if o.type == 'MESH':
            for v in o.bound_box:
                w = o.matrix_world @ Vector(v)
                lo = Vector(map(min, lo, w))
                hi = Vector(map(max, hi, w))
    return col, lo, hi


SRC = {}
for key in ('icy', 'wmsnow'):
    SRC[key] = load(key)
    print('模型', key, '大小', tuple(round(x) for x in (SRC[key][2] - SRC[key][1])))
for m in bpy.data.materials:
    fogify(m)

# ---------------------------------------------------------------- 摆山：几道山脉（每道沿一段弧排 3～7 座），中间留空的海平线
rnd = random.Random(20261129)
RANGES = [   # (方位角 度：Roblox 里从 −Z 往 +X 转, 弧长 度, 距离 格, 座数)；真的山体最远到约 2.1 万格，这里从 3.6 万格起
    (8, 34, 44000, 6), (58, 22, 74000, 4), (96, 30, 40000, 6), (150, 26, 60000, 5),
    (196, 36, 48000, 7), (248, 20, 82000, 4), (286, 32, 42000, 6), (330, 18, 66000, 4),
]
n = 0
for az0, span, dist, cnt in RANGES:
    for i in range(cnt):
        t = (i + 0.5) / cnt - 0.5
        az = math.radians(az0 + t * span + rnd.uniform(-2.5, 2.5))
        d = dist * rnd.uniform(0.88, 1.18)
        key = 'icy' if rnd.random() < 0.6 else 'wmsnow'
        col, lo, hi = SRC[key]
        k = rnd.uniform(1.3, 2.4)
        ky = rnd.uniform(2.1, 3.6) * (1.0 if key == 'icy' else 0.85)
        h = (hi.z - lo.z) * ky
        # Roblox 方位：从 −Z（Ft）往 +X（Rt）转 → Roblox 方向 (sin a, 0, −cos a) → Blender (sin a, cos a, 0)
        x, y = math.sin(az) * d, math.cos(az) * d
        e = bpy.data.objects.new('mtn%d' % n, None)
        e.instance_type = 'COLLECTION'
        e.instance_collection = col
        e.location = (x, y, -h * rnd.uniform(0.18, 0.3))   # 山脚埋进海里
        e.rotation_euler = (0, 0, rnd.uniform(0, math.tau))
        e.scale = (k, k, ky)
        scene.collection.objects.link(e)
        n += 1
print('摆了', n, '座山')

# ---------------------------------------------------------------- 海：同游戏里远处那圈海面的颜色（MapSnow 的 SEA_FAR_COLOR 24, 58, 72），有一点反光
bpy.ops.mesh.primitive_plane_add(size=900000, location=(0, 0, 0))
sea = bpy.context.active_object
sm = bpy.data.materials.new('sea')
sm.use_nodes = True
bsdf = sm.node_tree.nodes['Principled BSDF']
bsdf.inputs['Base Color'].default_value = (*srgb((24, 58, 72)), 1)
# 海面只反天光，不反太阳（太阳那盏灯不进高光，见下面）：游戏里太阳会走，烘进去的亮斑不会
bsdf.inputs['Roughness'].default_value = 0.3
sea.data.materials.append(sm)
fogify(sm)

# ---------------------------------------------------------------- 天：按高度角渐变（天顶深蓝 → 海平线发白）；照明另外一盏太阳 + 天光
world = bpy.data.worlds.new('sky')
scene.world = world
world.use_nodes = True
wn = world.node_tree
for nd in list(wn.nodes):
    wn.nodes.remove(nd)
tc = wn.nodes.new('ShaderNodeTexCoord')
sep = wn.nodes.new('ShaderNodeSeparateXYZ')
wn.links.new(tc.outputs['Generated'], sep.inputs[0])
ramp = wn.nodes.new('ShaderNodeValToRGB')
cr = ramp.color_ramp
cr.interpolation = 'B_SPLINE'
stops = [(0.0, (196, 210, 224)), (0.06, (176, 198, 222)), (0.22, (128, 168, 214)), (0.55, (92, 138, 204)), (1.0, (70, 116, 196))]
cr.elements[0].position, cr.elements[0].color = stops[0][0], (*srgb(stops[0][1]), 1)
cr.elements[1].position, cr.elements[1].color = stops[-1][0], (*srgb(stops[-1][1]), 1)
for pos, c in stops[1:-1]:
    el = cr.elements.new(pos)
    el.color = (*srgb(c), 1)
clampz = wn.nodes.new('ShaderNodeMath')
clampz.operation = 'MAXIMUM'
clampz.inputs[1].default_value = 0.0
wn.links.new(sep.outputs['Z'], clampz.inputs[0])
wn.links.new(clampz.outputs[0], ramp.inputs['Fac'])
bg = wn.nodes.new('ShaderNodeBackground')
bg.inputs['Strength'].default_value = 1.0
wn.links.new(ramp.outputs['Color'], bg.inputs['Color'])
# 照明用的天光弱一点（相机直接看到的天是原色）
lp = wn.nodes.new('ShaderNodeLightPath')
bg2 = wn.nodes.new('ShaderNodeBackground')
bg2.inputs['Strength'].default_value = 0.55
wn.links.new(ramp.outputs['Color'], bg2.inputs['Color'])
mixw = wn.nodes.new('ShaderNodeMixShader')
wn.links.new(lp.outputs['Is Camera Ray'], mixw.inputs['Fac'])
wn.links.new(bg2.outputs[0], mixw.inputs[1])
wn.links.new(bg.outputs[0], mixw.inputs[2])
wo = wn.nodes.new('ShaderNodeOutputWorld')
wn.links.new(mixw.outputs[0], wo.inputs['Surface'])

sun = bpy.data.lights.new('sun', 'SUN')
sun.energy = 3.6
sun.angle = math.radians(3)
sun.color = srgb((255, 246, 232))
so = bpy.data.objects.new('sun', sun)
# 太阳：高 38°，从西南边照（Roblox 里偏 −X、+Z 那边）：山有亮面、背光面
el, azs = math.radians(38), math.radians(225)
dir_to_sun = Vector((math.sin(azs) * math.cos(el), math.cos(azs) * math.cos(el), math.sin(el)))
so.rotation_euler = dir_to_sun.to_track_quat('Z', 'Y').to_euler()
so.visible_glossy = False   # 太阳不进高光：海面上没有烘死的太阳反光（山上的雪本来也几乎没有高光）
scene.collection.objects.link(so)

# ---------------------------------------------------------------- 渲染设置
scene.render.engine = 'CYCLES'
scene.cycles.device = 'CPU'
scene.cycles.samples = SAMPLES
scene.cycles.use_denoising = True
scene.cycles.max_bounces = 4
scene.render.resolution_x = scene.render.resolution_y = FACE
scene.render.resolution_percentage = 100
scene.render.film_transparent = False
scene.view_settings.view_transform = 'Standard'
scene.view_settings.look = 'None'
scene.view_settings.exposure = 0.0
scene.render.image_settings.file_format = 'PNG'
scene.render.image_settings.color_mode = 'RGB'
scene.render.use_persistent_data = True

cam_data = bpy.data.cameras.new('cam')
cam_data.type = 'PERSP'
cam_data.sensor_fit = 'HORIZONTAL'
cam_data.angle = math.pi / 2
cam_data.clip_start = 1.0
cam_data.clip_end = 2.0e6
cam = bpy.data.objects.new('cam', cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
EYE = Vector((0, 0, 260))   # 镜头在海面上 260 格（坦克、飞机之间取个中）

# 天空盒六个面（同 tools/snow/sky.py）：Roblox 里 (朝向 f, 图片右 r, 图片上 u)
FACES = {
    'ft': ((0, 0, -1), (1, 0, 0), (0, 1, 0)),
    'rt': ((1, 0, 0), (0, 0, 1), (0, 1, 0)),
    'bk': ((0, 0, 1), (-1, 0, 0), (0, 1, 0)),
    'lf': ((-1, 0, 0), (0, 0, -1), (0, 1, 0)),
    'up': ((0, 1, 0), (1, 0, 0), (0, 0, 1)),
    'dn': ((0, -1, 0), (1, 0, 0), (0, 0, -1)),
}


def bl(v):   # Roblox → Blender
    return Vector((v[0], -v[2], v[1]))


for name, (f, r, u) in FACES.items():
    F, Rt, U = bl(f), bl(r), bl(u)
    m = Matrix((Rt, U, -F)).transposed()   # 镜头本地 X = 图片右、Y = 图片上、−Z = 朝向
    cam.matrix_world = Matrix.Translation(EYE) @ m.to_4x4()
    scene.render.filepath = os.path.join(OUT, 'far_%s.png' % name)
    bpy.ops.render.render(write_still=True)
    print('面', name, '写好', scene.render.filepath)
