#!/bin/bash
# usage: wt_fetch.sh <outdir> id1 id2 ...
out=$1; shift
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0 Safari/537.36"
for u in "$@"; do
  if [ ! -s "$out/$u.html" ] || [ $(wc -c < "$out/$u.html") -lt 50000 ]; then
    curl -sS -m 60 -L -A "$UA" "https://wiki.warthunder.com/unit/$u" -o "$out/$u.html"
    sleep 0.4
  fi
  echo "$u $(wc -c < $out/$u.html)"
done
