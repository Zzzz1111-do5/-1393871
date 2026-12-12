# 发动机后段模型的预览图：直接渲写出来的 GLB（就是导进 Roblox 的那一份），Cycles
#   blender -b --factory-startup -t 2 --python tools/models/aft_render.py -- <aft.glb> <输出目录> [hot=1] [flash=1] [res=1100x800] [spp=48] [views=rear,rear30,side,close,in]
#   冷车（不写 hot）：烧红的那几块不画，只有带贴图的金属件
#   开加力（hot=1，照游戏里 AirModels.lua 的做法摆一遍，看个大概）：
#     · 烧红的块各按自己的颜色 × 顶点色发光、各按自己的浓淡半透明（元数据 hot）
#     · 火长在稳定器的槽后面（元数据 fire）：每一圈槽一道柔边的火圈、每根径向槽一道火——游戏里是朝镜头的柔边光带，这里用边上淡出去的发光管子代替
#     · 喷口里两盏橙黄的点光源（火光）照亮真的金属件
#   画的：正后方（偏 4°）、斜后方 30°、侧面、凑近往里看、镜头伸进喷口里；前面接一截没有盖的深灰机尾筒子当背景
import math, os, sys
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import aft_engine as AE   # noqa: E402  （只用它的尺寸、fire_layout、每块的颜色；不会重新写文件）

R_S, Z_F = AE.R_S, AE.Z_F


def B(x, y, z):   # 模型坐标（x 右、y 上、z 朝后）→ Blender（x, −z, y）
    return Vector((x, -z, y))


def soft_emit(name, col, strength, blend=0.45):
    """边上淡出去的发光材质（正对着亮、掠着看透明）：当柔边的火用"""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    o = nt.nodes.new('ShaderNodeOutputMaterial')
    em = nt.nodes.new('ShaderNodeEmission')
    tr = nt.nodes.new('ShaderNodeBsdfTransparent')
    mix = nt.nodes.new('ShaderNodeMixShader')
    lw = nt.nodes.new('ShaderNodeLayerWeight')
    lw.inputs['Blend'].default_value = blend
    em.inputs['Color'].default_value = (col[0], col[1], col[2], 1)
    em.inputs['Strength'].default_value = strength
    nt.links.new(lw.outputs['Facing'], mix.inputs['Fac'])
    nt.links.new(em.outputs['Emission'], mix.inputs[1])
    nt.links.new(tr.outputs['BSDF'], mix.inputs[2])
    nt.links.new(mix.outputs['Shader'], o.inputs['Surface'])
    return m


