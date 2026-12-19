--!native
--!optimize 2
-- Roblox全面大战场——坦克炮的真实外弹道和火控计算（服务器、客户端共用）
--   用户 11-22 晚（发来钢铁猛兽 M1A2 热像截图：M830 HEAT-T、1790 米，曳光弹在画面左上方）：
--     「开镜开炮炮弹从左上方落下去，符合真实物理学和火控系统」
--   真实的：初速（米 / 秒，按弹种）、重力 9.81 米 / 秒²、空气阻力（速度平方阻力 a = −k·v·|v|：每飞一米速度掉 k 倍，
--     k 按公开资料里每公里掉多少速度折出来）。1 米 = 2.8 格
--   火控（Drive.lua）：炮长激光测距 → 弹道计算机按距离、弹种算出炮要比瞄准线高多少（超高角）；炮和瞄准镜不在一处，
--     炮对准瞄准线上那个距离的点（视差）；跟踪时按瞄准线转动的角速度 × 飞行时间加提前量；没测距按战斗瞄准距离
--   为什么曳光弹在镜里从左上方来：M1 的主瞄准镜在炮的右上方，炮管比瞄准线高出超高角——弹从左边（炮口那侧）出来、
--     先升到瞄准线上方，再落到分划中心（99A 的瞄准镜在炮左边：从右上方来）
local B = {}
local S = 2.8
B.S = S
B.G = 9.81 * S   -- 真实重力（格 / 秒²）

