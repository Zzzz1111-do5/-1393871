#!/bin/bash
# 跟拍段正片合成：哪些底图好了就先合哪些，已经有的跳过；从殉爆那段开始
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code
while true; do
  F=$(python3 - <<'P'
import os
S=os.environ['S']; D=list(range(150,544))+list(range(0,150)); r=lambda i:f'{S}/f/r2/follow_1536/{i:04d}.exr'; c=lambda i:f'{S}/f/c2/follow_1536/{i:04d}.png'
if not os.path.exists(S+'/hit.ok'): D=list(range(0,72,2))+list(range(1,72,2))
print('done' if all(os.path.exists(c(i)) for i in range(544)) else str([i for i in D if os.path.exists(r(i)) and not os.path.exists(c(i))][:12]).replace(' ',''))
P
)
  [ "$F" = done ] && break
  if [ "$F" = "[]" ]; then sleep 15; else python3 follow.py c "$F" w=1536 th=3 >> $S/test/comp_r.log 2>&1; fi
done
