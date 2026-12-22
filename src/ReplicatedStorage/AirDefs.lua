--!optimize 2
-- Roblox全面大战场——飞机、直升机的型号数据（服务器、客户端共用）：尺寸、飞行性能、航炮、挂点与可选挂载、预设方案、外形
--   单位：格（1 米约 2.8 格，和地面载具一样）。机体坐标：原点在机身中心（命中盒中心），X 右、Y 上、−Z 朝前（机头）
--   gearH：放下起落架停在地上时，原点离地多高；直升机是起落架 / 机轮着地时的高度
--   速度（格 / 秒）：stall 失速、vMil 不开加力的最大平飞速度、vAB 开加力；accel 军用推力的加速度；pitch / roll / yaw 每秒最多转几度；
--     g 最大过载（转弯角速度不超过 g × 重力 / 速度）
--   挂点 st：{ pos 挂点位置, bay 在哪个弹舱里（没有就是外挂）, opts 能挂什么, n 每种挂几枚（多联挂架） }；presets 预设方案（按挂点给武器，false 是空）
--   外形（客户端 AirModels 拼零件用）：机翼 / 鸭翼 / 平尾按梯形给（翼根 x、前缘 z、后缘 z，翼尖 x、前缘 z、后缘 z、高度 y），
--     垂尾按（x、根部前后缘 z、顶部前后缘 z、高、外倾角）；起落架、弹舱门、尾喷口的位置
local AirDefs = {}
local V = Vector3.new

AirDefs.M = 2.8   -- 1 米多少格
AirDefs.GRAV = 27.5   -- 飞行用的重力（格 / 秒²，9.8 米 / 秒²）
-- 抛射（用户 11-25「部分直升机我记得发射导弹是抛射」「或许不止直升机」）：发射后先不点火，t 秒以后发动机才着、开始制导
--   tube 筒射：抛射药把弹往前推出发射筒（毒刺约 28 米 / 秒，离开 8 米左右主发动机才点火，免得烧着射手 / 飞机）；
--   drop 弹射下落：弹舱、机身半埋挂点的弹射挂架（F-22 的 LAU-142、F-15 机身的 LAU-106、F-14 的 LAU-93、苏-27 进气道下的 AKU-470）
--   把弹往下推开约 7.6 米 / 秒，掉出气流再点火；cruise 涡喷巡航弹（鹰击-83K、KD-88）从挂架上投下，发动机起动要一会儿
--   f 往前推的速度、d 往下推的速度（格 / 秒，1 米 = 2.8 格）；挂点也能标 ej = true（那个挂点的弹一律弹射下落）
AirDefs.EJ = {
  tube = { t = 0.3, f = 14, d = 0 },   -- 用户 11-30「导弹是要从 0 加速飞出去的」：抛射药只把弹推出筒（5 米 / 秒），点火以后发动机从这儿往上加
  drop = { t = 0.45, f = 0, d = 21 },
  cruise = { t = 0.9, f = 0, d = 10 },
}

---------------------------------------------------------------- 机载武器

-- kind：gun 航炮（服务器按射速连发，一步一发弹丸带这一步所有弹的伤害）、aam 空空导弹（seeker ir 红外 / radar 雷达）、
--   agm 空地导弹、bomb 炸弹（guided 激光 / 卫星制导：锁了目标会往目标滑）、rkt 火箭弹（一个发射巢 tubes 发）
--   lockTime 锁定要几秒、cone 导引头能看到偏离机头多少度、turn 导弹每秒最多转几度、burn 发动机烧几秒（之后慢慢减速）
--   vs：对各类目标的倍数（同 Config）
local VS_GUN = { inf = 1, light = 1, armor = 0.18, air = 1.5, ship = 0.3, fort = 0.5 }
local VS_AAM = { inf = 0.3, light = 0.4, armor = 0.1, air = 1, ship = 0.2, fort = 0.1 }
local VS_AGM = { inf = 1, light = 1.3, armor = 1, air = 0.3, ship = 0.8, fort = 1.2 }
local VS_BOMB = { inf = 1, light = 1.2, armor = 0.85, air = 0.2, ship = 1, fort = 1.4 }
local VS_RKT = { inf = 1, light = 1.3, armor = 0.6, air = 0.5, ship = 0.5, fort = 1.0 }   -- 12-02 晚「火箭弹杀伤力偏低」：打车、工事、船都重一档（战雷式的车按 WtDamage 的穿深、装药算）
-- 固定翼航炮照真炮（12-19 第九十八包，用户「飞机的机炮可以做的真实一点，根据每个飞机不一样的那种去设定一下」「拟真度拉满」）：
--   跟直升机的炮一样走真弹道（mv 初速、kd 阻力、effM 有效射程，文件末尾那一段算 speed / drag / life）、弹链（belt：WtDamage.AMMO 的弹，
--   tr 的是曳光弹——客户端只画那几发的光）、散布（disp：真炮 80% 的弹落在多大的圈里折成标准差）、hot（连着打几秒开始可能卡壳：
--   转管炮能一口气打完，单管 / 双管的气退炮炮管热得快）。新加的：
--   spin 转管炮的预转（扣扳机以后几秒转到满射速：头几发慢，「嗡——」地加上去）；recoil 后坐力（千牛：Fly.lua 按这架飞机的质量掉速度）；
--   打飞机：一发榴弹打中战斗机（760 血上下）照战雷的量级——30 毫米四发上下、23 毫米七发、20 毫米九发（vs.air × 弹的 ak）；
--   原来一律 2100 格 / 秒（约 750 米 / 秒）、没有阻力、重力只有一成、每发都是曳光、30 毫米要打十七发
local VS_AGUN = { inf = 1, light = 1, armor = 0.18, air = 5.0, ship = 0.3, fort = 0.5 }
AirDefs.W = {
  --   GSh-30-1（9A-4071K，30×165）：苏-27 / 30 / 33 / 35、歼-11 / 15 / 16、米格-29、苏-57——单管、水冷，每分钟 1500～1800 发（取 1650），
  --   初速 860 米 / 秒，弹 390 克；备弹 150 发（一口气打完 5.5 秒）；后坐约 50 千牛。弹链：OFZ、OFZ、BR、OR（每四发一颗曳光）
  gsh30 = { kind = "gun", rate = 60 / 1650, dmg = 38, speed = 2100, range = 1900, splash = 3, vs = VS_AGUN, cal = 0.2,
    mv = 860, kd = 0.00032, effM = 2000, belt = { "ofz30", "ofz30", "br30", "or30" }, disp = 0.0025, hot = 6, recoil = 50 },
  --   M61A1 / A2 火神（20×102，六管转管）：F-15C 940 发、F-16C 511 发、F-14A 675 发、F-22A 480 发——每分钟 6000 发，扣扳机约 0.3 秒转满；
  --   初速 1030 米 / 秒，20 毫米的弹轻、掉速快（1000 米飞 1.6 秒）；后坐约 18 千牛。弹链：PGU-28、PGU-28、M56、M242 曳光
  m61 = { kind = "gun", rate = 60 / 6000, dmg = 17, speed = 2100, range = 1800, splash = 2, vs = VS_AGUN, cal = 0.16,
    mv = 1030, kd = 0.0009, effM = 1800, belt = { "pgu28", "pgu28", "m56", "m242" }, disp = 0.0022, hot = 20, spin = 0.3, recoil = 18 },
  --   GAU-22/A（25×137，四管转管，F-35A 左肩上，180 发）：每分钟 3300 发，初速约 1050 米 / 秒；F-35A 的炮座公差大、试飞报告里散布偏大。
  --   弹链：PGU-48 易碎穿甲、PGU-47 穿甲爆破、PGU-48、PGU-32 半穿甲榴弹曳光
  gau22 = { kind = "gun", rate = 60 / 3300, dmg = 25, speed = 2100, range = 1800, splash = 2.5, vs = VS_AGUN, cal = 0.17,
    mv = 1050, kd = 0.0006, effM = 1800, belt = { "pgu48", "pgu47", "pgu48", "pgu32" }, disp = 0.0035, hot = 20, spin = 0.25, recoil = 22 },
  --   23-3 型（仿 GSh-23，23×115 双管气退：歼-8II 机腹、歼-10 左进气道下）：每分钟约 3200 发，初速 715 米 / 秒，弹 175 克、掉速快；
  --   后坐约 27 千牛。弹链：榴弹燃烧曳光、穿甲燃烧（一发隔一发）
  gsh23 = { kind = "gun", rate = 60 / 3200, dmg = 22, speed = 1900, range = 1700, splash = 2.5, vs = VS_AGUN, cal = 0.17,
    mv = 715, kd = 0.0008, effM = 1500, belt = { "z23he", "z23ap" }, disp = 0.003, hot = 6, recoil = 27 },
  --   GSh-30-2（30×165 双管气退，苏-25 机头左下，250 发）：每分钟约 3000 发，初速 870 米 / 秒；后坐约 55 千牛
  gsh302 = { kind = "gun", rate = 60 / 3000, dmg = 38, speed = 2000, range = 1900, splash = 3, vs = VS_AGUN, cal = 0.2,
    mv = 870, kd = 0.00032, effM = 2000, belt = { "ofz30", "br30", "ofz30", "or30" }, disp = 0.003, hot = 6, recoil = 55 },
  --   两个 UPK-23-250 炮舱（各一门 GSh-23L、250 发；苏-15TM 机腹左右，12-01）：两门一起打，各每分钟 3400 发；炮口在两个炮舱上（AirDefs gunPts）
  gsh23l = { kind = "gun", rate = 60 / 6800, dmg = 22, speed = 1900, range = 1700, splash = 2.5, vs = VS_AGUN, cal = 0.17,
    mv = 715, kd = 0.0008, effM = 1500, belt = { "z23he", "z23ap" }, disp = 0.0035, hot = 6, recoil = 54 },
  --   30-1 型（НР-30，30×155）×3（歼-6：两门在左右翼根、一门在机头右下）：每门每分钟约 850 发，初速 780 米 / 秒，弹 410 克；
  --   三个炮口轮着出（gunPts）；老式单管炮热得快。弹链：榴弹、榴弹、穿甲曳光
  nr30 = { kind = "gun", rate = 60 / 2550, dmg = 34, speed = 1900, range = 1700, splash = 3, vs = VS_AGUN, cal = 0.2,
    mv = 780, kd = 0.00035, effM = 1600, belt = { "nr30he", "nr30he", "nr30ap" }, disp = 0.004, hot = 5, recoil = 36 },
  --   GAU-8/A 复仇者（30×173，七管转管，A-10 机头，1174 发）：每分钟 3900 发，扣扳机约 0.5 秒转满；PGU-14/B 初速约 1010 米 / 秒，
  --   弹重、存速好（1200 米飞 1.4 秒）；1200 米外八成的弹落在直径 12 米的圈里；后坐 45 千牛（一口长点射掉好几节速度）。弹链：四穿甲一榴弹
  gau8 = { kind = "gun", rate = 60 / 3900, dmg = 34, speed = 1900, range = 2000, splash = 3, cal = 0.22,
    mv = 1010, kd = 0.00028, effM = 2500, belt = { "pgu14", "pgu14", "pgu14", "pgu14", "pgu13" }, disp = 0.0028, hot = 30, spin = 0.5, recoil = 45,
    vs = { inf = 1, light = 1.2, armor = 0.55, air = 5.0, ship = 0.5, fort = 0.7 } },
  -- 直升机的炮（12-03 用户「操控机枪很鸡肋」「我需要完美还原 百分百还原」）：照真炮真弹——mv 初速（米 / 秒）、kd 阻力系数（每米：速度按 e^(−kd·距离) 掉，
  --   按真弹的飞行时间反推，见各行）、effM 有效射程（米：弹飞到这么远就收，曳光也烧完了）、belt 弹链（一发一发轮，WtDamage.AMMO 的键，
  --   战雷资料卡的默认弹链）、disp 散布（弧度，标准差）、hot 连着打几秒开始有机会卡壳（真炮规定的一次长点射）。
  --   speed / range / drag / life 由文件末尾「直升机的炮照真弹道」那一段按这几个数算出来（这里的 speed / range 是没算之前的旧值，留着兜底）。
  --   来源：战雷维基各机型页（备弹、射速、弹链、各距离穿深）+ 公开资料（初速、飞行时间）
  --   M230E1（AH-64，30×113B）：805 米 / 秒、625 发 / 分、M789 双用途破甲弹（穿深 51 毫米，不随距离掉）；1000 米飞 2.0 秒、1500 米 3.7 秒、2000 米 6 秒
  m230 = { kind = "gun", rate = 0.096, dmg = 42, speed = 1500, range = 1600, splash = 4, cal = 0.2, turret = true,       -- M230 30 毫米链式炮（机头炮塔）
    mv = 805, kd = 0.0008, effM = 2000, belt = { "m789" }, disp = 0.0035, hot = 5,
    vs = { inf = 1, light = 1.1, armor = 0.25, air = 1.2, ship = 0.3, fort = 0.6 } },
  --   M134（7.62×51）：853 米 / 秒，M80 普通弹 1000 米飞 2.1 秒
  m134 ={ kind = "gun", rate = 0.025, dmg = 9, speed = 1700, range = 1100, splash = 0, cal = 0.08, door = true,          -- 舱门机枪
    mv = 853, kd = 0.00105, effM = 1000, belt = { "m80" }, disp = 0.004, hot = 6,
    vs = { inf = 1, light = 0.3, armor = 0.01, air = 0.5, ship = 0.02, fort = 0.05 } },

  -- 红外弹的截获圈（小圈，Fly.lua seekR；用户 11-28 夜「战雷有的导弹锁定圈是非常大的」）：默认 3.4°（屏幕高的 8.5%）；视场宽的导引头
  --   单独放大（seekR，半角°）：R-60 5.5°（战雷里 R-60 的圈明显大）、直升机挂的便携式防空弹 4.5°；旧式不能离轴的（caged）5°、只有这一个圈
  -- 霹雳-2（K-13 / AIM-9B 那一代）：只能从后面咬尾、导引头视场窄、过载小，发动机烧两秒多、尾烟浓；歼-6 后期型翼下挂两枚
  pl2 = { kind = "aam", seeker = "ir", caged = true, dmg = 380, splash = 11, speed = 520, range = 1100, lockTime = 1.5, cone = 20, turn = 30, burn = 2.2, life = 5, vs = VS_AAM,
    shape = { L = 7.9, d = 0.36, fin = 1.0 } },
  pl10 = { kind = "aam", seeker = "ir", dmg = 520, splash = 14, speed = 640, range = 1900, lockTime = 1.0, cone = 45, turn = 75, burn = 3.5, life = 6.5, vs = VS_AAM,
    shape = { L = 8.2, d = 0.45, fin = 1.0 } },
  pl15 = { kind = "aam", seeker = "radar", dmg = 560, splash = 16, speed = 760, range = 3800, lockTime = 2.0, cone = 22, turn = 55, burn = 5, life = 8.5, vs = VS_AAM,
    shape = { L = 11.2, d = 0.58, fin = 1.1 } },
  aim9x = { kind = "aam", seeker = "ir", dmg = 520, splash = 14, speed = 640, range = 1900, lockTime = 1.0, cone = 45, turn = 75, burn = 3.5, life = 6.5, vs = VS_AAM,
    shape = { L = 8.4, d = 0.36, fin = 0.8 } },
  aim120 = { kind = "aam", seeker = "radar", dmg = 560, splash = 16, speed = 760, range = 3800, lockTime = 2.0, cone = 22, turn = 55, burn = 5, life = 8.5, vs = VS_AAM,
    shape = { L = 10.2, d = 0.5, fin = 1.0 } },
  ty90 = { kind = "aam", eject = "tube", seeker = "ir", seekR = 4.5, dmg = 340, splash = 10, speed = 480, range = 1300, lockTime = 0.9, cone = 30, turn = 60, burn = 3, life = 5.5, vs = VS_AAM,
    shape = { L = 5.3, d = 0.25, fin = 0.6 } },
  aim92 = { kind = "aam", eject = "tube", seeker = "ir", seekR = 4.5, dmg = 340, splash = 10, speed = 480, range = 1300, lockTime = 0.9, cone = 30, turn = 60, burn = 3, life = 5.5, vs = VS_AAM,
    shape = { L = 4.5, d = 0.2, fin = 0.5 } },
  -- AIM-54 不死鸟（F-14 专用，用户 11-23 加 F-14）：4 米长、454 公斤的远程雷达弹——射程最远、飞得快，但又重又笨（转得慢、导引头视场窄、锁得慢）
  aim54 = { kind = "aam", eject = { t = 0.6, f = 0, d = 18 }, seeker = "radar", dmg = 620, splash = 18, speed = 820, range = 4600, lockTime = 2.6, cone = 18, turn = 38, burn = 6, life = 10, vs = VS_AAM,
    shape = { L = 11.0, d = 1.06, fin = 1.6 } },

  -- 俄制空空弹（用户 11-26：苏-57、米格-29 要参数跟现实一样；数值按公开资料、和上面各弹同一个比例尺——射程比 AIM-120C（约 105 公里）= 3800）
  --   R-73（AA-11）：红外近距弹，2.9 米、0.17 米、105 公斤，射程约 30 公里，导引头离轴 ±60°（配头盔瞄准具），鸭翼 + 燃气舵、大过载
  r73 = { kind = "aam", seeker = "ir", dmg = 500, splash = 14, speed = 620, range = 1900, lockTime = 0.9, cone = 50, turn = 80, burn = 3, life = 6.5, vs = VS_AAM,
    shape = { L = 8.1, d = 0.48, fin = 0.9 } },
  --   R-74M2：苏-57 侧弹舱用的 R-73 改型（尾翼、舵面展长缩小装得进弹舱），射程约 40 公里，离轴更大
  r74 = { kind = "aam", seeker = "ir", dmg = 500, splash = 14, speed = 640, range = 2100, lockTime = 0.8, cone = 55, turn = 85, burn = 3.2, life = 7, vs = VS_AAM,
    shape = { L = 8.1, d = 0.48, fin = 0.65 } },
  --   R-27R（AA-10A）：半主动雷达弹（靠发射机的雷达一直照着：没有 act，不自己开导引头），4.08 米、0.23 米、253 公斤，迎头射程约 70～80 公里
  r27r = { kind = "aam", seeker = "radar", dmg = 600, splash = 17, speed = 700, range = 2700, lockTime = 1.8, cone = 20, turn = 42, burn = 4.5, life = 8, vs = VS_AAM,
    shape = { L = 11.4, d = 0.64, fin = 1.5 } },
  --   K-77M（180 工程）：苏-57 主弹舱的主动雷达弹，有源相控阵导引头、双脉冲发动机，射程约 150～190 公里；栅格尾翼换成了普通尾翼（装得进弹舱）
  k77m = { kind = "aam", seeker = "radar", dmg = 560, splash = 16, speed = 800, range = 4300, lockTime = 1.8, cone = 24, turn = 56, burn = 5, life = 9.5, vs = VS_AAM,
    shape = { L = 10.4, d = 0.56, fin = 0.8 } },

  --   R-27ER：加大发动机的半主动雷达弹，4.78 米、0.26 米、350 公斤，迎头射程约 130 公里
  r27er = { kind = "aam", seeker = "radar", dmg = 640, splash = 18, speed = 760, range = 3400, lockTime = 2.0, cone = 20, turn = 40, burn = 6, life = 9.5, vs = VS_AAM,
    shape = { L = 13.4, d = 0.73, fin = 1.6 } },
  --   R-77-1（RVV-SD）：主动雷达弹，3.71 米、0.2 米、190 公斤，射程约 110 公里；尾部四片栅格翼
  r77 = { kind = "aam", seeker = "radar", dmg = 540, splash = 15, speed = 760, range = 3500, lockTime = 1.9, cone = 24, turn = 55, burn = 5, life = 9, vs = VS_AAM,
    shape = { L = 10.4, d = 0.56, fin = 1.0 } },
  --   R-60M：老式红外近距弹，2.14 米、0.12 米、44 公斤，射程约 8 公里（苏-25 最外侧挂两枚自卫）
  r60 = { kind = "aam", seeker = "ir", seekR = 5.5, dmg = 380, splash = 11, speed = 560, range = 1100, lockTime = 1.0, cone = 25, turn = 70, burn = 2.5, life = 5, vs = VS_AAM,
    shape = { L = 6.0, d = 0.34, fin = 0.8 } },
  --   R-98（K-98，北约 AA-3「阿纳布」；苏-15TM 专用，12-01 用户给的苏-15TM 模型）：六十年代的大个头截击弹，一枚 290 多公斤、战斗部 40 公斤，
  --   速度约 2 马赫、过载小（战雷 14 G）——打轰炸机的，追不上会拉的战斗机。R-98MR 半主动雷达（4.27 米，迎头也能打，射程约 23 公里），
  --   R-98MT 红外（4.14 米，老式导引头：只咬尾、容易被热焰弹骗）；弹径 0.28 米、翼展 1.3 米。真机一边挂一种（左红外右雷达），游戏里两边挂同一种
  r98mr = { kind = "aam", seeker = "radar", dmg = 620, splash = 17, speed = 600, range = 2200, lockTime = 2.2, cone = 18, turn = 26, burn = 5, life = 9, vs = VS_AAM,
    shape = { L = 12.0, d = 0.78, fin = 1.9 } },
  r98mt = { kind = "aam", seeker = "ir", seekR = 5, dmg = 620, splash = 17, speed = 600, range = 1500, lockTime = 1.6, cone = 20, turn = 26, burn = 5, life = 9, vs = VS_AAM,
    shape = { L = 11.6, d = 0.78, fin = 1.9 } },
  --   Kh-29L：激光半主动空地导弹，3.9 米、0.38 米、657 公斤（战斗部 320 公斤），射程约 10 公里
  kh29 = { kind = "agm", dmg = 1400, splash = 26, speed = 330, range = 2200, lockTime = 1.5, cone = 20, turn = 18, burn = 6, life = 10, vs = VS_AGM,
    shape = { L = 10.9, d = 1.06, fin = 1.6 } },

  -- 12-02 用户「防空车导弹打出去的时候是能感觉到导弹的质量和加速感的」：地空弹 ramp（发动机推力从零涨到满要几秒，见 motorAcc）；
  --   ejT：先被抛射药推出发射筒、不点火飞一小会儿（毒刺、前卫-2 这种单兵弹的筒；红旗-17 垂直冷发射弹到空中）再点火——Armor.lua 照这个发
  -- 铠甲-S1 的 57E6 地空导弹（地面车发射；车上的弹药数在 VehDefs.W.s57e6，服务器 Armor.lua 按这里的速度、转弯飞；客户端照 shape 画）：
  --   弹长 3.2 米、助推器直径 0.17 米，两级、无线电指令制导（kind sam：热诱弹不骗它）
  -- 12-02 晚（测试员对照战雷、用户转来：「地空弹射程没放大，毒刺只有约 0.8 公里」）：地空弹射程 × 1.8（同机载红外弹那一档），速度不变；
  --   飞得远的几种寿命加长（红旗-17 18 秒、AIM-120 地射 20 秒、57E6 / FK-1000 16 秒）；VehDefs.W 的射程同步
  s57e6 = { kind = "sam", ramp = 0.35, dmg = 520, splash = 18, speed = 900, range = 10800, turn = 50, burn = 5, life = 16, vs = VS_AAM,
    shape = { L = 9.0, d = 0.48, fin = 0.8 } },
  -- 9K31「箭-1」的 9M31 地空导弹（11-27，地面车 strela1 发射；车上的弹药数在 VehDefs.W.s9m31）：1.8 米、0.12 米、30 公斤，
  --   非制冷硫化铅红外导引头（seeker ir：Air.lua 的热诱弹骗得了它），最大速度约 420 米 / 秒、射程约 4.2 公里——比针-V 慢、近、转得笨；
  --   发动机、过载、掉速直接写在这里（不进下面的 MOTOR 表）
  s9m31 = { kind = "sam", ramp = 0.3, seeker = "ir", dmg = 380, splash = 11, speed = 350, range = 3600, turn = 35, burn = 3, g = 14, bleed = 0.2, smoke = "med",
    life = 7, vs = VS_AAM, shape = { L = 5.0, d = 0.34, fin = 0.7 } },
  -- Type 625 的短程防空导弹（出口型 FB-10A：外界说法射程 10 公里上下、红外导引头带抗干扰；车上四枚，VehDefs.W.sfb10）：
  --   比 9M31 快、远、转得灵；双色红外（热诱弹不好骗：Air.lua flare 按 band）
  sfb10 = { kind = "sam", ramp = 0.3, seeker = "ir", band = "2", dmg = 360, splash = 11, speed = 520, range = 4680, turn = 55, burn = 3, g = 28, bleed = 0.16, smoke = "low",
    mt = "bs", dv = 0.95, out = 0.3, life = 8, vs = VS_AAM, shape = { L = 5.6, d = 0.3, fin = 0.6 } },

  -- 12-02（用户发的十个防空车模型「加」）：新加的几种地空弹（地面车发射，车上的弹药数在 VehDefs.W 同名的项；数值和上面几种一个比例尺）
  --   红旗-17：2.9 米、0.235 米、165 公斤，约 850 米 / 秒、射程 1.5～15 公里，无线电指令制导（kind sam、没有 seeker：热诱弹不骗它）；垂直冷发射
  shq17 = { kind = "sam", life = 18, ejT = 0.4, ramp = 0.3, dmg = 520, splash = 17, speed = 780, range = 9000, turn = 48, burn = 4.5, g = 30, bleed = 0.07, smoke = "med",
    life = 12, vs = VS_AAM, shape = { L = 8.1, d = 0.66, fin = 0.9 } },
  --   FK-1000（FK-2000 的导弹）：两级、指令制导，射程约 1.2～22 公里；助推器烧完扔掉（发动机、掉速在下面 MOTOR 表，同 57E6 一路）
  sfk1000 = { kind = "sam", ramp = 0.35, dmg = 500, splash = 16, speed = 880, range = 11160, turn = 50, burn = 5, life = 16, vs = VS_AAM,
    shape = { L = 8.4, d = 0.5, fin = 0.8 } },
  --   MIM-146 ADATS：2.05 米、0.152 米、51 公斤，3 马赫以上、对空约 10 公里，激光驾束（没有 seeker：热诱弹不骗它）
  sadats = { kind = "sam", ramp = 0.3, dmg = 560, splash = 14, speed = 880, range = 7200, turn = 55, burn = 3, g = 34, bleed = 0.08, smoke = "none",
    life = 9, vs = VS_AAM, shape = { L = 5.8, d = 0.43, fin = 0.6 } },
  --   NASAMS 的 AIM-120C（地面发射）：弹同空射的 aim120，从静止、低处起飞——比空射慢一点、近得多；发射后按地面雷达给的那架飞（kind sam，游戏里不做弹上导引头）
  saim120 = { kind = "sam", life = 20, ramp = 0.35, dmg = 560, splash = 16, speed = 720, range = 10800, turn = 55, burn = 6.5, g = 32, bleed = 0.095, smoke = "none",
    life = 14, vs = VS_AAM, shape = { L = 10.2, d = 0.5, fin = 1.0 } },
  --   爱国者的 MIM-104E GEM-T（12-09 第七十四包）：5.2 米、0.41 米、900 公斤，约 5 马赫、射程 160 公里，91 公斤破片杀伤战斗部 + 近炸引信；
  --   惯性中段 + 经弹跟踪（TVM：发射车那边的雷达一直跟着目标，Armor.lua 同指令制导；没有自己的导引头锁定——热诱弹骗不了）；
  --   单级固体发动机烧约 12 秒、浓白烟。飞行参数照 WtMissiles 的估算卡（战雷里没有爱国者）；dmg / splash 按战斗部比 57E6 大四倍上下估
  spac2 = { kind = "sam", ramp = 0.45, dmg = 900, splash = 30, speed = 1270, range = 60000, turn = 40, burn = 12, g = 30, bleed = 0.05, smoke = "heavy",
    life = 90, vs = VS_AAM, shape = { L = 14.6, d = 1.15, fin = 1.0 } },
  --   M270 的 M31A1 GMLRS 制导火箭弹（12-11 第七十五包；车上的弹药数、伤害在 VehDefs.W.mlrs，飞法照 VehDefs.rocketPath 的弧线——这一行只给客户端画）：
  --   3.94 米、0.227 米（WeaponModels.D.mlrs：尖头、前面四片小舵、尾部四片卷弧尾翼）、助推约 2 秒（同 VehDefs.RKT_BOOST）、浓白烟（发射录像里一道粗白烟）；
  --   kind ssm（地对地）：不进机载武器那几张表；snd 发射声放慢放响（比肩扛的、车载小导弹沉）
  mlrs = { kind = "ssm", dmg = 520, splash = 34, speed = 1650, range = 16800, burn = 2, smoke = "heavy", life = 10, vs = VS_AGM,
    snd = { speed = 0.82, vol = 1.4, must = true }, shape = { L = 11.0, d = 0.64, fin = 0.9 } },
  --   前卫-2（PGZ-95）：1.59 米、0.072 米、11.3 公斤，约 600 米 / 秒、射程 0.5～6 公里，双色红外（band 2：热诱弹不好骗）
  sqw2 = { kind = "sam", ejT = 0.2, ramp = 0.25, seeker = "ir", band = "2", dmg = 340, splash = 10, speed = 500, range = 4320, turn = 58, burn = 3, g = 26, bleed = 0.17, smoke = "low",
    mt = "bs", dv = 0.9, out = 0.32, life = 8, vs = VS_AAM, shape = { L = 4.4, d = 0.2, fin = 0.5 } },
  --   「毒刺」FIM-92（猎豹 1A2）：1.52 米、0.07 米、10.1 公斤，2.2 马赫、射程约 4.8 公里，红外 / 紫外双色
  sfim92 = { kind = "sam", ejT = 0.2, ramp = 0.25, seeker = "ir", band = "2", dmg = 340, splash = 10, speed = 560, range = 3960, turn = 60, burn = 2.6, g = 28, bleed = 0.18, smoke = "low",
    mt = "bs", dv = 0.9, out = 0.32, life = 8, vs = VS_AAM, shape = { L = 4.3, d = 0.2, fin = 0.5 } },

  akd10 = { kind = "agm", dmg = 900, splash = 10, speed = 380, range = 2400, lockTime = 1.2, cone = 25, turn = 40, burn = 6, life = 9, vs = VS_AGM,
    shape = { L = 5.0, d = 0.5, fin = 0.7 } },
  agm114 = { kind = "agm", dmg = 900, splash = 10, speed = 380, range = 2400, lockTime = 1.2, cone = 25, turn = 40, burn = 6, life = 9, vs = VS_AGM,
    shape = { L = 4.5, d = 0.5, fin = 0.7 } },
  kd88 = { kind = "agm", eject = "cruise", dmg = 1400, splash = 22, speed = 520, range = 4200, lockTime = 1.6, cone = 18, turn = 25, burn = 9, life = 12, vs = VS_AGM,
    shape = { L = 13, d = 1.0, fin = 1.6, wing = 2.6 } },
  agm65 = { kind = "agm", dmg = 1150, splash = 14, speed = 480, range = 3000, lockTime = 1.4, cone = 20, turn = 30, burn = 6, life = 10, vs = VS_AGM,
    shape = { L = 7.0, d = 0.85, fin = 1.4 } },

  -- 「惊雷-1」高超音速战术核导弹（虚构型号；用户 11-22：「给 h6k 加一个高超音速战术核弹的挂载」；服务器 Nuke.lua）：空射弹道导弹——
  --   投放后自由落体一下、助推器点火往上爬、6 马赫以上滑翔、7 马赫俯冲，离地 burst 格空爆（Config.Nuke）；只打瞄准点（不锁实体，cone = 0）
  --   弹长约 7 米、弹径约 0.9 米：轰-6K 弹舱里半埋挂一枚（照轰-6N 腹部凹槽挂空射弹道导弹的挂法）
  hn1 = { kind = "agm", nuke = true, hyper = true, dmg = 0, splash = 950, speed = 5800, range = 70000, lockTime = 0, cone = 0, turn = 22, burn = 30, life = 90,
    vs = { inf = 1, light = 1, armor = 1, air = 1, ship = 1, fort = 1 }, shape = { L = 19.5, d = 2.5, fin = 1.6 } },
  ls6 = { kind = "bomb", guided = true, dmg = 1500, splash = 32, lockTime = 0.8, cone = 60, vs = VS_BOMB, shape = { L = 10.8, d = 1.0, fin = 1.0, wing = 3.6 } },
  gbu12 = { kind = "bomb", guided = true, dmg = 1300, splash = 30, lockTime = 0.8, cone = 60, vs = VS_BOMB, shape = { L = 9.2, d = 0.9, fin = 1.2 } },
  --   GBU-10「宝石路 II」（12-19 跟 F-117A 一起加的）：Mk 84 弹体（2000 磅，装药 429 公斤三硝基甲苯铝粉混合炸药）+ 宝石路 II 激光制导组件，
  --     4.32 米、0.46 米、957 公斤；导引头同 GBU-12（风标式、不带云台，舵面只会打满——弹道一顿一顿的）
  gbu10 = { kind = "bomb", guided = true, dmg = 2600, splash = 48, lockTime = 0.8, cone = 60, vs = VS_BOMB, shape = { L = 12.1, d = 1.29, fin = 1.6 } },
  --   GBU-27「宝石路 III」（专门给 F-117A 的弹舱做的）：BLU-109/B 钻地弹体（锻钢壳 25 毫米厚、装药 250 公斤，延时引信：钻进去再炸，
  --     能穿 1.8 米钢筋混凝土）+ 宝石路 III 比例导引头 + 宝石路 II 那种折叠尾翼（GBU-24 的大弹翼塞不进弹舱），4.24 米、0.37 米、984 公斤。
  --     比例导引（auth：舵面按偏差大小打，不像宝石路 II 只会打满）修得快、不掉速度；装药只有 Mk 84 的一半——炸开的范围小，
  --     打工事、打装甲比 Mk 84 狠（vs：钻进去再炸）
  gbu27 = { kind = "bomb", guided = true, dmg = 2300, splash = 36, lockTime = 0.8, cone = 60, auth = 44,
    vs = { inf = 0.85, light = 1.15, armor = 1.25, air = 0.2, ship = 1.3, fort = 2.4 }, shape = { L = 11.9, d = 1.04, fin = 1.5 } },
  gbu31 = { kind = "bomb", guided = true, dmg = 2600, splash = 48, lockTime = 0.8, cone = 60, vs = VS_BOMB, shape = { L = 10.6, d = 1.4, fin = 1.6 } },
  mk82 = { kind = "bomb", dmg = 1100, splash = 30, vs = VS_BOMB, shape = { L = 6.4, d = 0.75, fin = 1.0 } },
  b250 = { kind = "bomb", dmg = 1150, splash = 30, vs = VS_BOMB, shape = { L = 5.6, d = 0.95, fin = 1.0 } },

  hydra = { kind = "rkt", dmg = 300, splash = 16, speed = 1260, range = 5600, rate = 0.11, tubes = 19, vs = VS_RKT, shape = { L = 4.6, d = 1.1 } },

  -- 副油箱（用户：可以选择挂载副油箱）：fuel 一个能加内油的几成，drag 挂着时最大速度、加速度少几成；油用完自动抛掉，J 键手动抛
  tk800 = { kind = "tank", fuel = 0.3, drag = 0.03, shape = { L = 12.6, d = 1.75 } },    -- 解放军 800 升（歼-10 / 歼-20 那种）
  tk370 = { kind = "tank", fuel = 0.32, drag = 0.03, shape = { L = 13.4, d = 1.9 } },    -- 美军 370 加仑（约 1400 升）
  tkh = { kind = "tank", fuel = 0.35, drag = 0.02, shape = { L = 9.5, d = 1.7 } },       -- 直升机外挂油箱（解放军）
  tk230 = { kind = "tank", fuel = 0.35, drag = 0.02, shape = { L = 10.0, d = 1.75 } },   -- 直升机 230 加仑外挂油箱（美军）

  pl12 = { kind = "aam", seeker = "radar", dmg = 540, splash = 15, speed = 720, range = 2800, lockTime = 1.6, cone = 25, turn = 50, burn = 4.5, life = 7.5, vs = VS_AAM,
    shape = { L = 10.4, d = 0.57, fin = 1.0 } },
  yj91 = { kind = "agm", eject = "drop", arm = true, dmg = 1000, splash = 14, speed = 560, range = 3800, lockTime = 1.4, cone = 25, turn = 30, burn = 8, life = 11,
    vs = { inf = 0.6, light = 1.8, armor = 0.8, air = 0.2, ship = 1.1, fort = 1.6 }, shape = { L = 13.2, d = 1.0, fin = 1.6 } },
  -- 鹰击-83K 空射反舰导弹（歼-15T 的原模型就挂着它，用户给的「J-15T with YJ-83K」）：长约 5.1 米、弹径 0.36 米、翼展约 1.2 米；
  --   涡喷发动机亚音速掠海飞行，比 KD-88 慢、射程远，打船狠（对船 3.2 倍）
  yj83k = { kind = "agm", eject = "cruise", dmg = 1600, splash = 20, speed = 440, range = 5000, lockTime = 1.6, cone = 18, turn = 22, burn = 14, life = 15,
    vs = { inf = 0.6, light = 1.2, armor = 0.8, air = 0.1, ship = 3.2, fort = 1.0 }, shape = { L = 14.3, d = 1.0, fin = 1.4, wing = 3.4 } },
  agm88 = { kind = "agm", arm = true, dmg = 950, splash = 13, speed = 580, range = 3600, lockTime = 1.4, cone = 25, turn = 30, burn = 8, life = 11,
    vs = { inf = 0.6, light = 1.8, armor = 0.8, air = 0.2, ship = 1.1, fort = 1.6 }, shape = { L = 11.6, d = 0.71, fin = 1.3 } },
  gbu32 = { kind = "bomb", guided = true, dmg = 1700, splash = 36, lockTime = 0.8, cone = 60, vs = VS_BOMB, shape = { L = 8.5, d = 1.0, fin = 1.3 } },
  gbu38 = { kind = "bomb", guided = true, dmg = 1100, splash = 28, lockTime = 0.8, cone = 60, vs = VS_BOMB, shape = { L = 6.6, d = 0.76, fin = 1.0 } },
  gbu39 = { kind = "bomb", guided = true, dmg = 700, splash = 18, lockTime = 0.8, cone = 70, vs = VS_BOMB, shape = { L = 5.0, d = 0.53, fin = 0.6, wing = 4.0 } },
  lt2 = { kind = "bomb", guided = true, dmg = 1350, splash = 30, lockTime = 0.8, cone = 60, vs = VS_BOMB, shape = { L = 11, d = 1.04, fin = 1.2 } },
  fl90 = { kind = "rkt", dmg = 320, splash = 16, speed = 1100, range = 5000, rate = 0.13, tubes = 12, vs = VS_RKT, shape = { L = 5.0, d = 1.2 } },
  -- 各国直升机的武器（用户 11-25「直升机也做一下各个国家的」）：底子照相近的那种（反坦克导弹照 AGM-114、火箭照 Hydra / 飞龙-90、
  --   防空弹照毒刺、炮照 M230 的炮塔），速度、射程、威力按真弹之间的比例调（下面统一按真实尺度放大）
  --   2A42（30×165）：960 米 / 秒、高射速 550 发 / 分（战雷 546）、弹链 穿甲曳光 3UBR6 / 榴弹燃烧 3UOF8 一发隔一发；2000 米飞约 3 秒
  a42 = { kind = "gun", rate = 0.11, dmg = 46, speed = 1600, range = 1800, splash = 4, cal = 0.2, turret = true,     -- 2A42 30 毫米（米-28N 机头炮塔、卡-52 右舷）
    mv = 960, kd = 0.00035, effM = 2500, belt = { "ubr6", "uof8" }, disp = 0.0025, hot = 5,
    vs = { inf = 1, light = 1.15, armor = 0.3, air = 1.2, ship = 0.3, fort = 0.6 } },
  --   YakB-12.7（12.7×108，四管）：810 米 / 秒、4500 发 / 分（战雷；真炮 4000～5000）、B-32 穿甲燃烧弹；1000 米飞 1.8 秒
  yakb = { kind = "gun", rate = 0.0133, dmg = 14, speed = 1600, range = 1300, splash = 1, cal = 0.12, turret = true,    -- 米-24V 机头 YakB-12.7 四管机枪
    mv = 810, kd = 0.0007, effM = 1500, belt = { "b32", "b32", "bzt127", "b32", "b32", "b32" }, disp = 0.004, hot = 5,
    vs = { inf = 1, light = 0.6, armor = 0.03, air = 0.9, ship = 0.05, fort = 0.15 } },
  --   M197（20×102，三管）：1030 米 / 秒、750 发 / 分（战雷；真炮 730 ± 50）、弹链 榴弹曳光 / 榴弹 / 榴弹 / 穿甲燃烧；弹轻、掉速快：1000 米飞 1.6 秒、1500 米 3.1 秒
  m197 = { kind = "gun", rate = 0.08, dmg = 30, speed = 1500, range = 1500, splash = 2.5, cal = 0.16, turret = true,  -- AH-1 M197 20 毫米三管炮塔
    mv = 1030, kd = 0.0009, effM = 1500, belt = { "m56", "m56", "m56", "m53" }, disp = 0.0045, hot = 5,
    vs = { inf = 1, light = 1.05, armor = 0.18, air = 1.2, ship = 0.25, fort = 0.5 } },
  --   直-10 的 23 毫米链式炮（23×115）：715 米 / 秒（估：同 23-3 型的弹）、396 发 / 分（战雷）、弹链 榴弹燃烧曳光 / 穿甲燃烧
  zh23 = { kind = "gun", rate = 0.152, dmg = 36, speed = 1550, range = 1600, splash = 3, cal = 0.18, turret = true,   -- 直-10 / 直-21 机头 23 毫米炮塔（12-01）
    mv = 715, kd = 0.0008, effM = 1500, belt = { "z23he", "z23ap" }, disp = 0.0035, hot = 6,
    vs = { inf = 1, light = 1.1, armor = 0.22, air = 1.2, ship = 0.28, fort = 0.55 } },
  -- 12-01 美国直升机（用户「给美再做些直升机」「黑鹰也做一下」）：MH-60L DAP 短翼上的 M230（固定朝前，同机炮的打法：顺着机头打、准心 12° 内黏住目标）、
  --   OH-58D 左挂架的 M296 点五〇机枪吊舱（固定朝前）、RAH-66 机头 XM301 三管 20 毫米炮塔（比 M197 轻、射速高一点、弹少）
  m230e = { kind = "gun", rate = 0.096, dmg = 42, speed = 1500, range = 1600, splash = 4, cal = 0.2,
    mv = 805, kd = 0.0008, effM = 2000, belt = { "m789" }, disp = 0.0035, hot = 5,
    vs = { inf = 1, light = 1.1, armor = 0.25, air = 1.2, ship = 0.3, fort = 0.6 } },
  --   M296（12.7×99，M2 的机载型）：890 米 / 秒、约 800 发 / 分、M8 穿甲燃烧弹；1500 米飞 2.9 秒
  m296 = { kind = "gun", rate = 0.075, dmg = 15, speed = 1700, range = 1400, splash = 0.5, cal = 0.12,
    mv = 890, kd = 0.00068, effM = 1500, belt = { "m8api" }, disp = 0.0035, hot = 6,
    vs = { inf = 1, light = 0.65, armor = 0.04, air = 0.95, ship = 0.06, fort = 0.18 } },
  --   XM301（20×102，三管，RAH-66）：1030 米 / 秒、高射速 1500 发 / 分、弹链 榴弹 / 穿甲燃烧曳光 / 穿甲燃烧 / 半穿甲榴弹（战雷默认）
  xm301 = { kind = "gun", rate = 0.04, dmg = 28, speed = 1500, range = 1500, splash = 2.5, cal = 0.16, turret = true,
    mv = 1030, kd = 0.0009, effM = 1500, belt = { "m56", "m53", "m53", "pgu28" }, disp = 0.004, hot = 5,
    vs = { inf = 1, light = 1.05, armor = 0.18, air = 1.2, ship = 0.25, fort = 0.5 } },
  hydra7 = { kind = "rkt", dmg = 300, splash = 16, speed = 1260, range = 5600, rate = 0.11, tubes = 7, vs = VS_RKT, shape = { L = 4.6, d = 0.75 } },   -- LAU-68 七管 Hydra 火箭巢（OH-58D 这种小直升机挂的）
  ataka = { kind = "agm", eject = "tube", dmg = 950, splash = 10, speed = 430, range = 2200, lockTime = 1.4, cone = 25, turn = 35, burn = 6, life = 9, vs = VS_AGM,   -- 9M120 攻击（米-28N）：无线电指令
    shape = { L = 6.1, d = 0.45, fin = 0.7 } },
  shturm = { kind = "agm", eject = "tube", dmg = 800, splash = 9, speed = 350, range = 2000, lockTime = 1.4, cone = 22, turn = 30, burn = 5, life = 9, vs = VS_AGM,   -- 9M114 突击（米-24V）
    shape = { L = 6.0, d = 0.45, fin = 0.7 } },
  vikhr = { kind = "agm", beam = true, dmg = 950, splash = 10, speed = 520, range = 2800, lockTime = 1.4, cone = 25, turn = 35, burn = 6, life = 9, vs = VS_AGM,   -- 9K121 旋风（卡-52）：激光驾束、超音速
    shape = { L = 8.0, d = 0.4, fin = 0.7 } },
  hot3 = { kind = "agm", dmg = 850, splash = 9, speed = 280, range = 1900, lockTime = 1.3, cone = 25, turn = 35, burn = 5, life = 10, vs = VS_AGM,    -- HOT 3（虎式 UHT）：有线指令
    shape = { L = 3.6, d = 0.5, fin = 0.8 } },
  tow = { kind = "agm", eject = { t = 0.18, f = 188, d = 0 }, dmg = 800, splash = 9, speed = 290, range = 1700, lockTime = 1.3, cone = 22, turn = 30, burn = 5, life = 9, vs = VS_AGM,      -- BGM-71 陶式（AH-1S）：有线指令
    shape = { L = 3.3, d = 0.45, fin = 0.8 } },
  hj8 = { kind = "agm", eject = { t = 0.18, f = 188, d = 0 }, dmg = 820, splash = 9, speed = 250, range = 1900, lockTime = 1.3, cone = 22, turn = 30, burn = 5, life = 10, vs = VS_AGM,   -- 红箭-8E（直-9W / 直-9WA）：有线指令、发射筒
    shape = { L = 3.5, d = 0.5, fin = 0.8 } },
  s8 = { kind = "rkt", dmg = 310, splash = 16, speed = 1120, range = 5000, rate = 0.1, tubes = 20, vs = VS_RKT, shape = { L = 4.4, d = 1.2 } },        -- S-8 80 毫米（B-8V20 火箭巢）
  igla = { kind = "aam", eject = "tube", seeker = "ir", seekR = 4.5, dmg = 320, splash = 10, speed = 470, range = 1200, lockTime = 1.0, cone = 28, turn = 55, burn = 3, life = 5.5, vs = VS_AAM,   -- 9K38 针-V
    shape = { L = 4.4, d = 0.2, fin = 0.5 } },
  type91 = { kind = "aam", eject = "tube", seeker = "ir", seekR = 4.5, dmg = 320, splash = 10, speed = 470, range = 1200, lockTime = 1.0, cone = 28, turn = 55, burn = 3, life = 5.5, vs = VS_AAM, -- 91 式便携防空导弹（OH-1）
    shape = { L = 4.0, d = 0.2, fin = 0.5 } },

  -- 12-01 挂载照战雷（用户「包括部分飞机的挂载导弹是否超时代了 我需要完全按照战雷的规则来」）：战雷里那一型、那一版挂的弹，表里没有的补上
  --   （数值同上面各弹一个比例尺：射程约 360 × √公里、速度按马赫数，发动机、过载、尾烟在下面 MOTOR）
  --   AIM-9L（1977）：2.85 米、0.127 米、85 公斤，全向红外（制冷锑化铟导引头），射程约 18 公里；F-16A、F-15A、F-14A、A-10A、F-15J、AH-1W 挂
  aim9l = { kind = "aam", seeker = "ir", dmg = 480, splash = 13, speed = 600, range = 1500, lockTime = 1.0, cone = 30, turn = 60, burn = 3, life = 6, vs = VS_AAM,
    shape = { L = 8.0, d = 0.36, fin = 1.0 } },
  --   AIM-9M（1982）：同 9L 的弹体，导引头加了抗红外干扰、发动机少烟；F-16C、F-15C / E、F-15J、F-2A、A-10C 挂
  aim9m = { kind = "aam", seeker = "ir", dmg = 480, splash = 13, speed = 610, range = 1550, lockTime = 0.9, cone = 30, turn = 62, burn = 3, life = 6.2, vs = VS_AAM,
    shape = { L = 8.0, d = 0.36, fin = 1.0 } },
  --   AIM-7F「麻雀」（1976）：半主动雷达（靠发射机的雷达一直照着：没有 act），3.66 米、0.203 米、231 公斤，射程约 50 公里；F-14A 挂
  aim7f = { kind = "aam", seeker = "radar", dmg = 620, splash = 17, speed = 680, range = 2400, lockTime = 1.9, cone = 18, turn = 38, burn = 4.5, life = 8, vs = VS_AAM,
    shape = { L = 10.25, d = 0.57, fin = 1.3 } },
  --   AIM-7M（1982）：单脉冲半主动导引头、射程约 70 公里；F-15A / C / E、F-16C、F-15J、F-2A 挂
  aim7m = { kind = "aam", seeker = "radar", dmg = 620, splash = 17, speed = 700, range = 2600, lockTime = 1.8, cone = 20, turn = 40, burn = 4.5, life = 8.5, vs = VS_AAM,
    shape = { L = 10.25, d = 0.57, fin = 1.3 } },
  --   阿斯派德-1A（意大利照 AIM-7E 改的半主动雷达弹，中国仿制叫霹雳-11）：3.7 米、0.203 米、220 公斤；歼-8II（战雷的歼-8B）挂
  aspide = { kind = "aam", seeker = "radar", dmg = 600, splash = 17, speed = 690, range = 2500, lockTime = 1.9, cone = 20, turn = 40, burn = 4.5, life = 8, vs = VS_AAM,
    shape = { L = 10.4, d = 0.57, fin = 1.25 } },
  --   霹雳-8B（「怪蛇」3 国产型）：2.95 米、0.16 米、120 公斤，全向红外、导引头能随动 ±35°，射程约 15 公里；
  --   战雷的歼-10A / C、歼-11B、歼-16、歼-15T 的红外弹都是它（没有霹雳-10）
  pl8 = { kind = "aam", seeker = "ir", dmg = 500, splash = 14, speed = 600, range = 1500, lockTime = 0.9, cone = 35, turn = 70, burn = 3, life = 6, vs = VS_AAM,
    shape = { L = 8.3, d = 0.45, fin = 1.1 } },
  --   霹雳-5B：2.89 米、0.127 米、84 公斤，红外（后半球为主），射程约 14 公里；歼-8II（战雷的歼-8B）、歼-10A 挂
  pl5 = { kind = "aam", seeker = "ir", seekR = 4, dmg = 400, splash = 12, speed = 560, range = 1300, lockTime = 1.1, cone = 25, turn = 55, burn = 2.6, life = 5.5, vs = VS_AAM,
    shape = { L = 8.1, d = 0.36, fin = 1.0 } },
  --   FAB-500M-62：500 公斤低阻航弹，2.47 米、0.4 米，装药约 200 公斤；米格-29、苏-27 / 30、苏-25、歼-11、卡-52 挂（俄式飞机原来挂的是中国的 250-2）
  fab500 = { kind = "bomb", dmg = 1900, splash = 40, vs = VS_BOMB, shape = { L = 6.9, d = 1.12, fin = 1.0 } },
  --   Mk 84：2000 磅（925 公斤）低阻航弹，3.28 米、0.458 米；F-16、F-15、A-10、F-14、F-2A 挂
  mk84 = { kind = "bomb", dmg = 2600, splash = 48, vs = VS_BOMB, shape = { L = 9.2, d = 1.28, fin = 1.0 } },
  --   250-3：中国的低阻 250 公斤航弹（250-2 的后继，外形同 Mk 82 一类）；歼-8II、歼-10A / C、歼-11B、歼-16、歼-15T 挂（250-2 留给歼-6、轰-6K）
  b2503 = { kind = "bomb", dmg = 1150, splash = 30, vs = VS_BOMB, shape = { L = 5.9, d = 0.84, fin = 1.0 } },
  --   FFAR「巨鼠」（Mk 4 70 毫米折叠尾翼火箭，LAU-3 / LAU-61 十九管巢）：九头蛇的前身，战斗部小一点；F-16A、F-2A、AH-1W / S、虎式、UH-1N 挂
  ffar = { kind = "rkt", dmg = 260, splash = 14, speed = 1060, range = 4200, rate = 0.11, tubes = 19, vs = VS_RKT, shape = { L = 5.0, d = 1.15 } },
}
-- 导引方式：ir 红外、radar 主动雷达、laser 激光、gps 卫星 / 惯性、tv 电视 / 红外成像、arm 被动雷达（反辐射）、none 无制导
-- 导弹逼近告警（MAWS：紫外 / 红外看导弹的尾焰；12-02 晚，测试员对照战雷、用户转来：「所有飞机都会收到红外弹来袭告警」）——
--   红外弹不发雷达波，雷达告警器（RWR）收不到；只有装了逼近告警的这几型才报红外弹来袭（雷达弹照旧按 RWR 报）。
--   照各型公开的配置：卡-52（L-370「维捷布斯克」）、米-28NM、AH-64E（AAR-57）、虎式（MILDS）、直-10、F-35（DAS）、F-22（AAR-56）、
--   苏-57（101KS-U）、苏-35S、歼-20 / 歼-35 / 歼-16（光电分布孔径 / 告警，估）
AirDefs.MAWS = { ka52 = true, mi28 = true, ah64e = true, tiger = true, z10 = true, f35 = true, f22 = true, su57 = true, su35 = true,
  j20 = true, j35 = true, j16 = true }
