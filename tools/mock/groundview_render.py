# 地面上看过去的样子（阿哈加尔第三版：沙丘 + 大石头 + 仙人掌 / 枯树），Blender Cycles（CPU）：
#   python3 tools/mock/run.py tools/mock/hoggarclient.lua dump=<dump.txt>
#   blender -b -P tools/mock/groundview_render.py -- <dump.txt> <输出.png> tile=<dune_tile.py 的预览 npz> [rocks=models/rocks/rocks.glb]
#       [eye=x,y,z] [look=x,y,z] [fov=70] [w=1280] [h=720] [spp=24] [r=9000 地形画到多远]
#   只是近似（不是 Roblox 的渲染器）：看石头埋得对不对、多大、仙人掌 / 枯树像不像、和坦克比多高
import bpy, bmesh, math, os, sys
import numpy as np
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = argv[0], argv[1]
opt = dict(a.split("=", 1) for a in argv[2:] if "=" in a)
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
W, H = int(opt.get("w", 1280)), int(opt.get("h", 720))
cam = veh = None
rocks, sc = [], []
for line in open(SRC):
    t = line.split()
    if not t: continue
    if t[0] == "cam": cam = [float(v) for v in t[1:]]
    elif t[0] == "veh": veh = [float(v) for v in t[1:]]
    elif t[0] == "rock": rocks.append((t[1], t[2], float(t[3]), float(t[4]), float(t[5]), float(t[6]), float(t[7])))
    elif t[0] == "sc": sc.append((t[1], [float(v) for v in t[2:]]))
if "eye" in opt:
    e = [float(v) for v in opt["eye"].split(",")]
    cam[0:3] = e
if "look" in opt:
    l = np.array([float(v) for v in opt["look"].split(",")]) - np.array(cam[0:3])
    cam[3:6] = (l / np.linalg.norm(l)).tolist()

def bl(v): return Vector((v[0], -v[2], v[1]))   # Roblox (x, y, z) → Blender (x, −z, y)
C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))   # 同上，矩阵
def cf_to_bl(c):   # Roblox CFrame 的 12 个数（x y z r00 r01 r02 r10 …）→ Blender 世界矩阵（零件自己的轴照 Roblox 的）
    M = Matrix(((c[3], c[4], c[5], c[0]), (c[6], c[7], c[8], c[1]), (c[9], c[10], c[11], c[2]), (0, 0, 0, 1)))
    return C @ M

bpy.ops.wm.read_factory_settings(use_empty=True)
scn = bpy.context.scene
scn.render.engine = "CYCLES"
scn.cycles.device = "CPU"
scn.cycles.samples = int(opt.get("spp", 24))
scn.render.resolution_x, scn.render.resolution_y = W, H
scn.view_settings.view_transform = "Standard"
world = bpy.data.worlds.new("w"); scn.world = world; world.use_nodes = True
bg = world.node_tree.nodes["Background"]
bg.inputs[0].default_value = (0.42, 0.6, 0.9, 1); bg.inputs[1].default_value = 1.0
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN")); sun.data.energy = 3.6; sun.data.angle = 0.02
el, az = math.radians(float(opt.get("sunel", 48))), math.radians(float(opt.get("sunaz", 215)))
sd = bl((math.cos(el) * math.sin(az), math.sin(el), -math.cos(el) * math.cos(az)))
sun.rotation_euler = sd.to_track_quat("Z", "Y").to_euler()
scn.collection.objects.link(sun)

def mat(name, rgb, rough=0.95):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (rgb[0] ** 2.2, rgb[1] ** 2.2, rgb[2] ** 2.2, 1)
    b.inputs["Roughness"].default_value = rough
    return m

# 地形：镜头周围的沙丘地块（同 DuneTile.lua：周期的 Catmull-Rom；地块对着地图 5,7）
Pt = np.load(opt["tile"])["P"]; Nt = Pt.shape[0]; Lt, PSt = 22528.0, 2048.0
toff = [int(v) for v in opt.get("toff", "5,7").split(",")]
def cr_w(t): return (((-t + 2) * t - 1) * t * 0.5, ((3 * t - 5) * t * t + 2) * 0.5, ((-3 * t + 4) * t + 1) * t * 0.5, (t - 1) * t * t * 0.5)
def dsample(x, z):
    u, v = (x + toff[0] * PSt) / (Lt / Nt), (z + toff[1] * PSt) / (Lt / Nt)
    i0, j0 = np.floor(u).astype(np.int64), np.floor(v).astype(np.int64)
    wu, wv = cr_w(u - i0), cr_w(v - j0)
    h = 0.0
    for a_ in range(4):
        row = 0.0
        for b_ in range(4): row = row + wv[b_] * Pt[(i0 + a_ - 1) % Nt, (j0 + b_ - 1) % Nt]
        h = h + wu[a_] * row
    return h + 12.0
