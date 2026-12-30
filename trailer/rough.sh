#!/bin/bash
# 粗样：整条从头到尾，小图、隔几格渲一张
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code; L=$S/test/rough.log; : > $L
say() { echo "$(date +%H:%M:%S) $*" >> $L; }
python3 line.py r w=640 spp=6 step=4 out=a_p > $S/test/ra.log 2>&1; say 流水线
python3 glide.py r w=640 spp=6 step=4 out=b_p > $S/test/rb.log 2>&1; say 炮管
python3 titlecard.py r w=640 spp=8 step=8 out=t_p > $S/test/rt.log 2>&1; say 片名