-- 激光制导照战雷（12-04，用户「激光制导导弹跟战雷一样哈 整套机制 从前端到后端」）：
--   mode：salh 半主动激光（弹头上的导引头看照射器打在目标上的光斑）/ beam 驾束（弹尾的接收器跟着发射机的光束，弹自己不看目标）
--   loal：没看见光斑也能发射——先按惯性飞向发射那一刻的瞄准点（越飞越偏），飞行中看见光斑再转成跟踪；没有 loal 的要导引头先截获光斑才给发射
--   fov：导引头的视场半角（度，相对弹轴 / 炸弹的速度方向；导引头不扫描，没截获之前只看正前方这一个圆锥）
--   gim：截获以后导引头跟着光斑转，最多转到偏弹轴多少度（云台限位；没写就是 fov——宝石路的导引头装在风标上、不带云台）
--   rng：照射器和弹离目标一样远时，最远多远看得见光斑（米）；照射器离得更远光斑更暗，看得见的距离按反比缩短，不低于 min（米）
--   查到的（战雷论坛「Laser Spot Tracking mechanics」，玩家实测 + 解包数值）：
--     宝石路（GBU-12 / 24）最远截获 3657 米（12000 英尺），俄制激光炸弹 4 公里，国产 6 公里；照射器越远截获越晚——10 公里外照射约 1 公里才截获，
--       再远趋近 610 米（2000 英尺）；游戏里导引头不扫描；GBU-24 视场 30°（按战雷红外导引头同一个参数的写法是全角，半角 15°；
--       真的宝石路 II 是 ±16°，F-16C 手册）。GBU-12、雷石-2 在战雷里的视场没查到单独的数：按同一套宝石路导引头用 15°（估）
--     「按反比缩短」是照那个帖子里的曲线拟的（估：3657 米照射 → 3657 米，10 公里照射 → 约 1.3 公里，保底 610 米）
--   没查到战雷数值的（估）：导弹导引头的视场 ±30°、截获距离（地狱火 8 公里、AKD-10 7 公里、Kh-29L 10 公里——各自的最大射程，
--     本游戏里导弹飞不了那么远，这一条实际卡不到）；跟踪时的限位 ±45°（地狱火导引头的云台约 ±30°，弹拉过载时弹轴比速度方向
--     还多偏十几度——这里的弹没有单独的弹体轴、角度是对着速度方向量的，所以放到 45°）
--   战雷里的规则（论坛实测）：激光弹只认发射机自己的照射（没有伙伴照射）；地狱火截获过光斑以后丢了（关激光、被挡、烟幕）就按弹道掉下去，
--     不会再找、也不回惯性；没有惯性段的（Kh-25ML / Kh-29L 这类）要先看见光斑才给发射，光斑要打在地面 / 目标上（对着天不行）；
--     驾束弹（旋风）不受目标处烟幕影响，同样触发对方的激光告警
AirDefs.LASER = {
  agm114 = { mode = "salh", loal = true, fov = 30, gim = 45, rng = 8000 },
  akd10 = { mode = "salh", loal = true, fov = 30, gim = 45, rng = 7000 },
  kh29 = { mode = "salh", fov = 30, gim = 45, rng = 10000 },
  gbu12 = { mode = "salh", bomb = true, fov = 15, rng = 3657, min = 610 },
  gbu10 = { mode = "salh", bomb = true, fov = 15, rng = 3657, min = 610 },   -- 宝石路 II：同 GBU-12 的导引头
  -- 宝石路 III（GBU-27；估——战雷的数没查到）：带云台的扫描式导引头，视场比宝石路 II 宽一点、看得远一点，截获以后跟着光斑转（gim）
  gbu27 = { mode = "salh", bomb = true, fov = 18, gim = 32, rng = 4500, min = 760 },
  lt2 = { mode = "salh", bomb = true, fov = 15, rng = 6000, min = 610 },
  vikhr = { mode = "beam" },
}
-- 照射器离光斑 dLtd 格时，导引头最远多远（格）看得见这个光斑
function AirDefs.laserAcq(L, dLtd)
  local M = AirDefs.M or 2.8
  local rng = (L.rng or 8000) * M
  local r = rng * rng / math.max(dLtd or 0, 1)
  return math.clamp(r, (L.min or 0) * M, rng)
end
-- 导引头在 pos、朝 axis 看，看不看得见 sp 处的光斑（照射器离光斑 dLtd 格）：视场、距离（烟幕、遮挡调用方另查）
--   trk：已经截获、正跟着（角度按云台限位 gim 卡；没截获按视场 fov）
function AirDefs.laserSees(L, pos, axis, sp, dLtd, trk)
  local to = sp - pos
  local dist = to.Magnitude
  if dist < 1 then return true end
  if axis.Magnitude < 1e-3 then return false end
  local lim = (trk and L.gim) or L.fov or 30
  if axis.Unit:Dot(to / dist) < math.cos(math.rad(lim)) then return false end
  return dist <= AirDefs.laserAcq(L, dLtd)
end
local GUIDE = { igla = "ir", type91 = "ir", ataka = "cmd", shturm = "cmd", hot3 = "cmd", tow = "cmd", hj8 = "cmd", vikhr = "laser",
  r73 = "ir", r74 = "ir", r27r = "radar", k77m = "radar", r27er = "radar", r77 = "radar", r60 = "ir", r98mr = "radar", r98mt = "ir", kh29 = "laser",
  pl10 = "ir", aim9x = "ir", ty90 = "ir", aim92 = "ir", pl15 = "radar", pl12 = "radar", aim120 = "radar", aim54 = "radar", akd10 = "laser", agm114 = "laser",
  kd88 = "tv", agm65 = "tv", yj83k = "radar", yj91 = "arm", agm88 = "arm", ls6 = "gps", gbu31 = "gps", gbu32 = "gps", gbu38 = "gps", gbu39 = "gps", gbu12 = "laser", lt2 = "laser", gbu10 = "laser", gbu27 = "laser",
  aim9l = "ir", aim9m = "ir", pl8 = "ir", pl5 = "ir", aim7f = "radar", aim7m = "radar", aspide = "radar" }
for id, w in pairs(AirDefs.W) do
  w.id = id
  w.guide = GUIDE[id] or ((w.kind == "gun") and "gun" or "none")
  -- 用户：飞机的雷达、视野都有点近——导弹射程拉远（雷达制导空空弹 2.6 倍、红外弹 1.8 倍、空地弹 1.7 倍），
  --   烧得久一点、飞得久一点才够得着（雷达弹约 3.5 公里、红外弹约 1.2 公里、KD-88 约 2.5 公里）
  if w.kind == "aam" or w.kind == "agm" then
    local k = (w.kind == "aam") and ((w.seeker == "radar") and 2.6 or 1.8) or 1.7
    w.range = math.floor(w.range * k)
    w.life = (w.life or 8) * (0.45 + 0.55 * k)
    w.burn = (w.burn or 3) * (0.6 + 0.4 * k)
  end
