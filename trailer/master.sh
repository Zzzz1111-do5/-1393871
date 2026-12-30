#!/bin/bash
# 正片总队列：每一步都会跳过已经有的帧，机器重启后再跑一遍就接着来
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code; L=$S/test/master.log
say() { echo "$(date +%H:%M:%S) $*" >> $L; }
$S/fr.sh "list(range(150,464))" 2050 hit; say 命中和收尾底图完
[ -e $S/tex/plate2.ok ] || { rm -rf $S/f/r2/plate_1536 $S/f/c2/plate_1536; python3 follow.py pr "[0]" w=1536 spp=16 > $S/test/plr.log 2>&1; python3 follow.py pc "[0]" w=1536 th=4 > $S/test/plc.log 2>&1 && touch $S/tex/plate2.ok; }; say 背景图完
$S/fr.sh "list(range(0,72))" 25 a; say 开火底图完
$S/fr.sh "list(range(72,150))" 900 b; say 跟飞底图完
python3 glide.py r >> $S/test/glide_r.log 2>&1; say 炮管外侧完
python3 titlecard.py r >> $S/test/title_r.log 2>&1; say 片名完
python3 line.py r >> $S/test/line_r.log 2>&1; say 流水线完
