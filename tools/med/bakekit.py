# 中世纪素材管线：减面、合并、UV 图集、Cycles 烘焙（底色 / 法线 / AO / 国色 alpha + 金属 + 粗糙）、拼成导出用的材质。士兵（men.py）和马（horse.py）共用。
import bpy, bmesh, os
import medlib as L

TEX = 1024


def decimate(o, ratio):
    if ratio >= 0.99 or L.tris(o) < 300:
        return
    m = o.modifiers.new("dec", "DECIMATE")
    m.ratio = ratio
    m.use_collapse_triangulate = True
    # 修改器顺序：先减面再蒙皮
    bpy.context.view_layer.objects.active = o
    with bpy.context.temp_override(object=o, active_object=o):
        bpy.ops.object.modifier_move_to_index(modifier="dec", index=0)
    L.apply_mod(o, "dec")


def join(objs, name):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    tgt = objs[0]
    bpy.context.view_layer.objects.active = tgt
    with bpy.context.temp_override(active_object=tgt, selected_objects=objs, selected_editable_objects=objs):
        bpy.ops.object.join()
    tgt.name = name
    tgt.data.name = name
    return tgt


def ensure_uv(o):
    if not o.data.uv_layers:
        # 没有 UV 的（程序生成的）：按包围盒投影一个（烘图只要每个面在图集里有地方）
        o.data.uv_layers.new(name="UVMap")
        bm = bmesh.new()
        bm.from_mesh(o.data)
        uvl = bm.loops.layers.uv.active
        for f in bm.faces:
            n = f.normal
            ax = max(range(3), key=lambda k: abs(n[k]))
            for lp in f.loops:
                c = lp.vert.co
                uv = [(c.y, c.z), (c.x, c.z), (c.x, c.y)][ax]
                lp[uvl].uv = (uv[0] * 2.0, uv[1] * 2.0)
        bm.to_mesh(o.data)
        bm.free()
    else:
        o.data.uv_layers[0].name = "UVMap"
        while len(o.data.uv_layers) > 1:
            o.data.uv_layers.remove(o.data.uv_layers[1])


def pin_uvmap(m):
    """原材质里的贴图节点都显式用 UVMap（烘图时活动 UV 是图集，源贴图还得按原来的 UV 采）。"""
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type == "TEX_IMAGE" and not n.inputs["Vector"].is_linked:
            uv = nt.nodes.new("ShaderNodeUVMap")
            uv.uv_map = "UVMap"
            nt.links.new(uv.outputs["UV"], n.inputs["Vector"])


def emit_setup(m):
    """烘第三张：R = 国色 alpha（不是国色的 = 1）、G = 金属度、B = 粗糙度。返回还原用的东西。"""
    nt = m.node_tree
    out = next(n for n in nt.nodes if n.type == "OUTPUT_MATERIAL")
    old = out.inputs["Surface"].links[0].from_socket if out.inputs["Surface"].links else None
    p = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    comb = nt.nodes.new("ShaderNodeCombineXYZ")
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(comb.outputs[0], em.inputs["Color"])
    team = m.get("team", 1.0)
    made = [comb, em]
    rsock = None
    if team < 1.0:
        lo, hi = m.get("alpha_lo", team), m.get("alpha_hi", team)
        nz = None
        for n in nt.nodes:
            if n.type in ("TEX_NOISE", "TEX_WAVE"):
                nz = n
                break
        if nz is not None:
            mr = nt.nodes.new("ShaderNodeMapRange")
            mr.inputs["From Min"].default_value = 0.3
            mr.inputs["From Max"].default_value = 0.7
            mr.inputs["To Min"].default_value = hi
            mr.inputs["To Max"].default_value = lo
            nt.links.new(nz.outputs["Fac"], mr.inputs["Value"])
            rsock = mr.outputs["Result"]
            made.append(mr)
        else:
            comb.inputs[0].default_value = team
    else:
        comb.inputs[0].default_value = 1.0
    # 国色布上的非国色小块（布面甲的铜钉……）：材质里记一个遮罩节点名（输出 1 = 这里不是国色）
    mk = m.get("mask_node")
    mnode = nt.nodes.get(mk) if mk else None
    if mnode is not None and team < 1.0:
        mx = nt.nodes.new("ShaderNodeMath")
        mx.operation = "MAXIMUM"
        if rsock is not None:
            nt.links.new(rsock, mx.inputs[0])
        else:
            mx.inputs[0].default_value = team
        nt.links.new(mnode.outputs[0], mx.inputs[1])
        rsock = mx.outputs[0]
        made.append(mx)
    if rsock is not None:
        nt.links.new(rsock, comb.inputs[0])
    for k, sock in ((1, "Metallic"), (2, "Roughness")):
        if p is None:
            comb.inputs[k].default_value = 0.0 if k == 1 else 0.6
            continue
        inp = p.inputs[sock]
        if inp.links:
            nt.links.new(inp.links[0].from_socket, comb.inputs[k])
        else:
            comb.inputs[k].default_value = inp.default_value
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    return (nt, out, old, made)


