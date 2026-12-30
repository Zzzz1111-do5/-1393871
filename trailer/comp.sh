#!/bin/bash
# 合成：底图出来一批就合成一批
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code
while true; do
  F=$(python3 - <<'P'
import os
S=os.environ['S']; r=S+'/f/r2/follow_1536/'; c=S+'/f/c2/follow_1536/'
L=[i for i in list(range(150,464))+list(range(0,150)) if os.path.exists(f'{r}{i:04d}.exr') and os.path.getsize(f'{r}{i:04d}.exr')>1000 and not os.path.exists(f'{c}{i:04d}.png')]; print(L[:40])
P
)
  n=$(ls $S/f/c2/follow_1536/*.png 2>/dev/null | wc -l); [ "$n" -ge 464 ] && break
  [ "$F" = "[]" ] && { sleep 10; continue; }
  python3 follow.py c "$F" w=1536 th=3 >> $S/test/comp_r.log 2>&1 || sleep 5
done; echo "$(date +%H:%M:%S) 合成全完" >> $S/test/master.log
