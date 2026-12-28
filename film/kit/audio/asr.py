import torch,sys,glob,time; torch.set_num_threads(2)
from qwen_asr import Qwen3ASRModel
t=time.time(); m=Qwen3ASRModel.from_pretrained("models/asr",dtype=torch.float32,device_map="cpu",max_inference_batch_size=4,max_new_tokens=64); print("load",round(time.time()-t,1),flush=True)
for f in (sys.argv[1:] or sorted(glob.glob("vo/*.wav"))):
    t=time.time(); r=m.transcribe(audio=f,language="Chinese"); print(f.split("/")[-1][:-4],r[0].text,round(time.time()-t,1),flush=True)