def emit_restore(st):
    nt, out, old, made = st
    if old is not None:
        nt.links.new(old, out.inputs["Surface"])
    for n in made:
        nt.nodes.remove(n)


def bake_variant(o, vn, TEX=TEX):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = 4
    sc.render.bake.margin = 6
    imgs = {}
    for k in ("col", "nrm", "emi", "ao"):
        im = bpy.data.images.new(vn + "_" + k, TEX, TEX, alpha=False, float_buffer=(k == "nrm"))
        if k != "col":
            im.colorspace_settings.name = "Non-Color"   # 数据图（法线、AO、alpha / 金属 / 粗糙）按线性存
        imgs[k] = im
    mats = [m for m in o.data.materials if m]
    tnodes = []
    for m in mats:
        nt = m.node_tree
        tn = nt.nodes.new("ShaderNodeTexImage")
        tn.name = "_bake"
        nt.nodes.active = tn
        tn.select = True
        tnodes.append((m, tn))
    # 只烘这一个：别的都不参与渲染
    hidden = []
    for x in bpy.data.objects:
        if x.type == "MESH" and x is not o and not x.hide_render:
            x.hide_render = True
            hidden.append(x)
    for x in bpy.context.selected_objects:
        x.select_set(False)
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    o.data.uv_layers.active = o.data.uv_layers["atlas"]

    def run(kind, img, **kw):
        for m, tn in tnodes:
            tn.image = img
            m.node_tree.nodes.active = tn
        with bpy.context.temp_override(object=o, active_object=o, selected_objects=[o]):
            bpy.ops.object.bake(type=kind, use_clear=True, margin=6, **kw)

    # 金属度 1 的材质漫反射是黑的：烘底色时先把金属度都压成 0
    saved = []
    for m in mats:
        p = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if p is None:
            continue
        inp = p.inputs["Metallic"]
        lk = inp.links[0].from_socket if inp.links else None
        if lk is not None:
            m.node_tree.links.remove(inp.links[0])
        saved.append((m, p, lk, inp.default_value))
        inp.default_value = 0.0
    run("DIFFUSE", imgs["col"], pass_filter={"COLOR"})
    for m, p, lk, dv in saved:
        p.inputs["Metallic"].default_value = dv
        if lk is not None:
            m.node_tree.links.new(lk, p.inputs["Metallic"])
    run("NORMAL", imgs["nrm"], normal_space="TANGENT")
    sc.cycles.samples = 64
    run("AO", imgs["ao"])
    sc.cycles.samples = 4
    sts = [emit_setup(m) for m in mats]
    run("EMIT", imgs["emi"])
    for st in sts:
        emit_restore(st)
    for m, tn in tnodes:
        m.node_tree.nodes.remove(tn)
    for x in hidden:
        x.hide_render = False
    return imgs


