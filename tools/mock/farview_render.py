# 把 tools/mock/farview.lua 写出的远处地形零件画成图（Blender，Cycles，CPU）：
#   blender -b -P tools/mock/farview_render.py -- <farview.txt> <输出.png> [fog=45000] [w=1280] [h=720] [spp=12] [mesh=<tiles.npz>]
#   楔形零件照 Roblox 的形状建（底面、背面、斜面、两个三角侧面），每块自己的颜色（顶点色）；镜头照 farview.txt 的位置、偏航、俯仰，竖直视角 70°；
#   太阳一盏（仰角 52°）、天光一份；没有东西的地方（窟窿、地形外面）画成蓝的（用户截图里露出来的那种蓝）；
#   远处按距离淡进霾里（指数，fog = 淡到 1/e 的距离，格）——只是近似，不是 Roblox 的渲染器：看断层、窟窿、铺没铺到天边、大的明暗关系够用
import bpy, bmesh, math, os, sys
import numpy as np
from mathutils import Vector

argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = argv[0], argv[1]
opt = dict(a.split("=", 1) for a in argv[2:] if "=" in a)
FOG = float(opt.get("fog", 45000))
W, H = int(opt.get("w", 1280)), int(opt.get("h", 720))
SPP = int(opt.get("spp", 12))
SUN_EL, SUN_AZ = math.radians(float(opt.get("sunel", 52))), math.radians(float(opt.get("sunaz", 215)))
VOID = (0.16, 0.42, 0.62)       # 没有东西的地方
HAZE = np.array([198, 211, 224]) / 255.0 if "foge" in opt else np.array([0.80, 0.84, 0.86])
SKY_TOP, SKY_HOR = np.array([0.30, 0.52, 0.86]), np.array([0.80, 0.86, 0.92])

cam = None
core = None
rows = []
boxes = []
tiles = []
with open(SRC) as f:
    for line in f:
        t = line.split()
        if not t:
            continue
        if t[0] == "cam":
            cam = [float(v) for v in t[1:]]
        elif t[0] == "core":
            core = [float(v) for v in t[1:]]
        elif t[0] == "w":
            rows.append([float(v) for v in t[1:]])
        elif t[0] == "b":
            boxes.append([float(v) for v in t[1:]])
        elif t[0] == "t":
            tiles.append((int(t[1]), int(t[2]), t[3], float(t[4]) if len(t) > 4 else 0.0))
A = np.array(rows, dtype=np.float64)
B = np.array(boxes, dtype=np.float64)
n = len(A)
print("楔形", n, "方块", len(B))

def to_bl(p):   # Roblox (x, y, z) → Blender (x, −z, y)
    return np.stack([p[..., 0], -p[..., 2], p[..., 1]], axis=-1)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

