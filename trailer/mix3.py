"""混音：配乐分轨 + 音效分轨 → 整条声音。开火、打中、殉爆、黑场四下最响，前面留出余地；打中以后的慢动作里别的都让开"""
from snd import *; import soundfile as sf
BT = 2/3; END = 82*BT; n = int(END*SR); L = lambda p: {k: np.pad(v, ((0, 0), (0, max(0, n-v.shape[1]))))[:, :n] for k, v in np.load(p).items()}; M = L(S+"/aud/score2.npz"); F = L(S+"/aud/sfx.npz")
def auto(pts): p = np.array(pts, float); return db(np.interp(np.arange(n)/SR/BT, p[:, 0], p[:, 1])).astype(np.float32)      # （拍, dB）
def softclip(x, th=.55): a = np.abs(x); return (np.sign(x)*np.where(a < th, a, th+(1-th)*np.tanh((a-th)/(1-th)))).astype(np.float32)
# ---- 配乐：安静那段真的安静下来
mu = {"low": 0, "str": 0, "brs": 0, "prc": 0, "hit": 0, "atm": 0}; m = sum(v*db(mu[k]) for k, v in M.items()); m = comp(shelf(peq(m, 280, -1.5, .8), 7000, 1.5), -16, 2.0, .02, .25)
m = m*db(-17.5-lufs(m))*auto([(0, -6), (2, -7), (9, -7), (20, -4), (30, -0.5), (32.9, -0.5), (33.6, -3), (34.5, -11), (39, -10), (43.4, -3), (43.9, -3), (44, 1), (44.6, -3), (46.6, -3), (47, 0), (52.9, 1), (53.9, -1), (54, 0), (54.4, -6), (56.6, -5), (57, 0), (60, 1), (69, 2.5), (73, 2.5), (82, 1)])
# ---- 音效：每一路先摆到合适的响度，爆炸软削掉尖
g = dict(fac=-25, amb=-30, veh=-24.5, fly=-21.5); f = {}
for k, t in g.items(): x = F[k]; f[k] = softclip(x*db(t-lufs(x))*1.0, .5)
for k, d in (("gun", 3.0), ("hit", 3.5)): x = F[k]; x = x/np.percentile(np.abs(x[:, np.abs(x).max(0) > .02]), 99.7); f[k] = softclip(comp(x*db(d), -10, 2.2, .001, .12), .6)*.80
f["fac"] = f["fac"]*auto([(0, 1), (9, 0), (33, 2), (82, 0)]); f["hit"] = f["hit"]*auto([(0, -9), (32.6, -9), (32.9, -3), (33.8, -3), (34, 0), (53.9, 0), (54, 0), (54.5, -3.5), (56.4, -2.0), (57, 0), (60, -2), (73, 0), (82, 0)]); f["gun"] = f["gun"]*auto([(0, 0), (44.4, 0), (45, -3), (57, -6.5), (73, -5.5)]); f["amb"] = f["amb"]*auto([(0, 0), (33, 4), (43, 6), (44, 0)]); f["veh"] = f["veh"]*auto([(0, 0), (34, 3), (44, 0), (60, 1), (72.9, 0)])
s = sum(f.values()); duck = comp(m, -13, 2.2, .004, .22, key=softclip(f["gun"]+f["hit"])); y = duck*db(1.0)+s; y = comp(y, -9, 1.8, .004, .18)
l = lufs(y); y = y*db(-14.5-l); y = limit(softclip(y*db(1.0), .82), -1.0); y = fade(y, .01, .6); print("整条", round(lufs(y), 1), "LUFS 峰", round(20*math.log10(np.abs(y).max()), 1)); sf.write(S+"/aud/mix.wav", y.T, SR, subtype="PCM_24"); q = int(BT*2*SR); e = lambda x: [round(20*math.log10(np.sqrt((x[:, a:a+q]**2).mean())+1e-9)) for a in range(0, n-q, q)]; print("整条 ", e(y)); print("配乐 ", e(duck)); print("音效 ", e(s))
