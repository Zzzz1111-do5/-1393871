-- Roblox全面大战场——战雷式的车辆伤害模型（服务器、客户端共用：服务器算伤害，客户端画 X 光命中回放、准星的穿深指示）
--   用户 11-24：「把整个游戏做成战雷」，问了范围以后四项全勾（坦克平显、乘员和模块伤害 + X 光回放、对局玩法、飞机）：
--   · 装甲按毫米（动能弹 ke / 化学能 ce 两个数），分车体 / 炮塔、正面 / 侧面 / 后面 / 顶上；首下、炮塔座圈、炮盾是弱点
--   · 弹按穿深（毫米，脱壳穿甲弹随距离掉一点），入射角越斜等效越厚、太斜会跳弹（破甲弹太斜引信不发火）
--   · 击穿以后弹芯 / 金属射流顺着弹道往里钻、一锥破片散开：打到哪个乘员、哪个模块就伤哪个——
--     乘员（驾驶员、炮长、车长、装填手）各自有血，模块（发动机、传动、履带、炮管、炮闩、炮塔驱动、弹药架、油箱）各自有血；
--     乘员剩不到一半、或者弹药架殉爆，车就算被击毁（照战雷：四人车组剩一个、三人车组剩一个就完了）
--   · 12-01（用户「把123做掉」）：弹打在车的真外形上（ArmorMeta：按原模型拟合的车体 / 炮塔凸多面体、履带、车长塔），
--     打在哪块板上、这块板多厚多斜都按真板子算（W.hitPlate，服务器、客户端同一套）；平着正对打的等效厚度还是表里那个数——见下面「真外形」那一节
--   坐标：车的「底座」系（同 VehDefs：底面中心、y 朝上、−z 朝前，格）；炮塔上的零件在炮塔系（转轴处、跟炮塔转）
local W = {}
local V = Vector3.new
local M = 2.8   -- 1 米 = 2.8 格

---------------------------------------------------------------- 装甲（毫米）：{ ke 动能弹, ce 破甲弹 }

