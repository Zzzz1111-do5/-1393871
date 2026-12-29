"""微电影那张天 → 游戏里的天空盒六个面（ReplicatedStorage/SkyArt.lua，客户端 Client/BakeArt.lua 现场拼）。
  python tools/models/skyart.py <8K 天空 .hdr> [预览图.jpg]
  · 调色走片子自己的显示曲线（tools/film/comp.py 的 agx + 分离色调），再把游戏里的色调校正（LightLooks.HOGGAR.day 的对比 / 饱和 / 色调）反过来除掉：屏幕上看到的就是片子里的颜色
  · 太阳的方位、高度挪到游戏里那个钟点的太阳上（AZ、EL：DayClock 7.3 点、纬度 −3°）；太阳盘压掉，盘由 Roblox 自己画
  · 六个面怎么朝向（九套公开天空盒 + 开发者论坛 939151 号帖那段截图脚本核过；官方文档那张示意图的上下两面差半圈）：
    Ft 朝 −Z、Lf 朝 +X、Bk 朝 +Z、Rt 朝 −X；Up 的上沿朝 +X、右边朝 −Z；Dn 的上沿朝 −X、右边朝 −Z"""
import sys, os, numpy as np, cv2
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import imgcodec as ic
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
AZ, EL = 27.9, 17.4      # 游戏里太阳：从 +X 往 −Z 转多少度、多高
EX, SAT, POW = 1.42, 1.18, 1.18
CC = dict(c=0.11, s=-0.04, t=(255, 251, 246))
FACES = {"Ft": ((0, 0, -1), (1, 0, 0), (0, 1, 0)), "Lf": ((1, 0, 0), (0, 0, 1), (0, 1, 0)), "Bk": ((0, 0, 1), (-1, 0, 0), (0, 1, 0)), "Rt": ((-1, 0, 0), (0, 0, -1), (0, 1, 0)), "Up": ((0, 1, 0), (0, 0, -1), (1, 0, 0)), "Dn": ((0, -1, 0), (0, 0, -1), (-1, 0, 0))}
_M = np.array([[0.842479062253094, 0.0784335999999992, 0.0792237451477643], [0.0423282422610123, 0.878468636469772, 0.0791661274605434], [0.0423756549057051, 0.0784336, 0.879142973793104]]); _I = np.linalg.inv(_M)
def agx(x, sat, power):
    x = np.maximum(x@_M.T, 1e-10); x = np.clip((np.log2(x)+12.47393)/(4.026069+12.47393), 0, 1); x2 = x*x; x4 = x2*x2; x = 15.5*x4*x2-40.14*x4*x+31.96*x4-6.868*x2*x+0.4298*x2+0.1191*x-0.00232
    x = np.maximum(x, 0)**power; l = (x@np.array([0.2126, 0.7152, 0.0722]))[..., None]; x = l+sat*(x-l); y = np.clip(x@_I.T, 0, 1); l = (y@np.array([.3, .59, .11]))[..., None]; return np.clip(y+.5*((1-l)**2*np.array([-.012, .004, .020])+l*l*np.array([.016, .004, -.018])), 0, 1)
def uncc(y):
    """游戏的 ColorCorrection 反过来（顺序：对比 → 饱和 → 色调）"""
    s = np.clip(y, 0, 1)/(np.array(CC["t"])/255); l = (s@np.array([.2126, .7152, .0722]))[..., None]; s = l+(s-l)/(1+CC["s"]); return np.clip((s-.5)/(1+CC["c"])+.5, 0, 1)
def main():
    a = cv2.imread(sys.argv[1], cv2.IMREAD_ANYDEPTH | cv2.IMREAD_COLOR)[..., ::-1].astype(np.float32); H, W = a.shape[:2]; s = cv2.resize(a, (1024, 512), interpolation=cv2.INTER_AREA); l = cv2.GaussianBlur(s.mean(-1), (0, 0), 1.5); i, j = np.unravel_index(np.argmax(l), l.shape); se, sa = 90-(i+.5)/512*180, (j+.5)/1024*360
    print("原图太阳：高", round(se, 1), "经度", round(sa, 1)); a = np.minimum(a, 6.0)
    # 地平线那一圈抹匀的颜色（往下接着用）
    hz = a[int(H*.484):int(H*.491)].mean(0); k = W//9; w = np.hanning(2*k+1); w /= w.sum(); hz = np.stack([np.convolve(np.r_[hz[-k:, c], hz[:, c], hz[:k, c]], w, "valid") for c in range(3)], -1)
    def shade(D):
        x, y, z = D[..., 0], D[..., 1], D[..., 2]; el = np.degrees(np.arcsin(np.clip(y, -1, 1))); az = np.degrees(np.arctan2(-z, x))      # 从 +X 往 −Z（从上往下看逆时针）
        d = EL-se; e = np.where(el < 0, el, el-d*np.where(el < EL, el/EL, np.clip((62-el)/(62-EL), 0, 1))); lon = (sa-(az-AZ)) % 360      # 等距柱状图从左到右是顺时针
        u = lon/360*W-.5; v = np.clip((90-np.maximum(e, 1.4))/180*H-.5, 0, H-1); c = cv2.remap(np.concatenate([a, a[:, :2]], 1), np.where(u < 0, u+W, u).astype(np.float32), v.astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        g = hz[np.clip((lon/360*W).astype(int), 0, W-1)]; t = np.clip((4.2-e)/2.6, 0, 1)[..., None]; t = t*t*(3-2*t); c = c*(1-t)+g*t; y = agx(np.maximum(c, 0)*EX, SAT, POW)
        dn = np.array([[172, 160, 143.]])/255; q = np.clip(-el/7, 0, 1)[..., None]; q = q*q*(3-2*q); y = y*(1-q)+dn*q; w = np.clip((-el-10)/45, 0, 1)[..., None]; return y*(1-w*.22)
    out, items = {}, {}
    for k, (f, r, u) in FACES.items():
        n = 1024 if k != "Dn" else 128; ssn = 2 if k != "Dn" else 1; t = (np.arange(n*ssn)+.5)/(n*ssn)*2-1; X, Y = np.meshgrid(t, -t); D = np.array(f)[None, None]+X[..., None]*np.array(r)+Y[..., None]*np.array(u); D = D/np.linalg.norm(D, axis=-1, keepdims=True); y = shade(D)
        y = cv2.resize(y.astype(np.float32), (n, n), interpolation=cv2.INTER_AREA) if ssn > 1 else y; im = uncc(y)*255; out[k] = (y, im); items[k] = ic.rgb(im, 90, 88); r2 = ic.unycc(ic.dec(items[k])); print(k, n, "压后", len(ic.pack(items[k]))//1024, "KB 误差", round(float(np.sqrt(((r2-im)**2).mean())), 2))
    ic.lua(ROOT+"/src/ReplicatedStorage/SkyArt.lua", "-- 微电影里那张天（Poly Haven「table_mountain_1_puresky」，CC0）切成的天空盒六个面：tools/models/skyart.py 生成，别手改；格式见 ImgCodec.lua", items)
    if len(sys.argv) > 2:      # 预览：照镜头方向看一圈（中间是太阳），屏幕上的颜色
        cv2.imwrite(sys.argv[2], np.hstack([(out[k][0]*255).astype(np.uint8) for k in ("Lf", "Bk", "Rt", "Ft")])[:560:, :, ::-1][:, ::1], [1, 90]); cv2.imwrite(sys.argv[2].replace(".jpg", "_up.jpg"), (out["Up"][0]*255).astype(np.uint8)[..., ::-1], [1, 90])
main()