end
-- 各型导弹的发动机、尾烟、能量（用户 11-24 夜：「不同导弹尾烟 动能 速度都是不一样的」）——服务器 Air.lua 按它飞、客户端 Fx.lua 按它画尾烟：
--   burn 发动机烧几秒（烧完不冒烟、不发光，靠惯性滑翔）；pulse 双脉冲（{ at = 第几秒点第二次, t = 烧几秒 }：霹雳-15）；
--   cruise 涡喷一直开（巡航弹，匀速飞），boost 它起飞那一下助推几秒（浓烟）；speed 最快（格 / 秒，不写照上面）；
--   g 满速时最大过载（慢了按速度² 少：后段的弹转不动）；bleed 烧完以后掉速快慢（满速时每秒掉几成，越大的弹越小）；
--   smoke 尾烟：low 低烟发动机（细、淡）/ med / heavy（老式发动机、助推器：又粗又浓）
--   能量（用户 11-28「导弹能量都搞一下」「不同导弹的数据要不一样别忘了」，服务器 Air.lua guideMissile 按它算）：
--     mt 发动机：bs 助推 + 续航（前 35% 燃烧时间猛推、后面续航顶住阻力，默认）/ single 单推力（整段燃烧时间匀着推，烧完那一刻最快）；
--     dv 整段（助推段）一共加几倍额定速度；pulse.dv 双脉冲第二次点火再加几倍（霹雳-15、K-77M：远距离还有能量）；
--     out 掉到几成额定速度以下算没能量（导引头放弃、一秒后自毁，默认 0.3：大弹翼面大、低速还能飞，小一点）
--   红外导引头 band（用户 11-28「双波段的 可以单独搞一下」，服务器 Air.lua flare 按它算被热诱弹骗走的几率）：
--     1 老式单色非制冷（霹雳-2、R-60：最好骗）/ 1c 单色制冷（R-73）/ 2 双色（红外 + 紫外或两个红外波段：毒刺、针、天燕-90、R-74M）/
--     img 红外成像（AIM-9X、霹雳-10、91 式改：看得出诱饵的形状，几乎不上当）
--   12-01 夜起空空弹的发动机、能量、过载都在下面 BAL（真实单位、按公开数据和分级平衡）：这里只剩空空弹的尾烟、红外导引头分代
local MOTOR = {
  pl2 = { smoke = "heavy", band = "1" },
  pl10 = { smoke = "none", band = "img" },   -- 12-06：无烟发动机（同 AIM-9X 一代）
  aim9x = { smoke = "none", band = "img" },   -- 12-06：无烟（战雷论坛：25 年 9 月一次更新误加了烟，当 bug 报）
  ty90 = { smoke = "med", band = "2" },
  aim92 = { smoke = "low", band = "2" },
  pl12 = { smoke = "med" },
  aim120 = { smoke = "none" },   -- 12-06（用户「先进导弹我记得没有烟」）：低烟 HTPB 发动机，看不出烟
  pl15 = { smoke = "none" },
  aim54 = { smoke = "heavy" },
  r73 = { smoke = "med", band = "1c" },
  r74 = { smoke = "low", band = "2" },
  r27r = { smoke = "med" },
  k77m = { smoke = "none" },   -- 双脉冲（同霹雳-15）
  r27er = { smoke = "med" },
  r77 = { smoke = "low" },
  r60 = { smoke = "med", band = "1" },
  r98mr = { smoke = "heavy" },   -- 老式固体发动机：烟大；过载 14 G（战雷）
  r98mt = { smoke = "heavy", band = "1" },
  kh29 = { burn = 6, g = 10, bleed = 0.05, smoke = "heavy" },
  s57e6 = { burn = 2.0, speed = 1100, g = 32, bleed = 0.045, smoke = "heavy" },   -- 两级：助推器烧完扔掉，弹体（没有发动机）高速滑翔、阻力小
  sfk1000 = { burn = 2.2, speed = 1050, g = 30, bleed = 0.05, smoke = "heavy" },   -- 12-02：FK-1000 两级（同 57E6）
  akd10 = { burn = 3.5, g = 15, bleed = 0.06, smoke = "med" },
  agm114 = { burn = 3.0, g = 15, bleed = 0.07, smoke = "med" },
  ataka = { burn = 3.5, g = 14, bleed = 0.06, smoke = "med" },
  shturm = { burn = 3.0, g = 12, bleed = 0.07, smoke = "med" },
  vikhr = { burn = 3.5, g = 16, bleed = 0.05, smoke = "med" },
  hot3 = { burn = 2.5, g = 12, bleed = 0.08, smoke = "heavy" },
  tow = { burn = 2.0, g = 12, bleed = 0.08, smoke = "none" },   -- 12-06：战雷里陶式没有烟迹（真弹也没有），只有发动机的火 + 弹尾的氙灯
  hj8 = { burn = 2.2, g = 12, bleed = 0.08, smoke = "heavy" },
  igla = { smoke = "med", band = "2" },
  type91 = { smoke = "low", band = "img" },
  agm65 = { burn = 4.5, g = 12, bleed = 0.06, smoke = "med" },
  kd88 = { cruise = true, boost = 1.5, g = 6, smoke = "none" },   -- 助推器烧完是涡喷：不冒烟
  yj83k = { cruise = true, boost = 2.0, g = 6, smoke = "none" },
  yj91 = { burn = 8, g = 12, bleed = 0.05, smoke = "med" },
  agm88 = { burn = 7, g = 15, bleed = 0.05, smoke = "med" },
  -- 12-01 补的（同战雷那几型）：AIM-9L 的 Mk 36 发动机尾烟明显、9M 换了少烟药；AIM-7 / 阿斯派德的 Mk 58 双推力；霹雳-8B 同「怪蛇」3（制冷单色）、霹雳-5B 非制冷
  aim9l = { smoke = "med", band = "1c" },
  aim9m = { smoke = "none", band = "2" },   -- 12-06：战雷维基「AIM-9M 带无烟发动机」
  aim7f = { smoke = "med" },
  aim7m = { smoke = "med" },
  aspide = { smoke = "med" },
  pl8 = { smoke = "med", band = "1c" },
  pl5 = { smoke = "med", band = "1" },
}
-- 每型导弹 / 火箭弹怎么飞（12-03 用户「你去查询一下每个导弹的轨迹」「吊舱视角要能清晰看到导弹 尾焰 轨迹 自转等」「我需要完美还原」）：
--   roll   弹体自转，转 / 秒。0 = 滚转稳定、不转（响尾蛇靠陀螺舵，雷达弹、地狱火、陶式靠自动驾驶仪 / 滚转陀螺）；
--          滚转弹体的（一对舵面轮流管俯仰和偏航：便携防空弹、苏式 / 欧式的线导和无线电指令反坦克弹、驾束弹）照真弹的转速；火箭弹靠斜置尾翼转
--   helix  绕瞄准线打的螺旋 { 起始半径米, 稳定以后的半径米, 收敛时间秒, 每秒几圈 }——滚转弹体的指令 / 驾束弹出筒以后的样子（只画在看得见的弹上，
--          不改服务器的弹道：一两米的摆动不影响打没打中）
--   beacon 弹尾信标（瞄准具靠它量弹在哪）："xenon" 陶式的氙灯（一闪一闪的白点）、"flare" 曳光管（橙红的亮点）；驾束弹、自寻的弹没有
--   wire   拖着导线（只是数据：现在不画线）
--   loft   抬高弹道（度）：先往目标上方爬、末段压下来（服务器 Air.lua guideMissile）
--   来源：公开资料（维基百科各型条目、厂家 / 军方手册的公开数据）。标「估」的是查不到确切数、按同类弹和实拍的样子定的——
--     确切的：9M14「婴儿」8.5 转 / 秒、9M113「竞技」5～7、米兰 12、Mk 66 火箭出管约 10 转 / 秒烧完约 35、毒刺 / 针是滚转弹体（十几转 / 秒）、
--     地狱火 / 陶式 / 响尾蛇 / 各型雷达弹滚转稳定；估的：突击 / 攻击 / 旋风 / 短号 / 红箭-8 / HOT 的转速、各型螺旋的半径和快慢、AKD-10 的抬高角
local SAC_S = { roll = 8, helix = { 1.6, 0.35, 2.4, 1.2 }, beacon = "flare" }      -- 9M114 突击：无线电指令、滚转弹体（转速估）
local SAC_A = { roll = 8, helix = { 1.3, 0.30, 2.2, 1.3 }, beacon = "flare" }      -- 9M120 攻击（同一家，快一点）
local TOW_F = { roll = 0, beacon = "xenon", wire = true }                           -- 陶式：滚转陀螺稳定、不转；氙灯信标；两根导线
local SAGGER = { roll = 8.5, helix = { 2.0, 0.5, 3.0, 0.9 }, beacon = "flare", wire = true }   -- 9M14「婴儿」/ 红箭-73：8.5 转 / 秒，手控、晃得厉害
AirDefs.FLIGHT = {
  agm114 = { roll = 0, loft = 9 },   -- 地狱火：滚转稳定；发射后爬高、末段压下来（直接瞄准也带抬高）
  akd10 = { roll = 0, loft = 7 },    -- AKD-10：同地狱火的打法（抬高角估）
  tow = TOW_F,
  hj8 = { roll = 6, helix = { 0.9, 0.2, 1.6, 1.4 }, beacon = "flare", wire = true },    -- 红箭-8：滚转弹体、单通道控制（转速估）
  hot3 = { roll = 9, helix = { 0.5, 0.12, 1.2, 1.5 }, beacon = "flare", wire = true },  -- HOT：同米兰一家，单个燃气舵、弹体滚转（转速估）
  shturm = SAC_S, ataka = SAC_A,
  vikhr = { roll = 8, helix = { 1.4, 0.35, 3.0, 1.1 } },   -- 旋风：激光驾束，在光束里绕圈、越飞越收（转速估）
  aim92 = { roll = 10 }, igla = { roll = 15 }, type91 = { roll = 10 },   -- 便携防空弹改的空空弹：滚转弹体
  hydra = { roll = 20 }, hydra7 = { roll = 20 },   -- Mk 66 发动机：出管约 10 转 / 秒，烧完约 35
  s8 = { roll = 22 }, ffar = { roll = 10 }, fl90 = { roll = 15 },   -- 估
  -- 车载的（VehDefs.W 的键；客户端借机载型号的外形画）
  tow1 = TOW_F, tow2 = TOW_F,
  hf114l = { roll = 0 },   -- M-SHORAD 的长弓地狱火（12-11 第七十七包）：同机载的地狱火，滚转稳定、不转
  malyutka = SAGGER, hj73 = SAGGER, hj73c = SAGGER, hj73c4 = SAGGER,
  konkurs = { roll = 6, helix = { 1.0, 0.25, 1.8, 1.3 }, beacon = "flare", wire = true },   -- 9M113「竞技」：5～7 转 / 秒
  kornet = { roll = 7, helix = { 1.2, 0.3, 2.5, 1.2 } },                                    -- 9M133「短号」：激光驾束（转速估）
  milan = { roll = 12, helix = { 0.6, 0.15, 1.2, 1.6 }, beacon = "flare", wire = true },    -- 米兰：12 转 / 秒
  refleks = { roll = 8, helix = { 0.8, 0.2, 1.5, 1.3 } },                                   -- 9M119「反射」：炮射、激光驾束（转速估）
  sfim92 = { roll = 10 }, sqw2 = { roll = 12 },   -- 毒刺、前卫-2：滚转弹体
}
-- 火箭弹怎么飞（12-05 用户「这个游戏还是不够还原」「准心和火箭弹」）：原来是出巢就 250 来米 / 秒匀速飞、只受四分之一重力、飞六百多米就没——
--   弹道又慢又平又短，跟战雷（和真弹）差得远。现在照真的航空火箭弹：出管时比载机快几十米 / 秒，发动机烧一秒上下把它推到六七百米 / 秒，
--   烧完靠惯性飞、被空气拖慢，全程受全重力往下掉（一两公里外要明显抬机头）。服务器（Air.lua guideRocket）、客户端画的弹（Fx.lua）、
--   落点准星（Fly.lua）三处都用下面的 AirDefs.rocketStep，算出来是同一条弹道。
--   v0 出管速度（相对载机，米 / 秒）、dv 发动机烧完多出来的速度（米 / 秒）、burn 烧几秒、k 阻力（每米：减速 = k·v²）、disp 散布（度，各轴 ± 这么多）、life 最多飞几秒
--   来源（维基百科各型条目）：Hydra 70 的 Mk 66 发动机烧 1.05～1.10 秒、烧完 739 米 / 秒；S-8KO 610 米 / 秒、烧 0.69 秒；Mk 4「巨鼠」约 600 米 / 秒。
--   估的：出管速度、阻力（按 Hydra 飞 3 公里约 6.6 秒反推 k ≈ 0.0004 / 米，别的按弹重比着给）、散布（巨鼠出名的不准，给大一些）、90-1 式的全部
--   表里的 speed / range 留给别处用（挂载界面写的射程、电脑算提前量）：speed 是头两公里的平均速度，range 是有效射程（两公里上下）
AirDefs.RKT = {
  hydra = { v0 = 45, dv = 694, burn = 1.07, k = 4.0e-4, disp = 0.35, life = 10 },
  s8 = { v0 = 45, dv = 565, burn = 0.69, k = 3.6e-4, disp = 0.30, life = 10 },
  ffar = { v0 = 40, dv = 560, burn = 1.2, k = 4.6e-4, disp = 0.60, life = 9 },
  fl90 = { v0 = 45, dv = 555, burn = 0.9, k = 3.4e-4, disp = 0.40, life = 10 },   -- 90-1 式 90 毫米：估
}
AirDefs.RKT.hydra7 = AirDefs.RKT.hydra
for wid, r in pairs(AirDefs.RKT) do
  if AirDefs.W[wid] then AirDefs.W[wid].rk = r end
end
-- 火箭弹走一步：p 位置、v 速度（格 / 秒）、dt 秒、r 上面那张表的一行、age 出管以后几秒 → 新位置、新速度。
--   推力顺着现在的速度方向（火箭弹带尾翼，弹头总朝着迎面来的气流）。里面按 1/60 秒一小步走（梯形）：出管那零点几秒速度低、
--   重力一拽方向就变，步子大小不一样弹道就不一样——服务器 0.1 秒走一步、客户端一帧一步、准星 1/30 秒一步，都切成一样的小步才对得上；
--   发动机在一小步中间烧完的按烧了几成算推力
function AirDefs.rocketStep(p, v, dt, r, age)
  local n = math.max(1, math.ceil(dt * 60 - 1e-6))
  local h = dt / n
  local g = Vector3.new(0, -AirDefs.GRAV, 0)
  local thr, kd = r.dv * AirDefs.M / r.burn, r.k / AirDefs.M
  for i = 1, n do
    local a = age + (i - 1) * h
    local sp = v.Magnitude
    local acc = g
    if sp > 1e-3 then
      local f = math.clamp((r.burn - a) / h, 0, 1)
      if f > 0 then acc += v * (thr * f / sp) end
      acc -= v * (kd * sp)
    end
    local nv = v + acc * h
    p += (v + nv) * (0.5 * h)
    v = nv
  end
  return p, v
end
local FLIGHT0 = { roll = 0 }
-- 这一发的飞法：wid 这枚弹的武器号（车载的是 VehDefs.W 的键）、w 机载武器表（客户端借外形用的那一型，可以不给）
function AirDefs.flightOf(wid, w)
  return (wid and AirDefs.FLIGHT[wid]) or (w and w.id and AirDefs.FLIGHT[w.id]) or FLIGHT0
end
for wid, f in pairs(AirDefs.FLIGHT) do   -- 抬高角并进武器表（服务器 guideMissile 看 w.loft）
  local w = AirDefs.W[wid]
  if w and f.loft then w.loft = f.loft end
end

-- 12-03 用户「目前投弹……爆炸范围太小」：炸弹的爆炸半径 × 1.6（Mk 82 30 → 48 格约 17 米、Mk 84 48 → 77 格约 27 米，接近公开资料里杀伤半径的量级）；
--   伤害、对坦克的近炸（WtDamage 按装药算超压、破片）不变
AirDefs.BOMB_SPLASH_K = 1.6
for _, w in pairs(AirDefs.W) do
  if w.kind == "bomb" and w.splash and not w.nuke then w.splash = math.floor(w.splash * AirDefs.BOMB_SPLASH_K + 0.5) end
end
for wid, m in pairs(MOTOR) do
  local w = AirDefs.W[wid]
  if w then
    for k, v in pairs(m) do w[k] = v end
  end
end
-- 这一刻发动机开着没（尾焰、尾烟、加速都按它）：助推 / 主发动机、双脉冲的第二次、巡航弹一直开
function AirDefs.motorOn(w, t)
  if not w then return false end
  if w.cruise then return true end
  if t < (w.burn or 3) then return true end
  local p = w.pulse
  return p ~= nil and t >= p.at and t < p.at + p.t
end
-- 照战雷资料卡的弹（12-05，w.thr：几段推力 { 秒, 格 / 秒² }，WtMissiles.K）：这一刻推多少。
--   第一段开头推力从零涨上去（地空弹的 ramp，别的最多 0.25 秒），少加的在这一段后面补上——整段的速度增量不变
local function thrAcc(w, t)
  local p = w.pulse
  if p and t >= p.at and t < p.at + p.t then return p.a end
  local acc = 0
  for i, seg in ipairs(w.thr) do
    if t < acc + seg[1] then
      local a = seg[2]
      if i == 1 then
        local rp = w.ramp or math.min(0.25, seg[1] / 4)
        if rp > 0 and seg[1] > rp * 1.5 then
          if t < rp then return a * (t / rp) ^ 1.5 end
          return a * (1 + 0.6 * rp / (seg[1] - rp))
        end
      end
      return a
    end
    acc += seg[1]
  end
  return 0
end
-- 发动机这一刻往前推多少（格 / 秒²；不算阻力、重力）：服务器 Air.lua 的导弹、客户端 Fx.lua 开头没收到校正之前的预测都按它
--   用户 11-30「导弹是要从 0 加速飞出去的」：弹离开挂架时是载机的速度，全靠发动机加上去（原来出轨就多给 60 格 / 秒）
AirDefs.BOOST_K = 1.8   -- 助推段拉长几倍（见 motorAcc）
AirDefs.BOOST_DV = 1.055   -- 助推拉长以后多掉的速度补回来（mslbalance：到顶马赫对得上）
function AirDefs.motorAcc(w, t)
  if not w or w.cruise or not AirDefs.motorOn(w, t) then return 0 end
  if w.thr then return thrAcc(w, t) end
  local burn = math.max(w.burn or 3, 0.5)
  local bf = w.bf or 0.35   -- 助推段占几成（12-01 夜：各型自己的，见下面 BAL）
  -- 12-03 用户「导弹加速太快了」：助推段拉长到 1.8 倍（最多占整段的七成）——这一段一共加的速度不变（到顶的速度、射程差不多），
  --   推力只有原来一半左右，看得出弹是一点点加上去的；单推力的不动（本来就匀在整段里）
  --   （只拉短的：本来就长的助推（AIM-7 的 4.5 秒）不用拉——拉到最多 1.8 秒）
  local tb0 = burn * bf
  local tb = math.min(math.max(tb0, math.min(tb0 * AirDefs.BOOST_K, 1.8)), burn * 0.7)
  local stretch = tb / tb0
  bf = tb / burn
  local a, seg
  if w.pulse and t >= w.pulse.at then   -- 双脉冲第二次点火（霹雳-15、K-77M）：再加一截，远距离还有能量
    return w.speed * (w.pulse.dv or 0.4) / math.max(w.pulse.t or 4, 0.5)
  elseif (w.mt or "bs") == "single" then   -- 单推力：整段匀着推
    a, seg = w.speed * (w.dv or 0.95) / burn, burn
  elseif t < burn * bf then   -- 助推：前 bf（默认 35%）一共加 dv 倍额定速度（地上发射的防空弹也够得到）
    a, seg = w.speed * (w.dv or 0.9) * (1 + (AirDefs.BOOST_DV - 1) * (stretch - 1) / (AirDefs.BOOST_K - 1)) / (burn * bf), burn * bf   -- BOOST_DV：助推拉长、多耗在阻力上的那一截补回来（到顶的马赫照旧）
  else
    return w.speed * math.max(0.35 / burn, 0.8 * (w.bleed or 0.12))   -- 续航：差不多顶住九成速度时的阻力
  end
  -- 推力起来要时间（地空弹的 ramp 秒，12-02 用户「防空车导弹打出去的时候是能感觉到导弹的质量和加速感的」）：点着以后推力从零
  --   涨到满（弹先慢慢离开发射筒、再猛地窜出去），少加的那一截在这一段后面补上——这一段的速度增量不变，射程、拦截照旧
  local rp = w.ramp or math.min(0.3, seg / 4)   -- 12-03：没写的也有一点点起推（点火那一下推力从零涨上去）
  if rp and rp > 0 and seg > rp * 1.5 then
    if t < rp then return a * (t / rp) ^ 1.5 end
    return a * (1 + 0.6 * rp / (seg - rp))
  end
  return a
end
-- 尾烟浓不浓（low / med / heavy）：巡航弹起飞那一下是助推器的浓烟
function AirDefs.smokeOf(w, t)
  if not w then return "med" end
  if w.cruise and t < (w.boost or 0) then return "heavy" end
  return w.smoke or "med"
end

-- 每个挂点每种武器挂几枚（多联挂架）：没写就是 1；火箭巢是一个巢（弹数在 tubes）
local function N(t) return t end

---------------------------------------------------------------- 型号

local D = {}
AirDefs.D = D
local function mirror(list)   -- 右边的挂点照着复制一份左边的（x 取反），右边在前、左边在后，挂弹时左右交替
  local out = {}
  for _, s in ipairs(list) do
    table.insert(out, s)
    if s.pos.X ~= 0 then
      local m = table.clone(s)
      m.pos = V(-s.pos.X, s.pos.Y, s.pos.Z)
      if s.bay == "sideR" then m.bay = "sideL" end
      m.mate = #out
      table.insert(out, m)
    end
  end
  return out
end

-- 预设：按挂点名字（stName）给武器；没提到的挂点空着
local function preset(key, map) return { key = key, map = map } end

---------------------------------------------------------------- 直升机

-- rotor：主旋翼（hub 桨毂位置、r 半径、blades 片数、rpm 每分钟转数、dir 1 逆时针（俯视）/ −1 顺时针），tail 尾桨（同上，axis "x" 横着装）
-- 直升机速度：vMax 最大平飞、climb 爬升 / 下降、yaw 偏航（度 / 秒）、tilt 最大俯仰 / 滚转（度）
--   ircm：带红外干扰机（米-24 的「利帕」、AH-64 的 ALQ-144 那种）——只在仪表上写「红外对抗 开」（用户 11-30 米-24 的截图），不影响导弹
--   直-10 11-27 删了（原模型是从《战地 3》扒的，Sketchfab 上找不到能收的直-10）
--   gunTur：机头炮塔的转动范围（度，机体坐标：方位往右为正 { 左限, 右限, 下限, 上限 [, 方位转速, 俯仰转速（度 / 秒，不写 90 / 60）] }）——照真机：
--     AH-64 的 M139 炮塔 左右 86°、上 11° 下 60°；AH-1 的通用炮塔 左右 110°、上 21° 下 50°；米-28 的 NPPU-28 左右 110°、上 13° 下 40°；
--     卡-52 的炮装在机身右侧，只能往左 2.5°、往右 9°、上 3.5° 下 37°（大角度要转机身）；米-24V 的 USPU-24 左右 60°、上 20° 下 60°；
--     RAH-66 左右 120°、上 15° 下 45°；直-10 查不到公开数，按同类估（左右 90°、上 10° 下 45°）
D.ah64e ={ kind = "heli", ircm = true, cat = "heli", L = 44, W = 7.4, H = 12.2, gearH = 4.4, hp = 1000, vMax = 92, climb = 32, yaw = 70, tilt = 26, accel = 28,
  seats = 2, flares = 30, gun = "m230", gunAmmo = 1200, gunPos = V(0, -3.3, -10.5), gunTur = { -86, 86, -60, 11 },   -- 备弹 1200 发（战雷 / 真机满载；原来 600）
  rotor = { hub = V(0, 6.0, -0.5), r = 20.4, blades = 4, rpm = 289, dir = -1, chord = 1.5 }, tail = { hub = V(-1.4, 4.4, 21.6), r = 3.9, blades = 4, rpm = 1400, axis = "x", scissor = true },
  style = "attackheli", tandem = true, tw = 4.8, boom = 16, tads = true, longbow = true,
  stub = { x = 3.6, span = 4.6, y = -0.6, z = 0.2 },
  st = mirror({
    { name = "outer", pos = V(6.2, -2.0, 0.4), opts = { "agm114", "hydra" }, n = N({ agm114 = 4 }) },
    { name = "inner", pos = V(3.9, -2.0, 0.4), opts = { "agm114", "hydra" }, n = N({ agm114 = 4 }) },
    { name = "tip", pos = V(8.3, -0.5, 0.3), opts = { "aim92" }, n = N({ aim92 = 2 }) },
  }),
  presets = { preset("at", { outer = "agm114", inner = "agm114", tip = "aim92" }), preset("mix", { outer = "agm114", inner = "hydra", tip = "aim92" }),
    preset("rkt", { outer = "hydra", inner = "hydra" }) } }
D.z20 = { kind = "heli", cat = "heli", L = 44, W = 7.8, H = 14.2, gearH = 4.6, hp = 950, vMax = 88, climb = 30, yaw = 60, tilt = 22, accel = 24,
  seats = 4, transport = true, flares = 30, gun = "m134", gunAmmo = 1500, door = { x = 3.9, y = 0.8, z = -4.5 },
  rotor = { hub = V(0, 7.4, -1.2), r = 23, blades = 5, rpm = 258, dir = 1, chord = 1.6 }, tail = { hub = V(-1.6, 5.8, 23.5), r = 4.7, blades = 4, rpm = 1190, axis = "x", cant = 20 },
  style = "utility", cabin = { w = 7.4, h = 6.4, len = 18 }, sideDoor = true,
  stub = { x = 4.4, span = 4.8, y = 0.6, z = 0.4 },
  st = mirror({ { name = "stub", pos = V(7.0, -0.4, 0.5), opts = { "fl90", "tkh" } } }),
  presets = { preset("none", {}), preset("rkt", { stub = "fl90" }) } }
D.uh60 = { kind = "heli", cat = "heli", L = 44, W = 7.4, H = 14.2, gearH = 4.6, hp = 900, vMax = 88, climb = 30, yaw = 60, tilt = 22, accel = 24,
  seats = 4, transport = true, flares = 30, gun = "m134", gunAmmo = 1500, door = { x = 3.7, y = 0.8, z = -4.8 },
  rotor = { hub = V(0, 7.2, -1.0), r = 23, blades = 4, rpm = 258, dir = -1, chord = 1.6 }, tail = { hub = V(-1.5, 5.6, 23.3), r = 4.6, blades = 4, rpm = 1190, axis = "x", cant = 20 },
  style = "utility", cabin = { w = 7.0, h = 6.2, len = 17 }, sideDoor = true,
  stub = { x = 4.2, span = 4.8, y = 0.6, z = 0.4 },
  st = mirror({ { name = "stub", pos = V(6.8, -0.4, 0.5), opts = { "hydra", "agm114", "tk230" }, n = N({ agm114 = 4 }) } }),
  presets = { preset("none", {}), preset("rkt", { stub = "hydra" }), preset("dap", { stub = "agm114" }) } }
D.ch47 = { kind = "heli", cat = "heli", L = 44, W = 10.6, H = 16, gearH = 4.8, hp = 1300, vMax = 90, climb = 26, yaw = 45, tilt = 18, accel = 20,
  seats = 4, transport = true, flares = 40, gun = "m134", gunAmmo = 1500, door = { x = 5.2, y = 1.2, z = -10 },
  rotor = { hub = V(0, 9.2, -15.5), r = 25.6, blades = 3, rpm = 225, dir = -1, chord = 1.9 }, rotor2 = { hub = V(0, 13.4, 16.5), r = 25.6, blades = 3, rpm = 225, dir = 1, chord = 1.9 },
  style = "chinook", cabin = { w = 10.6, h = 9.6, len = 44 }, ramp = true,
  st = {}, presets = { preset("none", {}) } }

-- 各国直升机（用户 11-25「直升机也做一下各个国家的」，科技树第三棵树 heli）：机身长、旋翼直径、桨叶数、转速照真机（格 = 米 × 2.8），
--   最大平飞照真机（这里按公里 / 时 ÷ 3.1 写，下面统一 ×2.4）；dir 1 俯视逆时针（美式）、−1 顺时针（苏俄、法式）
local function hv(base, over)   -- 同族的变型：照抄一份再改几项
  local t = {}
  for k, v in pairs(base) do t[k] = v end
  for k, v in pairs(over) do t[k] = v end
  return t
end
D.mi24 = { kind = "heli", ircm = true, cat = "heli", L = 49, W = 18, H = 16, gearH = 5.0, hp = 1300, vMax = 108, climb = 26, yaw = 50, tilt = 22, accel = 24,   -- 米-24V：重装甲，带一个能坐 8 人的货舱
  seats = 2, flares = 40, gun = "yakb", gunAmmo = 1470, gunPos = V(0, -3.6, -19), gunTur = { -60, 60, -60, 20 },
  rotor = { hub = V(0, 7.0, -1.5), r = 24.2, blades = 5, rpm = 240, dir = -1, chord = 1.6 }, tail = { hub = V(1.6, 5.6, 25), r = 5.4, blades = 3, rpm = 1100, axis = "x" },
  style = "attackheli", tandem = true, tw = 5.0, boom = 18,
  stub = { x = 4.0, span = 6.0, y = -0.8, z = 0.5 },
  -- 12-01 照战雷的米-24V：翼尖挂架只挂突击（每边 2 枚；攻击是米-28N / 米-35M 的弹）、中间挂架火箭巢或 R-60（每边 1～2 枚）、
  --   内侧挂架火箭巢或 500 公斤炸弹
  st = mirror({
    { name = "tip", pos = V(9.6, -1.4, 0.5), opts = { "shturm" }, n = N({ shturm = 2 }) },
    { name = "outer", pos = V(7.4, -2.2, 0.5), opts = { "s8", "r60" }, n = N({ r60 = 2 }) },
    { name = "inner", pos = V(5.2, -2.2, 0.5), opts = { "s8", "fab500" } },
  }),
  presets = { preset("at", { tip = "shturm", outer = "s8", inner = "s8" }), preset("aa", { tip = "shturm", outer = "r60", inner = "s8" }),
    preset("bomb", { tip = "shturm", outer = "s8", inner = "fab500" }) } }
D.mi28 = { kind = "heli", ircm = true, cat = "heli", L = 47, W = 13.5, H = 13.5, gearH = 4.6, hp = 1250, vMax = 97, climb = 30, yaw = 60, tilt = 24, accel = 26,   -- 米-28N 浩劫：机头 2A42 炮塔
  seats = 2, flares = 40, gun = "a42", gunAmmo = 250, gunPos = V(0, -3.4, -16), gunTur = { -110, 110, -40, 13 },
  rotor = { hub = V(0, 6.6, -1.0), r = 24.1, blades = 5, rpm = 242, dir = -1, chord = 1.6 }, tail = { hub = V(1.4, 4.8, 23), r = 5.4, blades = 4, rpm = 1100, axis = "x", scissor = true },
  style = "attackheli", tandem = true, tw = 4.6, boom = 17,
  stub = { x = 3.6, span = 5.0, y = -0.6, z = 0.3 },
  -- 12-01 照战雷的米-28N：外侧挂架攻击（每边 4～8 枚）或针（每边 4 枚）或火箭巢，内侧只挂火箭巢
  st = mirror({
    { name = "outer", pos = V(7.6, -2.0, 0.4), opts = { "ataka", "igla", "s8" }, n = N({ ataka = 8, igla = 4 }) },
    { name = "inner", pos = V(5.0, -2.0, 0.4), opts = { "s8" } },
  }),
  presets = { preset("at", { outer = "ataka", inner = "s8" }), preset("aa", { outer = "igla", inner = "s8" }), preset("rkt", { outer = "s8", inner = "s8" }) } }
D.ka52 = { kind = "heli", ircm = true, cat = "heli", L = 38, W = 20.6, H = 13.8, gearH = 4.4, hp = 1150, vMax = 97, climb = 32, yaw = 85, tilt = 26, accel = 28,   -- 卡-52 短吻鳄：共轴双旋翼、没有尾桨，并列双座
  seats = 2, flares = 40, gun = "a42", gunAmmo = 460, gunPos = V(1.4, -1.6, -6), gunTur = { -2.5, 9, -37, 3.5 },
  rotor = { hub = V(0, 6.0, -0.5), r = 20.3, blades = 3, rpm = 270, dir = 1, chord = 1.4 }, rotor2 = { hub = V(0, 8.6, -0.5), r = 20.3, blades = 3, rpm = 270, dir = -1, chord = 1.4 },
  style = "attackheli", tandem = false, tw = 5.2, boom = 14,
  stub = { x = 3.4, span = 6.0, y = -0.4, z = 0.2 },
  -- 12-01 照战雷的卡-52：外侧挂架旋风 / 攻击（每边 6 枚）、针（每边 4 枚；战雷挂在翼尖，这个模型翼尖没有挂点，挂外侧）、火箭巢；
  --   内侧挂架火箭巢或 500 公斤炸弹
  st = mirror({
    { name = "outer", pos = V(8.8, -1.4, 0.3), opts = { "vikhr", "ataka", "igla", "s8" }, n = N({ vikhr = 6, ataka = 6, igla = 4 }) },
    { name = "inner", pos = V(5.6, -1.8, 0.3), opts = { "s8", "fab500" } },
  }),
  presets = { preset("at", { outer = "vikhr", inner = "s8" }), preset("aa", { outer = "igla", inner = "s8" }), preset("rkt", { outer = "s8", inner = "s8" }) } }
D.tiger = { kind = "heli", cat = "heli", L = 39, W = 12.0, H = 11.8, gearH = 4.2, hp = 950, vMax = 94, climb = 32, yaw = 75, tilt = 26, accel = 28,   -- 虎式 UHT（德国陆军）：没有机炮，桅顶瞄准具
  seats = 2, flares = 40,
  rotor = { hub = V(0, 5.6, -0.6), r = 18.2, blades = 4, rpm = 350, dir = -1, chord = 1.2 }, tail = { hub = V(1.2, 4.2, 18.6), r = 3.8, blades = 3, rpm = 1650, axis = "x" },
  style = "attackheli", tandem = true, tw = 4.0, boom = 14, longbow = true,
  stub = { x = 3.0, span = 4.4, y = -0.4, z = 0.3 },
  -- 12-01 照战雷的虎式 UHT：外侧挂架只挂毒刺（每边 2 枚），内侧挂架 HOT 3（每边 4 枚）或 FFAR 火箭巢
  st = mirror({
    { name = "outer", pos = V(6.6, -1.6, 0.3), opts = { "aim92" }, n = N({ aim92 = 2 }) },
    { name = "inner", pos = V(4.6, -1.8, 0.3), opts = { "hot3", "ffar" }, n = N({ hot3 = 4 }) },
  }),
  presets = { preset("at", { outer = "aim92", inner = "hot3" }), preset("rkt", { outer = "aim92", inner = "ffar" }) } }
D.ah1w = { kind = "heli", cat = "heli", L = 39, W = 13.2, H = 12.2, gearH = 4.0, hp = 1000, vMax = 91, climb = 30, yaw = 70, tilt = 26, accel = 28,   -- AH-1W 超级眼镜蛇（美国海军陆战队）：双发、两片桨，M197 三管炮
  seats = 2, flares = 40, gun = "m197", gunAmmo = 750, gunPos = V(0, -2.8, -13.5), gunTur = { -110, 110, -50, 21 },
  rotor = { hub = V(0, 5.4, -0.5), r = 20.5, blades = 2, rpm = 324, dir = 1, chord = 2.1 }, tail = { hub = V(-1.2, 4.6, 21.5), r = 4.2, blades = 2, rpm = 1660, axis = "x" },
  style = "attackheli", tandem = true, tw = 3.4, boom = 16,
  stub = { x = 2.8, span = 5.2, y = -0.4, z = 0.2 },
  -- 12-01 照战雷的 AH-1W：外侧挂架地狱火 / 陶式（每边 4 枚）、FFAR 火箭巢，内侧只挂火箭巢；空空弹是 AIM-9L（原来的 AIM-9X、毒刺它不挂）
  st = mirror({
    { name = "tip", pos = V(8.2, -0.6, 0.3), opts = { "aim9l" } },
    { name = "outer", pos = V(6.4, -1.6, 0.3), opts = { "agm114", "tow", "ffar" }, n = N({ agm114 = 4, tow = 4 }) },
    { name = "inner", pos = V(4.0, -1.6, 0.3), opts = { "ffar" } },
  }),
  presets = { preset("at", { tip = "aim9l", outer = "agm114", inner = "ffar" }), preset("mix", { tip = "aim9l", outer = "tow", inner = "ffar" }),
    preset("rkt", { outer = "ffar", inner = "ffar" }) } }
-- AH-1Z 蝰蛇（美国海军陆战队，2010；用户 12-01「给美再做些直升机」）：AH-1W 改四片复合材料桨叶、加长的短翼（每边两个挂架 + 翼尖导轨，最多 16 枚地狱火），
--   机头 M197、目标瞄准系统 TSS。原模型 DevPoly3D 的（tools/models/sf_air.py ah1z）
D.ah1z = { kind = "heli", cat = "heli", L = 42, W = 12.6, H = 13.0, gearH = 4.0, hp = 1050, vMax = 97, climb = 32, yaw = 72, tilt = 26, accel = 28,
  seats = 2, flares = 40, gun = "m197", gunAmmo = 750, gunPos = V(0, -2.1, -15.6), gunTur = { -110, 110, -50, 21 },
  rotor = { hub = V(0, 7.5, -5.3), r = 20.5, blades = 4, rpm = 293, dir = 1, chord = 1.9 }, tail = { hub = V(-1.7, 4.65, 19.4), r = 4.1, blades = 4, rpm = 1600, axis = "x" },
  style = "attackheli", tandem = true, tw = 3.4, boom = 16,
  stub = { x = 1.3, span = 4.4, y = -0.6, z = -5.0 },
  st = mirror({
    { name = "tip", pos = V(6.0, 0.23, -4.9), opts = { "aim9x", "aim92" }, n = N({ aim9x = 1, aim92 = 2 }) },   -- 位置同原模型量的（ImportedAir pyl，体坐标 = 离地 − gearH）
    { name = "outer", pos = V(5.0, -0.14, -5.2), opts = { "agm114", "hydra" }, n = N({ agm114 = 4 }) },
    { name = "inner", pos = V(3.9, -0.2, -5.2), opts = { "agm114", "hydra" }, n = N({ agm114 = 4 }) },
  }),
  presets = { preset("at", { tip = "aim9x", outer = "agm114", inner = "agm114" }), preset("mix", { tip = "aim9x", outer = "agm114", inner = "hydra" }),
    preset("rkt", { tip = "aim9x", outer = "hydra", inner = "hydra" }) } }
-- OH-58D 基奥瓦勇士（美国陆军武装侦察直升机，1991）：桅顶瞄准具（旋翼上面的球，吊舱从那里看：eoPos）、并列双座、两边各一个通用挂架——
--   左边固定挂 M296 点五〇机枪吊舱（原模型就挂着），右边挂两枚地狱火 / 七管火箭巢 / 两枚毒刺。原模型 Sujal Patil 的
D.oh58d = { kind = "heli", cat = "heli", L = 28, W = 9.0, H = 11.0, gearH = 3.6, hp = 700, vMax = 76, climb = 28, yaw = 85, tilt = 28, accel = 30,
  seats = 2, flares = 20, gun = "m296", gunAmmo = 500, gunPos = V(-3.8, -1.5, -9.9),   -- 机枪口（左挂架上那个吊舱的枪口，原模型量的）
  rotor = { hub = V(0, 4.27, -5.8), r = 14.9, blades = 4, rpm = 395, dir = 1, chord = 0.9 }, tail = { hub = V(-1.14, 1.65, 10.8), r = 2.7, blades = 2, rpm = 2400, axis = "x" },
  style = "attackheli", tandem = false, tw = 3.0, boom = 13, eoPos = V(0, 6.4, -5.84), engines = 1,   -- 桅顶瞄准球的球心；单发（艾利逊 250-C30R）
  stub = { x = 2.2, span = 2.4, y = -1.6, z = -6.5 },
  st = { { name = "pylR", pos = V(3.8, -1.65, -6.54), opts = { "agm114", "hydra7", "aim92" }, n = N({ agm114 = 2, aim92 = 2 }) } },
  presets = { preset("at", { pylR = "agm114" }), preset("rkt", { pylR = "hydra7" }), preset("aa", { pylR = "aim92" }) } }
