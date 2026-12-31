#!/bin/bash
# 正片合成：追车和跟拍两段，哪些底图好了就先合哪些，已经有的跳过
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code
while true; do
  while [ -e $S/comp.hold ]; do sleep 5; done
  F=$(python3 - <<'P'
import os
S=os.environ['S']; D=[('follow',i) for i in range(150,544)]+[('appr',i) for i in range(160)]+[('follow',i) for i in range(0,150)]
if not os.path.exists(S+'/hit.ok'): D=[('appr',i) for i in range(160)]+[('follow',i) for i in range(0,72)]
r=lambda n,i:os.path.exists(f'{S}/f/r2/{n}_1536/{i:04d}.exr'); c=lambda n,i:os.path.exists(f'{S}/f/c2/{n}_1536/{i:04d}.png')
if os.path.exists(S+'/hit.ok') and all(c(*x) for x in D): print('done')
else:
    T=[x for x in D if r(*x) and not c(*x)]; n=T[0][0] if T else 'follow'; print(n, str([i for m,i in T if m==n][:24]).replace(' ',''))
P
)
  [ "$F" = done ] && break
  set -- $F
  if [ "$2" = "[]" ]; then sleep 15; elif [ "$1" = appr ]; then python3 follow.py ac "$2" w=1536 th=3 >> $S/test/comp_r.log 2>&1; else python3 follow.py c "$2" w=1536 th=3 >> $S/test/comp_r.log 2>&1; fi
done
