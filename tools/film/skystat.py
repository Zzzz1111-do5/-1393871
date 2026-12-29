"""天空图的统计：太阳方位、平均色、贴着地平线一圈的颜色（合成时算雾用）。FILM=… python skystat.py 名字…"""
import cv2, json, numpy as np, os, sys, math
F = os.environ["FILM"]; P = F+"/assets/sky.json"; J = json.load(open(P)) if os.path.exists(P) else {}
def stat(n, lo=0.4, hi=3.5, N=180, clip=14.0):
    a = cv2.imread(f"{F}/assets/ph/hdri/{n}.hdr", cv2.IMREAD_ANYDEPTH | cv2.IMREAD_COLOR)[..., ::-1]; a = cv2.resize(a, (1024, 512), interpolation=cv2.INTER_AREA); l = cv2.GaussianBlur(a.mean(-1), (0, 0), 1.5); y, x = np.unravel_index(np.argmax(l[:270]), (270, 1024)); el = 90-(y+0.5)/512*180; th = (0.5-(x+0.5)/1024)*2*math.pi; b = np.minimum(a, clip); e = np.radians(90-(np.arange(512)+0.5)/512*180); w = np.cos(e)[:256]; avg = (b[:256].mean(1)*w[:, None]).sum(0)/w.sum(); irr = (b[:256].mean(1)*(w*np.sin(e[:256]))[:, None]).sum(0)*math.pi/512*2*math.pi; r0, r1 = int((90-hi)/180*512), int((90-lo)/180*512)+1; h = b[r0:r1].mean(0); h = cv2.GaussianBlur(np.concatenate([h, h, h])[None], (0, 0), 14)[0][1024:2048]; hz = h.reshape(1024, 3)[(np.arange(N)+0.5).astype(int)*1024//N]; return dict(el=float(el), th=float(th), avg=avg.tolist(), irr=irr.tolist(), hz=hz.tolist())
if __name__ == "__main__":
    for n in sys.argv[1:]:
        q = stat(n)
        if n in J: o = J[n]; print("旧", n, o["el"], o["th"], np.round(o["avg"], 3), np.round(o["irr"], 3), len(o["hz"]), np.round(o["hz"][::45], 3).tolist())
        print("新", n, q["el"], q["th"], np.round(q["avg"], 3), np.round(q["irr"], 3), len(q["hz"]), np.round(q["hz"][::45], 3).tolist())
        if n not in J: J[n] = q
    json.dump(J, open(P, "w"))