D.ah1s = hv(D.ah1w, { L = 38, W = 9.0, hp = 820, vMax = 89, yaw = 65, engines = 1,   -- AH-1S（陆上自卫队）：单发、两片桨、陶式
  gunAmmo = 750, rotor = { hub = V(0, 5.2, -0.5), r = 18.8, blades = 2, rpm = 324, dir = 1, chord = 1.6 },
  tail = { hub = V(-1.2, 4.4, 21), r = 3.6, blades = 2, rpm = 1660, axis = "x" },
  stub = { x = 2.6, span = 4.0, y = -0.4, z = 0.2 },
  -- 12-01 照战雷的 AH-1S（日本）：外侧挂架陶式（每边 4 枚）或 FFAR 火箭巢，内侧只挂火箭巢（九头蛇是后来的，它挂 FFAR）
  st = mirror({
    { name = "outer", pos = V(5.8, -1.6, 0.3), opts = { "tow", "ffar" }, n = N({ tow = 4 }) },
    { name = "inner", pos = V(3.8, -1.6, 0.3), opts = { "ffar" } },
  }),
  presets = { preset("at", { outer = "tow", inner = "ffar" }), preset("rkt", { outer = "ffar", inner = "ffar" }) } })
D.oh1 = { kind = "heli", cat = "heli", L = 34, W = 9.0, H = 10.8, gearH = 3.8, hp = 720, vMax = 90, climb = 34, yaw = 85, tilt = 28, accel = 30,   -- OH-1 忍者（川崎）：侦察直升机，涵道尾桨
  seats = 2, flares = 30,
  rotor = { hub = V(0, 4.8, -0.4), r = 16.2, blades = 4, rpm = 380, dir = 1, chord = 1.0 }, tail = { hub = V(-0.4, 3.2, 16.4), r = 1.8, blades = 8, rpm = 3000, axis = "x" },
  style = "attackheli", tandem = true, tw = 3.2, boom = 13,
  stub = { x = 2.4, span = 3.4, y = -0.4, z = 0.2 },
  st = mirror({ { name = "stub", pos = V(5.0, -1.2, 0.2), opts = { "type91" }, n = N({ type91 = 2 }) } }),
  presets = { preset("aa", { stub = "type91" }), preset("none", {}) } }
D.ah64dj = hv(D.ah64e, { hp = 980, like = "ah64e" })   -- AH-64DJ（陆上自卫队）：长弓阿帕奇，借 AH-64E 的原模型（like：没有自己的模型就用这一型的，挂点也照它）
-- 12-01 美国直升机（用户「给美再做些直升机」「黑鹰也做一下」）：
--   AH-64A：第一代阿帕奇（1986），没有长弓雷达，地狱火要激光一直照着；AH-64D 长弓（1997）：同 AH-64DJ。都借 AH-64E 的原模型（模型本身就是 AH-64D）
D.ah64a = hv(D.ah64e, { like = "ah64e", hp = 950, vMax = 89, ircm = false, longbow = false })
D.ah64d = hv(D.ah64e, { like = "ah64e", hp = 980, vMax = 90 })
--   MH-60L DAP（直接行动渗透者，美国陆军第 160 特种作战航空团）：黑鹰的武装型——左边短翼靠机身那段下面一门 M230 30 毫米链式炮（固定朝前，
--   原模型没有：addParts 补画炮舱和炮管，元数据坐标），ESSS 两个内侧挂架挂地狱火 / 火箭巢 / 毒刺（外侧挂架上是原模型自带的副油箱）。借 UH-60 的原模型
D.mh60l = hv(D.uh60, { like = "uh60", hp = 950, vMax = 86, transport = false,
  gun = "m230e", gunAmmo = 1100, gunPos = V(-4.6, -0.2, -16.2),
  addParts = { { c = { -4.6, 4.75, -11.6 }, s = { 0.8, 0.8, 2.9 }, col = { 52, 54, 50 } }, { c = { -4.6, 4.55, -14.6 }, s = { 0.24, 0.24, 3.2 }, col = { 40, 41, 40 } },
    { c = { -4.6, 5.7, -11.6 }, s = { 0.3, 1.1, 0.7 }, col = { 52, 54, 50 } } },
  st = mirror({ { name = "stub", pos = V(6.2, 0.46, -11.5), opts = { "agm114", "hydra", "aim92" }, n = N({ agm114 = 4, aim92 = 2 }) } }),
  presets = { preset("dap", { stub = "agm114" }), preset("rkt", { stub = "hydra" }), preset("aa", { stub = "aim92" }) } })
--   RAH-66 科曼奇（波音—西科斯基，1996 年首飞的隐身武装侦察直升机，2004 年下马）：五片桨、涵道尾桨、机头 XM301 三管 20 毫米炮塔，
--   外挂短翼两头各 4 枚地狱火（原模型的内弹舱门是打开的姿态，照留）；雷达截面很小（Radars.lua RCS）。原模型 Muhamad Mirza Arrafi 的
D.rah66 = { kind = "heli", cat = "heli", L = 37.4, W = 12.3, H = 11.9, gearH = 3.6, hp = 950, vMax = 104, climb = 30, yaw = 80, tilt = 28, accel = 30,
  seats = 2, flares = 30, gun = "xm301", gunAmmo = 500, gunPos = V(0, -1.6, -15.05), gunTur = { -120, 120, -45, 15 },
  rotor = { hub = V(0, 5.0, -4.33), r = 16.7, blades = 5, rpm = 355, dir = 1, chord = 1.1 }, tail = { hub = V(0.29, 0.28, 14.13), r = 1.9, blades = 8, rpm = 3000, axis = "x" },
  style = "attackheli", tandem = true, tw = 3.2, boom = 14,
  stub = { x = 2.6, span = 3.4, y = 0.6, z = -4.85 },
  st = mirror({ { name = "stub", pos = V(4.9, 0.62, -4.85), opts = { "agm114", "hydra", "aim92" }, n = N({ agm114 = 4, aim92 = 2 }) } }),
  presets = { preset("at", { stub = "agm114" }), preset("rkt", { stub = "hydra" }), preset("aa", { stub = "aim92" }) } }
D.mi8 = { kind = "heli", ircm = true, cat = "heli", L = 51, W = 9.0, H = 15.8, gearH = 4.8, hp = 1300, vMax = 81, climb = 24, yaw = 45, tilt = 20, accel = 20,   -- 米-8MT：运输，B-8V20 火箭巢
  seats = 4, transport = true, flares = 40, gun = "m134", gunAmmo = 1500, door = { x = 4.2, y = 0.8, z = -10 },
  rotor = { hub = V(0, 8.0, -1.5), r = 29.8, blades = 5, rpm = 192, dir = -1, chord = 1.6 }, tail = { hub = V(1.6, 6.4, 29.5), r = 5.4, blades = 3, rpm = 1124, axis = "x" },
  style = "utility", cabin = { w = 7.8, h = 6.6, len = 26 }, sideDoor = true,
  stub = { x = 4.4, span = 4.0, y = 0.0, z = -2.0 },
  st = mirror({ { name = "stub", pos = V(7.2, -0.6, -2.0), opts = { "s8" } } }),
  presets = { preset("none", {}), preset("rkt", { stub = "s8" }) } }
D.nh90 = { kind = "heli", cat = "heli", L = 45, W = 9.0, H = 14.6, gearH = 4.6, hp = 1050, vMax = 97, climb = 30, yaw = 55, tilt = 22, accel = 24,   -- NH90 TTH（德国陆军）：运输，舱门机枪
  seats = 4, transport = true, flares = 40, gun = "m134", gunAmmo = 1500, door = { x = 3.9, y = 0.8, z = -5.5 },
  rotor = { hub = V(0, 7.4, -1.0), r = 22.8, blades = 4, rpm = 256, dir = -1, chord = 1.6 }, tail = { hub = V(1.6, 6.0, 23.5), r = 4.5, blades = 4, rpm = 1300, axis = "x" },
  style = "utility", cabin = { w = 7.4, h = 6.4, len = 18 }, sideDoor = true,
  stub = { x = 4.2, span = 0.1, y = 0.6, z = 0.4 },
  st = {}, presets = { preset("none", {}) } }
D.uh1n = { kind = "heli", cat = "heli", L = 36, W = 8.0, H = 12.2, gearH = 4.0, hp = 900, vMax = 71, climb = 26, yaw = 60, tilt = 22, accel = 22,   -- UH-1N 双休伊（美国海军陆战队）：双发、两片桨，运输，舱门机枪、火箭巢
  seats = 4, transport = true, flares = 30, gun = "m134", gunAmmo = 1500, door = { x = 3.4, y = 0.6, z = -4.0 },
  rotor = { hub = V(0, 6.4, -1.0), r = 20.6, blades = 2, rpm = 324, dir = 1, chord = 1.6 }, tail = { hub = V(-1.2, 5.4, 21.5), r = 3.6, blades = 2, rpm = 1660, axis = "x" },
  style = "utility", cabin = { w = 6.8, h = 5.6, len = 14 }, sideDoor = true,
  stub = { x = 3.6, span = 2.6, y = 0.2, z = 0.0 },
  st = mirror({ { name = "stub", pos = V(5.8, -0.6, 0.0), opts = { "ffar" } } }),   -- 12-01：1971 年的双休伊挂 FFAR 火箭巢（九头蛇是八十年代以后的）
  presets = { preset("none", {}), preset("rkt", { stub = "ffar" }) } }
D.z8 = { kind = "heli", cat = "heli", L = 56, W = 14, H = 18.6, gearH = 5.0, hp = 1350, vMax = 85, climb = 22, yaw = 40, tilt = 18, accel = 18,   -- 直-8（昌河，超黄蜂的路子）：六片桨，大运输舱
  seats = 4, transport = true, flares = 40, gun = "m134", gunAmmo = 1500, door = { x = 4.6, y = 1.0, z = -12 },
  rotor = { hub = V(0, 9.4, -2.0), r = 26.5, blades = 6, rpm = 210, dir = -1, chord = 1.8 }, tail = { hub = V(1.8, 8.2, 31.5), r = 5.6, blades = 5, rpm = 990, axis = "x" },
  style = "utility", cabin = { w = 8.6, h = 7.6, len = 30 }, sideDoor = true,
  stub = { x = 4.8, span = 2.4, y = -1.6, z = -2.0 },
  st = mirror({ { name = "stub", pos = V(6.8, -2.2, -2.0), opts = { "fl90" } } }),
  presets = { preset("none", {}), preset("rkt", { stub = "fl90" }) } }
-- 直-9W（哈飞，12-01 用户「然后做完去给中系补直升机」）：国产的海豚 2（AS365N，同一个外形），机舱两边一根横梁挂武器——
--   每边外侧 2 枚红箭-8（有线指令，机舱顶上的光学瞄准具）或火箭巢 / 天燕-90、内侧火箭巢；没有固定机炮。11 片涵道尾桨
D.z9w = { kind = "heli", cat = "heli", L = 34, W = 11.0, H = 10.4, gearH = 3.8, hp = 820, vMax = 90, climb = 30, yaw = 80, tilt = 26, accel = 28,
  seats = 2, flares = 30,
  rotor = { hub = V(0, 6.0, -1.0), r = 16.7, blades = 4, rpm = 350, dir = -1, chord = 1.1 }, tail = { hub = V(0, 1.2, 14.8), r = 1.45, blades = 11, rpm = 3600, axis = "x" },
  style = "utility", cabin = { w = 5.4, h = 4.6, len = 12 },
  stub = { x = 2.8, span = 3.4, y = -0.8, z = -1.0 },
  -- 12-01 照战雷的直-9W：外侧红箭-8（每边 2 枚）、天燕-90（每边 2 枚）或 90-1 火箭巢，内侧只挂火箭巢
  st = mirror({
    { name = "outer", pos = V(5.4, -1.6, -1.0), opts = { "hj8", "ty90", "fl90" }, n = N({ hj8 = 2, ty90 = 2 }) },
    { name = "inner", pos = V(3.8, -1.6, -1.0), opts = { "fl90" } },
  }),
  presets = { preset("at", { outer = "hj8", inner = "fl90" }), preset("aa", { outer = "ty90", inner = "fl90" }), preset("rkt", { outer = "fl90", inner = "fl90" }) } }
-- 直-9WA（夜战型，2005 年）：机头下面一个红外 / 电视转塔、激光测距，外侧还能挂天燕-90 空空导弹；借直-9W 的原模型
D.z9wa = hv(D.z9w, { hp = 850, vMax = 92, like = "z9w", flares = 40,
  -- 12-01 照战雷的直-9WA：外侧红箭-8E（每边 4 枚）、天燕-90（每边 4 枚）或火箭巢，内侧只挂火箭巢
  st = mirror({
    { name = "outer", pos = V(5.4, -1.6, -1.0), opts = { "hj8", "ty90", "fl90" }, n = N({ hj8 = 4, ty90 = 4 }) },
    { name = "inner", pos = V(3.8, -1.6, -1.0), opts = { "fl90" } },
  }),
  presets = { preset("at", { outer = "hj8", inner = "fl90" }), preset("aa", { outer = "ty90", inner = "fl90" }), preset("rkt", { outer = "fl90", inner = "fl90" }) } })
-- 直-10（12-01 用户「然后做完去给中系补直升机」，模型是用户给的文件）：串列双座、五片桨、剪刀式四片尾桨（右边），机头 23 毫米炮塔；
--   短翼两边各两个挂点：AKD-10 激光反坦克导弹、天燕-90 空空导弹、火箭巢
D.z10 = { kind = "heli", ircm = true, cat = "heli", L = 40, W = 12.4, H = 11.0, gearH = 4.0, hp = 1000, vMax = 95, climb = 32, yaw = 75, tilt = 26, accel = 28,
  seats = 2, flares = 40, gun = "zh23", gunAmmo = 300, gunPos = V(0, -2.6, -14.5), gunTur = { -90, 90, -45, 10 },   -- 备弹 300 发（战雷；原来 500）
  rotor = { hub = V(0, 6.2, -1.0), r = 18.2, blades = 5, rpm = 300, dir = -1, chord = 1.3 }, tail = { hub = V(1.6, 4.6, 19.5), r = 3.9, blades = 4, rpm = 1500, axis = "x", scissor = true },
  style = "attackheli", tandem = true, tw = 3.6, boom = 16,
  stub = { x = 2.8, span = 4.6, y = -0.6, z = 0.2 },
  -- 12-01 照战雷的直-10：AKD-10 只挂外侧（每边 4 枚），天燕-90 内外都能挂（每边 4 枚）；战雷里它的火箭是 FS70 / 57-1（表里没有），不挂 90-1
  st = mirror({
    { name = "outer", pos = V(6.2, -1.6, 0.3), opts = { "akd10", "ty90" }, n = N({ akd10 = 4, ty90 = 4 }) },
    { name = "inner", pos = V(4.0, -1.6, 0.3), opts = { "ty90" }, n = N({ ty90 = 4 }) },
  }),
  presets = { preset("at", { outer = "akd10" }), preset("mix", { outer = "akd10", inner = "ty90" }), preset("aa", { outer = "ty90", inner = "ty90" }) } }
-- 直-10W（用户给的另一个文件，自己的模型）：同直-10，结实一点
D.z10w = hv(D.z10, { hp = 1050, vMax = 96 })
-- 直-21（aidenblakeordonez 的模型，用户 12-01 说认识作者、是他自己做的）：新一代攻击直升机，同直-10 的布局，五片桨、尾桨在左边
D.z21 = hv(D.z10, { hp = 1100, vMax = 100, yaw = 80, accel = 30, flares = 48,
  rotor = { hub = V(0, 6.0, -2.0), r = 15.7, blades = 5, rpm = 330, dir = -1, chord = 1.2 }, tail = { hub = V(-1.4, 4.4, 19.0), r = 3.8, blades = 4, rpm = 1700, axis = "x" } })
-- 米-171（中国陆军航空兵买的米-8 出口型，大量装备）：五片桨、两边短翼挂火箭巢；外形同米-8MT，借它的原模型
D.mi171 = hv(D.mi8, { like = "mi8", hp = 1300, vMax = 83,
  st = mirror({ { name = "stub", pos = V(7.2, -0.6, -2.0), opts = { "fl90", "s8" } } }),
  presets = { preset("none", {}), preset("rkt", { stub = "fl90" }) } })
-- 卡-58「黑色幽灵」（卡莫夫的隐身攻击直升机方案，aidenblakeordonez 的模型，用户 12-01 说认识作者、是他自己做的）：
--   共轴双旋翼、没有尾桨，机头 2A42 炮塔、短翼挂旋风 / 针，隐身外形（雷达不容易看到）
D.ka58 = hv(D.ka52, { L = 41, W = 20.0, H = 16.0, gearH = 4.4, hp = 1200, vMax = 105, yaw = 85, accel = 30, stealth = true,
  gunPos = V(0, -2.8, -17), gunTur = { -110, 110, -40, 13 },   -- 方案机：炮塔在机头正下（不像卡-52 装在侧面），转动范围按米-28 的 NPPU-28
  rotor = { hub = V(0, 6.6, -0.5), r = 20.3, blades = 3, rpm = 270, dir = 1, chord = 1.4 }, rotor2 = { hub = V(0, 9.6, -0.5), r = 20.3, blades = 3, rpm = 270, dir = -1, chord = 1.4 } })
D.ch47j = hv(D.ch47, { like = "ch47" })   -- CH-47J（陆上自卫队）：借 CH-47 的原模型
-- UH-60JA（陆上自卫队）：借 UH-60 的原模型；12-01 照真机——陆自的 UH-60JA 不挂火箭巢、地狱火，短翼只挂外挂油箱（挂点位置同 UH-60）
D.uh60ja = hv(D.uh60, { like = "uh60",
  st = mirror({ { name = "stub", pos = V(6.8, -0.4, 0.5), opts = { "tk230" } } }),
  presets = { preset("none", {}), preset("tank", { stub = "tk230" }) } })

---------------------------------------------------------------- 固定翼

-- 外形：fus 机身（长、宽、高）、nose 机头锥长、canopy 座舱盖（z、长、宽、高）、wing / canard / htail 梯形（一半，右边）、
--   vt 垂尾 { x, zr0, zr1, zt0, zt1, h, cant }（allMove 全动）、eng 发动机尾喷口 { x, y, z, r }、intake 进气道样式、
--   gear { nose = { z, len }, main = { x, z, len }, r 机轮半径 }、bays 弹舱门 { main = { z0, z1, w }, sideR = { x, z0, z1, w } }
--   carrier 舰载（尾钩、能从航母起飞）、fold 折叠机翼（翼根 x）
D.j20 = { kind = "jet", cat = "jet", L = 57, W = 36, H = 12.5, gearH = 6.4, hp = 700, stall = 105, vMil = 360, vAB = 470, accel = 52, abAccel = 34,
  pitch = 48, roll = 210, yaw = 18, g = 9, flares = 32, gun = nil, ab = true, stealth = true,
  fus = { len = 55, w = 6.4, h = 4.6, y = 0 }, nose = 10, canopy = { z = -15.5, len = 9.5, w = 3.0, h = 2.4, y = 2.4 },
  intake = "dsi", intakeZ = -8, intakeW = 2.4,
  wing = { xr = 3.0, zr0 = -4, zr1 = 20, xt = 18, zt0 = 12.5, zt1 = 16.5, y = 0.2 }, elevon = true,
  canard = { xr = 3.0, zr0 = -15, zr1 = -8.5, xt = 10, zt0 = -9.5, zt1 = -7.5, y = 1.0 },
  vt = { x = 3.6, zr0 = 16, zr1 = 26, zt0 = 22.5, zt1 = 27, h = 8.5, cant = 27, allMove = true },
  eng = { { x = 1.9, y = 0, z = 27.5, r = 1.35 }, { x = -1.9, y = 0, z = 27.5, r = 1.35 } },
  -- 起落架位置照原模型补的那套（tools/models/j20_gear.py：前起落架在座舱下、主起落架在侧弹舱后面，都往前收）；没导入原模型时零件拼的也摆这里
  gear = { nose = { z = -13.6, len = 5.2 }, main = { x = 3.4, z = 11.6, len = 5.0 }, r = 1.1 },
  -- 弹舱照原模型（j20_v5，tools/models/mainbay.py）和真机（用户 11-23：「检查一下 j20 弹仓打开是不是跟现实一样」）：
  --   主弹舱 x ±2.18、z −6.16～5.88，四枚霹雳-15 一排挂在舱顶的弹射发射架下（中间龙骨分开左右两半，外侧两枚往后错一点）；pos 是挂点（弹背），弹体中心再往下半个弹径
  --   侧弹舱在机身下侧的斜面上：霹雳-10 收在舱里，sideArm 是挂架的转轴（右侧，机体坐标）和转多少——挂架绕转轴把弹连发射轨一起转出舱外、
  --   舱门随后关上（AirModels.lua：先开门、再转出、再关门）；侧弹舱的 pos 是收在舱里时的弹体中心
  bays = { main = { z0 = -6.16, z1 = 5.88, w = 4.37 }, sideR = { x = 3.9, z0 = -5.29, z1 = 4.34, w = 1.3 } },
  sideArm = { p = V(3.2435, -1.7543, 0), A = math.rad(86) },
  st = mirror({
    { name = "bayM1", pos = V(0.55, -1.51, -0.42), bay = "main", opts = { "pl15", "ls6" } },
    { name = "bayM2", pos = V(1.55, -1.51, 0.12), bay = "main", opts = { "pl15", "ls6" } },
    { name = "bayS", pos = V(3.493, -0.6915, -0.476), bay = "sideR", opts = { "pl10" } },
    { name = "wing", pos = V(9.5, -1.0, 7.5), opts = { "pl15", "pl10", "kd88", "ls6", "lt2", "tk800" } },
  }),
  presets = { preset("aa", { bayM1 = "pl15", bayM2 = "pl15", bayS = "pl10" }), preset("ag", { bayM1 = "ls6", bayM2 = "pl15", bayS = "pl10" }),
    preset("beast", { bayM1 = "pl15", bayM2 = "pl15", bayS = "pl10", wing = "kd88" }) } }
D.j35 = { kind = "jet", cat = "jet", L = 48, W = 32, H = 13, gearH = 6.6, hp = 650, stall = 98, vMil = 350, vAB = 450, accel = 50, abAccel = 34,
  pitch = 50, roll = 220, yaw = 20, g = 9, flares = 32, ab = true, stealth = true, carrier = true, fold = 9.5,
  fus = { len = 46, w = 6.0, h = 4.6, y = 0 }, nose = 9, canopy = { z = -12, len = 8.5, w = 2.9, h = 2.4, y = 2.4 },
  intake = "dsi", intakeZ = -6, intakeW = 2.2,
  wing = { xr = 3.0, zr0 = -1, zr1 = 13, xt = 16, zt0 = 9, zt1 = 13.5, y = 0.2 },
  htail = { xr = 2.6, zr0 = 15, zr1 = 22, xt = 9.5, zt0 = 19.5, zt1 = 22.5, y = 0.2 },
  vt = { x = 3.2, zr0 = 11.5, zr1 = 20, zt0 = 17, zt1 = 21, h = 7.6, cant = 25 },
  eng = { { x = 1.7, y = 0, z = 23.5, r = 1.25 }, { x = -1.7, y = 0, z = 23.5, r = 1.25 } },
  gear = { nose = { z = -12, len = 5.4 }, main = { x = 3.2, z = 4.5, len = 5.2 }, r = 1.1, hook = 20 },
  bays = { main = { z0 = -4, z1 = 7, w = 4.6 } },
  st = mirror({
    { name = "bay1", pos = V(1.1, -2.2, 1.5), bay = "main", opts = { "pl15", "pl10", "ls6" } },
    { name = "bay2", pos = V(2.9, -1.9, 1.5), bay = "main", opts = { "pl15", "pl10", "ls6" } },
    { name = "wingI", pos = V(7.2, -1.1, 5.5), opts = { "pl15", "kd88", "ls6", "lt2", "tk800" } },
    { name = "wingO", pos = V(11.5, -0.9, 8.0), opts = { "pl10", "pl15", "pl12" } },
  }),
  presets = { preset("aa", { bay1 = "pl15", bay2 = "pl15" }), preset("ag", { bay1 = "ls6", bay2 = "pl15" }),
    preset("beast", { bay1 = "pl15", bay2 = "pl15", wingI = "kd88", wingO = "pl10" }) } }
D.j15t = { kind = "jet", cat = "jet", L = 61, W = 41, H = 16.5, gearH = 7.2, hp = 760, stall = 102, vMil = 330, vAB = 440, accel = 46, abAccel = 34,
  pitch = 44, roll = 190, yaw = 18, g = 8.5, flares = 48, gun = "gsh30", gunAmmo = 150, gunPos = V(3.0, 1.2, -16), ab = true, carrier = true, fold = 9.7,
  fus = { len = 58, w = 5.2, h = 4.6, y = 0 }, nose = 11, canopy = { z = -17, len = 9, w = 2.8, h = 2.5, y = 2.6 },
  intake = "box", intakeZ = -4, intakeW = 3.0, nacelle = { x = 2.8, w = 3.4, h = 3.4 },
  wing = { xr = 4.0, zr0 = -8, zr1 = 12, xt = 20.5, zt0 = 9, zt1 = 13, y = 0.4, lerx = true },
  canard = { xr = 3.4, zr0 = -13, zr1 = -8.5, xt = 8.5, zt0 = -10, zt1 = -7.5, y = 1.0 },
  htail = { xr = 4.6, zr0 = 17, zr1 = 25, xt = 12.5, zt0 = 22.5, zt1 = 26, y = -0.2 },
  vt = { x = 3.3, zr0 = 13, zr1 = 23.5, zt0 = 21, zt1 = 25, h = 10, cant = 0 },
  eng = { { x = 2.8, y = -0.2, z = 28.5, r = 1.5 }, { x = -2.8, y = -0.2, z = 28.5, r = 1.5 } },
  gear = { nose = { z = -14, len = 6.0 }, main = { x = 3.6, z = 3.5, len = 5.6 }, r = 1.25, hook = 24 },
  -- 12-01 照战雷的歼-15T：红外弹是霹雳-8B（翼尖、外侧、中段），雷达弹是霹雳-12（中段、内侧、进气道下）；战雷里它没有霹雳-10 / 15、
  --   雷霆-2、副油箱；KD-88、鹰击-83K、鹰击-91 挂中段 / 内侧，250-3、雷石-6 挂外侧到进气道下
  st = mirror({
    { name = "tip", pos = V(20.6, -0.1, 11.5), opts = { "pl8" } },
    { name = "outer", pos = V(16, -1.1, 8.5), opts = { "pl8", "ls6", "b2503" } },
    { name = "mid", pos = V(12, -1.3, 6.0), opts = { "pl8", "pl12", "kd88", "yj83k", "yj91", "ls6", "b2503", "fl90" } },
    { name = "inner", pos = V(7.8, -1.5, 4.0), opts = { "pl12", "kd88", "yj83k", "yj91", "ls6", "b2503" } },
    { name = "duct", pos = V(2.8, -3.6, 3.0), opts = { "pl12", "ls6", "b2503" }, ej = true },
  }),
  presets = { preset("aa", { tip = "pl8", outer = "pl8", mid = "pl12", inner = "pl12", duct = "pl12" }),
    preset("antiship", { tip = "pl8", outer = "pl8", mid = "pl12", inner = "yj83k", duct = "pl12" }),   -- 两枚鹰击-83K（原模型的挂法）
    preset("ag", { tip = "pl8", outer = "ls6", mid = "kd88", inner = "ls6", duct = "pl12" }),
    preset("strike", { tip = "pl8", outer = "b2503", mid = "b2503", inner = "b2503", duct = "ls6" }),
    preset("sead", { tip = "pl8", outer = "pl8", mid = "yj91", inner = "pl12", duct = "pl12" }) } }
D.j16 = { kind = "jet", cat = "jet", L = 61, W = 41, H = 16.5, gearH = 7.2, hp = 780, stall = 100, vMil = 335, vAB = 450, accel = 46, abAccel = 36,
  pitch = 44, roll = 190, yaw = 18, g = 8.5, flares = 48, gun = "gsh30", gunAmmo = 150, gunPos = V(3.0, 1.2, -16), ab = true,
  fus = { len = 58, w = 5.2, h = 4.6, y = 0 }, nose = 11, canopy = { z = -16.5, len = 10.5, w = 2.8, h = 2.5, y = 2.6 }, twoSeat = true,
  intake = "box", intakeZ = -4, intakeW = 3.0, nacelle = { x = 2.8, w = 3.4, h = 3.4 },
  wing = { xr = 4.0, zr0 = -8, zr1 = 12, xt = 20.5, zt0 = 9, zt1 = 13, y = 0.4, lerx = true },
  htail = { xr = 4.6, zr0 = 17, zr1 = 25, xt = 12.5, zt0 = 22.5, zt1 = 26, y = -0.2 },
  vt = { x = 3.3, zr0 = 13, zr1 = 23.5, zt0 = 21, zt1 = 25, h = 10, cant = 0 },
  eng = { { x = 2.8, y = -0.2, z = 28.5, r = 1.5 }, { x = -2.8, y = -0.2, z = 28.5, r = 1.5 } },
  gear = { nose = { z = -14, len = 6.0 }, main = { x = 3.6, z = 3.5, len = 5.6 }, r = 1.25 },
  -- 12-01 照战雷的歼-16：红外弹霹雳-8B（翼尖、外侧、中段）、雷达弹霹雳-12（外侧到进气道下）；KD-88、鹰击-83K 只挂中段 / 内侧，
  --   鹰击-91、雷石-6、雷霆-2、250-3 挂中段到进气道下；战雷里它没有霹雳-10 / 15、没有副油箱。苏-30SM（借这个模型）见 VER.ru_su30sm
  st = mirror({
    { name = "tip", pos = V(20.6, -0.1, 11.5), opts = { "pl8" } },
    { name = "outer", pos = V(16, -1.1, 8.5), opts = { "pl8", "pl12", "ls6", "b2503" } },
    { name = "mid", pos = V(12, -1.3, 6.0), opts = { "pl8", "pl12", "kd88", "yj91", "yj83k", "ls6", "lt2", "b2503", "fl90" } },
    { name = "inner", pos = V(7.8, -1.5, 4.0), opts = { "pl12", "kd88", "yj91", "yj83k", "ls6", "lt2", "b2503" } },
    { name = "duct", pos = V(2.8, -3.6, 3.0), opts = { "pl12", "ls6", "b2503" }, ej = true },
  }),
  presets = { preset("aa", { tip = "pl8", outer = "pl8", mid = "pl12", inner = "pl12", duct = "pl12" }),
    preset("ag", { tip = "pl8", outer = "pl12", mid = "kd88", inner = "kd88", duct = "ls6" }),
    preset("antiship", { tip = "pl8", outer = "pl12", mid = "yj83k", inner = "yj83k", duct = "pl12" }),
    preset("strike", { tip = "pl8", outer = "b2503", mid = "b2503", inner = "b2503", duct = "ls6" }),
    preset("sead", { tip = "pl8", outer = "pl12", mid = "yj91", inner = "yj91", duct = "pl12" }) } }
