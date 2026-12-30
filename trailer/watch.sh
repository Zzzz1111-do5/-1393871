#!/bin/bash
# 看护：队列死了就拉起来；全部渲完、或者快到两小时就退出报进度
. $(dirname $0)/env.sh; t0=$(date +%s)
n() { ls "$1" 2>/dev/null | grep -v "tmp\|part" | grep -c "$2"; }
while true; do
  a=$(n $S/take/a exr); b=$(n $S/take/b exr); t=$(n $S/take/t exr); r=$(n $S/f/r2/follow_1536 exr); c=$(n $S/f/c2/follow_1536 png)
  [ $a -ge 496 ] && [ $r -ge 464 ] && [ $c -ge 464 ] && [ $b -ge 80 ] && [ $t -ge 50 ] && { echo "全部渲完"; break; }
  pgrep -f "$S/master.sh" > /dev/null || (setsid nohup $S/master.sh > /dev/null 2>&1 &)
  pgrep -f "$S/comp.sh" > /dev/null || (setsid nohup $S/comp.sh > /dev/null 2>&1 &)
  [ $(( $(date +%s)-t0 )) -gt ${1:-6900} ] && { echo "到时间了"; break; }
  sleep 30
done
echo "生产线 $a/496 炮管 $b/81 片名 $t/50+ 跟拍底图 $r/464 合成 $c/464"