if n > 0:
    pos = A[:, 0:3]
    Rm = A[:, 3:12].reshape(n, 3, 3)
    sx, sy, sz = A[:, 12] / 2, A[:, 13] / 2, A[:, 14] / 2
    col = A[:, 15:18]
    loc = np.zeros((n, 6, 3))
    loc[:, 0] = np.stack([-sx, -sy, -sz], 1)
    loc[:, 1] = np.stack([sx, -sy, -sz], 1)
    loc[:, 2] = np.stack([sx, -sy, sz], 1)
    loc[:, 3] = np.stack([-sx, -sy, sz], 1)
    loc[:, 4] = np.stack([-sx, sy, sz], 1)
    loc[:, 5] = np.stack([sx, sy, sz], 1)
    wv = pos[:, None, :] + np.einsum("nij,nkj->nki", Rm, loc)
    verts = to_bl(wv).reshape(-1, 3)
    # 面：底、背、斜、两侧——斜面拆成两个三角形免得四点不共面时乱
    quad = np.array([[0, 1, 2, 3], [3, 2, 5, 4], [1, 0, 4, 5]])
    tri = np.array([[1, 5, 2], [0, 3, 4]])
    base = (np.arange(n) * 6)[:, None, None]
    quads = (base + quad[None]).reshape(-1, 4)
    tris = (base + tri[None]).reshape(-1, 3)
    me = bpy.data.meshes.new("far")
    nq, nt = len(quads), len(tris)
    me.vertices.add(len(verts))
    me.vertices.foreach_set("co", verts.astype(np.float32).ravel())
    me.loops.add(nq * 4 + nt * 3)
    me.polygons.add(nq + nt)
    li = np.concatenate([quads.ravel(), tris.ravel()])
    me.loops.foreach_set("vertex_index", li.astype(np.int32))
    ls = np.concatenate([np.arange(nq) * 4, nq * 4 + np.arange(nt) * 3])
    lt = np.concatenate([np.full(nq, 4), np.full(nt, 3)])
    me.polygons.foreach_set("loop_start", ls.astype(np.int32))
    me.polygons.foreach_set("loop_total", lt.astype(np.int32))
    me.update(calc_edges=True)
    me.polygons.foreach_set("use_smooth", np.zeros(nq + nt, dtype=bool))   # 零件是平面：按面打光（Blender 4.1 起新建的网格默认是光滑的）
    ca = me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    # 每个角的颜色 = 它那块零件的颜色（sRGB → 线性）
    lin = np.where(col <= 0.04045, col / 12.92, ((col + 0.055) / 1.055) ** 2.4)
    part_of_loop = li // 6
    cc = np.concatenate([lin[part_of_loop], np.ones((len(li), 1))], axis=1)
    ca.data.foreach_set("color", cc.astype(np.float32).ravel())
    ob = bpy.data.objects.new("far", me)
    scene.collection.objects.link(ob)
    mat = bpy.data.materials.new("m")
    mat.use_nodes = True
    nt_ = mat.node_tree
    nt_.nodes.clear()
    o = nt_.nodes.new("ShaderNodeOutputMaterial")
    d = nt_.nodes.new("ShaderNodeBsdfDiffuse")
    a = nt_.nodes.new("ShaderNodeVertexColor")
    a.layer_name = "Col"
    nt_.links.new(a.outputs["Color"], d.inputs["Color"])
    nt_.links.new(d.outputs["BSDF"], o.inputs["Surface"])
    me.materials.append(mat)

def lin_of(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)

def add_mesh(name, verts, quads_, tris_, corner_col):
    me_ = bpy.data.meshes.new(name)
    nq_, nt2 = len(quads_), len(tris_)
    me_.vertices.add(len(verts))
    me_.vertices.foreach_set("co", verts.astype(np.float32).ravel())
    me_.loops.add(nq_ * 4 + nt2 * 3)
    me_.polygons.add(nq_ + nt2)
    li_ = np.concatenate([quads_.ravel(), tris_.ravel()]) if nt2 else quads_.ravel()
    me_.loops.foreach_set("vertex_index", li_.astype(np.int32))
    me_.polygons.foreach_set("loop_start", np.concatenate([np.arange(nq_) * 4, nq_ * 4 + np.arange(nt2) * 3]).astype(np.int32))
    me_.polygons.foreach_set("loop_total", np.concatenate([np.full(nq_, 4), np.full(nt2, 3)]).astype(np.int32))
    me_.update(calc_edges=True)
    me_.polygons.foreach_set("use_smooth", np.zeros(nq_ + nt2, dtype=bool))
    ca_ = me_.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    ca_.data.foreach_set("color", np.concatenate([corner_col(li_), np.ones((len(li_), 1))], axis=1).astype(np.float32).ravel())
    ob_ = bpy.data.objects.new(name, me_)
    scene.collection.objects.link(ob_)
    me_.materials.append(bpy.data.materials["m"] if "m" in bpy.data.materials else None)
    return ob_