def main(argv):
    src, out = argv[0], argv[1]
    opt = dict(a.split('=', 1) for a in argv[2:] if '=' in a)
    hot = float(opt.get('hot', 0.0))
    rx, ry = (int(v) for v in opt.get('res', '1100x800').split('x'))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src)
    sc = bpy.context.scene
    hotinfo = {m.name: (m.col, m.alpha) for m in AE.build_all() if m.glow}
    ng = 0
    for ob in sc.objects:
        if ob.type != 'MESH':
            continue
        nm = ob.name.split('__')[-1]
        if nm not in hotinfo:
            continue
        ng += 1
        if hot <= 0:
            ob.hide_render = True
            continue
        col, alpha = hotinfo[nm]
        ca = ob.data.color_attributes
        m = bpy.data.materials.new('Hot_' + nm)
        m.use_nodes = True
        nt = m.node_tree
        for n in list(nt.nodes):
            nt.nodes.remove(n)
        o = nt.nodes.new('ShaderNodeOutputMaterial')
        em = nt.nodes.new('ShaderNodeEmission')
        tr = nt.nodes.new('ShaderNodeBsdfTransparent')
        mix = nt.nodes.new('ShaderNodeMixShader')
        vc = nt.nodes.new('ShaderNodeVertexColor')
        vc.layer_name = ca[0].name if len(ca) else 'Col'
        mul = nt.nodes.new('ShaderNodeMixRGB')
        mul.blend_type = 'MULTIPLY'
        mul.inputs['Fac'].default_value = 1.0
        mul.inputs['Color2'].default_value = (col[0] / 255, col[1] / 255, col[2] / 255, 1.0)
        nt.links.new(vc.outputs['Color'], mul.inputs['Color1'])
        nt.links.new(mul.outputs['Color'], em.inputs['Color'])
        em.inputs['Strength'].default_value = 2.2 * hot
        mix.inputs['Fac'].default_value = 1.0 - alpha * min(hot, 1.0)
        nt.links.new(em.outputs['Emission'], mix.inputs[1])
        nt.links.new(tr.outputs['BSDF'], mix.inputs[2])
        nt.links.new(mix.outputs['Shader'], o.inputs['Surface'])
        ob.data.materials.clear()
        ob.data.materials.append(m)
        ob.visible_shadow = False
    print('烧红的块 %d 块（%s）' % (ng, '不画' if hot <= 0 else '开加力 × %g' % hot))
    sc.render.engine = 'CYCLES'
    sc.cycles.device = 'CPU'
    sc.cycles.samples = int(opt.get('spp', 48))
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 6
    sc.cycles.transparent_max_bounces = 24
    sc.render.resolution_x, sc.render.resolution_y = rx, ry
    w = bpy.data.worlds.new('w')
    sc.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes['Background']
    bg.inputs[0].default_value = (0.46, 0.56, 0.70, 1)
    bg.inputs[1].default_value = 0.9 if hot <= 0 else 0.5   # 开加力的图天暗一点（傍晚）：亮的地方才显得出来
    sun = bpy.data.lights.new('sun', 'SUN')
    sun.energy = 3.2 if hot <= 0 else 1.4
    sun.angle = math.radians(3)
    so = bpy.data.objects.new('sun', sun)
    sc.collection.objects.link(so)
    # 机尾筒子（没有盖）：模型坐标 z 从外罩前沿往前 9 格、半径比外罩大一点
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=R_S * 1.04, depth=9.0, end_fill_type='NOTHING',
                                        location=(0, -(Z_F - 4.5), 0), rotation=(math.radians(90), 0, 0))
    tail = bpy.context.active_object
    tail.name = 'TailStandIn'
    tm = bpy.data.materials.new('Tail')
    tm.use_nodes = True
    b = tm.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (0.20, 0.22, 0.25, 1)
    b.inputs['Roughness'].default_value = 0.55
    b.inputs['Metallic'].default_value = 0.3
    tail.data.materials.append(tm)
    for p in tail.data.polygons:
        p.use_smooth = True
    if hot > 0:
        # 火光：稳定器后面一盏、喉道一盏（橙黄），不投影子（火是一团，不是一个点）
        for (z, e, col, rad) in ((AE.Z_FH + 0.9, 140.0 * hot, (1.0, 0.60, 0.24), 0.5), (0.5, 90.0 * hot, (1.0, 0.52, 0.2), 0.7)):
            L = bpy.data.lights.new('fire', 'POINT')
            L.energy, L.color, L.shadow_soft_size = e, col, rad
            L.cycles.cast_shadow = False
            lo = bpy.data.objects.new('fire', L)
            lo.location = B(0, 0, z)
            sc.collection.objects.link(lo)
        # 火长在槽后面：每一圈一道火圈、每根径向槽一道火（往后拖，越往后越淡——用三层越来越淡、越来越粗的管子叠）
        F = AE.fire_layout()
        LEN = 1.5
        layers = [(0.10, 1.0, 1.00, (1.0, 0.86, 0.56)), (0.55, 1.25, 0.55, (1.0, 0.66, 0.30)), (1.05, 1.5, 0.28, (1.0, 0.50, 0.20))]
        mats = [soft_emit('Fire%d' % i, c, 5.0 * hot * k) for i, (dz, wk, k, c) in enumerate(layers)]
        for i, (dz, wk, k, c) in enumerate(layers):
            for r in F['rings']:
                bpy.ops.mesh.primitive_torus_add(major_radius=r['r'], minor_radius=r['w'] * 0.8 * wk, major_segments=64, minor_segments=10,
                                                 location=B(0, 0, -r['z'] + dz * LEN * 0.6), rotation=(math.radians(90), 0, 0))
                o = bpy.context.active_object
                o.scale = (1.0, 1.0, 2.2)     # 顺着气流拉长（转了 90°：物体自己的 z 就是气流方向）
                o.data.materials.append(mats[i])
                o.visible_shadow = False
            for bar in F['bars']:
                a, b_ = Vector(bar['a']), Vector(bar['b'])
                mid = (a + b_) / 2 + Vector((0, 0, dz * LEN * 0.6))
                d = b_ - a
                bpy.ops.mesh.primitive_cylinder_add(vertices=10, radius=bar['w'] * 0.75 * wk, depth=d.length, location=B(mid.x, mid.y, mid.z))
                o = bpy.context.active_object
                dv = B(d.x, d.y, d.z).normalized()
                o.rotation_euler = dv.to_track_quat('Z', 'Y').to_euler()
                o.data.materials.append(mats[i])
                o.visible_shadow = False
    cam = bpy.data.cameras.new('cam')
    co = bpy.data.objects.new('cam', cam)
    sc.collection.objects.link(co)
    sc.camera = co

    flash = float(opt.get('flash', 0))   # 闪光灯（跟着镜头的一盏灯）：冷车往喷口里看太黑，照亮了才看得清小件
    fo = None
    if flash > 0:
        fl = bpy.data.lights.new('flash', 'POINT')
        fl.shadow_soft_size = 0.25
        fo = bpy.data.objects.new('flash', fl)
        sc.collection.objects.link(fo)

    def shot(name, eye, look, lens, sun_dir):
        cam.lens = lens
        co.location = B(*eye)
        if fo:
            fo.location = B(eye[0] + 0.25, eye[1] + 0.2, eye[2])
            dist = (Vector(eye) - Vector(look)).length
            fo.data.energy = 260.0 * flash * dist * dist / 16.0
        d = B(*look) - co.location
        co.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
        sd = -B(*sun_dir).normalized()   # 光从 sun_dir 那边照过来
        so.rotation_euler = sd.to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = '%s/%s%s.png' % (out, name, '_hot' if hot > 0 else ('_flash' if flash > 0 else ''))
        bpy.ops.render.render(write_still=True)
        print('渲了 ' + sc.render.filepath)

    zc = 1.4   # 喷口中段
    views = {
        'rear': ((1.3, 0.9, 19.0), (0, 0, zc), 85, (0.35, 0.8, 1.0)),
        'rear30': ((10.0, 3.2, 16.0), (0, 0, zc), 85, (0.6, 0.8, 0.7)),
        'side': ((20.0, 2.0, 1.0), (0, 0, 0.6), 85, (0.8, 0.9, 0.5)),
        'close': ((0.9, 0.55, 7.2), (0, 0, -1.2), 40, (0.25, 0.6, 1.0)),
        'in': ((0.35, 0.25, 2.6), (0, 0, -2.2), 24, (0.15, 0.4, 1.0)),     # 镜头伸到喷口里：看稳定器、尾锥、涡轮
    }
    for nm in opt.get('views', 'rear,rear30,side,close').split(','):
        v = views.get(nm)
        if v:
            shot(nm, *v)


if __name__ == '__main__':
    main(sys.argv[sys.argv.index('--') + 1:])
