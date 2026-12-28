#!/bin/bash
# 渲染 + 合成没做完的镜头（断了重跑会接着来）：FILM=<工作目录> PY=<python> bash film/kit/render.sh；都做完以后 cut.py 出片
R=$(cd "$(dirname "$0")/../.." && pwd); : "${FILM:?先设 FILM=工作目录}"; PY=${PY:-python3}; export FILM; cd "$FILM"
while read -r k; do [ -z "$k" ] || [ -e comp/$k/DONE ] && continue
  until [ -e render/$k/DONE ]; do $PY "$R"/tools/film/shots.py $k --w 1920 --spp 8 --bounces 3 | tee render/$k.log | tail -1; grep -q SHOTDONE render/$k.log && touch render/$k/DONE || sleep 5; done
  mkdir -p comp/$k; $PY "$R"/tools/film/fx.py $k --out comp/$k --frames "sorted(int(q) for q in meta)" --th 4 && touch comp/$k/DONE
done < queue.txt
$PY "$R"/tools/film/cut.py "$FILM/微电影.mp4" crf=16
