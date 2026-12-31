# 已经转好的 GLB 整包减面（用户 11-29「目前还是卡顿」）：雪山图上的房子、废车、谷外的山原来按「不减面」导的——
#   房子 20 种平均每座 3.1 万个三角形（几座废墟 6 万）× 216 座、废车平均 1.2 万 × 130 辆、山体约 200 万，
#   一整张图上千万个三角形；Roblox 建议同屏 100 万以内（create.roblox.com/docs/performance-optimization/design）。
#   这里把每一座（同一个键的几块 Body 合在一起算）减到上限以下，或者每块按比例减；名字（B_<键>__Body_<号> / P_<键>__c<号>）、
#   材质贴图、位置、块数都不变——Studio 里重导这个文件，开服按名字收（同名的用后导入的那份，Imports.lua），游戏代码不用改。
#   同一个键的几块之间重合的接缝顶点（同一座的 Body_1 / Body_2、山体相邻的 c 块）锁住不减，免得减完裂开缝。
#   blender -b --python tools/models/slim_glb.py -- <输入 glb> <输出 glb> cap=<每个键最多几个三角形>[,min=<最少留几成>] | ratio=<每块留几成>
#   11-29 用的：房子 bld/snow.glb cap=12000、合掌村 bld/village.glb cap=10000、废车 bld/wrecks.glb cap=7000,min=0.33、
#   谷外的山 snow/icy.glb ratio=0.4、snow/rockscan.glb ratio=0.2（渲过前后对照：教堂废墟 6 万→1.2 万看不出差别；客车 2.4 万→5 千玻璃碎成三角块，所以车留三成三）
import bpy, bmesh, sys, re, collections, math

argv = sys.argv[sys.argv.index("--") + 1:]
src, out, rule = argv[0], argv[1], argv[2]
opts = dict(kv.split("=") for kv in rule.split(","))
cap = int(opts["cap"]) if "cap" in opts else None
ratio = float(opts["ratio"]) if "ratio" in opts else None
floor = float(opts.get("min", 0))   # 最少留几成（零件多、玻璃多的车减太狠会碎成三角块）
planar = float(opts.get("planar", 0))   # 先把共面（夹角小于这么多度）的三角形合并：墙、屋顶上的碎三角形合掉形状不变；贴图接缝、材质分界、硬边不动
# uvlock=1：开口边上的顶点也锁住（glTF 导进来贴图接缝两边是两份顶点 = 开口边；不锁的话接缝被合并、贴图坐标挤歪——
#   12-01 OH-58D 减面：尾翼上面那块一减就从深灰变成一大块棕色）。房子、废车照旧不锁（零件本来就不封口，锁了减不动）
uvlock = opts.get("uvlock") == "1"

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)

def tris_of(o):
    o.data.calc_loop_triangles()
    return len(o.data.loop_triangles)

def key_of(name):
    return re.sub(r"__.*$", "", name)

objs = [o for o in bpy.data.objects if o.type == "MESH"]
groups = collections.defaultdict(list)
for o in objs:
    groups[key_of(o.name)].append(o)

before, after = 0, 0
for key, lst in sorted(groups.items()):
    tot = sum(tris_of(o) for o in lst)
    before += tot
    r = ratio if ratio is not None else (min(1.0, cap / tot) if tot > 0 else 1.0)
    r = max(r, floor)
    if r >= 0.98:
        after += tot
        continue
    # 接缝：同一个键的几块里，位置重合的顶点（块和块切开的地方）锁住不减，免得减完裂缝；别的开口边（零件本来就不封口）照减
    seen = collections.Counter()
    pos = {}
    if len(lst) > 1:
        for o in lst:
            mw = o.matrix_world
            ps = set()
            for v in o.data.vertices:
                w = mw @ v.co
                ps.add((round(w.x, 3), round(w.y, 3), round(w.z, 3)))
            pos[o.name] = ps
            for q in ps:
                seen[q] += 1
    if planar > 0:
        for o in lst:
            md = o.modifiers.new("flat", "DECIMATE")
            md.decimate_type = "DISSOLVE"
            md.angle_limit = math.radians(planar)
            md.delimit = {"UV", "MATERIAL", "SEAM", "SHARP"}
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_apply(modifier="flat")
            o.data.calc_loop_triangles()
        tot2 = sum(tris_of(o) for o in lst)
        r = max(min(1.0, (cap / tot2) if (cap and tot2 > 0) else (ratio or 1.0)), floor * tot / max(tot2, 1))
        if r >= 0.98:
            after += tot2
            print("SLIM %s %d → %d 三角形（%d 块，只合共面）" % (key, tot, tot2, len(lst)))
            continue
    for o in lst:
        lock = set()
        if uvlock:
            import bmesh
            bm = bmesh.new()
            bm.from_mesh(o.data)
            for e in bm.edges:
                if e.is_boundary:
                    lock.add(e.verts[0].index)
                    lock.add(e.verts[1].index)
            bm.free()
        if len(lst) > 1:
            mw = o.matrix_world
            for v in o.data.vertices:
                w = mw @ v.co
                if seen[(round(w.x, 3), round(w.y, 3), round(w.z, 3))] > 1:
                    lock.add(v.index)
        vg = o.vertex_groups.new(name="slim")
        free = [i for i in range(len(o.data.vertices)) if i not in lock]
        if free:
            vg.add(free, 1.0, "REPLACE")
        md = o.modifiers.new("slim", "DECIMATE")
        md.decimate_type = "COLLAPSE"
        md.ratio = r
        md.use_collapse_triangulate = True
        md.vertex_group = "slim"
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier="slim")
        g = o.vertex_groups.get("slim")   # 应用修改器以后原来那个引用失效了，按名字再拿一次
        if g:
            o.vertex_groups.remove(g)
    n = sum(tris_of(o) for o in lst)
    after += n
    print("SLIM %s %d → %d 三角形（%d 块）" % (key, tot, n, len(lst)))

print("SLIM 合计 %d → %d 三角形" % (before, after))
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_image_format="AUTO", export_apply=False,
                          export_yup=True, export_texcoords=True, export_normals=True, export_materials="EXPORT")
