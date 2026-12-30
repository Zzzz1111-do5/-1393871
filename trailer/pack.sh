#!/bin/bash
# 装箱那段换了真木料，单独重渲到 take/w；接着把原来靠前后格补的一百五十多格全部真渲。等片名渲完再开始，已有的跳过
. $(dirname $0)/env.sh; cd $S/code
while [ $(ls $S/take/t 2>/dev/null | grep -v part | grep -c exr) -lt 73 ]; do sleep 20; done
python3 make.py r w=1536 spp=8 step=2 out=w from=494 >> $S/test/make_w.log 2>&1
python3 make_v2.py r w=1536 spp=8 out=a "[i for i in range(494) if i%2]" >> $S/test/make_f.log 2>&1      # 494 格以前还用换木料之前的场景，背景里的托盘才对得上
python3 make.py r w=1536 spp=8 out=w from=494 "[i for i in range(700,752)]" >> $S/test/make_f.log 2>&1
