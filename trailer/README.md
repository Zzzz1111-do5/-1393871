# 一镜到底宣传片

68 秒，1632 格（24 格/秒，90 拍/分，一拍 16 格）。整条只有一镜，两处接头藏在箱盖合上的黑场和炮口的强光里。

| 拍 | 画面 | 脚本 |
|---|---|---|
| 0～33 | 一块钢料七道工序变成炮弹：炉口、锻压三锤、水雾冷却、车削、套铜环、旋弹尖、喷漆压红圈 | `make.py` |
| 33～49 | 装箱：抱爪合上、提起翻平、落进绒托、松开、压条、四个弹簧扣、合盖全黑。木箱和托盘是真松木扫描，锯口有年轮，箱底铺木丝 | `make.py` |
| 49～59 | 黑里透进天光，追着冲锋的 99A 从车尾滑到炮口，和开火第一格严丝合缝 | `follow.py ar / ac`（`acam`） |
| 59～69 | 慢动作开火、跟着炮弹飞、打中 | `follow.py` |
| 69～73 | 连锁反应：弹孔、炮口、两个舱盖、驾驶舱盖、动力舱、座圈，一处接一处喷火，裙板和舱盖飞掉 | `follow.py` `boom.py` |
| 73～81 | 殉爆：镜头掀退四十多米，炮塔二十八米每秒冲到四十米高，翻着砸在镜头前面 | `follow.py` `boom.py` |
| 81～93 | 坦克营从镜头两边压上去 | `follow.py` |
| 93～102 | 片尾：SABOT 五个钢字从烧红冷成黑钢，和片头那块钢首尾呼应 | `title2.py`，火星在 `final.py` |

- `boom.py`：炸飞的每一件怎么飞、怎么落（底图和合成都从这里取位置）
- 总装 `final.py`，配乐 `score4.py`，音效 `sfx4.py`，混音 `mix5.py`
- 正片队列 `master.sh`（底图）、`comp.sh`（跟拍段的烟火合成）、`pack.sh`（装箱段换木料后单独重渲到 `take/w`，齐了总装才用），`watch.sh` 看着它们：都会跳过已有的帧，断了再跑一遍就接着来；`hit.ok` 有了才渲命中以后
- 粗样：`SFX=_p FW=640 EW=1280 python3 final.py 0 102 粗样.mp4`
- 片尾另有一版纯黑底白色平面字：`TITLE=flat python3 final.py 93 100 片尾.mp4`
- 备料：`get.py` 下 ambientCG / Poly Haven 的贴图，`detail.py` 算近景细节图，`shellpf.py` 存一枚成品给跟拍用，`linecam.py` 存生产线机位给火花用；录音 `ialist.py` `iaget.py`（USC / archive.org，CC0）、乐器单音 `iowa.py` `smp.py`（爱荷华大学）
- 字体都是 OFL：Big Shoulders Display 900、Barlow Condensed 700，来自 npm 的 @fontsource
- 不拍装填、炮管里面、车体内部，也不拍装药和引信内部
