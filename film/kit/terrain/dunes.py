# 沙丘：Werner(1995) 沙板搬运模型 + 崩塌到休止角，出来的就是真实沙丘的样子（迎风缓、背风陡、脊线锋利）
import numpy as np, numba as nb, sys, time
@nb.njit(cache=True)
def sim(h,n_iter,L,ps,pns,shadow_tan,repose,seed):
    np.random.seed(seed); H,W=h.shape
    for it in range(n_iter):
        for _ in range(H*W):
            i=np.random.randint(H); j=np.random.randint(W)
            if h[i,j]<=0: continue
            # 影区不起沙
            sh=False
            for k in range(1,40):
                if h[i,(j-k)%W]-h[i,j]>shadow_tan*k: sh=True; break
            if sh: continue
            # 取沙（会从高邻居塌下来）
            h[i,j]-=1; y,x=i,j
            while True:
                m=0; bi=-1;bj=-1
                for (di,dj) in ((1,0),(-1,0),(0,1),(0,-1)):
                    a=(y+di)%H; b=(x+dj)%W; d=h[a,b]-h[y,x]
                    if d>repose and d>m: m=d;bi=a;bj=b
                if bi<0: break
                h[y,x]+=1; h[bi,bj]-=1; y,x=bi,bj
            # 跳
            x=j; y=i
            while True:
                x=(x+L)%W; 
                sh=False
                for k in range(1,40):
                    if h[y,(x-k)%W]-h[y,x]>shadow_tan*k: sh=True; break
                if sh: break
                if np.random.random()<(ps if h[y,x]>0 else pns): break
            h[y,x]+=1
            while True:
                m=0; bi=-1;bj=-1
                for (di,dj) in ((1,0),(-1,0),(0,1),(0,-1)):
                    a=(y+di)%H; b=(x+dj)%W; d=h[y,x]-h[a,b]
                    if d>repose and d>m: m=d;bi=a;bj=b
                if bi<0: break
                h[y,x]-=1; h[bi,bj]+=1; y,x=bi,bj
    return h
if __name__=="__main__":
    seed=int(sys.argv[1]); N=int(sys.argv[2]); it=int(sys.argv[3]); depth=float(sys.argv[4]); out=sys.argv[5]
    rng=np.random.default_rng(seed); h=(rng.random((N,N))*2+depth).astype(np.int64)
    t=time.time(); h=sim(h,2,5,0.6,0.4,0.268*2,2,seed); t=time.time(); h=sim(h,it,5,0.6,0.4,0.268*2,2,seed+1)
    print(out,"iters",it,round(time.time()-t,1),"s  range",h.min(),h.max(),"std",round(h.std(),2),flush=True)
    np.save(out,h.astype(np.float32))
