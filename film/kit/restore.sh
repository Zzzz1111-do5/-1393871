#!/bin/bash
# 在一台新机器上把微电影的工作目录搭回来：FILM=<工作目录> PY=<装了 bpy 5.x、opencv、numpy、scipy、numba、pillow 的 python> bash film/kit/restore.sh
set -e; K=$(cd "$(dirname "$0")" && pwd); R=$(cd "$K/../.." && pwd); : "${FILM:?先设 FILM=工作目录}"; PY=${PY:-python3}; export FILM
mkdir -p "$FILM"/{assets/{prefab,tread,font,ph,vdb},audio/{vo,mus},render,comp,sim,terrain}
cp "$K"/prefab/* "$FILM"/assets/prefab/; cp "$K"/tread.png "$FILM"/assets/tread/; cp "$K"/font/*.ttf "$FILM"/assets/font/; cp "$K"/sky.json "$FILM"/assets/; cp "$K"/queue.txt "$FILM"/; cp "$K"/audio/voice.json "$FILM"/audio/; cp "$K"/audio/hero.json "$FILM"/audio/mus/
w() { ffmpeg -y -loglevel error -i "$1" "$2"; }
w "$K"/../audio/mix.flac "$FILM"/audio/mix.wav; for f in "$K"/../audio/vo/*.flac; do w "$f" "$FILM"/audio/vo/$(basename "${f%.flac}").wav; done
w "$K"/../audio/music/清晨.flac "$FILM"/audio/mus/dawn_s2.wav; w "$K"/../audio/music/交火.flac "$FILM"/audio/mus/fight_s1.wav; w "$K"/../audio/music/战机来了.flac "$FILM"/audio/mus/hero_s1.wav; w "$K"/../audio/music/黄昏.flac "$FILM"/audio/mus/dusk_s2.wav
for f in "$K"/../shots/*.mp4; do s=$(basename "${f%.mp4}"); mkdir -p "$FILM"/comp/$s "$FILM"/render/$s; ffmpeg -y -loglevel error -i "$f" -start_number 0 "$FILM"/comp/$s/%04d.png; touch "$FILM"/comp/$s/DONE "$FILM"/render/$s/DONE; done   # 做完的镜头不用再渲
$PY "$K"/ph_get.py "$FILM"/assets/ph hdri:{industrial_sunset_02_puresky,rocky_ridge_puresky,table_mountain_1_puresky,belfast_sunset_puresky}:8k tex:{aerial_beach_01,aerial_sand,coast_sand_01,damp_beach_sand_02,gravelly_sand,sand_01,sand_02,sand_03,sandy_gravel_02}:4k model:{dry_branches_medium_01,namaqualand_boulder_02,namaqualand_rocks_01,namaqualand_stones_01,sand_rocks_small_01,wild_rooibos_bush}:2k
$PY "$R"/tools/film/prep.py z10 || echo "直-10 的场景文件要用 prep.py 从 models/air/z10.glb 重新做"
$PY "$R"/tools/film/tread.py
for s in trail wreck muzzle cookoff screen exhaust downwash; do $PY "$R"/tools/film/fluid.py $s; done      # 烟火模拟，四核约 50 分钟
echo "爆炸用的是 JangaFX 免费体积包 ground_explosion（CC0，https://jangafx.com/software/embergen/download/free-vdb-animations/）：转成 assets/vdb/ge_np/0000.npz… 再渲带爆炸的镜头"
