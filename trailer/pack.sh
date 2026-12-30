#!/bin/bash
# 装箱那段换了真木料，单独重渲到 take/w；等片名渲完再开始，已有的跳过
. $(dirname $0)/env.sh; cd $S/code
while [ $(ls $S/take/t 2>/dev/null | grep -v part | grep -c exr) -lt 73 ]; do sleep 20; done
python3 make.py r w=1536 spp=8 step=2 out=w from=494 >> $S/test/make_w.log 2>&1
