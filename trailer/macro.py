"""暗场大特写：机位不动，灯沿着一条线走——每个灯位单独渲一张，合成时按时间混（光是可以相加的），一镜只要渲十来张。
python macro.py test 镜头…     灯位都亮着的小样
python macro.py r 镜头…        正片：$S/mac/<镜头>/L00.exr … K.exr（补光）"""
import sys; from look import *
AM, BL, WH = (1.0, 0.56, 0.26), (0.46, 0.68, 1.0), (1.0, 0.86, 0.70)
def line(a, b, n): a, b = np.array(a, float), np.array(b, float); return [tuple(a+(b-a)*i/(n-1)) for i in range(n)]
# 车、机位、看哪、焦距、光圈、对焦点、灯（起点→终点，几个位置，对着哪，尺寸，功率，颜色，窄边）、补光
SH = {
 "arat": dict(k="m1a2dc", eye=(-3.25, 3.55, 1.45), at=(-1.75, 0.75, 1.02), lens=62, f=2.0, foc=(-1.95, 1.05, 1.0), L=dict(a=(-9.5, -7.5, 3.6), b=(-4.6, 5.5, 3.4), n=10, at=(-1.9, 0.6, 1.0), size=0.9, p=1500, c=AM, sy=1.6), K=[((-2, 9, 3.2), (-1.8, 1, 1.0), 1.0, 26, BL)]),
 "t90": dict(k="t90m", eye=(-2.35, 4.5, 1.92), at=(-0.35, 0.7, 1.98), lens=60, f=2.0, foc=(-0.75, 1.35, 1.95), L=dict(a=(-6.5, -6.0, 4.6), b=(3.5, -5.0, 5.2), n=10, at=(-0.4, 0.5, 1.9), size=1.0, p=1700, c=AM, sy=1.4), K=[((3.5, 8, 3.0), (0, 1, 1.9), 1.0, 30, BL)]),
 "barrel": dict(k="ztz99a2", eye=(1.05, 1.95, 2.12), at=(0.0, 6.6, 1.80), lens=48, f=2.2, foc=(0.05, 4.3, 1.86), L=dict(a=(-3.2, 1.0, 2.7), b=(-3.0, 8.2, 2.7), n=10, at=None, size=0.5, p=420, c=AM, sy=1.4), K=[((4, 7, 4.0), (0, 4, 1.8), 1.2, 30, BL)]),
 "leo": dict(k="leo2a7v", eye=(2.35, 5.1, 2.62), at=(0.42, 1.35, 2.02), lens=66, f=2.0, foc=(0.75, 2.2, 2.0), L=dict(a=(6.5, 6.5, 5.0), b=(6.5, -6.0, 5.0), n=10, at=(0.6, 1.4, 2.0), size=0.9, p=1300, c=BL, sy=1.6), K=[((-7, -4, 4.0), (0, 1, 2.0), 1.6, 260, AM)]),
 "track": dict(k="t90m", eye=(-2.75, 3.85, 0.42), at=(-1.45, 1.35, 0.52), lens=45, f=2.0, foc=(-1.6, 2.2, 0.5), L=dict(a=(-7.0, -4.5, 1.7), b=(-5.0, 7.5, 1.7), n=10, at=(-1.5, 1.6, 0.5), size=0.8, p=900, c=AM, sy=1.2), K=[((2, 8, 1.0), (-1, 2, 0.5), 1.0, 22, BL)]),
 "n99": dict(k="ztz99a2", eye=(2.75, 8.6, 2.0), at=(-0.15, 3.4, 1.82), lens=85, f=2.0, foc=(0.1, 4.6, 1.85), L=dict(a=(-7.5, -4.0, 4.6), b=(-6.0, 8.5, 4.0), n=10, at=(0, 3.0, 1.8), size=0.9, p=1500, c=AM, sy=1.6), K=[((6, -5, 5.0), (0, 2, 1.9), 1.0, 520, BL)]),
 "bore": dict(k="ztz99a2", eye=(0.34, 7.85, 1.93), at=(0.0, 6.9, 1.825), lens=70, f=2.4, foc=(0.0, 7.04, 1.83), L=dict(a=(-1.6, 7.3, 3.0), b=(1.8, 7.5, 2.6), n=8, at=(0, 7.0, 1.82), size=0.3, p=42, c=AM, sy=0.5), K=[((1.5, 3.0, 3.6), (0, 6, 1.8), 0.6, 60, BL)]),
}
def setup(n, w, spp):
    s = SH[n]; sc = reset(w, int(round(w*0.41875/2))*2, spp, 2 if spp == 14 else 4, 0.02); o, j = append(s["k"]); props(o.values(), dust=0.28); world((0.0022, 0.0028, 0.0045), 1.0); l = s["L"]; g = []
    for p in line(l["a"], l["b"], l["n"]): at = l["at"] or (0, p[1], 1.85); d = np.linalg.norm(np.array(p)-np.array(at)); g.append(area("L", p, at, l["size"], l["p"], l["c"], l["sy"]))
    k = [area("K", p, a, sz, pw, c) for p, a, sz, pw, c in s["K"]]; cam(s["eye"], s["at"], s["lens"], s["f"], (Vector(s["eye"])-Vector(s["foc"])).length); return sc, g, k
if __name__ == "__main__":
    m = sys.argv[1]
    for n in sys.argv[2:]:
        if m == "test":
            sc, g, k = setup(n, 640, 10); [setattr(x.data, "energy", x.data.energy*2.2/len(g)) for x in g]; shoot(sc, f"{S_}/test/m_{n}.exr"); tone(f"{S_}/test/m_{n}.exr", f"{S_}/test/m_{n}.png")
        else:
            d = f"{S_}/mac/{n}"; os.makedirs(d, exist_ok=True); sc, g, k = setup(n, 1536, 14); vl = sc.view_layers[0]; vl.use_pass_z = True; sc.render.image_settings.media_type = "MULTI_LAYER_IMAGE"
            for i in range(-1, len(g)):
                p = f"{d}/{'K' if i < 0 else 'L%02d' % i}.exr"
                if os.path.exists(p): continue
                for q, x in enumerate(g): x.hide_render = q != i
                for x in k: x.hide_render = i >= 0
                bpy.context.scene.world.node_tree.nodes["Background"].inputs[1].default_value = 1.0 if i < 0 else 0.0; sc.render.filepath = p+".tmp.exr"; t = time.time(); bpy.ops.render.render(write_still=True); os.replace(p+".tmp.exr", p); print("渲", n, i, round(time.time()-t), "秒", flush=True)
