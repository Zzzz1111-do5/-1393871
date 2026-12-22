# 战雷资料卡数据（对照用）

用户 12-03：「把这个游戏每个地方都给我改成和战雷一模一样……我这有的战雷没有的都去掉 我这没有的战雷有的都加上」。
逐系统对照要有底：这里是从战雷官方维基（wiki.warthunder.com）机型 / 车型页抓下来的公开数据，只留数（不存它的图、文案）。

- `fetch.sh <输出目录> <unit id…>`：下载 `https://wiki.warthunder.com/unit/<id>` 的网页（已经有的不重下）
- `parse_air.py <网页目录> <输出.json> [只打印哪几个 id]`：飞机 / 直升机——General characteristics（有没有热像、夜视、弹道计算机、头盔瞄准具、
  激光告警、导弹逼近告警……）、机炮（型号、备弹、射速、弹链和 10 / 100 / 500 / 1000 / 1500 / 2000 米穿深）、可挂武器
- `parse_ground.py <网页目录> <输出.json>`：地面载具——装甲特征（复合 / 爆反 / 主动防御）、Support systems（LWS、烟幕弹、发动机烟幕……）、
  速度 / 功率 / 重量、测距、各乘员镜倍率和热像 / 夜视、主炮（稳定器、装弹机、备弹、装填、俯仰、炮塔转速）、弹药穿深表
- `air.json` / `ground.json`：12-03 抓的那一批（我们游戏里有对应型号的）

unit id 从索引页找：`https://wiki.warthunder.com/helicopters`、`/aviation`、`/ground` 里的 `/unit/<id>` 链接。
我们的型号 ↔ 战雷 id 的对应见 docs/ai_collab.md「B 第三十六包」。

## 每辆车的机枪（B 第五十四包，12-06）

- `mgtable.py`：`python3 -I tools/wt/mgtable.py [report]`——`units.json` + `ours.json` → `src/ReplicatedStorage/WtMg.lua`（每辆车并列 / 车长机枪的
  型号、射速、弹带容量、备弹、换弹时间、默认弹带里哪几发是曳光弹、六个距离的穿深）。游戏里 `VehDefs.wOf(d, wid)` 读它

## 改装科技树 / 每辆车的弹药（B 第四十包，12-04）

- `wikiunits.py fetch <网页缓存目录> [我们的键…]`：下载（已有的不重下）；`build <缓存目录>` → `units.json`（72 辆地面车）；`show <键>` 看一辆。
  每辆车：`eco`（研发点、购买价、BR）、`mods`（栏 → 级 → 改装 id / 名字 / 研发点 / 银狮）、`guns`（每门炮：备弹、射速、俯仰、装填，
  每种弹的资料卡——口径、弹丸质量、初速、六个距离的穿深、30° / 60°、射流穿深、高爆穿深、装药和 TNT 当量、引信，导弹的制导方式 / 射程 / 速度 / 制导时间；
  机炮的弹带和整条弹带的穿深）、`stats`（功率、炮塔水平 / 俯仰转速、装填：满改 / 原厂两套）、`optics`、`support`、`mobility`。
  `MAP` 我们的键 → 战雷 id，`NEAR` 战雷里没有、借最接近的一辆。只取数据，不取网站上的图
- `dump_ours.lua`：`python3 tools/mock/run.py tools/wt/dump_ours.lua tools/wt/ours.json`——我们每辆地面车的武器、弹药（合并战雷数据以前的 `Ballistics.GUN0`）
- `modtrees.py`：`python3 -I tools/wt/modtrees.py [report]`——`units.json` + `ours.json` → `src/ReplicatedStorage/WtModTrees.lua`、`WtShells.lua`；
  `report` 另外打印每辆车对上了哪些武器、哪些弹是新的。两边的武器按类别配对（主炮 / 机炮 / 反坦克导弹 / 地空导弹 / 榴弹发射器 / 火箭；机枪不管）。
  改了维基缓存或者我们的武器表以后：重新 `dump_ours` → `modtrees.py` → `python3 -I tools/models/ammopics.py alias` → 跑 `tools/mock/wtmods.lua`、`wtshells.lua`
