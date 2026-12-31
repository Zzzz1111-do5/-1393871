"""把爱荷华大学的乐器录音（可任意使用）切成一个音一段：$S/aud/notes/<乐器>_<音高>.npy（48k 双声道）"""
import os,re,glob,numpy as np,soundfile as sf
from scipy.signal import resample_poly
S=os.environ['S']; D=S+'/aud/src/iowa'; O=S+'/aud/notes'; os.makedirs(O,exist_ok=True); SR=48000
N={'C':0,'Db':1,'D':2,'Eb':3,'E':4,'F':5,'Gb':6,'G':7,'Ab':8,'A':9,'Bb':10,'B':11}
def midi(s): m=re.match(r'([A-G]b?)(-?\d)',s); return N[m[1]]+12*(int(m[2])+1)
def rd(p):
    x,sr=sf.read(p,always_2d=True,dtype='float32'); x=x[:,:2] if x.shape[1]>1 else np.repeat(x,2,1)
    if sr!=SR: from math import gcd; g=gcd(SR,sr); x=resample_poly(x,SR//g,sr//g,axis=0)
    return x.astype(np.float32)
def env(x,w=0.02): k=int(w*SR); e=np.sqrt(np.convolve((x**2).mean(1),np.ones(k)/k,'same')); return e
def trim(x,db=-42):
    e=env(x); t=e.max()*10**(db/20); i=np.flatnonzero(e>t); return x[max(0,i[0]-int(.004*SR)):i[-1]+1] if len(i) else x
def onset(x):      # 真正起音的地方（到峰值三成），前面留 15 毫秒
    e=env(x,0.008); i=int(np.argmax(e>0.30*e.max())); return max(0,i-int(0.015*SR))
bad=[]
for p in sorted(glob.glob(D+'/*.aif*')):
    b=os.path.basename(p); k,f=b.split('__')
    if '.mono.' in f: continue
    try: x=rd(p)
    except Exception as e: bad.append((b,str(e)[:40])); continue
    if k in ('btbn','tbn','tuba'):
        m=re.search(r'\.ff\.([A-G]b?\d)\.',f)
        if not m: continue
        x=trim(x); np.save(f"{O}/{k}_{midi(m[1])}.npy",x)
    elif k in ('cello','bass','violin','cellop'):
        m=re.search(r'\.([A-G]b?\d)([A-G]b?\d)?\.',f)
        if not m or not m[2]: continue
        a,z=midi(m[1]),midi(m[2]); n=z-a+1; e=env(x,0.05); best=None
        for db in range(-60,-14,2):      # 找一个门限，正好切出这么多段
            on=e>e.max()*10**(db/20); d=np.diff(np.concatenate([[0],on.astype(int),[0]])); s_,t_=np.flatnonzero(d==1),np.flatnonzero(d==-1); L=[(u,v) for u,v in zip(s_,t_) if v-u>0.25*SR]; M=[]
            for u,v in L:
                if M and u-M[-1][1]<0.10*SR: M[-1]=(M[-1][0],v)
                else: M.append((u,v))
            if len(M)==n: best=M; break
        if best is None: bad.append((f,n)); continue
        st=re.search(r'sul([A-G])',f); st=st[1] if st else ''
        for i,(u,v) in enumerate(best):
            y=x[max(0,u-600):v]; q=f"{O}/{k}_{a+i}.npy"
            if not os.path.exists(q) or k in('violin','cello') and st in ('G','C') : np.save(q,y)
    else: np.save(f"{O}/{k}_{re.sub(r'[^A-Za-z0-9]+','_',f[:-4])}.npy",trim(x,-55))
import collections; c=collections.defaultdict(list)
for f in os.listdir(O): k,m=f[:-4].split('_',1); c[k].append(m)
for k,v in c.items(): print(k,len(v),sorted(int(q) for q in v) if all(q.isdigit() for q in v) else sorted(v)[:200])
print('没切出来',bad[:20])