-- 歼-11B（用户 11-22：「sketchfeb 有个 j36 j10 j11……全部下载下来做进去」）：沈飞照苏-27 做的单座重型战斗机；原模型 Rhine_Lab_Muelsyse 的「Shenyang J-11」
--   （CC-BY，models/air/j11.glb，tools/models/sf_air.py）：全长 21.9 米、翼展 14.7 米、全高 5.9 米；全动平尾、襟副翼、双垂尾方向舵、背上的大减速板、
--   起落架舱门是原模型的（放起落架时打开），支柱、机轮用零件拼的（原模型是收着起落架的飞行状态）；普通喷口，没有推力矢量
D.j11 = { kind = "jet", cat = "jet", L = 61, W = 39, H = 14, gearH = 10, hp = 760, stall = 98, vMil = 330, vAB = 445, accel = 45, abAccel = 35,
  pitch = 44, roll = 200, yaw = 18, g = 9, flares = 48, gun = "gsh30", gunAmmo = 150, gunPos = V(2.6, 0.6, -9), ab = true,
  fus = { len = 58, w = 5.0, h = 4.4, y = 0 }, nose = 11, canopy = { z = -13.1, len = 6.2, w = 2.8, h = 1.9, y = 1.8 },
  intake = "box", intakeZ = -4, intakeW = 3.0, nacelle = { x = 2.6, w = 3.4, h = 3.4 },
  wing = { xr = 4.0, zr0 = -8, zr1 = 12, xt = 19.3, zt0 = 9, zt1 = 13, y = 0.0, lerx = true },
  htail = { xr = 4.6, zr0 = 17, zr1 = 25, xt = 12.5, zt0 = 22.5, zt1 = 26, y = -0.2 },
  vt = { x = 5.5, zr0 = 12, zr1 = 23, zt0 = 19, zt1 = 23.5, h = 9.5, cant = 0 },
  eng = { { x = 2.4, y = -0.1, z = 27.7, r = 1.65 }, { x = -2.4, y = -0.1, z = 27.7, r = 1.65 } },
  gear = { nose = { z = -11.5, len = 7.8 }, main = { x = 5.3, z = 6.0, len = 8.2 }, r = 1.45 },
  -- 12-01 照战雷的歼-11B：红外弹霹雳-8B（翼尖、外侧、中段）、雷达弹霹雳-12（中段、进气道下、机腹）；雷石-6、250-3 挂外侧 / 中段，
  --   雷霆-2（战雷的 GB500 同类）、鹰击-91、90-1 火箭巢挂中段；战雷里它没有霹雳-10 / 15、KD-88。早期的歼-11（俄式弹）见 VER.cn_j11
  st = mirror({
    { name = "tip", pos = V(19.3, -0.2, 11.5), opts = { "pl8" } },
    { name = "outer", pos = V(14.5, -1.0, 8.0), opts = { "pl8", "ls6", "b2503" } },
    { name = "mid", pos = V(10.5, -1.2, 5.0), opts = { "pl8", "pl12", "ls6", "lt2", "yj91", "fl90", "b2503" } },
    { name = "duct", pos = V(2.6, -3.0, 2.0), opts = { "pl12" }, ej = true },
    { name = "ctr", pos = V(0, -2.6, -3.0), opts = { "pl12", "b2503" }, ej = true },
  }),
  presets = { preset("aa", { tip = "pl8", outer = "pl8", mid = "pl12", duct = "pl12", ctr = "pl12" }),
    preset("ag", { tip = "pl8", outer = "ls6", mid = "lt2", duct = "pl12", ctr = "b2503" }),
    preset("sead", { tip = "pl8", outer = "pl8", mid = "yj91", duct = "pl12", ctr = "pl12" }),
    preset("strike", { tip = "pl8", outer = "b2503", mid = "b2503", duct = "pl12", ctr = "b2503" }) } }
-- 歼-10C：成飞的单发鸭式三角翼多用途战斗机；原模型 andertan 的「Chengdu J10 "Vigorous Dragon"」（CC-BY，models/air/j10.glb）：
--   全长 16.9 米、翼展 9.8 米、全高 5.43 米；全动鸭翼、内外两段升降副翼、方向舵、座舱盖（前风挡不动）；腹部进气道、单个喷口（不带推力矢量）；
--   原模型是飞行状态，起落架用零件拼的
D.j10 = { kind = "jet", cat = "jet", L = 47, W = 28, H = 13, gearH = 6.4, hp = 620, stall = 92, vMil = 330, vAB = 450, accel = 48, abAccel = 38,
  pitch = 48, roll = 230, yaw = 20, g = 9, flares = 32, gun = "gsh23", gunAmmo = 200, gunPos = V(-1.5, -2.6, -4), ab = true,   -- 12-19：歼-10 是左进气道下一门 23-3 型双管 23 毫米（原来写成了 GSh-30-1）
  fus = { len = 45, w = 4.4, h = 4.2, y = 0 }, nose = 9, canopy = { z = -10.1, len = 5.0, w = 2.2, h = 2.0, y = 2.1 },
  intake = "box", intakeZ = -2, intakeW = 2.4,
  wing = { xr = 2.4, zr0 = -2, zr1 = 14.5, xt = 13.8, zt0 = 12.3, zt1 = 14.2, y = -2.0 },
  canard = { xr = 1.6, zr0 = -8.5, zr1 = -3.5, xt = 6.6, zt0 = -5.0, zt1 = -3.6, y = 0.6 },
  vt = { x = 0, zr0 = 11, zr1 = 23.5, zt0 = 20.5, zt1 = 24, h = 9.4, cant = 0 },
  eng = { { x = 0, y = -2.5, z = 22.1, r = 1.48 } },
  gear = { nose = { z = -9, len = 5.8 }, main = { x = 4.0, z = 6.5, len = 6.0 }, r = 1.1 },
  -- 12-01 照战雷的歼-10C：红外弹霹雳-8B（外 / 中 / 内三个翼下挂点）、雷达弹霹雳-12（中段、内侧；机腹中线双联挂两枚）；
  --   KD-88、鹰击-91 只挂中段；机身两侧的挂点只挂 250-3、雷石-6；机腹中线 800 升副油箱。战雷里它没有霹雳-10 / 15。歼-10A 见 VER.cn_j10a
  st = mirror({
    { name = "outer", pos = V(11.0, -2.8, 9.5), opts = { "pl8" } },
    { name = "mid", pos = V(8.0, -2.9, 7.0), opts = { "pl8", "pl12", "kd88", "yj91", "ls6", "lt2", "b2503", "fl90" } },
    { name = "inner", pos = V(5.0, -3.0, 5.0), opts = { "pl8", "pl12", "ls6", "lt2", "b2503" } },
    { name = "body", pos = V(2.0, -3.8, 3.0), opts = { "b2503", "ls6" } },
    { name = "ctr", pos = V(0, -4.2, 0), opts = { "tk800", "pl12", "b2503" }, n = N({ pl12 = 2 }) },
  }),
  presets = { preset("aa", { outer = "pl8", mid = "pl12", inner = "pl12", ctr = "pl12" }),
    preset("ag", { outer = "pl8", mid = "kd88", inner = "ls6", body = "b2503", ctr = "tk800" }),
    preset("sead", { outer = "pl8", mid = "yj91", inner = "pl12", ctr = "tk800" }),
    preset("strike", { outer = "pl8", mid = "b2503", inner = "b2503", body = "b2503", ctr = "b2503" }) } }
-- 歼-36：成飞的三发无尾「双三角 / 菱形翼」第六代战斗机（2024 年 12 月首飞）；原模型 positivevubez4eva 的「J36 v2」（CC-BY，models/air/j36.glb）：
--   全长 23 米、翼展 24 米（模型）、全高约 4.2 米；没有垂尾——后缘三段升降副翼（最外一段兼管偏航）；两侧 DSI 进气道加机背一个进气口、
--   三个喷口藏在机背的槽里；主弹舱 7.2 米长（两扇门）、两边侧弹舱各一扇门；小车式主起落架（一边前后两个轮）往前收、双轮前起落架往后收；只挂内弹舱
D.j36 = { kind = "jet", cat = "jet", L = 64, W = 68, H = 12, gearH = 7.0, hp = 820, stall = 100, vMil = 360, vAB = 480, accel = 50, abAccel = 36,
  pitch = 40, roll = 170, yaw = 14, g = 8.5, flares = 40, gun = nil, ab = true, stealth = true, flyingWing = true,
  fus = { len = 62, w = 8.4, h = 5.0, y = 0 }, nose = 12, canopy = { z = -18.8, len = 7.7, w = 4.8, h = 2.0, y = 2.8 },
  intake = "dsi", intakeZ = -10, intakeW = 2.6,
  wing = { xr = 8.4, zr0 = -14.7, zr1 = 30.8, xt = 34, zt0 = 17.1, zt1 = 22.1, y = 0 },
  eng = { { x = 4.5, y = 0.4, z = 19.8, r = 1.2 }, { x = -4.5, y = 0.4, z = 19.8, r = 1.2 }, { x = 0, y = 0.4, z = 19.8, r = 1.2 } },
  gear = { nose = { z = -17.1, len = 5.6 }, main = { x = 7.3, z = 8.1, len = 5.2, bogie = true }, r = 1.2 },
  bays = { main = { z0 = -11.4, z1 = 8.8, w = 6.6 }, sideR = { x = 4.5, z0 = -5.0, z1 = 8.8, w = 2.4 } },
  st = mirror({
    { name = "bayM1", pos = V(1.4, -1.7, -5.0), bay = "main", opts = { "pl15", "pl12", "ls6", "lt2" } },
    { name = "bayM2", pos = V(2.4, -1.9, 3.5), bay = "main", opts = { "pl15", "pl12", "ls6", "kd88" } },
    { name = "bayS", pos = V(4.5, -1.7, 1.8), bay = "sideR", opts = { "pl10" } },
  }),
  presets = { preset("aa", { bayM1 = "pl15", bayM2 = "pl15", bayS = "pl10" }), preset("ag", { bayM1 = "ls6", bayM2 = "pl15", bayS = "pl10" }),
    preset("strike", { bayM1 = "lt2", bayM2 = "kd88", bayS = "pl10" }) } }
-- 歼-6（用户 11-25 看机库截图：「这个j6很奇怪」——原来科技树的歼-6 借歼-8II 的模型和性能）：沈飞照米格-19S 造的双发超音速战斗机（1958 年首飞），
--   机头进气、55° 后掠中单翼带大翼刀、全动平尾、两台涡喷-6 并排；原模型 andertan 的「Shenyang J-6 "Farmer"」（CC-BY，models/air/j6.glb）。
--   尺寸照模型量（全长 12.54 米、翼展 8.74 米、垂尾顶离地 3.9 米）；三门 30-1 型 30 毫米炮（翼根两门各 70 发、机头一门 55 发），
--   翼下两对挂架：中段挂副油箱 / 250 公斤炸弹 / 火箭巢，内侧挂霹雳-2 / 火箭巢；没有雷达、没有热诱弹；
--   速度按真机（最大 1452 千米/时、马赫 1.35）在这张表里的比例：比歼-8II 慢三成，转得比它灵
D.j6 = { kind = "jet", cat = "jet", L = 35.1, W = 24.5, H = 10.9, gearH = 4.7, hp = 520, stall = 86, vMil = 268, vAB = 328, accel = 40, abAccel = 34,
  pitch = 40, roll = 150, yaw = 15, g = 8, flares = 0, gun = "nr30", gunAmmo = 195, gunPos = V(0, -0.5, -11.5), ab = true,
  gunPts = { V(-2.4, -0.7, -5.2), V(2.4, -0.7, -5.2), V(0.9, -1.2, -12.5) },   -- 12-19：三门 30 毫米轮着出——左右翼根各一门（各 73 发）、机头右下一门（49 发）
  fus = { len = 34, w = 3.8, h = 3.8, y = 0 }, nose = 1.5, canopy = { z = -9.1, len = 4.6, w = 1.9, h = 0.95, y = 2.1 },
  intake = "nose",
  wing = { xr = 1.3, zr0 = -9.5, zr1 = 2.6, xt = 12.2, zt0 = 5.4, zt1 = 9.4, y = -0.6, dihedral = -4.5 },
  htail = { xr = 0.3, zr0 = 6.4, zr1 = 13.1, xt = 6.0, zt0 = 13.4, zt1 = 16.2, y = 0.8 },
  vt = { x = 0, zr0 = 4, zr1 = 14, zt0 = 13.2, zt1 = 17.5, h = 6.2, cant = 0 },
  eng = { { x = 0.5, y = 0, z = 12.8, r = 0.5 }, { x = -0.5, y = 0, z = 12.8, r = 0.5 } },
  gear = { nose = { z = -10.8, len = 3.7 }, main = { x = 5.8, z = 1.0, len = 3.5 }, r = 0.95 },
  -- 12-01（照战雷的 F-6C：外侧挂副油箱 / 250-2 炸弹、内侧挂红外弹）：原来两对挂架都能挂 90-1 火箭巢——那是九十年代的火箭，
  --   歼-6 那时挂 57 毫米火箭（表里没有），去掉
  st = mirror({
    { name = "outer", pos = V(6.92, -2.25, 1.2), opts = { "tk800", "b250" } },   -- 翼刀下面那对挂架：副油箱 / 炸弹
    { name = "inner", pos = V(3.67, -1.45, -3.8), opts = { "pl2" } },            -- 内侧挂架：霹雳-2
  }),
  presets = { preset("aa", { outer = "tk800", inner = "pl2" }), preset("ag", { outer = "b250", inner = "pl2" }) } }
-- 歼-8II（用户 11-23：「你再把 j8 和 f16 f15 f14 都做进去」）：沈飞的双发高空高速截击机（1984 年首飞），机头雷达罩 + 两侧进气道、
--   60° 三角翼、全动平尾、单垂尾加一片机腹折叠腹鳍；原模型 Rhine_Lab_Muelsyse 的「Shenyang J-8II/B」（CC-BY，models/air/j8.glb）：
--   全长 21.59 米、翼展 9.34 米、全高 5.41 米；副翼、襟翼、全动平尾、方向舵、座舱盖、起落架都是原模型单独的节点；
--   机腹 23-3 型双管 23 毫米炮（200 发）；7 个挂点：翼下 4 个（霹雳-8 / 霹雳-12 / 火箭巢 / 炸弹）、机腹中线副油箱
D.j8 = { kind = "jet", cat = "jet", L = 60, W = 26, H = 15, gearH = 6.6, hp = 640, stall = 105, vMil = 320, vAB = 455, accel = 42, abAccel = 36,
  pitch = 36, roll = 160, yaw = 14, g = 7, flares = 24, gun = "gsh23", gunAmmo = 200, gunPos = V(0, -2.4, -6), ab = true,
  fus = { len = 58, w = 4.6, h = 4.4, y = 0 }, nose = 12, canopy = { z = -16.5, len = 6.0, w = 2.4, h = 1.8, y = 2.2 },
  intake = "box", intakeZ = -10, intakeW = 2.6, nacelle = { x = 1.9, w = 2.6, h = 3.2 },
  wing = { xr = 2.6, zr0 = -3, zr1 = 18, xt = 13.1, zt0 = 15.5, zt1 = 18.5, y = -0.6 },
  htail = { xr = 2.2, zr0 = 21, zr1 = 27, xt = 9.0, zt0 = 25.5, zt1 = 28, y = 0.2 },
  vt = { x = 0, zr0 = 12, zr1 = 26, zt0 = 23, zt1 = 28, h = 9.6, cant = 0 },
  eng = { { x = 1.25, y = -0.2, z = 30, r = 1.05 }, { x = -1.25, y = -0.2, z = 30, r = 1.05 } },
  gear = { nose = { z = -16, len = 5.6 }, main = { x = 5.2, z = 6, len = 5.4 }, r = 1.15 },
  -- 12-01 照战雷的歼-8B（就是歼-8II 的量产型）：外侧挂 90-1 火箭巢 / 800 升副油箱，中段挂霹雳-5B、阿斯派德、火箭巢、250-3，内侧只挂霹雳-5B，
  --   机腹中线副油箱或 6 枚 250-3（原来的霹雳-10 / 12 是二十多年以后的弹：霹雳-12 要到歼-8F 才挂）
  st = mirror({
    { name = "outer", pos = V(10.8, -1.4, 13), opts = { "fl90", "tk800" } },
    { name = "mid", pos = V(8.0, -1.6, 10), opts = { "pl5", "aspide", "fl90", "b2503" } },
    { name = "inner", pos = V(5.2, -1.8, 7.5), opts = { "pl5" } },
    { name = "ctr", pos = V(0, -2.9, 2), opts = { "tk800", "b2503" }, n = N({ b2503 = 6 }) },
  }),
  presets = { preset("aa", { mid = "aspide", inner = "pl5", ctr = "tk800" }), preset("ag", { outer = "fl90", mid = "b2503", inner = "pl5", ctr = "tk800" }),
    preset("strike", { mid = "b2503", inner = "pl5", ctr = "b2503" }) } }
-- 苏-15TM（北约「细嘴瓶-F」；12-01 用户发的 Sketchfab 模型「这个也做进去」：Tim Samedov 的「Sukhoi Su-15TM」，CC-BY，models/air/su15.glb）：
--   苏联国土防空军的双发截击机（1971 年服役）：机头雷达罩 + 两侧进气道、双三角翼、全动平尾、单垂尾；两台 R-13F-300（加力各 6600 公斤力）。
--   数据照战雷（wiki.warthunder.com/unit/su_15tm：VI 级、9.7；全长 21.5 米、翼展 9.4 米；11000 米高空 2232 km/h、爬升 180 m/s、盘旋一圈 30 秒、
--   空重 10.88 吨、内油 5.61 吨；过载限制约 9 G；没有热焰弹 / 箔条）：飞得快、爬得快、转得笨（翼载 450 公斤 / 平方米）。
--   武器照战雷：翼下一对 R-98MR / R-98MT（这架专用）、一对 R-60；机腹两个 UPK-23-250 炮舱（原模型自带，游戏里当固定机炮：两门 GSh-23L、各 250 发）；
--   R-98 的挂架也能换 250 公斤炸弹。飞行物理先借歼-8II 的（like：同是 R-13 一族的双发高空高速截击机，推力、尺寸、重量差不到一成）
D.su15 = { kind = "jet", cat = "jet", L = 61.7, W = 26.4, H = 13.1, gearH = 5.6, hp = 640, stall = 112, vMil = 315, vAB = 455, accel = 40, abAccel = 36,
  pitch = 32, roll = 150, yaw = 13, g = 7, flares = 0, gun = "gsh23l", gunAmmo = 500, gunPos = V(0, -3.1, 2.5), ab = true,
  gunPts = { V(-1.4, -3.1, 2.5), V(1.4, -3.1, 2.5) },   -- 12-19：机腹左右两个 UPK-23-250 炮舱，两门轮着出
  like = "j8",
  fus = { len = 55, w = 5.9, h = 5.5, y = 0 }, nose = 9, canopy = { z = -9.2, len = 5.0, w = 2.2, h = 1.3, y = 3.1 },
  intake = "box", intakeZ = -6, intakeW = 2.4, nacelle = { x = 1.9, w = 2.6, h = 3.2 },
  wing = { xr = 2.9, zr0 = -4.2, zr1 = 16.8, xt = 13.2, zt0 = 14.4, zt1 = 16.8, y = -1.3 },
  htail = { xr = 2.9, zr0 = 21.3, zr1 = 26.6, xt = 7.3, zt0 = 28.3, zt1 = 30, y = -1.9 },
  vt = { x = 0, zr0 = 14, zr1 = 28, zt0 = 26.3, zt1 = 30.9, h = 6.5, cant = 0 },
  eng = { { x = 1.52, y = -1.37, z = 26.7, r = 1.27 }, { x = -1.52, y = -1.37, z = 26.7, r = 1.27 } },
  gear = { nose = { z = -7.8, len = 4.6 }, main = { x = 6.3, z = 9.5, len = 4.4 }, r = 1.15 },
  st = mirror({
    -- own：挂在原模型自己的挂架下面，位置照模型量的——内侧挂架（|y| 1.55 米，长 2.6 米）原模型就挂着 R-98；外侧那对（3.08 米）挂 R-60
    { name = "inner", pos = V(4.34, -2.0, 3.6), opts = { "r98mr", "r98mt", "b250" }, own = true },
    { name = "outer", pos = V(8.62, -2.4, 11.6), opts = { "r60" }, own = true },
  }),
  presets = { preset("aa", { inner = "r98mr", outer = "r60" }), preset("ir", { inner = "r98mt", outer = "r60" }), preset("ag", { inner = "b250", outer = "r60" }) } }
-- 歼-50 11-22 删掉了（用户：j50 删掉）
D.h6k = { kind = "jet", cat = "jet", L = 97, W = 92, H = 29, gearH = 10.5, hp = 1150, stall = 85, vMil = 240, accel = 22, pitch = 16, roll = 50, yaw = 10, g = 3,
  flares = 60, bomber = true,
  fus = { len = 92, w = 8.6, h = 8.6, y = 0 }, nose = 12, canopy = { z = -36, len = 10, w = 6.0, h = 3.2, y = 4.0 },
  wing = { xr = 4.0, zr0 = -10, zr1 = 9, xt = 46, zt0 = 9, zt1 = 17, y = -1.5, dihedral = -3 },
  htail = { xr = 3.0, zr0 = 32, zr1 = 43, xt = 17, zt0 = 39, zt1 = 45, y = 1.5 },
  vt = { x = 0, zr0 = 26, zr1 = 45, zt0 = 40, zt1 = 47, h = 21, cant = 0 },
  pods = { { x = 6.4, y = -3.2, z = 0, len = 20, r = 2.7 } }, eng = { { x = 6.4, y = -3.2, z = 10.5, r = 1.8 }, { x = -6.4, y = -3.2, z = 10.5, r = 1.8 } },
  gear = { nose = { z = -32, len = 8.5 }, main = { x = 16, z = 6, len = 8.0, bogie = true }, r = 1.6 },
  bays = { main = { z0 = -6, z1 = 14, w = 6.4 } },
  st = mirror({
    { name = "bay", pos = V(0, -3.6, 4), bay = "main", opts = { "b250", "hn1" }, n = N({ b250 = 12, hn1 = 1 }) },   -- 弹舱：12 枚 250 公斤炸弹，或者一枚「惊雷-1」核导弹
    { name = "pylI", pos = V(13, -3.4, 1.5), opts = { "kd88", "b250" }, n = N({ b250 = 3 }) },
    { name = "pylM", pos = V(21, -3.2, 4.5), opts = { "kd88", "b250" }, n = N({ b250 = 3 }) },
    { name = "pylO", pos = V(29, -3.0, 7.5), opts = { "kd88", "b250" }, n = N({ b250 = 3 }) },
  }),
  presets = { preset("bomb", { bay = "b250", pylI = "b250", pylM = "b250", pylO = "b250" }), preset("kd88", { bay = "b250", pylI = "kd88", pylM = "kd88", pylO = "kd88" }),
    preset("nuke", { bay = "hn1", pylI = "kd88", pylM = "kd88", pylO = "kd88" }) } }
D.gj11 = { kind = "jet", cat = "jet", L = 28, W = 39, H = 6.0, gearH = 4.8, hp = 420, stall = 85, vMil = 280, accel = 36, pitch = 34, roll = 120, yaw = 10, g = 6,
  flares = 16, drone = true, stealth = true, flyingWing = true,
  fus = { len = 26, w = 6.0, h = 3.0, y = 0.4 }, nose = 6,
  wing = { xr = 2.0, zr0 = -13, zr1 = 9, xt = 19.5, zt0 = 6, zt1 = 9.5, y = 0, saw = true },
  eng = { { x = 0, y = 0.8, z = 12.5, r = 1.2, flat = true } },
  gear = { nose = { z = -6, len = 3.6 }, main = { x = 3.4, z = 2.0, len = 3.6 }, r = 0.8 },
  bays = { main = { z0 = -6, z1 = 3, w = 4.4 } },
  st = mirror({ { name = "bay", pos = V(1.2, -1.2, -1.5), bay = "main", opts = { "ls6", "lt2", "pl10" } } }),
  presets = { preset("ag", { bay = "ls6" }) } }
D.gj2 = { kind = "jet", cat = "jet", L = 31, W = 57, H = 11, gearH = 5.8, hp = 380, stall = 50, vMil = 130, accel = 20, pitch = 26, roll = 70, yaw = 12, g = 4,
  flares = 12, drone = true, prop = true,
  fus = { len = 30, w = 3.8, h = 3.8, y = 0 }, nose = 6, sat = true,
  wing = { xr = 2.0, zr0 = -2, zr1 = 3.8, xt = 28.5, zt0 = 0.5, zt1 = 3.0, y = 1.4 },
  vtail = { z0 = 9, z1 = 14.5, h = 6.5, span = 6, angle = 40, inverted = false },
  eng = { { x = 0, y = 0, z = 15.2, r = 0.6, prop = 3.4 } },
  gear = { nose = { z = -10, len = 3.8 }, main = { x = 3.0, z = 1.5, len = 4.4, fixed = true }, r = 0.9 },
  st = mirror({
    { name = "inner", pos = V(5.5, 0.4, 0.8), opts = { "akd10", "ls6", "tk800" }, n = N({ akd10 = 1 }) },
    { name = "mid", pos = V(9.5, 0.6, 0.8), opts = { "akd10", "ls6" } },
    { name = "outer", pos = V(13.5, 0.8, 0.8), opts = { "akd10", "ty90" } },
  }),
  presets = { preset("at", { inner = "ls6", mid = "akd10", outer = "akd10" }), preset("ag", { inner = "ls6", mid = "ls6", outer = "akd10" }) } }
D.a10c = { kind = "jet", cat = "jet", L = 46, W = 49, H = 12.5, gearH = 6.0, hp = 1100, stall = 70, vMil = 210, accel = 26, pitch = 34, roll = 110, yaw = 16, g = 6.5,
  flares = 60, gun = "gau8", gunAmmo = 1150, gunPos = V(0, -0.8, -24), straight = true,
  fus = { len = 44, w = 4.4, h = 4.8, y = 0 }, nose = 6, canopy = { z = -14, len = 5.5, w = 2.8, h = 2.6, y = 2.6 },
  wing = { xr = 2.4, zr0 = -4, zr1 = 3.5, xt = 24.5, zt0 = -2.0, zt1 = 3.0, y = -1.4 },
  htail = { xr = 2.0, zr0 = 16, zr1 = 21, xt = 9.5, zt0 = 16.8, zt1 = 21, y = 1.0 },
  vt = { x = 9.6, zr0 = 15, zr1 = 21.5, zt0 = 16.5, zt1 = 21.5, h = 9, y0 = -3.4, cant = 0, endplate = true },
  -- 发动机（用户：A-10 的发动机像个摆设）：TF34 涡扇——进气口里的风扇跟着油门转（fan：喷口往前多远是风扇，按原模型发动机舱量的），
  --   喷口后面有淡淡的热浪、油门大时喷口里暗橙（mild：涵道比高、排气温度低，比战斗机淡得多）
  pods = { { x = 3.4, y = 3.2, z = 9, len = 9, r = 1.9 } }, eng = { { x = 3.4, y = 3.2, z = 14, r = 1.4, fan = 9.6, mild = true }, { x = -3.4, y = 3.2, z = 14, r = 1.4, fan = 9.6, mild = true } },
  fanEng = true,
  gear = { nose = { z = -17, len = 4.5 }, main = { x = 8.5, z = -2.5, len = 4.5, pod = true }, r = 1.25 },
  -- 12-01 照战雷的 A-10C：翼尖双联挂架 AIM-9L / M（每边 2 枚；战雷里它没有 AIM-9X），外侧挂 Mk 82、GBU-12、九头蛇火箭巢，
  --   中段小牛（三联）、Mk 82 / GBU-12（三联）、Mk 84、联合直接攻击弹药、小直径炸弹（四联），内侧同中段（没有小牛）+ 600 加仑副油箱；
  --   没有 GBU-32。A-10A 见 VER.us_a10a
  st = mirror({
    { name = "tip", pos = V(22, -2.3, -0.2), opts = { "aim9m", "aim9l" }, n = N({ aim9l = 2, aim9m = 2 }) },
    { name = "outer", pos = V(17.5, -2.3, -0.4), opts = { "hydra", "mk82", "gbu12" } },
    { name = "mid", pos = V(13, -2.3, -0.6), opts = { "agm65", "gbu12", "mk82", "mk84", "gbu38", "gbu31", "gbu39", "hydra" }, n = N({ agm65 = 3, mk82 = 3, gbu12 = 3, gbu39 = 4 }) },
    { name = "inner", pos = V(8.6, -2.6, -0.8), opts = { "gbu12", "mk82", "mk84", "gbu31", "gbu38", "gbu39", "tk370" }, n = N({ mk82 = 3, gbu12 = 3, gbu39 = 4 }) },
  }),
  presets = { preset("cas", { tip = "aim9m", outer = "hydra", mid = "agm65", inner = "gbu12" }), preset("bomb", { tip = "aim9m", outer = "mk82", mid = "mk82", inner = "mk84" }),
    preset("jdam", { tip = "aim9m", outer = "gbu12", mid = "gbu38", inner = "gbu31" }) } }
D.f35 = { kind = "jet", cat = "jet", L = 44, W = 30, H = 12.3, gearH = 6.2, hp = 650, stall = 98, vMil = 340, vAB = 445, accel = 48, abAccel = 32,
  pitch = 48, roll = 210, yaw = 18, g = 9, flares = 30, gun = "gau22", gunAmmo = 180, gunPos = V(-2.4, 1.6, -6), ab = true, stealth = true,
  fus = { len = 42, w = 6.6, h = 5.0, y = 0 }, nose = 9, canopy = { z = -11.5, len = 8, w = 3.0, h = 2.4, y = 2.6 },
  intake = "dsi", intakeZ = -6, intakeW = 2.4,
  wing = { xr = 3.3, zr0 = -1, zr1 = 11.5, xt = 15, zt0 = 8.5, zt1 = 12, y = 0.3 },
  htail = { xr = 2.6, zr0 = 13.5, zr1 = 20.5, xt = 9.4, zt0 = 18, zt1 = 21, y = 0.2 },
  vt = { x = 3.1, zr0 = 10.5, zr1 = 18, zt0 = 15.5, zt1 = 19, h = 7.0, cant = 25 },
  eng = { { x = 0, y = 0, z = 22, r = 1.55 } },
  gear = { nose = { z = -11, len = 5.4 }, main = { x = 3.3, z = 4.0, len = 5.0 }, r = 1.1 },
  bays = { main = { z0 = -4, z1 = 6, w = 5.2, split = true } },
  -- 12-01（战雷里没有 F-35A，照真机 Block 3F 的弹药清单）：内弹舱 AIM-120C、GBU-31 / 32、GBU-12、小直径炸弹，翼下 AIM-120、炸弹，
  --   最外侧 AIM-9X；原来翼下的 AGM-88（F-35 没有接装哈姆）、GBU-38、副油箱（F-35A 不挂）去掉
  st = mirror({
    { name = "bayO", pos = V(2.4, -2.3, 1.0), bay = "main", opts = { "gbu31", "gbu32", "gbu12", "gbu39", "aim120" }, n = N({ gbu39 = 4 }) },
    { name = "bayI", pos = V(1.0, -1.9, 1.0), bay = "main", opts = { "aim120" } },
    { name = "wingI", pos = V(7.0, -1.2, 5.0), opts = { "aim120", "gbu31", "gbu32", "gbu12" } },
    { name = "wingO", pos = V(11.5, -1.0, 7.5), opts = { "aim9x", "aim120" } },
  }),
  presets = { preset("aa", { bayO = "aim120", bayI = "aim120" }), preset("ag", { bayO = "gbu31", bayI = "aim120" }),
    preset("sdb", { bayO = "gbu39", bayI = "aim120" }),
    preset("beast", { bayO = "gbu31", bayI = "aim120", wingI = "gbu12", wingO = "aim9x" }) } }
D.f22 = { kind = "jet", cat = "jet", L = 53, W = 38, H = 14, gearH = 6.6, hp = 700, stall = 100, vMil = 380, vAB = 480, accel = 56, abAccel = 34,
  pitch = 52, roll = 220, yaw = 20, g = 9, flares = 32, gun = "m61", gunAmmo = 480, gunPos = V(4.6, 1.6, -7), ab = true, stealth = true, tvc = true,
  fus = { len = 50, w = 7.0, h = 4.6, y = 0 }, nose = 10, canopy = { z = -14, len = 10, w = 3.1, h = 2.6, y = 2.4 },
  intake = "caret", intakeZ = -8, intakeW = 2.8,
  wing = { xr = 3.6, zr0 = -6, zr1 = 15, xt = 19, zt0 = 9.5, zt1 = 13.5, y = 0.2 },
  htail = { xr = 3.2, zr0 = 16, zr1 = 25, xt = 11, zt0 = 21.5, zt1 = 25.5, y = 0.2 },
  vt = { x = 4.4, zr0 = 11.5, zr1 = 21.5, zt0 = 19, zt1 = 23, h = 8.6, cant = 28 },
  eng = { { x = 2.3, y = 0, z = 26, r = 1.4, flat = true }, { x = -2.3, y = 0, z = 26, r = 1.4, flat = true } },
  gear = { nose = { z = -14, len = 5.4 }, main = { x = 3.6, z = 4.0, len = 5.2 }, r = 1.15 },
  bays = { main = { z0 = -4, z1 = 8, w = 5.2 }, sideR = { x = 4.5, z0 = -8, z1 = -3, w = 1.3 } },
  -- 12-01（战雷里没有 F-22A，照真机）：主弹舱 AIM-120C、GBU-32（1000 磅；2000 磅的 GBU-31 塞不进）、小直径炸弹，侧弹舱 AIM-9M
  --   （AIM-9X 是 2017 年以后的升级，科技树这一架是 2005 年服役的）
  st = mirror({
    { name = "bayM1", pos = V(0.9, -2.2, 2.0), bay = "main", opts = { "aim120", "gbu32", "gbu39" }, n = N({ gbu39 = 4 }) },
    { name = "bayM2", pos = V(2.0, -2.0, 2.0), bay = "main", opts = { "aim120" } },
    { name = "bayM3", pos = V(3.1, -1.8, 2.0), bay = "main", opts = { "aim120" } },
    { name = "bayS", pos = V(4.5, -1.5, -5.5), bay = "sideR", opts = { "aim9m" } },
  }),
  presets = { preset("aa", { bayM1 = "aim120", bayM2 = "aim120", bayM3 = "aim120", bayS = "aim9m" }),
    preset("ag", { bayM1 = "gbu32", bayM2 = "aim120", bayM3 = "aim120", bayS = "aim9m" }),
    preset("sdb", { bayM1 = "gbu39", bayM2 = "aim120", bayM3 = "aim120", bayS = "aim9m" }) } }
