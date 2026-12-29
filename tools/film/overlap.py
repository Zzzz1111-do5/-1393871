"""全片所有车两两核对有没有叠在一起（按车身长宽算，不只看中心）：overlap.py 起 止 步长（秒）"""
import sys; import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import numpy as np, math, battle as B
B.build(); B.finish(); UN=B.UN; a,b,st=map(float,sys.argv[1:4]); A=[k for k,u in UN.items() if hasattr(u,'dead') and k not in('DRONE','KA1','KA2','Z1','Z2','Z3','Z4')]; bad={}
def rect(k,T): M=np.array(UN[k].hull(T)); hx,hy,_=UN[k].K['half']; return M[:2,3],M[:2,0],M[:2,1],hx,hy
def gap(p,q):      # 分离轴：两个矩形最小间隙，负的就是叠了
    c=q[0]-p[0]; g=-1e9
    for ax in (p[1],p[2],q[1],q[2]): ax=ax/np.linalg.norm(ax); r=sum(h*abs(v@ax) for v,h in ((p[1],p[3]),(p[2],p[4]),(q[1],q[3]),(q[2],q[4]))); g=max(g,abs(c@ax)-r)
    return g
for T in np.arange(a,b,st):
    P=np.array([np.array(UN[k].pos(T))[:2] for k in A]); D=np.hypot(*(P[:,None]-P[None]).transpose(2,0,1)); D[np.triu_indices(len(A))]=1e9
    for i,j in zip(*np.where(D<9.5)):
        g=gap(rect(A[i],T),rect(A[j],T))
        if g<0.4: q=(A[j],A[i]); o=bad.setdefault(q,[9,T,T]); o[0]=min(o[0],round(g,1)); o[2]=T
v=max((round(abs(UN[k].v(T)),1),k,T) for k in A for T in np.arange(a,b,max(st,2))); print(f'{a:.0f}～{b:.0f}','叠住的',{k:[float(x) for x in v_] for k,v_ in bad.items()},'最快',v)