RT = float(opt.get("r", 9000))
n = int(RT * 2 / 24) + 1
xs = cam[0] + np.linspace(-RT, RT, n); zs = cam[2] + np.linspace(-RT, RT, n)
X, Z = np.meshgrid(xs, zs, indexing="ij"); Hh = dsample(X, Z)
verts = np.stack([X, -Z, Hh], -1).reshape(-1, 3)
ii, jj = np.meshgrid(np.arange(n - 1), np.arange(n - 1), indexing="ij")
a = (ii * n + jj).ravel(); b = ((ii + 1) * n + jj).ravel(); c = (ii * n + jj + 1).ravel(); d = ((ii + 1) * n + jj + 1).ravel()
faces = np.stack([a, b, d, c], 1)
me = bpy.data.meshes.new("terrain")
me.from_pydata(verts.tolist(), [], faces.tolist())
for p in me.polygons: p.use_smooth = True
ob = bpy.data.objects.new("terrain", me); scn.collection.objects.link(ob)
me.materials.append(mat("sand", (238 / 255, 192 / 255, 112 / 255)))

# 石头：rocks.glb 里各种各档（物体的原点 = 占地中心、地面）
gpath = os.path.join(ROOT, opt.get("rocks", "models/rocks/rocks.glb"))
before = set(scn.objects)
bpy.ops.import_scene.gltf(filepath=gpath)
src = {}
for o in scn.objects:
    if o not in before and o.type == "MESH":
        src[o.name] = o
        o.hide_render = True
        o.location = (0, 0, 0)
nR = 0
for (k, tag, x, y, z, yaw, s) in rocks:
    if (x - cam[0]) ** 2 + (z - cam[2]) ** 2 > RT * RT: continue
    o = src.get("P_rk%s__%s" % (k, tag))
    if not o: continue
    inst = bpy.data.objects.new("r", o.data)
    # 网格数据是米（× 0.28）、Blender 里 Z 朝上：缩回格；Roblox 绕 Y 转 yaw = Blender 绕 Z 转 yaw（x, −z 平面里方向相同）
    inst.matrix_world = Matrix.Translation(bl((x, y, z))) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Scale(s / 0.28, 4)
    scn.collection.objects.link(inst)
    nR += 1

# 仙人掌 / 枯树的零件：圆柱（轴在零件的 X）、球、方块
mats = {}
def cmat(rgb):
    key = tuple(round(v, 2) for v in rgb)
    if key not in mats: mats[key] = mat("c%d" % len(mats), rgb, 0.9)
    return mats[key]
for shape, v in sc:
    cfm = cf_to_bl(v[0:12]); sx, sy, sz = v[12:15]; rgb = v[15:18]
    if shape == "cyl":
        bpy.ops.mesh.primitive_cylinder_add(vertices=20, radius=0.5, depth=1)
        o = bpy.context.active_object
        o.matrix_world = cfm @ Matrix.Rotation(math.pi / 2, 4, "Y") @ Matrix.Diagonal((min(sy, sz), min(sy, sz), sx, 1))
    elif shape == "ball":
        bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=0.5)
        o = bpy.context.active_object
        o.matrix_world = cfm @ Matrix.Diagonal((sx, sy, sz, 1))
    else:
        bpy.ops.mesh.primitive_cube_add(size=1)
        o = bpy.context.active_object
        o.matrix_world = cfm @ Matrix.Diagonal((sx, sy, sz, 1))
    for p in o.data.polygons: p.use_smooth = shape != "box"
    o.data.materials.append(cmat(rgb))
# 车（一个方块：照命中盒的大小）
if veh:
    bpy.ops.mesh.primitive_cube_add(size=1)
    o = bpy.context.active_object
    o.matrix_world = cf_to_bl(veh[0:12]) @ Matrix.Diagonal((veh[12], veh[13], veh[14], 1))
    o.data.materials.append(mat("tank", (0.28, 0.33, 0.24), 0.7))

co = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); scn.collection.objects.link(co); scn.camera = co
co.data.sensor_fit = "VERTICAL"; co.data.angle = math.radians(float(opt.get("fov", 70)))
co.data.clip_start, co.data.clip_end = 1, 200000
co.location = bl(cam[0:3])
co.rotation_euler = bl(cam[3:6]).to_track_quat("-Z", "Y").to_euler()
scn.render.filepath = OUT
bpy.ops.render.render(write_still=True)
print("画了：石头 %d 块、景物零件 %d 块 → %s" % (nR, len(sc), OUT))