-- F-16C Block 50/52「战隼」（用户 11-23 加的 F-16、F-15、F-14）：单发轻型多用途战斗机，机腹进气道、边条翼、单垂尾、两片腹鳍、右侧杆；
--   原模型 rave.Ar4ik 的「F-16 Fighting Falcon | NATO | GameReady」（CC-BY，models/air/f16.glb）——自带整套座舱（平显、正前方控制板、
--   两块 4 英寸多功能显示器、弹射座椅、侧杆、油门），座舱里看到的就是原模型的座舱，屏幕上贴我们的实时画面；
--   全长 15.06 米、翼展 9.45 米、全高 4.88 米；M61A1 20 毫米炮 511 发（左边条里）；9 个挂点：翼尖、翼下 6 个、机腹中线
D.f16 = { kind = "jet", cat = "jet", L = 42, W = 27, H = 13.7, gearH = 4.8, hp = 600, stall = 92, vMil = 335, vAB = 455, accel = 50, abAccel = 38,
  pitch = 50, roll = 240, yaw = 20, g = 9, flares = 30, gun = "m61", gunAmmo = 510, gunPos = V(-2.0, 1.2, -6), ab = true,
  fus = { len = 40, w = 4.2, h = 4.0, y = 0 }, nose = 8, canopy = { z = -12.5, len = 7, w = 2.4, h = 2.2, y = 2.0 },
  intake = "box", intakeZ = -4, intakeW = 2.6,
  wing = { xr = 2.2, zr0 = -4, zr1 = 9, xt = 13.2, zt0 = 6.5, zt1 = 9.5, y = 0.2, lerx = true },
  htail = { xr = 2.0, zr0 = 13, zr1 = 19, xt = 7.8, zt0 = 17, zt1 = 19.5, y = -0.3 },
  vt = { x = 0, zr0 = 9, zr1 = 19, zt0 = 16, zt1 = 19.5, h = 8.0, cant = 0 },
  eng = { { x = 0, y = 0, z = 21.2, r = 1.3 } },
  gear = { nose = { z = -8.5, len = 4.6 }, main = { x = 3.3, z = 2.0, len = 4.4 }, r = 1.0 },
  -- 12-01 照战雷的 F-16C（战雷里是 F-16CM Block 50）：翼尖、外侧、中段 AIM-9L / M、AIM-120（战雷里它没有 AIM-9X），中段另有 AIM-7M、
  --   小牛（三联）、九头蛇、哈姆、Mk 82（三联）、Mk 84、GBU-12 / 38（双联）、GBU-31、小直径炸弹（四联），内侧 370 加仑副油箱、
  --   Mk 82（六联）和炸弹；机腹中线副油箱。F-16A、F-2A（借这个模型）见 VER.us_f16a / VER.jp_f2a
  st = mirror({
    { name = "tip", pos = V(13.3, 0.0, 7.5), opts = { "aim9m", "aim9l", "aim120" } },
    { name = "outer", pos = V(10.6, -0.8, 6.5), opts = { "aim9m", "aim9l", "aim120" } },
    { name = "mid", pos = V(7.8, -1.1, 4.5), opts = { "aim120", "aim9m", "aim9l", "aim7m", "agm65", "agm88", "hydra", "mk82", "mk84", "gbu12", "gbu38", "gbu31", "gbu39" },
      n = N({ agm65 = 3, mk82 = 3, gbu12 = 2, gbu38 = 2, gbu39 = 4 }) },
    { name = "inner", pos = V(5.2, -1.3, 3.0), opts = { "tk370", "mk82", "mk84", "gbu12", "gbu31", "gbu38", "agm65", "agm88" }, n = N({ mk82 = 6 }) },
    { name = "ctr", pos = V(0, -2.7, 0), opts = { "tk370" } },
  }),
  presets = { preset("aa", { tip = "aim120", outer = "aim9m", mid = "aim120", inner = "tk370" }),
    preset("cas", { tip = "aim9m", outer = "aim120", mid = "agm65", inner = "gbu12", ctr = "tk370" }),
    preset("sead", { tip = "aim120", outer = "aim9m", mid = "agm88", inner = "tk370" }),
    preset("strike", { tip = "aim9m", outer = "aim120", mid = "gbu31", inner = "tk370", ctr = "tk370" }) } }
-- F-15C「鹰」：双发重型制空战斗机；原模型 mgg8 的「F-15A Eagle — USAF 76-0020, Duxford」（CC0，models/air/f15.glb，没有座舱内饰——
--   座舱用零件按 F-15C 的座舱拼：左上雷达垂直态势显示器 VSD、右上雷达告警 TEWS、左下武器控制面板，其余是机械表）；
--   全长 19.43 米、翼展 13.05 米、全高 5.63 米；M61A1 20 毫米炮 940 发（右翼根）；机身四角四个半埋挂点（AIM-120）、两个翼下挂架（两侧导轨各一枚）
D.f15 = { kind = "jet", cat = "jet", L = 54, W = 36.5, H = 15.8, gearH = 6.4, hp = 760, stall = 96, vMil = 340, vAB = 470, accel = 50, abAccel = 40,
  pitch = 44, roll = 200, yaw = 18, g = 9, flares = 30, gun = "m61", gunAmmo = 940, gunPos = V(4.6, 1.4, -2), ab = true,
  fus = { len = 52, w = 7.0, h = 4.6, y = 0 }, nose = 10, canopy = { z = -15.5, len = 8.5, w = 2.8, h = 2.4, y = 2.6 },
  intake = "box", intakeZ = -8, intakeW = 3.0, nacelle = { x = 2.8, w = 3.4, h = 3.6 },
  wing = { xr = 3.6, zr0 = -5, zr1 = 13, xt = 18.3, zt0 = 8.5, zt1 = 12.5, y = 0.6 },
  htail = { xr = 3.6, zr0 = 18, zr1 = 26, xt = 12.1, zt0 = 23, zt1 = 26.5, y = 0.2 },
  vt = { x = 3.3, zr0 = 15, zr1 = 25, zt0 = 22.5, zt1 = 26, h = 8.4, cant = 0 },
  eng = { { x = 1.6, y = 0, z = 27, r = 1.35 }, { x = -1.6, y = 0, z = 27, r = 1.35 } },
  gear = { nose = { z = -14, len = 5.6 }, main = { x = 3.9, z = 4, len = 5.4 }, r = 1.25 },
  -- 12-01 照战雷的 F-15C MSIP II：翼下两侧导轨 AIM-9L / M、AIM-120（战雷里它没有 AIM-9X），机身四个半埋挂点 AIM-7M / AIM-120，
  --   翼下挂架和机腹中线 610 加仑副油箱、Mk 82（六联）、Mk 84、GBU-31 / 38，翼下另能挂小直径炸弹（四联）。
  --   F-15A / E、F-15J / J（M）（同一个模型）见 VER.us_f15a / us_f15e / jp_f15j / jp_f15jm
  st = mirror({
    { name = "railO", pos = V(10.6, -1.7, 4.5), opts = { "aim9m", "aim9l", "aim120" } },
    { name = "railI", pos = V(8.2, -1.7, 4.5), opts = { "aim120", "aim9m", "aim9l" } },
    { name = "pylon", pos = V(9.4, -2.6, 3.0), opts = { "tk370", "mk82", "mk84", "gbu31", "gbu38", "gbu39" }, n = N({ mk82 = 6, gbu39 = 4 }) },
    { name = "fusF", pos = V(3.9, -2.6, -5), opts = { "aim120", "aim7m" }, ej = true },   -- 机身半埋挂点：LAU-106 弹射挂架
    { name = "fusA", pos = V(3.9, -2.6, 9), opts = { "aim120", "aim7m" }, ej = true },
    { name = "ctr", pos = V(0, -3.2, 2), opts = { "tk370", "mk82", "mk84", "gbu31", "gbu38" }, n = N({ mk82 = 6 }) },
  }),
  presets = { preset("aa", { railO = "aim9m", railI = "aim120", fusF = "aim120", fusA = "aim120", ctr = "tk370" }),
    preset("beast", { railO = "aim9m", railI = "aim120", pylon = "tk370", fusF = "aim120", fusA = "aim120", ctr = "tk370" }),
    preset("strike", { railO = "aim9m", railI = "aim120", pylon = "gbu31", fusF = "aim7m", fusA = "aim7m", ctr = "tk370" }) } }
-- F-14A「雄猫」：格鲁曼的双发双座变后掠翼舰载截击机（前座飞行员、后座雷达截击官 RIO）；原模型 Novia556 的「F-14A Tomcat」
--   （CC-BY，models/air/f14.glb，在飞行沙盒里用零件拼的，没有座舱内饰——座舱用零件按 F-14A 拼：前座平显、垂直显示器 VDI、水平态势 HSD，
--   后座一块圆的战术信息显示器 TID）；全长 19.1 米、翼展 19.55 米（展开）、全高 4.88 米；M61A1 20 毫米炮 675 发（机头左下）；
--   挂点：两个翼套挂架（AIM-9 + AIM-54 / AIM-7）、机腹隧道 4 个（AIM-54 托架或炸弹）、两个进气道下（副油箱）
D.f14 = { kind = "jet", cat = "jet", L = 53.5, W = 54.7, H = 13.7, gearH = 6.0, hp = 820, stall = 86, vMil = 320, vAB = 450, accel = 42, abAccel = 34,
  pitch = 40, roll = 170, yaw = 16, g = 7.5, flares = 30, gun = "m61", gunAmmo = 675, gunPos = V(-2.2, 1.0, -14), ab = true, carrier = true,
  fus = { len = 51, w = 7.6, h = 4.4, y = 0 }, nose = 10, canopy = { z = -15, len = 9.5, w = 2.8, h = 2.3, y = 2.4 }, twoSeat = true,
  intake = "box", intakeZ = -8, intakeW = 3.0, nacelle = { x = 3.6, w = 3.4, h = 3.6 },
  wing = { xr = 6.0, zr0 = -8, zr1 = 12, xt = 27.3, zt0 = 9, zt1 = 12.5, y = 0.6 },
  htail = { xr = 4.0, zr0 = 17, zr1 = 26, xt = 14.0, zt0 = 23, zt1 = 26.5, y = 0.0 },
  vt = { x = 3.8, zr0 = 14, zr1 = 24, zt0 = 22, zt1 = 25.5, h = 8.4, cant = 5 },
  eng = { { x = 2.8, y = 0, z = 26.5, r = 1.35 }, { x = -2.8, y = 0, z = 26.5, r = 1.35 } },
  gear = { nose = { z = -15, len = 5.4 }, main = { x = 7.0, z = 3.5, len = 5.2 }, r = 1.2, hook = 22 },
  -- 12-01 照战雷的 F-14A（早期型）：翼套上面导轨 AIM-9L（原来的 AIM-9X 晚了三十年），翼套下面和机腹通道 AIM-54A、AIM-7F（F-14 从来不挂 AIM-120），
  --   机腹通道还能挂 Mk 82 / Mk 84（激光制导炸弹是九十年代 F-14B / D 加了蓝盾吊舱以后的事），进气道下副油箱
  st = mirror({
    { name = "gloveO", pos = V(6.6, -0.6, -1.0), opts = { "aim9l" } },
    { name = "gloveI", pos = V(5.6, -1.7, 0.5), opts = { "aim54", "aim7f" } },
    { name = "tunF", pos = V(1.6, -2.7, -6), opts = { "aim54", "aim7f", "mk82", "mk84" }, ej = true },   -- 机腹通道托架：LAU-93 / LAU-92 弹射
    { name = "tunA", pos = V(1.6, -2.7, 6), opts = { "aim54", "aim7f", "mk82", "mk84" }, ej = true },
    { name = "duct", pos = V(4.2, -3.4, 2), opts = { "tk370" } },
  }),
  presets = { preset("phoenix", { gloveO = "aim9l", gloveI = "aim54", tunF = "aim54", tunA = "aim54" }),
    preset("aa", { gloveO = "aim9l", gloveI = "aim54", tunF = "aim7f", tunA = "aim7f", duct = "tk370" }),
    preset("strike", { gloveO = "aim9l", gloveI = "aim7f", tunF = "mk82", tunA = "mk84", duct = "tk370" }) } }
D.mq9 = { kind = "jet", cat = "jet", L = 31, W = 56, H = 10.6, gearH = 5.4, hp = 360, stall = 48, vMil = 125, accel = 18, pitch = 24, roll = 65, yaw = 12, g = 3.5,
  flares = 0, drone = true, prop = true,
  fus = { len = 30, w = 3.4, h = 3.6, y = 0 }, nose = 5, sat = true,
  wing = { xr = 1.8, zr0 = -1.5, zr1 = 3.8, xt = 28, zt0 = 0.5, zt1 = 2.8, y = 0.8 },
  vtail = { z0 = 10, z1 = 14.5, h = 6, span = 6, angle = 45, inverted = true, ventral = true },
  eng = { { x = 0, y = 0, z = 15.2, r = 0.5, prop = 3.0 } },
  gear = { nose = { z = -10, len = 3.4 }, main = { x = 3.2, z = 1.0, len = 4.0 }, r = 0.8 },
  st = mirror({
    { name = "inner", pos = V(5.5, 0.0, 0.6), opts = { "gbu12", "gbu38", "agm114", "tk370" }, n = N({ agm114 = 2 }) },
    { name = "outer", pos = V(10.5, 0.2, 0.6), opts = { "agm114", "gbu12", "gbu38" }, n = N({ agm114 = 2 }) },
  }),
  presets = { preset("hk", { inner = "gbu12", outer = "agm114" }), preset("at", { inner = "agm114", outer = "agm114" }) } }
D.b2 = { kind = "jet", cat = "jet", L = 59, W = 147, H = 14.5, gearH = 9.0, hp = 1400, stall = 85, vMil = 250, accel = 22, pitch = 14, roll = 40, yaw = 6, g = 2.5,
  flares = 0, bomber = true, stealth = true, flyingWing = true,
  fus = { len = 50, w = 22, h = 6.5, y = 1.0 }, nose = 10, canopy = { z = -18, len = 6, w = 6, h = 1.8, y = 3.9 },
  wing = { xr = 6.0, zr0 = -27, zr1 = 23, xt = 73.5, zt0 = 18, zt1 = 22.5, y = 0, saw = true },
  eng = { { x = 6.0, y = 2.2, z = 16, r = 1.4, flat = true }, { x = -6.0, y = 2.2, z = 16, r = 1.4, flat = true }, { x = 10.5, y = 1.8, z = 18, r = 1.4, flat = true },
    { x = -10.5, y = 1.8, z = 18, r = 1.4, flat = true } },
  gear = { nose = { z = -12, len = 6.5 }, main = { x = 13, z = 4, len = 6.4, bogie = true }, r = 1.6 },
  bays = { main = { z0 = -6, z1 = 8, w = 7.0, twin = 4.6 } },
  st = mirror({ { name = "bay", pos = V(4.6, -2.2, 1.0), bay = "main", opts = { "gbu31", "mk82" }, n = N({ gbu31 = 8, mk82 = 16 }) } }),
  presets = { preset("jdam", { bay = "gbu31" }), preset("mk82", { bay = "mk82" }) } }

-- F-117A「夜鹰」（用户 12-19：「你把f117下载个很逼真的模型坐进去吧」「以及对应动画和武器」）：洛克希德的第一种隐身攻击机，1983 年形成战斗力——
--   多面体机身（那时候的计算机只算得动平面的雷达反射）、67.5° 后掠的升力体机翼、外倾的 V 形尾翼、进气口盖着格栅、两条扁的「鸭嘴」排气口
--   （尾气掺冷空气、下唇往后上方翘，从下面和后面看不见），整机贴吸波材料、座舱玻璃镀金膜。
--   原模型 xFORTUNAx 的「F-117A Nighthawk - Game-Ready Jet」（CC-BY，models/air/f117.glb，tools/models/sf_air.py）：真实尺寸，
--   全长 20.07 米、翼展 13.04 米、放着起落架高 3.84 米（真机 20.09 / 13.21 / 3.78）；下面的位置按原模型量：
--   机体坐标 = 模型坐标的高度减 gearH（X = 原模型 x × 2.8，Y =（原模型 y + 1.62）× 2.8 − 6.0，Z =（原模型 z + 0.285）× 2.8）
--   · 两台不加力的 F404-GE-F1D2（各 48 千牛）：没有加力（ab）、没有炮、没有雷达（Radars.lua 不登记）、没有雷达告警（rwr = false：
--     真机靠隐身、夜色和航线，被雷达照了、导弹来了座舱里都不响）、没有干扰弹（flares = 0）、没有襟翼 / 减速板（FlightModel 的 sb、flapCL = 0），
--     落地靠减速伞（chute：主轮着地、收到慢车自己放，Fly.lua）
--   · 红外（irK）：排气掺冷、被下唇挡着——红外导引头看它的距离打五折（战雷的 F-117 红外特征 × 0.5）；eng 的 cold：喷口不发红、没有热浪
--   · 光电（eoPos）：机头下面右边的下视红外转塔（DLIR，前轮舱右边）——P 键的光电画面、激光照射都从这儿出去；
--     真机还有风挡前面的前视红外（FLIR），目标从机头下面过去以后画面自动换到下视的，这里并成一个
--   · 弹舱：机腹两个并排的弹舱各挂一枚 2000 磅级的弹（一共两枚、2268 公斤）；舱门铰链在机身中线，往下开到竖直。
--     真机是按了投弹许可、计算机到投放点才开门，弹一离舱门就关（门开着雷达上就是一架普通战斗机）——bayLate：吊舱锁着目标、
--     开着轰炸瞄准的时候门不提前开，按了投放 / 自动投弹到点前 0.9 秒才开（Fly.lua）
--   · 挂载照真机：GBU-27（主要的，专门给它做的钻地弹）、GBU-10、GBU-12（1991 年打油沟、输油管用过二十几枚）、Mk 84（用过一次）、
--     GBU-31 联合直接攻击弹药（2006 年以后）
D.f117 = { kind = "jet", cat = "jet", L = 56.2, W = 36.5, H = 10.7, gearH = 6.0, hp = 750, stall = 110, vMil = 320, accel = 24, pitch = 30, roll = 110, yaw = 10, g = 6,
  flares = 0, stealth = true, rwr = false, irK = 0.5, bayLate = true, chute = { z = 16.5, y = 1.6, r = 7.7, len = 34 }, fuel = 1000,
  eoPos = V(0.84, -2.15, -18.7),
  fus = { len = 47, w = 9.0, h = 4.6, y = 0 }, nose = 10, canopy = { z = -12.7, len = 10, w = 4.8, h = 2.3, y = 1.8 },
  wing = { xr = 2.5, zr0 = -19.3, zr1 = 9.5, xt = 18.2, zt0 = 14.6, zt1 = 17.0, y = -1.4 },
  vtail = { z0 = 9.5, z1 = 16, h = 6.5, angle = 50 },
  eng = { { x = 2.58, y = -0.96, z = 16.5, r = 0.45, flat = true, cold = true }, { x = -2.58, y = -0.96, z = 16.5, r = 0.45, flat = true, cold = true } },
  gear = { nose = { z = -15.0, len = 4.5 }, main = { x = 5.4, z = 2.9, len = 4.5 }, r = 1.03 },
  bays = { main = { z0 = -7.3, z1 = 5.5, w = 5.0, twin = 1.25 } },
  st = mirror({ { name = "bay", pos = V(1.23, -0.39, -0.88), bay = "main", opts = { "gbu27", "gbu10", "gbu12", "gbu31", "mk84" } } }),
  presets = { preset("gbu27", { bay = "gbu27" }), preset("gbu10", { bay = "gbu10" }), preset("gbu12", { bay = "gbu12" }),
    preset("jdam", { bay = "gbu31" }), preset("bomb", { bay = "mk84" }) } }

---------------------------------------------------------------- 俄罗斯：米格-29、T-50、苏-57（用户 11-26：给了 bohmerang 的三个模型「原封不动导入」、「参数要跟现实中一样」）
--   原模型三个都放着起落架（另有一套收起时关着的舱门 GearUp），机身尺寸照原模型量的（tools/models/sf_air.py）；性能数值和别的飞机同一个比例尺：
--   推重比 → accel / abAccel，低空最大速度 → vMil / vAB（×2.25 是真速度），最大滚转率、过载、失速照公开资料
-- 苏-57（量产型，2020 年起交付）：长 20.1 米、翼展 14.1 米、高 4.6 米、翼面积 78.8 平方米；空重 18 吨、正常起飞 25 吨、最大 35 吨；
--   两台 AL-41F1（117 发动机）：军推 88.3 千牛、加力 142.2 千牛（正常起飞重量下推重比约 1.16），三元推力矢量（每个喷口 ±15°，左右喷口的偏转面斜着装：俯仰、偏航、滚转都管）；
--   最大速度 2 马赫（高空约 2135 公里 / 时）、不开加力超音速巡航约 1.3 马赫，升限 2 万米，过载 +9；GSh-30-1（9A1-4071K）30 毫米炮 150 发（右边前缘根部）；
--   两个前后排的主弹舱（各 2 枚 K-77M）、两个三角形侧弹舱（各 1 枚 R-74M2），翼下 6 个外挂点；雷达 N036（见 Radars.lua），光电 101KS-V
D.su57 = { kind = "jet", cat = "jet", L = 56, W = 39.5, H = 12.9, gearH = 6.9, hp = 760, stall = 92, vMil = 375, vAB = 475, accel = 54, abAccel = 40,
  pitch = 52, roll = 230, yaw = 26, g = 9, aoaMax = 28, flares = 64, gun = "gsh30", gunAmmo = 150, gunPos = V(2.8, 0.4, -11.2), ab = true, stealth = true, tvc = true,
  fus = { len = 53, w = 6.6, h = 4.4, y = 0 }, nose = 10, canopy = { z = -17.4, len = 6.7, w = 3.0, h = 2.4, y = 2.4 },
  intake = "box", intakeZ = -6, intakeW = 2.6,
  wing = { xr = 4.2, zr0 = -5.6, zr1 = 20.2, xt = 20.4, zt0 = 12.0, zt1 = 15.7, y = 0.2, lerx = true },
  htail = { xr = 5.9, zr0 = 15.5, zr1 = 25.4, xt = 14.5, zt0 = 22.5, zt1 = 25.4, y = 0.2 },
  vt = { x = 6.6, zr0 = 13, zr1 = 21.5, zt0 = 17.5, zt1 = 21.5, h = 6.4, cant = 26, allMove = true },
  eng = { { x = 4.1, y = 0.5, z = 24.3, r = 1.5 }, { x = -4.1, y = 0.5, z = 24.3, r = 1.5 } },
  gear = { nose = { z = -9.9, len = 5.5 }, main = { x = 7.3, z = 7.6, len = 5.5 }, r = 1.4 },
  -- 弹舱：两个主弹舱在两台发动机中间的龙骨下面前后排（各长约 4.4 米），侧弹舱在进气道外侧的翼根整流罩里
  bays = { main = { z0 = -5.0, z1 = 19.6, w = 2.8 }, sideR = { x = 5.6, z0 = -1.2, z1 = 4.6, w = 1.0 } },
  st = mirror({
    { name = "bayF", pos = V(1.0, -2.3, 1.1), bay = "main", opts = { "k77m" } },
    { name = "bayR", pos = V(1.0, -2.3, 13.4), bay = "main", opts = { "k77m" } },
    { name = "bayS", pos = V(5.6, -0.7, 1.7), bay = "sideR", opts = { "r74" } },
    { name = "wing", pos = V(11.2, -0.6, 7.0), opts = { "k77m", "r74" } },
  }),
  presets = { preset("aa", { bayF = "k77m", bayR = "k77m", bayS = "r74" }), preset("beast", { bayF = "k77m", bayR = "k77m", bayS = "r74", wing = "k77m" }) } }
-- T-50（苏-57 的原型机，2010 年首飞；用户给的「Su-57 Felon (P)」是 054 号，即 T-50-4，2012 年）：机体、发动机同量产型（AL-41F1），
--   雷达是试验阶段的 N036（见 Radars.lua 的 n036t）；机头多一根长空速管
do
  local function cp(t)
    if type(t) ~= "table" or getmetatable(t) ~= nil then return t end
    local o = {}
    for k, v in pairs(t) do o[k] = cp(v) end
    return o
  end
  D.t50 = cp(D.su57)
  D.t50.hp = 740
  -- 12-01（战雷里没有 T-50，照真机）：原型机试射的是 R-77 / R-73——K-77M、R-74M2 是 2020 年以后给量产型的弹
  for _, s in ipairs(D.t50.st) do
    s.opts = (s.bay == "sideR" or s.bay == "sideL") and { "r73" } or ((s.name == "wing") and { "r77", "r73" } or { "r77" })
  end
  D.t50.presets = { preset("aa", { bayF = "r77", bayR = "r77", bayS = "r73" }), preset("beast", { bayF = "r77", bayR = "r77", bayS = "r73", wing = "r77" }) }
end
-- 米格-29（9.12，1983 年服役）：长 17.32 米（含空速管）、翼展 11.36 米、高 4.73 米、翼面积 38 平方米；空重 11 吨、正常起飞 15.3 吨、最大 18 吨；
--   两台 RD-33：军推 49.4 千牛、加力 81.4 千牛（正常起飞重量下推重比约 1.08）；最大速度 2.25 马赫（高空约 2400 公里 / 时）、海平面约 1500 公里 / 时，
--   升限 1.8 万米、爬升率约 330 米 / 秒，过载 +9（超音速 +7）；GSh-30-1 30 毫米炮 150 发（左边边条根部）；翼下 6 个挂点：内侧 R-27R、中间和外侧 R-73（或 R-60M）；
--   雷达 N019（见 Radars.lua）、光电 KOLS（激光测距 + 红外搜索跟踪）、头盔瞄准具「窄缝」（R-73 离轴发射）
D.mig29 = { kind = "jet", cat = "jet", L = 48.5, W = 31.8, H = 13.2, gearH = 6.3, hp = 640, stall = 95, vMil = 330, vAB = 480, accel = 46, abAccel = 40,
  pitch = 46, roll = 210, yaw = 18, g = 9, aoaMax = 26, flares = 60, gun = "gsh30", gunAmmo = 150, gunPos = V(-2.8, 0.1, -2.8), ab = true,
  fus = { len = 46, w = 5.4, h = 4.0, y = 0 }, nose = 9, canopy = { z = -9.6, len = 6.5, w = 2.3, h = 1.6, y = 2.0 },
  intake = "box", intakeZ = -1, intakeW = 2.4, nacelle = { x = 2.5, w = 2.8, h = 2.8 },
  wing = { xr = 4.8, zr0 = -3.0, zr1 = 12.9, xt = 15.6, zt0 = 11.0, zt1 = 13.5, y = -0.6, lerx = true },
  htail = { xr = 4.8, zr0 = 14.7, zr1 = 23.9, xt = 10.8, zt0 = 21.0, zt1 = 23.9, y = -1.7 },
  vt = { x = 5.0, zr0 = 13.5, zr1 = 20.7, zt0 = 18.5, zt1 = 21.2, h = 6.0, cant = 6 },
  eng = { { x = 2.4, y = -2.7, z = 19.6, r = 1.26 }, { x = -2.4, y = -2.7, z = 19.6, r = 1.26 } },
  gear = { nose = { z = -4.2, len = 5.0 }, main = { x = 4.5, z = 5.9, len = 5.0 }, r = 1.0 },
  st = mirror({
    -- own：挂在原模型自己的发射导轨 / 挂架下面（模型里有 APU-470 / APU-73 导轨、外侧挂架），不另画挂架；位置照模型量的（内侧导轨 |y| 2.37 米、
    --   中间 3.10 米、外侧挂架 3.76 米，前后在导轨中间）
    -- 12-01 照战雷的米格-29（9.12）：六个挂点都挂 R-60M（战雷里 9.12 没有 R-73，那是米格-29G / 9.13 的），内侧另挂 R-27R / ER、
    --   中段、内侧挂 S-8 火箭巢、FAB-500。米格-29G（同一个模型）见 VER.de_mig29g
    { name = "inner", pos = V(6.62, -2.0, 5.6), opts = { "r27r", "r27er", "r60", "fab500", "s8" }, own = true },
    { name = "mid", pos = V(8.68, -2.0, 7.48), opts = { "r60", "fab500", "s8" }, own = true },
    { name = "outer", pos = V(10.53, -1.9, 8.53), opts = { "r60" }, own = true },
  }),
  presets = { preset("aa", { inner = "r27er", mid = "r60", outer = "r60" }), preset("wvr", { inner = "r60", mid = "r60", outer = "r60" }),
    preset("ag", { inner = "fab500", mid = "s8", outer = "r60" }) } }

-- 苏-35S（2014 年服役；用户 11-26 给的 bohmerang「Sukhoi Su-35 - Fighter Jet - Free」，原来借歼-11 的模型和性能）：长 21.9 米、翼展 15.3 米（带翼尖吊舱）、高 5.9 米、
--   翼面积 62 平方米；空重 19 吨、正常起飞 25.3 吨、最大 34.5 吨；两台 AL-41F1S（117S）：军推 86.3 千牛、加力 142 千牛（推重比约 1.15），推力矢量 ±15°（两个喷口的偏转面斜着装）；
--   最大速度 2.25 马赫（高空约 2400 公里 / 时）、海平面约 1400 公里 / 时，升限 1.8 万米，过载 +9；GSh-30-1 150 发；12 个挂点（翼尖是「希比内」电子战吊舱）；
--   雷达 N035（见 Radars.lua）、光电 OLS-35
D.su35 = { kind = "jet", cat = "jet", L = 61.3, W = 42.8, H = 16.5, gearH = 7.6, hp = 780, stall = 92, vMil = 345, vAB = 480, accel = 52, abAccel = 40,
  pitch = 50, roll = 220, yaw = 24, g = 9, aoaMax = 28, flares = 64, gun = "gsh30", gunAmmo = 150, gunPos = V(2.6, 0.6, -9), ab = true, tvc = true,
  fus = { len = 58, w = 5.0, h = 4.4, y = 0 }, nose = 11, canopy = { z = -16.6, len = 8.3, w = 2.3, h = 2.0, y = 2.0 },
  intake = "box", intakeZ = -4, intakeW = 3.0, nacelle = { x = 3.3, w = 3.4, h = 3.4 },
  wing = { xr = 4.0, zr0 = -8, zr1 = 13, xt = 20.3, zt0 = 9, zt1 = 14, y = 0.0, lerx = true },
  htail = { xr = 5.1, zr0 = 15.6, zr1 = 25.6, xt = 13.6, zt0 = 22.5, zt1 = 25.6, y = 0.1 },
  vt = { x = 6.0, zr0 = 13, zr1 = 20.7, zt0 = 17.3, zt1 = 20.7, h = 9.4, cant = 0 },
  eng = { { x = 3.3, y = 0.3, z = 23.6, r = 1.6 }, { x = -3.3, y = 0.3, z = 23.6, r = 1.6 } },
  gear = { nose = { z = -7.8, len = 7.3 }, main = { x = 6.1, z = 8.2, len = 7.3 }, r = 1.3 },
  st = mirror({
    -- 机翼下三个挂架是原模型自己的（own，|y| 3.50 / 4.63 / 6.29 米、前后在挂架中间）；翼尖是「希比内」电子战吊舱（模型自带），不挂弹
    -- 12-01（战雷里没有苏-35S，照真机）：R-74M2 是 2020 年以后苏-57 弹舱用的，2014 年的苏-35S 挂 R-73；炸弹换成俄式的 FAB-500（原来挂的是中国的 250-2）
    { name = "outer", pos = V(17.6, -1.0, 12.3), opts = { "r73" }, own = true },
    { name = "mid", pos = V(12.96, -1.2, 8.7), opts = { "r77", "r27er", "r73", "kh29", "fab500" }, own = true },
    { name = "inner", pos = V(9.8, -1.2, 7.28), opts = { "r77", "r27er", "kh29", "fab500" }, own = true },
    { name = "duct", pos = V(2.6, -3.0, 2.0), opts = { "r77", "r27er" }, ej = true },
    { name = "ctr", pos = V(0, -2.6, -3.0), opts = { "r77", "fab500" }, ej = true },
  }),
  presets = { preset("aa", { outer = "r73", mid = "r27er", inner = "r77", duct = "r77", ctr = "r77" }), preset("ag", { outer = "r73", mid = "kh29", inner = "kh29", duct = "r77", ctr = "fab500" }),
    preset("strike", { outer = "r73", mid = "fab500", inner = "fab500", duct = "r77", ctr = "fab500" }) } }
-- 苏-25（1981 年服役，「白嘴鸦」）：用户 11-26 给的 Immersive3A「[PBR] Sukhoi Su-25」（CC-BY）：长 15.53 米、翼展 14.36 米、高 4.8 米、翼面积 30.1 平方米；
--   空重 9.8 吨、正常起飞 14.6 吨、最大 17.6 吨；两台 R-95Sh 涡喷（各 40.2 千牛，不带加力；推重比约 0.56）；最大速度约 950 公里 / 时（0.82 马赫），
--   升限 7000 米（空载 1 万米），过载 +6.5；座舱钛合金装甲浴盆；GSh-30-2 双管 30 毫米炮 250 发；翼下 10 个挂点（S-8 火箭、炸弹、Kh-25 / Kh-29、外侧 R-60M 自卫）；
--   没有雷达（机头是「枫叶」激光测距 / 指示器）；翼尖吊舱后面是开花式减速板；箔条 / 热焰弹 256 发（UV-26）
D.su25 = { kind = "jet", cat = "jet", L = 43.5, W = 40.2, H = 13.4, gearH = 5.5, hp = 1000, stall = 90, vMil = 320, accel = 36, pitch = 34, roll = 140, yaw = 16, g = 6.5,
  flares = 256, gun = "gsh302", gunAmmo = 250, gunPos = V(-1.1, -2.7, -12.6),
  fus = { len = 40, w = 4.6, h = 4.4, y = 0 }, nose = 8, canopy = { z = -10.7, len = 4.4, w = 2.6, h = 1.8, y = 2.4 },
  intake = "box", intakeZ = -2, intakeW = 2.2,
  wing = { xr = 2.8, zr0 = -3.0, zr1 = 6.6, xt = 20.3, zt0 = 3.6, zt1 = 6.6, y = 0 },
  htail = { xr = 0.8, zr0 = 13.4, zr1 = 18.4, xt = 6.7, zt0 = 16.0, zt1 = 18.4, y = 0.4 },
  vt = { x = 0, zr0 = 9.7, zr1 = 18.0, zt0 = 15.5, zt1 = 18.0, h = 7.4, cant = 0 },
  eng = { { x = 2.35, y = 0.4, z = 7.3, r = 0.9 }, { x = -2.35, y = 0.4, z = 7.3, r = 0.9 } },
  gear = { nose = { z = -8.4, len = 2.0 }, main = { x = 3.5, z = 1.4, len = 2.2 }, r = 1.1 },
  -- 12-01 照战雷的苏-25：最外侧 R-60M，Kh-29L 只挂最内侧那一对，其余四对挂 S-8 火箭巢、FAB-500（原来挂的是中国的 250-2）
  st = mirror({
    { name = "p1", pos = V(5.7, -0.8, -0.1), opts = { "kh29", "fab500", "s8" }, own = true },
    { name = "p2", pos = V(8.0, -0.8, 0.6), opts = { "fab500", "s8" }, own = true },
    { name = "p3", pos = V(10.2, -0.8, 1.1), opts = { "s8", "fab500" }, own = true },
    { name = "p4", pos = V(12.4, -0.8, 1.9), opts = { "s8", "fab500" }, own = true },
    { name = "p5", pos = V(14.4, -0.8, 3.1), opts = { "r60" }, own = true },
  }),
  presets = { preset("cas", { p1 = "kh29", p2 = "fab500", p3 = "s8", p4 = "s8", p5 = "r60" }), preset("bomb", { p1 = "fab500", p2 = "fab500", p3 = "fab500", p4 = "fab500", p5 = "r60" }) } }

