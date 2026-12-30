#!/bin/bash
# 看护：队列死了就拉起来；全部渲完、或者快到两小时就退出报进度
. $(dirname $0)/env.sh; t0=$(date +%s)
n() { ls "$1" 2>/dev/null | grep -v "tmp\|part" | grep -c "$2"; }
while true; do
  a=$(n $S/take/a exr); b=$(n $S/f/c2/appr_1536 png); t=$(n $S/take/t exr); r=$(n $S/f/r2/follow_1536 exr); c=$(n $S/f/c2/follow_1536 png); w=$(n $S/take/w exr)
  [ $a -ge 727 ] && [ $r -ge 544 ] && [ $c -ge 544 ] && [ $b -ge 160 ] && [ $t -ge 73 ] && [ $w -ge 258 ] && { touch $S/take/w.ok; echo "全部渲完"; break; }
  pgrep -f "$S/master.sh" > /dev/null || (setsid nohup $S/master.sh > /dev/null 2>&1 &)
  pgrep -f "$S/comp.sh" > /dev/null || (setsid nohup $S/comp.sh > /dev/null 2>&1 &)
  [ $w -ge 258 ] && [ $a -ge 727 ] || pgrep -f "$S/pack.sh" > /dev/null || (setsid nohup $S/pack.sh > /dev/null 2>&1 &)
  [ $(( $(date +%s)-t0 )) -gt ${1:-6900} ] && { echo "到时间了"; break; }
  sleep 30
done
echo "生产线 $a/727 追车 $b/160 跟拍底图 $r/544 合成 $c/544 片名 $t/73 装箱 $w/258"
