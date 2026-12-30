"""片尾：黑场里五个钢字，和开头流水线上同一种钢，一道光慢慢扫过去。只有片名，没有别的字。  python titlecard.py test 输出.jpg 秒… | r"""
import sys; A_ = sys.argv[:]; sys.argv = ["x"]; from line import *; from mats import NT; sys.argv = A_
DT_ = 9*BT; NT_ = int(round(DT_*24))
class Card:
    def __init__(s):
        f = bpy.data.fonts.load(S_+"/f/assets/font/sans900.ttf"); st = mat("steelt", (0.50, 0.49, 0.48), 0.27, 1.0, tile=3.0, wear=.9); s.L = []; W_ = 1.16
        for i, ch in enumerate("全面大战场"):
            c = bpy.data.curves.new("t", "FONT"); c.font = f; c.body = ch; c.align_x = "CENTER"; c.align_y = "CENTER"; c.size = 1.0; c.extrude = .085; c.bevel_depth = .011; c.bevel_resolution = 2; c.resolution_u = 16; o = bpy.data.objects.new("t", c); o.location = ((i-2)*W_, 0, 0); o.rotation_euler = (math.pi/2, 0, 0); c.materials.append(st); bpy.context.scene.collection.objects.link(o); s.L.append(o)
        s.a = area("a", (0, 0, 3), (0, 0, 0), .10, 60, BL, 5.0); s.b = area("b", (0, 0, 3), (0, 0, 0), .16, 60, AM, .9); s.c = area("c", (0, 2.6, 2.4), (0, 0, 0), .3, 26, BL, 6.0); s.cam = cam((0, -9, 0), (0, 0, 0), 50, 5.6, 9.0)
    def pose(s, t):
        k = t/DT_; s.cam.location = (0, -12.4+.9*k, .12); s.cam.rotation_quaternion = (Vector(s.cam.location)-Vector((0, 0, 0))).to_track_quat("Z", "Y"); s.cam.data.dof.focus_distance = 12.3-.9*k; x = -5.6+11.2*ss(t, .1, 5.2); e = ss(t, .0, .9)*(1-ss(t, DT_-1.5, DT_-.35))
        s.b.location = (x, -2.0, .55); s.b.rotation_euler = Vector((x*.02, -2.0, .55)).to_track_quat("Z", "Y").to_euler(); s.b.data.energy = 52*e; s.a.location = (-.6*x, -2.4, 1.9); s.a.rotation_euler = Vector((0, -2.4, 1.9)).to_track_quat("Z", "Y").to_euler(); s.a.data.energy = 60*e; s.c.data.energy = 90*e+420*math.exp(-(t/.16)**2)
def build_t(w, spp): sc = reset(w, int(round(w*0.41875/2))*2, spp, 4, 0.02); return sc, Card()
if __name__ == "__main__":
    import cv2
    if sys.argv[1] == "test":
        sc, s = build_t(640, 12); im = []
        for a in sys.argv[3:]: s.pose(float(a)); p = f"{S_}/test/ti.exr"; shoot(sc, p); q = (aces(rexr(p)["C"])[..., ::-1]**(1/2.2)*255).astype(np.uint8).copy(); cv2.putText(q, a, (6, 18), 0, .5, (255, 255, 255), 1, cv2.LINE_AA); im.append(q)
        while len(im) % 2: im.append(np.zeros_like(im[0]))
        cv2.imwrite(sys.argv[2], np.vstack([np.hstack(im[i:i+2]) for i in range(0, len(im), 2)]), [1, 92])
    else:
        A2 = dict(q.split("=") for q in sys.argv[2:]); st_ = int(A2.get("step", 3)); d = f"{S_}/take/{A2.get('out', 't')}"; os.makedirs(d, exist_ok=True); sc, s = build_t(int(A2.get("w", 1536)), int(A2.get("spp", 14)))
        for i in [i for i in range(NT_) if i % st_ == 0 or i == NT_-1 or i < 8]:
            p = f"{d}/{i:04d}.exr"
            if os.path.exists(p): continue
            s.pose(i/24); sc.cycles.seed = i; r = sc.render.image_settings; r.file_format = "OPEN_EXR"; r.color_depth = "16"; sc.render.filepath = p+".tmp.exr"; t0 = time.time(); bpy.ops.render.render(write_still=True); os.replace(p+".tmp.exr", p); print("渲 t", i, NT_, round(time.time()-t0, 1), flush=True)
