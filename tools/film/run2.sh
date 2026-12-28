#!/bin/bash
# 正片：一镜一镜地「边渲边合成」，出完压成近无损的小段，删掉中间文件。FILM=… PY=… ./run2.sh k01 s01 …
cd "$(dirname "$0")"; mkdir -p "$FILM/r2" "$FILM/c2" "$FILM/clip" "$FILM/log2"
for k in "$@"; do
  c="$FILM/clip/$k.mp4"; [ -s "$c" ] && continue
  r="$FILM/r2/$k"; o="$FILM/c2/$k"; mkdir -p "$r" "$o"; rm -f "$r/done"; t0=$(date +%s)
  "$PY" stage.py "$k" --w 1920 > "$FILM/log2/$k.r.log" 2>&1 & a=$!
  "$PY" fx2.py "$k" --watch --th "${TH:-2}" > "$FILM/log2/$k.c.log" 2>&1 & b=$!
  wait $a || { echo "$k 渲染出错" >> "$FILM/log2/err.txt"; touch "$r/done"; }
  wait $b || echo "$k 合成出错" >> "$FILM/log2/err.txt"
  n=$(ls "$o" | grep -c "^[0-9]*\\.png$"); w=$("$PY" shots2.py n "$k" | tail -1)
  if [ "$n" = "$w" ]; then
    ffmpeg -v error -y -framerate 24 -i "$o/%04d.png" -c:v libx264 -preset medium -crf 7 -pix_fmt yuv444p -color_primaries bt709 -color_trc bt709 -colorspace bt709 "$c.tmp.mp4" && mv "$c.tmp.mp4" "$c" && rm -rf "$r" "$o"
    echo "$k 好了 $n 帧 $(( ($(date +%s)-t0)/60 )) 分钟" >> "$FILM/log2/done.txt"
  else echo "$k 帧数不对 $n/$w" >> "$FILM/log2/err.txt"; fi
done
