# 只重拼前半截（生产线、装箱）：python3 asm.py 起格 止格
import os,sys,multiprocessing as mp; S=os.environ['S']; sys.path.insert(0,S+'/code'); import final as F
if __name__=='__main__':
    a,b=int(sys.argv[1]),int(sys.argv[2]); d=f'{S}/cut_1920_0'; assert F.WOK and F.W==1920 and F.FW=='1536'
    with mp.get_context('spawn').Pool(4) as P:
        for q in P.imap_unordered(F.work,[(i,min(i+48,1632),f'{d}/{i:05d}.mp4') for i in range(a,b,48)]): print('好',os.path.basename(q),flush=True)