-- 弹种：v0 初速（米 / 秒）、k 阻力系数（每米；dv/dx = −k·v）、bs 战斗瞄准距离（米，没测距时火控按它装定）、
--   tr 曳光、ce 聚能装药（破甲 / 多用途：爆反照挡破甲弹那样挡，Era.lua）、vs 打各类目标的伤害倍数（乘在炮的 vs 上）、splash 爆炸半径倍数；
--   资料：公开的弹药手册、厂家数据
B.AMMO = {
  m829a3 = { cls = "ap", name = "M829A3", sym = "SABOT", v0 = 1555, k = 3.6e-5, bs = 1200, tr = true,      -- 120 毫米尾翼稳定脱壳穿甲弹（贫铀长杆）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m830 = { cls = "heat", name = "M830 HEAT-MP-T", sym = "HEAT", v0 = 1140, k = 1.0e-4, bs = 900, tr = true, ce = true,   -- 120 毫米破甲多用途弹（截图里那种）
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  m830a1 = { cls = "mpat", name = "M830A1 MPAT", sym = "MPAT", v0 = 1410, k = 8.5e-5, bs = 900, tr = true, ce = true,    -- 120 毫米多用途反坦克弹（能打直升机）
    vs = { inf = 1.0, light = 1.3, armor = 0.85, fort = 1.2, air = 1.4 }, splash = 1.1 },
  m1028 = { cls = "can", name = "M1028 CAN", sym = "CAN", v0 = 1410, k = 1.5e-4, bs = 300, tr = false,       -- 120 毫米霰弹：1150 颗钨珠，近距离打步兵（500 米内）
    pellets = 24, coneDeg = 1.8, range = 600, pdmg = 0.12,   -- 游戏里按 24 道弹丸射线算（每道 = 一小把钨珠），锥角 ±1.8°、打 600 米
    vs = { inf = 1.6, light = 0.4, armor = 0.02, fort = 0.15, air = 0.6 } },
  m900 = { cls = "ap", name = "M900", sym = "SABOT", v0 = 1505, k = 4.0e-5, bs = 1200, tr = true,           -- 105 毫米尾翼稳定脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m456 = { cls = "heat", name = "M456 HEAT", sym = "HEAT", v0 = 1173, k = 1.0e-4, bs = 900, tr = true, ce = true,         -- 105 毫米破甲弹
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  dtc10 = { cls = "ap", name = "DTC10-125", sym = "穿甲", v0 = 1740, k = 3.4e-5, bs = 1200, tr = true,       -- 125 毫米尾翼稳定脱壳穿甲弹（99A）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  heat125 = { cls = "heat", name = "125 HEAT", sym = "破甲", v0 = 905, k = 1.0e-4, bs = 900, tr = true, ce = true,         -- 125 毫米破甲弹
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  he125 = { cls = "he", name = "125 HE-FRAG", sym = "榴弹", v0 = 850, k = 1.0e-4, bs = 800, tr = false,        -- 125 毫米杀爆弹
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.6 }, splash = 1.6 },
  -- 俄制 125 毫米（T-90M 的 2A46M-5，用户 11-24「找俄系」）：
  bm60 = { cls = "ap", name = "3BM60 Svinets-2", sym = "穿甲", v0 = 1660, k = 3.5e-5, bs = 1200, tr = true,     -- 「铅-2」贫铀长杆尾翼稳定脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  bk31 = { cls = "heat", name = "3BK31 HEAT", sym = "破甲", v0 = 915, k = 1.0e-4, bs = 900, tr = true, ce = true,   -- 串联装药破甲弹
    vs = { inf = 0.9, light = 1.3, armor = 0.95, fort = 1.3 }, splash = 1.0 },
  of26 = { cls = "he", name = "3OF26 HE-FRAG", sym = "榴弹", v0 = 850, k = 1.0e-4, bs = 800, tr = false,      -- 杀伤爆破榴弹
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.6 }, splash = 1.6 },
  -- 金属射流弹（用户 11-24 夜「再做一个金属射流弹」）：串联聚能装药破甲弹——前级先把爆反引爆，主装药炸出一股几千米每秒的铜射流
  --   往装甲里钻（穿深跟距离无关）；打中时客户端画一道白热的射流（WtHud 的 wtJet），X 光里是一道亮青白线
  jet120 = { cls = "jet", name = "120 金属射流弹", sym = "射流", v0 = 1180, k = 1.0e-4, bs = 900, tr = true, ce = true,
    vs = { inf = 0.8, light = 1.35, armor = 1.0, fort = 1.3 }, splash = 0.9 },
  jet125 = { cls = "jet", name = "125 金属射流弹", sym = "射流", v0 = 950, k = 1.0e-4, bs = 900, tr = true, ce = true,
    vs = { inf = 0.8, light = 1.35, armor = 1.0, fort = 1.3 }, splash = 0.9 },
  jet105 = { cls = "jet", name = "105 金属射流弹", sym = "射流", v0 = 1180, k = 1.0e-4, bs = 900, tr = true, ce = true,
    vs = { inf = 0.8, light = 1.35, armor = 0.95, fort = 1.3 }, splash = 0.9 },
  -- beam = true：激光驾束（12-04）——制导光束一直指着瞄准线，线上带激光告警的车会响（Armor.lua G.laserLine；战雷论坛实测：
  --   旋风、9M120-1、炮射导弹都触发激光告警，有线 / 无线电指令的不触发）
  -- 炮射导弹（用户 11-25「全部都做」⑥）：9M119M「反射」——从 125 炮里打出去，激光驾束（这里按炮长瞄准线导引，同 Armor.lua G.atgmStep），
  --   350 米 / 秒、5 公里、串联破甲约 850 毫米；cls atgm：Armor.lua 开火时发导弹，不按炮弹的弹道
  refleks = { cls = "atgm", beam = true, name = "9M119M Refleks", sym = "导弹", v0 = 350, k = 0, bs = 900, tr = false, ce = true, range = 5000, turn = 2.2,
    vs = { inf = 0.8, light = 1.3, armor = 1.0, fort = 1.2 }, splash = 1.0 },
  -- 科技树换真模型的几型车（用户 11-25「需要模型自己找」）按真车的弹：
  bm42 = { cls = "ap", name = "3BM42 Mango", sym = "穿甲", v0 = 1715, k = 3.6e-5, bs = 1200, tr = true,      -- T-80U：「芒果」钨合金长杆尾翼稳定脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  bm15 = { cls = "ap", name = "3BM15", sym = "穿甲", v0 = 1785, k = 4.4e-5, bs = 1200, tr = true,           -- T-64A：钢弹体 + 碳化钨弹芯的尾翼稳定脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  bm22 = { cls = "ap", name = "3BM22 Zakolka", sym = "穿甲", v0 = 1710, k = 4.0e-5, bs = 1200, tr = true,    -- T-80B：「别针」尾翼稳定脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  bk18m = { cls = "heat", name = "3BK18M HEAT", sym = "破甲", v0 = 905, k = 1.0e-4, bs = 900, tr = true, ce = true,   -- 125 毫米破甲弹
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  dm53 = { cls = "ap", name = "DM53", sym = "KE", v0 = 1750, k = 3.4e-5, bs = 1200, tr = true,               -- 豹 2A6（L/55）：钨合金长杆，德军火控上动能弹记作 KE
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  dm33 = { cls = "ap", name = "DM33", sym = "KE", v0 = 1650, k = 3.8e-5, bs = 1200, tr = true,               -- 豹 2A4（L/44）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  dm43 = { cls = "ap", name = "DM43", sym = "KE", v0 = 1690, k = 3.6e-5, bs = 1200, tr = true,               -- 豹 2A5（L/44，12-02 平衡）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  t10ap = { cls = "ap", name = "Type 10 APFSDS", sym = "APFSDS", v0 = 1700, k = 3.5e-5, bs = 1200, tr = true,  -- 10 式（日本制钢所 L/44，12-02 平衡）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  dm12 = { cls = "heat", name = "DM12 HEAT-MP", sym = "MZ", v0 = 1140, k = 1.0e-4, bs = 900, tr = true, ce = true,   -- 120 毫米多用途破甲弹（MZ = 多用途）
    vs = { inf = 1.0, light = 1.3, armor = 0.85, fort = 1.2 }, splash = 1.1 },
  dm13 = { cls = "ap", name = "DM13 APDS", sym = "KE", v0 = 1426, k = 7.0e-5, bs = 1000, tr = true,          -- 豹 1：105 毫米脱壳穿甲弹（不是尾翼稳定的，掉速快）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  dm33l7 = { cls = "ap", name = "DM33 (105)", sym = "KE", v0 = 1455, k = 4.2e-5, bs = 1200, tr = true,       -- 豹 1A5：105 毫米尾翼稳定脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  dm12h = { cls = "heat", name = "DM12 HEAT", sym = "HL", v0 = 1173, k = 1.0e-4, bs = 900, tr = true, ce = true,   -- 105 毫米破甲弹（M456 的德国版，HL = 空心装药）
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  m833 = { cls = "ap", name = "M833", sym = "SABOT", v0 = 1494, k = 4.0e-5, bs = 1200, tr = true,            -- M60A3：105 毫米贫铀尾翼稳定脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m392 = { cls = "ap", name = "M392A2 APDS", sym = "SABOT", v0 = 1478, k = 7.0e-5, bs = 1000, tr = true,     -- M60A1：105 毫米脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m409 = { cls = "heat", name = "M409 HEAT-MP", sym = "HEAT", v0 = 683, k = 1.4e-4, bs = 700, tr = true, ce = true,   -- M551：152 毫米多用途破甲弹，初速低、弹道弯
    vs = { inf = 1.1, light = 1.3, armor = 0.9, fort = 1.4 }, splash = 1.3 },
  -- KPz 70 的 152 毫米 XM150（11-28）：
  xm578 = { cls = "ap", name = "XM578 APFSDS", sym = "穿甲", v0 = 1480, k = 5.0e-5, bs = 1200, tr = true,        -- 钨芯尾翼稳定脱壳穿甲弹（六十年代）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  -- T-34-85 的 85 毫米 ZiS-S-53（11-28）：
  br365 = { cls = "ap", name = "BR-365 APHE", sym = "穿甲", v0 = 792, k = 1.2e-4, bs = 1000, tr = true,             -- 钝头被帽穿甲弹，带一点装药
    vs = { inf = 0.7, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.9 },
  br365p = { cls = "ap", name = "BR-365P APCR", sym = "次口径", v0 = 1050, k = 1.6e-4, bs = 1000, tr = true,        -- 次口径（钨芯）：近处穿得深，掉速快
    vs = { inf = 0.5, light = 1.0, armor = 1.1, fort = 0.7 }, splash = 0.5 },
  o365 = { cls = "he", name = "O-365K HE-FRAG", sym = "榴弹", v0 = 793, k = 1.1e-4, bs = 800, tr = false,            -- 85 毫米杀爆榴弹
    vs = { inf = 1.3, light = 1.0, armor = 0.5, fort = 1.5 }, splash = 1.4 },
  -- SU-100 的 100 毫米 D-10S（11-28）：五十年代随车带来的 BR-412 尖头穿甲榴弹
  br412 = { cls = "ap", name = "BR-412 APHE", sym = "穿甲", v0 = 895, k = 1.15e-4, bs = 1000, tr = true,             -- 尖头穿甲榴弹，带一点装药
    vs = { inf = 0.7, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 1.0 },
  -- 59 式 / 69-II 式的 100 毫米线膛炮（11-26）：
  br412d = { cls = "ap", name = "BR-412D APBC", sym = "穿甲", v0 = 887, k = 1.1e-4, bs = 1000, tr = true,            -- 59 式：钝头被帽穿甲弹（全口径，掉速快）
    vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.8 },
  bk5m = { cls = "heat", name = "BK-5M HEAT", sym = "破甲", v0 = 900, k = 1.0e-4, bs = 900, tr = true, ce = true,      -- 100 毫米破甲弹
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  of412 = { cls = "he", name = "OF-412 HE-FRAG", sym = "榴弹", v0 = 900, k = 1.0e-4, bs = 800, tr = false,             -- 100 毫米杀爆榴弹
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.6 }, splash = 1.5 },
  apfsds69 = { cls = "ap", name = "100mm APFSDS", sym = "穿甲", v0 = 1415, k = 4.4e-5, bs = 1200, tr = true,           -- 69-II 式：尾翼稳定脱壳穿甲弹
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  -- 11-27 拆开重叠的版本（用户「把重叠的版本拆开（M1A2 / SEP / SEPv3 等）」「各维度还原一致」）：M1 一族按年代各打各的弹
  --   初速：M829 1670、M829A1 1575、M829A2 1680 米 / 秒（公开的弹药手册）；M774、M735、M829A4 没有公开的准数，按同类估；阻力系数照同类长杆
  m774 = { cls = "ap", name = "M774", sym = "SABOT", v0 = 1508, k = 4.2e-5, bs = 1200, tr = true,          -- M1（1980）：105 毫米贫铀尾翼稳定脱壳穿甲弹（初速估）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m735 = { cls = "ap", name = "M735", sym = "SABOT", v0 = 1501, k = 4.2e-5, bs = 1200, tr = true,          -- 105 毫米钨合金尾翼稳定脱壳穿甲弹（1978：M1、M60A1 RISE；初速估）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m829 = { cls = "ap", name = "M829", sym = "SABOT", v0 = 1670, k = 3.8e-5, bs = 1200, tr = true,          -- 120 毫米第一代贫铀长杆（1985）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m829a1 = { cls = "ap", name = "M829A1", sym = "SABOT", v0 = 1575, k = 3.6e-5, bs = 1200, tr = true,      -- 「银弹」（1988 定型，海湾战争）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m829a2 = { cls = "ap", name = "M829A2", sym = "SABOT", v0 = 1680, k = 3.6e-5, bs = 1200, tr = true,      -- 1994 年起（复合材料弹托，杆更长）
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  m829a4 = { cls = "ap", name = "M829A4", sym = "SABOT", v0 = 1555, k = 3.5e-5, bs = 1200, tr = true,      -- 2015 年起，要弹药数据链（ADL：SEPv3）；初速没公开，估
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  -- 豹 2A0（1979）：120 毫米第一代尾翼稳定脱壳穿甲弹 DM13（钨合金；键名带 l44，105 毫米的 dm13 已经占了；初速估）
  dm13l44 = { cls = "ap", name = "DM13 (120)", sym = "KE", v0 = 1650, k = 3.8e-5, bs = 1200, tr = true,
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  -- 96 式（1997）、96A / 99 式（2001～）的 125 毫米尾翼稳定脱壳穿甲弹（DTC10 是 99A / 96B 才有的）：公开资料只有个大概，初速、阻力都是估的
  dtw125 = { cls = "ap", name = "DTW-125 I", sym = "穿甲", v0 = 1730, k = 3.8e-5, bs = 1200, tr = true,
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  dtw125b = { cls = "ap", name = "DTW-125 II", sym = "穿甲", v0 = 1760, k = 3.6e-5, bs = 1200, tr = true,
    vs = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }, splash = 0.6 },
  -- BMPT 的 2A42 30 毫米（战雷维基 ussr_bmpt，用户 11-29「你根据战雷资料把bmpt功能都实现哈」）：弹带里一发一发轮着的弹（belt 的成员）；
  --   穿深照战雷（WtDamage.AMMO 同名）：3UBR6 风帽穿甲曳光 65 / 44 毫米（10 / 1000 米）、3UBR8 脱壳穿甲 82 / 75、榴弹 8；初速照真弹
  ubr6 = { cls = "ap", name = "3UBR6 APBC-T", sym = "AP", v0 = 970, k = 2.7e-4, bs = 1000, tr = true,
    vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.8 }, splash = 0.3 },
  ubr8 = { cls = "ap", sub = "ds", name = "3UBR8 APDS", sym = "APDS", v0 = 1120, k = 6.5e-5, bs = 1200, tr = false,
    vs = { inf = 0.5, light = 1.1, armor = 1.15, fort = 0.7 }, splash = 0.25 },
  uof8 = { cls = "he", name = "3UOF8 HEF-I", sym = "HE", v0 = 960, k = 3.0e-4, bs = 900, tr = false,
    vs = { inf = 1.4, light = 1.0, armor = 0.3, air = 1.3, fort = 1.2 }, splash = 1.2 },
  uor6 = { cls = "he", name = "3UOR6 HEF-T", sym = "HE", v0 = 960, k = 3.0e-4, bs = 900, tr = true,
    vs = { inf = 1.3, light = 1.0, armor = 0.3, air = 1.3, fort = 1.1 }, splash = 1.1 },
  uof8pd = { cls = "he", name = "30 mm HE-TF", sym = "HE", v0 = 960, k = 3.0e-4, bs = 900, tr = true,
    vs = { inf = 1.6, light = 1.0, armor = 0.3, air = 1.5, fort = 1.3 }, splash = 1.35 },
  -- 12-16 二战的坦克炮（用户「你把坦克从2战开始吧 每个系」）：初速、弹重照公开资料；掉速系数 k 从各距离的穿深反推（估，同 WtShells 的 drag_fit 思路）；
  --   伤害倍数照同类弹。WtDamage.AMMO 里有同名的穿深表（tab）
  -- 45 毫米 20-K（T-26）
  br240 = { cls = "ap", kind = "aphe", name = "BR-240 APHE", sym = "穿甲", v0 = 760, k = 2.7e-4, bs = 1000, tr = true,
    vs = { inf = 0.7, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.7 },
  o240 = { cls = "he", kind = "hefrag", name = "O-240 HE-FRAG", sym = "榴弹", v0 = 335, k = 2.6e-4, bs = 800, tr = false,
    vs = { inf = 1.2, light = 1.0, armor = 0.4, fort = 1.2 }, splash = 0.9 },
  br240p = { cls = "ap", kind = "apcr", name = "BR-240P APCR", sym = "次口径", v0 = 985, k = 6.0e-4, bs = 1000, tr = true,
    vs = { inf = 0.5, light = 1.0, armor = 1.1, fort = 0.7 }, splash = 0.4 },
  -- 5 厘米 KwK 39 L/60（III 号 J）
  pzgr39_50 = { cls = "ap", kind = "apcbc", name = "PzGr 39", sym = "AP", v0 = 835, k = 2.2e-4, bs = 1000, tr = true,
    vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.7 },
  sprgr38_50 = { cls = "he", kind = "hefrag", name = "Sprgr 38", sym = "HE", v0 = 550, k = 2.4e-4, bs = 800, tr = false,
    vs = { inf = 1.3, light = 1.0, armor = 0.4, fort = 1.3 }, splash = 1.0 },
  pzgr40_50 = { cls = "ap", kind = "apcr", name = "PzGr 40", sym = "AP", v0 = 1180, k = 4.1e-4, bs = 1000, tr = true,
    vs = { inf = 0.5, light = 1.0, armor = 1.1, fort = 0.7 }, splash = 0.4 },
  -- 57 毫米九七式短炮（九七式中战车）：初速只有 349 米 / 秒，弹道很弯
  t1aphe57 = { cls = "ap", kind = "aphe", name = "Type 1 APHE", sym = "AP", v0 = 349, k = 1.6e-4, bs = 800, tr = true,
    vs = { inf = 0.8, light = 1.1, armor = 0.9, fort = 1.0 }, splash = 0.8 },
  t90he57 = { cls = "he", kind = "hefrag", name = "Type 90 HE", sym = "HE", v0 = 349, k = 1.6e-4, bs = 800, tr = false,
    vs = { inf = 1.3, light = 1.0, armor = 0.4, fort = 1.3 }, splash = 1.0 },
  t3heat57 = { cls = "heat", kind = "heat", ce = true, name = "Type 3 HEAT", sym = "HEAT", v0 = 349, k = 1.6e-4, bs = 700, tr = true,
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.2 }, splash = 0.9 },
  -- 75 毫米 M3（M4 谢尔曼、M4A4）
  m61apcbc = { cls = "ap", kind = "apcbc", name = "M61", sym = "AP", v0 = 618, k = 1.8e-4, bs = 1000, tr = true,
    vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.8 },
  m48he = { cls = "he", kind = "hefrag", name = "M48", sym = "HE", v0 = 463, k = 1.6e-4, bs = 800, tr = false,
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.5 }, splash = 1.2 },
  m72ap = { cls = "ap", kind = "ap", name = "M72", sym = "AP", v0 = 619, k = 2.5e-4, bs = 1000, tr = true,
    vs = { inf = 0.5, light = 1.1, armor = 1.0, fort = 0.8 }, splash = 0.5 },
  -- 7.5 厘米 KwK 40 L/48（IV 号 H）
  pzgr39_75 = { cls = "ap", kind = "apcbc", name = "PzGr 39", sym = "AP", v0 = 750, k = 2.0e-4, bs = 1000, tr = true,
    vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.8 },
  sprgr34_75 = { cls = "he", kind = "hefrag", name = "Sprgr 34", sym = "HE", v0 = 550, k = 1.6e-4, bs = 800, tr = false,
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.5 }, splash = 1.2 },
  pzgr40_75 = { cls = "ap", kind = "apcr", name = "PzGr 40", sym = "AP", v0 = 930, k = 3.6e-4, bs = 1000, tr = true,
    vs = { inf = 0.5, light = 1.0, armor = 1.1, fort = 0.7 }, splash = 0.4 },
  hlgr38b = { cls = "heat", kind = "heat", ce = true, name = "Hl.Gr 38B", sym = "HEAT", v0 = 450, k = 1.4e-4, bs = 700, tr = true,
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  -- 75 毫米三式战车炮（三式中战车）
  t1aphe75 = { cls = "ap", kind = "aphe", name = "Type 1 APHE", sym = "AP", v0 = 680, k = 2.3e-4, bs = 1000, tr = true,
    vs = { inf = 0.7, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.9 },
  t90he75 = { cls = "he", kind = "hefrag", name = "Type 90 HE", sym = "HE", v0 = 680, k = 1.6e-4, bs = 800, tr = false,
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.5 }, splash = 1.2 },
  t2heat75 = { cls = "heat", kind = "heat", ce = true, name = "Type 2 HEAT", sym = "HEAT", v0 = 520, k = 1.4e-4, bs = 700, tr = true,
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  -- 76.2 毫米 F-34（T-34）/ ZiS-5（KV-1）：同一套弹
  br350a = { cls = "ap", kind = "aphe", name = "BR-350A APHE", sym = "穿甲", v0 = 662, k = 1.8e-4, bs = 1000, tr = true,
    vs = { inf = 0.7, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.9 },
  of350m = { cls = "he", kind = "hefrag", name = "OF-350M HE-FRAG", sym = "榴弹", v0 = 680, k = 1.6e-4, bs = 800, tr = false,
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.5 }, splash = 1.2 },
  br350b = { cls = "ap", kind = "aphebc", name = "BR-350B APHEBC", sym = "穿甲", v0 = 655, k = 1.6e-4, bs = 1000, tr = true,
    vs = { inf = 0.7, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.9 },
  br350p = { cls = "ap", kind = "apcr", name = "BR-350P APCR", sym = "次口径", v0 = 965, k = 4.3e-4, bs = 1000, tr = true,
    vs = { inf = 0.5, light = 1.0, armor = 1.1, fort = 0.7 }, splash = 0.4 },
  -- 8.8 厘米 KwK 36 L/56（虎式）
  pzgr39_88 = { cls = "ap", kind = "apcbc", name = "PzGr 39", sym = "AP", v0 = 773, k = 1.25e-4, bs = 1000, tr = true,
    vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.9 },
  sprgr_88 = { cls = "he", kind = "hefrag", name = "Sprgr L/4.5", sym = "HE", v0 = 820, k = 1.4e-4, bs = 800, tr = false,
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.6 }, splash = 1.4 },
  pzgr40_88 = { cls = "ap", kind = "apcr", name = "PzGr 40", sym = "AP", v0 = 930, k = 3.0e-4, bs = 1000, tr = true,
    vs = { inf = 0.5, light = 1.0, armor = 1.1, fort = 0.7 }, splash = 0.4 },
  hlgr39 = { cls = "heat", kind = "heat", ce = true, name = "Hl.Gr 39", sym = "HEAT", v0 = 600, k = 1.3e-4, bs = 700, tr = true,
    vs = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }, splash = 1.0 },
  -- 90 毫米 M3（M26 潘兴）
  m82apcbc = { cls = "ap", kind = "apcbc", name = "M82", sym = "AP", v0 = 853, k = 1.6e-4, bs = 1000, tr = true,
    vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.9 },
  m71he = { cls = "he", kind = "hefrag", name = "M71", sym = "HE", v0 = 823, k = 1.3e-4, bs = 800, tr = false,
    vs = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.6 }, splash = 1.4 },
  m304hvap = { cls = "ap", kind = "apcr", name = "M304 HVAP", sym = "HVAP", v0 = 1021, k = 2.7e-4, bs = 1000, tr = true,
    vs = { inf = 0.5, light = 1.0, armor = 1.1, fort = 0.7 }, splash = 0.4 },
  -- 弹带（cls belt）：belt 按顺序一发一发轮（Armor.lua 开火时挑这一发是哪种）；初速、阻力照带里第一种（火控按它算超高角）
  b30def = { cls = "belt", name = "Default", belt = { "ubr6", "uof8" }, v0 = 970, k = 2.7e-4, bs = 1000, tr = true },
  b30hei = { cls = "belt", name = "30 mm HEI", belt = { "uof8", "uof8", "uof8", "ubr6" }, v0 = 960, k = 3.0e-4, bs = 900, tr = true },
  b30apt = { cls = "belt", name = "30 mm AP-T", belt = { "ubr6", "ubr6", "ubr6", "uor6" }, v0 = 970, k = 2.7e-4, bs = 1000, tr = true },
  b30heipd = { cls = "belt", name = "30 mm HEI-PD", belt = { "uof8pd", "uof8pd", "uof8pd", "uof8pd" }, v0 = 960, k = 3.0e-4, bs = 900, tr = true },
  b30apds = { cls = "belt", name = "30 mm APDS", belt = { "ubr8", "ubr8", "ubr8", "ubr8", "uor6" }, v0 = 1120, k = 6.5e-5, bs = 1200, tr = true },
  -- 9M120「攻击-T」（BMPT 两侧的发射筒，战雷：4 发、两发之间 0.6 秒、发射俯仰 −5°～+25°）：9M120-1 串联破甲 800 毫米；
  --   9M120-1F 温压（ATGM-HE）：穿深 55 毫米、爆炸半径大，打步兵、工事、轻车
  m120 = { cls = "atgm", beam = true, name = "9M120-1", sym = "ATGM", v0 = 500, k = 0, bs = 1500, ce = true, range = 5800, turn = 2.0,
    vs = { inf = 0.8, light = 1.3, armor = 1.0, fort = 1.2 }, splash = 1.0 },
  m120f = { cls = "atgm", beam = true, name = "9M120-1F", sym = "ATGM-HE", v0 = 500, k = 0, bs = 1500, range = 5800, turn = 2.0, hef = true,
    vs = { inf = 2.0, light = 1.4, armor = 0.45, fort = 2.2 }, splash = 4.5 },
}
-- 每门炮能打的弹（第一个是默认），以及车里炮长控制面板上的弹种键（InteriorScreens 的 gcdp 页）对到哪种弹
B.GUN = {
  gun120 = { "m829a3", "m830", "m830a1", "m1028", "jet120" },   -- M1A2 SEPv2：没有弹药数据链（ADL），打不了 AMP、M829A4（要 SEPv3）
  gun125 = { "dtc10", "heat125", "he125", "jet125" },
  gun125r = { "bm60", "bk31", "of26", "refleks", "jet125" },   -- T-90M：3BM60、3BK31、3OF26（炮射导弹 9M119M「反射」游戏里没有）
  gun105 = { "m900", "m456", "jet105" },
  gun125u = { "bm42", "bk18m", "of26", "refleks", "jet125" },    -- T-80U（9M119「反射」炮射导弹游戏里没有）
  gun125b = { "bm22", "bk18m", "of26", "jet125" },    -- T-80B、T-64B
  gun125a = { "bm15", "bk18m", "of26", "jet125" },    -- T-64A
  gun120l55 = { "dm53", "dm12", "jet120" },           -- 豹 2A6
  gun120l44 = { "dm33", "dm12", "jet120" },           -- 豹 2A4
  gun120l44a5 = { "dm43", "dm12", "jet120" },         -- 豹 2A5（12-02 平衡：原来同 2A4 打 DM33）
  gun120t10 = { "t10ap", "dm12", "jet120" },          -- 10 式（12-02 平衡：原来借豹 2A4 的炮）
  gun105l7 = { "dm13", "dm12h", "jet105" },           -- 豹 1
  gun105a5 = { "dm33l7", "dm12h", "jet105" },         -- 豹 1A5
  gun105m68 = { "m833", "m456", "jet105" },           -- M60A3
  gun105m60 = { "m392", "m456", "jet105" },           -- M60A1
  gun152 = { "m409" },                                 -- M551（MGM-51 导弹游戏里没有）
  gun152k70 = { "xm578", "m409" },                   -- KPz 70：XM578 尾翼稳定脱壳穿甲弹、M409 多用途破甲弹
  gun85 = { "br365", "o365", "br365p" },             -- T-34-85（引进）：穿甲、榴弹，第三种次口径（研究得到）
  gun100d = { "br412d", "bk5m", "of412" },            -- 59 式
  gun100s = { "br412", "of412", "br412d" },            -- SU-100（引进）：尖头穿甲榴弹、榴弹，第三种钝头被帽穿甲弹（研究得到）
  gun100d69 = { "apfsds69", "bk5m", "of412" },        -- 69-II 式
  -- 11-27 拆开重叠的版本：M1 一族照年代。弹种顺序照全工程的约定（审查第 3 条）：{ 原厂穿甲, 破甲 / 多用途, 榴弹 / MPAT / 霰弹, 旧穿甲…, 射流 }——
  --   科技树改装只研究得到第二、第三种（WtMods 的 ammo2 / ammo3），所以第二种放破甲弹，同族更老的穿甲弹放在后面（研究不到也不亏）
  gun105m1 = { "m774", "m456", "m735", "jet105" },             -- M1（1980，M68A1）：M833 是 IPM1 那年才有
  gun105ip = { "m833", "m456", "m774", "jet105" },             -- IPM1（1984）：M833 贫铀
  gun120a1 = { "m829", "m830", "m829a1", "jet120" },           -- 科技树的 M1A1（1985，M256）：M829、M830，第三种 M829A1（1988 年起）
  gun120hc = { "m829a1", "m830", "m829", "jet120" },           -- M1A1 HC（1988，M256）：M830A1 MPAT 1993 年起才有
  gun120a2 = { "m829a1", "m830", "m830a1", "jet120" },         -- M1A2（1992）：M829A2 1994 年起
  gun120sep = { "m829a2", "m830", "m830a1", "jet120" },        -- M1A2 SEP（2000）：M829A3 2003 年起
  gun120sep3 = { "m829a4", "m830a1", "m1028", "m829a3", "jet120" },   -- M1A2 SEPv3：弹药数据链（ADL）打 M829A4（AMP XM1147 游戏里没有）；M829A3 研究不到（第四种）
  -- M60A1 RISE（1977，M68）：M735 钨合金尾翼稳定脱壳穿甲弹（M833 是 M60A3 的）。同 M60 / M60A1 / M60A3 那两门炮三种弹、射流排第三（研究得到）——
  --   11-27 二审：原来第三种放 M392、射流排第四，研究满以后 RISE 是 M60 一族唯一拿不到射流的（M60 / M60A1 / M60A3 760、RISE 只有 M456 的 430：
  --   拆之前它借 M60A1 的 gun105m60，射流研究得到）；M392 是 M60A1 原厂的老弹，比 M735 弱，第四种本来就研究不到，去掉
  gun105m60r = { "m735", "m456", "jet105" },
  gun120l44a0 = { "dm13l44", "dm12", "jet120" },               -- 豹 2A0（Rh-120 L/44）：DM13、DM12（DM33 1987 年起）
  gun125c96 = { "dtw125", "heat125", "he125", "jet125" },      -- 96 式（ZPT-98）：DTW-125 I 型
  gun125c99 = { "dtw125b", "heat125", "he125", "jet125" },     -- 96A、99 式（ZPT-98）：DTW-125 II 型
  gun125m2 = { "bm42", "bk31", "of26", "refleks", "jet125" },  -- T-90A（2A46M-2）：3BM42「芒果」、3BK31、3OF26、9M119M「反射」（3BM60 是 T-90M 的）
  -- 12-16 二战的坦克炮：原厂穿甲、榴弹、破甲 / 次口径（这几辆战雷资料没有，改装树是通用排法，弹不用研究，表里的都能带）
  gun45 = { "br240", "o240", "br240p" },                  -- T-26：20-K 45 毫米
  gun50l60 = { "pzgr39_50", "sprgr38_50", "pzgr40_50" },  -- III 号 J：5 厘米 KwK 39 L/60
  gun57t97 = { "t1aphe57", "t90he57", "t3heat57" },       -- 九七式中战车：57 毫米九七式短炮
  gun75m3 = { "m61apcbc", "m48he", "m72ap" },             -- M4 谢尔曼、M4A4：75 毫米 M3
  gun75l48 = { "pzgr39_75", "sprgr34_75", "hlgr38b", "pzgr40_75" },   -- IV 号 H：7.5 厘米 KwK 40 L/48
  gun75t3 = { "t1aphe75", "t90he75", "t2heat75" },        -- 三式中战车：75 毫米三式战车炮
  gun76f34 = { "br350a", "of350m", "br350b", "br350p" },  -- T-34（1942）：76.2 毫米 F-34
  gun76zis5 = { "br350a", "of350m", "br350b", "br350p" }, -- KV-1：76.2 毫米 ZiS-5（同 F-34 的弹道）
  gun88kwk36 = { "pzgr39_88", "sprgr_88", "hlgr39", "pzgr40_88" },   -- 虎式：8.8 厘米 KwK 36 L/56
  gun90m3 = { "m82apcbc", "m71he", "m304hvap" },          -- M26 潘兴：90 毫米 M3
  -- BMPT（11-29，战雷维基）：双联 2A42 五种弹带（默认、HEI 原厂；AP-T、HEI-PD、APDS 要研究，见 FREE）；「攻击-T」两种弹（9M120-1F 要研究）
  ac30x2 = { "b30def", "b30hei", "b30apt", "b30heipd", "b30apds" },
  ataka = { "m120", "m120f" },
}
---------------------------------------------------------------- 每辆车自己的弹药（12-04：照战雷那一辆车）
-- 用户 12-04「每一个坦克的改造都开一个科技树」「机制还原是基础」：每辆车的每门炮打哪几种弹、哪几种原厂就有、哪几种要研究，照战雷那辆车的弹药表
--   （WtShells.lua：tools/wt/modtrees.py 从战雷官方维基的车型页生成）。上面 B.GUN 是老的「按炮」的表：没有对应战雷车型的、老模式里的车接着用它；
--   有对应车型的看 B.gunList(wid, 车 id)。弹的初速、名字、弹种照战雷资料卡盖到 B.AMMO 上；表里原来没有的弹按弹种的模板补一份
--   （对各类目标的伤害倍数战雷没有公开对应的数：估，照同类弹。阻力系数：动能弹 12-04 起从战雷的穿深表反推——WtShells 的 k；
--     破甲弹、榴弹反推不出来，还是照同类弹估）。
local WS = require(game:GetService("ReplicatedStorage"):WaitForChild("WtShells"))
B.WS = WS
B.GUN0 = table.clone(B.GUN)   -- 手写的那张（tools/wt/dump_ours.lua 导出对照用）
local VS_KE = { inf = 0.55, light = 1.0, armor = 1.1, fort = 0.8 }
local VS_HEAT = { inf = 0.9, light = 1.3, armor = 0.9, fort = 1.3 }
local VS_HE = { inf = 1.4, light = 1.0, armor = 0.5, fort = 1.6 }
-- 战雷写的弹种 → 模板（kind：界面上写的弹种，Lang 的 ammo.t.<kind>）
local TPL = {
  APFSDS = { cls = "ap", sub = "fs", kind = "apfsds", k = 3.6e-5, bs = 1200, tr = true, vs = VS_KE, splash = 0.6 },
  APDS = { cls = "ap", sub = "ds", kind = "apds", k = 7.0e-5, bs = 1000, tr = true, vs = VS_KE, splash = 0.6 },
  APCR = { cls = "ap", kind = "apcr", k = 1.6e-4, bs = 1000, tr = true, vs = { inf = 0.5, light = 1.0, armor = 1.1, fort = 0.7 }, splash = 0.5 },
  APHE = { cls = "ap", kind = "aphe", k = 1.15e-4, bs = 1000, tr = true, vs = { inf = 0.7, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 1.0 },
  APHEBC = { cls = "ap", kind = "aphebc", k = 1.1e-4, bs = 1000, tr = true, vs = { inf = 0.7, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 1.0 },
  APCBC = { cls = "ap", kind = "apcbc", k = 1.1e-4, bs = 1000, tr = true, vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.9 }, splash = 0.8 },
  HEATFS = { cls = "heat", kind = "heatfs", ce = true, k = 1.0e-4, bs = 900, tr = true, vs = VS_HEAT, splash = 1.0 },
  HEAT = { cls = "heat", kind = "heat", ce = true, k = 1.4e-4, bs = 700, tr = true, vs = VS_HEAT, splash = 1.0 },
  ["HEAT MP"] = { cls = "mpat", kind = "mpat", ce = true, k = 8.5e-5, bs = 900, tr = true, vs = { inf = 1.0, light = 1.3, armor = 0.85, fort = 1.2, air = 1.4 }, splash = 1.1 },
  ["HE-OR"] = { cls = "heat", kind = "heor", ce = true, k = 8.5e-5, bs = 900, tr = true, vs = { inf = 1.0, light = 1.3, armor = 0.8, fort = 1.6 }, splash = 1.1 },
  HE = { cls = "he", kind = "hefrag", k = 1.0e-4, bs = 800, tr = false, vs = VS_HE, splash = 1.6 },
  ["HE-TF"] = { cls = "he", kind = "hetf", prox = true, k = 1.0e-4, bs = 800, tr = true, vs = { inf = 1.5, light = 1.0, armor = 0.5, fort = 1.4, air = 1.4 }, splash = 1.6 },
  ["HE-VT"] = { cls = "he", kind = "hevt", prox = true, k = 1.0e-4, bs = 800, tr = true, vs = { inf = 1.5, light = 1.0, armor = 0.5, fort = 1.4, air = 1.4 }, splash = 1.6 },
  HESH = { cls = "he", hesh = true, kind = "hesh", k = 1.2e-4, bs = 700, tr = true, vs = { inf = 1.2, light = 1.2, armor = 0.9, fort = 1.5 }, splash = 1.3 },
  Smoke = { cls = "he", smoke = true, kind = "smoke", k = 1.2e-4, bs = 700, tr = false, vs = { inf = 0.05, light = 0.05, armor = 0.02, fort = 0.02 }, splash = 0.3 },
  VOG = { cls = "he", kind = "hefrag", k = 6.0e-4, bs = 400, tr = false, vs = { inf = 1.3, light = 0.8, armor = 0.2, fort = 0.8 }, splash = 0.8 },
  ATGM = { cls = "atgm", kind = "atgm", k = 0, bs = 1500, ce = true, turn = 2.0, vs = { inf = 0.8, light = 1.3, armor = 1.0, fort = 1.2 }, splash = 1.0 },
  ["ATGM (tandem)"] = { cls = "atgm", kind = "atgmt", k = 0, bs = 1500, ce = true, turn = 2.0, vs = { inf = 0.8, light = 1.3, armor = 1.0, fort = 1.2 }, splash = 1.0 },
  ["ATGM-HE"] = { cls = "atgm", kind = "atgmhe", k = 0, bs = 1500, hef = true, turn = 2.0, vs = { inf = 2.0, light = 1.4, armor = 0.45, fort = 2.2 }, splash = 4.5 },
  ["ATGM-VT"] = { cls = "atgm", kind = "atgmvt", k = 0, bs = 1500, prox = true, turn = 2.0, vs = { inf = 1.8, light = 1.3, armor = 0.4, fort = 1.8, air = 1.6 }, splash = 3.2 },
  SAM = { cls = "atgm", kind = "sam", k = 0, bs = 1500, turn = 3.0, vs = { inf = 1.0, light = 1.2, armor = 0.4, fort = 0.8, air = 1.6 }, splash = 1.6 },
}
-- 弹带里的一发（战雷只给缩写）：rc 0 穿甲 / 穿甲燃烧、1 榴弹、2 脱壳穿甲、3 尾翼稳定脱壳穿甲；阻力系数按口径估（小口径掉速快）
local function beltRound(r)
  local small = (r.cal or 30) <= 25
  if r.rc == 1 then
    return { cls = "he", kind = "hefrag", k = small and 3.6e-4 or 3.0e-4, bs = 900, tr = string.find(r.ty or "", "T", 1, true) ~= nil,
      prox = (string.find(r.ty or "", "TF", 1, true) or string.find(r.ty or "", "VT", 1, true) or r.ty == "AHEAD") and true or nil,
      vs = { inf = 1.4, light = 1.0, armor = 0.3, air = 1.3, fort = 1.2 }, splash = 1.2 }
  elseif r.rc == 2 then
    return { cls = "ap", sub = "ds", kind = "apds", k = 6.5e-5, bs = 1200, tr = true, vs = { inf = 0.5, light = 1.1, armor = 1.15, fort = 0.7 }, splash = 0.25 }
  elseif r.rc == 3 then
    return { cls = "ap", sub = "fs", kind = "apfsds", k = 5.0e-5, bs = 1200, tr = true, vs = { inf = 0.5, light = 1.1, armor = 1.2, fort = 0.7 }, splash = 0.25 }
  end
  return { cls = "ap", kind = "ap", k = small and 3.2e-4 or 2.7e-4, bs = 1000, tr = true, vs = { inf = 0.6, light = 1.1, armor = 1.0, fort = 0.8 }, splash = 0.3 }
end
-- 界面上的短名（车里面板、瞄准镜角上那几个字）：按哪国的弹
local function symOf(n, kind)
  local east = string.match(n, "^[39]") or string.match(n, "^BR%-") or string.match(n, "^OF%-") or string.match(n, "^O%-") or string.match(n, "^[PO]G%-")
    or string.match(n, "^D[TY]") or string.match(n, "^GP") or string.match(n, "^HJ") or string.match(n, "^Type [1567]")
  local ke = kind == "apfsds" or kind == "apds" or kind == "apcr" or kind == "aphe" or kind == "aphebc" or kind == "apcbc" or kind == "ap"
  local heat = kind == "heatfs" or kind == "heat" or kind == "mpat" or kind == "heor"
  if kind == "atgm" or kind == "atgmt" or kind == "atgmhe" or kind == "atgmvt" then return east and "导弹" or "ATGM" end
  if kind == "smoke" then return east and "烟幕" or "SMOKE" end
  if kind == "hesh" then return "HESH" end
  if east then return ke and "穿甲" or (heat and "破甲" or "榴弹") end
  if string.match(n, "^DM") then return ke and "KE" or (heat and "MZ" or "HE") end
  if kind == "mpat" then return "MPAT" end
  if ke then return (kind == "apfsds" or kind == "apds") and "SABOT" or "AP" end
  return heat and "HEAT" or "HE"
end
for key, r in pairs(WS.A) do
  local a = B.AMMO[key]
  if r.belt then
    if not a then   -- 弹带：初速、阻力照带里第一发（火控按它算超高角）
      local f = WS.A[r.belt[1]]
      local fr = f and beltRound(f) or {}
      B.AMMO[key] = { cls = "belt", name = r.n, belt = r.belt, v0 = (f and f.v) or 1000, k = (f and f.k) or fr.k or 3.0e-4, bs = fr.bs or 1000, tr = true, wt = r }
    else
      a.wt = r   -- 原来就有的弹带（BMPT 的 2A42）：带上战雷那条弹带的数（电脑挑弹、界面上的穿深用）
    end
  elseif r.est then
    if not a then
      local t = beltRound(r)
      t.name, t.sym, t.v0, t.wt = r.ty, r.ty, r.v or 1000, r
      if r.k then t.k = r.k end   -- 掉速：从战雷那条弹带的穿深表反推的（WtShells 的 k，12-04）
      B.AMMO[key] = t
    end
  else
    local T = TPL[r.ty]
    if a then   -- 原来就有的弹：名字、初速、弹种照战雷；别的（阻力、伤害倍数、面板上的短名）不动
      a.name = r.n
      if r.v then a.v0 = r.v
      elseif a.cls == "atgm" and r.spd then
        a.v0 = r.spd
        if r.rng then a.range = r.rng * 1000 end
      end
      if T then a.kind = a.kind or ((a.cls == "mpat" or a.cls == "can") and a.cls or T.kind) end
      -- 12-04（用户「以及各种弹道 全部百分百还原战雷」）：掉速系数照战雷——从这发弹资料卡上六个距离的穿深反推的（WtShells 的 k，
      --   tools/wt/modtrees.py drag_fit）；破甲弹 / 榴弹反推不出来（穿深不随距离变），照旧用上面手写的 / 模板的
      if r.k then a.k = r.k end
      a.wt = r
    elseif T then
      local t = table.clone(T)
      t.vs = table.clone(T.vs)
      t.name = r.n
      t.sym = symOf(r.n, T.kind)
      t.v0 = r.v or r.spd or 300
      if T.cls == "atgm" then
        t.range = (r.rng or 4) * 1000
        t.beam = (r.gd == "Beam riding") or nil
        t.sym = symOf(r.n, "atgm")
      end
      if T.cls == "he" and not T.smoke and r.cal then   -- 榴弹的爆炸半径倍数按口径（估：同原来手写的几发）
        t.splash = (r.cal >= 150 and 1.8) or (r.cal >= 120 and 1.6) or (r.cal >= 100 and 1.5) or (r.cal >= 85 and 1.4) or (r.cal >= 70 and 1.2) or T.splash
        if T.kind == "hesh" then t.splash = 1.3 end
      end
      if r.k then t.k = r.k end
      t.wt = r
      B.AMMO[key] = t
    end
  end
end
-- 每门炮「这门炮可能打的所有弹」（各辆车的并起来，接在老表后面）：B.ammo(wid, key) 认弹用；哪辆车能打哪几种、顺序看 B.gunList
--   地空导弹的发射架不进这张表：换一型导弹（FIM-92E → FIM-92K、FB-10 → FB-10A）是一项改装，整架换掉，不是「两种弹挑着打」——
--   进了表的话弹药栏、配弹页、换弹键、武器测试场都会把它当成能换弹种的炮（哪一型看 B.samVar）
local function samList(list)
  for _, k in ipairs(list) do
    local r = WS.A[k]
    if not (r and r.ty == "SAM") then return false end
  end
  return #list > 0
end
for _, guns in pairs(WS.V) do
  for wid, list in pairs(guns) do
    if not samList(list) then
      local g = B.GUN[wid]
      if not g then
        g = {}
        B.GUN[wid] = g
      end
      for _, k in ipairs(list) do
        if not table.find(g, k) then table.insert(g, k) end
      end
    end
  end
end
-- 这辆车的这门炮打哪几种弹（战雷那辆车的顺序，第一种是默认）；没有对应车型的照老表
function B.gunList(wid, vid)
  local v = vid and WS.V[vid]
  return (v and v[wid]) or B.GUN[wid]
end
-- 这种弹在这辆车上要不要研究（返回改装 id；原厂就有的 nil）
function B.needMod(vid, key)
  local n = vid and WS.NEED[vid]
  return n and n[key] or nil
end
-- 研究过的弹：got 是表 { [弹] = true }，或者车上属性里那串「弹,弹,弹」（"*" = 全都有：试驾、电脑车），nil = 不限
local gotCache = {}
function B.gotSet(got)
  if type(got) ~= "string" then return got end
  local c = gotCache[got]
  if not c then
    c = {}
    for k in string.gmatch(got, "[^,]+") do c[k] = true end
    gotCache[got] = c
  end
  return c
end
-- 这辆车的这门炮现在能打的弹（原厂的 + 研究了的），顺序照 B.gunList
function B.usable(wid, vid, got)
  local list = B.gunList(wid, vid)
  if not list then return nil end
  local need = vid and WS.NEED[vid]
  got = B.gotSet(got)
  if not need or got == nil or got["*"] then return list end
  local out = {}
  for _, k in ipairs(list) do
    if not need[k] or got[k] then table.insert(out, k) end
  end
  if #out == 0 then out[1] = list[1] end
  return out
end
function B.canUse(wid, vid, got, key)
  local need = vid and WS.NEED[vid]
  got = B.gotSet(got)
  if not need or not need[key] or got == nil or got["*"] then return true end
  return got[key] == true
end
-- 这辆车这门炮的首发弹（没自己挑的时候先装哪种；战雷里是配弹页排第一的那种，玩家都把最好的穿甲弹放第一）：
--   现在能打的弹里，脱壳穿甲弹（尾翼稳定 / 旋转稳定）1000 米穿得最深的那种；没有就挑带装药的穿甲弹（穿甲爆破弹）穿得最深的；
--   再没有就是别的穿甲弹；都没有（只有破甲弹 / 榴弹的炮、机炮的弹带、导弹）照弹药表的第一种
local KE_RANK = { apfsds = 3, apds = 3, aphe = 2, aphebc = 2, apcbc = 2, ap = 1, apbc = 1, apc = 1, apcr = 1 }
function B.default(wid, vid, got)
  local u = B.usable(wid, vid, got)
  if not u then return nil end
  local best, br, bp = nil, 0, -1
  for _, k in ipairs(u) do
    local a = B.AMMO[k]
    if a and a.cls == "ap" then
      local r = KE_RANK[a.kind or ""] or ((a.sub == "fs" or a.sub == "ds") and 3) or 1
      local p = (a.wt and a.wt.tab and a.wt.tab[4]) or 0
      if r > br or (r == br and p > bp) then best, br, bp = k, r, p end
    end
  end
  return best or u[1]
end
-- 默认配弹的先后（没配过弹的车按这个顺序 5 : 3 : 2 : 1 : 1 分，Wt.lua / WtAmmo.lua）：首发弹在最前，别的照弹药表的顺序，烟幕弹排最后
function B.loadOrder(wid, vid, got)
  local u = B.usable(wid, vid, got)
  if not u then return nil end
  local d = B.default(wid, vid, got)
  local out, tail = { d }, {}
  for _, k in ipairs(u) do
    if k ~= d then
      local a = B.AMMO[k]
      if a and a.smoke then table.insert(tail, k) else table.insert(out, k) end
    end
  end
  for _, k in ipairs(tail) do table.insert(out, k) end
  return out
end
-- 地空导弹换型（12-04 照战雷：FB-10 → FB-10A、FIM-92E → FIM-92K 是一项改装）：这辆车这具发射架现在用哪一型（研究了的里面最后那型），
--   相对原厂那型的射程 / 速度 / 制导时间倍数（战雷资料卡上的数相除）。没有换型的返回 nil
function B.samVar(wid, vid, got)
  local list = vid and WS.V[vid] and WS.V[vid][wid]
  if not list or #list < 2 then return nil end
  local u = B.usable(wid, vid, got)
  local best, base = u[#u], list[1]
  if best == base then return nil end
  local r1, r0 = WS.A[best], WS.A[base]
  if not (r1 and r0) then return nil end
  return { key = best, name = r1.n, rng = (r1.rng or 1) / math.max(r0.rng or 1, 0.01), spd = (r1.spd or 1) / math.max(r0.spd or 1, 0.01),
    gt = (r1.gt or 1) / math.max(r0.gt or 1, 0.01), prox = (best == "fim92k") or nil }
end
-- 掠飞攻顶的导弹（陶 2B）：在瞄准线上方多高飞（米；真弹掠飞高度两米多，战雷里没有公开的数，估）
if B.AMMO.tow2b then B.AMMO.tow2b.ota = 2.25 end
-- 电脑开的车打什么：对装甲目标挑穿得最深的炮弹（不挑导弹、烟幕弹），别的目标照默认
function B.aiAmmo(wid, vid, hard)
  local list = B.gunList(wid, vid)
  if not list then return nil end
  if not hard then
    for _, k in ipairs(list) do
      local a = B.AMMO[k]
      if a and (a.cls == "he" or a.cls == "belt") and not a.smoke then return k end
    end
  end
  -- 先挑动能弹（1000 米处穿得最深的）；这辆车没有动能弹再挑破甲弹；都没有照默认
  --   原来就有的那几条弹带（2A42，没有战雷那条弹带的穿深表）：看带里最好的那一发——脱壳 62、普通穿甲 35 毫米（1000 米，估）
  local function score(a)
    local r = a.wt
    if r then return (r.jet and r.jet[1]) or (r.tab and r.tab[4]) or 0 end
    local s = 0
    for _, rk in ipairs(a.belt or {}) do
      local x = B.AMMO[rk]
      if x and x.cls == "ap" then s = math.max(s, (x.sub == "fs" and 82) or (x.sub == "ds" and 62) or 35) end
    end
    return s
  end
  local best, bp = nil, -1
  for pass = 1, 2 do
    for _, k in ipairs(list) do
      local a = B.AMMO[k]
      if a and (a.wt or a.belt) and not a.smoke and a.cls ~= "atgm" and a.cls ~= "he" then
        local ke = (a.cls == "ap") or (a.cls == "belt")
        if (pass == 1) == ke then
          local p = score(a)
          if p > bp then best, bp = k, p end
        end
      end
    end
    if best then break end
  end
  return best or list[1]
end

-- 原厂比「第一种」多给几种（战雷 BMPT 的弹带：默认、HEI 两条原厂就有）：能打前 nA + FREE 种
B.FREE = { ac30x2 = 1 }
-- 这门炮解锁弹种看哪一项研究（WtMods 效果表的键；没写的看 ammo「第二种弹 / 第三种弹」）：
--   用户 11-29「9M120-1F 和 AP-T 弹带共用『第二种弹』那项研究」——「攻击-T」单独看 atgm（WtMods.EXTRA.bmpt 的「9M120-1F 温压导弹」），车上属性 ModAtgm
B.RESKEY = { ataka = "atgm" }
B.RESATTR = { atgm = "ModAtgm", ammo = "ModAmmo" }
function B.resKey(wid) return B.RESKEY[wid] or "ammo" end
-- 研究到能打前 nA 种（科技树改装「第二种弹」「第三种弹」，nil 不限）时这门炮能打前几种
function B.nUse(wid, nA)
  if not nA then return nil end
  return nA + (B.FREE[wid] or 0)
end
-- 面板上的键 → 弹种：在这门炮现在能打的弹里挑跟面板上那一发同一类（cls）的——T-90M 借 99A 的面板，「穿甲」键打 3BM60；
--   M1 一族拆开以后各型的炮跟面板写死的 SEPv2 那几发不一样（M1 打 105 毫米 M774 / M456，SEPv3 是 M829A4 / M830A1 / M1028）
--   list：能打的弹（Drive.lua 按研究过的 ModAmmo、出车带了的截短的那份，G.driveAmmoList）；没给就是这门炮的整张表
--   cur：现在装定的弹——已经是这一类、这一类还有别的（科技树 M1A1 的 M829 / 第三种 M829A1）就换下一种
--   这一类一种都没有返回 nil：按了不换（11-27 二审：原来退回面板写死的那发、Drive 不认就轮到下一种——SEPv3 研究了第二种弹，
--   在 M829A4 上按 SABOT 换成了 M830A1；M1 的 MPAT / CAN 键、SEPv3 的 HEAT 键也是乱轮）
function B.panelAmmo(kind, wid, list, cur)
  local key = B.PANEL[kind]
  local a0 = key and B.AMMO[key]
  list = list or (wid and B.GUN[wid])
  if not (a0 and list) then return nil end
  local same = {}
  for _, k in ipairs(list) do
    local a = B.AMMO[k]
    if a and a.cls == a0.cls then table.insert(same, k) end
  end
  if #same == 0 and kind == "CAN" then   -- 12-04：弹药照战雷以后没有霰弹了——这个键给榴弹（SEPv3 的 M1147 多用途弹；别的型号没有榴弹照旧不换）
    for _, k in ipairs(list) do
      local a = B.AMMO[k]
      if a and a.cls == "he" and not a.smoke and not a.hesh then table.insert(same, k) end
    end
  end
  if #same == 0 then return nil end
  local i = cur and table.find(same, cur)
  return i and same[i % #same + 1] or same[1]
end
B.PANEL = { SABOT = "m829a3", HEAT = "m830", MPAT = "m830a1", CAN = "m1028",
  ap = "dtc10", heat = "heat125", he = "he125", gl = "heat125" }
B.MAXR = 8000   -- 激光测距、弹在空中最多飞的距离（米）；11-25 用户「全部都做」③：5 → 8 公里（战雷里炮弹一直飞到落地，沙海 12.7 公里见方）

-- 这门炮的这种弹（不认识的弹给默认那种）
function B.ammo(wid, key)
  local list = B.GUN[wid]
  if not list then return nil, nil end
  for _, k in ipairs(list) do if k == key then return B.AMMO[k], k end end
  return B.AMMO[list[1]], list[1]
end

-- 平射近似下的解析解（和 Ents.lua / Fx.lua 逐步积分的同一个模型：重力 + 速度平方阻力）：
--   沿弹道飞 x 米：速度 v = v0·e^(−kx)，用时 t = (e^(kx) − 1) / (k·v0)，
--   比不受重力的直线低 D = g / (2k·v0²) · ((e^(2kx) − 1) / (2k) − x)（k → 0 时就是真空里的 g·x² / (2·v0²)）
function B.flight(a, xm)
  local k, v0, g = a.k, a.v0, 9.81
  local ekx = math.exp(k * xm)
  local t = (ekx - 1) / (k * v0)
  local drop = g / (2 * k * v0 * v0) * ((ekx * ekx - 1) / (2 * k) - xm)
  return t, drop, v0 / ekx
end

-- 超高角（弧度）：打 xm 米远、瞄准线仰角 los（弧度）时炮要比瞄准线高多少（下坠只算垂直瞄准线那一份：× cos los）
function B.superElev(a, xm, los)
  if xm < 1 then return 0, 0 end
  if a.cls == "atgm" then return 0, xm / math.max(a.v0, 1) end   -- 炮射导弹（⑥）：顺着瞄准线飞，不抬炮
  local t, drop = B.flight(a, xm)
  return math.atan(drop * math.cos(los or 0) / xm), t
end

-- 游戏里用的：初速（格 / 秒）、阻力系数（每格）、重力倍数（Ents / Fx 的 GRAV = workspace.Gravity × 0.55 乘 gscale）
-- 脱壳弹（打出去炮口外面弹托几瓣飞开；用户 11-28「钢针打出去的效果跟尾烟要有区别」：钢针 = 尾翼稳定脱壳穿甲弹的长杆）：
--   fs 尾翼稳定脱壳穿甲弹（长杆，初速一千三百米以上）/ ds 旋转稳定的脱壳穿甲弹（APDS：豹 1 的 DM13、M60A1 的 M392）；全口径、次口径的没有
function B.sabotOf(a)
  if type(a) ~= "table" or a.cls ~= "ap" then return nil end
  if a.sub == "fs" or a.sub == "ds" then return a.sub end
  if string.find(a.name or "", "APDS", 1, true) then return "ds" end
  if (a.v0 or 0) >= 1300 then return "fs" end
  return nil
end

-- 弹种（界面上写的类型：Lang 的 ammo.t.<种> 全称、ammo.s.<种> 短名，按语言翻——用户 11-28「目前局内我分辨不出来弹种 这些还是根据语言改变吧
--   比如我选了中文 穿甲弹就要写上」）：
--   apfsds 尾翼稳定脱壳穿甲弹、apds 脱壳穿甲弹、apcr 硬芯穿甲弹、aphe 穿甲爆破弹、apbc 风帽穿甲弹、ap 穿甲弹、
--   heatfs 尾翼稳定破甲弹、heat 破甲弹、heatmp 多用途破甲弹、mpat 多用途反坦克弹、hefrag 高爆弹、hesh 碎甲弹、can 霰弹、atgm 反坦克导弹、jet 串联破甲弹（游戏自己的金属射流弹）
local HEAT_FS = { heat125 = true, bk31 = true, bk18m = true, bk5m = true }   -- 滑膛炮 / 尾翼稳定的破甲弹（名字里没写）
function B.kindOf(k)
  local a = (type(k) == "table") and k or B.AMMO[k]
  if type(a) ~= "table" then return nil end
  if a.kind then return a.kind end   -- 照战雷弹药表盖过的弹：弹种写明了
  local c, n = a.cls, a.name or ""
  if c == "jet" or c == "atgm" or c == "can" or c == "mpat" or c == "hesh" or c == "belt" then return c end
  if c == "he" then return "hefrag" end
  if c == "heat" then
    if a.sym == "MZ" or string.find(n, "HEAT-MP", 1, true) then return "heatmp" end
    if (type(k) == "string" and HEAT_FS[k]) or string.find(n, "HEAT-FS", 1, true) or string.find(n, "HEATFS", 1, true) then return "heatfs" end
    return "heat"
  end
  if c == "ap" then
    local sb = B.sabotOf(a)
    if sb == "fs" then return "apfsds" end
    if sb == "ds" then return "apds" end
    if string.find(n, "APCR", 1, true) or a.sym == "次口径" then return "apcr" end
    if string.find(n, "APHE", 1, true) then return "aphe" end
    if string.find(n, "APBC", 1, true) then return "apbc" end
    return "ap"
  end
  return nil
end
-- 弹的型号去掉名字后面写的类型（「BR-365 APHE」→「BR-365」：类型另外按语言写）；只剩口径的（「125 HEAT」→「125」）补上「mm」
local TYPE_WORDS = { "HEAT%-MP%-T", "HEAT%-MP", "HEAT%-FS", "HEAT%-T", "HE%-FRAG", "APFSDS%-T", "APFSDS", "APDS%-T", "APDS", "APCR", "APHE", "APBC%-T", "APBC",
  "MPAT", "HEAT", "CAN" }
function B.desig(k)
  local a = (type(k) == "table") and k or B.AMMO[k]
  local n = (type(a) == "table" and a.name) or (type(k) == "string" and k) or ""
  local out = n
  for _, w in ipairs(TYPE_WORDS) do
    local s2 = string.gsub(out, "%s+" .. w .. "$", "")
    if s2 ~= out then out = s2 break end
  end
  if string.match(out, "^%d+$") then out = out .. " mm" end
  local mm = string.match(out, "^(%d+)mm$")
  if mm then out = mm .. " mm" end
  return out
end

function B.launchArgs(a)
  return a.v0 * S, a.k / S, B.G / (workspace.Gravity * 0.55)
end

-- 打 xm 米远（米），默认弹种按这门炮：超高角、飞行时间（AI、第三人称自动测距都用这个）
function B.aimFor(wid, xm, los, key)
  local a = B.ammo(wid, key)
  if not a then return 0, 0 end
  return B.superElev(a, xm, los)
end

-- 车上机枪的弹道（12-02 晚用户「坦克机枪要有一点散步下坠且打远距离不要半路给我机枪子弹刷掉」）：
--   原来是一条直线、打 900 格（约 320 米）就到头，曳光半路就没了，也没有散布、不往下掉。现在照真弹：初速、空气阻力、重力，
--   飞到打中东西、或者飞满 maxM 米为止（7.62 毫米 1500 米、12.7 / 14.5 毫米 2000 米，曳光一路画到底）。
--   平射近似：顺着出膛方向走 s(t) = ln(1 + k·v0·t) / k 米（速度平方阻力，k 每米），竖直往下掉 ½·g·t²
--   （7.62 毫米：300 米掉 0.9 米、600 米掉 4.5 米、1000 米掉 19 米）。散布 sp：最大偏角（度），两个均匀数相加，中间密边上稀。
--   服务器、客户端用同一套：客户端随出散布先画曳光，散布发给服务器，服务器照同一条弹道判
B.MG = {
  coax = { v0 = 825, k = 9.0e-4, maxM = 1500, sp = 0.13 },   -- 7.62×54R / 7.62×51 并列机枪
  pkt = { v0 = 825, k = 9.0e-4, maxM = 1500, sp = 0.13 },
  hmg = { v0 = 860, k = 4.6e-4, maxM = 2000, sp = 0.16 },    -- 12.7 毫米（M2HB、NSVT、QJC-88）
  kpvt = { v0 = 1000, k = 3.5e-4, maxM = 2000, sp = 0.16 },  -- 14.5 毫米
}
function B.mgSpec(wid, w)
  local m = B.MG[wid]
  if m then return m end
  if type(w) == "table" and (w.snd == "mg127" or (w.dmg or 0) >= 36) then return B.MG.hmg end
  return B.MG.coax
end
local DOWN = Vector3.new(0, -1, 0)
-- 飞了 t 秒：在哪（格）、这一刻的速度（格 / 秒）
function B.mgAt(p0, u, m, t)
  local kv = m.k * m.v0
  local s = math.log(1 + kv * t) / m.k * S
  local v = m.v0 / (1 + kv * t) * S
  return p0 + u * s + DOWN * (0.5 * B.G * t * t), u * v + DOWN * (B.G * t)
end
function B.mgTmax(m) return (math.exp(m.k * m.maxM) - 1) / (m.k * m.v0) end
-- 顺着出膛方向飞 sm 米要几秒（s(t) 的反函数；AI 打提前量、客户端算子弹什么时候从耳边擦过）
function B.mgTof(m, sm) return (math.exp(m.k * math.max(0, sm)) - 1) / (m.k * m.v0) end
-- 弹带（12-06 夜，用户「机枪弹道不太还原」）：这挺枪打的第 n 发是不是曳光弹。trc 照战雷那辆车的默认弹带（VehDefs.wOf 的 trc，
--   WtMg.lua：「.T」两发一颗——PKT、M240、MG3A1、86 式；「..T」74 式三发一颗；「T..T」M2HB；「T.T.」NSVT / QJC88A；「....T」M85）。
--   没有战雷数据的（BRDM-2 的 KPVT）按大多数默认弹带两发一颗（估）
function B.mgTracer(trc, n)
  if type(trc) ~= "string" or #trc == 0 then trc = ".T" end
  local i = (math.max(1, math.floor(n or 1)) - 1) % #trc + 1
  return string.sub(trc, i, i) == "T"
end
-- 顺着弹道一段一段打射线（cast(起点, 位移) → 射线结果或 nil；前面几段短、越往后越长，弦和弧差不到半格）：
--   返回 打中的结果（没打中 nil）、飞到那里用了几秒、终点
function B.mgArc(p0, u, m, cast)
  local tMax = B.mgTmax(m)
  local t0, a, dt = 0, p0, 0.12
  while t0 < tMax - 1e-4 do
    local t1 = math.min(tMax, t0 + dt)
    local b = B.mgAt(p0, u, m, t1)
    local d = b - a
    local res = cast(a, d)
    if res then
      local L = d.Magnitude
      local f = (L > 1e-3) and math.clamp((res.Position - a).Magnitude / L, 0, 1) or 0
      return res, t0 + (t1 - t0) * f, res.Position
    end
    a, t0 = b, t1
    dt = math.min(dt * 1.5, 0.4)
  end
  return nil, tMax, a
end
-- 散布：两个小角度（弧度：枪管坐标里的左右、上下）；B.mgDir 把它加到出膛方向上
function B.mgSpread(m, rnd)
  rnd = rnd or math.random
  local s = math.rad(m.sp)
  return (rnd() + rnd() - 1) * s, (rnd() + rnd() - 1) * s
end
function B.mgDir(dir, ex, ey)
  if (ex == 0 and ey == 0) or dir.Magnitude < 1e-6 then return dir.Unit end
  return (CFrame.lookAt(Vector3.zero, dir) * CFrame.Angles(ey, ex, 0)).LookVector
end

return B
