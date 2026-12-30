#!/bin/bash
# 粗样的跟拍段：小图、隔几格
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code; L=$S/test/rough.log; F="sorted(set(list(range(0,48,2))+list(range(48,150,3))+list(range(150,230,4))+list(range(230,464,5))+[463]))"
rm -rf $S/f/r2/follow_640 $S/f/c2/follow_640
python3 follow.py r "[i for i in $F if i<150]" w=640 spp=4 c=400 > $S/test/fol.log 2>&1; python3 follow.py r "[i for i in $F if i>=150]" w=640 spp=4 c=2050 >> $S/test/fol.log 2>&1; echo "$(date +%H:%M:%S) 跟拍底图" >> $L