-- 苏-27S（1985 年服役）：歼-11 就是照苏-27SK 造的，性能照抄歼-11（两台 AL-31F：军推 76.2 千牛、加力 122.6 千牛；正常起飞 23 吨；2.35 马赫；+9 g），
--   挂俄式的弹（R-73 / R-27R / R-27ER）、N001「剑」雷达；原模型借苏-35S 的（like：俄罗斯涂装和机徽；用户 11-26「为什么俄罗斯的飞机上会有中国的图标」——
--   原来借歼-11 的模型）。苏-35S 的模型喷口能偏，苏-27 没有推力矢量：AirModels 按 tvc 不偏（调节片照旧开合）
D.su27 = hv(D.j11, { like = "su35", flares = 96,
  -- 12-01 照战雷的苏-27：翼尖、外侧 R-73，中段 R-73 / R-27R / ER、S-8 火箭巢、FAB-500，内侧、进气道下 R-27R / ER（内侧还能挂 FAB-500），
  --   机腹中线只挂炸弹（原来挂的是中国的 250-2）。苏-27SM 见 VER.ru_su27sm
  st = mirror({
    { name = "tip", pos = V(19.3, -0.2, 11.5), opts = { "r73" } },
    { name = "outer", pos = V(17.6, -1.0, 12.3), opts = { "r73" }, own = true },
    { name = "mid", pos = V(12.96, -1.2, 8.7), opts = { "r27r", "r27er", "r73", "fab500", "s8" }, own = true },
    { name = "inner", pos = V(9.8, -1.2, 7.28), opts = { "r27er", "r27r", "fab500" }, own = true },
    { name = "duct", pos = V(2.6, -3.0, 2.0), opts = { "r27r", "r27er" }, ej = true },
    { name = "ctr", pos = V(0, -2.6, -3.0), opts = { "fab500" }, ej = true },
  }),
  presets = { preset("aa", { tip = "r73", outer = "r73", mid = "r27er", inner = "r27er", duct = "r27r" }),
    preset("strike", { tip = "r73", outer = "r73", mid = "fab500", inner = "fab500", duct = "r27r", ctr = "fab500" }),
    preset("rkt", { tip = "r73", outer = "r73", mid = "s8", inner = "r27er", duct = "r27r" }) } })

---------------------------------------------------------------- 同一型号的不同版本（科技树的键）

-- 12-01（用户「包括部分飞机的挂载导弹是否超时代了 我需要完全按照战雷的规则来」）：科技树里开同一个型号的几个版本（F-16A 借 F-16C 的型号、
--   苏-30SM 借歼-16、米格-29G 开俄系的米格-29……）原来挂载一模一样——F-16A 挂 AIM-120 / AIM-9X、歼-10A 挂霹雳-15、米格-29G 挂 R-60M。
--   现在每一版照战雷那一版能挂什么（wiki.warthunder.com/unit/<型号> 的「List of available weapons」，2.61 版；表里没有的弹不挂，
--   名字不一样、同一类同一代的弹用表里有的那种，注释里写了）：
--   VER[科技树的键] = { base = 型号, opts = { [挂点名] = { 能挂的…… } }, n = { [挂点名] = { [弹] = 几枚 } }, presets = { 预设…… } }
--   · 挂点（位置、个数、顺序）不动——原模型的挂架位置（ImportedAir 的 pyl）、存档里的挂载都按挂点的序号对上；opts 里没写的挂点这一版不挂东西
--   · n：这一版才挂的弹在多联挂架上挂几枚，并进型号的挂点表（同一个挂点、同一种弹各版本一样多：服务器补弹、飞行物理都按型号的挂点数）
--   · AirDefs.get(型号, 科技树的键) 取这一版；没写 VER 的键（F-16C、歼-10C……型号本身那一版）取型号自己的挂点表
--   · 服务器出生时（Air.lua newAircraft）AirDefs.cleanLoad(型号) 按这一型所有版本的并集（stAny）放行；存挂载时按这一版严格查（Tech.lua cleanTreeLoad）
local VER = {}
AirDefs.VER = VER
-- F-16A（Block 10，1978）：战雷里只有 AIM-9J / L 红外弹（AIM-120、AIM-9X 都是十几年以后的），中段小牛三联、FFAR 火箭巢、Mk 82 三联、Mk 84，
--   内侧 370 加仑副油箱、Mk 82 六联、Mk 84，机腹 300 加仑副油箱（表里是 370 加仑那一种）或一枚 Mk 82
VER.us_f16a = { base = "f16",
  opts = { tip = { "aim9l" }, outer = { "aim9l" }, mid = { "aim9l", "agm65", "ffar", "mk82", "mk84" }, inner = { "tk370", "mk82", "mk84" }, ctr = { "tk370", "mk82" } },
  presets = { preset("aa", { tip = "aim9l", outer = "aim9l", mid = "aim9l", inner = "tk370", ctr = "tk370" }),
    preset("cas", { tip = "aim9l", outer = "aim9l", mid = "agm65", inner = "mk82", ctr = "tk370" }),
    preset("rkt", { tip = "aim9l", outer = "aim9l", mid = "ffar", inner = "tk370", ctr = "tk370" }),
    preset("strike", { tip = "aim9l", outer = "aim9l", mid = "mk84", inner = "mk84", ctr = "tk370" }) } }
-- F-2A（借 F-16 的模型）：翼尖、外侧 AIM-9L / M（战雷里还有 AAM-3，表里没有），中段、内侧 AIM-7M（AAM-4 没有）、Mk 84、联合直接攻击弹药，
--   中段另有 FFAR 火箭巢、Mk 82 三联；内侧 600 加仑、机腹 300 加仑副油箱（表里是 370 加仑那一种）
VER.jp_f2a = { base = "f16",
  opts = { tip = { "aim9m", "aim9l" }, outer = { "aim9m", "aim9l" }, mid = { "aim7m", "ffar", "mk82", "mk84", "gbu38", "gbu31" },
    inner = { "aim7m", "mk84", "gbu31", "gbu38", "tk370" }, ctr = { "tk370" } },
  presets = { preset("aa", { tip = "aim9m", outer = "aim9l", mid = "aim7m", inner = "aim7m", ctr = "tk370" }),
    preset("strike", { tip = "aim9m", outer = "aim9m", mid = "mk82", inner = "mk84", ctr = "tk370" }),
    preset("jdam", { tip = "aim9m", outer = "aim9m", mid = "gbu38", inner = "gbu31", ctr = "tk370" }) } }
-- F-15A（1976）：导轨 AIM-9L / M，机身四个半埋挂点 AIM-7M（没有 AIM-120），翼下挂架、机腹中线 610 加仑副油箱、Mk 82 六联、Mk 84
VER.us_f15a = { base = "f15",
  opts = { railO = { "aim9l", "aim9m" }, railI = { "aim9l", "aim9m" }, pylon = { "tk370", "mk82", "mk84" }, fusF = { "aim7m" }, fusA = { "aim7m" },
    ctr = { "tk370", "mk82" } },
  presets = { preset("aa", { railO = "aim9l", railI = "aim9l", fusF = "aim7m", fusA = "aim7m", ctr = "tk370" }),
    preset("strike", { railO = "aim9l", railI = "aim9l", pylon = "mk82", fusF = "aim7m", fusA = "aim7m", ctr = "tk370" }) } }
-- F-15E：导轨 AIM-9M、AIM-120；翼下挂架小牛三联、GBU-12、联合直接攻击弹药、小直径炸弹四联、Mk 82 / 84、副油箱；
--   保形油箱上的挂点（这个模型是 F-15C，没有保形油箱：借机身的四个半埋挂点）AIM-7M / AIM-120、Mk 82 三联、GBU-12 双联、GBU-38 三联；
--   机腹中线副油箱、Mk 84、GBU-31、小直径炸弹四联
VER.us_f15e = { base = "f15",
  opts = { railO = { "aim9m", "aim120" }, railI = { "aim120", "aim9m" }, pylon = { "tk370", "agm65", "gbu12", "gbu31", "gbu38", "gbu39", "mk82", "mk84" },
    fusF = { "aim120", "aim7m", "gbu12", "gbu38", "mk82" }, fusA = { "aim120", "aim7m", "gbu12", "gbu38", "mk82" }, ctr = { "tk370", "mk84", "gbu31", "gbu39" } },
  n = { pylon = { agm65 = 3 }, fusF = { mk82 = 3, gbu12 = 2, gbu38 = 3 }, fusA = { mk82 = 3, gbu12 = 2, gbu38 = 3 }, ctr = { gbu39 = 4 } },
  presets = { preset("aa", { railO = "aim9m", railI = "aim120", fusF = "aim120", fusA = "aim120", ctr = "tk370" }),
    preset("strike", { railO = "aim9m", railI = "aim120", pylon = "gbu31", fusF = "gbu12", fusA = "gbu12", ctr = "tk370" }),
    preset("cas", { railO = "aim9m", railI = "aim120", pylon = "agm65", fusF = "mk82", fusA = "mk82", ctr = "tk370" }) } }
-- F-15J（1981）：导轨 AIM-9L / M（战雷里还有 AAM-3，表里没有），机身 AIM-7M，翼下 / 机腹副油箱、Mk 82 六联、Mk 84
VER.jp_f15j = { base = "f15",
  opts = { railO = { "aim9m", "aim9l" }, railI = { "aim9m", "aim9l" }, pylon = { "tk370", "mk82", "mk84" }, fusF = { "aim7m" }, fusA = { "aim7m" },
    ctr = { "tk370", "mk82" } },
  presets = { preset("aa", { railO = "aim9m", railI = "aim9l", fusF = "aim7m", fusA = "aim7m", ctr = "tk370" }),
    preset("strike", { railO = "aim9m", railI = "aim9m", pylon = "mk82", fusF = "aim7m", fusA = "aim7m", ctr = "tk370" }) } }
-- F-15J（M）：同 F-15J，导轨和机身多了 AIM-120（战雷里还有 AAM-4，表里没有）
VER.jp_f15jm = { base = "f15",
  opts = { railO = { "aim9m", "aim9l", "aim120" }, railI = { "aim120", "aim9m", "aim9l" }, pylon = { "tk370", "mk82", "mk84" }, fusF = { "aim120", "aim7m" },
    fusA = { "aim120", "aim7m" }, ctr = { "tk370", "mk82" } },
  presets = { preset("aa", { railO = "aim9m", railI = "aim120", fusF = "aim120", fusA = "aim120", ctr = "tk370" }),
    preset("strike", { railO = "aim9m", railI = "aim120", pylon = "mk82", fusF = "aim120", fusA = "aim120", ctr = "tk370" }) } }
-- A-10A（战雷的 A-10A 后期型）：翼尖双联 AIM-9L，外侧九头蛇、Mk 82，中段小牛三联、Mk 82 三联、Mk 84，内侧 Mk 82 三联、Mk 84；
--   没有联合直接攻击弹药、GBU-12、副油箱（都是 A-10C 的）
VER.us_a10a = { base = "a10c",
  opts = { tip = { "aim9l" }, outer = { "hydra", "mk82" }, mid = { "agm65", "mk82", "mk84", "hydra" }, inner = { "mk82", "mk84" } },
  presets = { preset("cas", { tip = "aim9l", outer = "hydra", mid = "agm65", inner = "mk82" }),
    preset("bomb", { tip = "aim9l", outer = "mk82", mid = "mk82", inner = "mk84" }) } }
-- 歼-10A（2004）：外侧霹雳-8B / 霹雳-5B，中段、内侧霹雳-8B、霹雳-12、雷石-6、雷霆-2（战雷的 GB500 同类）、250-3，中段 90-1 火箭巢；
--   机身两侧 250-3，机腹 800 升副油箱 / 250-3；没有 KD-88、鹰击-91、霹雳-15（都是歼-10C 的、或者根本不挂）
VER.cn_j10a = { base = "j10",
  opts = { outer = { "pl8", "pl5" }, mid = { "pl8", "pl12", "ls6", "lt2", "b2503", "fl90" }, inner = { "pl8", "pl12", "ls6", "lt2", "b2503" }, body = { "b2503" },
    ctr = { "tk800", "b2503" } },
  presets = { preset("aa", { outer = "pl8", mid = "pl12", inner = "pl12", ctr = "tk800" }),
    preset("ag", { outer = "pl8", mid = "lt2", inner = "ls6", body = "b2503", ctr = "tk800" }),
    preset("rkt", { outer = "pl8", mid = "fl90", inner = "pl12", ctr = "tk800" }),
    preset("strike", { outer = "pl8", mid = "b2503", inner = "b2503", body = "b2503", ctr = "b2503" }) } }
-- 歼-11（1998，苏-27SK 的许可证生产型）：俄式弹——翼尖、外侧 R-73，中段 R-73 / R-27R / ER、S-8 火箭巢、FAB-500，进气道下、机腹 R-27R / ER
--   （机腹还能挂 FAB-500）；歼-11B 的霹雳-8B / 12 是 2007 年以后的
VER.cn_j11 = { base = "j11",
  opts = { tip = { "r73" }, outer = { "r73" }, mid = { "r27er", "r27r", "r73", "fab500", "s8" }, duct = { "r27r", "r27er" }, ctr = { "r27er", "r27r", "fab500" } },
  presets = { preset("aa", { tip = "r73", outer = "r73", mid = "r27er", duct = "r27r", ctr = "r27er" }),
    preset("strike", { tip = "r73", outer = "r73", mid = "fab500", duct = "r27r", ctr = "fab500" }),
    preset("rkt", { tip = "r73", outer = "r73", mid = "s8", duct = "r27r", ctr = "r27er" }) } }
-- 苏-27SM（2004）：同苏-27，多了 R-77（中段、内侧、进气道下）、Kh-29（战雷是电视制导的 Kh-29TD，表里是激光的 Kh-29L，同一族）
VER.ru_su27sm = { base = "su27",
  opts = { tip = { "r73" }, outer = { "r73" }, mid = { "r77", "r27er", "r27r", "r73", "kh29", "fab500", "s8" }, inner = { "r77", "r27er", "r27r", "kh29", "fab500" },
    duct = { "r77", "r27er", "r27r" }, ctr = { "fab500" } },
  presets = { preset("aa", { tip = "r73", outer = "r73", mid = "r77", inner = "r77", duct = "r27er" }),
    preset("ag", { tip = "r73", outer = "r73", mid = "kh29", inner = "kh29", duct = "r77" }),
    preset("strike", { tip = "r73", outer = "r73", mid = "fab500", inner = "fab500", duct = "r77", ctr = "fab500" }) } }
-- 苏-30SM（借歼-16 的模型）：俄式弹——翼尖、外侧、中段 R-73，外侧到进气道下 R-27ER、R-77-1，中段 / 内侧 Kh-29、FAB-500，中段 S-8 火箭巢
VER.ru_su30sm = { base = "j16",
  opts = { tip = { "r73" }, outer = { "r73", "r77", "r27er" }, mid = { "r77", "r27er", "r73", "kh29", "fab500", "s8" }, inner = { "r77", "r27er", "kh29", "fab500" },
    duct = { "r77", "r27er" } },
  presets = { preset("aa", { tip = "r73", outer = "r73", mid = "r27er", inner = "r77", duct = "r77" }),
    preset("ag", { tip = "r73", outer = "r77", mid = "kh29", inner = "kh29", duct = "r77" }),
    preset("strike", { tip = "r73", outer = "r77", mid = "fab500", inner = "fab500", duct = "r77" }) } }
-- 米格-29G（德国，开俄系米格-29 的型号）：六个挂点都挂 R-73E，内侧 R-27R1 / ER1，中段、内侧 S-8 火箭巢、FAB-500
VER.de_mig29g = { base = "mig29",
  opts = { inner = { "r27r", "r27er", "r73", "fab500", "s8" }, mid = { "r73", "fab500", "s8" }, outer = { "r73" } },
  presets = { preset("aa", { inner = "r27er", mid = "r73", outer = "r73" }), preset("wvr", { inner = "r73", mid = "r73", outer = "r73" }),
    preset("ag", { inner = "fab500", mid = "s8", outer = "r73" }) } }

---------------------------------------------------------------- 补默认值

-- 对空雷达（用户 11-24 夜：「战雷……不同带有雷达的载具会根据雷达型号有雷达扫描图的，为雷达锁定式导弹提供引导，所以也有 39 机动的这种说法」；
--   11-27「飞机雷达按型号照战雷做」）：每型、每个科技树版本的雷达在 **ReplicatedStorage/Radars.lua**（27 部真机雷达：型号、脉冲 / 脉冲多普勒、
--   机械扫描 / 无源 / 有源相控阵、发现 / 锁定距离（真实公里，12-05 起不压缩）、万向架、扫描方式和速度、边扫边跟、近战模式、置零门限、告警器代号）。
--   下面 d.radar 是这一型的默认雷达（Radars.OF）；科技树里借型号的版本（F-16A、苏-30SM……）要按 AirDefs.radarOf(型号, 科技树键) 取。
--   kind pd 脉冲多普勒（有源 / 无源相控阵也是）：能下视，但会滤掉相对地面的径向速度太小的目标（置零、3/9 机动）；pulse 脉冲（老雷达）：不怕置零、怕地杂波。
--   客户端 Radar.lua 画雷达屏（B 显）、Fly.lua 雷达弹只能锁雷达看得见的；服务器 Air.lua 的雷达弹按发射机的雷达跟踪（数据链）飞、近了自己开导引头（act）
local RDm = nil
do
  local okR, R = pcall(function() return require(script.Parent:WaitForChild("Radars", 5)) end)
  if okR and type(R) == "table" and R.of then
    RDm = R
    RDm.M = AirDefs.M
  else
    warn("[AirDefs] 没有 Radars 模块：飞机都没有雷达（发包前要 lune run tools/build.luau 重新生成游戏文件）")
  end
end
AirDefs.Radars = RDm
-- 雷达反射截面（用户 12-08「挂导弹要能影响隐身 你把rcs做的细节一点」）：**ReplicatedStorage/Rcs.lua**——机身按外形类别 + 三维方位、
--   还挂着的外挂（按弹的尺寸）、空挂架、弹舱开门、起落架、损伤、雷达波段。各处雷达（Radar.lua、AaFcs.lua、AIAir.lua、Air.lua 导引头）都用它
do
  local okC, C = pcall(function() return require(script.Parent:WaitForChild("Rcs", 5)) end)
  if okC and type(C) == "table" and C.build then
    AirDefs.Rcs = C
  else
    warn("[AirDefs] 没有 Rcs 模块：雷达按 5 m² 算（发包前要 lune run tools/build.luau 重新生成游戏文件）")
  end
end
-- 雷达弹（主动雷达）：act 离目标多近自己开导引头（之前按发射机雷达的跟踪走数据链）、notch 导引头的置零门限（格 / 秒）
local ARH = { pl15 = { act = 2800, notch = 50 }, aim120 = { act = 2600, notch = 50 }, aim54 = { act = 3200, notch = 60 }, pl12 = { act = 2200, notch = 55 },
  k77m = { act = 3000, notch = 45 }, r77 = { act = 2600, notch = 55 } }   -- K-77M 有源相控阵导引头：开机远、不怕置零；R-27R 是半主动，不在这里
for wid, a in pairs(ARH) do
  local w = AirDefs.W[wid]
  if w then w.act, w.notch = a.act, a.notch end
end

-- 照真实的速度、射程（用户 11-25「全部都做」⑩，B 挑刺 9：原来照 MWT 的尺度——歼-20 开加力最快约 600 公里 / 时、霹雳-15 约 270 米 / 秒、
--   射程一公里多）：上面的数是原来手调的（各型之间的比例照旧），这里统一放大——喷气机军推 / 加力速度 ×2.25（低空 1300 公里 / 时上下）、失速 ×1.7、
--   直升机最大平飞 ×2.4（约 290 公里 / 时）；空空、空地导弹速度 ×3.5（雷达弹约 3 马赫）、射程 ×6、能飞多久 ×1.8、发动机烧的时间 ×1.3
--   （转弯按过载 w.g 限，快了转弯半径自然变大）；火箭弹速度、射程 ×2.5；雷达弹开导引头的距离 ×2.5
--   （机载雷达的搜索 / 锁定距离在 Radars.lua 里：12-05 起就是真实公里，这里不再乘）。
--   作战区 ±Map.PLAY（沙海 3.7 万格，约 ±13 公里）够喷气机按真速度飞；推重比（accel）不变（A 的飞行手感）
AirDefs.REAL = { jet = 2.25, stall = 1.7, heli = 2.4, mslSpeed = 3.5, mslRange = 6, mslLife = 1.8, mslBurn = 1.3, rkt = 2.5, radar = 2.5 }
do
  local K = AirDefs.REAL
  for _, d in pairs(D) do
    if d.kind == "jet" then
      for _, f in ipairs({ "vMil", "vAB" }) do if d[f] then d[f] = d[f] * K.jet end end
      if d.stall then d.stall = d.stall * K.stall end   -- 失速只放大 1.7 倍（歼-20 约 230 公里 / 时）：再大了进近太快，1.3 公里的跑道停不下
    elseif d.kind == "heli" then
      if d.vMax then d.vMax = d.vMax * K.heli end
    end
  end
  for _, w in pairs(AirDefs.W) do
    -- （地面车发射的地空弹 kind sam 不在这里放大：12-02 试过同样放大，弹快了三倍半，追来袭导弹的近炸就追不上了——射程平衡留给以后定）
    if (w.kind == "aam" or w.kind == "agm") and not w.nuke and not w.hyper then
      w.speed = w.speed * K.mslSpeed
      w.range = w.range * K.mslRange
      if w.life then w.life = w.life * K.mslLife end
      if w.burn then w.burn = w.burn * K.mslBurn end
      if w.act then w.act = w.act * K.radar end
    elseif w.kind == "rkt" then
      w.speed = w.speed * K.rkt
      w.range = w.range * K.rkt
    end
  end
end

-- 直升机的炮照真弹道（12-03，上面各行的 mv / kd / effM）：出膛速度就是真初速（格 = 米 × 2.8），一路按空气阻力掉速（a = −kd·v²，
--   服务器 Ents.lua 的 s.drag、客户端 Fx 的 dr 同一个公式，单位每格），重力按真的（AirDefs.gunG：弹道用的重力是 workspace.Gravity × 0.55，
--   折回 9.81 米 / 秒²）；life 是飞到有效射程 effM 要几秒：t = (e^(kd·R) − 1) / (kd·mv)。12-19 起固定翼的航炮也写了 mv，一样照真弹道（没写 mv 的不动）
AirDefs.G_REAL = 9.81 * AirDefs.M   -- 真的重力加速度（格 / 秒²）
function AirDefs.gunG() return AirDefs.G_REAL / (workspace.Gravity * 0.55) end   -- 炮弹的 gscale（Ents.lua：GRAV × gscale）
for _, w in pairs(AirDefs.W) do
  if w.kind == "gun" and w.mv then
    w.speed = w.mv * AirDefs.M
    w.drag = w.kd / AirDefs.M
    w.range = w.effM * AirDefs.M
    w.life = (math.exp(w.kd * w.effM) - 1) / (w.kd * w.mv)
    w.real = true
  end
end
-- 一发炮弹的弹道（服务器 Ents.lua 的 s.xd、客户端 Fx 的 xd、火控解算、弹着点预测都用这一个）：从 p 以速度 v 飞 dt 秒——
--   重力半步、阻力按解析解走一整步（只有阻力时 v(t) = v0 / (1 + k·v0·t)，这段走了 ln(1 + k·v0·t) / k）、再重力半步：步长大小不影响弹道
--   （M230 飞 5 秒、1.8 公里：每 0.1 秒一步和每 1/4000 秒一步差 0.03 格）。
--   直升机机炮的弹阻力大、飞得久：服务器每 0.1 秒一步，照原来那种显式欧拉 1.3 公里外比客户端每帧一步的近九米——火控白算、曳光和弹着点对不上
function AirDefs.shellStep(p, v, dt, drag, g)
  local half = Vector3.new(0, -g * dt * 0.5, 0)
  local vh = v + half
  local s = vh.Magnitude
  if drag and drag > 0 and s > 1e-6 then
    local x = drag * s * dt
    return p + vh * (math.log(1 + x) / (drag * s)), vh / (1 + x) + half
  end
  return p + vh * dt, vh + half
end
-- 火控解算：炮口 o、载机速度 vOwn、目标点 tgt（目标速度 tgtV，没有给 nil）、炮 w——炮管朝哪个方向打，弹正好落在目标上；
--   返回 方向、飞行时间（够不着：返回直指目标的方向、nil）。打靶法：照当前方向把弹道积分到目标那么远，差多少把瞄准点挪多少，四轮收敛到一两格以内
function AirDefs.gunSolve(o, vOwn, tgt, tgtV, w, g)
  local to = tgt - o
  local R = to.Magnitude
  if R < 1 then return to.Magnitude > 0 and to.Unit or Vector3.new(0, 0, -1), 0 end
  local aim = tgt
  local dir, tof = to.Unit, nil
  local DT = 1 / 30
  for _ = 1, 4 do
    dir = (aim - o).Unit
    local p, v = o, vOwn + dir * w.speed
    local t, hit = 0, nil
    local life = (w.life or (w.range / w.speed)) + 0.6
    local pt = tgt
    while t < life do
      local np, nv = AirDefs.shellStep(p, v, DT, w.drag, g)
      t += DT
      pt = tgtV and (tgt + tgtV * t) or tgt
      -- 过了目标那么远（沿炮口到目标的连线量）：这一步里插值到正好那个距离
      local d0, d1 = (p - o):Dot(to) / R, (np - o):Dot(to) / R
      local Rt = (pt - o):Dot(to) / R
      if d1 >= Rt then
        local k = (d1 > d0) and math.clamp((Rt - d0) / (d1 - d0), 0, 1) or 1
        hit = p + (np - p) * k
        t = t - DT * (1 - k)
        break
      end
      p, v = np, nv
    end
    if not hit then return to.Unit, nil end
    pt = tgtV and (tgt + tgtV * t) or tgt
    aim = aim + (pt - hit)
    tof = t
  end
  return (aim - o).Unit, tof
end

-- 空空弹能量、机动按公开数据和分级平衡（用户 12-01 夜「给导弹机动性和能量配合现实中的数据和游戏分级做一个平衡」）——只管飞行性能
--   （发动机烧几秒、加多少速、掉速、过载、推力矢量），导引头、锁定、抗干扰、制导都不动；上面 W / MOTOR / REAL 里的这几项按这张表覆盖，单位是真的：
--   M 额定速度（马赫，按低空：真弹资料上的最大马赫多是高空的，低空打出去到顶大约是它的九成）；burn 发动机烧几秒；
--   bf 助推段占整段的几成（bs 助推 + 续航：AIM-120 约 2 秒助推 + 5.5 秒续航、R-27ER 2 + 7、AIM-7F 4.5 + 续航；默认 0.35）；
--   dv 助推（单推力是整段）一共加几倍额定速度——按「0.9 马赫平飞打出去，到顶是多少马赫」反推的（目标见各行注释）；
--   bleed 烧完以后满速时每秒掉几成（弹越粗、翼面越大、越轻掉得越快；红外弹整体比雷达弹掉得快：游戏里射程按 √公里 压缩，近距弹压得更狠）；
--   g 满速时最大过载（慢了按速度² 少）；tvc 推力矢量（燃气舵）在发动机烧着时额外能拉几 G——不靠气流，刚出架很慢也拉得动（离轴发射）；
--   out 掉到几成额定速度以下算没能量。
--   数据来源：公开资料（维基百科、厂家公开指标）+ 战雷资料卡（wiki.warthunder.com）：过载 AIM-9L / 9M、R-60M、霹雳-5B 30 G，R-73 40 G
--   （燃气舵烧着的时候约 60），霹雳-8B 40 G，AIM-9X、R-74M 50 G，AIM-120A 35 G，霹雳-12 38 G，R-77 50 G（专利），R-27R / ER 30 G（俄方手册；战雷 35），
--   AIM-54A 17 G，AIM-7F 25 G；发动机：AIM-9L / 9M 的 Mk 36 约 5.2 秒（9M 换了少烟药、冲量略小）、R-60 约 3 秒、AIM-9B（霹雳-2 仿的）约 2.2 秒，
--   AIM-7F 的 Mk 58 助推 4.5 秒 + 续航 11 秒（1977 年的技术文件）、AIM-54A 的 Mk 47 约 30 秒、AIM-120 助推 1.4–2 秒 + 续航 5–6 秒。
--   很长的续航按游戏的射程比例缩短（游戏里中距弹射程约真的三分之一）：AIM-7F 续航 11 秒 → 6.5 秒、AIM-54 30 秒 → 18 秒；助推照真的。
--   查不到的（霹雳-5B、霹雳-8、霹雳-10、R-74、霹雳-15、K-77M 的发动机时间，霹雳-15 / K-77M 的过载）按同代同级的估。
--   分级（tools/mock/mslbalance.lua 逐条查）：同一类弹按最早挂它的那一型的分级排——分级高的不比分级低的整体差：
--     红外 霹雳-2（8.0）< R-60（8.7）< 霹雳-5B（10.7）< AIM-9L / 9M（10.7–12.3）≤ 霹雳-8B、R-73（12.0）< AIM-9X、霹雳-10、R-74（14.0–14.3）；
--     雷达 R-98（9.7）< 阿斯派德（10.7）≤ AIM-7F / 7M、R-27R（12.0）< 霹雳-12（12.0，主动）< AIM-120（12.7）；
--     R-27ER（12.0）能量比 AIM-120 足（大弹、真的就是这样）但过载小、要一直照着；AIM-54（12.0）射程最远、过载只有 17、起步慢；
--     R-77（13.0）格栅舵过载大（50）、掉速快、射程比 AIM-120 近；霹雳-15、K-77M（14.0–14.3）双脉冲，远处还有能量
local BAL = {
  -- 红外（目标：0.9 马赫打出去到顶）
  pl2 = { M = 1.90, burn = 2.2, mt = "single", dv = 0.81, bleed = 0.24, g = 11, out = 0.36 },     -- 到顶 1.85：AIM-9B 那一代，钝头导引头罩阻力大
  r60 = { M = 2.10, burn = 3.0, mt = "single", dv = 0.95, bleed = 0.23, g = 30, out = 0.36 },     -- 2.05：44 公斤的小弹，加速快、掉得也快、射程最近
  pl5 = { M = 2.15, burn = 4.5, mt = "single", dv = 1.15, bleed = 0.20, g = 30, out = 0.34 },     -- 2.15（战雷 2.5 马赫、30 G）：同分级的 AIM-9L 一个尺寸，射程略近
  aim9l = { M = 2.25, burn = 5.2, mt = "single", dv = 1.21, bleed = 0.20, g = 30, out = 0.32 },   -- 2.2
  aim9m = { M = 2.25, burn = 5.2, mt = "single", dv = 1.19, bleed = 0.20, g = 30, out = 0.32 },   -- 2.18：同 9L 的弹体、发动机，少烟药冲量略小
  pl8 = { M = 2.35, burn = 4.5, mt = "single", dv = 1.08, bleed = 0.185, g = 40, out = 0.32 },    -- 2.3：「怪蛇」3（公开资料 3.5 马赫），弹粗一点
  r73 = { M = 2.30, burn = 5.0, mt = "single", dv = 1.14, bleed = 0.185, g = 40, tvc = 20, out = 0.32 },   -- 2.25（战雷 2.5 马赫）：燃气舵
  aim9x = { M = 2.40, burn = 5.2, mt = "single", dv = 1.09, bleed = 0.15, g = 50, tvc = 20, out = 0.30 },  -- 2.4：9M 的发动机、小翼面低阻弹体、燃气舵
  r74 = { M = 2.40, burn = 5.0, mt = "single", dv = 1.13, bleed = 0.17, g = 50, tvc = 20, out = 0.30 },    -- 2.4
  pl10 = { M = 2.45, burn = 5.0, mt = "single", dv = 1.10, bleed = 0.16, g = 50, tvc = 20, out = 0.30 },   -- 2.45
  -- 直升机的近程红外弹（便携防空弹改的；目标：悬停打出去到顶）：针 570 米 / 秒、91 式、天燕-90 约 2 马赫、毒刺 750 米 / 秒
  igla = { M = 1.70, burn = 2.6, mt = "bs", dv = 0.98, bleed = 0.22, g = 20, out = 0.35 },        -- 1.65
  type91 = { M = 1.80, burn = 2.6, mt = "bs", dv = 0.98, bleed = 0.21, g = 22, out = 0.35 },      -- 1.75
  ty90 = { M = 1.85, burn = 2.8, mt = "bs", dv = 0.99, bleed = 0.22, g = 18, out = 0.35 },        -- 1.8：比针快、过载小（直-9W 8.7 级就挂，不能整体压过 10.3 级的针）
  aim92 = { M = 2.05, burn = 2.9, mt = "bs", dv = 1.00, bleed = 0.20, g = 24, out = 0.35 },       -- 2.0
  -- 雷达（R-98MT 是 R-98 的红外型，同一个弹体：半球形红外罩比雷达罩阻力大一点）
  r98mr = { M = 2.25, burn = 6.0, mt = "bs", dv = 0.76, bleed = 0.12, g = 14, out = 0.32 },       -- 2.3：老式固体发动机
  r98mt = { M = 2.25, burn = 6.0, mt = "bs", dv = 0.76, bleed = 0.125, g = 14, out = 0.32 },
  aspide = { M = 2.60, burn = 9.0, bf = 0.50, mt = "bs", dv = 0.84, bleed = 0.10, g = 25, out = 0.28 },   -- 2.5：照 AIM-7E 改的，续航短一些
  aim7f = { M = 2.60, burn = 11.0, bf = 0.41, mt = "bs", dv = 0.92, bleed = 0.10, g = 25, out = 0.28 },   -- 2.65：Mk 58 助推 4.5 秒 + 长续航
  aim7m = { M = 2.60, burn = 11.0, bf = 0.41, mt = "bs", dv = 0.92, bleed = 0.10, g = 25, out = 0.28, same = "aim7f" },   -- 同 7F 的发动机、弹体（改的是导引头）
  r27r = { M = 2.65, burn = 6.5, bf = 0.31, mt = "bs", dv = 0.89, bleed = 0.105, g = 30, out = 0.28 },    -- 2.9：助推 2 秒，翼面大
  r27er = { M = 2.85, burn = 9.0, bf = 0.25, mt = "bs", dv = 0.97, bleed = 0.095, g = 30, out = 0.25 },   -- 3.3：大发动机（助推 2 + 续航 7）
  pl12 = { M = 2.80, burn = 7.0, bf = 0.30, mt = "bs", dv = 0.91, bleed = 0.10, g = 38, out = 0.27 },     -- 3.1（设计师说加速量 3 马赫以上）
  aim120 = { M = 2.85, burn = 7.5, bf = 0.27, mt = "bs", dv = 0.94, bleed = 0.092, g = 35, out = 0.27 },  -- 3.25（战雷 4 马赫是高空）
  r77 = { M = 2.85, burn = 6.5, bf = 0.30, mt = "bs", dv = 0.94, bleed = 0.115, g = 50, out = 0.29 },     -- 3.2：格栅舵——过载大、阻力大
  aim54 = { M = 3.00, burn = 18.0, mt = "single", dv = 1.16, bleed = 0.075, g = 17, out = 0.22 },         -- 2.55（烧完那一刻）：450 公斤，起步慢、烧得久
  pl15 = { M = 3.00, burn = 6.5, bf = 0.30, mt = "bs", dv = 0.94, bleed = 0.08, g = 40, out = 0.25, pulse = { at = 9, t = 4.5, dv = 0.45 } },   -- 3.45 + 第二脉冲
  k77m = { M = 3.05, burn = 6.0, bf = 0.30, mt = "bs", dv = 0.93, bleed = 0.08, g = 42, out = 0.25, pulse = { at = 10, t = 4, dv = 0.42 } },   -- 3.5 + 第二脉冲
}
AirDefs.BAL = BAL
for wid, b in pairs(BAL) do
  local w = AirDefs.W[wid]
  if w then
    for k, v in pairs(b) do
      if k == "M" then w.speed = v * 340 * AirDefs.M else w[k] = v end
    end
  end
