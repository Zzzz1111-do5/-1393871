"""第二批微观特写：每个镜头定一个零件、一种气候（浮沙 / 湿 / 雪），灯沿线走七个位置。
python mac2.py test 镜头…（小样，灯全亮一半）    python mac2.py r 镜头…（$S/mac/<镜头>/）"""
import sys; from look import *; from macro import line, AM, BL, WH
PT = json.load(open(S_+"/pf/parts.json"))
def part(car, kit, i=0, g=None): L = [q for q in PT[car] if q["k"] == kit and (g is None or q["g"] == g)]; return np.array(L[i]["p"]), np.array(L[i]["n"])
G = {
 # 名字: 车, 零件或坐标, 机位相对零件（米）, 焦距, 气候, 灯起点→终点（相对）, 灯色, 功率, 补光
 "cable": dict(car="ztz99a2", at=("cableeye", 0), eye=(0.55, 0.75, 0.42), lens=58, env=dict(dust=.75), a=(-1.6, -0.6, 0.9), b=(1.4, 0.9, 1.0), c=AM, p=70, k=((1.0, -1.4, .8), BL, 16)),
 "shackle": dict(car="m1a2dc", at=("shackle", 0), eye=(-0.42, 0.75, 0.22), lens=60, env=dict(dust=.85), a=(1.5, 0.5, 0.9), b=(-1.4, 1.0, 1.1), c=AM, p=60, k=((-1.2, -.2, .9), BL, 14)),
 "lamp": dict(car="t90m", at=("headlight", 0), eye=(-0.40, 0.85, 0.24), lens=62, env=dict(snow=.85, dust=.05), a=(-1.7, 0.4, 0.9), b=(1.5, 0.9, 1.1), c=BL, p=75, k=((1.1, -1.1, .9), AM, 26)),
 "peri": dict(car="ztz99a2", at=("periscope", 0), eye=(0.45, 0.80, 0.30), lens=60, env=dict(wet=.9, dust=.05), a=(-1.6, 0.2, 0.9), b=(1.5, 0.8, 1.0), c=BL, p=60, k=((1.2, -1.2, .7), AM, 20)),
 "bolts": dict(car="leo2a7v", at=("liftring", 0), eye=(0.75, 1.0, 0.45), lens=62, env=dict(wet=1.0, dust=0), a=(-2.2, -0.8, 1.3), b=(2.0, -0.4, 1.4), c=BL, p=130, k=((1.4, 1.6, .8), AM, 14)),
 "grill": dict(car="ztz99a2", at=("grillpanel", 0), eye=(0.75, -1.15, 0.62), lens=45, env=dict(dust=.8, soot=.25), a=(-2.0, 0.6, 1.0), b=(2.0, 0.2, 1.1), c=AM, p=150, k=((0.8, 1.6, 1.0), BL, 30)),
 "whip": dict(car="t90m", at=("whip", 0), eye=(-0.75, -0.95, 0.40), lens=60, env=dict(snow=1.0), a=(-2.0, 0.8, 1.0), b=(1.8, 1.0, 1.2), c=BL, p=120, k=((1.2, .9, .6), AM, 24)),
 "tools": dict(car="t80u", at=("cableclamp", 3), eye=(-1.0, 1.1, 0.5), lens=48, env=dict(snow=.9), a=(-2.4, -1.2, 1.2), b=(2.2, 1.2, 1.4), c=BL, p=170, k=((1.6, .5, .9), AM, 40)),
}
def setup(n, w, spp):
    s = G[n]; sc = reset(w, int(round(w*0.41875/2))*2, spp, 3, 0.02); o, j = append(s["car"]); props(o.values(), **s["env"]); world((0.0022, 0.0028, 0.0045), 1.0); P, N = part(s["car"], *s["at"]) if isinstance(s["at"][0], str) else (np.array(s["at"], float), np.array([0, 0, 1.])); L = [area("L", tuple(P+np.array(q)), tuple(P), 0.30, s["p"], s["c"], 0.55) for q in line(s["a"], s["b"], 7)]; q, c, p = s["k"]; K = [area("K", tuple(P+np.array(q)), tuple(P), 0.4, p, c, .4)]; e = P+np.array(s["eye"]); cam(tuple(e), tuple(P+np.array([0, 0, .02])), s["lens"], 2.4, float(np.linalg.norm(e-P))); return sc, L, K
if __name__ == "__main__":
    m = sys.argv[1]
    for n in sys.argv[2:]:
        if m == "test": sc, L, K = setup(n, 480, 8); [setattr(x.data, "energy", x.data.energy*0.9/len(L)*2) for x in L]; p = f"{S_}/test/g_{n}.exr"; shoot(sc, p); tone(p, p[:-3]+"png")
        else:
            d = f"{S_}/mac/{n}"; os.makedirs(d, exist_ok=True); sc, L, K = setup(n, 1536, 14); sc.view_layers[0].use_pass_z = True; sc.render.image_settings.media_type = "MULTI_LAYER_IMAGE"
            for i in range(-1, len(L)):
                p = f"{d}/{'K' if i < 0 else 'L%02d' % i}.exr"
                if os.path.exists(p): continue
                for q, x in enumerate(L): x.hide_render = q != i
                for x in K: x.hide_render = i >= 0
                bpy.context.scene.world.node_tree.nodes["Background"].inputs[1].default_value = 1.0 if i < 0 else 0.0; sc.render.filepath = p+".tmp.exr"; t = time.time(); bpy.ops.render.render(write_still=True); os.replace(p+".tmp.exr", p); print("渲", n, i, round(time.time()-t), "秒", flush=True)