# 远场的方块（一格一块斜板）
if len(B) > 0:
    nb = len(B)
    posb = B[:, 0:3]
    Rb = B[:, 3:12].reshape(nb, 3, 3)
    hx, hy, hz = B[:, 12] / 2, B[:, 13] / 2, B[:, 14] / 2
    sg = np.array([[-1, -1, -1], [1, -1, -1], [1, 1, -1], [-1, 1, -1], [-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1]], dtype=np.float64)
    locb = sg[None, :, :] * np.stack([hx, hy, hz], 1)[:, None, :]
    wvb = posb[:, None, :] + np.einsum("nij,nkj->nki", Rb, locb)
    qb = np.array([[1, 2, 6, 5], [0, 4, 7, 3], [3, 7, 6, 2], [0, 1, 5, 4], [4, 5, 6, 7], [0, 3, 2, 1]])
    quadsb = ((np.arange(nb) * 8)[:, None, None] + qb[None]).reshape(-1, 4)
    linb = lin_of(B[:, 15:18])
    if "m" not in bpy.data.materials:
        matb = bpy.data.materials.new("m")
        matb.use_nodes = True
        tb = matb.node_tree
        tb.nodes.clear()
        ob_ = tb.nodes.new("ShaderNodeOutputMaterial")
        db_ = tb.nodes.new("ShaderNodeBsdfDiffuse")
        ab_ = tb.nodes.new("ShaderNodeVertexColor")
        ab_.layer_name = "Col"
        tb.links.new(ab_.outputs["Color"], db_.inputs["Color"])
        tb.links.new(db_.outputs["BSDF"], ob_.inputs["Surface"])
    add_mesh("farblocks", to_bl(wvb).reshape(-1, 3), quadsb, np.zeros((0, 3), dtype=np.int64), lambda li_: linb[li_ // 8])

# 沙丘地块的网格（farview.lua 的 t 行：哪一格、哪一档）：照同一张高度表（tile=<dune_tile.py 的预览 npz，里面的 P>）建光滑网格
if tiles and opt.get("tile"):
    Pt = np.load(opt["tile"])["P"]
    Nt = Pt.shape[0]
    Lt, PSt = 22528.0, 2048.0
    base_y = float(opt.get("dunebase", 12))
    def cr_w(t):
        return (((-t + 2) * t - 1) * t * 0.5, ((3 * t - 5) * t * t + 2) * 0.5, ((-3 * t + 4) * t + 1) * t * 0.5, (t - 1) * t * t * 0.5)
    toff = [int(v) for v in opt.get("toff", "5,7").split(",")]   # 地块对着地图：同 DuneTile.lua 的 OPX、OPZ
    def dsample(x, z):
        u, v = (x + toff[0] * PSt) / (Lt / Nt), (z + toff[1] * PSt) / (Lt / Nt)
        i0, j0 = np.floor(u).astype(np.int64), np.floor(v).astype(np.int64)
        wu, wv = cr_w(u - i0), cr_w(v - j0)
        h = 0.0
        for a_ in range(4):
            row = 0.0
            for b_ in range(4):
                row = row + wv[b_] * Pt[(i0 + a_ - 1) % Nt, (j0 + b_ - 1) % Nt]
            h = h + wu[a_] * row
        return h
    vs, fs, ns, cs2 = [], [], [], []
    vb = 0
    for (ti, tk, st_, sink_) in tiles:
        q = {"HI": 24, "LO": 8, "XL": 4}.get(st_, 8)
        n_ = q + 1
        tt = np.arange(n_) / q * PSt
        X, Z = np.meshgrid(ti * PSt + tt, tk * PSt + tt, indexing="ij")
        Hh = dsample(X, Z) - sink_
        e = max(6.0, PSt / q / 2)
        gx_ = (dsample(X + e, Z) - dsample(X - e, Z)) / (2 * e)
        gz_ = (dsample(X, Z + e) - dsample(X, Z - e)) / (2 * e)
        nr = np.stack([-gx_, np.ones_like(gx_), -gz_], -1)
        nr /= np.linalg.norm(nr, axis=-1, keepdims=True)
        vs.append(np.stack([X, Hh + base_y, Z], -1).reshape(-1, 3))
        ns.append(nr.reshape(-1, 3))
        ii, jj = np.meshgrid(np.arange(q), np.arange(q), indexing="ij")
        a_ = (ii * n_ + jj).ravel(); b_ = ((ii + 1) * n_ + jj).ravel(); c_ = (ii * n_ + jj + 1).ravel(); d_ = ((ii + 1) * n_ + jj + 1).ravel()
        fs.append(np.concatenate([np.stack([a_, d_, b_], 1), np.stack([a_, c_, d_], 1)]) + vb)
        # 裙边（同 dune_tile.py：四周一圈往下 SKIRT 格，法线照边上的点）
        SK = float(opt.get("skirt", 260))
        ring = [(i_, 0) for i_ in range(n_)] + [(n_ - 1, j_) for j_ in range(1, n_)] + [(i_, n_ - 1) for i_ in range(n_ - 2, -1, -1)] + [(0, j_) for j_ in range(n_ - 2, 0, -1)]
        top = np.array([i_ * n_ + j_ for (i_, j_) in ring])
        pv = vs[-1][top].copy(); pv[:, 1] -= SK
        vs.append(pv); ns.append(ns[-1][top])
        m_ = len(ring)
        r_ = np.arange(m_); r2 = (r_ + 1) % m_
        fs.append(np.concatenate([np.stack([top[r_], top[r2], n_ * n_ + r_], 1), np.stack([top[r2], n_ * n_ + r2, n_ * n_ + r_], 1)]) + vb)
        vb += n_ * n_ + m_
    v = np.concatenate(vs); fidx = np.concatenate(fs); nrm_ = np.concatenate(ns)
    me3 = bpy.data.meshes.new("dunetiles")
    me3.vertices.add(len(v))
    me3.vertices.foreach_set("co", to_bl(v).astype(np.float32).ravel())
    me3.loops.add(len(fidx) * 3)
    me3.polygons.add(len(fidx))
    me3.loops.foreach_set("vertex_index", fidx.astype(np.int32).ravel())
    me3.polygons.foreach_set("loop_start", (np.arange(len(fidx)) * 3).astype(np.int32))
    me3.polygons.foreach_set("loop_total", np.full(len(fidx), 3, dtype=np.int32))
    me3.polygons.foreach_set("use_smooth", np.ones(len(fidx), dtype=bool))
    me3.update(calc_edges=True)
    try:
        me3.normals_split_custom_set_from_vertices(to_bl(nrm_).astype(np.float32).tolist())   # 网格文件里带的法线（每块边上的也是整张面的法线：块和块之间看不出缝）
    except Exception as ex_:
        print("法线没设上", ex_)
    ob3 = bpy.data.objects.new("dunetiles", me3)
    scene.collection.objects.link(ob3)
    mat3 = bpy.data.materials.new("m3")
    mat3.use_nodes = True
    t3 = mat3.node_tree
    t3.nodes.clear()
    o3 = t3.nodes.new("ShaderNodeOutputMaterial")
    d3 = t3.nodes.new("ShaderNodeBsdfDiffuse")
    sc_ = np.array([238, 192, 112]) / 255.0
    lc_ = np.where(sc_ <= 0.04045, sc_ / 12.92, ((sc_ + 0.055) / 1.055) ** 2.4)
    d3.inputs["Color"].default_value = (float(lc_[0]), float(lc_[1]), float(lc_[2]), 1)
    t3.links.new(d3.outputs["BSDF"], o3.inputs["Surface"])
    me3.materials.append(mat3)
    print("沙丘网格", len(tiles), "块", len(fidx), "片三角形")

# 额外的光滑网格（静态远景地块的预览）：npz 里 v (N×3, Roblox 坐标)、f (M×3)、c (N×3 sRGB)、可选 n
MESH = opt.get("mesh")
if MESH:
    Z = np.load(MESH)
    v, fidx, c = Z["v"], Z["f"], Z["c"]
    me2 = bpy.data.meshes.new("tiles")
    me2.vertices.add(len(v))
    me2.vertices.foreach_set("co", to_bl(v).astype(np.float32).ravel())
    me2.loops.add(len(fidx) * 3)
    me2.polygons.add(len(fidx))
    me2.loops.foreach_set("vertex_index", fidx.astype(np.int32).ravel())
    me2.polygons.foreach_set("loop_start", (np.arange(len(fidx)) * 3).astype(np.int32))
    me2.polygons.foreach_set("loop_total", np.full(len(fidx), 3, dtype=np.int32))
    me2.polygons.foreach_set("use_smooth", np.ones(len(fidx), dtype=bool))
    me2.update(calc_edges=True)
    ca2 = me2.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    lin2 = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    ca2.data.foreach_set("color", np.concatenate([lin2, np.ones((len(c), 1))], 1).astype(np.float32).ravel())
    ob2 = bpy.data.objects.new("tiles", me2)
    scene.collection.objects.link(ob2)
    mat2 = bpy.data.materials.new("m2")
    mat2.use_nodes = True
    t2 = mat2.node_tree
    t2.nodes.clear()
    o2 = t2.nodes.new("ShaderNodeOutputMaterial")
    d2 = t2.nodes.new("ShaderNodeBsdfDiffuse")
    a2 = t2.nodes.new("ShaderNodeVertexColor")
    a2.layer_name = "Col"
    t2.links.new(a2.outputs["Color"], d2.inputs["Color"])
    t2.links.new(d2.outputs["BSDF"], o2.inputs["Surface"])
    me2.materials.append(mat2)

# 镜头
cx, cy, cz, yaw, pitch = cam
if "pitch" in opt:
    pitch = math.radians(float(opt["pitch"]))
if "yaw" in opt:
    yaw = math.radians(float(opt["yaw"]))
if "up" in opt:
    cy += float(opt["up"])
d_r = np.array([-math.sin(yaw) * math.cos(pitch), math.sin(pitch), -math.cos(yaw) * math.cos(pitch)])
d_b = Vector(to_bl(d_r))
cd = bpy.data.cameras.new("c")
cd.sensor_fit = "VERTICAL"
cd.angle_y = math.radians(70)
cd.clip_start, cd.clip_end = 2.0, 2.0e6
co = bpy.data.objects.new("c", cd)
co.location = Vector(to_bl(np.array([cx, cy, cz])))
co.rotation_euler = d_b.to_track_quat("-Z", "Y").to_euler()
scene.collection.objects.link(co)
scene.camera = co

# 光
sd = bpy.data.lights.new("s", "SUN")
sd.energy = 4.2
sd.angle = math.radians(1.2)
so = bpy.data.objects.new("s", sd)
sun_dir = Vector((math.cos(SUN_EL) * math.sin(SUN_AZ), math.cos(SUN_EL) * math.cos(SUN_AZ), math.sin(SUN_EL)))   # 指向太阳
so.rotation_euler = (-sun_dir).to_track_quat("-Z", "Y").to_euler()
scene.collection.objects.link(so)
wd = bpy.data.worlds.new("w")
wd.use_nodes = True
bg = wd.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.55, 0.68, 0.92, 1)
bg.inputs["Strength"].default_value = 0.9
scene.world = wd

scene.render.engine = "CYCLES"
scene.cycles.device = "CPU"
scene.cycles.samples = SPP
scene.cycles.max_bounces = 1
scene.cycles.use_denoising = False
scene.render.film_transparent = True
scene.render.resolution_x, scene.render.resolution_y = W, H
scene.render.resolution_percentage = 100
scene.view_settings.view_transform = "Standard"
scene.render.threads_mode = "FIXED"
scene.render.threads = int(opt.get("threads", 4))
vl = scene.view_layers[0]
vl.use_pass_z = True

# 合成：深度另存一张（32 位 EXR），颜色存 EXR；后面用 numpy 合上天、蓝的空处、霾
scene.use_nodes = True
ct = scene.node_tree
ct.nodes.clear()
rl = ct.nodes.new("CompositorNodeRLayers")
fo = ct.nodes.new("CompositorNodeOutputFile")
tmp = os.path.splitext(OUT)[0] + "_tmp"
fo.base_path = tmp
fo.format.file_format = "OPEN_EXR"
fo.format.color_depth = "32"
fo.file_slots.clear()
fo.file_slots.new("rgb")
fo.file_slots.new("z")
ct.links.new(rl.outputs["Image"], fo.inputs["rgb"])
ct.links.new(rl.outputs["Depth"], fo.inputs["z"])
comp = ct.nodes.new("CompositorNodeComposite")
ct.links.new(rl.outputs["Image"], comp.inputs["Image"])
scene.frame_set(1)
bpy.ops.render.render(write_still=False)

def load(name):
    im = bpy.data.images.load(os.path.join(tmp, name + "0001.exr"))
    px = np.array(im.pixels[:], dtype=np.float32).reshape(H, W, 4)[::-1]
    bpy.data.images.remove(im)
    return px
rgb = load("rgb")
zb = load("z")[..., 0]
alpha = rgb[..., 3:4]
colr = rgb[..., :3]
# 每个像素的视线方向（Roblox 坐标）→ 仰角：上面是天、下面没东西的地方是蓝的
tan = math.tan(math.radians(35))
ys = (1 - (np.arange(H) + 0.5) / H * 2) * tan
xs = ((np.arange(W) + 0.5) / W * 2 - 1) * tan * W / H
fw = d_r / np.linalg.norm(d_r)
rt = np.cross(fw, np.array([0.0, 1.0, 0.0]))
rt /= np.linalg.norm(rt)
up = np.cross(rt, fw)
dirs = fw[None, None, :] + xs[None, :, None] * rt[None, None, :] + ys[:, None, None] * up[None, None, :]
dirs /= np.linalg.norm(dirs, axis=-1, keepdims=True)
el = dirs[..., 1]
k = np.clip(el / 0.35, 0, 1)[..., None] ** 0.6
sky = SKY_HOR * (1 - k) + SKY_TOP * k
bgc = np.where(el[..., None] >= 0, sky, np.array(VOID)[None, None, :])
# 霾：按视线上的距离（深度是沿视线方向的距离）
dist = np.where(alpha[..., 0] > 0.5, zb, 0.0)
fog = (1 - np.exp(-dist / FOG))[..., None]
if "foge" in opt:   # 游戏里阿哈加尔用的距离雾（线性：fogs 起、foge 满；LightLooks：1200～88000）
    fog = np.clip((dist - float(opt.get("fogs", 1200))) / (float(opt["foge"]) - float(opt.get("fogs", 1200))), 0, 1)[..., None]
lit = colr / np.maximum(alpha, 1e-4)
lit = lit * (1 - fog) + HAZE * fog
out = lit * alpha + bgc * (1 - alpha)
out = np.clip(out, 0, 1)
srgb = np.where(out <= 0.0031308, out * 12.92, 1.055 * out ** (1 / 2.4) - 0.055)
img = bpy.data.images.new("o", W, H, alpha=False)
img.pixels.foreach_set(np.concatenate([srgb[::-1], np.ones((H, W, 1))], 2).astype(np.float32).ravel())
img.file_format = "PNG"
img.filepath_raw = OUT
img.save()
print("写了", OUT)
