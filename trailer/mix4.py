"""混音：配乐分轨 + 音效分轨 → 整条声音。开火、打中、殉爆、黑场四下最响，前面留出余地；打中以后的慢动作里别的都让开"""
from snd import *; import soundfile as sf
BT = 2/3; END = 90*BT; n = int(END*SR); L = lambda p: {k: np.pad(v, ((0, 0), (0, max(0, n-v.shape[1]))))[:, :n] for k, v in np.load(p).items()}; M = L(S+"/aud/score3.npz"); F = L(S+"/aud/sfx3.npz")
def auto(pts): p = np.array(pts, float); return db(np.interp(np.arange(n)/SR/BT, p[:, 0], p[:, 1])).astype(np.float32)      # （拍, dB）
def softclip(x, th=.55): a = np.abs(x); return (np.sign(x)*np.where(a < th, a, th+(1-th)*np.tanh((a-th)/(1-th)))).astype(np.float32)
# ---- 配乐：安静那段真的安静下来
mu = {"low": 0, "str": 0, "brs": 0, "prc": 0, "hit": 0, "atm": 0}; m = sum(v*db(mu[k]) for k, v in M.items()); m = comp(shelf(peq(m, 280, -1.5, .8), 7000, 1.5), -16, 2.0, .02, .25)
m = m*db(-17.5-lufs(m))*auto([(0, -6), (2, -7), (6, -7), (7, -3), (10, -5), (13, -8), (24, -5), (34, -1.5), (36, 0), (40.9, -.5), (41.6, -3), (42.5, -11), (47, -10), (51.4, -3), (51.9, -3), (52, 1), (52.6, -3), (54.6, -3), (55, 0), (60.9, 1), (61.9, -1), (62, 0), (62.4, -6), (64.6, -5), (65, 0), (68, 1), (77, 2.5), (81, 2.5), (90, 1)])
# ---- 音效：每一路先摆到合适的响度，爆炸软削掉尖
g = dict(fac=-19.5, amb=-30, veh=-24.5, fly=-21.5); f = {}
for k, t in g.items(): x = F[k]; f[k] = softclip(x*db(t-lufs(x))*1.0, .5)
for k, d in (("gun", 3.0), ("hit", 3.5)): x = F[k]; x = x/np.percentile(np.abs(x[:, np.abs(x).max(0) > .02]), 99.7); f[k] = softclip(comp(x*db(d), -10, 2.2, .001, .12), .6)*.80
f["fac"] = f["fac"]*auto([(0, 0), (9, 0), (13, 3), (30, 3), (41, 3), (90, 0)]); f["hit"] = f["hit"]*auto([(0, -9), (6.8, -9), (6.95, -2), (10, -2.5), (11, -2.5), (40.6, -3), (40.9, -3), (41.8, -3), (42, 0), (62, 0), (62.5, -3.5), (64.4, -2.0), (65, 0), (68, -2), (81, 0), (90, 0)]); f["gun"] = f["gun"]*auto([(0, 0), (52.4, 0), (53, -3), (65, -6.5), (81, -5.5)]); f["amb"] = f["amb"]*auto([(0, 0), (41, 4), (51, 6), (52, 0)]); f["veh"] = f["veh"]*auto([(0, 0), (42, 3), (52, 0), (68, 1), (80.9, 0)])
s = sum(f.values()); duck = comp(m, -13, 2.2, .004, .22, key=softclip(f["gun"]+f["hit"])); y = duck*db(1.0)+s; y = comp(y, -9, 1.8, .004, .18)
l = lufs(y); y = y*db(-14.5-l); y = limit(softclip(y*db(1.0), .82), -1.0); y = fade(y, .01, .6); print("整条", round(lufs(y), 1), "LUFS 峰", round(20*math.log10(np.abs(y).max()), 1)); sf.write(S+"/aud/mix.wav", y.T, SR, subtype="PCM_24"); q = int(BT*2*SR); e = lambda x: [round(20*math.log10(np.sqrt((x[:, a:a+q]**2).mean())+1e-9)) for a in range(0, n-q, q)]; print("整条 ", e(y)); print("配乐 ", e(duck)); print("音效 ", e(s))