def compose(vn, imgs, outdir, TEX=TEX):
    import numpy as np
    W = TEX

    def arr(im):
        a = np.empty(W * W * 4, dtype=np.float32)
        im.pixels.foreach_get(a)
        return a.reshape(W, W, 4)

    col, nrm, emi, ao = arr(imgs["col"]), arr(imgs["nrm"]), arr(imgs["emi"]), arr(imgs["ao"])
    alpha = np.clip(emi[..., 0], 0, 1)
    aof = 0.45 + 0.55 * np.clip(ao[..., 0], 0, 1)     # 夹缝里压暗（不压死）
    rgb = col[..., :3] * aof[..., None]
    team = alpha < 0.995
    # 国色区：RGB 黑，alpha = 1 −（1 − 压暗）× AO
    a2 = np.where(team, 1.0 - (1.0 - alpha) * aof, 1.0)
    rgb = np.where(team[..., None], 0.0, rgb)
    out_col = np.dstack([rgb, a2])
    mr = np.dstack([np.zeros_like(alpha), np.clip(emi[..., 2], 0.05, 1), np.clip(emi[..., 1], 0, 1), np.ones_like(alpha)])
    files = {}
    for k, data, cs in (("col", out_col, "sRGB"), ("nrm", nrm, "Non-Color"), ("mr", mr, "Non-Color")):
        im = bpy.data.images.new(vn + "_" + k + "_out", W, W, alpha=(k == "col"))
        im.colorspace_settings.name = cs
        im.pixels.foreach_set(data.astype(np.float32).ravel())
        path = os.path.join(outdir, "%s_%s.png" % (vn, k))
        im.filepath_raw = path
        im.file_format = "PNG"
        im.save()
        files[k] = path
    return files


def final_material(vn, files):
    m = bpy.data.materials.new("M_" + vn)
    m.use_nodes = True
    nt = m.node_tree
    p = nt.nodes.get("Principled BSDF")
    tc = nt.nodes.new("ShaderNodeTexImage")
    tc.image = bpy.data.images.load(files["col"])
    nt.links.new(tc.outputs["Color"], p.inputs["Base Color"])
    tn = nt.nodes.new("ShaderNodeTexImage")
    tn.image = bpy.data.images.load(files["nrm"])
    tn.image.colorspace_settings.name = "Non-Color"
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], p.inputs["Normal"])
    tm = nt.nodes.new("ShaderNodeTexImage")
    tm.image = bpy.data.images.load(files["mr"])
    tm.image.colorspace_settings.name = "Non-Color"
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(tm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], p.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], p.inputs["Metallic"])
    return m


def atlas_uv(o):
    """图集 UV：原 UV 抄一份，岛按 3D 面积统一密度，头和脸的岛放大 2 倍（脸要看得清），再排满一张图。"""
    me = o.data
    if "atlas" not in me.uv_layers:
        me.uv_layers.new(name="atlas", do_init=True)
    me.uv_layers.active = me.uv_layers["atlas"]
    bpy.context.view_layer.objects.active = o
    for x in bpy.context.selected_objects:
        x.select_set(False)
    o.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.average_islands_scale()
    bpy.ops.object.mode_set(mode="OBJECT")
    # 头上的面（Head 权重大）UV 放大
    gi = o.vertex_groups["Head"].index if "Head" in o.vertex_groups else None
    if gi is not None:
        headv = set()
        for v in me.vertices:
            for g in v.groups:
                if g.group == gi and g.weight > 0.5:
                    headv.add(v.index)
        uv = me.uv_layers["atlas"].data
        # 按面放大：以面所在岛的中心——简化成每个面绕 UV 原点放大，再交给 pack 重新排（pack 只平移旋转岛，岛内比例保留）
        for p in me.polygons:
            if all(vi in headv for vi in p.vertices):
                for li in p.loop_indices:
                    uv[li].uv = uv[li].uv * 2.0
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")


