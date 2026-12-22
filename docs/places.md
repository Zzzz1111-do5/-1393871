# 一张图一个服务器（训练场、钢城、雪山各开各的）

用户 11-28：「能不能这样 训练场 还有各种地图单独做成一个服务器」。代码在 `src/ServerScriptService/Main/Places.lua`（认身份、传送）和 `SnowRange.lua`（训练场在雪山图上的靶道、靶车）。

## 怎么认是哪一种服务器

同一个游戏（体验）里建几个**地点（place）**，每个地点发布**同一份**地点文件 `RobloxTotalBattlefield.rbxlx`。服务器开起来时按**地点的名字**认自己是哪一种：

| 地点名字里有 | 这个服务器 |
|---|---|
| `训练场` / `range` / `试驾` | 训练场：开雪山图，只试驾（每人一条靶道、靶车、靶机），不打对战、没有人机 |
| `雪山` / `snow` | 只打雪山（不投票） |
| `钢城` / `city` | 只打钢城（不投票） |
| `沙海` / `sands` | 只打沙海（不投票） |
| 别的（起始地点） | 照旧：投票选图；有自己地点的那几张图不投，点了直接传送过去 |

名字里同时有「训练场」和「雪山」的（比如「雪山训练场」）算训练场。

**12-19 更新**：上面的表是 11-28 写的，钢城、沙海、雪山后来都删了。现在认的名字（`Places.lua` 的 `WORDS`）：

| 地点名字里有 | 这个服务器 |
|---|---|
| `训练场` / `range` / `试驾` | 训练场 |
| `赤桥` / `雪谷` / `vermilion` | 只打《赤桥雪谷》（第一百包；发布的是 `TotalBattlefield_VermilionPass.rbxl`，见下面） |
| `雾冠` / `河谷` / `雨林` / `mistfall` / `rainforest` | 只打《雾冠河谷》（第一百零二包；发布的是 `TotalBattlefield_Mistfall.rbxl`，见下面） |
| `阿哈加尔` / `hoggar` / `雪山` / `snow` | 只打阿哈加尔 |
| 别的（起始地点） | 阿哈加尔（现在投票的单子里只有这一张） |

### 《赤桥雪谷》的地点（和别的不一样：它用自己的地点文件）

烘焙好的地形跟着地点文件存，一个文件里只能存一张图的——所以《赤桥雪谷》不和阿哈加尔共用一个文件：

1. 仓库里的 `TotalBattlefield_VermilionPass.rbxl`（二进制，77 MB 上下）：游戏的脚本 + codex 做的整张地图（12-19 晚起直接用他的 Roblox 工程；
   Workspace 属性 `MapName = "vermilion"`、`VpCodex = true`）。怎么出：`tools/vermilion/codex_place.py fetch / prepare` →
   `lune run tools/build.luau map=vermilion codex=<目录>` → `codex_place.py pack`（见 docs/ai_collab.md 第一百包）。
2. Studio 打开它：插件自动烘焙这张图的地形；保存。不用导入模型（要线上的小地图有那张地表图：「导入 3D」`models/vermilion/vermilion_map.glb`）。
   线上默认只看零件拼的那一版（第一百零一包起）；要线上也是 codex 的高精度模型：账号实名、游戏设置 → 安全里打开「允许网格 / 图像 API」，
   再给 Workspace 加属性 `VpDetailLive = true` 后发布。
3. 在同一个游戏里「添加新地点」，起名「赤桥雪谷」，把这个文件发布上去。
4. 主地点的机库里，地图那一栏会多出「赤桥雪谷」（服务器看到有这个名字的地点才列），点了传送过去；那边的存档、解锁和主地点共用。

以后只换脚本：两个地点都插一次 `ScriptsUpdate.rbxmx`（同一个包）。地图数据改了（`MapVermilion.TERRAIN_VER` 换了）要在《赤桥雪谷》的地点里重新烘焙一次。
Studio 里直接打开这个文件点「开始」就是这张图（不用传送）。

### 《雾冠河谷》的地点（第一百零二包；同样用自己的地点文件）

1. 仓库里的 `TotalBattlefield_Mistfall.rbxl`（二进制，16 MB 上下）：游戏的脚本 + codex 摆的雨林（`Workspace.Rainforest`，三万多个零件，都不碰撞）+
   写好的地形（Terrain 属性 `Baked = "mistfall|<版本>"`）；Workspace 属性 `MapName = "mistfall"`、`MfCodex = true`。
   怎么出：`tools/mistfall/mist_place.py fetch / data` → `lune run tools/build.luau map=mistfall codex=<目录>` → `tools/vermilion/codex_place.py pack` →
   `mist_place.py check`（见 docs/ai_collab.md 第一百零二包）。
2. Studio 打开就能点「开始」：不用烘焙（地形在文件里；开服会用射线核对一遍，对不上才现写）、不用导入模型、不用开网格 / 图像 API。
3. 在同一个游戏里「添加新地点」，名字里带「雾冠」「河谷」「雨林」之一，把这个文件发布上去；主地点机库的地图那一栏会多出它。
4. 试驾不在这张图上（太小）：有训练场地点就传送过去，没有的话有人点试驾时本服才建训练场区块。

以后只换脚本：这个地点也插一次 `ScriptsUpdate.rbxmx`。地形或零件要换（`MapMistfall.TERRAIN_VER` 换了、codex 更新了地图）：重出这个文件。

## 在 Studio 里设置（只做一次）

1. 打开游戏，「文件 → 发布到 Roblox」先把起始地点发布好。
2. 「资源管理器（Asset Manager）→ 地点（Places）」右键「添加新地点」，起名「训练场」；需要的话再加「雪山」「钢城」。
3. 双击打开新地点，「文件 → 打开」本地的 `RobloxTotalBattlefield.rbxlx` 的内容（或者直接在资源管理器里对新地点「从文件更新」），再「文件 → 发布到 Roblox」到这个地点。每个地点都发布同一份文件。
4. 以后更新：每个地点都重新发布一次（或者用更新包 `ScriptsUpdate.rbxmx` 换脚本以后再发布）。

存档（DataStore）在同一个游戏的所有地点里共用：解锁的车、金币、设置到哪个服务器都一样。传送前服务器先把存档写进去（`G.saveNow`）。

## 玩起来是什么样

- 在战场服务器（起始、钢城、雪山……）点「试驾」：传送到训练场服务器，到了自动坐进那一辆。
- 在训练场里：下车回机库以后能接着试别的车（不用再传送）；点「开战」传送到想打的那张图的服务器（没选过图就回起始服务器），到了自动排上匹配。
- 选图界面里有自己服务器的图，按钮写「前往 X」，点了传送过去。
- 传送没成功（网络、地点没发布）：留在当前服务器，试驾就在这个服务器的训练场区块里试（`G.ensureRange` 现建）。
- 训练场服务器满了，Roblox 自动再开一个。

## Studio 里测试

Roblox 不让 Studio 里传送，所以 Studio 里照旧**一个服务器全包**：投票选图，训练场是这个服务器里单独的一块区块（`Zones.RANGE`），开服就建，主界面马上能试驾。

想在 Studio 里看某一种服务器：选中 Workspace，加一个字符串属性 `PlaceRole`，值写 `range`（训练场：雪山图上试驾）、`snow`、`city` 或 `sands`，再点「开始」。
