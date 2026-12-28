"""重录：开炮口令、女飞行员最后一句、几句要更快的"""
import torch, soundfile as sf, os, time
torch.set_num_threads(int(os.environ.get("TH","3")))
from qwen_tts import Qwen3TTSModel
m=Qwen3TTSModel.from_pretrained("models/qwen_cv",device_map="cpu",dtype=torch.float32)
try: d=m.model.config.talker_config.spk_is_dialect; [d.__setitem__(k,False) for k in list(d)]
except Exception as e: print("dialect patch",e)
C="uncle_fu"; G="dylan"; E2="eric"; P="vivian"
L=[
("cz07",C,"放！","坦克车长大声吼出开炮口令“放”，爆发力强，声音拉开，短促。",4),
("cz07k",C,"开炮！","坦克车长大声吼出开炮口令，爆发力强，非常短促、果断。",4),
("ly02",P,"山鹰，抬头。","女战斗机飞行员，无线电通话，冷静、干脆、自信，语速快，不拖音。",5),
("cz06",C,"十一点，坦克，穿甲弹！","坦克车长在激烈战斗中飞快地下达射击口令，语速非常快，一口气说完，声音大、坚定。",3),
("eh01",E2,"洞两履带断了！动不了了！","坦克车长在激烈战斗中通过无线电大声呼喊，语速很快，焦急、喘着气。",3),
("pz05",G,"没人回话。","年轻炮长，绝望、低声，短短地说一句。",3),
("pz04",G,"车长，撤不撤？","年轻炮长，战斗中着急地大声问，紧张。",3),
]
os.makedirs("vo",exist_ok=True)
for i,(k,s,t,ins,n) in enumerate(L):
    for tk in range(1,n+1):
        f=f"vo/{k}_r{tk}.wav"
        if os.path.exists(f): continue
        torch.manual_seed(777*tk+i*31+5); t0=time.time(); w,sr=m.generate_custom_voice(text=t,speaker=s,language="Chinese",instruct=ins); sf.write(f,w[0],sr); print(k,tk,round(len(w[0])/sr,2),"s, took",round(time.time()-t0,1),flush=True)
print("ALLDONE")
