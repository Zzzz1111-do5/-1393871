"""混音：配乐分轨 + 音效分轨 → 整条声音。开火、打中、殉爆、黑场四下最响，前面留出余地；打中以后的慢动作里别的都让开"""
from snd import *; import soundfile as sf
BT = 2/3; END = 102*BT; n = int(END*SR); L = lambda p: {k: np.pad(v, ((0, 0), (0, max(0, n-v.shape[1]))))[:, :n] for k, v in np.load(p).items()}; M = L(S+"/aud/score4.npz"); F = L(S+"/aud/sfx4.npz")
def auto(pts): p = np.array(pts, float); return db(np.interp(np.arange(n)/SR/BT, p[:, 0], p[:, 1])).astype(np.float32)      # （拍, dB）
def softclip(x, th=.55): a = np.abs(x); return (np.sign(x)*np.where(a < th, a, th+(1-th)*np.tanh((a-th)/(1-th)))).astype(np.float32)
# ---- 配乐：安静那段真的安静下来
mu = {"low": 0, "str": 0, "brs": 0, "prc": 0, "hit": 0, "atm": 0}; m = sum(v*db(mu[k]) for k, v in M.items()); m = comp(shelf(peq(m, 280, -1.5, .8), 7000, 1.5), -16, 2.0, .02, .25)
m = m*db(-17.5-lufs(m))*auto([(0, -6), (2, -7), (6, -7), (7, -3), (10, -5), (13, -8), (24, -5), (34, -2), (36, -7), (44.9, -7.5), (45.2, -5), (47.7, -3), (47.9, -3), (48.6, -4), (49.5, -10), (53, -8), (58.4, -2.5), (58.9, -2.5), (59, 1), (59.6, -3), (61.6, -3), (62, 0), (67.9, 1), (68.9, -1), (69, 0), (69.4, -7), (72.6, -5), (73, 0), (76, -2), (80.7, -.5), (81, 0), (81.9, -6), (82.1, 1), (89, 2.5), (93, 2.5), (102, 1)])
# ---- 音效：每一路先摆到合适的响度，爆炸软削掉尖
g = dict(fac=-19.5, amb=-30, veh=-24.5, fly=-21.5); f = {}
for k, t in g.items(): x = F[k]; f[k] = softclip(x*db(t-lufs(x))*1.0, .5)
for k, d in (("gun", 3.0), ("hit", 3.5)): x = F[k]; x = x/np.percentile(np.abs(x[:, np.abs(x).max(0) > .02]), 99.7); f[k] = softclip(comp(x*db(d), -10, 2.2, .001, .12), .6)*.80
f["fac"] = f["fac"]*auto([(0, 0), (9, 0), (13, 3), (30, 3), (34, 4.5), (48, 4.5), (102, 0)]); f["hit"] = f["hit"]*auto([(0, -9), (6.8, -9), (6.95, -2), (10, -2.5), (11, -2.5), (34, -2.5), (36, 4), (45, 4), (47.6, -2.5), (47.9, -3), (48.8, -3), (49, 0), (69, 0), (69.5, -3.5), (72.4, -1.5), (73, 0), (76, -2), (80.8, -2), (81, 0), (84, -2.5), (93, 0), (102, 0)]); f["gun"] = f["gun"]*auto([(0, 0), (59.4, 0), (60, -3), (73, -6.5), (93, -5.5)]); f["amb"] = f["amb"]*auto([(0, 0), (48, 4), (58, 6), (59, 0)]); f["veh"] = f["veh"]*auto([(0, 0), (49, 7), (52, 8), (58.9, 7), (59, 0), (81, 1), (92.9, 0)])
s = sum(f.values()); duck = comp(m, -13, 2.2, .004, .22, key=softclip(f["gun"]+f["hit"])); y = duck*db(1.0)+s; y = comp(y, -9, 1.8, .004, .18); y = y*auto([(0, 0)]+[q for b, d, w in ((59, -15, .26), (69, -8, .20), (73, -14, .28), (81, -14, .28), (93, -9, .20)) for q in ((b-w-.10, 0), (b-w, d), (b-.030, d), (b-.018, 0))]+[(102, 0)])      # 四下大的之前先收声一瞬，砸下来才有分量
l = lufs(y); y = y*db(-14.5-l); y = limit(softclip(y*db(1.0), .82), -1.0); y = fade(y, .01, .6); print("整条", round(lufs(y), 1), "LUFS 峰", round(20*math.log10(np.abs(y).max()), 1)); sf.write(S+"/aud/mix.wav", y.T, SR, subtype="PCM_24"); q = int(BT*2*SR); e = lambda x: [round(20*math.log10(np.sqrt((x[:, a:a+q]**2).mean())+1e-9)) for a in range(0, n-q, q)]; print("整条 ", e(y)); print("配乐 ", e(duck)); print("音效 ", e(s))
