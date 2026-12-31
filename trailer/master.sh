#!/bin/bash
# 正片总队列：每一步都会跳过已经有的帧，机器重启后再跑一遍就接着来
. $(dirname $0)/env.sh; export FILM=$S/f; cd $S/code; L=$S/test/master.log
n() { ls $1 2>/dev/null | grep -v part | grep -c exr; }
[ $(n $S/take/a) -ge 599 ] && [ $(n $S/f/r2/follow_1536) -ge 544 ] && [ $(n $S/f/r2/appr_1536) -ge 160 ] && [ $(n $S/take/t) -ge 73 ] && { sleep 900; exit; }      # 这几样都齐了就歇着，别反复开场景抢机器
say() { echo "$(date +%H:%M:%S) $*" >> $L; }
while ps -eo args | grep -v grep | grep -qF "python3 make.py r w=1536"; do sleep 5; done
python3 make.py r w=1536 spp=8 step=2 out=a >> $S/test/make_r.log 2>&1; say 生产线完
$S/fr.sh "list(range(0,72))" 25 a; say 开火底图完
python3 follow.py ar "list(range(0,160))" w=1536 spp=6 >> $S/test/fr_ap.log 2>&1; say 追车底图完
while [ ! -e $S/hit.ok ]; do sleep 10; done
$S/fr.sh "list(range(150,544))" 2050 hit; say 命中和收尾底图完
$S/fr.sh "list(range(72,150))" 900 b; say 跟飞底图完
python3 title2.py r w=1536 spp=10 step=2 >> $S/test/title_r.log 2>&1; say 片名完
