#!/bin/bash
# 正片底图：分段渲，地形网格的中心跟着换
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code
python3 follow.py r "$1" w=1536 spp=6 c=$2 >> $S/test/fr_$3.log 2>&1
