"""看样子：python look.py 车 输出.png eye=x,y,z at=x,y,z lens=85 w=1920 h=804 spp=48 dust=.. rig=dark"""
import os; os.environ["OPENCV_IO_ENABLE_OPENEXR"]="1"
import bpy, sys, os, math, json, numpy as np, time
from mathutils import Vector, Matrix
S_ = os.environ["S"]
def reset(w, h, spp, bounces=4, thr=0.03):
    bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; r = sc.render; r.engine = "CYCLES"; c = sc.cycles; c.device = "CPU"; c.samples = spp; c.use_adaptive_sampling = True; c.adaptive_threshold = thr; c.use_denoising = True; c.denoiser = "OPENIMAGEDENOISE"; c.denoising_prefilter = "ACCURATE"; c.denoising_input_passes = "RGB_ALBEDO_NORMAL"; c.max_bounces = bounces; c.diffuse_bounces = 2; c.glossy_bounces = 3; c.transmission_bounces = 3; c.transparent_max_bounces = 8; c.caustics_reflective = c.caustics_refractive = False; c.sample_clamp_indirect = 4; c.sample_clamp_direct = 0; c.use_light_tree = True; r.resolution_x, r.resolution_y = w, h; r.resolution_percentage = 100; r.threads_mode = "AUTO"; r.use_persistent_data = True; sc.view_settings.view_transform = "Raw"; return sc
def append(k):
    p = f"{S_}/pf/{k}.blend"
    with bpy.data.libraries.load(p) as (a, b): b.objects = list(a.objects)
    o = {x.name.split(".")[0]: x for x in b.objects}; [bpy.context.scene.collection.objects.link(x) for x in b.objects]; return o, json.load(open(f"{S_}/pf/{k}.json"))
def props(obs, **k):
    for o in obs:
        for a in ("dust", "wet", "snow", "soot"): o[a] = float(k.get(a, 0))
def area(name, loc, at, size, power, col=(1, 1, 1), sy=None):
    l = bpy.data.lights.new(name, "AREA"); l.energy = power; l.color = col; l.shape = "RECTANGLE"; l.size = size; l.size_y = sy or size; o = bpy.data.objects.new(name, l); o.location = loc; o.rotation_euler = (Vector(loc)-Vector(at)).to_track_quat("Z", "Y").to_euler(); bpy.context.scene.collection.objects.link(o); return o
def cam(eye, at, lens, fstop=None, focus=None, roll=0):
    c = bpy.data.cameras.new("cam"); c.lens = lens; c.sensor_width = 36; c.clip_start = 0.01; c.clip_end = 60000; o = bpy.data.objects.new("cam", c); o.location = eye; q = (Vector(eye)-Vector(at)).to_track_quat("Z", "Y"); o.rotation_mode = "QUATERNION"; o.rotation_quaternion = q
    if fstop: c.dof.use_dof = True; c.dof.aperture_fstop = fstop; c.dof.focus_distance = focus or (Vector(eye)-Vector(at)).length; c.dof.aperture_ratio = 1.6
    bpy.context.scene.collection.objects.link(o); bpy.context.scene.camera = o; return o
def world(col, k=1.0):
    w = bpy.data.worlds.new("w"); w.use_nodes = True; bpy.context.scene.world = w; w.node_tree.nodes["Background"].inputs[0].default_value = (*col, 1); w.node_tree.nodes["Background"].inputs[1].default_value = k; return w
def shoot(sc, out):
    sc.render.filepath = out; s = sc.render.image_settings; s.file_format = "OPEN_EXR"; s.color_depth = "16"; t = time.time(); bpy.ops.render.render(write_still=True); print("渲", os.path.basename(out), round(time.time()-t, 1), "秒", flush=True)
def rexr(p):
    import OpenEXR; q = {}
    for part in OpenEXR.File(p).parts:
        for k, c in part.channels.items():
            a = np.nan_to_num(c.pixels.astype(np.float32), posinf=1e4)
            if a.ndim == 3: a = a[..., :3]
            q["C" if ("ombined" in k or k in ("RGB", "RGBA")) else k] = a
    return q
def aces(x): x = np.maximum(x, 0); return np.clip((x*(2.51*x+0.03))/(x*(2.43*x+0.59)+0.14), 0, 1)
def tone(exr, png, ex=1.0):
    import cv2; a = rexr(exr)["C"]*ex; cv2.imwrite(png, (aces(a)[..., ::-1]**(1/2.2)*255).astype(np.uint8))
