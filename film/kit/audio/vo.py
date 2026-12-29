"""配音：车长=uncle_fu，炮长=dylan（普通话），二号车=eric（普通话），飞行员=vivian。每句两遍，后面用识别挑。"""
import torch, soundfile as sf, os, time, sys
torch.set_num_threads(int(os.environ.get("TH","3")))
from qwen_tts import Qwen3TTSModel
m=Qwen3TTSModel.from_pretrained("models/qwen_cv",device_map="cpu",dtype=torch.float32)
try:
    d=m.model.config.talker_config.spk_is_dialect; print("dialect",d); [d.__setitem__(k,False) for k in list(d)]
except Exception as e: print("dialect patch",e)
C="uncle_fu"; G="dylan"; E2="eric"; P="vivian"
L=[
("cz01",C,"出发前，我数了一遍。三辆车，九个人。","电影旁白，一位三十五岁左右的坦克车长。声音低沉、克制、平静，像在回忆，语速慢，两句之间停顿一下，不要播音腔。"),
("cz03",C,"猎鹰，山鹰洞幺，已过线。","军用无线电通话，干练、平稳、简短，压低声音。"),
("ly01",P,"猎鹰收到。保持联络。","女战斗机飞行员，无线电通话，冷静、干脆、专业，语速略快，声音压低。"),
("pz01",G,"十一点方向，有反光。","年轻的坦克炮长，紧盯着瞄准镜，压低声音，警觉、紧张，有点迟疑。"),
("cz04",C,"停！","突然下令，短促、有力、警觉。"),
("cz05",C,"伏击！倒车！放烟！","坦克车长在战斗中大声吼叫下令，急促、有力、嘶哑，每个词都喊出来。"),
("eh01",E2,"洞两履带断了！动不了了！","坦克车长在激烈战斗中通过无线电大声呼喊，焦急、喘着气、声音嘶哑。"),
("cz06",C,"十一点，坦克，穿甲弹！","坦克车长在战斗中快速下达射击口令，声音大、坚定、急促。"),
("pz02",G,"好！","年轻炮长，瞄准完毕，大声、干脆、紧绷地报告。"),
("cz07",C,"放！","坦克车长大声吼出开炮口令，爆发力强，非常短促。"),
("pz03",G,"六辆，不，八辆。","年轻炮长，看到越来越多的敌坦克，声音发紧，低声，难以置信。"),
("pz04",G,"车长，撤不撤？","年轻炮长，着急、紧张地小声问。"),
("cz08",C,"不撤。洞两还在后面。","坦克车长，沉着、坚决、低声，一字一句，不容置疑。"),
("cz09",C,"猎鹰，猎鹰！请求空中支援！","坦克车长对着无线电大声呼叫，焦急、嘶哑，背景是炮火。"),
("pz05",G,"没人回话。","年轻炮长，绝望、低声、气声，停顿很久才说出来。"),
("ly02",P,"山鹰，抬头。","女战斗机飞行员，无线电通话，非常冷静，带一点自信的笑意，语速慢，低声。"),
("cz10",C,"山鹰，跟我上！","坦克车长大声吼叫，鼓舞士气，热血、有力。"),
("cz11",C,"天黑前，我又数了一遍。","电影旁白，声音低沉、疲惫、平静，语速慢。"),
("cz12",C,"九个人。一个都没少。","电影旁白，声音低沉、疲惫，但带着一点欣慰，语速很慢，两句之间停顿，最后一句轻轻地说。"),
]
os.makedirs("vo",exist_ok=True)
for tk in range(2):
    for i,(k,s,t,ins) in enumerate(L):
        f=f"vo/{k}_{tk}.wav"
        if os.path.exists(f): continue
        torch.manual_seed(1000*tk+i+7); t0=time.time(); w,sr=m.generate_custom_voice(text=t,speaker=s,language="Chinese",instruct=ins); sf.write(f,w[0],sr); print(k,tk,round(len(w[0])/sr,2),"s, took",round(time.time()-t0,1),flush=True)
print("ALLDONE")
