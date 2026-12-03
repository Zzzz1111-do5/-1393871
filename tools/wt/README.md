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