-- hull / tur：f 正面、s 侧面、r 后面、t 顶上（炮塔侧面前半截按 sf，后半截按 s）；crew 车组（角色顺序：驾驶员 drv、炮长 gnr、车长 cmd、装填手 ldr）；
--   lay 布局：w4 西方四人坦克（弹在炮塔尾舱、有泄压板）、e3 东方三人坦克（转盘式自动装弹机在车体底、没有泄压）、
--   b3 尾舱自动装弹机的三人坦克（勒克莱尔、10 式、KPz 70：弹在炮塔尾舱、隔板 + 泄压板，车体里另有备弹）、ifv 步战车（发动机在前）、
--   ifvr 步战车（发动机在后：BMP-3）、apc 轮式装甲车、light 轻型车、spg 自行火炮 / 防空（炮塔大、弹在炮塔里）
--   弹药架、驾驶员照公开资料摆（用户 11-28 夜「部分车型弹药架位置放错了」）：drvX 驾驶员横向位置（× 车宽，右正：豹 1 / 豹 2 在右、
--   59 式 / T-34 / 勒克莱尔在左，没写在正中）；hullAm 车体弹架：R 驾驶员右边（默认：T-54/55 一族的前右弹架油箱）、L 驾驶员左边
--   （豹 1 的 42 发、豹 2 的 27 发、M60 前部两侧那组）、rear 战斗室右后（M1 车体那 6～8 发的装甲弹箱，在炮塔后面、发动机隔板前）、
--   floor 炮塔下面车底的弹箱（T-34-85）；tAm = "ring" 炮塔里的弹在左边座圈旁（豹 1：没有尾舱弹架）；gnrR 炮长在右（勒克莱尔）；
--   drvTur 驾驶员在炮塔里（KPz 70）
W.PROF = {
  m1a2 = { lay = "w4", hullAm = "rear", hull = { f = { 560, 850 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 800, 1300 }, sf = { 300, 350 }, s = { 100, 120 }, r = { 60, 60 }, t = { 45, 45 } }, blowout = true },
  m1a1 = { lay = "w4", hullAm = "rear", hull = { f = { 520, 750 }, s = { 65, 80 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 650, 1100 }, sf = { 260, 300 }, s = { 90, 110 }, r = { 60, 60 }, t = { 40, 40 } }, blowout = true },
  -- 11-27 拆开重叠的版本：M1 一族各自的装甲（估：同一个比例尺，按公开资料的代次——M1 第一代伯灵顿复合装甲、IPM1 炮塔正面加厚、
  --   M1A1 HA / HC 炮塔正面加贫铀、M1A2 第二代贫铀、SEP / SEPv2 第三代贫铀、SEPv3 炮塔前装甲再加厚）；弹都在炮塔尾舱、有泄压板
  m1 = { lay = "w4", hullAm = "rear", hull = { f = { 350, 600 }, s = { 60, 75 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 380, 700 }, sf = { 200, 260 }, s = { 90, 110 }, r = { 60, 60 }, t = { 40, 40 } }, blowout = true },
  m1ip = { lay = "w4", hullAm = "rear", hull = { f = { 380, 650 }, s = { 60, 75 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 450, 800 }, sf = { 230, 280 }, s = { 90, 110 }, r = { 60, 60 }, t = { 40, 40 } }, blowout = true },
  -- 科技树的 M1A1（1985，11-27 审查第 1 条）：炮塔、车体同 IPM1（战雷的开发日志也写 M1A1 用的是 IPM1 的炮塔；贫铀装甲是 1988 年 M1A1 HA 才加的，估）；
  --   老的 m1a1（上面那行 650 / 1100，老模式在用）不动
  m1a1base = { lay = "w4", hullAm = "rear", hull = { f = { 380, 650 }, s = { 60, 75 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 450, 800 }, sf = { 230, 280 }, s = { 90, 110 }, r = { 60, 60 }, t = { 40, 40 } }, blowout = true },
  m1a1hc = { lay = "w4", hullAm = "rear", hull = { f = { 540, 800 }, s = { 65, 80 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 720, 1200 }, sf = { 280, 320 }, s = { 95, 115 }, r = { 60, 60 }, t = { 40, 40 } }, blowout = true },
  m1a2base = { lay = "w4", hullAm = "rear", hull = { f = { 560, 850 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 760, 1250 }, sf = { 300, 350 }, s = { 100, 120 }, r = { 60, 60 }, t = { 45, 45 } }, blowout = true },
  m1a2sep = { lay = "w4", hullAm = "rear", hull = { f = { 560, 850 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },          -- 装甲同 SEPv2（第三代贫铀是 SEP 换的）
    tur = { f = { 800, 1300 }, sf = { 300, 350 }, s = { 100, 120 }, r = { 60, 60 }, t = { 45, 45 } }, blowout = true },
  m1a2sep3 = { lay = "w4", hullAm = "rear", hull = { f = { 620, 950 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 860, 1400 }, sf = { 330, 400 }, s = { 100, 120 }, r = { 60, 60 }, t = { 45, 45 } }, blowout = true },
  leclerc = { lay = "b3", gnrR = true, drvX = -0.22, hull = { f = { 520, 750 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 800, 1250 }, sf = { 300, 380 }, s = { 100, 130 }, r = { 50, 50 }, t = { 40, 40 } }, blowout = true },
  t72b3 = { lay = "e3", hull = { f = { 520, 900 }, s = { 80, 140 }, r = { 40, 40 }, t = { 35, 35 } },
    tur = { f = { 650, 1150 }, sf = { 280, 400 }, s = { 120, 200 }, r = { 55, 55 }, t = { 40, 50 } } },
  -- T-72 一族（用户 11-25：改借 T-72B3 模型，装甲按各自的年代）
  t72ural = { lay = "e3", hull = { f = { 335, 450 }, s = { 80, 80 }, r = { 40, 40 }, t = { 30, 30 } },       -- 首上 80 毫米钢 + 玻璃钢夹层
    tur = { f = { 380, 450 }, sf = { 250, 280 }, s = { 100, 110 }, r = { 55, 55 }, t = { 40, 40 } } },
  t72a = { lay = "e3", hull = { f = { 360, 490 }, s = { 80, 80 }, r = { 40, 40 }, t = { 30, 30 } },          -- 炮塔正面「沙」复合装甲
    tur = { f = { 410, 500 }, sf = { 260, 300 }, s = { 100, 110 }, r = { 55, 55 }, t = { 40, 40 } } },
  t72b = { lay = "e3", hull = { f = { 480, 850 }, s = { 80, 130 }, r = { 40, 40 }, t = { 30, 35 } },         -- 接触-1 爆反算进去
    tur = { f = { 520, 950 }, sf = { 270, 380 }, s = { 110, 180 }, r = { 55, 55 }, t = { 40, 45 } } },
  -- BMPT「终结者」（11-29）：T-90A 的车体（接触-5、侧裙板「化石」块）；无人战斗模块只防枪弹、炮弹破片（正面约 30 毫米钢、估）；
  --   五人车组、30 毫米弹在炮塔篮里（lay = "bmpt"，见 W.layout）
  -- 11-29（用户「无人模块：战雷写炮塔装甲 0/0/0」）：无人战斗模块照战雷维基不算装甲（模块里只有炮、炮闩、弹链，没有人）
  bmpt = { lay = "bmpt", crew = 5, hull = { f = { 550, 900 }, s = { 80, 150 }, r = { 40, 40 }, t = { 40, 40 } },
    tur = { f = { 0, 0 }, s = { 0, 0 }, r = { 0, 0 }, t = { 0, 0 } } },
  t90m = { lay = "e3", hull = { f = { 600, 1000 }, s = { 80, 150 }, r = { 40, 40 }, t = { 40, 40 } },
    tur = { f = { 750, 1300 }, sf = { 300, 450 }, s = { 150, 250 }, r = { 60, 60 }, t = { 45, 60 } } },
  ztz99a = { lay = "e3", hull = { f = { 650, 1000 }, s = { 90, 150 }, r = { 40, 40 }, t = { 40, 40 } },
    tur = { f = { 800, 1350 }, sf = { 320, 450 }, s = { 120, 180 }, r = { 60, 60 }, t = { 45, 50 } } },
  ztz96 = { lay = "e3", hull = { f = { 480, 650 }, s = { 80, 100 }, r = { 40, 40 }, t = { 35, 35 } },
    tur = { f = { 520, 750 }, sf = { 250, 300 }, s = { 100, 130 }, r = { 50, 50 }, t = { 40, 40 } } },
  -- 11-27 拆开重叠的版本（估）：96 式（1997，没有爆反、复合装甲比 96B 薄）、96A（同 96B 的车体炮塔，FY-4 爆反另算：TankMods）、
  --   99 式（2001，炮塔正面楔形附加装甲，比 99A 薄）、T-90A（焊接炮塔；接触-5 另算）
  ztz96base = { lay = "e3", hull = { f = { 400, 520 }, s = { 80, 100 }, r = { 40, 40 }, t = { 35, 35 } },
    tur = { f = { 450, 620 }, sf = { 220, 260 }, s = { 100, 130 }, r = { 50, 50 }, t = { 40, 40 } } },
  ztz96a = { lay = "e3", hull = { f = { 480, 650 }, s = { 80, 100 }, r = { 40, 40 }, t = { 35, 35 } },
    tur = { f = { 520, 750 }, sf = { 250, 300 }, s = { 100, 130 }, r = { 50, 50 }, t = { 40, 40 } } },
  ztz99base = { lay = "e3", hull = { f = { 600, 900 }, s = { 90, 150 }, r = { 40, 40 }, t = { 40, 40 } },
    tur = { f = { 700, 1150 }, sf = { 300, 420 }, s = { 120, 180 }, r = { 60, 60 }, t = { 45, 50 } } },
  t90a = { lay = "e3", hull = { f = { 550, 900 }, s = { 80, 140 }, r = { 40, 40 }, t = { 35, 40 } },
    tur = { f = { 650, 1150 }, sf = { 280, 420 }, s = { 130, 220 }, r = { 60, 60 }, t = { 45, 55 } } },
  -- 科技树换真模型的几型（用户 11-25）：视线方向的等效厚度（毫米，动能 / 化学能），按公开资料估
  t80u = { lay = "e3", hull = { f = { 540, 850 }, s = { 80, 150 }, r = { 40, 40 }, t = { 30, 40 } },          -- 首上复合装甲 + 接触-5
    tur = { f = { 650, 1150 }, sf = { 280, 420 }, s = { 120, 200 }, r = { 60, 60 }, t = { 40, 50 } } },
  t80b = { lay = "e3", hull = { f = { 420, 480 }, s = { 80, 80 }, r = { 40, 40 }, t = { 30, 30 } },          -- 没有爆反
    tur = { f = { 450, 500 }, sf = { 250, 280 }, s = { 100, 110 }, r = { 60, 60 }, t = { 40, 40 } } },
  t80bvm = { lay = "e3", hull = { f = { 600, 1000 }, s = { 80, 150 }, r = { 40, 40 }, t = { 30, 40 } },      -- 化石重型爆反
    tur = { f = { 700, 1250 }, sf = { 300, 450 }, s = { 140, 240 }, r = { 60, 60 }, t = { 40, 55 } } },
  t64a = { lay = "e3", hull = { f = { 330, 410 }, s = { 80, 80 }, r = { 40, 40 }, t = { 30, 30 } },          -- 首上钢 + 玻璃钢复合（K 型）；没有爆反
    tur = { f = { 400, 450 }, sf = { 230, 260 }, s = { 100, 110 }, r = { 60, 60 }, t = { 40, 40 } } },        -- 铸钢炮塔里夹铝
  t64b = { lay = "e3", hull = { f = { 380, 450 }, s = { 80, 80 }, r = { 40, 40 }, t = { 30, 30 } },
    tur = { f = { 430, 500 }, sf = { 240, 280 }, s = { 100, 110 }, r = { 60, 60 }, t = { 40, 40 } } },
  type74 = { lay = "w4", hull = { f = { 160, 160 }, s = { 35, 35 }, r = { 25, 25 }, t = { 20, 20 } },        -- 首上 80 毫米斜 65°；铸造炮塔
    tur = { f = { 195, 195 }, sf = { 120, 120 }, s = { 75, 75 }, r = { 50, 50 }, t = { 30, 30 } } },
  type74g = { lay = "w4", hull = { f = { 160, 160 }, s = { 45, 45 }, r = { 25, 25 }, t = { 20, 20 } },       -- 侧裙板
    tur = { f = { 195, 195 }, sf = { 120, 120 }, s = { 75, 75 }, r = { 50, 50 }, t = { 30, 30 } } },
  leo2a6 = { lay = "w4", drvX = 0.22, hullAm = "L", hull = { f = { 560, 850 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },        -- 炮塔楔形附加装甲；炮塔尾舱的弹有泄压板
    tur = { f = { 820, 1300 }, sf = { 300, 350 }, s = { 100, 120 }, r = { 60, 60 }, t = { 45, 45 } }, blowout = true },
  leo2a4 = { lay = "w4", drvX = 0.22, hullAm = "L", hull = { f = { 450, 620 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 600, 950 }, sf = { 260, 300 }, s = { 90, 110 }, r = { 60, 60 }, t = { 40, 40 } }, blowout = true },
  leo2a7v = { lay = "w4", drvX = 0.22, hullAm = "L", hull = { f = { 620, 900 }, s = { 90, 160 }, r = { 30, 30 }, t = { 40, 40 } },      -- 新一代模块装甲、车体两侧加挂
    tur = { f = { 900, 1400 }, sf = { 330, 420 }, s = { 120, 180 }, r = { 60, 60 }, t = { 50, 60 } }, blowout = true },
  type10 = { lay = "b3", drvX = -0.22, hull = { f = { 500, 750 }, s = { 70, 120 }, r = { 30, 30 }, t = { 30, 30 } },        -- 模块化复合装甲；尾舱自动装弹机有泄压板
    tur = { f = { 650, 1000 }, sf = { 280, 360 }, s = { 100, 150 }, r = { 50, 50 }, t = { 40, 40 } }, blowout = true },
  m551 = { lay = "w4", hull = { f = { 45, 45 }, s = { 25, 25 }, r = { 20, 20 }, t = { 15, 15 } },             -- 铝合金车体，机枪弹打得穿
    tur = { f = { 60, 60 }, sf = { 35, 35 }, s = { 25, 25 }, r = { 20, 20 }, t = { 15, 15 } } },
  -- KPz 70（11-28）：间隔装甲，车体正面约 250 毫米当量、侧面 60；炮塔正面约 300；三人车组都在炮塔里（驾驶员在可转的小舱里）、自动装弹机在炮塔尾舱
  kpz70 = { lay = "b3", crew = 3, drvTur = true, gnrR = true, hull = { f = { 250, 250 }, s = { 60, 60 }, r = { 30, 30 }, t = { 25, 25 } },
    tur = { f = { 300, 300 }, sf = { 200, 200 }, s = { 80, 80 }, r = { 40, 40 }, t = { 30, 30 } } },
  -- T-34-85（11-28）：首上 45 毫米斜 60°（约 90 毫米）、侧面 45 毫米（上半斜 40°）、后 45、顶 20；铸造炮塔正面 90、侧面 75、后 52；
  --   五人车组（车体机枪手），弹在车体底部和炮塔后壁（没有泄压板）
  -- SU-100（11-28）：车体正面 75 毫米斜 50°（视线厚 117）、球形炮盾 110 毫米；侧面 45 毫米斜 20°、后面 45、顶 20；没有炮塔，
  --   「炮塔」那一块是战斗室正面连炮盾（tur：炮盾 / 战斗室前斜面 / 侧面）；四人车组按自行火炮摆（lay spg）
  su100 = { lay = "spg", crew = 4, hull = { f = { 117, 117 }, s = { 48, 48 }, r = { 60, 60 }, t = { 20, 20 } },
    tur = { f = { 130, 130 }, sf = { 117, 117 }, s = { 48, 48 }, r = { 45, 45 }, t = { 20, 20 } } },
  t3485 = { lay = "w4", crew = 5, drvX = -0.22, hullAm = "floor", hull = { f = { 90, 90 }, s = { 55, 55 }, r = { 45, 45 }, t = { 20, 20 } },
    tur = { f = { 100, 100 }, sf = { 80, 80 }, s = { 75, 75 }, r = { 52, 52 }, t = { 20, 20 } } },
  -- 59 式 / 69-II 式（11-26）：首上 100 毫米斜 60°、侧面 80 毫米；铸造炮塔正面 200 毫米；四人车组、弹在炮塔后壁和车体前右（没有泄压板）
  type59 = { lay = "w4", drvX = -0.22, hull = { f = { 200, 200 }, s = { 80, 80 }, r = { 45, 45 }, t = { 30, 30 } },
    tur = { f = { 210, 210 }, sf = { 160, 160 }, s = { 125, 125 }, r = { 65, 65 }, t = { 30, 30 } } },
  type69 = { lay = "w4", drvX = -0.22, hull = { f = { 200, 200 }, s = { 80, 80 }, r = { 45, 45 }, t = { 30, 30 } },
    tur = { f = { 210, 210 }, sf = { 160, 160 }, s = { 125, 125 }, r = { 65, 65 }, t = { 30, 30 } } },
  leo1 = { lay = "w4", drvX = 0.22, hullAm = "L", tAm = "ring", hull = { f = { 140, 140 }, s = { 35, 35 }, r = { 25, 25 }, t = { 20, 20 } },          -- 首上 70 毫米斜 60°；没有泄压板
    tur = { f = { 200, 200 }, sf = { 100, 100 }, s = { 60, 60 }, r = { 60, 60 }, t = { 30, 30 } } },
  leo1a5 = { lay = "w4", drvX = 0.22, hullAm = "L", hull = { f = { 140, 140 }, s = { 35, 35 }, r = { 25, 25 }, t = { 20, 20 } },
    tur = { f = { 300, 350 }, sf = { 140, 160 }, s = { 70, 70 }, r = { 60, 60 }, t = { 30, 30 } } },         -- 炮塔加间隙装甲
  m60a3 = { lay = "w4", hullAm = "L", hull = { f = { 250, 250 }, s = { 75, 75 }, r = { 40, 40 }, t = { 35, 35 } },         -- 首上 109 毫米斜 65°、铸造炮塔
    tur = { f = { 260, 260 }, sf = { 190, 190 }, s = { 120, 120 }, r = { 60, 60 }, t = { 40, 40 } } },
  m60a1 = { lay = "w4", hullAm = "L", hull = { f = { 250, 250 }, s = { 75, 75 }, r = { 40, 40 }, t = { 35, 35 } },
    tur = { f = { 250, 250 }, sf = { 180, 180 }, s = { 115, 115 }, r = { 60, 60 }, t = { 40, 40 } } },
  -- 11-27 拆开重叠的版本（估）：M60（1960，首上 93 毫米斜 65°、M48 式的短炮塔——长鼻子炮塔是 M60A1 才换的）、M60A1 RISE（同 M60A1）、
  --   豹 1A1A1（炮塔加了 Blohm + Voss 的间隙装甲，同豹 1A5 的炮塔；车体同豹 1）、豹 2A0（第一代复合装甲）、豹 2A5（同 2A6 的楔形附加装甲）
  m60 = { lay = "w4", hullAm = "L", hull = { f = { 220, 220 }, s = { 75, 75 }, r = { 40, 40 }, t = { 35, 35 } },
    tur = { f = { 200, 200 }, sf = { 160, 160 }, s = { 110, 110 }, r = { 60, 60 }, t = { 40, 40 } } },
  m60a1rise = { lay = "w4", hullAm = "L", hull = { f = { 250, 250 }, s = { 75, 75 }, r = { 40, 40 }, t = { 35, 35 } },
    tur = { f = { 250, 250 }, sf = { 180, 180 }, s = { 115, 115 }, r = { 60, 60 }, t = { 40, 40 } } },
  leo1a1a1 = { lay = "w4", drvX = 0.22, hullAm = "L", tAm = "ring", hull = { f = { 140, 140 }, s = { 35, 35 }, r = { 25, 25 }, t = { 20, 20 } },
    tur = { f = { 300, 350 }, sf = { 140, 160 }, s = { 70, 70 }, r = { 60, 60 }, t = { 30, 30 } } },
  leo2a0 = { lay = "w4", drvX = 0.22, hullAm = "L", hull = { f = { 380, 550 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 450, 750 }, sf = { 230, 280 }, s = { 90, 110 }, r = { 60, 60 }, t = { 40, 40 } }, blowout = true },
  leo2a5 = { lay = "w4", drvX = 0.22, hullAm = "L", hull = { f = { 560, 850 }, s = { 70, 90 }, r = { 30, 30 }, t = { 30, 30 } },
    tur = { f = { 820, 1300 }, sf = { 300, 350 }, s = { 100, 120 }, r = { 60, 60 }, t = { 45, 45 } }, blowout = true },
  bmp1 = { lay = "ifv", hull = { f = { 33, 33 }, s = { 18, 18 }, r = { 16, 16 }, t = { 6, 6 } }, tur = { f = { 23, 23 }, s = { 19, 19 }, r = { 13, 13 }, t = { 6, 6 } } },
  type86 = { lay = "ifv", hull = { f = { 33, 33 }, s = { 18, 18 }, r = { 16, 16 }, t = { 6, 6 } }, tur = { f = { 23, 23 }, s = { 19, 19 }, r = { 13, 13 }, t = { 6, 6 } } },   -- 11-27：86 式（同 BMP-1）
  bmp2 = { lay = "ifv", hull = { f = { 35, 35 }, s = { 18, 18 }, r = { 16, 16 }, t = { 6, 6 } }, tur = { f = { 33, 33 }, s = { 23, 23 }, r = { 13, 13 }, t = { 8, 8 } } },
  bmp2m = { lay = "ifv", hull = { f = { 35, 35 }, s = { 18, 18 }, r = { 16, 16 }, t = { 6, 6 } }, tur = { f = { 33, 33 }, s = { 23, 23 }, r = { 13, 13 }, t = { 8, 8 } } },
  -- 黄鼠狼 1A3（11-28）：加了附加装甲的车体正面挡 30 毫米（视线厚约 70）、侧面 35（带裙板）、后面 20、顶 15；炮塔正面 45、侧面 25
  -- 08 式轮式步兵战车（改）（11-29）：发动机在右前、驾驶员左前、后面载员舱（同 BMP），钢装甲（估）
  zbd04g = { lay = "ifv", crew = 3, hull = { f = { 40, 50 }, s = { 20, 25 }, r = { 15, 15 }, t = { 10, 10 } }, tur = { f = { 35, 35 }, s = { 20, 20 }, r = { 14, 14 }, t = { 10, 10 } } },   -- 11-29：04 式改（04A 车体：正面焊接钢 + 附加装甲，估）
  zbl08g = { lay = "ifv", crew = 3, hull = { f = { 35, 45 }, s = { 20, 20 }, r = { 14, 14 }, t = { 10, 10 } }, tur = { f = { 30, 30 }, s = { 20, 20 }, r = { 14, 14 }, t = { 10, 10 } } },
  marder1a3 = { lay = "ifv", crew = 3, hull = { f = { 70, 70 }, s = { 35, 35 }, r = { 20, 20 }, t = { 15, 15 } }, tur = { f = { 45, 45 }, s = { 25, 25 }, r = { 20, 20 }, t = { 15, 15 } } },
  m2a3 = { lay = "ifv", hull = { f = { 80, 120 }, s = { 40, 60 }, r = { 20, 20 }, t = { 20, 20 } }, tur = { f = { 60, 60 }, s = { 30, 30 }, r = { 20, 20 }, t = { 20, 20 } } },
  -- 11-27 拆开重叠的版本（估）：M2（1981，铝合金车体 + 间隙钢板，正面挡 14.5 毫米）、M2A2（1988，加挂钢装甲，正面挡 30 毫米脱壳弹）
  m2a0 = { lay = "ifv", hull = { f = { 45, 45 }, s = { 30, 30 }, r = { 20, 20 }, t = { 20, 20 } }, tur = { f = { 35, 35 }, s = { 25, 25 }, r = { 20, 20 }, t = { 20, 20 } } },
  m2a2 = { lay = "ifv", hull = { f = { 75, 110 }, s = { 40, 60 }, r = { 20, 20 }, t = { 20, 20 } }, tur = { f = { 55, 55 }, s = { 30, 30 }, r = { 20, 20 }, t = { 20, 20 } } },
  hmmwv = { lay = "light", hull = { f = { 8, 8 }, s = { 6, 6 }, r = { 5, 5 }, t = { 4, 4 } }, crew = 2 },
  jltv = { lay = "light", hull = { f = { 15, 15 }, s = { 12, 12 }, r = { 10, 10 }, t = { 8, 8 } }, crew = 2 },
  pgz07 = { lay = "spg", hull = { f = { 30, 30 }, s = { 20, 20 }, r = { 15, 15 }, t = { 15, 15 } }, tur = { f = { 25, 25 }, s = { 15, 15 }, r = { 12, 12 }, t = { 10, 10 } }, crew = 4 },
  gepard1a1 = { lay = "spg", hull = { f = { 140, 140 }, s = { 35, 35 }, r = { 25, 25 }, t = { 20, 20 } }, tur = { f = { 40, 40 }, s = { 20, 20 }, r = { 15, 15 }, t = { 10, 10 } }, crew = 3 },   -- 豹 1 车体
  gepard1a2 = { lay = "spg", hull = { f = { 140, 140 }, s = { 35, 35 }, r = { 25, 25 }, t = { 20, 20 } }, tur = { f = { 40, 40 }, s = { 20, 20 }, r = { 15, 15 }, t = { 10, 10 } }, crew = 3 },
  m163 = { lay = "spg", hull = { f = { 30, 30 }, s = { 25, 25 }, r = { 15, 15 }, t = { 15, 15 } }, tur = { f = { 12, 12 }, s = { 12, 12 }, r = { 12, 12 }, t = { 8, 8 } }, crew = 2 },
  pgl625 = { lay = "spg", hull = { f = { 12, 12 }, s = { 10, 10 }, r = { 8, 8 }, t = { 6, 6 } }, tur = { f = { 15, 15 }, s = { 10, 10 }, r = { 8, 8 }, t = { 6, 6 } }, crew = 3 },
  pantsir = { lay = "spg", hull = { f = { 15, 15 }, s = { 10, 10 }, r = { 8, 8 }, t = { 6, 6 } }, tur = { f = { 15, 15 }, s = { 10, 10 }, r = { 8, 8 }, t = { 6, 6 } }, crew = 3 },
  ld2000 = { lay = "spg", hull = { f = { 12, 12 }, s = { 10, 10 }, r = { 8, 8 }, t = { 6, 6 } }, tur = { f = { 15, 15 }, s = { 10, 10 }, r = { 8, 8 }, t = { 6, 6 } }, crew = 3 },
  mshorad = { lay = "apc", hull = { f = { 35, 35 }, s = { 20, 20 }, r = { 15, 15 }, t = { 12, 12 } }, tur = { f = { 20, 20 }, s = { 15, 15 }, r = { 12, 12 }, t = { 10, 10 } }, crew = 3 },
  -- 11-27 补的三型（视线方向的等效厚度，毫米）：87 式侦察警戒车（82 式的钢装甲车体，正面挡 12.7 毫米、四周挡 7.62 毫米；车组按炮塔两人 + 驾驶员算）、
  --   BRDM-2（首上 14 毫米斜置、侧后 7 毫米，发动机在后：ifvr；锥形炮塔 7 毫米）、箭-1（同 BRDM-2 车体，转台、发射架很薄，弹在发射架上：spg）
  type87rcv = { lay = "apc", hull = { f = { 20, 20 }, s = { 10, 10 }, r = { 8, 8 }, t = { 6, 6 } }, tur = { f = { 16, 16 }, s = { 10, 10 }, r = { 8, 8 }, t = { 6, 6 } }, crew = 3 },
  brdm2 = { lay = "ifvr", hull = { f = { 22, 22 }, s = { 7, 7 }, r = { 7, 7 }, t = { 7, 7 } }, tur = { f = { 9, 9 }, s = { 7, 7 }, r = { 7, 7 }, t = { 7, 7 } }, crew = 3 },
  strela1 = { lay = "spg", hull = { f = { 22, 22 }, s = { 7, 7 }, r = { 7, 7 }, t = { 7, 7 } }, tur = { f = { 6, 6 }, s = { 5, 5 }, r = { 5, 5 }, t = { 5, 5 } }, crew = 3 },
  cram = { lay = "spg", hull = { f = { 10, 10 }, s = { 8, 8 }, r = { 8, 8 }, t = { 6, 6 } }, tur = { f = { 10, 10 }, s = { 8, 8 }, r = { 8, 8 }, t = { 6, 6 } }, crew = 2 },
  plz07 = { lay = "spg", hull = { f = { 40, 40 }, s = { 25, 25 }, r = { 20, 20 }, t = { 15, 15 } }, tur = { f = { 30, 30 }, s = { 20, 20 }, r = { 15, 15 }, t = { 12, 12 } }, crew = 4 },
  m109a7 = { lay = "spg", hull = { f = { 40, 40 }, s = { 30, 30 }, r = { 20, 20 }, t = { 15, 15 } }, tur = { f = { 30, 30 }, s = { 25, 25 }, r = { 15, 15 }, t = { 12, 12 } }, crew = 4 },
  m270 = { lay = "spg", hull = { f = { 30, 30 }, s = { 20, 20 }, r = { 15, 15 }, t = { 10, 10 } }, tur = { f = { 15, 15 }, s = { 10, 10 }, r = { 10, 10 }, t = { 8, 8 } }, crew = 3 },
  patriot = { lay = "light", hull = { f = { 10, 10 }, s = { 8, 8 }, r = { 8, 8 }, t = { 6, 6 } }, crew = 2 },
}
-- 没登记的型号按类别给一套
W.CAT = {
  tank = { lay = "w4", hull = { f = { 450, 600 }, s = { 70, 80 }, r = { 35, 35 }, t = { 30, 30 } }, tur = { f = { 500, 700 }, sf = { 200, 250 }, s = { 80, 90 }, r = { 50, 50 }, t = { 35, 35 } } },
  apc = { lay = "apc", hull = { f = { 30, 30 }, s = { 18, 18 }, r = { 12, 12 }, t = { 10, 10 } }, tur = { f = { 25, 25 }, s = { 15, 15 }, r = { 12, 12 }, t = { 10, 10 } } },
  aa = { lay = "spg", hull = { f = { 20, 20 }, s = { 15, 15 }, r = { 10, 10 }, t = { 8, 8 } }, tur = { f = { 15, 15 }, s = { 10, 10 }, r = { 10, 10 }, t = { 8, 8 } }, crew = 3 },
  arty = { lay = "spg", hull = { f = { 30, 30 }, s = { 20, 20 }, r = { 15, 15 }, t = { 12, 12 } }, tur = { f = { 25, 25 }, s = { 15, 15 }, r = { 12, 12 }, t = { 10, 10 } }, crew = 4 },
}
function W.prof(d)
  return W.PROF[d.id] or W.CAT[d.cat] or W.CAT.apc
end

---------------------------------------------------------------- 弹放在车体底下转盘式自动装弹机里的车
-- 苏 / 俄 T-64、T-72、T-80、T-90，中国 96、99 系。11-26 起（用户「部分弹药架在下面的坦克被干掉炮塔飞起来吧 然后要先着火再飞」）只有它们殉爆掀炮塔、
--   先烧几秒；11-28 晚起（用户「坦克被穿透关键部位要直接爆 炮塔炮管子都要崩飞」）哪种坦克殉爆都一打中就炸、掀炮塔、炮管单独崩飞（View.lua）——
--   这张表现在只给测试、资料卡认「弹在车体底下」
W.CAROUSEL = { t64a = true, t64b = true, t72ural = true, t72a = true, t72b = true, t72b3 = true, t80b = true, t80u = true, t80bvm = true,
  t90m = true, t90a = true, ztz96 = true, ztz99a = true,
  ztz96base = true, ztz96a = true, ztz99base = true }   -- 11-27 拆出来的 96 式、96A、99 式（同样是车体底下的转盘式自动装弹机）
-- 烧多久（2.2～3.4 秒）：按实体编号定，服务器、各个客户端算出来一样
-- 11-28 晚起殉爆不再先烧（用户「坦克被穿透关键部位要直接爆」）：0 秒。函数留着（测试、老脚本按它算等多久）
function W.cookSecs(id)
  local _ = id
  return 0
end

---------------------------------------------------------------- 弹的穿深（毫米）

-- 坦克炮弹（Ballistics.AMMO 的键）：p0 炮口处、fall 每公里掉多少（脱壳穿甲弹）、t 类型（ke 动能 / ce 聚能 / he 杀爆）、
--   spall 破片锥半角（度）、n 破片数、core 弹芯 / 射流往里钻多远（米）、tandem 串联装药（爆反挡不住）
W.AMMO = {
  -- BMPT 的 2A42 弹带里的弹（Ballistics 同名；穿深照战雷维基 ussr_bmpt：10 米 / 1000 米 / 2000 米）
  ubr6 = { p0 = 65, fall = 21, t = "ke", spall = 14, n = 4, core = 1.0 },      -- 3UBR6 风帽穿甲曳光：65 / 44 / 29
  ubr8 = { p0 = 82, fall = 7, t = "ke", spall = 12, n = 3, core = 1.0 },       -- 3UBR8 脱壳穿甲：82 / 75 / 69
  uof8 = { p0 = 8, t = "he", spall = 22, n = 6, core = 0, blast = 1.0 },       -- 3UOF8 榴弹燃烧
  uor6 = { p0 = 8, t = "he", spall = 22, n = 6, core = 0, blast = 1.0 },       -- 3UOR6 榴弹曳光
  uof8pd = { p0 = 8, fall = 2.5, t = "he", spall = 26, n = 7, core = 0, blast = 1.15 },   -- HEI-PD 弹带的 HE-TF：8 / 5 / 3
  m120 = { p0 = 800, t = "ce", spall = 22, n = 14, core = 2.6, tandem = true },   -- 9M120-1 串联破甲（战雷 800）
  m120f = { p0 = 55, t = "he", spall = 50, n = 26, core = 0, blast = 4.0 },       -- 9M120-1F 温压（战雷 ATGM-HE 55）
  -- 弹带本身（机库配弹、资料卡显示穿深用：带里穿得最深的那种；真打出去的按每一发自己的，见 Armor.lua G.beltRound）
  b30def = { p0 = 65, fall = 21, t = "ke", spall = 14, n = 4, core = 1.0 }, b30hei = { p0 = 65, fall = 21, t = "ke", spall = 14, n = 4, core = 1.0 },
  b30apt = { p0 = 65, fall = 21, t = "ke", spall = 14, n = 4, core = 1.0 }, b30apds = { p0 = 82, fall = 7, t = "ke", spall = 12, n = 3, core = 1.0 },
  b30heipd = { p0 = 8, fall = 2.5, t = "he", spall = 26, n = 7, core = 0, blast = 1.15 },
  refleks = { p0 = 850, t = "ce", spall = 20, n = 14, core = 2.6, tandem = true },   -- 9M119M「反射」炮射导弹
  m829a3 = { p0 = 800, fall = 30, t = "ke", spall = 16, n = 16, core = 3.2 },
  m830 = { p0 = 600, t = "ce", spall = 20, n = 12, core = 2.4 },
  m830a1 = { p0 = 500, t = "ce", spall = 22, n = 12, core = 2.0 },
  m1028 = { p0 = 15, t = "he", spall = 30, n = 0, core = 0 },
  m900 = { p0 = 560, fall = 30, t = "ke", spall = 16, n = 14, core = 3.0 },
  m456 = { p0 = 430, t = "ce", spall = 20, n = 10, core = 2.0 },
  dtc10 = { p0 = 760, fall = 30, t = "ke", spall = 16, n = 16, core = 3.2 },
  heat125 = { p0 = 550, t = "ce", spall = 20, n = 12, core = 2.2 },
  he125 = { p0 = 45, t = "he", spall = 40, n = 20, core = 0, blast = 2.4 },
  bm60 = { p0 = 720, fall = 30, t = "ke", spall = 16, n = 16, core = 3.2 },
  bk31 = { p0 = 760, t = "ce", spall = 20, n = 12, core = 2.4, tandem = true },
  of26 = { p0 = 45, t = "he", spall = 40, n = 20, core = 0, blast = 2.4 },
  -- 金属射流弹：串联聚能装药（穿深跟距离无关、爆反挡不住多少），射流在车里钻得深（core 米）、破片锥窄而密
  jet120 = { p0 = 900, t = "ce", spall = 16, n = 18, core = 4.2, tandem = true, jet = true },
  jet125 = { p0 = 950, t = "ce", spall = 16, n = 18, core = 4.4, tandem = true, jet = true },
  jet105 = { p0 = 760, t = "ce", spall = 16, n = 16, core = 3.8, tandem = true, jet = true },
  bm42 = { p0 = 560, fall = 30, t = "ke", spall = 16, n = 16, core = 3.0 },
  bm22 = { p0 = 440, fall = 35, t = "ke", spall = 16, n = 14, core = 2.8 },
  bm15 = { p0 = 410, fall = 40, t = "ke", spall = 16, n = 14, core = 2.8 },
  bk18m = { p0 = 550, t = "ce", spall = 20, n = 12, core = 2.2 },
  dm53 = { p0 = 740, fall = 30, t = "ke", spall = 16, n = 16, core = 3.2 },
  dm33 = { p0 = 520, fall = 30, t = "ke", spall = 16, n = 16, core = 3.0 },
  dm12 = { p0 = 480, t = "ce", spall = 22, n = 12, core = 2.0 },
  dm13 = { p0 = 290, fall = 55, t = "ke", spall = 14, n = 12, core = 2.6 },
  dm33l7 = { p0 = 420, fall = 35, t = "ke", spall = 16, n = 14, core = 3.0 },
  dm12h = { p0 = 400, t = "ce", spall = 20, n = 10, core = 2.0 },
  m833 = { p0 = 440, fall = 35, t = "ke", spall = 16, n = 14, core = 3.0 },
  m392 = { p0 = 300, fall = 55, t = "ke", spall = 14, n = 12, core = 2.6 },
  m409 = { p0 = 500, t = "ce", spall = 24, n = 12, core = 2.4 },   -- M551 的 152 毫米多用途破甲弹（主炮的弹种按这张表查；W.WPN 里那份留给按武器查的）
  xm578 = { p0 = 360, fall = 30, t = "ke", spall = 14, n = 10, core = 1.8 },   -- KPz 70：XM578（10 米 360 毫米上下）
  br365 = { p0 = 145, fall = 40, t = "ke", spall = 18, n = 12, core = 2.0 },    -- T-34-85：BR-365（10 米 145 毫米，1 公里 115 上下）
  br365p = { p0 = 194, fall = 95, t = "ke", spall = 12, n = 8, core = 1.6 },    -- BR-365P 次口径：近处 194，掉得快（1 公里 100 上下）
  o365 = { p0 = 25, t = "he", spall = 35, n = 16, core = 0, blast = 2.0 },
  br412 = { p0 = 195, fall = 40, t = "ke", spall = 24, n = 16, core = 2.4 },    -- SU-100：BR-412 尖头穿甲榴弹（10 米 195 毫米上下；带装药，破片多一点）
  br412d = { p0 = 200, fall = 45, t = "ke", spall = 20, n = 14, core = 2.4 },   -- 59 式：钝头穿甲弹（1 公里 175 毫米上下）
  bk5m = { p0 = 380, t = "ce", spall = 22, n = 12, core = 2.0 },
  of412 = { p0 = 30, t = "he", spall = 40, n = 18, core = 0, blast = 2.2 },
  apfsds69 = { p0 = 330, fall = 35, t = "ke", spall = 16, n = 14, core = 2.8 },   -- 69-II 式尾翼稳定脱壳穿甲弹
  -- 11-27 拆开重叠的版本：M1 一族照年代的弹（炮口穿深，估：同一个比例尺，M829A3 = 800）
  m774 = { p0 = 400, fall = 35, t = "ke", spall = 16, n = 14, core = 2.9 },     -- M1 的 105 毫米贫铀长杆
  m735 = { p0 = 350, fall = 35, t = "ke", spall = 16, n = 14, core = 2.8 },     -- 105 毫米钨合金（M1、M60A1 RISE）
  m829 = { p0 = 560, fall = 30, t = "ke", spall = 16, n = 16, core = 3.0 },
  m829a1 = { p0 = 640, fall = 30, t = "ke", spall = 16, n = 16, core = 3.1 },   -- 「银弹」
  m829a2 = { p0 = 700, fall = 30, t = "ke", spall = 16, n = 16, core = 3.1 },
  m829a4 = { p0 = 880, fall = 28, t = "ke", spall = 16, n = 16, core = 3.3 },   -- SEPv3（弹药数据链）
  dm13l44 = { p0 = 420, fall = 35, t = "ke", spall = 16, n = 14, core = 2.9 },  -- 豹 2A0 的 120 毫米 DM13
  dtw125 = { p0 = 480, fall = 35, t = "ke", spall = 16, n = 14, core = 2.9 },   -- 96 式 DTW-125 I 型（估）
  dtw125b = { p0 = 600, fall = 30, t = "ke", spall = 16, n = 16, core = 3.0 },  -- 96A、99 式 DTW-125 II 型（估）
}
-- 别的武器（按武器 id）：机炮的脱壳穿甲弹、反坦克火箭 / 导弹、飞机的弹
W.WPN = {
  ac30 = { p0 = 70, fall = 25, t = "ke", spall = 18, n = 4, core = 1.2 },      -- 30 毫米（2A72 / Mk44）脱壳穿甲弹
  ac30x2 = { p0 = 70, fall = 25, t = "ke", spall = 18, n = 4, core = 1.2 },    -- BMPT 的两门 2A42（3UBR8，同上）
  zpt99 = { p0 = 66, fall = 25, t = "ke", spall = 18, n = 4, core = 1.2 },     -- 08 式的 ZPT-99 30 毫米脱壳穿甲弹（估）
  -- 11-29（用户「步战车是否平衡」，查出来的）：这几样原来没有自己的表项，按武器种类落到通用的那一行——
  --   黄鼠狼 1A3 的米兰导弹落到 W.KIND.gun（8 毫米！打坦克一点用没有）、Rh 202 落到 W.KIND.shell（当成 40 毫米榴弹、不随距离掉）
  rh202 = { p0 = 55, fall = 15, t = "ke", spall = 16, n = 4, core = 1.0 },     -- Rh 202 20 毫米 DM63 脱壳穿甲弹（1 公里约 40 毫米）
  milan = { p0 = 530, t = "ce", spall = 20, n = 12, core = 2.2 },               -- 「米兰 2」单装药破甲约 530 毫米（不是串联：爆反挡得住）
  ac2a42 = { p0 = 70, fall = 25, t = "ke", spall = 18, n = 4, core = 1.2 },    -- BMP-2 / BMP-2M 的 2A42（3UBR6 / 3UBR8，同 ac30）
  ag30 = { p0 = 10, t = "he", spall = 24, n = 7, core = 0, blast = 1.2 },     -- BMPT 的 AG-30M 30 毫米榴弹（原来落到通用炮弹：40 毫米穿深，掀得动坦克顶）
  hj73c = { p0 = 650, t = "ce", spall = 20, n = 12, core = 2.2, tandem = true },   -- 红箭-73C 串联破甲（估）
  hj73c4 = { p0 = 650, t = "ce", spall = 20, n = 12, core = 2.2, tandem = true },  -- 04 式改的四联箱（同红箭-73C）
  rkt9 = { p0 = 22, t = "he", spall = 40, n = 14, core = 0, blast = 2.6 },         -- 04 式改的九管火箭巢：80 毫米杀爆火箭弹（同 S-8 杀爆型，估）
  ataka = { p0 = 800, t = "ce", spall = 20, n = 14, core = 2.6, tandem = true },   -- 9M120「攻击」串联破甲（BMPT、米-28N、卡-52）
  ac35 = { p0 = 60, fall = 25, t = "ke", spall = 18, n = 4, core = 1.0 },
  ac25 = { p0 = 62, fall = 22, t = "ke", spall = 18, n = 4, core = 1.1 },      -- 87 式的 KBA 25 毫米脱壳穿甲曳光弹（1 公里约 50 毫米）
  kpvt = { p0 = 40, fall = 16, t = "ke", spall = 10, n = 2, core = 0.5 },      -- BRDM-2 的 KPVT 14.5 毫米 B-32 穿甲燃烧弹（500 米约 32 毫米）
  ac30aa = { p0 = 55, fall = 25, t = "ke", spall = 18, n = 3, core = 1.0 },
  vulcan = { p0 = 30, fall = 20, t = "ke", spall = 18, n = 2, core = 0.6 },
  gau8 = { p0 = 75, fall = 25, t = "ke", spall = 18, n = 5, core = 1.4 },      -- A-10 的 30 毫米贫铀穿甲弹
  gun100 = { p0 = 40, t = "he", spall = 40, n = 18, core = 0, blast = 2.2 },    -- BMP-3 的 100 毫米榴弹
  gun73 = { p0 = 300, t = "ce", spall = 20, n = 10, core = 1.8 },
  m409 = { p0 = 500, t = "ce", spall = 24, n = 12, core = 2.4 },   -- M551 的 152 毫米多用途破甲弹
  tow2 = { p0 = 900, t = "ce", spall = 20, n = 14, core = 2.6, tandem = true },   -- 陶式 2A 串联破甲（前级引爆爆反）
  tow1 = { p0 = 600, t = "ce", spall = 20, n = 12, core = 2.2 },                  -- 11-27：M2 的 BGM-71C 改进型陶式（单装药，估）
  hj73 = { p0 = 425, t = "ce", spall = 20, n = 10, core = 1.8 },                  -- 11-27：86 式的红箭-73（仿 9M14，估）
  -- 11-27：M2 / M2A2 的 M242 25 毫米 M791 脱壳穿甲曳光弹。二审：原来每公里掉 16（1 公里 60、2 公里 44），掉得比公开数快——
  --   估（照战雷，同下面 M919）：战雷 wiki 1 公里 66～67、2 公里 55～56 毫米（钢铁猛兽数据表 2 公里 60）→ 炮口 76、每公里掉 10：66 / 56
  m242 = { p0 = 76, fall = 10, t = "ke", spall = 18, n = 4, core = 1.1 },
  m242m919 = { p0 = 100, fall = 14, t = "ke", spall = 18, n = 5, core = 1.2 },   -- 11-27：M2A3 的 M242 打 M919 贫铀长杆（估：同战雷，炮口约 100、2 公里约 74 毫米）
  malyutka = { p0 = 400, t = "ce", spall = 20, n = 10, core = 1.8 },
  konkurs = { p0 = 600, t = "ce", spall = 20, n = 12, core = 2.2 },               -- 9M113「竞技」
  kornet = { p0 = 1100, t = "ce", spall = 22, n = 14, core = 2.8, tandem = true },   -- 9M133「短号」串联破甲              -- 9M14「婴儿」             -- BMP-1 的 73 毫米 PG-15V 破甲弹
  hmg = { p0 = 25, fall = 10, t = "ke", spall = 10, n = 1, core = 0.4 },       -- 12.7 毫米穿甲弹
  rpg = { p0 = 500, t = "ce", spall = 22, n = 10, core = 1.8 },                -- 火箭筒（RPG-7 / PF-98 一类的串联破甲）
  c4 = { p0 = 120, t = "he", spall = 40, n = 14, core = 0, blast = 2.6 },
  manpads = { p0 = 40, t = "he", spall = 30, n = 6, core = 0, blast = 1.4 },
  s57e6 = { p0 = 40, t = "he", spall = 30, n = 6, core = 0, blast = 1.6 },
  s9m31 = { p0 = 30, t = "he", spall = 30, n = 5, core = 0, blast = 1.3 },     -- 箭-1 的 9M31（2.6 公斤破片战斗部）
}
-- 按武器的种类给（上面两张表都没有的）：导弹、火箭弹按破甲弹，炸弹、炮弹按杀爆
W.KIND = {
  agm = { p0 = 900, t = "ce", spall = 20, n = 14, core = 2.6 },     -- 空地导弹（地狱火、AKD-10 一类）
  missile = { p0 = 800, t = "ce", spall = 20, n = 12, core = 2.4 },
  rkt = { p0 = 120, t = "ce", spall = 22, n = 6, core = 1.0 },       -- 航空火箭弹
  rocket = { p0 = 120, t = "ce", spall = 22, n = 6, core = 1.0 },
  bomb = { p0 = 80, t = "he", spall = 45, n = 24, core = 0, blast = 4.0 },
  arty = { p0 = 50, t = "he", spall = 40, n = 18, core = 0, blast = 3.0 },
  mortar = { p0 = 25, t = "he", spall = 40, n = 10, core = 0, blast = 2.0 },
  shell = { p0 = 40, t = "he", spall = 40, n = 12, core = 0, blast = 2.2 },
  gun = { p0 = 8, fall = 5, t = "ke", spall = 0, n = 0, core = 0 },
  -- 11-29：反坦克导弹（kind = "atgm"）原来没有这一行——没写表项的导弹落到 gun（8 毫米）；兜底按单装药破甲 600 毫米
  atgm = { p0 = 600, t = "ce", spall = 20, n = 12, core = 2.2 },
}
-- 这一发的穿深：返回（毫米，表项）；distM 飞了多少米
-- 车上的武器表（VehDefs.W）没有 id 字段（飞机、舰艇、工事的有）：按表反查它在 VehDefs.W 里的键，W.WPN 才认得
--   （原来车载的 30 毫米炮、73 / 100 毫米炮都落到通用的「炮弹」40 毫米榴弹上）
local vehWid
local function widOf(w)
  if not vehWid then
    vehWid = {}
    local ok, VD = pcall(function() return require(script.Parent:FindFirstChild("VehDefs")) end)
    if ok and type(VD) == "table" and VD.W then
      for k, t in pairs(VD.W) do vehWid[t] = k end
    end
  end
  return w and vehWid[w]
end
function W.ammoOf(w)
  if not w then return W.KIND.gun end
  return (w.ammo and W.AMMO[w.ammo]) or (w.id and W.WPN[w.id]) or (w.base and w.base.id and W.WPN[w.base.id])
    or W.WPN[widOf(w) or ""] or W.WPN[widOf(w.base) or ""] or W.KIND[w.kind] or W.KIND.gun
end
function W.pen(w, distM)
  local a = W.ammoOf(w)
  local p = a.p0
  if a.fall and distM then p = math.max(a.p0 * 0.4, a.p0 - a.fall * distM / 1000) end
  return p, a
end
-- 单装药的聚能装药（爆反照挡火箭弹那样挡：TankMods.ERA 的 k，不是串联的 kt）：这一发自己登记的表项（W.AMMO / W.WPN）是破甲、又没写 tandem——
--   陶式 1（tow1）、红箭-73（hj73）、「婴儿」（malyutka）、「竞技」（konkurs）；串联的（陶式 2、「短号」、「反射」）、
--   只有按种类给的通用表项（飞机的空地导弹，不知道是哪种）都不算（11-27：原来 Era.lua 对导弹一律按串联算）
function W.singleCharge(w)
  local a = W.ammoOf(w)
  if a.t ~= "ce" or a.tandem then return false end
  for _, g in pairs(W.KIND) do
    if g == a then return false end
  end
  return true
end

---------------------------------------------------------------- 车里的乘员和模块（按型号的尺寸摆，缓存）

-- 每件：k 名字、kind crew / mod、role（乘员）、lo / hi 盒子（格）、tur 在炮塔系、hp 满血、ext 车外的（履带、炮管：没击穿也能打坏）
local cache = {}
local CREW = { drv = "drv", gnr = "gnr", cmd = "cmd", ldr = "ldr" }
W.ROLES = { "drv", "gnr", "cmd", "ldr" }
function W.layout(d)
  local hit = cache[d]
  if hit then return hit end
  local P = W.prof(d)
  local L, Wd, H = d.L, d.W, d.H
  local hH = d.hullH or H * 0.55
  local cl = d.clear or 1.2
  local fl = cl + 0.25              -- 车体底板（里面）
  local list = {}
  local function add(k, kind, lo, hi, extra)
    local it = { k = k, kind = kind, lo = lo, hi = hi, hp = (kind == "crew") and 100 or 100 }
    if extra then for a, b in pairs(extra) do it[a] = b end end
    table.insert(list, it)
    return it
  end
  local function crew(role, c, tur)   -- 一个人：约 0.6 × 0.95 × 0.6 米（坐着）
    return add(role, "crew", c - V(0.85, 1.35, 0.85), c + V(0.85, 1.35, 0.85), { role = role, tur = tur })
  end
  local T = d.turret
  local tp = T and T.pivot or V(0, hH, 0)
  local ts = T and T.size or V(Wd * 0.6, 2, L * 0.4)
  local bus = T and T.bustle or 0
  local lay = P.lay
  local nCrew = P.crew or ((lay == "w4") and 4 or 3)
  local gSide = (lay == "w4" or (lay == "b3" and P.gnrR)) and 1 or -1   -- 炮长在哪一边（方向机、高低机在炮长那侧）
  local dX = (P.drvX or 0) * Wd   -- 驾驶员横向位置
  local front, back = -L / 2, L / 2
  -- 履带 / 车轮（车外，侧面下半截）：打坏了动不了
  for s = -1, 1, 2 do
    local x0, x1 = s * (Wd / 2 - Wd * 0.13), s * (Wd / 2)
    add(s > 0 and "trackR" or "trackL", "mod", V(math.min(x0, x1), 0, front + 0.5), V(math.max(x0, x1), cl + 1.2, back - 0.5), { ext = true })
  end
  -- 炮管（炮塔系，在外面）、炮闩
  if d.gun and T then
    local gp = d.gun.pivot
    local cal = math.max(0.25, (d.gun.cal or 0.3))
    local len = d.gun.len or 8
    add("barrel", "mod", V(gp.X - cal, gp.Y - cal, gp.Z - len), V(gp.X + cal, gp.Y + cal, gp.Z - 1.2), { tur = true, ext = true })
    add("breech", "mod", V(gp.X - 0.7, gp.Y - 0.65, gp.Z - 0.4), V(gp.X + 0.7, gp.Y + 0.55, gp.Z + 2.6), { tur = true })
    -- 方向机（用户 11-28「方向机也要能被打坏」）：座圈前面、炮长那一侧（西方坦克炮长在右，苏式、步战车在左），
    --   电机 + 减速箱约 0.5 米见方，下半截在座圈以下（原来只有 1 格见方 ≈ 0.36 米，几乎打不着）
    local sd = gSide
    local rr = math.clamp(math.min(ts.X, ts.Z) * 0.36, 1.2, Wd * 0.36)
    local tc = V(sd * rr * 0.62, -0.35, -rr * 0.74)
    add("tdrive", "mod", tc - V(0.7, 0.65, 0.7), tc + V(0.7, 0.65, 0.7), { tur = true })
  end
  local engFront = (lay == "ifv" or lay == "apc" or lay == "light")   -- 发动机在前面的
  if engFront then
    local xs = (lay == "light") and -Wd * 0.3 or Wd * 0.04   -- 步战车：发动机在右前（驾驶员在左前）
    add("engine", "mod", V(xs, fl, front + L * 0.05), V(Wd * 0.36, hH - 0.3, front + L * 0.3))
    add("trans", "mod", V(-Wd * 0.3, fl, front + 0.3), V(Wd * 0.36, fl + 1.2, front + L * 0.06))
  else
    add("engine", "mod", V(-Wd * 0.32, fl, back - L * 0.3), V(Wd * 0.32, hH - 0.35, back - L * 0.08))
    add("trans", "mod", V(-Wd * 0.34, fl, back - L * 0.08), V(Wd * 0.34, fl + 1.3, back - 0.35))
  end
  -- 乘员
  local yS = fl + 1.35   -- 坐着的人中心离底板
  if lay == "w4" then
    crew("drv", V(dX, yS, front + L * 0.16))
    crew("gnr", V(1.35, -0.55, -0.9), true)     -- 炮长在右前（炮塔系，y 相对座圈：往下坐进车体）
    crew("cmd", V(1.5, 0.35, 0.9), true)        -- 车长在炮长后上
    crew("ldr", V(-1.45, -0.35, 0.1), true)     -- 装填手在左
    -- 炮塔里的弹：尾舱弹架（有泄压板的写 blowout）；豹 1 没有尾舱弹架，炮塔里那十几发在装填手那边的座圈旁
    if P.tAm == "ring" then
      add("ammo", "mod", V(-ts.X * 0.46, -1.1, -0.9), V(-ts.X * 0.2, 0.5, 1.3), { tur = true })
    else
      add("ammo", "mod", V(-ts.X * 0.4, 0.3, ts.Z / 2 - math.max(1.5, bus)), V(ts.X * 0.4, ts.Y - 0.4, ts.Z / 2 - 0.2), { tur = true, blow = P.blowout })
    end
    -- 车体里的弹（见文件头 hullAm）
    local ha = P.hullAm or "R"
    if ha == "L" then
      add("ammoH", "mod", V(dX - Wd * 0.42, fl, front + L * 0.07), V(dX - Wd * 0.14, hH - 0.35, front + L * 0.27), {})
    elseif ha == "rear" then
      add("ammoH", "mod", V(Wd * 0.10, fl, back - L * 0.37), V(Wd * 0.38, fl + 1.5, back - L * 0.31), {})
    elseif ha == "floor" then
      add("ammoH", "mod", V(tp.X - Wd * 0.30, fl, tp.Z - Wd * 0.22), V(tp.X + Wd * 0.30, fl + 0.75, tp.Z + Wd * 0.30), {})
    elseif dX ~= 0 then   -- 驾驶员不在正中（59 式这种在左前）：弹架挨着他右边一直到右侧装甲
      add("ammoH", "mod", V(dX + Wd * 0.13, fl, front + L * 0.06), V(Wd * 0.40, hH - 0.35, front + L * 0.24), {})
    else
      add("ammoH", "mod", V(Wd * 0.12, fl, front + L * 0.2), V(Wd * 0.36, fl + 1.6, front + L * 0.32), {})
    end
    if ha == "L" then   -- 弹架占了驾驶员左边：油箱在它后面的左侧、驾驶员后面的右侧
      add("fuelL", "mod", V(-Wd * 0.40, fl, front + L * 0.27), V(-Wd * 0.18, hH - 0.4, front + L * 0.36))
      add("fuelR", "mod", V(dX + Wd * 0.02, fl, front + L * 0.24), V(Wd * 0.40, hH - 0.4, front + L * 0.33))
    elseif dX < 0 then   -- 驾驶员在左前：油箱在他后面左侧、右前弹架的后面
      add("fuelL", "mod", V(-Wd * 0.40, fl, front + L * 0.25), V(-Wd * 0.16, hH - 0.4, front + L * 0.34))
      add("fuelR", "mod", V(Wd * 0.14, fl, front + L * 0.24), V(Wd * 0.40, hH - 0.4, front + L * 0.32))
    else
      add("fuelL", "mod", V(-Wd * 0.38, fl, front + L * 0.06), V(-Wd * 0.14, hH - 0.4, front + L * 0.24))
      add("fuelR", "mod", V(Wd * 0.14, fl, front + L * 0.06), V(Wd * 0.38, hH - 0.4, front + L * 0.2))
    end
  elseif lay == "b3" then
    -- 尾舱自动装弹机的三人坦克：驾驶员左前（KPz 70 坐在炮塔里的小舱），炮长、车长在炮塔里；弹在尾舱（隔板隔开、顶上泄压板），
    --   车体里另有一组备弹在驾驶员右边（勒克莱尔 18 发的弹筒、10 式驾驶员旁边的弹架，都没有泄压）
    if P.drvTur then crew("drv", V(-1.45, -0.45, -1.7), true)
    else crew("drv", V(dX, yS - 0.1, front + L * 0.15)) end
    crew("gnr", V(gSide * 1.35, -0.55, -0.6), true)
    crew("cmd", V(-gSide * 1.40, -0.25, 0.2), true)
    add("ammo", "mod", V(-ts.X * 0.38, 0.2, ts.Z / 2 - math.max(1.7, bus)), V(ts.X * 0.38, ts.Y - 0.45, ts.Z / 2 - 0.2), { tur = true, blow = P.blowout })
    local hx = P.drvTur and -Wd * 0.10 or (dX + Wd * 0.13)
    add("ammoH", "mod", V(hx, fl, front + L * 0.06), V(Wd * 0.40, hH - 0.35, front + L * 0.22), {})
    add("fuelL", "mod", V(-Wd * 0.40, fl, front + L * 0.24), V(-Wd * 0.16, hH - 0.4, front + L * 0.34))
    add("fuelR", "mod", V(Wd * 0.14, fl, front + L * 0.23), V(Wd * 0.40, hH - 0.4, front + L * 0.32))
  elseif lay == "bmpt" then
    -- BMPT「终结者」（11-29）：T-90 底盘；驾驶员正前，两名榴弹手（车头两具 AG-30M）坐在他左右两边；炮长、车长坐在无人战斗模块下面的
    --   车体里（炮塔篮，比坦克的炮塔乘员坐得更低）；30 毫米弹（两条弹链、850 发）在模块里两门炮下面——战雷的说法是跟乘员舱隔开：
    --   打中了炸开往外泄（blow：模块里的弹没了、炮打不了，车组没事），不会整车殉爆；前右油箱架、前左油箱
    crew("drv", V(0, yS - 0.2, front + L * 0.15))
    add("aglL", "crew", V(-Wd * 0.3, yS - 0.2, front + L * 0.17) - V(0.85, 1.35, 0.85), V(-Wd * 0.3, yS - 0.2, front + L * 0.17) + V(0.85, 1.35, 0.85), { role = "aglL" })
    add("aglR", "crew", V(Wd * 0.3, yS - 0.2, front + L * 0.17) - V(0.85, 1.35, 0.85), V(Wd * 0.3, yS - 0.2, front + L * 0.17) + V(0.85, 1.35, 0.85), { role = "aglR" })
    crew("gnr", V(-1.25, -1.1, -0.3), true)
    crew("cmd", V(1.25, -1.0, 0.1), true)
    add("ammo", "mod", V(-0.95, 1.0, 0.5), V(0.95, 2.3, 2.7), { tur = true, blow = true })
    add("fuelR", "mod", V(Wd * 0.14, fl, front + L * 0.26), V(Wd * 0.38, hH - 0.5, front + L * 0.34))
    add("fuelL", "mod", V(-Wd * 0.38, fl, front + L * 0.26), V(-Wd * 0.14, hH - 0.5, front + L * 0.34))
  elseif lay == "e3" then
    crew("drv", V(0, yS - 0.2, front + L * 0.15))
    crew("gnr", V(-1.35, -0.7, -0.4), true)     -- 炮长在左、车长在右（坐得低，炮塔里大半在座圈以下）
    crew("cmd", V(1.35, -0.55, -0.2), true)
    -- 转盘式自动装弹机：车体底板上、炮塔下面一圈（没有泄压，殉爆就是掀炮塔）
    add("ammo", "mod", V(tp.X - Wd * 0.36, fl, tp.Z - Wd * 0.34), V(tp.X + Wd * 0.36, fl + 1.0, tp.Z + Wd * 0.34))
    add("ammoH", "mod", V(Wd * 0.12, fl, front + L * 0.06), V(Wd * 0.38, hH - 0.5, front + L * 0.22))   -- 前右油箱架里的备弹
    add("fuelR", "mod", V(Wd * 0.12, fl, front + L * 0.22), V(Wd * 0.38, hH - 0.5, front + L * 0.32))
  else
    -- 步战车 / 装甲车 / 自行火炮：驾驶员在左前（发动机在前的）或正前（发动机在后的）
    local dx = engFront and -Wd * 0.25 or 0
    crew("drv", V(dx, yS, front + L * 0.16))
    if T and lay ~= "light" then
      crew("gnr", V(-1.2, -0.5, -0.2), true)
      if nCrew >= 3 then crew("cmd", V(1.2, -0.4, 0.2), true) end
      if nCrew >= 4 then crew("ldr", V(0, -0.6, 1.4), true) end
      add("ammo", "mod", V(-ts.X * 0.35, -1.2, 0.4), V(ts.X * 0.35, 0.4, ts.Z / 2 - 0.3), { tur = true })
    else
      if nCrew >= 2 then crew("cmd", V(-dx, yS, front + L * 0.16)) end
      if nCrew >= 3 then crew("gnr", V(0, hH + 0.4, front + L * 0.4)) end   -- 车顶的机枪手
      add("ammo", "mod", V(-Wd * 0.25, fl, front + L * 0.3), V(Wd * 0.25, fl + 1.2, front + L * 0.42))
    end
    add("fuelR", "mod", V(Wd * 0.14, fl, back - L * 0.2), V(Wd * 0.38, hH - 0.4, back - L * 0.05))
    if lay ~= "spg" and lay ~= "light" then   -- 载员舱（后半截）：打进去伤里面坐着的人
      add("troops", "mod", V(-Wd * 0.38, fl, front + L * 0.45), V(Wd * 0.38, hH - 0.3, back - L * 0.06), { troop = true })
    end
  end
  -- 观瞄（用户 11-26「不同部位被击中也要有不同效果……观瞄受损」）：炮长主瞄准镜的镜头（炮塔顶上 d.sight 那里，车外的）——
  --   破片、榴弹、机炮、大口径机枪都打得坏；受损：镜里裂纹、发糊；打坏：只剩最低倍率、热成像没了、裂成一片（客户端 SightDmg.lua），
  --   电脑开的车打坏了观瞄打得不准、发现得慢（AIVeh 按 G.wtOptK）。放在模块表最后（WtM 原来那些位不挪）
  if T and d.sight then
    local sp = d.sight
    add("optics", "mod", V(sp.X - 0.75, sp.Y - 0.45, sp.Z - 0.8), V(sp.X + 0.75, sp.Y + 0.8, sp.Z + 0.8), { tur = true, ext = true })
  end
  -- 高低机（同上，战雷的「垂直驱动」）：炮耳后面、炮闩旁边炮长那一侧；打坏了炮管抬不起也压不下。放在模块表最后（WtM 原来那些位不挪）
  if d.gun and T then
    local gp = d.gun.pivot
    local sd = gSide
    local x0, x1 = gp.X + sd * 0.78, gp.X + sd * 1.8
    add("edrive", "mod", V(math.min(x0, x1), gp.Y - 1.0, gp.Z + 0.15), V(math.max(x0, x1), gp.Y - 0.05, gp.Z + 1.45), { tur = true })
  end
  hit = { list = list, nCrew = nCrew, prof = P, hH = hH, tp = tp, ts = ts }
  cache[d] = hit
  return hit
end

-- 模块 k 在 WtM（服务器写的模块状态串，按布局里模块的顺序一位一位）里是第几位；没有这个模块 nil
function W.modIndex(d, k)
  local i = 0
  for _, it in ipairs(W.layout(d).list) do
    if it.kind ~= "crew" then
      i += 1
      if it.k == k then return i end
    end
  end
  return nil
end
-- 车上模块 k 现在的状态：2 好、1 受损、0 毁了（没有这个模块、还没写属性：2）
function W.modState(em, d, k)
  local i = em and d and W.modIndex(d, k)
  if not i then return 2 end
  local wm = em:GetAttribute("WtM")
  if type(wm) ~= "string" then return 2 end
  return tonumber(string.sub(wm, i, i)) or 2
end

---------------------------------------------------------------- 打在哪、多厚

-- 底座系的点、方向换到炮塔系（炮塔往右转 yaw 度为正，同 VehDefs.turretCF）
function W.toTur(d, p, yaw)
  local tp = d.turret and d.turret.pivot or V()
  local a = math.rad(yaw or 0)
  local c, s = math.cos(a), math.sin(a)
  local q = p - tp
  -- turretCF = base * CF(tp) * Angles(0, −a, 0)：逆变换是绕 y 转 +a（CFrame.Angles(0, θ, 0) 把 x 转到 (cos θ, 0, −sin θ)）
  return V(q.X * c + q.Z * s, q.Y, -q.X * s + q.Z * c)
end
function W.toTurDir(dir, yaw)
  local a = math.rad(yaw or 0)
  local c, s = math.cos(a), math.sin(a)
  return V(dir.X * c + dir.Z * s, dir.Y, -dir.X * s + dir.Z * c)
end
function W.fromTur(d, q, yaw)
  local tp = d.turret and d.turret.pivot or V()
  local a = math.rad(yaw or 0)
  local c, s = math.cos(a), math.sin(a)
  return tp + V(q.X * c - q.Z * s, q.Y, q.X * s + q.Z * c)
end

-- 老的盒子判法（11-24 起一直用的：整车一个盒子、车体 / 炮塔各一个，按来向哪个分量大定哪一面）：现在只在 W.where 沿线找不到装甲板时退回用
--   打中的点（底座系）、来向（底座系，单位向量）、炮塔转角 → 区域 zone（hull / tur）、面 face（f / s / r / t）、弱点系数、法线
function W.whereBox(d, p, dir, yaw)
  local lay = W.layout(d)
  local hH = lay.hH
  local T = d.turret
  if T and p.Y > hH - 0.15 then
    local q = W.toTur(d, p, yaw)
    local ts = lay.ts
    if math.abs(q.X) < ts.X / 2 + 0.6 and q.Z > -ts.Z / 2 - 1.2 and q.Z < ts.Z / 2 + 0.6 then
      local dq = W.toTurDir(dir, yaw)
      local face, n
      -- 按来向在炮塔系里哪个分量最大（盒子的哪一面迎着弹）
      if q.Y > ts.Y - 0.35 and -dq.Y > 0.5 then face, n = "t", V(0, 1, 0)
      elseif math.abs(dq.Z) >= math.abs(dq.X) then
        if dq.Z > 0 then face, n = "f", V(0, 0, -1) else face, n = "r", V(0, 0, 1) end
      else
        face, n = "s", V(dq.X > 0 and -1 or 1, 0, 0)
      end
      local weak = 1
      if face == "f" and math.abs(q.X) < 1.1 and math.abs(q.Y - (d.gun and d.gun.pivot.Y or 1)) < 0.7 then weak = 0.75 end   -- 炮盾
      if (face == "f" or face == "s") and q.Y < 0.45 then weak = math.min(weak, 0.55) end   -- 座圈一带
      if face == "s" and q.Z < 0 then face = "sf" end   -- 炮塔侧面前半截（更厚）
      return "tur", face, weak, n, q, dq
    end
  end
  local face, n
  if p.Y > hH - 0.4 and -dir.Y > 0.55 then face, n = "t", V(0, 1, 0)
  elseif math.abs(dir.Z) >= math.abs(dir.X) then
    if dir.Z > 0 then face, n = "f", V(0, 0, -1) else face, n = "r", V(0, 0, 1) end
  else
    face, n = "s", V(dir.X > 0 and -1 or 1, 0, 0)
  end
  local weak = 1
  local cl = d.clear or 1.2
  if face == "f" and p.Y < cl + (hH - cl) * 0.42 then weak = 0.55 end   -- 首下
  return "hull", face, weak, n, p, dir
end

-- 这一面的装甲（毫米）：ce 破甲弹用化学能那个数；b 车底按车顶的数（估：主战坦克车底、车顶都是二三十毫米），炮塔底按侧面
function W.armor(d, zone, face, t)
  local P = W.prof(d)
  local z = (zone == "tur" and P.tur) or P.hull
  if face == "b" then face = (zone == "tur") and "s" or "t" end
  local a = z[face] or z.s or z.f
  if not a then return 10 end
  return (t == "ce") and (a[2] or a[1]) or a[1]
end

-- 入射角（度，和法线的夹角）的余弦（85° 封顶、不小于 0.12）：等效厚度、下面按真板子算厚度都用这同一个
local function cosA(ang)
  return math.max(math.cos(math.rad(math.min(ang, 85))), 0.12)
end
W.cosA = cosA
-- 入射角下的等效厚度
function W.effective(mm, ang, t)
  local c = cosA(ang)
  local eff = mm / c
  if t == "ke" then eff = mm / (c ^ 0.82) end   -- 长杆弹斜着打，转正一点
  return eff
end
-- 跳弹的机会（0～1）：入射角从 a0 度起有可能、a1 度一定。sub（W.subOf 的弹种，服务器、客户端一样）细分（12-01，估，照战雷的手感）：
--   长杆尾翼稳定脱壳穿甲弹（fs）最不容易跳：78°～88°——M1、豹 2 那种 80° 上下的首上平着打过去一半左右滑开（原来 74°～82° 一律跳）；
--   老的脱壳穿甲弹（ds）76°～86°；全口径穿甲弹 / 穿甲爆破弹（ap / aphe）、机关炮弹（ac）钝，70°～80° / 72°～82°；
--   破甲弹太斜引信不发火 80°～86°（heat / tandem）；榴弹 68°～80°、碎甲弹 72°～84°；不知道弹种的照原来的（动能 74°～82°、破甲 78°～84°、别的 66°～78°）
W.RIC = { fs = { 78, 88 }, ds = { 76, 86 }, ap = { 70, 80 }, aphe = { 70, 80 }, ac = { 72, 82 }, heat = { 80, 86 }, tandem = { 80, 86 },
  he = { 68, 80 }, hesh = { 72, 84 } }
function W.ricochet(t, ang, sub)
  local r = sub and W.RIC[sub]
  local a0, a1
  if r then a0, a1 = r[1], r[2]
  elseif t == "ke" then a0, a1 = 74, 82 elseif t == "ce" then a0, a1 = 78, 84 else a0, a1 = 66, 78 end
  return math.clamp((ang - a0) / (a1 - a0), 0, 1)
end

-- 这一发是哪一类弹（X 光回放、各弹种打进车里的效果、跳弹门槛都按它；原来在服务器 Wt.lua 的 xrSub，挪到这里给客户端的穿深指示一起用）：
--   表里写了 sub 就用它，没写按参数推：heat 破甲 / tandem 串联破甲 / he 杀爆 / hesh 碎甲 / ac 机炮机枪的小弹 / ds 脱壳穿甲（每公里掉 50 毫米以上的老弹）/
--   fs 长杆尾翼稳定脱壳穿甲（弹芯长）/ ap 全口径穿甲 / aphe 穿甲爆破（带炸药，穿进去延时爆）
local SUB_KEY = { br412d = "aphe" }   -- 59 式的钝头穿甲弹：苏式 BR-412 一族带炸药
local ammoKey = nil
function W.subOf(a)
  if not a then return nil end
  if a.sub then return a.sub end
  if not ammoKey then
    ammoKey = {}
    for k, v in pairs(W.AMMO) do ammoKey[v] = k end
    for k, v in pairs(W.WPN) do ammoKey[v] = k end
  end
  local key = ammoKey[a]
  if key and SUB_KEY[key] then return SUB_KEY[key] end
  if a.t == "ce" then return a.tandem and "tandem" or "heat" end
  if a.t == "he" or a.t == "hesh" then return a.t end
  if (a.p0 or 0) < 120 then return "ac" end
  if (a.fall or 0) >= 50 then return "ds" end
  if (a.core or 0) >= 2.8 then return "fs" end
  return "ap"
end

---------------------------------------------------------------- 真外形（12-01，用户「把123做掉」：炮弹打在车的真外形上、装甲是一块块斜着的板）
-- 每型的外形在 ArmorMeta（tools/models/armorfit.py 按原模型拟合的）：车体 1～2 块凸多面体（底座系）、炮塔一块（炮塔系，跟着炮塔转）、
--   炮塔顶上的车长塔 / 镜座小盒子、两侧履带（连侧裙）的盒子；没有的型号按型号表尺寸现拼一个（paramShape）。
-- 每块板的厚度照 W.PROF（视线厚度表，平着正对打过来的那一发）：板的法线和它那一类的基准方向（正面 −Z、后面 +Z、侧面 ±X、顶 +Y、底 −Y）
--   夹 θ 度，板厚 = 表里的数 × cos θ^0.82（动能弹；别的弹 × cos θ）——平着正对那一类打过来，入射角正好是 θ，等效厚度还是表里那个数（原来的平衡不变）；
--   斜着打、从上往下打、车体斜着摆、炮塔颊板、圆炮塔这些就按真板子的角度算了。
-- 弱点照旧（系数不变）：首下 0.55、座圈一带 0.55、炮盾 0.75；新加车长塔 / 炮塔顶的镜座（小盒子，厚度见 cupMm）、驾驶员窗口一带 0.7（估）
local CLS = { "f", "s", "r", "t", "b", "int" }
W.CLS = CLS
W.WEAK = { lfp = 0.55, ring = 0.55, mant = 0.75, drv = 0.7 }
W.RING = 0.45   -- 座圈那一圈：炮塔多面体最低处往上多少格（同原来炮塔系 y < 0.45）
-- 履带当间隔装甲（12-01）：动能弹穿过履带掉 trkMm 毫米（打得斜就多：÷ 入射角余弦，最多 ÷ 0.35）；破甲 / 聚能弹在履带外面就起爆，
--   先掉同样的毫米数，射流隔着空当（履带外沿到车体侧面板，米）每米再掉 45%（最多掉到三成）——估，照战雷「间隔装甲挡破甲弹」的手感
W.TRK_MM = { tank = 20, apc = 15, aa = 12, arty = 12 }
W.GAP_K = 0.45

local AM = nil   -- ArmorMeta（懒加载：没有这个模块也照样能跑，全按参数化外形）
local function armorMeta()
  if AM == nil then
    AM = false
    pcall(function()
      local m = script and script.Parent and script.Parent:FindFirstChild("ArmorMeta")
      if m then AM = require(m) end
    end)
  end
  return AM or nil
end

-- 一块凸多面体：P 平面串（每个平面 6 个数：法线 x y z、d、类、面积），n 平面数；平面法线再归一化一遍（文件里只写了 3 位小数）
local function mkPoly(P, tur)
  local n = math.floor(#P / 6)
  local Q = table.create and table.create(n * 6) or {}
  for i = 0, n - 1 do
    local b = i * 6
    local x, y, z = P[b + 1], P[b + 2], P[b + 3]
    local m = math.sqrt(x * x + y * y + z * z)
    if m < 1e-6 then m = 1 end
    Q[b + 1], Q[b + 2], Q[b + 3], Q[b + 4], Q[b + 5], Q[b + 6] = x / m, y / m, z / m, P[b + 4], P[b + 5], P[b + 6]
  end
  return { P = Q, n = n, tur = tur or false }
end
-- 平面串（按 { 法线, d, 类 } 写起来方便）
local function plane(list, nx, ny, nz, px, py, pz, c)
  local m = math.sqrt(nx * nx + ny * ny + nz * nz)
  nx, ny, nz = nx / m, ny / m, nz / m
  local k = #list
  list[k + 1], list[k + 2], list[k + 3], list[k + 4], list[k + 5], list[k + 6] = nx, ny, nz, nx * px + ny * py + nz * pz, c, 0
end

-- 按型号表尺寸现拼的外形（ArmorMeta 里没有的型号：PGZ-07、LD-2000、零件拼的车；模型姿势不对的 M270、爱国者、C-RAM）：
--   同 VehModels 零件拼的车：履带车上车体全宽（翼子板那一层往上）、下车体在两条履带中间（宽 W − 2 × 履带宽 max(1.2, W × 0.16)），
--   首上按布局斜（坦克 70°、步战车 60°、别的 50°，估）、首下往后下斜 50°；轮式车一块，前后斜一点；
--   炮塔：转轴往上 size.Y 高、size.X 宽、size.Z 长的盒子（楔形炮塔正面两块颊板 45°、圆炮塔四个角切掉），没有炮塔、炮在车体正面的（turret.arc）只算炮盾那一块
local function paramShape(d)
  local P = W.prof(d)
  local L, Wd, H = d.L or 20, d.W or 9, d.H or 7
  local hH = d.hullH or H * 0.55
  local cl = d.clear or 1.2
  local x2, z2 = Wd / 2, L / 2
  local lay = P.lay
  local up = (lay == "w4" or lay == "e3" or lay == "b3" or lay == "bmpt") and 70 or ((lay == "ifv" or lay == "ifvr") and 60 or 50)
  local sh = { polys = {}, boxes = {}, param = true }
  if d.arch == "tracked" then
    local tw = math.max(1.2, Wd * 0.16)
    local xin = x2 - tw
    local ys = math.min(hH - 0.8, cl + (hH - cl) * 0.55)
    sh.ys = ys
    local yn = ys + 0.25   -- 车头（首上、首下的交线）
    local run = math.min((hH - yn) * math.tan(math.rad(up)), L * 0.3)
    local U = {}
    plane(U, 1, 0, 0, x2, 0, 0, 2) plane(U, -1, 0, 0, -x2, 0, 0, 2)
    plane(U, 0, 1, 0, 0, hH, 0, 4) plane(U, 0, -1, 0, 0, ys, 0, 5)
    plane(U, 0, 0, 1, 0, 0, z2, 3) plane(U, 0, 0, -1, 0, 0, -z2, 1)
    plane(U, 0, run, -(hH - yn), 0, yn, -z2, 1)   -- 首上
    table.insert(sh.polys, mkPoly(U))
    local Lw = {}
    local back = math.min((ys - cl) * math.tan(math.rad(50)), L * 0.2)
    plane(Lw, 1, 0, 0, xin, 0, 0, 2) plane(Lw, -1, 0, 0, -xin, 0, 0, 2)
    plane(Lw, 0, 1, 0, 0, ys, 0, 6) plane(Lw, 0, -1, 0, 0, cl, 0, 5)
    plane(Lw, 0, 0, 1, 0, 0, z2 * 0.97, 3) plane(Lw, 0, 0, -1, 0, 0, -z2, 1)
    plane(Lw, 0, -back, -(ys - cl), 0, ys, -z2, 1)   -- 首下
    table.insert(sh.polys, mkPoly(Lw))
    sh.trk = { { xin, x2, 0, ys, -z2 + 0.5, z2 - 0.5 }, { xin, x2, 0, ys, -z2 + 0.5, z2 - 0.5 } }
  else
    local Hh = {}
    local yb = cl
    plane(Hh, 1, 0, 0, x2 - 0.2, 0, 0, 2) plane(Hh, -1, 0, 0, -(x2 - 0.2), 0, 0, 2)
    plane(Hh, 0, 1, 0, 0, hH, 0, 4) plane(Hh, 0, -1, 0, 0, yb, 0, 5)
    plane(Hh, 0, 0, 1, 0, 0, z2, 3) plane(Hh, 0, 0, -1, 0, 0, -z2, 1)
    local run = math.min((hH - yb) * 0.5 * math.tan(math.rad(up)), L * 0.2)
    plane(Hh, 0, run, -(hH - yb) * 0.5, 0, (hH + yb) / 2, -z2, 1)   -- 车头上半截斜
    table.insert(sh.polys, mkPoly(Hh))
  end
  local T = d.turret
  if T then
    local ts = T.size or V(Wd * 0.6, 2, L * 0.4)
    local Tp = {}
    if T.arc then   -- 没有炮塔（SU-100 这种）：炮盾一块，转轴就是球形炮盾的中心
      plane(Tp, 1, 0, 0, 1.1, 0, 0, 2) plane(Tp, -1, 0, 0, -1.1, 0, 0, 2)
      plane(Tp, 0, 1, 0, 0, 1.0, 0, 4) plane(Tp, 0, -1, 0, 0, -1.0, 0, 5)
      plane(Tp, 0, 0, 1, 0, 0, 0.6, 3) plane(Tp, 0, 0, -1, 0, 0, -1.2, 1)
      sh.mant = { -1.1, -1.0, -1.2, 1.1, 1.0, 0.6 }
    else
      local tx, tz, ty = ts.X / 2, ts.Z / 2, ts.Y
      plane(Tp, 1, 0, 0, tx, 0, 0, 2) plane(Tp, -1, 0, 0, -tx, 0, 0, 2)
      plane(Tp, 0, 1, 0, 0, ty, 0, 4) plane(Tp, 0, -1, 0, 0, 0, 0, 5)
      plane(Tp, 0, 0, 1, 0, 0, tz, 3) plane(Tp, 0, 0, -1, 0, 0, -tz, 1)
      if T.style == "wedge" then   -- 楔形：正面两块 45° 的颊板
        plane(Tp, 1, 0, -1, tx * 0.45, 0, -tz, 1) plane(Tp, -1, 0, -1, -tx * 0.45, 0, -tz, 1)
      elseif T.style == "round" or T.style == "abrams" then   -- 圆炮塔 / 艾布拉姆斯：四个角切掉、正面上沿斜
        plane(Tp, 1, 0, -1, tx * 0.7, 0, -tz, 1) plane(Tp, -1, 0, -1, -tx * 0.7, 0, -tz, 1)
        plane(Tp, 1, 0, 1, tx * 0.7, 0, tz, 3) plane(Tp, -1, 0, 1, -tx * 0.7, 0, tz, 3)
        plane(Tp, 0, 1, -1, 0, ty, -tz * 0.6, 1)
      end
      local gp = d.gun and d.gun.pivot
      local gy = gp and gp.Y or ty * 0.5
      sh.mant = { -1.1, gy - 0.7, -tz - 1.0, 1.1, gy + 0.7, -tz + 1.0 }
      if d.cupola and (d.cat == "tank") then
        local c = d.cupola
        table.insert(sh.boxes, { c.X - 0.75, ty, c.Z - 0.75, c.X + 0.75, ty + 0.6, c.Z + 0.75, "cup" })
      end
    end
    table.insert(sh.polys, mkPoly(Tp, true))
    sh.tb = T.arc and -1.0 or 0
  end
  return sh
end
W.paramShape = paramShape

local shapes = {}
local shapeOf = setmetatable({}, { __mode = "k" })   -- 按型号表（d）直接查：客户端每帧都要，不拼字符串
-- 这一型的外形（缓存）：ArmorMeta 里有这个模型（d.model，VehDefs 按 ImportedMeta 的 alias 写的）就用拟合的，没有按型号表拼
function W.shape(d)
  local hit = shapeOf[d]
  if hit then return hit end
  local ck = (d.id or "?") .. "|" .. (d.model or "")
  hit = shapes[ck]
  if hit then
    shapeOf[d] = hit
    return hit
  end
  local A = armorMeta()
  local m = A and d.model and A[d.model]
  local sh
  if m and m.h then
    sh = { polys = {}, boxes = {}, key = d.model }
    for _, P in ipairs(m.h) do table.insert(sh.polys, mkPoly(P, false)) end
    if m.t and d.turret then table.insert(sh.polys, mkPoly(m.t, true)) end
    for i, b in ipairs(m.c or {}) do
      table.insert(sh.boxes, { b[1], b[2], b[3], b[4], b[5], b[6], (i == 1 and d.cat == "tank") and "cup" or "sight" })
    end
    sh.ys, sh.tb, sh.mant, sh.trk, sh.hb, sh.tbb = m.ys, m.tb or 0, m.m, m.k, m.hb, m.tbb
  else
    sh = paramShape(d)
  end
  -- 弱点要的数：首下按高度认的那一条（老规矩：离地 cl + (车体高 − cl) × 0.42 以下）、驾驶员窗口一带（坦克：驾驶员前上方、车体顶前沿那一截）
  local lay = W.layout(d)
  local cl = d.clear or 1.2
  sh.lfpY = cl + (lay.hH - cl) * 0.42
  local P = lay.prof
  if d.cat == "tank" and (P.lay == "w4" or P.lay == "e3" or P.lay == "b3" or P.lay == "bmpt") and not P.drvTur then
    local dX = (P.drvX or 0) * d.W
    sh.drv = { dX - 0.9, dX + 0.9, -d.L / 2 + d.L * 0.06, -d.L / 2 + d.L * 0.26, lay.hH - 0.9 }
  end
  sh.trkMm = W.TRK_MM[d.cat or ""] or 12
  shapes[ck] = sh
  shapeOf[d] = sh
  return sh
end

-- 射线打一块凸多面体（平面 n·p ≤ d 在里面）：起点 (ox,oy,oz)、方向 (dx,dy,dz)、tmax 以内——返回进去的距离、从第几个平面进去的；
--   起点已经在里面（或者打不着）返回 nil
local function rayPoly(P, n, ox, oy, oz, dx, dy, dz, tmax)
  local tin, tout, kin = -1e30, tmax, 0
  for i = 0, n - 1 do
    local b = i * 6
    local nx, ny, nz = P[b + 1], P[b + 2], P[b + 3]
    local den = nx * dx + ny * dy + nz * dz
    local dist = P[b + 4] - (nx * ox + ny * oy + nz * oz)
    if den < -1e-9 then
      local t = dist / den
      if t > tin then tin, kin = t, i end
    elseif den > 1e-9 then
      local t = dist / den
      if t < tout then tout = t end
    elseif dist < 0 then
      return nil
    end
    if tin > tout then return nil end
  end
  if kin < 0 or tin < 0 or tin == -1e30 then return nil end
  return tin, kin
end
W.rayPoly = rayPoly
-- 射线打轴对齐的盒子：进去的距离、从哪一面进去（1 −X 2 +X 3 −Y 4 +Y 5 −Z 6 +Z），出来的距离（三个轴一个一个夹，不建表）
local function slab1(o, dd, lo, hi, tin, tout, face, a)
  if math.abs(dd) < 1e-9 then
    if o < lo or o > hi then return nil end
    return tin, tout, face
  end
  local t0, t1 = (lo - o) / dd, (hi - o) / dd
  local f = a * 2 - 1
  if t0 > t1 then t0, t1, f = t1, t0, a * 2 end
  if t0 > tin then tin, face = t0, f end
  if t1 < tout then tout = t1 end
  if tin > tout then return nil end
  return tin, tout, face
end
local function rayBox(x0, y0, z0, x1, y1, z1, ox, oy, oz, dx, dy, dz, tmax)
  local tin, tout, face = slab1(ox, dx, x0, x1, -1e30, tmax, 0, 1)
  if not tin then return nil end
  tin, tout, face = slab1(oy, dy, y0, y1, tin, tout, face, 2)
  if not tin then return nil end
  tin, tout, face = slab1(oz, dz, z0, z1, tin, tout, face, 3)
  if not tin or tin < 0 or face == 0 then return nil end
  return tin, face, tout
end
W.rayBox = rayBox
local BOXN = { { -1, 0, 0 }, { 1, 0, 0 }, { 0, -1, 0 }, { 0, 1, 0 }, { 0, 0, -1 }, { 0, 0, 1 } }
local BOXC = { 2, 2, 5, 4, 1, 3 }   -- 盒子各面的类（−X / +X 侧、−Y 底、+Y 顶、−Z 正面、+Z 后面）

-- 车长塔 / 镜座的装甲（毫米，估）：铸钢的小塔，比炮塔顶厚、比炮塔正面薄得多——max(炮塔顶 × 1.5, 炮塔正面 × 0.25)
function W.cupMm(d, t)
  local P = W.prof(d)
  local z = P.tur or P.hull
  local top = z.t or z.s or { 10, 10 }
  local fr = z.f or top
  local i = (t == "ce") and 2 or 1
  return math.max((top[i] or top[1]) * 1.5, (fr[i] or fr[1]) * 0.25)
end

-- 一发弹（底座系起点 o、单位方向 dir、最远 len 格）打这辆车（炮塔转角 yaw 度）：先碰到的那块装甲板，没打着装甲返回 nil
--   t：弹的类型（ke / ce / he / hesh，W.pen 返回的表项 .t），sub：W.subOf 的弹种（跳弹门槛按它细分，可以不给）；
--   out：给了就填它（客户端每帧都算，省得每次新建表）。返回的表：
--     zone（hull 车体 / tur 炮塔 / trk 只打在履带上）、face（f / s / sf / r / t / b）、cls（ArmorMeta 的类号）、label（板的名字：Lang 的 wt.pl.<label>）、
--     weak 弱点系数、dist 离起点多远、p 打中的点（底座系）、n 板朝外的法线（底座系）、q 炮塔系的点（打在炮塔上时）、
--     ke / ce 这块板两种弹的厚度（毫米，已乘弱点）、mm 这一发按的厚度、ang 入射角（度）、eff 等效厚度、rp 跳弹机会、
--     trk 先穿过了履带（间隔装甲）、trkMm 履带掉多少、gap 履带外沿到这块板多远（米）——穿深按 W.spaced 扣
function W.hitPlate(d, yaw, o, dir, len, t, sub, out)
  t = t or "ke"
  local sh = W.shape(d)
  local ox, oy, oz = o.X, o.Y, o.Z
  local dx, dy, dz = dir.X, dir.Y, dir.Z
  local tp = d.turret and d.turret.pivot
  local a = math.rad(yaw or 0)
  local c, s = math.cos(a), math.sin(a)
  -- 炮塔系的射线（同 W.toTur / W.toTurDir）
  local qx, qy, qz, ex, ey, ez = 0, 0, 0, 0, 0, 0
  if tp then
    local px, pz = ox - tp.X, oz - tp.Z
    qx, qy, qz = px * c + pz * s, oy - tp.Y, -px * s + pz * c
    ex, ey, ez = dx * c + dz * s, dy, -dx * s + dz * c
  end
  local bestT, bestPoly, bestK, bestBox = len, nil, nil, nil
  for _, poly in ipairs(sh.polys) do
    local tt, k
    if poly.tur then
      if tp then tt, k = rayPoly(poly.P, poly.n, qx, qy, qz, ex, ey, ez, bestT) end
    else
      tt, k = rayPoly(poly.P, poly.n, ox, oy, oz, dx, dy, dz, bestT)
    end
    if tt and tt < bestT and poly.P[k * 6 + 5] ~= 6 then bestT, bestPoly, bestK, bestBox = tt, poly, k, nil end
  end
  if tp then
    for _, b in ipairs(sh.boxes) do
      local tt, f = rayBox(b[1], b[2], b[3], b[4], b[5], b[6], qx, qy, qz, ex, ey, ez, bestT)
      if tt and tt < bestT then bestT, bestPoly, bestK, bestBox = tt, nil, f, b end
    end
  end
  -- 履带（间隔装甲）：在打着的那块板前面先穿过哪一边的履带
  local trkT, trkF, trkS = nil, nil, nil
  if sh.trk then
    for i, k in ipairs(sh.trk) do
      local sg = (i == 1) and -1 or 1
      local x0, x1 = k[1] * sg, k[2] * sg
      if x0 > x1 then x0, x1 = x1, x0 end
      local tt, f = rayBox(x0, k[3], k[5], x1, k[4], k[6], ox, oy, oz, dx, dy, dz, len)
      if tt and tt < bestT and (not trkT or tt < trkT) then trkT, trkF, trkS = tt, f, sg end
    end
  end
  if not bestPoly and not bestBox and not trkT then return nil end
  out = out or {}
  local P = W.prof(d)
  local zone, face, cls, nx, ny, nz, label, weak
  local T = bestT
  if bestPoly or bestBox then
    if bestPoly then
      local b = bestK * 6
      nx, ny, nz, cls = bestPoly.P[b + 1], bestPoly.P[b + 2], bestPoly.P[b + 3], bestPoly.P[b + 5]
      zone = bestPoly.tur and "tur" or "hull"
    else
      local bn = BOXN[bestK]
      nx, ny, nz, cls = bn[1], bn[2], bn[3], BOXC[bestK]
      zone = "tur"
    end
    face = CLS[cls] or "s"
  else   -- 只打在履带上（车底下、贴着履带擦过去）：没碰到车体装甲
    T = trkT
    local bn = BOXN[trkF]
    nx, ny, nz = bn[1], bn[2], bn[3]
    zone, face, cls, label = "trk", "s", 2, "trk"
  end
  local px, py, pz = ox + dx * T, oy + dy * T, oz + dz * T
  local hx, hy, hz = 0, 0, 0   -- 炮塔系的点
  if zone == "tur" then
    hx, hy, hz = qx + ex * T, qy + ey * T, qz + ez * T
  end
  -- 板朝外的法线：炮塔上的在炮塔系，换回底座系（同 W.fromTur 的转法）
  local wx, wy, wz = nx, ny, nz
  if zone == "tur" then wx, wz = nx * c - nz * s, nx * s + nz * c end
  -- 这一类的基准方向（正面 −Z、后面 +Z、侧面 ±X、顶 +Y、底 −Y），板的法线和它夹多少度（在板自己的坐标系里算：炮塔的板按炮塔系）
  local refc
  if face == "f" then refc = -nz elseif face == "r" then refc = nz elseif face == "t" then refc = ny elseif face == "b" then refc = -ny
  else refc = math.abs(nx) end
  local theta = math.deg(math.acos(math.clamp(refc, -1, 1)))
  weak = 1
  if zone == "hull" then
    if face == "f" then
      if ny < -0.05 or (ny <= 0.2 and py < sh.lfpY) then label, weak = "lfp", W.WEAK.lfp else label = "ufp" end
    elseif face == "s" then label = trkT and "hsideTrk" or "hside"
    elseif face == "r" then label = "hrear"
    elseif face == "t" then label = "hroof"
    else label = "belly" end
    local dv = sh.drv
    if dv and (label == "ufp" or label == "hroof") and px > dv[1] and px < dv[2] and pz > dv[3] and pz < dv[4] and py > dv[5] then
      label, weak = "drv", W.WEAK.drv
    end
  elseif zone == "tur" then
    if bestBox then
      label = bestBox[7] or "sight"
    else
      local ring = (sh.tb or 0) + W.RING
      local m = sh.mant
      if face == "f" and m and hx > m[1] and hx < m[4] and hy > m[2] and hy < m[5] then label, weak = "mant", W.WEAK.mant
      elseif face == "f" then label = "tf"
      elseif face == "s" then label = (hz < 0 and P.tur and P.tur.sf) and "tsf" or "ts"
      elseif face == "r" then label = "tr"
      elseif face == "t" then label = "tt"
      else label = "ring" end
      if face ~= "t" and hy < ring and label ~= "mant" then label, weak = "ring", math.min(weak, W.WEAK.ring) end
      if face == "s" and hz < 0 and P.tur and P.tur.sf then face = "sf" end
    end
  end
  -- 板厚：表里那一类的数 × 弱点 × cos θ^0.82（动能弹）/ cos θ（别的）；车长塔 / 镜座按 cupMm；只打在履带上按履带厚
  local ke, ce
  if label == "cup" or label == "sight" then
    ke, ce = W.cupMm(d, "ke"), W.cupMm(d, "ce")
  elseif zone == "trk" then
    ke, ce = sh.trkMm, sh.trkMm
  else
    local cth = cosA(theta)
    ke = W.armor(d, zone, face, "ke") * weak * (cth ^ 0.82)
    ce = W.armor(d, zone, face, "ce") * weak * cth
  end
  local ang = math.deg(math.acos(math.clamp(-(dx * wx + dy * wy + dz * wz), -1, 1)))
  local mm = (t == "ce") and ce or ke
  if t ~= "ke" and t ~= "ce" and zone ~= "trk" and label ~= "cup" and label ~= "sight" then
    mm = W.armor(d, zone, face, t) * weak * cosA(theta)   -- 榴弹这类按 cos θ（等效厚度那边也是 ÷ cos）
  end
  local eff
  if sub == "hesh" then   -- 碎甲弹：炸药饼拍在装甲上起爆、靠冲击波崩内壁——倾角影响小得多（同原来 Wt.lua）
    eff = mm * (1 + 0.35 * (1 / math.max(math.cos(math.rad(math.min(ang, 80))), 0.17) - 1))
  else
    eff = W.effective(mm, ang, t)
  end
  out.zone, out.face, out.cls, out.label, out.weak = zone, face, cls, label, weak
  out.dist, out.p, out.n = T, V(px, py, pz), V(wx, wy, wz)
  out.q = (zone == "tur") and V(hx, hy, hz) or nil
  out.qn = (zone == "tur") and V(nx, ny, nz) or nil
  out.ke, out.ce, out.mm, out.ang, out.eff, out.theta = ke, ce, mm, ang, eff, theta
  out.rp = W.ricochet(t, ang, sub)
  -- 间隔装甲：先穿过了履带（打在车体侧面板上之前）
  out.trk, out.trkMm, out.gap, out.trkSide = nil, nil, nil, nil
  if trkT and zone ~= "trk" then
    local bn = BOXN[trkF]
    local ci = math.max(math.abs(bn[1] * dx + bn[2] * dy + bn[3] * dz), 0.35)
    out.trk, out.trkMm, out.gap, out.trkSide = true, sh.trkMm / ci, (T - trkT) / M, trkS
    out.trkP = V(ox + dx * trkT, oy + dy * trkT, oz + dz * trkT)
  else
    out.trkP = nil
  end
  return out
end

-- 世界坐标的一段射线（起点 o、整段向量 v；extra 往后再多看几格）打这辆车（rootCF：服务器命中盒 Root 的 CFrame——车底中心往上 H/2，yaw 炮塔转角）：
--   服务器 Wt.lua 的 G.wtShapeRay（炮弹、机枪弹按真外形挨打）、客户端的穿深指示（WtTank）都走这一个，同一条射线两边算出来一样。
--   返回 hitPlate 的表，另外带 wp / wn（打中的点、板朝外的法线，世界坐标）、trkWp（先穿过的履带那一点）
function W.plateWorld(d, rootCF, yaw, o, v, t, sub, out, extra)
  local L = v.Magnitude
  if L < 1e-6 then return nil end
  local base = rootCF * CFrame.new(0, -d.H / 2, 0)
  local H = W.hitPlate(d, yaw, base:PointToObjectSpace(o), base:VectorToObjectSpace(v / L), L + (extra or 0), t, sub, out)
  if H then
    H.wp = base:PointToWorldSpace(H.p)
    H.wn = base:VectorToWorldSpace(H.n)
    H.trkWp = H.trkP and base:PointToWorldSpace(H.trkP) or nil
  end
  return H
end

-- 穿过间隔装甲（履带）以后还剩多少穿深：动能弹掉履带那几毫米；破甲 / 聚能弹在履带上起爆，掉同样的毫米数，射流隔着空当每米再掉 GAP_K（最多掉到三成）
function W.spaced(H, pen, t)
  if not (H and H.trk) then return pen end
  local p = math.max(0, pen - (H.trkMm or 0))
  if t == "ce" then p = p * math.max(0.3, 1 - W.GAP_K * (H.gap or 0)) end
  return p
end

-- 打中的点（底座系）、来向（底座系，单位向量）、炮塔转角 → 区域 zone（hull / tur）、面 face（f / s / sf / r / t / b）、弱点系数、法线、点、来向——
--   老接口（X 光回放、老测试在用）：顺着来向在这一点前后各 R 格找真外形上那块板（炮塔上的法线、点、来向按炮塔系，同原来）；找不到退回老的盒子判法
function W.where(d, p, dir, yaw)
  local R = math.max(d.L or 20, d.W or 9, d.H or 7) + 4
  local H = W.hitPlate(d, yaw, p - dir * R, dir, R * 2, "ke")
  if not H or H.zone == "trk" then return W.whereBox(d, p, dir, yaw) end
  if H.zone == "tur" then
    return "tur", H.face, H.weak, H.qn, H.q, W.toTurDir(dir, yaw)
  end
  return "hull", H.face, H.weak, H.n, H.p, dir
end

-- 一根射线（底座系起点、方向、长度）穿过的零件：{ { it, t 进入时离起点多远 }, … } 按远近
local function slab(o, dv, lo, hi, len)
  local t0, t1 = 0, len
  for _, ax in ipairs({ "X", "Y", "Z" }) do
    local oo, dd, l, h = o[ax], dv[ax], lo[ax], hi[ax]
    if math.abs(dd) < 1e-6 then
      if oo < l or oo > h then return nil end
    else
      local a, b = (l - oo) / dd, (h - oo) / dd
      if a > b then a, b = b, a end
      if a > t0 then t0 = a end
      if b < t1 then t1 = b end
      if t0 > t1 then return nil end
    end
  end
  return t0
end
function W.trace(d, yaw, o, dv, len, skipExt)
  local lay = W.layout(d)
  local out = {}
  local oT, dT = W.toTur(d, o, yaw), W.toTurDir(dv, yaw)
  for _, it in ipairs(lay.list) do
    if not (skipExt and it.ext) then
      local t = it.tur and slab(oT, dT, it.lo, it.hi, len) or slab(o, dv, it.lo, it.hi, len)
      if t then table.insert(out, { it = it, t = t }) end
    end
  end
  table.sort(out, function(a, b) return a.t < b.t end)
  return out
end
-- 点在不在零件盒子里（底座系）
function W.inside(d, yaw, p, it, pad)
  pad = pad or 0
  local q = it.tur and W.toTur(d, p, yaw) or p
  return q.X >= it.lo.X - pad and q.X <= it.hi.X + pad and q.Y >= it.lo.Y - pad and q.Y <= it.hi.Y + pad and q.Z >= it.lo.Z - pad and q.Z <= it.hi.Z + pad
end
-- 零件中心（底座系；炮塔上的按现在的炮塔转角）
function W.center(d, yaw, it)
  local c = (it.lo + it.hi) / 2
  return it.tur and W.fromTur(d, c, yaw) or c
end

-- 一锥破片的方向（确定的伪随机：服务器、客户端回放画出来一样）：axis 弹道方向、half 半角（度）、n 根、seed
function W.cone(axis, half, n, seed)
  local out = {}
  local up = math.abs(axis.Y) < 0.9 and V(0, 1, 0) or V(1, 0, 0)
  local r1 = axis:Cross(up).Unit
  local r2 = axis:Cross(r1).Unit
  local s = (seed or 1) % 2147483647
  local function rnd() s = (s * 16807) % 2147483647 return s / 2147483647 end
  for i = 1, n do
    local a = rnd() * math.pi * 2
    local t = math.rad(half) * math.sqrt(rnd())
    local dv = (axis * math.cos(t) + (r1 * math.cos(a) + r2 * math.sin(a)) * math.sin(t)).Unit
    out[i] = dv
  end
  return out
end

-- 名字（客户端界面）：模块 / 乘员的中文名用 Lang 的 wt.<k>
W.MODS = { "engine", "trans", "trackL", "trackR", "barrel", "breech", "tdrive", "ammo", "ammoH", "fuelL", "fuelR", "troops", "optics", "edrive" }
W.M = M
return W