end

-- 导弹照战雷资料卡（用户 12-05「导弹还原不对 跟战雷全部对齐」）：上面 W / MOTOR / REAL / BAL 里手调的速度、射程、过载、飞行时间
--   都是按老的比例尺压过的（地空弹没放大：57E6 才 393 米 / 秒、毒刺 200 米 / 秒；空空弹阻力加倍、十几秒就自毁）——
--   这里按 WtMissiles（tools/wt/missiles.py 生成：每型一张战雷官方维基的资料卡）整个盖掉，单位是真的（1 米 = M 格）：
--     speed  卡上的最大速度——封顶（战雷的 endSpeed），guideMissile 里不超过它（w.cap）
--     g      卡上的最大过载（卡上没写的指令 / 驾束弹留着原来的估值）；vG 满过载要多快（升力 ∝ v²，估）
--     life   卡上的制导时间：飞满了才自毁（战雷的 timeLife）；不再「没能量就自毁」（out = 0）
--     rng    卡上的发射距离（格）
--     lockR / lockA  红外导引头后半球 / 全向的截获距离（格），rear = 只能后半球；实际多远看得见还看方位、加力（AirDefs.irRange）
--     act    主动雷达弹的导引头多远开机（卡上的 Lock range，战雷一律 16 公里）；seekLock 半主动弹导引头的截获距离
--     thr / k / burn / bleed  推力段、阻力（卡上没有、战雷没公开：按公开资料和卡上的数反推，估——见生成器）
--     lockTime  战雷没有「锁定进度」：导引头看得见就是锁上（红外弹先要开导引头、冷却一秒，Fly.lua）
--   range（客户端挑目标、服务器复核时的粗筛）：红外空空弹 = 最远的截获距离 × 加力的倍数；别的 = 卡上的发射距离
AirDefs.IR = {
  rearFull = 40, rearNone = 100,   -- 离正尾后 40° 以内按后半球的距离，往侧面线性减到 100° 为零（估：战雷按方位怎么过渡没有公开）
  ab = 1.5,                        -- 目标开着加力：看得见的距离 × 1.5（估；官方文档只说加力的尾焰全向都看得见、关加力信号小得多）
  abRear = 0.25,                   -- 只能后半球的导引头：开加力的目标从侧面 / 前面也看得见，按后半球距离的四分之一（估）
  idle = 0.6,                      -- 收到慢车：× 0.6（估）
  heli = 0.5,                      -- 直升机（发动机小、排气往上 / 带散热）：× 0.5（估）
  warm = 1.0,                      -- 导引头开机到能用（冷却）：官方文档「一般一秒」
  work = 40,                       -- 导引头通电多久自己关（官方文档：有时限，各型不一样；数没公开，估）
}
-- 红外导引头多远看得见这个目标（格）：cosT = 目标的机头方向 · 导引头看过去的方向（1 正尾后、−1 迎头）、thr 目标油门（0～100，加力 100～130）
--   heli：直升机（× IR.heli）；也可以直接给一个系数（机型表的 irK：F-117A 的排气掺冷、被机身挡着，0.5）——AirDefs.irK(型号表) 算好了传进来
function AirDefs.irK(d) return d ~= nil and (d.irK or (d.kind == "heli")) or false end
function AirDefs.irRange(w, cosT, thr, heli)
  local I = AirDefs.IR
  local a = math.deg(math.acos(math.clamp(cosT or 1, -1, 1)))
  local f = math.clamp((I.rearNone - a) / (I.rearNone - I.rearFull), 0, 1)
  thr = thr or 100
  local ab = thr > 100
  local sig = ab and I.ab or ((thr < 40) and (I.idle + (1 - I.idle) * math.max(thr, 0) / 40) or 1)
  if heli then sig = sig * ((type(heli) == "number") and heli or I.heli) end
  local all = w.lockA or 0
  if all <= 0 and ab then all = (w.lockR or 0) * I.abRear end
  return math.max(all, (w.lockR or w.range or 0) * f) * sig
end
-- 热诱弹骗不骗得走一枚红外弹（12-05 照战雷官方文档「Aerial Infrared Countermeasures (Flares)」「Avoiding air-to-air missiles」）：
--   · 诱弹进了导引头的视场、信号比飞机强，导引头就改追诱弹；飞机信号多强看导引头从哪个方位看它、它开没开加力（同 irRange：
--     信号 ∝ 截获距离²）——所以放了诱弹要收加力、别拿喷口对着弹；迎头 / 侧面被锁的（全向截获，信号弱）一放就掉
--   · 弹离得越近越难骗（诱弹要一会儿才烧到最亮、飞机在导引头里更大）：near 米以内按距离打折
--   · 抗干扰（卡上的 IRCCM）两类：缩小视场——诱弹离开飞机一点就出了导引头的小视场，只有顺着航迹看过去（正尾后 / 正迎头）才分不开；
--     暂停制导——看见诱弹先不动舵、按原来的提前量飞 susp 秒，再看飞机还在不在原来估的方向上（suspFov 度以内接着追，机动甩开了就丢）
--   数（估）：战雷的诱弹亮度、各型导引头的视场 / 门限在解包文件里，没有公开——k 取 1.15：平飞不开加力的后半球目标放诱弹就骗得走、开着加力骗不走；
--     缩视场的门限 R-73 0.75°（公开讨论里常见的数），别的 1°，成像导引头（AIM-9X、霹雳-10）0.5°；哪型是哪一类：AIM-9M 是暂停制导
--     （官方维基的机型文章写的），其余带 IRCCM 的按缩视场
AirDefs.FLARE = { k = 1.15, near = 600, nearMin = 0.3, susp = 0.5, suspFov = 1.8, tau = 0.3, slow = 0.65 }
AirDefs.IRCCM = { aim9m = "susp", r73 = 0.75, r74 = 0.75, pl8 = 1.0, aim92 = 1.0, sfim92 = 1.0, igla = 1.0, ty90 = 1.0, type91 = 1.0,
  sqw2 = 1.0, sfb10 = 0.75, s9m31 = 1.0, aim9x = 0.5, pl10 = 0.5 }
-- 太阳、别的飞机（友机）也会被红外导引头咬上（12-05 照战雷官方「Infrared Missiles in War Thunder」：
--   「Infrared homing missiles will lock on to any suitably strong infrared light source; this includes friendly aircraft (RB and SB) and the sun」；
--   发射以后「if a friendly flies in front of your missile be prepared for the missile to start chasing them instead. Likewise, if the sun is in the
--   background of your target, expect the missile to fly towards the sun」）。我们只有历史模式（RB），两条都算。
--   sun：CDK 的 minAngleToSun（「How close the missile has to look towards to sun before locking it」）——导引头看的方向离太阳多少度以内就咬太阳。
--     逐型的数在解包文件里（不让取），按代估：只能后半球的老导引头 20°（真弹 AIM-9B 的使用限制也是离太阳 20° 以内别打）、全向的 7°、
--     成像的（AIM-9X、霹雳-10：IRCCM 表里 0.5 的那一类）3°
--   swap / fov：发射以后导引头的瞬时视场（fov 度；带缩视场抗干扰的用 IRCCM 表里它那个更小的数）里出现另一架飞机、信号比现在追的强 swap 倍
--     （信号 = 这个方位 / 油门下的截获距离 ÷ 现在的距离，同热诱弹那套）——不分敌我，改追它（两个数都是估的）
AirDefs.IR.sun = { rear = 20, all = 7, img = 3 }
AirDefs.IR.swap = 1.15
AirDefs.IR.fov = 2.0
function AirDefs.sunAngle(w, wid)
  local S = AirDefs.IR.sun
  if w.rear then return S.rear end
  if AirDefs.IRCCM[wid or w.id or ""] == 0.5 then return S.img end
  return S.all
end
-- w / wid 导弹、mpos 导弹（导引头）在哪、tpos / tfwd / tvel 飞机的位置 / 机头方向 / 速度、thr 油门、heli 直升机；
--   返回 "decoy" 改追诱弹 / "susp" 暂停制导 / nil 不上当
function AirDefs.flareHit(w, wid, mpos, tpos, tfwd, tvel, thr, heli)
  local F = AirDefs.FLARE
  local to = tpos - mpos
  local d = to.Magnitude
  if d < 1 then return nil end
  local u = to / d
  local rTgt = AirDefs.irRange(w, tfwd:Dot(u), thr, heli)
  local rFl = (w.lockR or w.range or 0) * F.k * math.clamp(d / (F.near * AirDefs.M), F.nearMin, 1)
  if rFl <= rTgt then return nil end
  local cc = AirDefs.IRCCM[wid or w.id or ""]
  if cc == nil then return "decoy" end
  if cc == "susp" then return "susp" end
  local sep = tvel * (-F.slow * F.tau)          -- 诱弹放出来 tau 秒以后落在飞机后面多远
  local perp = (sep - u * sep:Dot(u)).Magnitude  -- 从导弹看过去，两者横着分开多少
  return (math.deg(math.atan2(perp, d)) <= cc) and "decoy" or nil
end
local WM = nil
pcall(function() WM = require(script.Parent:WaitForChild("WtMissiles", 5)) end)
AirDefs.WM = WM
-- 把一张战雷的卡（和它的飞行参数）盖到一个武器表上；地空弹换型（Armor.lua）也用它
function AirDefs.applyCard(w, c, kn)
  local M = AirDefs.M
  w.wt = c
  w.speed = c.v * M
  w.cap = true
  w.life = c.gt
  w.out = 0
  w.lockTime = 0.05
  if c.g then w.g = c.g end
  w.rng = c.rng and c.rng * 1000 * M or nil
  if kn then
    local thr, burn = {}, 0
    for i, seg in ipairs(kn.thr) do
      thr[i] = { seg[1], seg[2] * M }
      burn += seg[1]
    end
    w.thr, w.burn = thr, burn
    w.k = kn.k / M                 -- 每格
    w.bleed = kn.k * c.v           -- 老公式用的写法：封顶速度时每秒掉几成（guideMissile：bleed × speed ×（v / speed）²，就是 k·v²）
    w.vG = kn.vG * M
    w.pulse = kn.pulse and { at = kn.pulse.at, t = kn.pulse.t, a = kn.pulse.a * M } or nil
    w.cruise = kn.cruise or nil
    w.mt, w.dv, w.bf = nil, nil, nil
  end
  if c.lockR or c.lockA then
    w.lockR, w.lockA = (c.lockR or 0) * 1000 * M, (c.lockA or 0) * 1000 * M
    w.rear = (c.asp == "rear") or nil
  end
  if c.lock and w.seeker == "radar" then
    -- 「SARH」里也有「ARH」三个字母：先认半主动
    if string.find(c.gd or "", "SARH", 1, true) then
      w.seekLock, w.act = c.lock * 1000 * M, nil
      w.iog = string.find(c.gd, "IOG", 1, true) ~= nil or nil   -- 带惯导的（R-27R / ER）：丢了照射先按惯性飞，照射回来还能接上
    else
      w.act = c.lock * 1000 * M
    end
  end
  if c.lockR or c.lockA then
    w.range = math.max(w.lockR, w.lockA) * AirDefs.IR.ab
  elseif w.rng then
    w.range = w.rng
  end
  -- 半自动指令的空地弹（卡上写 Semi-Automatic (SACLOS)：陶式、HOT、突击、攻击、红箭-8）：弹跟着发射机的瞄准线飞，不自己找目标
  --   （Air.lua sight / Fly.lua 每 0.1 秒报瞄准点）；出了卡上的发射距离导线到头 / 指令够不着，失控
  if w.kind == "agm" and string.find(c.gd or "", "SACLOS", 1, true) then w.saclos = true end
  return w
end
if WM then
  for id, c in pairs(WM.C) do
    local w = AirDefs.W[id]
    if w then AirDefs.applyCard(w, c, WM.K[id]) end
  end
end
-- 一枚弹的资料卡，一行一行（机库 / 整备的挂载页用）：照战雷那张卡的栏目和顺序——质量、制导方式、方位、后半球 / 全向锁定距离、
--   抗红外干扰、发射距离、最大速度、最大过载、导弹制导时间、炸药类型、装药质量、TNT 当量。T 是客户端的取字函数（Lang 的键 wc.* / wgd.*）；
--   返回 { { 栏目, 值 }, ... }，没有卡的返回 nil。数照卡上的写法（2.5 M、475 m/s、不到一公斤写克）
function AirDefs.cardRows(w, T)
  local c = w and w.wt
  if not c then return nil end
  local function num(v)
    local s2 = string.format("%.2f", v)
    s2 = string.gsub(string.gsub(s2, "0+$", ""), "%.$", "")
    return s2
  end
  local function mass(v) return (v < 1) and (num(v * 1000) .. " g") or (num(v) .. " kg") end
  local rows = {}
  local function add(k, v) rows[#rows + 1] = { T(k), v } end
  if c.kg then add("wc.mass", mass(c.kg)) end
  if c.gd then
    local parts = {}
    for tok in string.gmatch(c.gd, "[^+]+") do
      local key = "wgd." .. string.gsub(string.gsub(tok, "[%s%-]", ""), "[%(%)]", "")
      local tx = T(key)
      parts[#parts + 1] = (tx == key) and tok or tx
    end
    add("wc.guid", table.concat(parts, " + "))
  end
  if c.asp then add("wc.aspect", T(c.asp == "rear" and "wc.aspRear" or "wc.aspAll")) end
  if c.lockR then add("wc.lockR", num(c.lockR) .. " km") end
  if c.lockA then add("wc.lockA", num(c.lockA) .. " km") end
  if c.lock then add("wc.lock", num(c.lock) .. " km") end
  if c.irccm then add("wc.irccm", T("wc.yes")) end
  if c.rng then add("wc.rng", num(c.rng) .. " km") end
  if c.mach then add("wc.vmax", num(c.mach) .. " M") elseif c.v then add("wc.vmax", num(c.v) .. " m/s") end
  if c.g then add("wc.g", num(c.g) .. " G") end
  if c.gt then add("wc.gt", num(c.gt) .. " s") end
  if c.exp then add("wc.exp", c.exp) end
  if c.ex then add("wc.ex", mass(c.ex)) end
  if c.tnt then add("wc.tnt", mass(c.tnt)) end
  return rows
end

-- 飞行物理（FlightModel，用户 11-26 晚「每个飞机要有不同的参数」）：喷气机的平飞最大速度（军推 / 加力）、失速速度改按每型的真实物理量算
--   （1000 米、一半内油 + 两枚中距弹）——AI、平显、服务器限速、起降速度都跟玩家开的那套物理一致；FlightModel 没登记的型号照旧用上面的数
local FMod = nil
do
  local okFM, FM = pcall(function() return require(script.Parent:WaitForChild("FlightModel", 5)) end)
  if okFM and type(FM) == "table" and FM.get then
    FMod = FM
    for id, d in pairs(D) do
      if d.kind == "jet" then
        local P = FM.get(id) or (d.like and FM.get(d.like))
        if P then
          local m = P.m0 + 0.5 * P.fi + 320
          d.vMil = FM.vTop(P, m, 100) * AirDefs.M
          if d.vAB then d.vAB = FM.vTop(P, m, 130) * AirDefs.M end
          d.stall = math.sqrt(2 * m * FM.G / (1.112 * P.S * P.CLm)) * AirDefs.M
          d.fmRot = true
        end
      end
    end
  end
end

for id, d in pairs(D) do
  d.id = id
  d.air = true
  d.radar = d.radar or (RDm and RDm.of(id))   -- 默认雷达（科技树版本自己的：AirDefs.radarOf）
  if d.kind == "jet" then
    d.vMax = d.vAB or d.vMil
    -- 抬头的速度（原来 1.08 倍失速速度，四五十米就飞起来了；用户：跑道非常短）：飞行物理（FlightModel）的型号到 1.2 倍净形失速速度开始抬头，
    --   什么时候离地照升力算（Fly.lua：机头抬到升力托得住）、滑跑照真推重比加速——战斗机开加力四五百米，轰炸机一千多米；没登记的照旧 1.5 倍
    d.vRot = d.stall * (d.fmRot and 1.2 or 1.5)
    d.landMax = d.stall * 1.9   -- 着陆最快多少（再快就是撞地）；比离地速度快一点，正常进近不至于判成撞地
    d.seats = d.seats or 1
  else
    d.vMax = d.vMax or 90
  end
  d.gunAmmo = d.gunAmmo or 0
  d.flares = d.flares or 0
  d.hitbox = (d.kind == "heli") and V(math.max(d.W, 8), d.H * 0.8, d.L * 0.8) or V(d.W * 0.7, d.H * 0.75, d.L * 0.9)
  for i, s in ipairs(d.st or {}) do s.i = i end
end
-- 副油箱（用户：可以选择挂载副油箱）12-01 起直接写在各型的挂点表里（照战雷那一版能不能挂：歼-16、歼-15T、F-35A、AH-64 不挂）

-- 版本（上面 VER）：n 并进型号的挂点表、stAny = 这一型所有版本能挂的并集；写错的（没有这个型号 / 挂点、同一种弹枚数和型号不一样）记在 VER_BAD（测试查）
AirDefs.VER_BAD = {}
for key, v in pairs(VER) do
  local d = D[v.base]
  if not d then
    table.insert(AirDefs.VER_BAD, key .. "：没有型号 " .. tostring(v.base))
  else
    for nm in pairs(v.opts or {}) do
      local has = false
      for _, s in ipairs(d.st or {}) do if s.name == nm then has = true end end
      if not has then table.insert(AirDefs.VER_BAD, key .. "：" .. v.base .. " 没有挂点 " .. nm) end
    end
    local shared = {}
    for _, s in ipairs(d.st or {}) do
      local add = v.n and v.n[s.name]
      if add then
        if not s.n then   -- 左右成对的挂点共用一张 n 表（同 mirror 复制出来的）
          shared[s.name] = shared[s.name] or {}
          s.n = shared[s.name]
        end
        for w, c in pairs(add) do
          if s.n[w] ~= nil and s.n[w] ~= c then table.insert(AirDefs.VER_BAD, key .. " " .. s.name .. " " .. w .. " 枚数和型号不一样") end
          s.n[w] = c
        end
      end
    end
    d.stAny = d.stAny or {}
    for i, s in ipairs(d.st or {}) do
      local u = d.stAny[i] or table.clone(s.opts)
      for _, w in ipairs((v.opts and v.opts[s.name]) or {}) do
        if not table.find(u, w) then table.insert(u, w) end
      end
      d.stAny[i] = u
    end
    for _, p in ipairs(v.presets or {}) do
      for nm, w in pairs(p.map) do
        if not table.find((v.opts and v.opts[nm]) or {}, w) then table.insert(AirDefs.VER_BAD, key .. " 预设 " .. p.key .. "：" .. nm .. " 挂不了 " .. w) end
      end
    end
  end
end
-- 这一版的型号表：照抄型号（同一份飞行性能、外形、挂点位置），挂点只换 opts、预设换成这一版的；没有 stAny（存挂载时严格查）
local verCache = {}
local function verOf(d, key)
  local ck = d.id .. "|" .. key
  local o = verCache[ck]
  if o then return o end
  local v = VER[key]
  o = {}
  for k, x in pairs(d) do o[k] = x end
  o.stAny = nil
  o.ver = (key ~= "") and key or nil
  if v then
    o.st = {}
    for i, s in ipairs(d.st or {}) do
      local c = table.clone(s)
      c.opts = (v.opts and v.opts[s.name]) or {}
      o.st[i] = c
    end
    o.presets = v.presets
  end
  verCache[ck] = o
  return o
end
AirDefs.verOf = function(id, key) return D[id] and verOf(D[id], key or "") or nil end

-- 舰队、航母（福建舰的甲板、弹射器、拦阻索）11-29 删了（用户「你把目前游戏里用不到的代码和模型都删了」：雪山没有海）；
--   下面这几个留着空的，飞机代码里航母那几处查到 nil 就不走
AirDefs.DECKS = {}
-- (x, z) 处能落地的面多高：地形（海上是海面 0）、甲板
function AirDefs.ground(Map, x, z)
  -- 11-29：雪山图谷外只算导入了的山（MapSnow.groundAir：没导入的山客户端不摆，原来飞机在那里凭空撞地）
  return (Map.groundAir or Map.ground)(x, z)
end
-- 航母：三条弹射器（舰艏两条、舰腰一条在斜角甲板左边）、拦阻索区；坐标相对航母甲板中心（舰艏朝 −Z），a 是往左舷偏的角度
--   照福建舰原模型（tools/models/fujian.py 量的）：舰艏两条白线就是两条弹射轨道（右边那条往外斜 5°），后端前面是偏流板；
--   舰腰那条在斜角甲板左边、偏流板后面（原模型没画轨道，World.lua 补）；斜角甲板中线往左偏 9.4°，拦阻索在着舰区后段
--   停机位在右舷舰岛后面（Depots.lua）：自己滑到弹射器起点，对正了就卡上，油门推满按空格弹射；着舰放尾钩，落在拦阻索区就被拉停
AirDefs.CATS = { { x = 34.6, z = -94.4, len = 212, a = math.rad(5.09) }, { x = -15, z = -94, len = 212, a = 0 }, { x = -59, z = 112, len = 190, a = 0 } }
AirDefs.WIRES = { z0 = 175, z1 = 255, x = 0, a = math.rad(9.4), n = 4, hw = 30 }   -- hw：拦阻索区中线两边各多宽（着舰区两条红线之间约 47 格）
AirDefs.TAXI = 28   -- 甲板上没上弹射器时最快滑多快（格 / 秒）
function AirDefs.carrierCF(Map)
  for _, s in ipairs(Map.FLEET or {}) do
    if s.kind == "carrier" then return CFrame.new(s.x, AirDefs.DECKS.carrier.top, s.z) * CFrame.Angles(0, s.rot or 0, 0) end
  end
  return nil
end
-- 第 i 条弹射器：起点（甲板面上）、方向、长度
function AirDefs.cat(Map, i)
  local base = AirDefs.carrierCF(Map)
  local c = AirDefs.CATS[i]
  if not base or not c then return nil end
  return (base * CFrame.new(c.x, 0, c.z)).Position, base:VectorToWorldSpace(Vector3.new(-math.sin(c.a), 0, -math.cos(c.a))), c.len
end
-- (x, z) 在不在拦阻索区（着舰区后段：顺着斜角甲板中线，中线两边各 hw 格）
function AirDefs.inWires(Map, x, z)
  local base = AirDefs.carrierCF(Map)
  if not base then return false end
  local Wd = AirDefs.WIRES
  local l = base:PointToObjectSpace(Vector3.new(x, base.Position.Y, z))
  local xc = Wd.x + (l.Z - (Wd.z0 + Wd.z1) / 2) * math.tan(Wd.a)   -- 中线往舰尾偏右舷（斜角甲板往左前方斜出去）
  return l.Z > Wd.z0 and l.Z < Wd.z1 and math.abs(l.X - xc) < (Wd.hw or 30)
end
-- 在不在甲板上
function AirDefs.onDeck() return nil end   -- 没有舰队了（11-29）

-- 型号表；给了科技树的键（12-01 起）：那一版的挂点表、预设（上面 VER；型号本身那一版也是一份不带 stAny 的副本：存挂载时严格查）。
--   挂载相关的地方（机库、整备、挂载表、出击页、服务器存挂载）都要带键取；只看飞行性能、外形的照旧只给型号
function AirDefs.get(id, treeKey)
  local d = D[id]
  if not d or type(treeKey) ~= "string" or not d.stAny then return d end
  local v = VER[treeKey]
  return verOf(d, (v and v.base == id) and treeKey or "")
end
-- 这一型（科技树的版本优先）的对空雷达（Radars.lua），没有返回 nil：F-16A 是 APG-66、苏-30SM 是 N011M；不退回 like（苏-27 借苏-35S 的模型，雷达照旧是 N001）
function AirDefs.radarOf(id, treeKey) return RDm and RDm.of(id, treeKey) or nil end
function AirDefs.isAir(id) return D[id] ~= nil end

-- 一个挂点挂某种武器能挂几枚
function AirDefs.count(s, wid)
  local w = AirDefs.W[wid]
  if not w then return 0 end
  if w.kind == "rkt" then return w.tubes end
  return (s.n and s.n[wid]) or 1
end
-- 按挂点名字展开预设（左右成对的挂点同名）
-- 这套挂载里有没有核弹（用户 11-28 夜「然后挂载核弹的飞机要在召唤界面有核弹标识 部署要全场响警报」）：出击页、机库的卡片挂 ☢，出击全场响警报
function AirDefs.loadNuke(load)
  for _, w in pairs(load or {}) do
    local W = type(w) == "string" and AirDefs.W[w]
    if W and W.nuke then return true end
  end
  return false
end
-- 这一型有没有挂核弹的预设（资料卡、召唤位的机型卡片）
function AirDefs.canNuke(d)
  for _, pr in ipairs((d and d.presets) or {}) do
    if AirDefs.loadNuke(AirDefs.presetLoad(d, pr.key)) then return true end
  end
  return false
end
function AirDefs.presetLoad(d, key)
  local p
  for _, x in ipairs(d.presets or {}) do if x.key == key then p = x end end
  p = p or (d.presets and d.presets[1])
  local out = {}
  for i, s in ipairs(d.st or {}) do
    local w = p and p.map[s.name]
    out[i] = (w and table.find(s.opts, w)) and w or false
  end
  return out
end
-- 检查客户端发来的挂载：每个挂点只能挂它能挂的；不对的换成空。
--   型号本身（AirDefs.get 不带键：服务器出生时 Air.lua newAircraft）按这一型所有版本的并集放行（存挂载时已经按那一版查过了）；
--   带键取的那一版按它自己的挂点表
function AirDefs.cleanLoad(d, load)
  local out = {}
  for i, s in ipairs(d.st or {}) do
    local w = (type(load) == "table") and load[i] or nil
    local opts = (d.stAny and d.stAny[i]) or s.opts
    out[i] = (type(w) == "string" and table.find(opts, w)) and w or false
  end
  return out
end
-- 挂载里有哪几种武器（按出现顺序；1 号武器位是航炮）
function AirDefs.groups(d, load)
  local out, seen = {}, {}
  if d.gun then table.insert(out, d.gun) seen[d.gun] = true end
  for _, s in ipairs(d.st or {}) do
    local w = load[s.i]
    if w and not seen[w] and not (AirDefs.W[w] and AirDefs.W[w].kind == "tank") then table.insert(out, w) seen[w] = true end   -- 副油箱不是武器
  end
  return out
end

---------------------------------------------------------------- 燃油（用户：增加油量这个东西）

-- 内油：按「军用推力（油门 100、不开加力）一直开能飞几秒」算，直升机按满速爬升算（一局 30 分钟：战斗机满内油军推八九分钟、
--   一直开加力四分钟、巡航十七分钟上下，一局里要回去加一两次油；侧卫系、F-35 内油多一点，无人机、轰炸机能飞一整局）
local FUEL = { j20 = 520, j35 = 480, j15t = 540, j16 = 600, j11 = 640, j10 = 460, j36 = 760, j8 = 520, su15 = 660, j6 = 380, f22 = 500, f35 = 500, f16 = 460, f15 = 620, f14 = 700,
  a10c = 600, h6k = 1300, b2 = 1600,
  gj11 = 1200, gj2 = 2400, mq9 = 2400, ah64e = 600, z20 = 720, uh60 = 720, ch47 = 900 }
function AirDefs.fuelCap(d) return d.fuel or FUEL[d.id] or 360 end
-- 每秒烧掉内油的几成：油门越小越省（慢车也烧一点），加力推满是军用推力的 2.2 倍；
--   直升机：旋翼没转起来不烧，地上慢车三成，天上悬停六成，爬升（col 是升降杆 −1～1）、飞得快再多烧（spd 是速度 / 最大速度）
function AirDefs.burn(d, thr, col, rpm, spd, ground)
  local cap = AirDefs.fuelCap(d)
  if d.kind == "heli" then
    if (rpm or 0) < 30 then return 0 end
    if ground then return 0.3 / cap end
    return (0.6 + 0.25 * math.clamp(col or 0, 0, 1) + 0.15 * math.clamp(spd or 0, 0, 1)) / cap
  end
  local t = math.clamp(thr or 0, 0, 130)
  if t > 100 then return (1 + 1.2 * (t - 100) / 30) / cap end
  return (0.12 + 0.88 * (t / 100) ^ 1.6) / cap
end
-- 巡航（油门六成 / 直升机平飞七成速度）带 f 成油（内油 + 副油箱，默认满内油）能飞几分钟：选机型的卡片、挂载界面上写
function AirDefs.fuelMin(d, f)
  local r = AirDefs.burn(d, 60, 0, 100, 0.7, false)
  return math.floor((f or 1) / math.max(r, 1e-6) / 60 + 0.5)
end
-- 出发时能选的内油（几成）：少带油轻、加速快，多带飞得久
AirDefs.FUEL_OPTS = { 0.25, 0.5, 0.75, 1 }
function AirDefs.cleanFuel(f)
  f = tonumber(f)
  if not f or f ~= f then return 1 end
  return math.clamp(f, 0.25, 1)
end
-- 重量（相对一半内油、不挂副油箱）：内油大约是战斗机起飞重量的四分之一，副油箱连油带箱子再重一成；直升机油占得少
function AirDefs.heavy(d, fuel, fuelX)
  local k = (d.kind == "heli") and 0.2 or 0.35
  return (1 + k * ((fuel or 0.5) + 1.1 * (fuelX or 0))) / (1 + k * 0.5)
end
-- 一套挂载里副油箱加几成油、加几成阻力
function AirDefs.tankFuel(d, load)
  local f, drag, n = 0, 0, 0
  for i, s in ipairs(d.st or {}) do
    local w = load and load[i] and AirDefs.W[load[i]]
    if w and w.kind == "tank" then
      local c = AirDefs.count(s, load[i])
      f += w.fuel * c
      drag += w.drag * c
      n += c
    end
  end
  return f, drag, n
end

return AirDefs
