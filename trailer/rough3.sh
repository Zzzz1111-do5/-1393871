#!/bin/bash
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code; while true; do F=$(python3 -c "
import os;S=os.environ['S'];r=S+'/f/r2/follow_640/';c=S+'/f/c2/follow_640/';print([i for i in range(464) if os.path.exists(f'{r}{i:04d}.exr') and os.path.getsize(f'{r}{i:04d}.exr')>1000 and not os.path.exists(f'{c}{i:04d}.jpg')][:30])"); [ "$F" = "[]" ] && { grep -q 跟拍底图 $S/test/rough.log && break; sleep 8; continue; }; python3 follow.py c "$F" w=640 jpg=1 th=2 >> $S/test/folc.log 2>&1 || sleep 4; done; echo "$(date +%H:%M:%S) 跟拍合成" >> $S/test/rough.log
