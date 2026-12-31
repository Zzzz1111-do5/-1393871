--!optimize 2
-- Roblox全面大战场——地面载具的型号数据（服务器、客户端共用）：尺寸、速度、炮塔、武器、车轮 / 负重轮、烟幕弹发射筒、瞄准镜
--   单位：格（1 米约 2.8 格，和 Roblox 的人一样比例）。车的坐标系：原点在车底中心（着地），X 右、Y 上、−Z 朝前
--   服务器的命中盒是 W × H × L 的方块，中心在原点上 H/2；客户端按 arch（tracked 履带 / wheeled 轮式）和各项参数拼零件模型
--   炮塔：pivot 是转轴（相对车底），trav 每秒转几度，elev 俯仰范围（度）；炮：gun.pivot 是耳轴（相对炮塔转轴），len 长、cal 粗
--   烟幕弹：smoke.banks 每组一个发射架（相对炮塔转轴的位置、朝向角 yaw 度——0 朝前、正数往右），n 管，各管在架上扇形张开、仰 35°
local VehDefs = {}
local V = Vector3.new

-- 武器（载具用）：kind shell 有弹道的炮弹（打到就炸）、gun 机枪（直射判定）、arty 曲射（准星下的地面）、
--   rate 两发间隔（秒）、mag 一个弹匣 / 弹舱、reload 换弹、reserve 备弹（不算弹匣里的）；speed 弹速（格 / 秒）、drop 下坠（重力倍数）
--   坦克炮（gun125 / gun120 / gun105）真正打出去按 Ballistics.lua 的弹种（初速、阻力、真实重力）；这里的 speed、drop 是默认弹种的值（别处估飞行时间用）
VehDefs.W = {
  gun125 = { kind = "shell", dmg = 640, speed = 4872, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 30, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },
  gun125r = { kind = "shell", dmg = 640, speed = 4648, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 30, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },
  gun120 = { kind = "shell", dmg = 640, speed = 4354, drop = 0.14, splash = 6, rate = 6.0, mag = 1, reload = 0, reserve = 30, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },
  gun105 = { kind = "shell", dmg = 480, speed = 4214, drop = 0.14, splash = 6, rate = 5.0, mag = 1, reload = 0, reserve = 36, range = 2600,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.36 },
  -- 科技树换真模型的几型车的炮（用户 11-25「需要模型自己找」）：speed 是默认弹种（Ballistics.GUN 的第一种）的初速；rate 按真车装填：
  --   自动装弹机（T-80）7.1 秒一发，装填手装弹 6.5 秒（乘员「装填」技能再快）；reserve 真车的载弹量
  gun125u = { kind = "shell", dmg = 640, speed = 4802, drop = 0.14, splash = 6, rate = 7.1, mag = 1, reload = 0, reserve = 45, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- T-80U 的 2A46M-1：3BM42「芒果」
  gun125b = { kind = "shell", dmg = 600, speed = 4788, drop = 0.14, splash = 6, rate = 7.1, mag = 1, reload = 0, reserve = 38, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- T-80B 的 2A46-2：3BM22「别针」
  gun125a = { kind = "shell", dmg = 580, speed = 4998, drop = 0.14, splash = 6, rate = 7.1, mag = 1, reload = 0, reserve = 37, range = 2800,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- T-64A 的 2A26M2：3BM15 尾翼稳定脱壳穿甲弹（1785 米 / 秒）
  gun120l55 = { kind = "shell", dmg = 680, speed = 4900, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 42, range = 3200,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- 豹 2A6 的 Rh-120 L/55：DM53（1750 米 / 秒）
  gun120l44 = { kind = "shell", dmg = 640, speed = 4620, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 42, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- 豹 2A4 的 Rh-120 L/44：DM33
  gun120l44a5 = { kind = "shell", dmg = 640, speed = 4732, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 42, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- 豹 2A5 的 Rh-120 L/44：DM43（12-02 平衡）
  gun120t10 = { kind = "shell", dmg = 640, speed = 4760, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 42, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- 10 式的日本制钢所 L/44：10 式穿甲弹（12-02 平衡）
  gun105l7 = { kind = "shell", dmg = 460, speed = 3993, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 60, range = 2400,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.36 },   -- 豹 1 的 L7A3：DM13 脱壳穿甲弹（1426 米 / 秒）
  gun105a5 = { kind = "shell", dmg = 480, speed = 4074, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 55, range = 2800,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.36 },   -- 豹 1A5 的 L7A3：DM33（105）尾翼稳定脱壳穿甲弹
  gun105m68 = { kind = "shell", dmg = 480, speed = 4183, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 63, range = 2800,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.36 },   -- M60A3 的 M68E1：M833 贫铀尾翼稳定脱壳穿甲弹
  gun105m60 = { kind = "shell", dmg = 460, speed = 4138, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 63, range = 2400,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.36 },   -- M60A1 的 M68：M392A2 脱壳穿甲弹
  -- 11-27 拆开重叠的版本（用户「把重叠的版本拆开（M1A2 / SEP / SEPv3 等）」）：M1 一族各自的炮——speed 是默认弹（Ballistics.GUN 的第一种）初速 × 2.8；
  --   装填同 M1A1 / M1A2 的 gun120（装填手 6 秒一发）；reserve 真车载弹量（M1 / IPM1 55 发、M1A1 40 发、M1A2 系 42 发，估的标「估」）
  gun105m1 = { kind = "shell", dmg = 480, speed = 4222, drop = 0.14, splash = 6, rate = 6.0, mag = 1, reload = 0, reserve = 55, range = 2800,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.36 },   -- M1 的 M68A1 105 毫米：M774
  gun105ip = { kind = "shell", dmg = 480, speed = 4183, drop = 0.14, splash = 6, rate = 6.0, mag = 1, reload = 0, reserve = 55, range = 2800,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.36 },   -- IPM1 的 M68A1：M833
  gun120a1 = { kind = "shell", dmg = 640, speed = 4676, drop = 0.14, splash = 6, rate = 6.0, mag = 1, reload = 0, reserve = 40, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- 科技树 M1A1（1985）的 M256 120 毫米：M829（11-27 审查第 1 条）
  gun120hc = { kind = "shell", dmg = 640, speed = 4410, drop = 0.14, splash = 6, rate = 6.0, mag = 1, reload = 0, reserve = 40, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- M1A1 HC 的 M256 120 毫米：M829A1
  gun120a2 = { kind = "shell", dmg = 640, speed = 4410, drop = 0.14, splash = 6, rate = 6.0, mag = 1, reload = 0, reserve = 42, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- M1A2 的 M256：M829A1
  gun120sep = { kind = "shell", dmg = 640, speed = 4704, drop = 0.14, splash = 6, rate = 6.0, mag = 1, reload = 0, reserve = 42, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- M1A2 SEP 的 M256：M829A2
  gun120sep3 = { kind = "shell", dmg = 640, speed = 4354, drop = 0.14, splash = 6, rate = 6.0, mag = 1, reload = 0, reserve = 42, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },   -- M1A2 SEPv3 的 M256 + 弹药数据链：M829A4
  -- M60A1 RISE 的 M68（M735，63 发）、豹 2A0 的 Rh-120 L/44（DM13，42 发）：装填同 M60A1 / 豹 2A4
  gun105m60r = { kind = "shell", dmg = 470, speed = 4203, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 63, range = 2600,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.36 },
  gun120l44a0 = { kind = "shell", dmg = 620, speed = 4620, drop = 0.14, splash = 6, rate = 6.5, mag = 1, reload = 0, reserve = 42, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },
  -- 96 式（ZPT-98：DTW-125 I 型，40 发估）、96A / 99 式（ZPT-98：DTW-125 II 型，41 发估）、T-90A（2A46M-2：3BM42，43 发）——都是自动装弹机，7.1 秒一发
  gun125c96 = { kind = "shell", dmg = 600, speed = 4844, drop = 0.14, splash = 6, rate = 7.1, mag = 1, reload = 0, reserve = 40, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },
  gun125c99 = { kind = "shell", dmg = 620, speed = 4928, drop = 0.14, splash = 6, rate = 7.1, mag = 1, reload = 0, reserve = 41, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },
  gun125m2 = { kind = "shell", dmg = 640, speed = 4802, drop = 0.14, splash = 6, rate = 7.1, mag = 1, reload = 0, reserve = 43, range = 3000,
    vs = { inf = 0.7, light = 1.3, armor = 1, air = 0.8, ship = 0.7, fort = 1.2 }, fx = "tank", cal = 0.42 },
  -- 59 式 / 69-II 式的 100 毫米线膛炮（用户 11-26「各系各阶段缺少的载具」：中国地面树一、二级）：59 式是 D-10T 的仿制（59 式 100 毫米坦克炮），
  --   手动装填 7～8 秒一发；69-II 式换了稳定器和激光测距、有尾翼稳定脱壳穿甲弹（Ballistics.GUN 里各自的弹）
  -- KPz 70 / MBT-70 的 152 毫米炮 / 导弹发射器 XM150（11-28）：自动装弹机 6 秒上下一发、46 发；XM578 尾翼稳定脱壳穿甲弹 1480 米 / 秒、
  --   M409 多用途破甲弹 683（Ballistics.GUN gun152k70；「橡树棍」炮射导弹游戏里没有）
  gun152k70 = { kind = "shell", dmg = 560, speed = 4144, drop = 0.14, splash = 7, rate = 6.0, mag = 1, reload = 0, reserve = 46, range = 3000,
    vs = { inf = 0.9, light = 1.3, armor = 1.0, air = 0.8, ship = 0.7, fort = 1.3 }, fx = "tank", cal = 0.43 },
  -- T-34-85 的 85 毫米 ZiS-S-53（用户 11-28「中国当年买过的坦克」：五十年代从苏联买的 T-34-85）：手动装填 8 秒上下一发、55 发；
  --   初速：BR-365 穿甲弹 792 米 / 秒、BR-365P 次口径 1050、O-365K 榴弹 793（Ballistics.GUN gun85 各自的弹）
  gun85 = { kind = "shell", dmg = 330, speed = 2218, drop = 0.19, splash = 5, rate = 8.0, mag = 1, reload = 0, reserve = 55, range = 2000,
    vs = { inf = 0.8, light = 1.3, armor = 0.85, air = 0.8, ship = 0.6, fort = 1.0 }, fx = "tank", cal = 0.3 },
  -- SU-100（引进）的 100 毫米 D-10S（11-28）：同 59 式的 D-10T 一族，手动装填（分装式，比 59 式慢一点）、33 发
  -- 12-16 二战的坦克炮（用户「你把坦克从2战开始吧 每个系」）：手动装填（rate 秒 / 发）、备弹照真车；speed 是第一种弹的初速（格 / 秒），
  --   各弹自己的初速、阻力见 Ballistics.AMMO（gun45 等的弹种表在 Ballistics.GUN）；低初速炮（九七式短炮）下坠大
  gun45 = { kind = "shell", dmg = 180, speed = 2128, drop = 0.22, splash = 3.5, rate = 3.2, mag = 1, reload = 0, reserve = 122, range = 1800,
    vs = { inf = 0.8, light = 1.3, armor = 0.8, air = 0.8, ship = 0.5, fort = 0.9 }, fx = "tank", cal = 0.18 },    -- T-26：20-K 45 毫米
  gun50l60 = { kind = "shell", dmg = 220, speed = 2338, drop = 0.21, splash = 4, rate = 4.5, mag = 1, reload = 0, reserve = 84, range = 2000,
    vs = { inf = 0.8, light = 1.3, armor = 0.85, air = 0.8, ship = 0.5, fort = 0.9 }, fx = "tank", cal = 0.2 },     -- III 号 J：5 厘米 KwK 39 L/60
  gun57t97 = { kind = "shell", dmg = 200, speed = 977, drop = 0.35, splash = 4, rate = 4.0, mag = 1, reload = 0, reserve = 120, range = 1200,
    vs = { inf = 0.9, light = 1.2, armor = 0.8, air = 0.6, ship = 0.5, fort = 1.0 }, fx = "tank", cal = 0.22 },    -- 九七式中战车：57 毫米九七式短炮（349 米 / 秒）
  gun75m3 = { kind = "shell", dmg = 280, speed = 1730, drop = 0.23, splash = 4.5, rate = 6.5, mag = 1, reload = 0, reserve = 97, range = 2000,
    vs = { inf = 0.9, light = 1.3, armor = 0.85, air = 0.8, ship = 0.6, fort = 1.0 }, fx = "tank", cal = 0.27 },   -- M4、M4A4：75 毫米 M3
  gun75l48 = { kind = "shell", dmg = 290, speed = 2100, drop = 0.21, splash = 4.5, rate = 6.5, mag = 1, reload = 0, reserve = 87, range = 2200,
    vs = { inf = 0.9, light = 1.3, armor = 0.85, air = 0.8, ship = 0.6, fort = 1.0 }, fx = "tank", cal = 0.27 },   -- IV 号 H：7.5 厘米 KwK 40 L/48
  gun75t3 = { kind = "shell", dmg = 280, speed = 1904, drop = 0.22, splash = 4.5, rate = 7.0, mag = 1, reload = 0, reserve = 55, range = 2000,
    vs = { inf = 0.9, light = 1.3, armor = 0.85, air = 0.8, ship = 0.6, fort = 1.0 }, fx = "tank", cal = 0.27 },   -- 三式中战车：75 毫米三式战车炮
  gun76f34 = { kind = "shell", dmg = 285, speed = 1854, drop = 0.22, splash = 4.5, rate = 6.0, mag = 1, reload = 0, reserve = 77, range = 2000,
    vs = { inf = 0.9, light = 1.3, armor = 0.85, air = 0.8, ship = 0.6, fort = 1.0 }, fx = "tank", cal = 0.28 },   -- T-34（1942）：76.2 毫米 F-34
  gun76zis5 = { kind = "shell", dmg = 285, speed = 1854, drop = 0.22, splash = 4.5, rate = 7.0, mag = 1, reload = 0, reserve = 114, range = 2000,
    vs = { inf = 0.9, light = 1.3, armor = 0.85, air = 0.8, ship = 0.6, fort = 1.0 }, fx = "tank", cal = 0.28 },   -- KV-1：76.2 毫米 ZiS-5（弹道同 F-34）
  gun88kwk36 = { kind = "shell", dmg = 350, speed = 2164, drop = 0.2, splash = 5, rate = 8.0, mag = 1, reload = 0, reserve = 92, range = 2400,
    vs = { inf = 0.9, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.32 },    -- 虎式：8.8 厘米 KwK 36 L/56
  gun90m3 = { kind = "shell", dmg = 360, speed = 2388, drop = 0.19, splash = 5, rate = 8.0, mag = 1, reload = 0, reserve = 70, range = 2400,
    vs = { inf = 0.9, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.33 },    -- M26 潘兴：90 毫米 M3
  gun100s = { kind = "shell", dmg = 400, speed = 2506, drop = 0.18, splash = 6, rate = 8.2, mag = 1, reload = 0, reserve = 33, range = 2200,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.34 },
  gun100d = { kind = "shell", dmg = 400, speed = 2484, drop = 0.18, splash = 6, rate = 7.5, mag = 1, reload = 0, reserve = 34, range = 2200,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.34 },
  gun100d69 = { kind = "shell", dmg = 430, speed = 3962, drop = 0.16, splash = 6, rate = 7.0, mag = 1, reload = 0, reserve = 44, range = 2400,
    vs = { inf = 0.8, light = 1.3, armor = 0.9, air = 0.8, ship = 0.6, fort = 1.1 }, fx = "tank", cal = 0.34 },
  gun152 = { kind = "shell", dmg = 520, speed = 1912, drop = 0.3, splash = 8, rate = 7.5, mag = 1, reload = 0, reserve = 29, range = 2000,
    vs = { inf = 1.0, light = 1.3, armor = 0.9, air = 0.7, ship = 0.8, fort = 1.4 }, fx = "tank", cal = 0.43 },   -- M551 的 M81 152 毫米炮：M409 多用途破甲弹（683 米 / 秒，弹道弯）
  -- BMP-3 的 2A70 100 毫米低膛压线膛炮（用户 11-24 找的俄系）：3OF32 杀伤爆破榴弹，初速 250 米 / 秒、弹道很弯，打步兵、工事、轻装甲（炮射导弹 9M117 游戏里没有）
  gun100 = { kind = "shell", dmg = 330, speed = 700, drop = 0.42, splash = 9, rate = 6.0, mag = 1, reload = 0, reserve = 34, range = 2400,
    vs = { inf = 1.3, light = 1.1, armor = 0.4, air = 0.3, ship = 0.5, fort = 1.4 }, fx = "tank", cal = 0.3 },
  -- BMP-1 的 2A28「雷」73 毫米低压滑膛炮：PG-15V 火箭增程破甲弹（出膛 665 米 / 秒、火箭发动机再加速，平均按 1000 米 / 秒），自动装弹机 7.5 秒一发、40 发
  gun73 = { kind = "shell", dmg = 330, speed = 2800, drop = 0.3, splash = 5, rate = 7.5, mag = 1, reload = 0, reserve = 40, range = 1300,
    vs = { inf = 0.9, light = 1.3, armor = 0.85, air = 0.3, ship = 0.5, fort = 1.0 }, fx = "tank", cal = 0.26 },
  -- 12-19 第九十八包（航炮照真炮那一包）：机关炮、高炮打飞机的倍数（vs.air）跟着航炮一起按口径重定——一发榴弹打中战斗机（760 血上下）
  --   照战雷的量级：20 毫米九发上下、25 毫米六发、30 毫米四发、35 毫米三发、40 毫米两三发（dmg × air ≈ 85 / 127 / 190 / 250 / 320）；
  --   原来航炮一律 1.5、防空炮 1.3～2.4，30 毫米要十几发
  ac30 = { kind = "shell", dmg = 60, speed = 2250,   -- M-SHORAD 的 XM914 30×113 毫米约 805 米 / 秒（12-02 晚照真炮，原来 1150）
    drop = 0.2, splash = 4, rate = 0.19, mag = 50, reload = 4.5, reserve = 400, range = 2000,
    vs = { inf = 1, light = 1, armor = 0.22, air = 2.5, ship = 0.35, fort = 0.6 }, fx = "ac", cal = 0.2 },
  -- BMP-2 / BMP-2M 的 2A42 30 毫米机关炮（11-29 用户「步战车是否平衡」查出来的：原来用上面那行 ac30——旧的游戏值，初速只有 411 米 / 秒，
  --   同一门 2A42 在 BMPT 上 1120 米 / 秒、08 式的 ZPT-99 970 米 / 秒，BMP-2 的炮弹慢一倍多、远了很难打中）：
  --   3UBR6 穿甲曳光弹初速 970 米 / 秒；高射速档 550 发 / 分（真炮 550～800）；双路供弹一共 500 发（穿甲弹链 160 发 + 榴弹链 340 发，
  --   游戏里一条 160 发、打完 6 秒换下一条）。ac30 那一行留给 M-SHORAD
  ac2a42 = { kind = "shell", dmg = 60, speed = 2716, drop = 0.18, splash = 4, rate = 0.109, mag = 160, reload = 6, reserve = 340, range = 2800,
    vs = { inf = 1, light = 1, armor = 0.22, air = 3.2, ship = 0.35, fort = 0.6 }, fx = "ac", cal = 0.2 },
  -- BMPT「终结者」的两门 2A42 30 毫米机关炮（11-29）：同一个炮座上并排两门、一起打（高射速每门 550～800 发 / 分，两门按 1100 发 / 分算）；
  --   3UBR8 脱壳穿甲曳光弹初速约 1120 米 / 秒（1 公里约 35～45 毫米，穿深按 ac30 那一行）；车里 850 发，两条弹链各 425 发
  --   11-29（战雷维基 ussr_bmpt）：两条 425 发的弹带一共 850 发（两门交替打、一起打完，不换弹匣）；弹带五种（Ballistics.GUN.ac30x2），换弹带要 6 秒
  ac30x2 = { kind = "shell", dmg = 60, speed = 3136, drop = 0.18, splash = 4, rate = 0.055, mag = 850, reload = 6, reserve = 0, range = 2800,
    vs = { inf = 1, light = 1, armor = 0.22, air = 3.2, ship = 0.35, fort = 0.6 }, fx = "ac", cal = 0.2 },
  -- 08 式轮式步兵战车的 ZPT-99 30 毫米机关炮（仿 2A72，11-29）：双路供弹、约 330 发 / 分；脱壳穿甲弹初速约 970 米 / 秒（1 公里约 40 毫米，
  --   穿深按 ac30 那一行，估）；炮塔里 400 发（两条弹链各 200）
  zpt99 = { kind = "shell", dmg = 58, speed = 2716, drop = 0.18, splash = 4, rate = 0.18, mag = 200, reload = 6, reserve = 200, range = 2800,
    vs = { inf = 1, light = 1, armor = 0.22, air = 3.3, ship = 0.35, fort = 0.6 }, fx = "ac", cal = 0.2 },
  -- 防空炮的初速照真炮（12-02 晚，测试员对照战雷、用户转来：「防空炮弹速只有真实的四成左右」）：35 毫米 1175 米 / 秒、2A38M 960、
  --   博福斯 40 毫米 L/60 880、25 毫米 1050、FK-2000 的 30 毫米约 1000、M61 1030（× 2.8 格 / 米）
  ac35 = { kind = "shell", dmg = 46, speed = 3290, drop = 0.15, splash = 5, rate = 0.07, mag = 120, reload = 5, reserve = 600, range = 2400,
    vs = { inf = 0.8, light = 0.8, armor = 0.1, air = 5.4, ship = 0.25, fort = 0.35 }, fx = "ac", cal = 0.2 },
  -- 黄鼠狼 1A3 的莱茵金属 Rh 202 20 毫米机关炮（11-28）：双路供弹，每分钟 800～1000 发；DM63 脱壳穿甲弹初速约 1100 米 / 秒
  --   （1 公里约 40 毫米）；炮塔里 1250 发（成弹链，一条 100 发）
  rh202 = { kind = "shell", dmg = 42, speed = 3080, drop = 0.15, splash = 3, rate = 0.07, mag = 100, reload = 5, reserve = 1150, range = 2000,
    vs = { inf = 1, light = 1, armor = 0.18, air = 2.25, ship = 0.3, fort = 0.5 }, fx = "ac", cal = 0.16 },
  -- 87 式侦察警戒车的厄利空 KBA 25 毫米机关炮（日本制钢所特许生产；用户 11-27「很多缺的载具全部做一下」：日本「轻型」一列）：
  --   双路供弹，最高射速约 600 发 / 分；脱壳穿甲曳光弹初速 1335 米 / 秒（1 公里约 50 毫米）——速度按真弹换算成格（ac30 还是旧的游戏值）
  ac25 = { kind = "shell", dmg = 52, speed = 3738, drop = 0.15, splash = 3.5, rate = 0.1, mag = 100, reload = 6, reserve = 300, range = 2400,
    vs = { inf = 1, light = 1, armor = 0.2, air = 2.45, ship = 0.3, fort = 0.55 }, fx = "ac", cal = 0.18 },
  -- M2 / M2A2 布雷德利的 M242「大毒蛇」25 毫米链式炮（11-27 拆开重叠的版本）：双路供弹、常用 200 发 / 分（还有 100、500 发 / 分档）；
  --   M791 脱壳穿甲曳光弹 1345 米 / 秒（1 公里约 60 毫米，M919 贫铀是 1990 年代的）；炮塔里 300 发待发、车里 600 发备弹
  m242 = { kind = "shell", dmg = 52, speed = 3766, drop = 0.15, splash = 3.5, rate = 0.3, mag = 300, reload = 6, reserve = 600, range = 2400,
    vs = { inf = 1, light = 1, armor = 0.2, air = 2.45, ship = 0.3, fort = 0.55 }, fx = "ac", cal = 0.18 },
  -- M2A3 的 M242（11-27：原来写 30 毫米 ac30）：同一门炮、同样的射速和载弹，穿甲弹换成 M919 贫铀尾翼稳定脱壳穿甲曳光弹——
  --   初速 1385 米 / 秒（公开资料只有一份表格写 4544 英尺 / 秒，估）、穿深见 WtDamage.WPN.m242m919（估）；dmg / 打装甲倍数比 M791 高一点（估）
  m242m919 = { kind = "shell", dmg = 56, speed = 3878, drop = 0.15, splash = 3.5, rate = 0.3, mag = 300, reload = 6, reserve = 600, range = 2400,
    vs = { inf = 1, light = 1, armor = 0.24, air = 2.27, ship = 0.3, fort = 0.55 }, fx = "ac", cal = 0.18 },
  -- BRDM-2 的 KPVT 14.5 毫米重机枪（BPU-1 单人炮塔，一节弹链 50 发、车里一共 500 发，约 600 发 / 分；B-32 穿甲燃烧弹 500 米约 32 毫米）
  kpvt = { kind = "gun", dmg = 62, rate = 0.1, mag = 50, reload = 6, reserve = 450, range = 1600, spread = 0.4,
    vs = { inf = 1, light = 0.8, armor = 0.08, air = 0.6, ship = 0.1, fort = 0.25 }, fx = "lmg", snd = "mg145" },
  -- 铠甲-S1 的两门 2A38M 双管 30 毫米高炮（一门一分钟两千五百发，两门一起打）：打飞机为主，地面也能扫
  ac30aa = { kind = "shell", dmg = 44, speed = 2690, drop = 0.15, splash = 4.5, rate = 0.03, mag = 350, reload = 6, reserve = 1050, range = 2600,
    vs = { inf = 0.9, light = 0.8, armor = 0.12, air = 4.3, ship = 0.25, fort = 0.35 }, fx = "ac", cal = 0.2 },
  -- 铠甲-S1 的 57E6 地空导弹（两级、无线电指令制导：热诱弹骗不了）：要先用防空火控 Q 雷达锁住一架飞机（AaFcs.lua），服务器按 AirDefs.W.s57e6
  --   的速度、转弯飞（Armor.lua）；12 枚，打完回基地补
  s57e6 = { kind = "sam", dmg = 520, rate = 1.6, mag = 12, reload = 0, reserve = 0, range = 10800,
    vs = { inf = 0.3, light = 0.4, armor = 0.1, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  -- 9K31「箭-1」的 9M31 地空导弹（用户 11-27「全部做一下」：俄罗斯「自行防空」一列）：红外导引头（热诱弹骗得了，Air.lua flare），
  --   发射架上四枚、车里不带备弹（打完回基地补）；也要 Q 锁住一架飞机才发（光学瞄准 + 导引头截获，游戏里同铠甲的防空火控）；
  --   射程按游戏的比例尺（57E6 真车约 20 公里 → 6000；9M31 约 4.2 公里，比针-V 还近）；飞行参数在 AirDefs.W.s9m31
  s9m31 = { kind = "sam", dmg = 380, rate = 3, mag = 4, reload = 0, reserve = 0, range = 3600,
    vs = { inf = 0.3, light = 0.3, armor = 0.05, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  -- Type 625（PGL-625）弹炮结合（用户 11-28「中系有个防空车 我记得是带导弹的」）：真车一门 25 毫米六管加特林 + 炮塔两侧四联装短程防空导弹
  --   （出口型 625E 用 FB-10A；国内型据说是便携式那一级的弹）——炮一分钟三四千发；导弹红外导引头、Q 锁住飞机再发（同铠甲、箭-1），飞行参数在 AirDefs.W.sfb10
  ac25g = { kind = "shell", dmg = 30, speed = 1150, drop = 0.15, splash = 3.2, rate = 0.017, mag = 400, reload = 6, reserve = 1200, range = 2200,
    vs = { inf = 0.9, light = 0.7, armor = 0.1, air = 4.2, ship = 0.2, fort = 0.3 }, fx = "ac", cal = 0.17 },
  sfb10 = { kind = "sam", dmg = 360, rate = 1.2, mag = 4, reload = 0, reserve = 0, range = 4680,
    vs = { inf = 0.3, light = 0.3, armor = 0.05, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  -- 12-02（用户发了十个防空车 / 侦察车的 Sketchfab 模型：「加」「这几个都可以直接用 版权已解决 署名加作者就行」）：新加的六辆车的炮、导弹。
  --   高炮的弹速照这张表里别的高炮的比例（ac35：真弹 1175 米 / 秒 ↔ 1300 格 / 秒），不按 1 米 = 2.8 格——不然老炮比猎豹的 35 炮还快
  -- M42「清道夫」的双联 40 毫米博福斯 M2A1（L/60）：每门约 120 发 / 分（两门轮着打，合起来 0.25 秒一发）、初速 875 米 / 秒，4 发一夹、车里 480 发；
  --   没有雷达、没有火控计算机（光学环形瞄准具 + 机械提前量），打飞机全靠炮手
  bofors40 = { kind = "shell", dmg = 70, speed = 2460, drop = 0.18, splash = 6, rate = 0.25, mag = 8, reload = 2.2, reserve = 472, range = 2400,
    vs = { inf = 0.9, light = 0.9, armor = 0.14, air = 4.6, ship = 0.3, fort = 0.45 }, fx = "ac", cal = 0.26 },
  -- PGZ-95 的四门 87 式 25 毫米高炮（炮塔两侧各两门，每门 600～800 发 / 分，四门轮着打约 2800 发 / 分）：初速 1050 米 / 秒，车里 1000 发
  ac25q = { kind = "shell", dmg = 30, speed = 2940, drop = 0.15, splash = 3.2, rate = 0.0214, mag = 250, reload = 6, reserve = 750, range = 2200,
    vs = { inf = 0.9, light = 0.7, armor = 0.1, air = 4.2, ship = 0.2, fort = 0.3 }, fx = "ac", cal = 0.17 },
  -- PGZ-95 炮架上的四枚前卫-2 便携式防空导弹（红外双色导引头，射程约 6 公里、600 米 / 秒）：Q 锁住飞机再发，飞行参数在 AirDefs.W.sqw2
  sqw2 = { kind = "sam", dmg = 340, rate = 1.5, mag = 4, reload = 0, reserve = 0, range = 4320,
    vs = { inf = 0.3, light = 0.3, armor = 0.05, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  -- 红旗-17（道尔-M1 的国产改进型）：炮塔里竖着 8 枚导弹、垂直冷发射，无线电指令制导（热诱弹骗不了）；射程约 1.5～15 公里、850 米 / 秒
  shq17 = { kind = "sam", dmg = 520, rate = 2.0, mag = 8, reload = 0, reserve = 0, range = 9000,
    vs = { inf = 0.3, light = 0.4, armor = 0.1, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  -- FK-2000（外贸型弹炮结合：8×8 卡车底盘，2021 年珠海航展露面）：两门 30 毫米高炮（两门合起来按约 2000 发 / 分，估）+ 两侧各 6 联装 FK-1000 导弹
  --   （两级、指令制导，射程约 1.2～22 公里；同铠甲-S1 一路）
  ac30fk = { kind = "shell", dmg = 44, speed = 2800, drop = 0.15, splash = 4.5, rate = 0.03, mag = 300, reload = 6, reserve = 700, range = 2600,
    vs = { inf = 0.9, light = 0.8, armor = 0.12, air = 4.3, ship = 0.25, fort = 0.35 }, fx = "ac", cal = 0.2 },
  sfk1000 = { kind = "sam", dmg = 500, rate = 1.6, mag = 12, reload = 0, reserve = 0, range = 11160,
    vs = { inf = 0.3, light = 0.4, armor = 0.1, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  -- ADATS（M113 底盘）的 8 枚 MIM-146：激光驾束制导（热诱弹骗不了）、3 马赫以上、对空约 10 公里。真弹是对空 / 反坦克两用的（破甲 900 毫米），
  --   游戏里的地空弹只打 Q 锁住的飞机——反坦克那一半没做
  sadats = { kind = "sam", dmg = 560, rate = 2.0, mag = 8, reload = 0, reserve = 0, range = 7200,
    vs = { inf = 0.3, light = 0.4, armor = 0.1, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  -- NASAMS 发射车的 6 枚 AIM-120C（地面发射：没有载机给的初速和高度，射程比空射近——约 25 公里）
  saim120 = { kind = "sam", dmg = 560, rate = 2.5, mag = 6, reload = 0, reserve = 0, range = 10800,
    vs = { inf = 0.3, light = 0.4, armor = 0.1, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  -- 爱国者发射车的 4 枚 MIM-104E GEM-T（12-09 第七十四包）：一个发射箱一枚，车上不带备弹（真车靠导弹运输车的吊车补，游戏里打完回基地补）；
  --   发射架起竖到 38° 才能发（服务器 Armor.lua 照 turret.erect 查）；两枚之间隔 3 秒（真系统齐射两枚也隔几秒）。射程照 WtMissiles 的卡（160 公里）
  spac2 = { kind = "sam", dmg = 900, rate = 3.0, mag = 4, reload = 0, reserve = 0, range = 60000,
    vs = { inf = 0.3, light = 0.5, armor = 0.15, air = 1, ship = 0.3, fort = 0.15 }, fx = "msl" },
  -- 猎豹 1A2 炮舱外侧的四枚「毒刺」（FIM-92，红外 / 紫外双色导引头，射程约 4.8 公里、2.2 马赫）；M-SHORAD 炮塔左边的四联装也是它（12-11 第七十七包）
  sfim92 = { kind = "sam", dmg = 340, rate = 1.5, mag = 4, reload = 0, reserve = 0, range = 3960,
    vs = { inf = 0.3, light = 0.3, armor = 0.05, air = 1, ship = 0.2, fort = 0.1 }, fx = "msl" },
  vulcan = { kind = "shell", dmg = 26, speed = 2880, drop = 0.2, splash = 2.5, rate = 0.035, mag = 300, reload = 6, reserve = 1200, range = 1600,
    vs = { inf = 1, light = 0.6, armor = 0.05, air = 3.3, ship = 0.15, fort = 0.25 }, fx = "ac", cal = 0.14 },
  -- 车顶 GAU-8 加特林附件（坦克改装，TankMods.OPT.gau8）：30 毫米，一秒二十发，2048 发
  gau8 = { kind = "shell", dmg = 52, speed = 1250, drop = 0.18, splash = 3.5, rate = 0.05, mag = 512, reload = 6, reserve = 1536, range = 2200,
    vs = { inf = 1, light = 1.1, armor = 0.32, air = 3.65, ship = 0.4, fort = 0.9 }, fx = "ac", cal = 0.22 },
  -- 反坦克导弹（用户 11-25「全部都做」⑥：战雷里步战车都带）：半自动有线制导——炮长十字线压着目标，导弹自己往瞄准线上靠（Armor.lua G.atgmStep）
  --   陶式 2A（布雷德利，发射箱两枚、车里再带五枚）：280 米 / 秒、3750 米、串联破甲 900 毫米；
  --   9M14「婴儿」（BMP-1，炮上导轨一枚、车里四枚）：120 米 / 秒、3000 米、400 毫米，又慢又难打
  tow2 = { kind = "atgm", dmg = 900, speed = 784, splash = 4, rate = 2.5, mag = 2, reload = 14, reserve = 5, range = 10500, fx = "msl", turn = 2.4 },
  -- AGM-114L「长弓地狱火」（M-SHORAD 炮塔右边 M299 导轨上下两枚，12-11 第七十七包）：约 1.3 马赫（450 米 / 秒）、8 公里、9 公斤串联破甲；
  --   真弹是毫米波雷达导引头、发射后不管，游戏里同上面几型——炮长十字线压着、弹往瞄准线上靠；车上不带备弹（据点补给补）
  hf114l = { kind = "atgm", dmg = 1000, speed = 1260, splash = 4.5, rate = 2.0, mag = 2, reload = 0, reserve = 0, range = 22400, fx = "msl", turn = 3.0 },
  malyutka = { kind = "atgm", dmg = 600, speed = 336, splash = 3, rate = 1, mag = 1, reload = 25, reserve = 4, range = 8400, fx = "msl", turn = 1.3 },
  konkurs = { kind = "atgm", dmg = 750, speed = 582, splash = 3, rate = 1, mag = 1, reload = 20, reserve = 4, range = 11200, fx = "msl", turn = 1.9 },   -- 9M113「竞技」：208 米 / 秒、4 公里、600 毫米（BMP-2）
  kornet = { kind = "atgm", beam = true, dmg = 1000, speed = 840, splash = 4, rate = 2, mag = 2, reload = 18, reserve = 4, range = 15400, fx = "msl", turn = 2.2 },   -- 9M133「短号」：300 米 / 秒、5.5 公里、串联 1100 毫米（BMP-2M 的「海岸」战斗模块四联装）
  -- 11-27 拆开重叠的版本：M2（1981）的 BGM-71C 改进型陶式（单装药、不串联，约 600 毫米；278 米 / 秒、3750 米；发射箱两枚 + 车里五枚）、
  --   86 式的红箭-73（仿 9M14「婴儿」：约 425 毫米、120 米 / 秒、3 公里，炮上导轨一枚 + 车里四枚）
  tow1 = { kind = "atgm", dmg = 750, speed = 778, splash = 4, rate = 2.5, mag = 2, reload = 14, reserve = 5, range = 10500, fx = "msl", turn = 2.4 },
  -- 9M120「攻击」（BMPT 的「攻击-T」：两侧各两具发射筒，11-29）：无线电指令制导、约 500 米 / 秒、5.8 公里，串联破甲约 800 毫米（爆反后）；车里 4 发
  -- 红箭-73C（08 式轮式步兵战车，11-29）：红箭-73 改进型，半自动指令、线导，约 120 米 / 秒、3 公里，串联破甲（估约 650 毫米）；车里 4 发
  hj73c = { kind = "atgm", dmg = 680, speed = 336, splash = 3, rate = 1, mag = 1, reload = 22, reserve = 3, range = 8400, fx = "msl", turn = 1.3 },
  -- 04 式改炮塔左侧的四联发射箱（用户 11-29「四个导弹槽是能打四个导弹吧」）：四枚都在筒里待发，一枚接一枚（1.5 秒一枚），
  --   打完整箱装填（车里再带四枚，30 秒）；弹照红箭-73C
  hj73c4 = { kind = "atgm", dmg = 680, speed = 336, splash = 3, rate = 1.5, mag = 4, reload = 30, reserve = 4, range = 8400, fx = "msl", turn = 1.3 },
  -- 04 式改炮塔右侧的九管火箭巢（用户 11-29「还有一个密集火箭弹槽吗」）：模型上九根约 8 厘米口径、1.2 米长的发射管（作者原创的设计，
  --   没有真车资料）——游戏里按 80 毫米杀爆火箭弹（同 S-8 的个头）：九枚待发，按住连射 0.12 秒一枚，一管一管轮着出；
  --   无控、有一点散布、按四分之一重力往下沉（同飞机的火箭弹）；打完整巢装填（车里再带九枚，40 秒）
  rkt9 = { kind = "rkt", dmg = 250, splash = 12, speed = 700, range = 2800, rate = 0.12, mag = 9, reload = 40, reserve = 9, fx = "msl", cal = 0.8, spread = 0.012 },
  --   11-29（战雷维基 ussr_bmpt）：4 发都在发射筒里（两发之间 0.6 秒），发射俯仰 −5°～+25°（elev）；两种弹（Ballistics.GUN.ataka：9M120-1 / 9M120-1F）
  ataka = { kind = "atgm", dmg = 950, speed = 1400, splash = 3.5, rate = 0.6, mag = 4, reload = 0.6, reserve = 0, range = 16240, fx = "msl", turn = 2.0, elev = { -5, 25 } },
  milan = { kind = "atgm", dmg = 700, speed = 560, splash = 3, rate = 1, mag = 1, reload = 18, reserve = 4, range = 5600, fx = "msl", turn = 1.7 },   -- 「米兰 2」：200 米 / 秒、2 公里、线导，破甲约 530 毫米（黄鼠狼 1A3 炮塔右边的发射架，车里 4 发）
  hj73 = { kind = "atgm", dmg = 620, speed = 336, splash = 3, rate = 1, mag = 1, reload = 25, reserve = 4, range = 8400, fx = "msl", turn = 1.3 },
  -- snd：声音类别（客户端 Fx.lua G.gunSnd，用户 11-28「机枪机炮的音效不太好听」）——mg762 并列机枪：真录音连发循环 + 松开的收尾；
  --   mg127 / mg145 大口径机枪：.50 真录音单发一发一发按射速放（14.5 慢一成、更低沉）
  -- BMPT 车头两侧挡泥板里的两具 AG-30M 30 毫米自动榴弹发射器（战雷维基 ussr_bmpt，11-29）：一共 600 发（两条 300 发），每具 400 发 / 分
  --   （左右轮流，合起来 0.075 秒一发；一具打不到时只剩它自己的射速），VOG-30 杀伤榴弹 185 米 / 秒、真重力抛物线（drop 0.14 = 真重力）；
  --   射界每具往外 27°、往里 5°，俯仰 −5°～+20°（d.agl）；哪个榴弹手阵亡那一具就不响（Wt.lua seat）
  ag30 = { kind = "shell", agl = true, dmg = 40, speed = 518, drop = 0.14, splash = 9, rate = 0.075, mag = 600, reload = 6, reserve = 0, range = 4760,
    vs = { inf = 1.8, light = 0.5, armor = 0.04, air = 0.4, ship = 0.1, fort = 0.6 }, fx = "ac", cal = 0.3 },
  -- PKTM（BMPT 的同轴机枪，战雷维基：2000 发、250 发一条、700 发 / 分、换弹 8～10 秒）
  pkt = { kind = "gun", dmg = 24, rate = 0.0857, mag = 250, reload = 9, reserve = 1750, range = 900, spread = 0.45,
    vs = { inf = 1, light = 0.15, armor = 0, air = 0.1, ship = 0, fort = 0.04 }, fx = "lmg", snd = "mg762" },
  coax = { kind = "gun", dmg = 24, rate = 0.08, mag = 200, reload = 5, reserve = 2000, range = 900, spread = 0.45,
    vs = { inf = 1, light = 0.15, armor = 0, air = 0.1, ship = 0, fort = 0.04 }, fx = "lmg", snd = "mg762" },
  hmg = { kind = "gun", dmg = 40, rate = 0.11, mag = 100, reload = 5, reserve = 900, range = 1200, spread = 0.5,
    vs = { inf = 1, light = 0.5, armor = 0.04, air = 0.4, ship = 0.05, fort = 0.12 }, fx = "lmg", snd = "mg127" },
  how155 = { kind = "arty", dmg = 340, splash = 26, rate = 7, mag = 1, reload = 0, reserve = 40, minR = 300, maxR = 3600, flight = 6,
    vs = { inf = 1, light = 1, armor = 0.6, air = 0, ship = 0.5, fort = 1.2 } },
  -- M270 的 M31A1 GMLRS 制导火箭弹（12-11 第七十五包；原来是看不见的「炮弹」——到点直接在地上炸，0.45 秒一发、散布 40 格）：
  --   真弹 3.94 米、227 毫米、约 300 公斤，GPS / 惯导，单一弹头约 90 公斤，2.5 马赫以上、射程约 70 公里；一车两个六联装箱 12 发、不到 40 秒打完；
  --   打完车组用车上的吊车换箱（M270 约 4 分钟、A1 约 3 分钟）。游戏里（rkt = true：Armor.lua 照 VehDefs.rocketPath 那条弧线发一枚看得见的火箭弹，
  --   12 个管子轮着出）：3 秒一发（按住开火连着打，12 发约 33 秒）；GPS 制导散布小——6 格 + 距离的 0.2%（CEP 没查到，估）；
  --   换箱 2 分钟（估，比真车快）、车上算一组备用箱；射程 0.5～6 公里（同游戏里别的炮一样缩了：真的 15～70 公里）；
  --   伤害、溅射按 90 公斤弹头比 155 榴弹大一档（估）。flight 只给退回用（没有发射箱的地方：武器库靶场以外的老路子）
  mlrs = { kind = "arty", rkt = true, dmg = 520, splash = 34, rate = 3, mag = 12, reload = 120, reserve = 12, minR = 500, maxR = 6000, flight = 4,
    scatter = 6, scatterK = 0.002,
    vs = { inf = 1, light = 1, armor = 0.55, air = 0, ship = 0.5, fort = 1.2 } },
}
-- 烟幕弹：每次齐射一组，落点约 30 格外，烟团半径 ~20 格、持续 30 秒
VehDefs.SMOKE = { range = 32, r = 20, life = 30, salvos = 2, reload = 12 }
-- 726 气垫艇：攻方不会游的车在登陆平台旁站在艇上生成，开车的人连艇一起开（服务器 Armor、客户端 Drive 共用）：
--   y 艇身中心高、deck 车底的高度、speed 水上最快（格 / 秒）、size 艇身、hp
VehDefs.LCAC = { y = 2.2, deck = 3.0, speed = 75, size = Vector3.new(28, 6, 48), hp = 1800 }   -- 75 格 / 秒：从登陆平台到海滩四十来秒

local D = {}
VehDefs.D = D

-- 履带车的公共部分（负重轮、履带）；轮式车的车轴
local function tracked(t)
  t.arch = "tracked"
  t.wheels = nil
  return t
end
local function wheeled(t)
  t.arch = "wheeled"
  return t
end
-- 同族的另一型（用户 11-25：科技树里一族车共用一个真模型，各自按真车给炮、弹、装甲、机动）：深拷一份再改，
--   嵌套的表（炮塔、炮、武器表）各自一份，后面按原模型改转轴、换机枪时不会互相改到
--   11-27（用户「把重叠的版本拆开（M1A2 / SEP / SEPv3 等）」「各维度还原一致」）：变型的 over 里写明
--     like = 同族那一型（借谁的模型）：按型号登记的表查不到这一型时退到它——驾驶界面的剪影（VehHud）、召唤卡片（Depot）、
--       坦克改装页（TankMods.FOR / ERADEF / PRESETS）、第一人称白名单（Config.FirstPerson.only）和车内（Interior.lua 的 ALIAS）；
--     noEra = true：借来的模型上有后来才加的爆反 / ARAT / TUSK 块（模型网格里自带的、默认贴的），这一型真车没有——
--       TankMods.eraOf 返回 nil：服务器 Era.lua 不装、客户端 VehModels 不另画、驾驶界面不画、改装页没有爆反格
--       （网格里烘焙着的那几块看得见、不起作用；另画的默认格都不画了）；
--     noStab = true：没有炮控稳定器（M60、59 式、豹 1 头一批：瞄准线跟着车体颠，Drive.lua 的 st.stab 开局就是关的）——
--       从没有稳定器的那一型拷出来、真车有稳定器的变型要写 noStab = false（深拷会把 true 一起拷过去）
local function dcopy(t)
  -- Vector3 这类值不拷（Roblox 里是 userdata；测试台里是带元表的表，拷了会丢元表）
  if type(t) ~= "table" or getmetatable(t) ~= nil then return t end
  local o = {}
  for k, v in pairs(t) do o[k] = dcopy(v) end
  return o
end
local function variant(src, over)
  local t = dcopy(src)
  for k, v in pairs(over) do t[k] = v end
  return t
end

---------------------------------------------------------------- 坦克
-- lws = true：这一型自带激光告警（12-03，照战雷资料卡「Support systems」里有 LWS 的车：ZTZ99A / ZTZ99-II、T-90A / T-90M、BMPT、ZBD04A、10 式、
--   74 式 G、M1A2 SEPv2；M1A2 / SEP / SEPv3、T-80U、T-72B3、豹 2、勒克莱尔、ZTZ96A 都没有）——被激光测距 / 照射 / 驾束照到就告警、报方向（Kit.lua G.lwsPing）；
--   自动打烟幕、干扰照射还是改装件的事（TankMods.EW）
-- 速度（用户 11-25「全部都做」⑦：原来车慢、加速太猛——M1A2 35 格 / 秒 ≈ 45 公里 / 时，加速 10 格 / 秒² ≈ 3.6 米 / 秒²，比真车快一倍）：
--   speed / rev 照真车的公路最高速、倒车速度换成格 / 秒（1 米 = 2.8 格：公里 / 时 ÷ 3.6 × 2.8）；accel ≈ 0.22 × 马力 / 吨（格 / 秒²）。
--   苏俄系倒车慢（T-72B3 约 4 公里 / 时、T-80U 11），北约的快（豹 2 31、M1 约 40）——战雷里也是这样

D.ztz99a = tracked({ lws = true, cat = "tank", L = 22, W = 10.2, H = 7.4, hullH = 4.2, clear = 1.3, speed = 54.4, accel = 6.1, rev = 19.4, turn = 36,
  rw = { n = 6, r = 1.15, x = 4.0, z0 = -7.6, z1 = 7.2 }, era = true, skirt = true,
  turret = { pivot = V(0, 4.2, 0.6), size = V(7.4, 2.3, 8.2), style = "wedge", trav = 42, elev = { -6, 18 }, bustle = 2.2 },
  gun = { pivot = V(0, 0.9, -3.4), len = 14.5, cal = 0.46, brake = false, fume = true }, coax = V(1.1, 0.9, -3.6),
  sight = V(-1.9, 2.1, -2.6), cupola = V(1.7, 2.3, 0.6),   -- 车顶车长舱口一挺手动的 12.7 毫米重机枪（用户 11-21 晚：照真车加回，元数据 rws.mk = "manual"）
  smoke = { banks = { { at = V(3.3, 1.5, -1.6), yaw = 40 }, { at = V(-3.3, 1.5, -1.6), yaw = -40 } }, n = 4 },
  weapons = { "gun125", "coax" } })
-- 11-27 拆开重叠的版本（用户「把重叠的版本拆开」「各维度还原一致」）：科技树 99 式原来写 base（借 99A 的模型和性能：DTC10、二代热像）
-- 99 式（2001）：约 53 吨（估）、150HB 1500 马力（早期一说 1200）、公路 70 公里 / 时（估）；ZPT-98 125 毫米、DTW-125 II 型（DTC10 是 99A 才有的）、41 发；
--   炮长镜 5 / 11.4 倍（公开资料）、第一代热像；炮塔正面楔形附加装甲；JD-3 激光对抗、FY-4 爆反照 99A 能装（改装页照 99A，估）
D.ztz99base = variant(D.ztz99a, { like = "ztz99a", speed = 54.4, accel = 6.2, weapons = { "gun125c99", "coax" }, sightZoom = { day = { 5, 11.4 }, th = { 5, 11.4 } } })
-- 59 式中型坦克（用户 11-26「给各系各阶段缺少的载具都从 sketchfeb 上搞出来」：中国地面树一、二级原来空着；原模型 MMD_SonicNewYear，
--   tools/models/blveh.json type59）：T-54A 的国产型，36 吨、12150L 柴油机 520 马力（14.4 马力 / 吨）、公路 50 公里 / 时，倒车只有 6 公里 / 时上下；
--   59 式 100 毫米线膛炮（D-10T），手动装填；没有稳定器（行进间打不准：noStab，11-27 补上——原来只写在注释里，开出来照样带稳定器）、
--   没有夜视以外的观瞄；四人车组（装填手在右、舱口上一挺 12.7 高射机枪）。
--   尺寸、负重轮（五对，前后大间隔）、炮塔转轴、炮耳轴照模型量的（ImportedMeta type59）
D.type59 = tracked({ cat = "tank", L = 17.0, W = 9.2, H = 6.9, hullH = 3.9, clear = 1.2, speed = 38.9, accel = 3.2, rev = 4.7, turn = 30, noStab = true,
  rw = { n = 5, r = 1.15, x = 3.69, z0 = -5.9, z1 = 3.55 }, skirt = false,
  turret = { pivot = V(0.04, 3.87, -1.58), size = V(7.1, 2.3, 8.1), style = "round", trav = 16, elev = { -5, 17 }, bustle = 0 },
  gun = { pivot = V(0.1, 1.56, -1.71), len = 12.7, cal = 0.34, fume = true }, coax = V(0.9, 1.5, -2.2),
  sight = V(-1.1, 1.85, -2.0), cupola = V(1.3, 2.35, 0.3),
  smoke = { banks = { { at = V(3.0, 1.3, -1.6), yaw = 40 }, { at = V(-3.0, 1.3, -1.6), yaw = -40 } }, n = 2 },   -- 真车是发动机喷烟（TDA），游戏里按两组烟幕弹算
  sightZoom = { day = { 3.5, 7 }, th = { 3.5 } },   -- TSh-2B-32 炮长瞄准镜 3.5 / 7 倍；夜里主动红外
  weapons = { "gun100d", "coax" } })
-- KPz 70（MBT-70 的联邦德国型；用户 11-28「你把德国的各种载具全部补齐……包括坦克」：美德合作的六十年代主战坦克，豹 2 的前身；
--   原模型 _Muzaev，tools/models/blveh.json mbt70）：50 吨、MB 873 柴油机 1500 马力（30 马力 / 吨）、公路 69 公里 / 时、倒车也快；
--   152 毫米炮 / 导弹发射器 XM150 带自动装弹机，三人车组（驾驶员也坐在炮塔里）；液气悬挂、全稳定；夜里主动红外 / 微光。
--   尺寸、炮塔座圈（手工标的：炮塔前伸很多）、炮耳轴照模型量的（ImportedMeta mbt70）
D.kpz70 = tracked({ cat = "tank", L = 20.6, W = 9.8, H = 7.2, hullH = 4.7, clear = 1.3, speed = 53.7, accel = 6.4, rev = 20.0, turn = 40,
  rw = { n = 6, r = 1.15, x = 3.95, z0 = -7.6, z1 = 7.2 }, skirt = false,
  turret = { pivot = V(0, 3.89, -1.37), size = V(9.0, 2.6, 13.0), style = "round", trav = 40, elev = { -10, 20 }, bustle = 2.0 },
  gun = { pivot = V(0, 1.09, -5.88), len = 8.8, cal = 0.43, fume = true }, coax = V(1.0, 0.9, -5.0),
  sight = V(-1.6, 1.8, -3.8), cupola = V(1.8, 2.4, -1.0),
  smoke = { banks = { { at = V(3.4, 1.6, -3.4), yaw = 40 }, { at = V(-3.4, 1.6, -3.4), yaw = -40 } }, n = 4 },
  sightZoom = { day = { 8, 16 }, th = { 8 } },
  weapons = { "gun152k70", "coax" } })
-- T-34-85（用户 11-28「中国当年买过的坦克你也找模型」：1950～1955 年从苏联买了一千八百来辆，抗美援朝、建军初期的主力；
--   原模型 julianrijken，tools/models/blveh.json t3485）：32 吨、V-2-34 柴油机 500 马力（15.6 马力 / 吨）、公路 54 公里 / 时；
--   85 毫米 ZiS-S-53 手动装填，没有稳定器、没有夜视，TSh-16 4 倍瞄准镜；五人车组（车体机枪手），弹在车体底部和炮塔后壁。
--   尺寸、负重轮（五对克里斯蒂大轮）、炮塔转轴、炮耳轴照模型量的（ImportedMeta t3485）
D.t3485 = tracked({ cat = "tank", L = 17.1, W = 8.2, H = 7.4, hullH = 4.8, clear = 1.1, speed = 42.0, accel = 3.6, rev = 4.7, turn = 30, noStab = true,
  rw = { n = 5, r = 1.05, x = 3.29, z0 = -4.6, z1 = 5.0 }, skirt = false,
  turret = { pivot = V(0.06, 4.13, -1.07), size = V(6.4, 2.3, 7.6), style = "round", trav = 20, elev = { -5, 22 }, bustle = 0.6 },
  gun = { pivot = V(0, 1.3, -2.93), len = 9.0, cal = 0.3, fume = false }, coax = V(0.7, 1.2, -3.3),
  sight = V(-0.8, 1.5, -2.8), cupola = V(-1.0, 2.0, 0.6),
  sightZoom = { day = { 4 } },   -- TSh-16 定倍 4 倍，没有夜视
  weapons = { "gun85", "coax" } })
-- SU-100（用户 11-28「中国当年买过的坦克你也找模型」：五十年代初从苏联买的歼击车，同 T-34-85 一起装备装甲兵；
--   原模型 XxRxX，tools/models/blveh.json su100）：T-34-85 的底盘、31.6 吨、V-2-34 500 马力（15.8 马力 / 吨）、公路 48 公里 / 时；
--   没有炮塔——100 毫米 D-10S 装在车体正面的球形炮盾里：左右各 8°（turret.arc，瞄出射界车体自己转过去，Drive.lua / AIVeh.lua）、
--   俯仰 −3°～+20°；手摇方向机（trav 每秒 8°）；没有稳定器、没有夜视，TSh-19 4 倍瞄准镜；四人车组（驾驶员、车长、炮长、装填手），
--   弹在战斗室两侧、后壁（lay spg：没有炮塔尾舱）；没有并列机枪（只有车组的冲锋枪）。
--   尺寸、负重轮（五对克里斯蒂大轮）、炮盾球心照模型量的（ImportedMeta su100）
D.su100 = tracked({ cat = "tank", L = 16.4, W = 8.7, H = 6.3, hullH = 4.2, clear = 1.1, speed = 37.3, accel = 3.5, rev = 4.7, turn = 30, noStab = true,
  rw = { n = 5, r = 1.16, x = 3.11, z0 = -5.05, z1 = 4.74 }, skirt = false,
  turret = { pivot = V(0.42, 4.34, -5.92), size = V(7.2, 2.0, 6.8), style = "wedge", trav = 8, arc = { -8, 8 }, elev = { -3, 20 }, bustle = 0 },
  gun = { pivot = V(0, 0, 0), len = 10.5, cal = 0.36, fume = false },
  sight = V(-1.0, 0.6, -0.4), cupola = V(1.6, 2.2, 1.6),
  sightZoom = { day = { 4 } },   -- TSh-19 定倍 4 倍
  weapons = { "gun100s" } })

---------------------------------------------------------------- 二战的坦克（12-16，用户「你把坦克从2战开始吧 每个系」「从sketch上找」）
-- Sketchfab 真模型（tools/models/blveh.json：pz3j、pz4h、tiger1、sherman、m26、t34m42、kv1、chiha、chinu、t26；CC-BY-4.0，署名 models/veh/credits.txt）。
--   尺寸照真车（米 × 2.8）；炮塔转轴、炮耳轴、炮口距离照模型量的（ImportedMeta 同名一行：炮塔座圈按炮塔主体的截面量、炮耳按炮那一组的最后端）；
--   车速：公路最高速、倒车（公里 / 时 ÷ 3.6 × 2.8）；accel ≈ 0.22 × 马力 / 吨。都没有稳定器（noStab）、没有夜视（WtOptics none）、没有测距仪（NO_LRF）；
--   观瞄是那个年代的光学瞄准镜（倍率照真镜子）。负重轮那一行是没导入原模型时零件拼车用的（估）
-- III 号坦克 J 型（1941，5 厘米 KwK 39 L/60）：21.5 吨、迈巴赫 HL 120 TRM 300 马力、公路 40 公里 / 时、倒车约 10；五人车组；TZF 5e 2.4 倍
D.pz3j = tracked({ cat = "tank", L = 15.5, W = 8.3, H = 7.0, hullH = 4.7, clear = 1.1, speed = 31.1, accel = 3.1, rev = 7.8, turn = 30, noStab = true,
  rw = { n = 6, r = 0.73, x = 3.4, z0 = -5.3, z1 = 4.7 }, skirt = false,
  turret = { pivot = V(0.1, 4.69, -1.0), size = V(5.0, 2.2, 5.8), style = "round", trav = 15, elev = { -10, 20 }, bustle = 0.8 },
  gun = { pivot = V(-0.035, 0.89, -2.07), len = 6.9, cal = 0.2, fume = false }, coax = V(0.47, 0.84, -2.3),
  sight = V(-0.6, 0.95, -2.0), cupola = V(0, 2.2, 1.6),
  sightZoom = { day = { 2.4 } },
  weapons = { "gun50l60", "coax" } })
-- IV 号坦克 H 型（1943，7.5 厘米 KwK 40 L/48）：25 吨、迈巴赫 HL 120 TRM 300 马力、公路 38 公里 / 时、倒车约 7；炮塔偏左 6.6 厘米（真车如此）；TZF 5f 2.5 倍
D.pz4h = tracked({ cat = "tank", L = 16.5, W = 8.1, H = 7.5, hullH = 4.7, clear = 1.1, speed = 29.6, accel = 2.6, rev = 5.4, turn = 28, noStab = true,
  rw = { n = 8, r = 0.66, x = 3.4, z0 = -5.2, z1 = 5.0 }, skirt = false,
  turret = { pivot = V(-0.12, 4.71, 0.1), size = V(5.2, 2.2, 4.6), style = "round", trav = 14, elev = { -8, 20 }, bustle = 1.0 },
  gun = { pivot = V(0.13, 0.89, -1.99), len = 8.0, cal = 0.27, fume = false }, coax = V(0.6, 0.85, -2.2),
  sight = V(-0.6, 0.95, -1.9), cupola = V(0, 2.4, 1.8),
  sightZoom = { day = { 2.5 } },
  weapons = { "gun75l48", "coax" } })
-- 虎式重型坦克（VI 号 E 型，1942，8.8 厘米 KwK 36 L/56）：57 吨、迈巴赫 HL 230 P45 700 马力、公路 45 公里 / 时、倒车约 10；液压炮塔 12°/秒上下；
--   交错负重轮（每边八轴）；TZF 9b 2.5 倍
D.tiger1 = tracked({ cat = "tank", L = 17.7, W = 10.0, H = 8.4, hullH = 5.2, clear = 1.3, speed = 35.0, accel = 2.7, rev = 7.8, turn = 22, noStab = true,
  rw = { n = 8, r = 1.12, x = 3.9, z0 = -6.0, z1 = 6.0 }, skirt = false,
  turret = { pivot = V(0.02, 5.2, -0.9), size = V(7.0, 2.5, 8.0), style = "round", trav = 12, elev = { -8, 15 }, bustle = 1.2 },
  gun = { pivot = V(-0.14, 0.91, -3.51), len = 11.1, cal = 0.32, fume = false }, coax = V(0.6, 0.85, -3.7),
  sight = V(-0.7, 0.95, -3.4), cupola = V(-1.0, 2.5, 1.3),
  sightZoom = { day = { 2.5 } },
  weapons = { "gun88kwk36", "coax" } })
-- M4 谢尔曼中型坦克（1941 年定型，75 毫米 M3）：30.3 吨、大陆 R975 星形发动机 400 马力、公路 38.6 公里 / 时、倒车约 6；液压炮塔 24°/秒；
--   真车有垂直向陀螺稳定器（常被乘员关掉；游戏里按没有算）；M70F 3 倍望远镜
D.sherman = tracked({ cat = "tank", L = 16.4, W = 7.3, H = 7.7, hullH = 5.0, clear = 1.2, speed = 30.0, accel = 2.9, rev = 4.7, turn = 26, noStab = true,
  rw = { n = 6, r = 0.71, x = 3.0, z0 = -5.0, z1 = 4.8 }, skirt = false,
  turret = { pivot = V(0, 5.03, -0.2), size = V(5.4, 2.4, 6.6), style = "round", trav = 24, elev = { -10, 25 }, bustle = 1.0 },
  gun = { pivot = V(0, 0.87, -2.07), len = 5.65, cal = 0.27, fume = false }, coax = V(0.55, 0.85, -2.3),
  sight = V(-0.6, 1.1, -1.9), cupola = V(0.9, 2.3, 0.5),
  sightZoom = { day = { 3 } },
  weapons = { "gun75m3", "coax" } })
-- M4A4 谢尔曼（中国驻印军 / 远征军 1944 年的美援车；用户的中系二级）：车体加长（6.06 米）、克莱斯勒 A57 多排发动机 425 马力、31.6 吨、公路 40 公里 / 时；
--   模型借 M4（ImportedMeta 的 alias m4a4 → sherman），炮、弹同 M4
D.m4a4 = variant(D.sherman, { like = "sherman", L = 17.0, speed = 31.1, accel = 3.0 })
-- M26 潘兴重型坦克（1945，90 毫米 M3）：41.9 吨、福特 GAF 500 马力、公路 40 公里 / 时、倒车约 10；液压炮塔 24°/秒；M71C 4 倍望远镜
D.m26 = tracked({ cat = "tank", L = 17.7, W = 9.8, H = 7.8, hullH = 4.3, clear = 1.2, speed = 31.1, accel = 2.6, rev = 7.8, turn = 24, noStab = true,
  rw = { n = 6, r = 0.92, x = 3.8, z0 = -5.6, z1 = 5.0 }, skirt = false,
  turret = { pivot = V(0, 4.3, -1.0), size = V(6.3, 2.4, 8.0), style = "round", trav = 24, elev = { -10, 20 }, bustle = 1.6 },
  gun = { pivot = V(0.08, 1.83, -3.27), len = 12.4, cal = 0.33, fume = false }, coax = V(0.6, 1.8, -3.5),
  sight = V(-0.7, 1.9, -3.2), cupola = V(1.0, 2.6, 0.5),
  sightZoom = { day = { 4 } },
  weapons = { "gun90m3", "coax" } })
-- T-34 中型坦克（1942 年型，76.2 毫米 F-34）：30.9 吨、V-2-34 柴油机 500 马力（16 马力 / 吨）、公路 54 公里 / 时、倒车约 7；四人车组；TMFD-7 2.5 倍
D.t34m42 = tracked({ cat = "tank", L = 16.6, W = 8.4, H = 7.3, hullH = 4.8, clear = 1.1, speed = 42.0, accel = 3.6, rev = 5.4, turn = 30, noStab = true,
  rw = { n = 5, r = 1.16, x = 3.2, z0 = -4.8, z1 = 4.8 }, skirt = false,
  turret = { pivot = V(0, 4.77, -1.2), size = V(5.1, 2.4, 5.8), style = "round", trav = 25, elev = { -5, 26 }, bustle = 0.8 },
  gun = { pivot = V(0, 1.94, -1.86), len = 5.66, cal = 0.28, fume = false }, coax = V(0.5, 1.9, -2.0),
  sight = V(-0.6, 2.0, -1.8), cupola = V(0, 2.5, 0.5),
  sightZoom = { day = { 2.5 } },
  weapons = { "gun76f34", "coax" } })
-- KV-1 重型坦克（1941 年型，76.2 毫米 ZiS-5）：47.5 吨、V-2K 600 马力、公路 35 公里 / 时、倒车约 5；炮塔转得慢（12°/秒上下）；五人车组；2.5 倍
D.kv1 = tracked({ cat = "tank", L = 18.9, W = 9.3, H = 7.6, hullH = 4.84, clear = 1.2, speed = 27.2, accel = 2.8, rev = 3.9, turn = 22, noStab = true,
  rw = { n = 6, r = 0.84, x = 3.5, z0 = -6.0, z1 = 5.5 }, skirt = false,
  turret = { pivot = V(0, 4.84, -1.0), size = V(5.2, 2.6, 7.0), style = "round", trav = 12, elev = { -5, 25 }, bustle = 1.0 },
  gun = { pivot = V(0.11, 1.45, -2.45), len = 6.44, cal = 0.28, fume = false }, coax = V(0.6, 1.4, -2.6),
  sight = V(-0.7, 1.5, -2.3), cupola = V(0, 2.7, 0.8),
  sightZoom = { day = { 2.5 } },
  weapons = { "gun76zis5", "coax" } })
-- 九七式中战车 Chi-Ha（1938，57 毫米九七式短炮）：15 吨、三菱 SA12200VD 柴油机 170 马力、公路 38 公里 / 时；炮塔偏在车体右边（真车如此）；
--   低初速炮（349 米 / 秒），远了要抬很高；四人车组；2.5 倍（估）
D.chiha = tracked({ cat = "tank", L = 15.5, W = 6.5, H = 6.2, hullH = 4.4, clear = 1.1, speed = 29.6, accel = 2.5, rev = 6.2, turn = 30, noStab = true,
  rw = { n = 6, r = 0.75, x = 2.6, z0 = -4.6, z1 = 4.4 }, skirt = false,
  turret = { pivot = V(0.7, 4.42, -0.6), size = V(3.6, 2.0, 4.4), style = "round", trav = 15, elev = { -9, 11 }, bustle = 0.3 },
  gun = { pivot = V(0.06, 1.28, -1.55), len = 2.67, cal = 0.22, fume = false }, coax = V(0.4, 1.2, -1.6),
  sight = V(-0.5, 1.3, -1.4), cupola = V(-0.2, 2.2, 0.0),
  sightZoom = { day = { 2.5 } },
  weapons = { "gun57t97", "coax" } })
-- 三式中战车 Chi-Nu（1944，75 毫米三式战车炮）：18.8 吨、三菱一〇〇式 V-12 柴油机 240 马力、公路 39 公里 / 时；大炮塔（尾舱很长）手摇方向机；五人车组；3 倍（估）
D.chinu = tracked({ cat = "tank", L = 16.0, W = 6.5, H = 7.3, hullH = 4.37, clear = 1.1, speed = 30.3, accel = 2.8, rev = 6.2, turn = 28, noStab = true,
  rw = { n = 6, r = 0.75, x = 2.6, z0 = -4.6, z1 = 4.6 }, skirt = false,
  turret = { pivot = V(0, 4.37, -1.0), size = V(5.0, 2.0, 6.8), style = "round", trav = 10, elev = { -10, 20 }, bustle = 2.0 },
  gun = { pivot = V(0.08, 1.5, -1.72), len = 6.83, cal = 0.28, fume = false }, coax = V(0.5, 1.4, -1.9),
  sight = V(-0.6, 1.5, -1.6), cupola = V(-0.8, 2.6, 0.2),
  sightZoom = { day = { 3 } },
  weapons = { "gun75t3", "coax" } })
-- T-26 轻型坦克（1933 年型，45 毫米 20-K；1938 年苏联援华的就是这一型）：10.3 吨、GAZ T-26 汽油机 97 马力、公路 31 公里 / 时；
--   炮塔偏左；三人车组；TOP 2.5 倍
D.t26 = tracked({ cat = "tank", L = 13.0, W = 6.8, H = 6.3, hullH = 4.36, clear = 1.1, speed = 24.1, accel = 2.1, rev = 4.7, turn = 32, noStab = true,
  rw = { n = 8, r = 0.42, x = 2.8, z0 = -4.2, z1 = 3.6 }, skirt = false,
  turret = { pivot = V(-0.39, 4.36, 0.3), size = V(4.4, 2.0, 5.2), style = "round", trav = 20, elev = { -6, 22 }, bustle = 0.8 },
  gun = { pivot = V(0, 1.03, -2.09), len = 4.55, cal = 0.18, fume = false }, coax = V(0.45, 1.0, -2.2),
  sight = V(-0.5, 1.1, -1.9), cupola = V(0.4, 2.2, 0.6),
  sightZoom = { day = { 2.5 } },
  weapons = { "gun45", "coax" } })
-- 69-II 式（1982 出口型）：同一个车体、580 马力，炮控稳定器、激光测距、尾翼稳定脱壳穿甲弹；同一个模型（ImportedMeta 的 alias）
--   11-27：like = 59 式（HudIcons 只拍了 59 式：驾驶界面的剪影退到它）；有稳定器（noStab = false：59 式那一型是 true，深拷会拷过来）
D.type69 = variant(D.type59, { like = "type59", noStab = false, accel = 3.5, speed = 38.9, weapons = { "gun100d69", "coax" }, sightZoom = { day = { 3.5, 7 }, th = { 4 } } })
D.ztz96 = tracked({ cat = "tank", L = 20.5, W = 9.8, H = 7.0, hullH = 4.0, clear = 1.3, speed = 50.6, accel = 5.2, rev = 14.0, turn = 36,
  rw = { n = 6, r = 1.1, x = 3.85, z0 = -7.0, z1 = 6.7 }, era = true, skirt = true,
  turret = { pivot = V(0, 4.0, 0.4), size = V(6.8, 2.2, 7.0), style = "round", trav = 38, elev = { -6, 16 }, bustle = 1.2 },
  gun = { pivot = V(0, 0.9, -3.0), len = 14, cal = 0.45, fume = true }, coax = V(1.0, 0.9, -3.2),
  sight = V(-1.7, 2.0, -2.2), cupola = V(1.6, 2.2, 0.4),
  smoke = { banks = { { at = V(3.1, 1.4, -1.2), yaw = 40 }, { at = V(-3.1, 1.4, -1.2), yaw = -40 } }, n = 4 },
  weapons = { "gun125", "coax" } })
-- 11-27 拆开重叠的版本：科技树 96 式、96A 原来写 base（借 ztz96：它其实是 96B——43 吨、1000 马力、DTC10、三代热像、FY 爆反）
-- 96 式（1997）：41 吨、12150ZLA 730 马力、公路 57 公里 / 时（估）；ZPT-98 125 毫米、DTW-125 I 型、40 发（估）；激光测距 + 计算机、微光夜视；
--   没有爆反（模型上 96B 的 FY 块不起作用：noEra；era = false：没导入原模型、零件拼的时候也不画首上、炮塔的爆反块，同 T-80B）
D.ztz96base = variant(D.ztz96, { like = "ztz96", noEra = true, era = false, speed = 44.3, accel = 3.9, weapons = { "gun125c96", "coax" } })
-- 96A（2006）：42.8 吨、800 马力（另说 865，估）、公路 65 公里 / 时；DTW-125 II 型、41 发；数字火控（猎歼）、第二代热像；
--   箭形 FY-4 爆反（改装页默认 FY-4，TankMods.FOR.ztz96a；96B 同样默认 FY-4，见 TankMods）
D.ztz96a = variant(D.ztz96, { like = "ztz96", speed = 50.6, accel = 4.1, weapons = { "gun125c99", "coax" } })
-- T-90M「突破-3」（用户 11-24「没事干了就去找俄系」）：46.5 吨、V-92S2F 1130 马力、公路 60 公里 / 时；2A46M-5 125 毫米滑膛炮、转盘式自动装弹机（22 发）；
--   三人车组：炮长左、车长右（同 99A）；炮塔正面、侧面、首上、侧裙板都是「化石」（Relikt）重型爆反；原模型 mansoorsajidp（带车内）
D.t90m = tracked({ lws = true, cat = "tank", ess = true, L = 20.5, W = 10.2, H = 6.4, hullH = 4.4, clear = 1.3, speed = 46.7, accel = 5.3, rev = 4.7, turn = 36,
  rw = { n = 6, r = 1.14, x = 3.93, z0 = -6.7, z1 = 5.4 }, era = true, skirt = true,
  turret = { pivot = V(0, 4.3, 0.34), size = V(7.0, 2.0, 7.4), style = "round", trav = 40, elev = { -6, 14 }, bustle = 1.6 },
  gun = { pivot = V(0, 1.28, -2.31), len = 14, cal = 0.45, fume = true }, coax = V(1.0, 0.9, -3.0),
  sight = V(-1.8, 2.0, -2.0), cupola = V(1.6, 2.1, 0.4),
  smoke = { banks = { { at = V(3.2, 1.3, -1.6), yaw = 40 }, { at = V(-3.2, 1.3, -1.6), yaw = -40 } }, n = 6 },
  sightZoom = { day = { 4, 12 }, th = { 3.7, 12 } },   -- 「松树-U」炮长瞄准镜：昼光 4 / 12 倍，热像（Catherine-FC）宽 3.7、窄 12 倍
  weapons = { "gun125r", "coax" } })
-- T-90A（2004，11-27 拆开重叠的版本：原来写 base 借 T-90M）：46.5 吨、V-92S2 1000 马力、60 公里 / 时；2A46M-2 125 毫米（2006 年以后换 2A46M-5）、
--   3BM42「芒果」/ 3BK31 / 3OF26 / 9M119M「反射」、43 发；焊接炮塔、接触-5（模型上 T-90M 的块照用，改装页照 T-90M）；
--   1A45T「额尔齐斯」火控、1G46M 炮长镜（昼光 2.7–12 倍）、ESSA 热像（二代，4 / 12 倍，估）；「窗帘-1」光电对抗
D.t90a = variant(D.t90m, { like = "t90m", speed = 46.7, accel = 4.7, weapons = { "gun125m2", "coax" }, sightZoom = { day = { 2.7, 12 }, th = { 4, 12 } } })
-- T-80U（用户 11-25「需要模型自己找」：科技树 T-80 一族原来借 T-90M，换成真 T-80U）：46 吨、GTD-1250 燃气轮机 1250 马力、公路 70 公里 / 时
--   （起步、加速是苏系里最快的）；2A46M-1 125 毫米滑膛炮、「篮子」式自动装弹机（28 发）、3BM42「芒果」脱壳穿甲弹；炮塔正面、首上挂「接触-5」
--   重型爆反（原模型上就有，EraMeta）；三人车组：炮长左、车长右；原模型 javanilga
D.t80u = tracked({ cat = "tank", ess = true, turbine = true, L = 19.6, W = 10.1, H = 6.2, hullH = 3.9, clear = 1.3, speed = 54.4, accel = 6.0, rev = 8.6, turn = 38,
  rw = { n = 6, r = 0.95, x = 3.95, z0 = -6.05, z1 = 5.41 }, era = true, skirt = true,
  turret = { pivot = V(0, 3.73, -0.77), size = V(7.6, 2.0, 7.2), style = "round", trav = 36, elev = { -5, 14 }, bustle = 1.2 },
  gun = { pivot = V(0, 0.65, -2.63), len = 13.7, cal = 0.45, fume = true }, coax = V(1.1, 0.65, -3.0),
  sight = V(-2.0, 1.9, -2.4), cupola = V(3.0, 2.6, -0.3),
  smoke = { banks = { { at = V(3.3, 1.3, -1.8), yaw = 40 }, { at = V(-3.3, 1.3, -1.8), yaw = -40 } }, n = 4 },
  sightZoom = { day = { 3.6, 12 }, th = { 5.5 } },   -- 1G46 炮长瞄准镜：昼光 3.6–12 倍；夜视「布兰-PA」5.5 倍
  weapons = { "gun125u", "coax" } })
-- T-80B（1978）：42.5 吨、GTD-1000TF 1100 马力；2A46-2 炮、3BM22「别针」；还没有爆反（模型是 T-80U，科技树上写「同族模型」）；TPD-K1 瞄准镜 8 倍
--   11-27：借来的 T-80U 模型上的 22 格接触-5 原来照样起作用（TankMods.eraOf 按模型拿 EraMeta）——noEra 挡住
D.t80b = variant(D.t80u, { like = "t80u", noEra = true, speed = 54.4, accel = 5.7, rev = 8.6, era = false, weapons = { "gun125b", "coax" }, sightZoom = { day = { 8 }, th = { 5.5 } } })
-- T-80BVM（2018）：T-80B 的大改，GTD-1250TF 1250 马力、2A46M-4 炮打 3BM60「铅-2」、「化石」重型爆反、「松树-U」热像瞄准镜
D.t80bvm = variant(D.t80u, { weapons = { "gun125r", "coax" }, sightZoom = { day = { 4, 12 }, th = { 3.7, 12 } } })
-- T-64A / T-64B（用户 11-25「还有很多没有建模」：原来借 T-80B，换成真 T-64，原模型 MirzaArrafiERV_45）：哈尔科夫的第一代苏联主战坦克，
--   38 吨、5TDF 两冲程对置活塞柴油机 700 马力、公路 60 公里 / 时，倒车很慢（4 公里 / 时）；自动装弹机、三人车组（炮长在左、车长在右）；
--   首上是钢 + 玻璃钢的复合装甲（K 型），炮塔铸钢里夹铝；尺寸、负重轮、转轴、炮耳轴照模型量的（ImportedMeta t64）
D.t64a = tracked({ cat = "tank", L = 18.3, W = 9.2, H = 6.7, hullH = 4.2, clear = 1.4, speed = 46.7, accel = 4.1, rev = 3.2, turn = 36,
  rw = { n = 6, r = 0.82, x = 3.54, z0 = -5.52, z1 = 5.88 }, skirt = true,
  turret = { pivot = V(0, 3.68, 0.53), size = V(7.4, 2.0, 7.0), style = "round", trav = 30, elev = { -6, 14 }, bustle = 1.0 },
  gun = { pivot = V(0, 0.87, -3.02), len = 14.1, cal = 0.45, fume = true }, coax = V(1.1, 0.87, -3.3),
  sight = V(-2.0, 1.9, -2.6), cupola = V(2.9, 2.5, -0.2),
  smoke = { banks = { { at = V(3.2, 1.3, -1.6), yaw = 40 }, { at = V(-3.2, 1.3, -1.6), yaw = -40 } }, n = 4 },
  sightZoom = { day = { 8 }, th = { 5.5 } },   -- TPD-2-49 炮长瞄准镜 8 倍；TPN-1-49-23 夜视 5.5 倍（主动红外）
  weapons = { "gun125a", "coax" } })
-- T-64B（1976）：39 吨、同一台 700 马力；2A46-2 炮、3BM22「别针」，1G42 激光测距瞄准镜（3.9～9.5 倍）、新的火控计算机
--   （9M112「眼镜蛇」炮射导弹游戏里没有）；首上、炮塔正面加厚
D.t64b = variant(D.t64a, { accel = 4.0, weapons = { "gun125b", "coax" }, sightZoom = { day = { 3.9, 9.5 }, th = { 5.5 } } })
-- 74 式（用户 11-25「还有很多没有建模」：原来借豹 1，换成真 74 式，原模型 jonathanto99）：陆上自卫队第一代自研主战坦克，38 吨、
--   三菱 10ZF 风冷柴油机 720 马力、公路 53 公里 / 时；油气悬挂能整车升降、前后左右俯仰（炮俯角大）；L7 系列 105 毫米线膛炮，
--   75 式脱壳穿甲弹；激光测距、弹道计算机；四人车组（炮长、车长在右）；尺寸、负重轮、转轴、炮耳轴照模型量的（ImportedMeta type74）
D.type74 = tracked({ cat = "tank", L = 18.5, W = 9.0, H = 7.2, hullH = 4.6, clear = 1.8, speed = 41.2, accel = 4.2, rev = 15.6, turn = 38,
  rw = { n = 5, r = 1.1, x = 3.49, z0 = -5.29, z1 = 4.81 }, skirt = false,
  turret = { pivot = V(-0.08, 4.28, -0.88), size = V(7.6, 2.2, 7.8), style = "round", trav = 32, elev = { -12, 15 }, bustle = 1.8 },
  gun = { pivot = V(0, 0.4, -4.62), len = 9.9, cal = 0.36, fume = true }, coax = V(-0.9, 0.4, -4.4),
  sight = V(1.7, 1.9, -2.4), cupola = V(1.8, 2.6, 0.6),
  smoke = { banks = { { at = V(3.4, 1.4, -1.0), yaw = 40 }, { at = V(-3.4, 1.4, -1.0), yaw = -40 } }, n = 3 },
  sightZoom = { day = { 8 }, th = { 8 } },   -- J2 炮长瞄准镜 8 倍；夜里是主动红外（炮塔左边的大探照灯）
  weapons = { "gun105l7", "coax" } })
-- 74 式改（1993）：38.7 吨；热像仪、侧裙板、93 式尾翼稳定脱壳穿甲弹（游戏里按 DM33（105）算）
D.type74g = variant(D.type74, { lws = true, skirt = true, accel = 4.1, weapons = { "gun105a5", "coax" }, sightZoom = { day = { 8 }, th = { 8 } } })
-- 猎豹（用户 11-25「还有很多没有建模」：原来借 PGZ-07，换成真猎豹）：豹 1 底盘、47.5 吨、MTU MB 838 830 马力、公路 65 公里 / 时；
--   炮塔两侧各一门 35 毫米厄利空 KDA（每门 550 发 / 分），后面的搜索雷达一直转、前面的跟踪雷达；三人车组。
--   12-02 换模型（用户发的 OUTPISTON 的「Gepard 1A2」：带贴图、真实尺寸，tools/models/blveh.json gepard1a2；原来 Scout 的那个没有贴图，
--   留给没重新导入的地点——ImportedMeta old）：尺寸、负重轮、转轴、炮口照新模型（两根炮管离耳轴 ±2.51 格）
D.gepard1a1 = tracked({ cat = "aa", L = 21.3, W = 9.5, H = 9.1, hullH = 4.9, clear = 1.2, speed = 50.6, accel = 3.9, rev = 19.4, turn = 40,
  rw = { n = 7, r = 0.91, x = 3.78, z0 = -6.78, z1 = 5.15 }, skirt = true,
  turret = { pivot = V(0, 4.53, -2.5), size = V(7.3, 3.6, 12.5), style = "spaag", trav = 90, elev = { -10, 85 }, radar = true, twin = 5.0 },
  gun = { pivot = V(0, 2.28, 2.31), len = 10.7, cal = 0.24, barrels = { V(-2.51, -0.04, 0), V(2.51, -0.04, 0) } }, sight = V(-0.84, 4.2, -1.93),
  smoke = { banks = { { at = V(3.57, 0.94, -0.6), yaw = 35 }, { at = V(-3.57, 0.94, -0.6), yaw = -35 } }, n = 4 },   -- 炮塔两侧、炮舱下面的两组四联装（模型上量的）
  weapons = { "ac35" } })
-- 猎豹 1A2（1998）：新的火控计算机、热像仪、新的脱壳穿甲弹（FAPDS），雷达升级；模型上两边炮舱外侧各一具双联「毒刺」发射箱
--   （真车做过加装毒刺的试验型；1A1 的模型把这几块藏掉，VariantLooks）——四枚红外弹，Q 锁住飞机再发（sam.tubes：四个筒口，炮耳轴系）
D.gepard1a2 = variant(D.gepard1a1, { accel = 3.8, weapons = { "ac35", "sfim92" },
  sam = { tubes = { V(-4.41, 0.22, -2.7), V(4.41, 0.22, -2.7), V(-4.41, -0.34, -2.7), V(4.41, -0.34, -2.7) } } })
-- BMP-2（用户 11-25「还有很多没有建模」：原来借 BMP-1，换成真 BMP-2，原模型 Scout）：14.3 吨、UTD-20 300 马力、公路 65 公里 / 时、能浮渡；
--   双人炮塔：2A42 30 毫米机关炮、PKT 并列机枪、炮塔顶上 9M113「竞技」反坦克导弹（半自动有线制导）；后面坐 7 个步兵；
--   尺寸、负重轮、转轴照模型量的（炮耳轴给在防盾里，ImportedMeta bmp2）
D.bmp2 = tracked({ cat = "apc", L = 18.9, W = 8.7, H = 6.9, hullH = 5.1, clear = 1.2, speed = 50.6, accel = 4.6, rev = 7.8, turn = 40, amphib = true, boat = true,
  rw = { n = 6, r = 0.84, x = 3.63, z0 = -3.85, z1 = 5.64 }, skirt = false,
  turret = { pivot = V(0.11, 1.66, 2.41), size = V(5.2, 1.6, 5.2), style = "ifv", trav = 35, elev = { -5, 74 } },
  gun = { pivot = V(-0.02, 3.81, -2.55), len = 5.8, cal = 0.18 }, coax = V(0.5, 3.6, -2.3),
  sight = V(-1.0, 4.4, -1.0),
  smoke = { banks = { { at = V(2.2, 4.0, 0.8), yaw = 40 }, { at = V(-2.2, 4.0, 0.8), yaw = -40 } }, n = 3 },
  sightZoom = { day = { 6 }, th = { 5.3 } },   -- BPK-1-42 炮长瞄准镜：昼光 6 倍、夜视 5.3 倍
  weapons = { "ac2a42", "konkurs", "coax" }, seats = 8 })
-- BMP-2M（2000 年代）：「海岸」战斗模块——同一门 2A42，炮塔两侧四联装 9M133「短号」，BPK-3-42 热像瞄准镜（模型还是 BMP-2 的炮塔，科技树写「同族模型」）
D.bmp2m = variant(D.bmp2, { weapons = { "ac2a42", "kornet", "coax" }, sightZoom = { day = { 4, 12 }, th = { 3.6, 12 } } })
-- BMPT「终结者」坦克支援战车（用户 11-29「做完这些再做个bmpt」，又指定了模型「bmpt用这个」：rran81 为 WARNO 模组自己做的，
--   tools/models/blveh.json bmpt）：T-90 底盘的原版终结者（Object 199「框架」，2011 年起少量装备）：47 吨、V-92S2 1000 马力、公路 60 公里 / 时；
--   无人战斗模块：两门 2A42 30 毫米机关炮（共 850 发）+ 并列 PKTM 机枪、两侧四具 9M120「攻击-T」反坦克导弹（800 毫米、5.8 公里），
--   模块俯仰 −5°～+45°（打楼上、山坡上的目标）；车头两具 AG-17D 30 毫米自动榴弹发射器（这一版没做）；
--   五人车组：驾驶员和两名榴弹手在车头，炮长、车长在模块下面的车体里（WtDamage lay = "bmpt"）；车体照 T-90A（接触-5、侧裙板「化石」块）；
--   炮长「松树-U」型瞄准镜（昼光 4 / 12 倍、热像，估：同 T-90M）。尺寸、负重轮、炮塔座圈、炮耳轴照模型量的（ImportedMeta bmpt）
-- 11-29（用户「你根据战雷资料把bmpt功能都实现哈」，战雷维基 ussr_bmpt）：前进 60、倒车 4 公里 / 时（rev 3.1）；炮长热像 4～12 倍、激光测距；
--   双重控制（dualCtl：炮长没了车长直接接着打，Wt.lua）；发动机烟幕（ess：U 键，Armor.lua）；激光告警、附加爆反、推土铲照改装
D.bmpt = tracked({ lws = true, cat = "tank", L = 19.3, W = 10.5, H = 8.6, hullH = 4.9, clear = 1.3, speed = 46.7, accel = 4.7, rev = 3.1, turn = 36, dualCtl = true, ess = true,
  rw = { n = 6, r = 1.02, x = 3.77, z0 = -5.72, z1 = 5.14 }, skirt = true,
  turret = { pivot = V(0, 3.87, 0.44), size = V(6.5, 2.6, 7.6), style = "ifv", trav = 40, elev = { -5, 45 } },
  -- 11-29（用户「猎豹这类双联防空炮还是从两门炮中间出弹」）：猎豹、PGZ-07、铠甲-S1 的两门炮也照这个左右交替（gun.barrels），原来从两门炮中间出弹
-- barrels：两门 2A42 的炮管（炮耳轴系：左右各 0.45 格、比耳轴低 0.13 格，照模型量的）——用户 11-29「bmpt好像是交替开火的 两个机炮」：
  --   一发左一发右轮流打（合起来 2 × 550 发 / 分），炮口火光、曳光、后坐都在打的那一门（VehDefs.muzzle 的 bi、View 的 vehRecoil）
  gun = { pivot = V(0.02, 2.77, 1.78), len = 7.1, cal = 0.2, barrels = { V(-0.46, -0.13, 0), V(0.44, -0.13, 0) } }, coax = V(0.6, 2.75, -1.6),
  sight = V(-1.3, 3.4, -1.2), cupola = V(1.3, 3.7, 0.6),
  atgmAt = V(3.2, 2.8, -1.4),   -- 右侧那两具「攻击-T」发射筒的口（模块两侧，跟着炮一起俯仰）
  -- 两具 AG-30M（车体顶前角、驾驶员左右两边的装甲罩里，车的底座系；照模型量的：原模型 Tourelle_03 / 04 的原点是转轴、Canon_03 / 04 是伸出罩口的炮管）：
  --   at 炮口（朝正前方时）、piv 转轴——炮管、炮座（模型 Agl1 / Agl2 组）绕它转向打的方向（View 的 agl 组；用户 11-29「两具 AG-30M 模型上不会转」）；
  --   arc 射界（度，往右为正）、elev 俯仰、crew 管它的榴弹手
  agl = { at = { V(-3.79, 4.3, -4.88), V(3.79, 4.3, -4.88) }, piv = { V(-3.79, 4.3, -4.18), V(3.79, 4.3, -4.18) },
    arc = { { -27, 5 }, { -5, 27 } }, elev = { -5, 20 }, crew = { "aglL", "aglR" }, rate = 0.15 },
  smoke = { banks = { { at = V(3.0, 2.0, -1.2), yaw = 40 }, { at = V(-3.0, 2.0, -1.2), yaw = -40 } }, n = 6 },
  sightZoom = { day = { 4, 12 }, th = { 4, 12 } },
  weapons = { "ac30x2", "ataka", "ag30", "pkt" } })
-- 08 式轮式步兵战车（改）（用户 11-29「做完这些再做个bmpt和中系步战车」：Sketchfab 上没被扒过的中国步战车只有 EXcalibur117 的两辆，
--   这辆车体照真的 08 式 8×8，炮塔是作者原创的改型方案；tools/models/blveh.json zbl08g——原模型没有贴图，林地迷彩是转换时生成的）：
--   真车 2009 年前后装备，21 吨、道依茨 BF6M1015C 440 马力、公路 100 公里 / 时，能浮渡（水上 8 公里 / 时）；
--   武器照真车：ZPT-99 30 毫米机关炮（400 发）+ 并列 7.62 毫米机枪 + 红箭-73C 反坦克导弹；三人车组 + 七名步兵（后门下车）；
--   车体钢装甲（正面挡 12.7 毫米、加挂板防 25 毫米，估）。尺寸、四根轴、车轮、炮塔座圈、炮耳轴照模型量的（ImportedMeta zbl08g）
D.zbl08g = wheeled({ cat = "apc", L = 22.4, W = 8.6, H = 8.4, hullH = 6.0, clear = 1.1, speed = 77.8, accel = 4.3, rev = 15.6, turn = 40, amphib = true, boat = true,
  axles = { -6.40, -2.56, 2.71, 6.57 }, steer = 2, wr = 1.63, ww = 1.28, wx = 3.43,
  turret = { pivot = V(0, 6.03, 1.53), size = V(6.3, 2.3, 7.5), style = "ifv", trav = 40, elev = { -8, 50 } },
  gun = { pivot = V(0, 0.99, -2.67), len = 6.9, cal = 0.2 }, coax = V(0.7, 0.9, -2.4),
  sight = V(-1.3, 1.9, -1.8), cupola = V(1.2, 2.4, 0.4),
  atgmAt = V(2.6, 1.9, 0.4),   -- 炮塔右侧的发射筒
  smoke = { banks = { { at = V(2.6, 1.2, -1.6), yaw = 40 }, { at = V(-2.6, 1.2, -1.6), yaw = -40 } }, n = 4 },
  sightZoom = { day = { 4, 12 }, th = { 4, 12 } },   -- 炮长昼光 / 热像（估）
  weapons = { "zpt99", "hj73c", "coax" }, seats = 10 })
-- 04 式履带步兵战车（改）（用户 11-29 的差距清单「04 式改：ZBD-04AG 模型下好了，还没接进游戏」；同 08 式改是 EXcalibur117 的模型：
--   车体照真的 04A 式，炮塔是作者原创的改型方案；tools/models/blveh.json zbd04g——原模型没有贴图，林地迷彩是转换时生成的）：
--   真车 04A 式 2011 年前后装备，24.5 吨左右、590 马力、公路 65 公里 / 时，能浮渡（水上 6 公里 / 时）；三人车组 + 七名步兵（后门下车）；
--   发动机前置（主动轮在车头）。改型炮塔照模型上有的：一门带多孔护套的长身管 30 毫米炮（按 ZPT-99 算）、炮塔左侧 2×2 四联发射箱
--   （四根 1.2 米长的发射筒，游戏里当红箭-73C，四枚待发）、炮塔右侧九管火箭巢（80 毫米杀爆火箭弹）、
--   车顶 12.7 毫米遥控武器站（tools/models/vehrws.py 拆出来的，第四栏）；
--   车体焊接钢 + 附加装甲（正面防 25～30 毫米，估）。尺寸、负重轮、炮塔座圈、炮耳轴照模型量的（ImportedMeta zbd04g）
D.zbd04g = tracked({ lws = true, cat = "apc", L = 19.0, W = 9.3, H = 8.2, hullH = 5.1, clear = 1.2, speed = 50.6, accel = 5.0, rev = 15.6, turn = 36, amphib = true, boat = true,
  rw = { n = 6, r = 0.95, x = 3.61, z0 = -5.55, z1 = 5.73 }, skirt = true,
  turret = { pivot = V(0, 4.81, 0.49), size = V(6.7, 2.0, 7.3), style = "ifv", trav = 40, elev = { -8, 55 } },
  gun = { pivot = V(0, 0.97, -1.57), len = 7.25, cal = 0.2 }, coax = V(0.6, 0.97, -1.4),
  sight = V(-1.0, 1.4, -1.6), cupola = V(-1.2, 1.9, 0.2),
  atgmAt = V(-3.42, 1.63, 0.0),   -- 炮塔左侧四联发射箱的口（模型上那四根筒的前端）
  -- 炮塔右侧九管火箭巢的九个管口（炮塔系；照模型量的：三排错开，上下排 x 3.14 / 3.42 / 3.70，中排 3.28 / 3.56 / 3.84）
  rkt = { at = { V(3.14, 1.96, -0.84), V(3.42, 1.96, -0.84), V(3.70, 1.96, -0.84), V(3.28, 1.74, -0.84), V(3.56, 1.74, -0.84), V(3.84, 1.74, -0.84),
    V(3.14, 1.51, -0.84), V(3.42, 1.51, -0.84), V(3.70, 1.51, -0.84) } },
  smoke = { banks = { { at = V(3.3, 1.1, -0.8), yaw = 40 }, { at = V(-3.3, 1.1, -0.8), yaw = -40 } }, n = 4 },
  sightZoom = { day = { 4, 12 }, th = { 4, 12 } },   -- 炮长昼光 / 热像（估）
  weapons = { "zpt99", "hj73c4", "rkt9", "coax" }, seats = 10 })
-- 豹 2A6（用户 11-25「需要模型自己找」：原来借 M1A2）：59.9 吨、MTU MB 873 1500 马力、公路 72 公里 / 时；莱茵金属 Rh-120 L/55 120 毫米滑膛炮、
--   DM53 钨合金尾翼稳定脱壳穿甲弹；炮塔正面楔形附加装甲；四人车组：炮长、车长在右，装填手在左（并列机枪在炮左边）；原模型 mansoorsajidp
D.leo2a6 = tracked({ cat = "tank", L = 22.4, W = 10.5, H = 8.4, hullH = 5.3, clear = 1.5, speed = 56.0, accel = 5.3, rev = 24.1, turn = 36,
  rw = { n = 7, r = 1.15, x = 3.78, z0 = -7.28, z1 = 6.93 }, era = false, skirt = true,
  turret = { pivot = V(0, 4.69, -3.08), size = V(8.8, 2.5, 10.0), style = "wedge", trav = 40, elev = { -9, 20 }, bustle = 2.8 },
  gun = { pivot = V(0, 0.87, -3.62), len = 12.1, cal = 0.42 }, coax = V(-1.0, 0.87, -3.6),
  sight = V(2.0, 2.4, -3.2), cupola = V(1.8, 3.0, 1.0),
  smoke = { banks = { { at = V(4.2, 2.0, 1.5), yaw = 60 }, { at = V(-4.2, 2.0, 1.5), yaw = -60 } }, n = 8 },
  sightZoom = { day = { 3, 12 }, th = { 3, 12 } },   -- EMES-15 炮长主瞄准镜：昼光 3 / 12 倍，WBG-X 热像 3 / 12 倍
  weapons = { "gun120l55", "coax" } })
-- 豹 2A7V（用户 11-25「坦克单独找建模很多坦克没有建模」：原来借 2A6，换成真模型，MirzaArrafiERV_45）：66.5 吨、1500 马力、公路 68 公里 / 时；
--   Rh-120 L/55A1（游戏里按 DM53 算）；炮塔、车体加了新一代模块装甲，车顶有遥控武器站；转轴、炮耳轴照模型量的（ImportedMeta leo2a7v）
D.leo2a7v = variant(D.leo2a6, { L = 22.0, W = 10.3, H = 8.6, hullH = 4.5, speed = 52.9, accel = 5.0, rev = 24.1,
  turret = { pivot = V(0.03, 4.5, -1.8), size = V(8.8, 2.6, 10.6), style = "wedge", trav = 40, elev = { -9, 20 }, bustle = 3.0 },
  gun = { pivot = V(-0.03, 0.88, -5.47), len = 12.3, cal = 0.42 }, coax = V(-1.0, 0.88, -5.2),
  weapons = { "gun120l55", "coax" } })
-- 豹 2A4（1985）：55 吨、同一台 1500 马力；Rh-120 L/44 炮、DM33；炮塔是直立的复合装甲（模型是 2A6 的楔形，科技树上写「暂用」）
D.leo2a4 = variant(D.leo2a6, { speed = 56.0, accel = 6.0, rev = 24.1, weapons = { "gun120l44", "coax" } })
-- 11-27 拆开重叠的版本（用户「把重叠的版本拆开」「各维度还原一致」）：科技树豹 2A0、豹 2A5 原来写 base（借 2A4 / 2A6 的模型和性能）
-- 豹 2A0（1979）：55.2 吨（估）、MB 873 1500 马力、公路 72 公里 / 时（同 2A4：早期豹 2 是 55.15 吨、72 公里 / 时；68 只见于加拿大的变型页，
--   11-27 审查改的）；Rh-120 L/44、DM13（120 毫米第一代尾翼稳定脱壳）/ DM12；
--   第一代复合装甲（直立炮塔，模型是 2A6 的楔形）；EMES 15 激光测距 + 计算机；夜里是 PZB 200 微光（WBG-X 热像是后几批才装的）
D.leo2a0 = variant(D.leo2a6, { like = "leo2a6", speed = 56.0, accel = 6.0, rev = 24.1, weapons = { "gun120l44a0", "coax" } })
-- 豹 2A5（1995）：59.5 吨（估）、1500 马力、72 公里 / 时；炮塔楔形附加装甲（同 2A6），炮还是 L/44（L/55 是 2A6 才换的）、DM33；车长 PERI-R17A2 热像（猎歼）
D.leo2a5 = variant(D.leo2a6, { like = "leo2a6", speed = 56.0, accel = 5.5, rev = 24.1, weapons = { "gun120l44a5", "coax" } })
-- 豹 1（用户 11-25「需要模型自己找」：原来借 M10）：40 吨、MTU MB 838 830 马力、公路 65 公里 / 时；L7A3 105 毫米线膛炮、DM13 脱壳穿甲弹；
--   装甲薄（首上 70 毫米斜置）、跑得快；四人车组：炮长、车长在右；原模型 FlashPoin（原贴图是没上漆的灰，按联邦国防军黄橄榄色调过）
--   11-27：这一型是科技树 de_leo1（1965 年头一批）——头一批的炮没有稳定器（noStab），凯迪拉克 - 盖奇双向稳定器是 1A1 才加的
D.leo1 = tracked({ cat = "tank", L = 19.5, W = 9.3, H = 7.0, hullH = 4.3, clear = 1.2, speed = 50.6, accel = 4.6, rev = 19.4, turn = 40, noStab = true,
  rw = { n = 7, r = 0.91, x = 3.78, z0 = -6.5, z1 = 5.3 }, skirt = true,
  turret = { pivot = V(0, 4.33, -1.73), size = V(7.2, 2.4, 7.6), style = "round", trav = 40, elev = { -9, 20 }, bustle = 1.6 },
  gun = { pivot = V(0, 1.09, -2.84), len = 12.4, cal = 0.36, fume = true }, coax = V(-0.9, 1.0, -3.0),
  sight = V(1.6, 2.0, -2.2), cupola = V(1.6, 2.4, 0.4),
  smoke = { banks = { { at = V(3.3, 1.6, 0.6), yaw = 60 }, { at = V(-3.3, 1.6, 0.6), yaw = -60 } }, n = 4 },
  sightZoom = { day = { 8 }, th = { 8 } },   -- TZF 1A 炮长瞄准镜 8 倍（没有热像，夜里照红外探照灯）
  weapons = { "gun105l7", "coax" } })
-- 豹 1A1A1（1975，11-27 拆开重叠的版本：原来写 base 借豹 1）：42.4 吨、MB 838 CaM-500 830 马力、65 公里 / 时；炮塔加了 Blohm + Voss 的间隙装甲（约 +760 千克）；
--   L7A3、DM13 脱壳穿甲弹（DM23 尾翼稳定脱壳 1979 年以后才有）；TEM 2A 体视测距仪（没有激光）、稳定器（1A1 起：noStab = false）；夜里主动红外（PZB 200 微光是 1A1A2 才有）
D.leo1a1a1 = variant(D.leo1, { like = "leo1", noStab = false, speed = 50.6, accel = 4.3, rev = 19.4 })
-- 豹 1A5（1987）：42.4 吨；EMES 18 火控、WBG-X 热像，打 DM33（105）尾翼稳定脱壳穿甲弹；炮塔加了间隙装甲；有稳定器
D.leo1a5 = variant(D.leo1, { noStab = false, speed = 50.6, accel = 4.3, rev = 19.4, weapons = { "gun105a5", "coax" }, sightZoom = { day = { 3, 12 }, th = { 3, 12 } } })
-- M60A3 TTS（用户 11-25「需要模型自己找」：原来借 M10）：52.6 吨、AVDS-1790-2C 750 马力柴油机、公路 48 公里 / 时（慢）；M68E1 105 毫米线膛炮、
--   M833 贫铀脱壳穿甲弹，激光测距、弹道计算机、AN/VSG-2 坦克热像瞄准镜（TTS）；四人车组：炮长、车长在右；原模型 jonathanto99（按美军森林绿改色）
D.m60a3 = tracked({ cat = "tank", L = 19.8, W = 10.1, H = 8.2, hullH = 4.5, clear = 1.3, speed = 37.3, accel = 3.1, rev = 13.2, turn = 34,
  rw = { n = 6, r = 0.95, x = 3.92, z0 = -6.03, z1 = 6.32 }, skirt = false,
  turret = { pivot = V(0, 4.48, -1.64), size = V(8.4, 2.6, 9.0), style = "round", trav = 24, elev = { -10, 20 }, bustle = 2.4 },
  gun = { pivot = V(0.1, 1.16, -2.85), len = 11.8, cal = 0.36, fume = true }, coax = V(-0.9, 1.1, -3.0),
  sight = V(1.9, 1.9, -2.6), cupola = V(1.9, 3.3, 0.6),
  smoke = { banks = { { at = V(3.8, 1.5, -1.6), yaw = 40 }, { at = V(-3.8, 1.5, -1.6), yaw = -40 } }, n = 6 },
  sightZoom = { day = { 8 }, th = { 4, 12 } },   -- M35E1 昼光 8 倍；AN/VSG-2 热像宽 4、窄 12 倍
  weapons = { "gun105m68", "coax" } })
-- 10 式（用户 11-25「坦克单独找建模很多坦克没有建模」：原来借 M1A2，换成真模型，MirzaArrafiERV_45）：44 吨、1200 马力、公路 70 公里 / 时，
--   无级变速，倒车跟前进一样快；120 毫米 L/44 滑膛炮、尾舱自动装弹机，三人车组；模块化复合装甲；转轴、炮耳轴照模型量的（ImportedMeta type10）
D.type10 = tracked({ lws = true, cat = "tank", L = 21.7, W = 9.7, H = 7.4, hullH = 4.1, clear = 1.3, speed = 54.4, accel = 6.0, rev = 54.4, turn = 38,
  rw = { n = 5, r = 1.1, x = 3.8, z0 = -6.4, z1 = 5.4 }, skirt = true,
  turret = { pivot = V(0.01, 4.14, -0.55), size = V(8.6, 2.4, 10.0), style = "wedge", trav = 40, elev = { -8, 15 }, bustle = 3.2 },
  gun = { pivot = V(-0.01, 1.09, -7.68), len = 7.8, cal = 0.42 }, coax = V(1.0, 1.0, -7.2),
  sight = V(1.9, 2.0, -3.0), cupola = V(-1.6, 2.6, 0.6),
  smoke = { banks = { { at = V(3.4, 1.6, -2.0), yaw = 40 }, { at = V(-3.4, 1.6, -2.0), yaw = -40 } }, n = 4 },
  sightZoom = { day = { 3, 12 }, th = { 3, 12 } },
  weapons = { "gun120t10", "coax" } })
-- M551 谢里登（用户 11-25「坦克单独找建模很多坦克没有建模」：原来借豹 1，换成真模型，MirzaArrafiERV_45）：15.2 吨、6V53T 300 马力、
--   公路 70 公里 / 时、能浮渡；铝合金车体、钢炮塔，装甲很薄；M81 152 毫米炮 / 导弹发射器（M409 多用途破甲弹；MGM-51 导弹游戏里没有）；四人车组
D.m551 = tracked({ cat = "tank", L = 18.2, W = 8.0, H = 7.5, hullH = 4.5, clear = 1.3, speed = 54.4, accel = 4.3, rev = 15.6, turn = 42,
  rw = { n = 5, r = 1.03, x = 3.29, z0 = -6.0, z1 = 3.94 }, skirt = false,
  turret = { pivot = V(0, 4.54, -0.1), size = V(7.4, 2.9, 9.0), style = "round", trav = 30, elev = { -8, 19 }, bustle = 1.6 },
  gun = { pivot = V(0, 0.77, -3.74), len = 5.3, cal = 0.43 }, coax = V(0.6, 0.6, -3.6),
  sight = V(-1.5, 1.7, -2.2), cupola = V(1.5, 2.6, 0.4),
  smoke = { banks = { { at = V(3.0, 1.3, -1.4), yaw = 40 }, { at = V(-3.0, 1.3, -1.4), yaw = -40 } }, n = 4 },
  sightZoom = { day = { 8 }, th = { 8 } },   -- M127 / M129 炮长瞄准镜 8 倍（没有热像）
  weapons = { "gun152", "coax" } })
-- M60A1（1962）：49.7 吨、750 马力；M68 炮打 M392A2 脱壳穿甲弹，合像式测距、没有热像（模型是 M60A3，科技树上写「暂用」）；
--   没有炮控稳定器（用户 11-27「用原型就行」：照 1962 年原型，AOS 稳定器 1972 年起才加装——不照战雷的 M60A1 (AOS)）
D.m60a1 = variant(D.m60a3, { noStab = true, speed = 37.3, accel = 3.4, rev = 13.2, weapons = { "gun105m60", "coax" }, sightZoom = { day = { 8 }, th = { 8 } } })
-- 11-27 拆开重叠的版本（用户「把重叠的版本拆开」「各维度还原一致」）：科技树 M60、M60A1 RISE 原来写 base（借 M60A1 的模型和性能）
-- M60（1960）：46.3 吨、AVDS-1790-2 750 马力、48 公里 / 时；M68 105 毫米（M392 脱壳 / M456 破甲）；M48 式的短炮塔（长鼻子炮塔是 M60A1 才换的）；
--   M17 合像测距仪 + 机械弹道计算机（没有激光）；没有炮控稳定器（noStab：瞄准线跟着车体颠；M60A1 1972 年起才加装 AOS 稳定器）；AN/VSS-1 红外探照灯
D.m60 = variant(D.m60a1, { like = "m60a3", noStab = true, speed = 37.3, accel = 3.6, rev = 13.2 })
-- M60A1 RISE（1977，Reliability Improved Selected Equipment）：约 50.5 吨（估）、AVDS-1790-2C 750 马力；M735 钨合金尾翼稳定脱壳穿甲弹（1978）；
--   还是合像测距（激光测距是 M60A3 才有）、加装稳定器；RISE Passive 型被动微光夜视
D.m60a1rise = variant(D.m60a1, { like = "m60a3", noStab = false, speed = 37.3, accel = 3.3, rev = 13.2, weapons = { "gun105m60r", "coax" } })
D.m1a2 = tracked({ lws = true, cat = "tank", turbine = true, L = 23, W = 10.2, H = 7.6, hullH = 4.2, clear = 1.4, speed = 52.1, accel = 5.2, rev = 29.6, turn = 35,
  rw = { n = 7, r = 1.05, x = 4.0, z0 = -7.8, z1 = 7.6 }, era = false, skirt = true, tusk = false,
  turret = { pivot = V(0, 4.2, 0.9), size = V(7.8, 2.4, 9.4), style = "abrams", trav = 42, elev = { -9, 20 }, bustle = 3.0 },
  gun = { pivot = V(0, 0.95, -4.0), len = 14, cal = 0.44 }, coax = V(1.2, 0.95, -4.1),
  sight = V(1.75, 2.2, -2.8), cupola = V(1.8, 2.4, 0.8), citv = V(-1.4, 2.6, -0.4),   -- 主瞄准镜在炮右边（炮长坐右边）
  -- 主瞄准镜的倍率（Drive.lua 的视场档）：SEPv2 第二代前视红外热像宽视场 3 / 6 倍、窄视场 13 / 25 / 50 倍；昼光通道 3 / 10 倍
  sightZoom = { day = { 3, 10 }, th = { 3, 6, 13, 25, 50 } },
  smoke = { banks = { { at = V(3.5, 1.6, -2.4), yaw = 35 }, { at = V(-3.5, 1.6, -2.4), yaw = -35 } }, n = 6 },
  weapons = { "gun120", "coax" } })
D.m1a1 = tracked({ cat = "tank", turbine = true, L = 22.5, W = 10.2, H = 7.4, hullH = 4.2, clear = 1.4, speed = 52.1, accel = 5.8, rev = 29.6, turn = 35,
  rw = { n = 7, r = 1.05, x = 4.0, z0 = -7.6, z1 = 7.4 }, era = false, skirt = true,
  turret = { pivot = V(0, 4.2, 0.9), size = V(7.6, 2.3, 9.0), style = "abrams", trav = 40, elev = { -9, 20 }, bustle = 2.6 },
  gun = { pivot = V(0, 0.95, -3.9), len = 14, cal = 0.44 }, coax = V(1.2, 0.95, -4.0),
  sight = V(1.75, 2.1, -2.7), cupola = V(1.8, 2.3, 0.8),
  smoke = { banks = { { at = V(3.4, 1.5, -2.3), yaw = 35 }, { at = V(-3.4, 1.5, -2.3), yaw = -35 } }, n = 6 },
  sightZoom = { day = { 3, 10 }, th = { 3, 10 } },   -- M1A1 主瞄准镜：昼光 3 / 10 倍，热像（第一代）宽 3 倍、窄 10 倍
  weapons = { "gun120", "coax" } })
-- 11-27 拆开重叠的版本（用户「把重叠的版本拆开（M1A2 / SEP / SEPv3 等）」「各维度还原一致」）：科技树 M1 一族原来六项写 base（模型、性能都借 M1A1 / M1A2 SEPv2），
--   现在各是各的型号：炮、弹、装甲（WtDamage.PROF）、车重 → 加速、观瞄照年代，模型照旧借同族的（ImportedMeta 的 alias）。车重、马力、公路速度是公开资料，拿不准的标「估」；
--   燃气轮机、炮塔转轴、车长独立热像（CITV：M1A2 起）从同族继承；M1～M1A2 SEP 模型上的 ARAT 侧裙（TUSK，2006 年以后）不起作用（noEra）
-- M1（1980）：54.4 吨（60 短吨）、AGT1500 1500 马力、公路限速 72 公里 / 时；M68A1 105 毫米线膛炮（M774 贫铀尾翼稳定脱壳）、55 发；
--   第一代伯灵顿（乔巴姆）复合装甲；炮长 GPS 昼光 3 / 10 倍 + 第一代热像 3 / 10 倍、激光测距 + M21 弹道计算机；没有 CITV
D.m1 = variant(D.m1a1, { like = "m1a1", noEra = true, speed = 56.0, accel = 6.1, weapons = { "gun105m1", "coax" } })
-- IPM1（1984）：55.7 吨（61.4 短吨）；炮塔正面加厚、M833 贫铀脱壳穿甲弹；其余同 M1
D.m1ip = variant(D.m1a1, { like = "m1a1", noEra = true, speed = 56.0, accel = 5.9, weapons = { "gun105ip", "coax" } })
-- 科技树的 M1A1（1985，11-27 审查第 1 条：原来科技树直接开 D.m1a1——打 2003 年的 M829A3、带 ARAT 侧裙和 TUSK / Trophy 改装页，
--   比后面的 M1A1 HC、M1A2、SEP 都强）：57.2 吨（63 短吨）、AGT1500 1500 马力、公路限速 67 公里 / 时（极速、加速同 D.m1a1）；
--   M256 120 毫米滑膛炮：M829 贫铀长杆（1985）/ M830 破甲 / M829A1（研究的第三种）、40 发；炮塔同 IPM1（贫铀装甲是 1988 年 M1A1 HA 才加的）；
--   没有 ARAT / TUSK（2006 年以后）：noEra。老的 D.m1a1（老模式、老 AI 名单、试驾靶车在用）不动
D.m1a1base = variant(D.m1a1, { like = "m1a1", noEra = true, weapons = { "gun120a1", "coax" } })
-- M1A1 HC（1988）：约 61 吨（估）、公路限速 67 公里 / 时；M256 120 毫米滑膛炮（M829A1「银弹」、M830、M829）、40 发；炮塔正面加贫铀装甲
D.m1a1hc = variant(D.m1a1, { like = "m1a1", noEra = true, speed = 52.1, accel = 5.4, weapons = { "gun120hc", "coax" } })
-- M1A2（1992）：约 62.5 吨（估）；车长独立热像仪（CITV）——猎歼式，IVIS 车际信息、定位导航；炮长镜第一代热像 3 / 10 倍；M829A1 / M830 / M830A1、42 发
D.m1a2base = variant(D.m1a2, { lws = false, like = "m1a2", noEra = true, accel = 5.3, weapons = { "gun120a2", "coax" }, sightZoom = { day = { 3, 10 }, th = { 3, 10 } } })
-- M1A2 SEP（2000）：约 63 吨；第二代前视红外（炮长镜、CITV 都换了，倍率同 SEPv2）、数字地图、第三代贫铀装甲（同 SEPv2）；M829A2（M829A3 2003 年起）
D.m1a2sep = variant(D.m1a2, { lws = false, like = "m1a2", noEra = true, accel = 5.2, weapons = { "gun120sep", "coax" } })
-- M1A2 SEPv3（2017）：66.8 吨（73.6 短吨）；弹药数据链（ADL）打 M829A4、车内辅助动力单元、加厚的炮塔前装甲；ARAT / TUSK / Trophy 照真车能装（改装页照 SEPv2）
D.m1a2sep3 = variant(D.m1a2, { lws = false, like = "m1a2", accel = 4.9, weapons = { "gun120sep3", "coax" } })

-- 11-24 夜 C 从 Sketchfab 找的坦克（用户：「自己去 Sketchfab 找坦克加进来」「新弄的坦克不搞内饰了」——C 没有做车内，按 C 不进车里）：
--   原模型见 tools/models/blveh.json（leo2a6 / leclerc / t72b3 / t80u）、署名见 models/veh/credits.txt；尺寸、炮塔座圈、炮耳轴照转换报告（格）
-- 勒克莱尔（法国）：56.5 吨、V8X 1500 马力、72 km/h、120 毫米 CN120-26（炮塔尾舱自动装弹机，三人车组）；HL-60 炮长镜昼光 3.3 / 10 倍
D.leclerc = tracked({ cat = "tank", L = 19.3, W = 9.7, H = 7.0, hullH = 4.6, clear = 1.3, speed = 56.0, accel = 5.8, rev = 29.6, turn = 37,
  rw = { n = 6, r = 1.0, x = 3.6, z0 = -6.6, z1 = 6.6 }, era = false, skirt = true,
  turret = { pivot = V(0, 3.39, -1.89), size = V(8.7, 2.6, 12.3), style = "wedge", trav = 40, elev = { -8, 20 }, bustle = 3.5 },
  gun = { pivot = V(0, 1.76, -2.98), len = 12.0, cal = 0.44 }, coax = V(1.0, 1.7, -3.0),
  sight = V(1.5, 2.6, -2.2), cupola = V(-1.5, 2.8, 0.6),
  smoke = { banks = { { at = V(3.4, 2.0, -1.0), yaw = 35 }, { at = V(-3.4, 2.0, -1.0), yaw = -35 } }, n = 6 },
  sightZoom = { day = { 3.3, 10 }, th = { 3, 10 } },
  weapons = { "gun120", "coax" } })
-- T-72B3（俄罗斯）：46 吨、V-92S2F 1130 马力、60 km/h、125 毫米 2A46M-5（转盘式自动装弹机 22 发）；「松树-U」炮长镜昼光 4 / 12 倍、热像 3.7 / 12 倍
D.t72b3 = tracked({ cat = "tank", ess = true, L = 19.9, W = 10.6, H = 6.4, hullH = 4.0, clear = 1.3, speed = 46.7, accel = 5.4, rev = 3.9, turn = 36,
  rw = { n = 6, r = 1.1, x = 3.9, z0 = -6.6, z1 = 5.6 }, era = false, skirt = true,
  turret = { pivot = V(0, 4.01, -0.09), size = V(8.0, 2.3, 8.5), style = "round", trav = 24, elev = { -6, 14 } },
  gun = { pivot = V(0, 0.85, -3.51), len = 13.85, cal = 0.45, fume = true }, coax = V(1.0, 0.9, -3.4),
  sight = V(-1.8, 2.0, -2.0), cupola = V(1.6, 2.1, 0.4),
  smoke = { banks = { { at = V(3.2, 1.3, -1.6), yaw = 40 }, { at = V(-3.2, 1.3, -1.6), yaw = -40 } }, n = 6 },
  sightZoom = { day = { 4, 12 }, th = { 3.7, 12 } },
  weapons = { "gun125r", "coax" } })
-- T-72 一族（用户 11-25「坦克单独找建模很多坦克没有建模」：科技树 T-72 乌拉尔 / A / B 原来借 T-90M，改借同族的 T-72B3 模型，性能各按自己的）
--   11-27：借来的 T-72B3 模型上的接触-5（37 格）原来三型都照样起作用——noEra 挡住（乌拉尔、A 没有爆反；B 的接触-1 按装甲算进 WtDamage.PROF）
-- T-72「乌拉尔」（1973）：41 吨、V-46 780 马力、公路 60 公里 / 时；2A26M2 125 毫米炮（游戏里按 2A46 打 3BM22 算）、TPD-2-49 合像测距 8 倍；没有爆反、没有热像
D.t72ural = variant(D.t72b3, { like = "t72b3", noEra = true, speed = 46.7, accel = 4.2, rev = 3.9, weapons = { "gun125b", "coax" }, sightZoom = { day = { 8 }, th = { 5.5 } } })
-- T-72A（1979）：41.5 吨、780 马力；2A46 炮、3BM22，TPD-K1 激光测距；炮塔正面「沙」复合装甲
D.t72a = variant(D.t72b3, { like = "t72b3", noEra = true, speed = 46.7, accel = 4.2, rev = 3.9, weapons = { "gun125b", "coax" }, sightZoom = { day = { 8 }, th = { 5.5 } } })
-- T-72B（1985）：44.5 吨、V-84 840 马力；2A46M 炮打 3BM42「芒果」、9K120 炮射导弹；接触-1 爆反（游戏里没挂爆反块，按装甲算进去）
-- 11-29 对公开资料（用户「根据公开资料 对其进行微调…功能调整」）：840 马力 / 44.5 吨 = 18.9 马力 / 吨，加速同 T-72A（原来 4.6 比 B3 以外都猛）
D.t72b = variant(D.t72b3, { like = "t72b3", noEra = true, speed = 46.7, accel = 4.2, rev = 3.9, weapons = { "gun125u", "coax" }, sightZoom = { day = { 8 }, th = { 5.5 } } })

---------------------------------------------------------------- 装甲车（履带）

-- BMP-1 步兵战车（用户 11-25「需要模型自己找」：科技树 BMP-1、86 式原来借 BMP-3）：13.3 吨、UTD-20 300 马力、公路 65 公里 / 时、能浮渡；
--   单人炮塔 2A28「雷」73 毫米低压滑膛炮（PG-15V 火箭增程破甲弹、自动装弹机）+ 并列 PKT（炮塔顶的「婴儿」反坦克导弹游戏里没有）；
--   后面八名载员从车尾两扇门下车；原模型 buh-late
D.bmp1 = tracked({ cat = "apc", L = 17.7, W = 8.4, H = 5.8, hullH = 4.3, clear = 1.1, speed = 50.6, accel = 5.0, rev = 7.8, turn = 40, amphib = true, boat = true,
  rw = { n = 6, r = 0.82, x = 3.54, z0 = -4.19, z1 = 5.44 }, skirt = false,
  turret = { pivot = V(0, 4.28, 1.2), size = V(4.4, 1.5, 4.4), style = "ifv", trav = 30, elev = { -4, 33 } },
  gun = { pivot = V(0.1, 0.54, -1.72), len = 4.8, cal = 0.22 }, coax = V(0.6, 0.5, -1.9),
  sight = V(-1.0, 1.3, -0.9),
  sightZoom = { day = { 6 }, th = { 6.7 } },   -- 1PN22M1 炮长瞄准镜：昼光 6 倍、夜视 6.7 倍
  weapons = { "gun73", "malyutka", "coax" }, seats = 8 })
-- 86 式步兵战车（1986，11-27 拆开重叠的版本：原来写 base 借 BMP-1）：BMP-1 的国产型，13.3 吨、300 马力（估）、65 公里 / 时；
--   86 式 73 毫米低膛压滑膛炮（仿 2A28）+ 红箭-73 反坦克导弹（仿 9M14）+ 并列机枪；没有激光测距、主动红外夜视
D.type86 = variant(D.bmp1, { like = "bmp1", weapons = { "gun73", "hj73", "coax" } })
-- M2A3（2000）：约 30.4 吨、VTA-903T 600 马力、公路 61 公里 / 时（同 M2A2；11-29 对公开资料：原来写的 66 公里 / 时是 M2A0 的）
D.m2a3 = tracked({ cat = "apc", L = 19, W = 9.4, H = 8.4, hullH = 5.6, clear = 1.4, speed = 47.4, accel = 4.4, rev = 15.6, turn = 40,
  rw = { n = 6, r = 0.95, x = 3.7, z0 = -6.8, z1 = 6.8 }, skirt = true,
  turret = { pivot = V(0, 5.6, -0.4), size = V(5.0, 1.8, 5.2), style = "ifv", trav = 60, elev = { -9, 55 }, tow = true },
  gun = { pivot = V(0, 0.7, -2.4), len = 6.5, cal = 0.24 }, coax = V(0.9, 0.7, -2.5),
  sight = V(-1.5, 1.7, -1.8),
  sightZoom = { day = { 4, 12 }, th = { 4, 12, 24 } },   -- M2A3 炮长的综合瞄准具（IBAS）：昼光 4 / 12 倍，热像 4 / 12 倍 + 电子放大 24 倍
  smoke = { banks = { { at = V(2.4, 1.0, -2.2), yaw = 30 }, { at = V(-2.4, 1.0, -2.2), yaw = -30 } }, n = 4 },
  -- 11-27：炮照真车换成 M242 25 毫米 + M919 贫铀尾翼稳定脱壳穿甲弹（原来是 30 毫米 ac30——游戏里的旧值，布雷德利从没装过 30 毫米炮）
  weapons = { "m242m919", "tow2", "coax" }, seats = 6 })
-- 黄鼠狼 1A3 步兵战车（用户 11-28「你把德国的各种载具全部补齐」：德系「步兵战车」一列原来空着；原模型 Scout，tools/models/blveh.json marder——
--   原模型没有贴图，北约三色迷彩是转换时生成的）：1988 年的升级型，35 吨、MTU MB 833 600 马力（17 马力 / 吨）、公路 65 公里 / 时；
--   双人炮塔：外置的 20 毫米 Rh 202（俯仰 −17°～+65°）+ 并列 MG3、炮塔边上的「米兰」反坦克导弹；附加装甲（正面挡得住 30 毫米脱壳穿甲弹）；
--   三人车组 + 六名步兵（后面的跳板放下来下车）；炮长昼光 2 / 6 倍、热像 6 倍（WBG-X）；炮塔前面左右各三具烟幕弹。
--   尺寸、负重轮（六对 + 托带轮、前面的主动轮）、炮塔座圈、炮耳轴照模型量的（ImportedMeta marder）
D.marder1a3 = tracked({ cat = "apc", L = 19.0, W = 9.3, H = 8.3, hullH = 5.5, clear = 1.2, speed = 50.6, accel = 3.8, rev = 15.0, turn = 40,
  rw = { n = 6, r = 0.96, x = 3.7, z0 = -5.65, z1 = 5.06 }, skirt = true,
  turret = { pivot = V(0.18, 5.55, 0.26), size = V(4.8, 2.4, 5.1), style = "ifv", trav = 60, elev = { -17, 65 } },
  gun = { pivot = V(0.01, 1.63, -0.41), len = 4.1, cal = 0.16 }, coax = V(-2.38, 1.47, -0.74),
  sight = V(1.5, 2.3, -0.6), cupola = V(-1.0, 2.6, 0.6),
  atgmAt = V(2.05, 2.41, -2.2),   -- 「米兰」发射筒的口（炮塔右边，照模型量的）
  smoke = { banks = { { at = V(2.1, 1.2, -1.6), yaw = 30 }, { at = V(-2.1, 1.2, -1.6), yaw = -30 } }, n = 3 },
  sightZoom = { day = { 2, 6 }, th = { 6 } },
  weapons = { "rh202", "milan", "coax" }, seats = 6 })
-- 11-27 拆开重叠的版本（用户「把重叠的版本拆开」「各维度还原一致」）：科技树 M2、M2A2 原来写 base（借 M2A3：30 毫米炮、IBAS 二代热像、激光测距）
-- M2（1981；型号叫 m2a0，免得和 ImportedMeta 里表示 M2 机枪的 mg = "m2" 搞混）：22.6 吨、Cummins VTA-903T 500 马力、66 公里 / 时；
--   M242 25 毫米（M791）+ BGM-71C 改进型陶式 + 并列机枪；铝合金车体；ISU 综合瞄准具 4 / 12 倍（第一代热像，没有激光测距）
D.m2a0 = variant(D.m2a3, { like = "m2a3", speed = 51.3, accel = 4.9, weapons = { "m242", "tow1", "coax" }, sightZoom = { day = { 4, 12 }, th = { 4, 12 } } })
-- M2A2（1988）：约 30 吨（估）、VTA-903T 600 马力、61 公里 / 时（估）；加挂钢装甲（正面挡 30 毫米）、可挂爆反块；TOW-2；ISU 还是没有激光测距（ODS 改型才加）
D.m2a2 = variant(D.m2a3, { like = "m2a3", speed = 47.4, accel = 4.4, weapons = { "m242", "tow2", "coax" }, sightZoom = { day = { 4, 12 }, th = { 4, 12 } } })

---------------------------------------------------------------- 装甲车（轮式）

D.hmmwv = wheeled({ cat = "apc", L = 14, W = 6.4, H = 6.4, hullH = 4.6, clear = 1.4, speed = 81.7, accel = 15, rev = 23.3, turn = 60, light = true,
  axles = { -4.0, 4.2 }, steer = 1, wr = 1.3, ww = 0.9, wx = 2.6,
  turret = { pivot = V(0, 4.6, 0.6), size = V(2.4, 0.9, 2.4), style = "ring", trav = 90, elev = { -10, 40 } },
  gun = { pivot = V(0, 0.9, -0.6), len = 4.2, cal = 0.18 }, sight = V(0, 1.7, 0.4),
  smoke = { banks = { { at = V(1.9, 0.3, -2.4), yaw = 35, hull = true }, { at = V(-1.9, 0.3, -2.4), yaw = -35, hull = true } }, n = 2 },
  weapons = { "hmg" }, seats = 4 })
D.jltv = wheeled({ cat = "apc", L = 17, W = 7.0, H = 7.2, hullH = 5.2, clear = 1.6, speed = 77.8, accel = 14, rev = 23.3, turn = 56, light = true,
  axles = { -4.8, 4.8 }, steer = 1, wr = 1.45, ww = 1.0, wx = 2.9,
  turret = { pivot = V(0, 5.2, 0.4), size = V(2.2, 1.0, 2.2), style = "rws", trav = 80, elev = { -10, 50 } },
  gun = { pivot = V(0, 0.6, -0.6), len = 4.4, cal = 0.18 }, sight = V(0, 1.4, -0.8),
  smoke = { banks = { { at = V(1.4, 0.4, -0.6), yaw = 35 }, { at = V(-1.4, 0.4, -0.6), yaw = -35 } }, n = 2 },
  weapons = { "hmg" }, seats = 4 })
-- 87 式侦察警戒车（用户 11-27「德国目前没飞机 包括很多缺的载具全部做一下」：日本地面树「轻型 / 歼击车」一列原来空着；
--   原模型 Mikhail_Zelenov 的 Type87 ARV，tools/models/blveh.json type87rcv）：小松的 6×6 轮式侦察车（82 式指挥通信车的底盘，前两轴转向），
--   15 吨、五十铃 10PBI 柴油机 305 马力（20 马力 / 吨）、公路 100 公里 / 时；双人炮塔一门 KBA 25 毫米机关炮 + 74 式 7.62 毫米并列机枪，
--   炮塔两侧各三具烟幕弹发射筒；五人车组（车长、炮长、驾驶员、前后两名观察员，观察员能下车）。真车全长 5.99 米（含炮）、宽 2.48、高 2.8；
--   尺寸、车轴、炮塔转轴、炮耳轴、瞄准镜、烟幕弹照模型量的（ImportedMeta type87rcv）。炮塔转速、俯仰范围没查到公开数字：按同类双人炮塔估
-- 12-02 换模型（用户发的 42manako 的「Japanese Type 87 RCV」：细节、贴图更好，blveh.json type87rcv2；原来 Mikhail_Zelenov 的留给没重新导入的地点）：
--   尺寸、车轴、转轴、炮口照新模型（全长含炮 5.99 米、宽 2.51、高 2.78）
D.type87rcv = wheeled({ cat = "apc", L = 15.6, W = 7.0, H = 7.4, hullH = 5.6, clear = 1.5, speed = 77.8, accel = 4.5, rev = 15.6, turn = 44,
  axles = { -4.1, -0.12, 3.87 }, steer = 2, wr = 1.63, ww = 1.1, wx = 2.85,
  turret = { pivot = V(0.02, 5.2, -1.59), size = V(4.9, 1.7, 4.9), style = "ifv", trav = 40, elev = { -10, 45 } },
  gun = { pivot = V(0.32, 0.8, -2.06), len = 5.3, cal = 0.16 }, coax = V(0.85, 0.86, -2.8),
  sight = V(-0.95, 1.74, -1.78),
  smoke = { banks = { { at = V(3.0, 0.65, 1.3), yaw = 50 }, { at = V(-3.0, 0.65, 1.3), yaw = -50 } }, n = 3 },   -- 炮塔后部两侧（模型上量的）
  sightZoom = { day = { 4, 8 }, th = { 4 } },
  weapons = { "ac25", "coax" }, seats = 3 })
-- BRDM-2 装甲侦察车（用户 11-27 同上：俄罗斯地面树「轻型 / 歼击车」一列原来空着、坦克也没有 1 级；原模型 zhek（Protdj），
--   tools/models/blveh.json brdm2）：1963 年起装备，7 吨、GAZ-41 汽油机 140 马力（20 马力 / 吨）、公路 95 公里 / 时，能浮渡（水上喷水推进 10 公里 / 时）；
--   车腹两边各两个辅助小轮（越壕时放下，游戏里收着）；BPU-1 单人锥形炮塔：KPVT 14.5 毫米重机枪 + PKT 7.62 毫米并列机枪，手摇转塔、俯仰 −5°～+30°；
--   装甲首上 14 毫米、侧面 7 毫米。四人车组（车长、驾驶员、炮手、观察员）。尺寸、车轴、炮塔转轴、机枪耳轴照模型量的（ImportedMeta brdm2）
D.brdm2 = wheeled({ cat = "apc", L = 15.5, W = 6.6, H = 6.6, hullH = 5.7, clear = 1.2, speed = 73.9, accel = 4.4, rev = 15.6, turn = 46, amphib = true, boat = true,
  axles = { -3.27, 4.73 }, steer = 1, wr = 1.55, ww = 1.0, wx = 2.42,
  turret = { pivot = V(0.01, 5.58, 0.73), size = V(3.6, 1.0, 3.6), style = "ifv", trav = 24, elev = { -5, 30 } },
  gun = { pivot = V(-0.01, 0.39, -0.85), len = 3.4, cal = 0.1 },
  sight = V(-0.45, 0.75, -0.9),
  sightZoom = { day = { 2.6 } },   -- PP-61AM 潜望瞄准镜 2.6 倍，没有夜视
  weapons = { "kpvt", "coax" }, seats = 2 })

---------------------------------------------------------------- 防空

-- PGZ-09（07 式）35 毫米自行高炮（12-02 用户发的模型「PGZ-09」，blveh.json pgz09——科技树 11-25 因为没有原模型删掉的，现在加回来；型号键照旧叫 pgz07）：
--   2007 年定型、2009 年阅兵露面；约 35 吨、800 马力、公路 55 公里 / 时；两门 35 毫米炮（仿厄利空 KDA，每门 550 发 / 分），
--   炮塔后上方搜索雷达、前面跟踪雷达；三人车组。尺寸、负重轮、转轴、炮口照模型量的（两根炮管离耳轴 ±2.47 格）
D.pgz07 = tracked({ cat = "aa", L = 18.8, W = 9.0, H = 9.0, hullH = 4.5, clear = 1.2, speed = 42.8, accel = 5.0, rev = 11.7, turn = 36,
  rw = { n = 6, r = 0.84, x = 3.57, z0 = -5.73, z1 = 6.31 }, skirt = true,
  turret = { pivot = V(-0.04, 4.42, 2.37), size = V(7.2, 4.4, 10.4), style = "spaag", trav = 90, elev = { -5, 85 }, radar = true, twin = 4.9 },
  gun = { pivot = V(0.03, 2.17, 1.99), len = 9.4, cal = 0.24, barrels = { V(-2.47, 0.01, 0), V(2.47, 0.01, 0) } }, sight = V(-0.9, 3.86, -1.12),
  smoke = { banks = { { at = V(3.3, 0.6, 0.5), yaw = 35 }, { at = V(-3.3, 0.6, 0.5), yaw = -35 } }, n = 4 },   -- 炮塔两侧下沿（模型上量的）
  weapons = { "ac35" } })
-- PGZ-95（95 式）弹炮结合自行高炮（12-02 用户发的模型，blveh.json pgz95）：1999 年阅兵露面；22.5 吨、公路 53 公里 / 时；
--   炮塔两侧各两门 87 式 25 毫米高炮 + 各两具前卫-2 导弹筒（炮、弹在同一个炮架上一起俯仰），炮塔后上方 CLC-1 搜索雷达、光电跟踪；三人车组。
--   四根炮管的位置照模型量的（每侧一上一下）；导弹从炮架上面那两具筒口出去（sam.tubes，炮耳轴系）
D.pgz95 = tracked({ cat = "aa", L = 18.8, W = 9.8, H = 9.9, hullH = 6.2, clear = 1.2, speed = 41.2, accel = 5.0, rev = 9.3, turn = 38,
  rw = { n = 6, r = 1.11, x = 3.92, z0 = -6.09, z1 = 6.45 },
  turret = { pivot = V(-0.03, 5.46, 3.15), size = V(5.6, 4.4, 9.2), style = "spaag", trav = 80, elev = { -5, 82 }, radar = true, twin = 4.3 },
  gun = { pivot = V(0, 2.63, 1.91), len = 5.5, cal = 0.18, barrels = { V(-2.24, -0.64, 0), V(2.02, 0.26, 0), V(-1.95, 0.26, 0), V(2.3, -0.64, 0) } }, sight = V(0, 3.48, -3.22),
  smoke = { banks = { { at = V(3.2, 0.6, 0), yaw = 40 }, { at = V(-3.2, 0.6, 0), yaw = -40 } }, n = 4 },   -- 炮塔两侧下沿（模型上量的）
  sam = { tubes = { V(-2.1, 1.3, -1.6), V(2.1, 1.3, -1.6) } },
  weapons = { "ac25q", "sqw2" } })
-- 红旗-17 野战防空导弹车（12-02 用户发的模型，blveh.json hq17）：道尔-M1 的国产改进型，换了自己的七对负重轮履带底盘；约 32 吨（估）、公路 65 公里 / 时；
--   炮塔里竖着 8 枚导弹（垂直冷发射：sam.up——导弹从炮塔顶上那八个口竖直弹出去再转向），顶上搜索雷达一直转、前面相控阵跟踪雷达；三人车组。
--   没有会俯仰的炮（gun.len 0）；炮塔转轴、八个发射口照模型量的
D.hq17 = tracked({ cat = "aa", L = 25.2, W = 9.6, H = 10.1, hullH = 6.4, clear = 1.2, speed = 50.6, accel = 5.0, rev = 11.7, turn = 34,
  rw = { n = 7, r = 0.88, x = 3.67, z0 = -6.9, z1 = 7.49 }, skirt = true,
  turret = { pivot = V(0, 6.19, 0.37), size = V(6.7, 3.9, 13.2), style = "launcher", trav = 60, elev = { 0, 80 }, radar = true },
  gun = { pivot = V(0, 3.9, 0), len = 0, cal = 0 }, sight = V(0, 5.04, -4.2),
  sam = { up = true, frame = "turret", tubes = { V(-1.19, 3.9, -1.09), V(-0.45, 3.9, -1.09), V(0.46, 3.9, -1.09), V(1.2, 3.9, -1.09),
    V(-1.19, 3.9, 0.64), V(-0.45, 3.9, 0.64), V(0.46, 3.9, 0.64), V(1.2, 3.9, 0.64) } },
  weapons = { "shq17" } })
-- FK-2000 弹炮结合防空车（12-02 用户发的模型，blveh.json fk2000）：外贸型，8×8 高机动卡车底盘（约 30 吨、公路 80 公里 / 时，估）；
--   后部战斗模块：两门 30 毫米高炮（绕炮舱的耳轴俯仰）+ 两侧各 6 联装 FK-1000 导弹箱（模型里固定在炮塔上：sam.frame turret——导弹顺着炮塔朝向平着出箱再转向），
--   顶上搜索雷达、前面跟踪雷达和光电；三人车组
D.fk2000 = wheeled({ cat = "aa", L = 30.3, W = 9.6, H = 12.7, hullH = 6.4, clear = 1.5, speed = 62.2, accel = 7, rev = 15.6, turn = 32, truck = true,
  axles = { -6.98, -2.2, 5.25, 10.12 }, steer = 2, wr = 2.05, ww = 1.34, wx = 3.85,
  turret = { pivot = V(0.16, 6.4, 0.14), size = V(9.6, 4.9, 16.6), style = "spaag", trav = 80, elev = { -5, 82 }, radar = true, twin = 4.9 },
  gun = { pivot = V(0.01, 3.18, -1.55), len = 4.8, cal = 0.2, barrels = { V(-2.46, 0.08, 0), V(2.45, 0.08, 0) } }, sight = V(-0.07, 6.02, 1.29),
  sam = { frame = "turret", tubes = { V(-4.49, 4.12, -6.2), V(4.49, 4.12, -6.2), V(-3.75, 4.12, -6.2), V(3.74, 4.12, -6.2), V(-4.49, 3.19, -6.2), V(4.49, 3.19, -6.2),
    V(-3.75, 3.19, -6.2), V(3.74, 3.19, -6.2), V(-4.49, 2.26, -6.2), V(4.49, 2.26, -6.2), V(-3.75, 2.26, -6.2), V(3.74, 2.26, -6.2) } },
  weapons = { "ac30fk", "sfk1000" } })
D.m163 = tracked({ cat = "aa", L = 15, W = 8.2, H = 8.0, hullH = 5.4, clear = 1.2, speed = 52.1, accel = 4.6, rev = 15.6, turn = 42,
  rw = { n = 5, r = 0.95, x = 3.4, z0 = -5.6, z1 = 5.6 },
  turret = { pivot = V(0, 5.4, 1.4), size = V(3.4, 1.4, 3.4), style = "vulcan", trav = 80, elev = { -5, 80 } },
  gun = { pivot = V(0, 0.9, -1.0), len = 5.4, cal = 0.3, gatling = true }, sight = V(-1.0, 1.8, -0.4),
  smoke = { banks = { { at = V(3.2, -1.4, -6.4), yaw = 30, hull = true }, { at = V(-3.2, -1.4, -6.4), yaw = -30, hull = true } }, n = 4 },
  weapons = { "vulcan" } })
D.pgl625 = wheeled({ cat = "aa", L = 24, W = 8.4, H = 9.6, hullH = 5.6, clear = 1.8, speed = 66.1, accel = 9, rev = 19.4, turn = 40, truck = true,
  axles = { -7.6, -3.8, 5.6 }, steer = 1, wr = 1.55, ww = 1.1, wx = 3.4,
  turret = { pivot = V(0, 5.6, 2.4), size = V(4.6, 2.2, 4.6), style = "spaag", trav = 90, elev = { -5, 85 }, radar = true, twin = 2.8 },
  gun = { pivot = V(0, 1.1, -1.2), len = 7.4, cal = 0.22 }, sight = V(0, 2.0, -2.0),
  smoke = { banks = { { at = V(2.3, 0.6, -2.4), yaw = 35 }, { at = V(-2.3, 0.6, -2.4), yaw = -35 } }, n = 4 },
  weapons = { "ac25g", "sfb10" } })   -- 25 毫米六管加特林 + 4 枚短程防空导弹（原来只写了一门 35 炮）
-- 铠甲-S1（用户 11-24 找的俄系；SanderWolf_ 的原模型 pantsir）：KamAZ-6560 8×8 底盘、后部战斗模块——两门 2A38M 双管 30 炮 + 12 枚 57E6 地空导弹，
--   顶上搜索雷达一直转、前面跟踪雷达；尺寸按原模型（全长约 10.3 米）
D.pantsir = wheeled({ cat = "aa", L = 28.8, W = 8.4, H = 11.4, hullH = 7.5, clear = 1.9, speed = 70.0, accel = 8, rev = 19.4, turn = 34, truck = true,
  axles = { -10.6, -4.9, 5.9, 9.8 }, steer = 2, wr = 1.88, ww = 1.06, wx = 2.75,
  turret = { pivot = V(0, 7.64, 5.95), size = V(4.6, 2.4, 11.0), style = "spaag", trav = 90, elev = { -5, 82 }, twin = 4.1 },
  gun = { pivot = V(0, 1.33, 0.53), len = 8.6, cal = 0.2, barrels = { V(-3.04, 0.08, 0), V(3.04, 0.08, 0) } }, sight = V(0, 3.1, -2.6),   -- 炮口照模型量的（两门 2A38M 的炮口在 ±3.04、离耳轴 8.6）
  smoke = { banks = { { at = V(2.4, 0.4, -1.6), yaw = 35 }, { at = V(-2.4, 0.4, -1.6), yaw = -35 } }, n = 4 },
  weapons = { "ac30aa", "s57e6" } })
-- 9K31「箭-1」防空车（9P31 发射车；用户 11-27「很多缺的载具全部做一下」：俄罗斯地面树「自行防空」一列只有六级的铠甲；
--   原模型 xFORTUNAx（车体是 zhek 的 BRDM-2），tools/models/blveh.json strela1）：1968 年起装备，BRDM-2 底盘（7 吨、140 马力、95 公里 / 时、能浮渡），
--   炮塔换成转台 + 俯仰的四联装 9M31 发射架（光学瞄准，红外导引头）；三人车组。转轴、俯仰轴照原模型的空节点（ImportedMeta strela1）
D.strela1 = wheeled({ cat = "aa", L = 16.1, W = 6.9, H = 9.5, hullH = 5.6, clear = 1.2, speed = 73.9, accel = 4.2, rev = 15.6, turn = 46, amphib = true, boat = true,
  axles = { -3.39, 4.91 }, steer = 1, wr = 1.6, ww = 1.0, wx = 2.52,
  turret = { pivot = V(0, 5.55, 0.86), size = V(3.7, 1.8, 3.7), style = "launcher", trav = 40, elev = { -5, 80 } },
  gun = { pivot = V(0, 2.91, 0), len = 3.0, cal = 0 }, sight = V(0, 2.4, -1.4),
  weapons = { "s9m31" } })
D.ld2000 = wheeled({ cat = "aa", L = 30, W = 8.6, H = 10.4, hullH = 5.8, clear = 1.9, speed = 66.1, accel = 8, rev = 19.4, turn = 34, truck = true,
  axles = { -10.6, -6.6, 3.4, 7.2 }, steer = 2, wr = 1.65, ww = 1.15, wx = 3.5,
  turret = { pivot = V(0, 5.8, 4.6), size = V(4.0, 2.6, 4.0), style = "vulcan", trav = 90, elev = { -5, 85 }, radar = true },
  gun = { pivot = V(0, 1.3, -1.2), len = 6.0, cal = 0.36, gatling = true }, sight = V(-1.2, 2.2, -1.0),
  smoke = { banks = { { at = V(3.6, -1.6, -11.4), yaw = 30, hull = true }, { at = V(-3.6, -1.6, -11.4), yaw = -30, hull = true } }, n = 4 },
  weapons = { "vulcan" } })
-- M-SHORAD 第一阶段（斯特赖克 A1 + Moog RIwP 遥控炮塔，2020 年起装备；12-11 第七十七包「继续打磨」）：原来模型是 M1126 运兵车 + 小机枪站、
--   只有一门 30 毫米炮。现在照 Leonardo DRS 的 IM-SHORAD 资料页（配图上标着各件）：XM914 30 毫米链式炮 + M240 7.62 毫米并列机枪，
--   左边四联装 FIM-92「毒刺」（Q 用 RPS-42 雷达锁住飞机再发，sam.tubes 四个管口），右边 M299 导轨两枚 AGM-114L「长弓地狱火」
--   （atgmTubes 两枚弹心，炮长十字线导引——真弹是毫米波雷达、发射后不管，游戏里同车载反坦克导弹一路），发射箱、导轨跟炮一起俯仰。
--   炮塔模型是 tools/models/riwp.py 照配图比例拼的（写进 stryker.glb，转轴、耳轴、炮口、并列机枪口、光电头都在元数据里）；
--   后来的 SGT Stout 把地狱火换成第二具毒刺（8 枚），这里按 2020 年的第一阶段
D.mshorad = wheeled({ cat = "aa", L = 22, W = 8.4, H = 9.0, hullH = 5.8, clear = 1.6, speed = 75.4, accel = 10, rev = 23.3, turn = 44,
  axles = { -6.8, -3.2, 2.6, 6.2 }, steer = 2, wr = 1.45, ww = 1.0, wx = 3.5,
  turret = { pivot = V(0, 5.8, 0.6), size = V(4.0, 1.8, 4.2), style = "ifv", trav = 80, elev = { -8, 70 }, pods = true },
  gun = { pivot = V(0, 0.7, -2.0), len = 6.4, cal = 0.22 }, sight = V(-1.3, 1.6, -1.6),
  smoke = { banks = { { at = V(3.6, -0.2, -6.0), yaw = 30, hull = true }, { at = V(-3.6, -0.2, -6.0), yaw = -30, hull = true } }, n = 4 },
  -- 发射口（耳轴系，riwp.py 打印的）：毒刺 2 × 2 管口（上排左、右，下排左、右）、地狱火上下两枚的弹心
  sam = { tubes = { V(-2.85, 0.34, -3.45), V(-2.27, 0.34, -3.45), V(-2.85, -0.24, -3.45), V(-2.27, -0.24, -3.45) } },
  atgmTubes = { V(2.66, 0.52, -1.22), V(2.66, -0.22, -1.22) },
  weapons = { "ac30", "sfim92", "hf114l", "coax" } })
D.cram = wheeled({ cat = "aa", L = 19, W = 8.0, H = 9.6, hullH = 4.4, clear = 1.6, speed = 46.7, accel = 6, rev = 15.6, turn = 30, truck = true,
  axles = { -5.4, -2.0, 5.4 }, steer = 1, wr = 1.5, ww = 1.0, wx = 3.2,
  turret = { pivot = V(0, 4.4, 3.0), size = V(3.6, 2.4, 3.6), style = "vulcan", trav = 100, elev = { -5, 85 }, dome = true },
  gun = { pivot = V(0, 1.2, -1.2), len = 6.0, cal = 0.3, gatling = true }, sight = V(-1.0, 2.0, -0.6),
  smoke = { banks = { { at = V(3.4, -0.8, -7.4), yaw = 30, hull = true }, { at = V(-3.4, -0.8, -7.4), yaw = -30, hull = true } }, n = 2 },
  weapons = { "vulcan" } })

-- M42「清道夫」自行高炮（12-02 用户发的模型，blveh.json m42）：1953 年起装备，M41 轻型坦克底盘；22.5 吨、AOS-895-3 500 马力、公路 72 公里 / 时；
--   敞开式炮塔一对 40 毫米博福斯 M2A1（方向 40° / 秒、俯仰 −3°～+85°），没有雷达——光学瞄准；车组六人（游戏里算四人）。
--   尺寸、负重轮、炮塔座圈、炮耳轴、两根炮管（离耳轴 ±0.36 格）照模型量的
D.m42 = tracked({ cat = "aa", L = 17.0, W = 9.2, H = 8.4, hullH = 5.4, clear = 1.2, speed = 56.0, accel = 4.9, rev = 11.7, turn = 40,
  rw = { n = 5, r = 0.91, x = 3.7, z0 = -4.88, z1 = 4.27 },
  turret = { pivot = V(0, 5.34, -1.74), size = V(6.7, 3.2, 6.9), style = "spaag", trav = 40, elev = { -3, 85 }, twin = 0.72 },
  gun = { pivot = V(0, 0.67, 0.22), len = 8.4, cal = 0.28, barrels = { V(-0.36, -0.01, 0), V(0.36, -0.01, 0) } }, sight = V(1.46, 1.68, -2.52),
  sightZoom = { day = { 1.5 } },   -- M38 环形 / 反射瞄准具，没有夜视
  weapons = { "bofors40" }, seats = 2 })
-- ADATS 防空反坦克导弹车（12-02 用户发的模型，blveh.json adats）：M113A2 底盘上的 ADATS 炮塔（加拿大 1989 年起装备；美国试过、没列装）；
--   15.8 吨、6V53T 275 马力、公路 58 公里 / 时；炮塔两侧各 4 联装发射筒（绕耳轴俯仰）共 8 枚 MIM-146，炮塔后上方 X 波段搜索雷达一直转、前面光电跟踪；三人车组
D.adats = tracked({ cat = "aa", L = 16.1, W = 8.3, H = 8.6, hullH = 5.6, clear = 1.2, speed = 45.1, accel = 3.8, rev = 11.7, turn = 42,
  rw = { n = 5, r = 0.85, x = 3.2, z0 = -4.87, z1 = 2.82 },
  turret = { pivot = V(0.04, 5.62, 0), size = V(5.1, 3.0, 8.6), style = "launcher", trav = 60, elev = { -10, 85 }, radar = true },
  gun = { pivot = V(0, 1.78, 0.59), len = 4.9, cal = 0 }, sight = V(0, 1.68, -3.08),
  sam = { tubes = { V(-3.17, 0.24, -4.9), V(3.19, 0.24, -4.9), V(-2.19, 0.24, -4.9), V(2.22, 0.24, -4.9),
    V(-3.17, -0.75, -4.9), V(3.19, -0.75, -4.9), V(-2.19, -0.75, -4.9), V(2.22, -0.75, -4.9) } },
  weapons = { "sadats" } })
-- NASAMS 防空导弹发射车（12-02 用户发的模型，blveh.json nasams）：挪威康斯伯格 / 美国雷神的国家先进地空导弹系统的发射车——6×6 卡车驮一个转盘，
--   上面两排三联装发射箱共 6 枚 AIM-120C（发射箱绕支架顶上的耳轴起竖；模型原来仰着 30°，转回放平当行军姿势）；约 14 吨（估）、公路 80 公里 / 时；两人车组。
--   真系统的雷达（AN/MPQ-64「哨兵」）是另一辆车，游戏里算在这辆车上（GroundRadars）
D.nasams = wheeled({ cat = "aa", L = 22.9, W = 8.2, H = 11.8, hullH = 6.3, clear = 1.4, speed = 62.2, accel = 6, rev = 15.6, turn = 32, truck = true,
  axles = { -7.32, 4.48, 8.05 }, steer = 1, wr = 1.49, ww = 1.1, wx = 2.7,
  -- 12-09 第七十四包：发射箱同爱国者——行军放平，停稳了起竖到原模型那个 30° 发射角（约 6 秒）才能发射，一开车先放平（turret.erect，Drive.lua）
  turret = { pivot = V(0.07, 6.3, 6.01), size = V(6.1, 5.6, 12.4), style = "launcher", trav = 30, elev = { 0, 60 }, erect = { deg = 30, up = 6, down = 5 } },
  gun = { pivot = V(0, 3.64, -0.06), len = 7.2, cal = 0, hit = { size = V(6.0, 4.1, 12.4), off = V(0.05, -0.16, -0.95) } },   -- hit：整包发射箱（耳轴系，模型上量的）当「炮管」挨打
  sight = V(0, 6.16, -6.44),
  sam = { tubes = { V(-1.97, 0.95, -7.2), V(0, 0.95, -7.2), V(2.07, 0.95, -7.2), V(-1.97, -1.09, -7.2), V(0, -1.09, -7.2), V(2.07, -1.09, -7.2) } },
  weapons = { "saim120" } })

---------------------------------------------------------------- 火炮

D.plz07 = tracked({ cat = "arty", L = 22, W = 9.6, H = 9.0, hullH = 4.4, clear = 1.3, speed = 46.7, accel = 4.2, rev = 11.7, turn = 34,
  rw = { n = 6, r = 1.0, x = 3.8, z0 = -7.4, z1 = 7.2 },
  turret = { pivot = V(0, 4.4, 2.2), size = V(7.2, 3.0, 8.4), style = "sph", trav = 25, elev = { -3, 65 } },
  gun = { pivot = V(0, 1.4, -4.0), len = 15, cal = 0.42, brake = true, fume = true }, sight = V(-2.4, 2.8, -3.0),
  smoke = { banks = { { at = V(3.4, 1.4, -3.4), yaw = 35 }, { at = V(-3.4, 1.4, -3.4), yaw = -35 } }, n = 4 },
  weapons = { "how155" } })
D.m109a7 = tracked({ cat = "arty", L = 24, W = 10.2, H = 9.4, hullH = 4.2, clear = 1.4, speed = 47.4, accel = 4.0, rev = 14.0, turn = 32,
  rw = { n = 7, r = 1.0, x = 4.0, z0 = -7.8, z1 = 7.6 },
  turret = { pivot = V(0, 4.2, 2.8), size = V(8.4, 3.4, 10.4), style = "sph", trav = 22, elev = { -3, 70 } },
  gun = { pivot = V(0, 1.6, -5.0), len = 17, cal = 0.44, brake = true, fume = true }, sight = V(-2.8, 3.0, -3.6),
  smoke = { banks = { { at = V(4.0, 1.6, -4.4), yaw = 35 }, { at = V(-4.0, 1.6, -4.4), yaw = -35 } }, n = 4 },
  weapons = { "how155" } })
-- M270 多管火箭炮（Mr. Penguin 的 CC-BY 模型，models/veh/m270.glb）。12-11 第七十五包（上一包说的「把发射箱切出来、打的时候转向抬起、火箭弹拖着烟飞出去」）：
--   原模型的发射装填模块（LLM：两个六联装发射箱 + 箱架 + 装填吊臂）在模型里转到了左边、抬着 28.5°，还和车体是一整块网格——
--   tools/models/llmsplit.py 把它切出来（Gun_L1）、转回行军姿势（放平、箱口朝驾驶室、吊臂收进箱架），原模型整车偏右的 1.1 格挪回车中心（元数据 off）；
--   座圈转轴在车中心往后 5.39、离地 4.6，俯仰耳轴在箱架尾部（座圈后 3.53）——都是切出来以后在模型上量的。
--   发射架照真车：停稳了自动起竖（先抬到 15° 离开托架才转方位），之后方位、俯仰都跟着炮兵视角的瞄准点（俯仰按距离：VehDefs.mlrsElev，越远抬得越高）；
--   一开车先转回正前、放平（turret.erect.aim，Drive.lua）。真 M270 方位 5°/s、俯仰 0.9°/s，M270A1 换了新的机电系统、瞄准时间缩了约八成——游戏照 A1 估：
--   方位 25°/s、俯仰 6°/s。hit：整个发射装填模块（耳轴系里的盒子）当「炮管」挨打。
--   mlrs.tubes：12 个箱口（耳轴系，模型上量的；两箱 × 上下两排 × 三联），按左右箱轮着的顺序（真车齐射也是两箱交替，发射架晃得小）
D.m270 = tracked({ cat = "arty", L = 20, W = 9.4, H = 8.2, hullH = 4.4, clear = 1.4, speed = 49.8, accel = 4.0, rev = 14.0, turn = 34,
  rw = { n = 6, r = 1.0, x = 3.7, z0 = -6.8, z1 = 6.8 }, cab = true,
  turret = { pivot = V(0, 4.6, 5.39), size = V(8.7, 3.1, 7.7), style = "launcher", trav = 25, elev = { 0, 60 },
    erect = { aim = true, deg = 15, rate = 6 } },
  gun = { pivot = V(0, -0.058, 3.528), len = 10.47, cal = 0, hit = { size = V(8.75, 6.3, 10.82), off = V(0, 0.01, -5.06) } },
  sight = V(0, -0.8, -11.4),
  smoke = { banks = { { at = V(3.4, -1.4, -8.6), yaw = 30, hull = true }, { at = V(-3.4, -1.4, -8.6), yaw = -30, hull = true } }, n = 4 },
  mlrs = { tubes = { V(-3.37, 1.96, -10.44), V(3.43, 1.97, -10.47), V(-2.13, 1.96, -10.45), V(2.17, 1.96, -10.46), V(-0.87, 1.96, -10.45), V(0.93, 1.96, -10.46),
    V(-3.37, 0.71, -10.44), V(3.43, 0.72, -10.47), V(-2.13, 0.71, -10.44), V(2.17, 0.72, -10.46), V(-0.87, 0.71, -10.45), V(0.91, 0.71, -10.45) } },
  weapons = { "mlrs" } })

-- 爱国者 M903 发射车（M901 半挂车上的发射站；原模型 Muhamad Mirza Arrafi，models/veh/patriot.glb）：
--   12-09 第七十四包（用户「导弹发射车啥的也搞起来」）：原来武器表是空的、标着「有飞机以前不给选」（needsAir）——飞机早就有了，做成真能打的：
--   4 个发射箱各一枚 MIM-104E GEM-T（模型上就是 4 个 PAC-2 发射箱，2 × 2）；连里的 AN/MPQ-65 相控阵雷达算在这辆车上（GroundRadars）。
--   发射架照真车：行军时放平在车上，停稳以后液压起竖到固定的 38° 发射角（turret.erect：约 9 秒），起竖到位才能发射；
--   起竖以后发射架才能转方位（左右各 110°：turret.arc，慢）；一开车先把发射架转回正前、放平（约 7 秒）才走得了（Drive.lua）。
--   原模型的发射箱是抬着 34° 的（网格里的长边量的）：VehModels 按 gun.rest 绕铰链转回放平当零位，竖起来照真车到 38°；铰链、4 个箱口照模型量的
--   （Blender 里把炮那一组绕铰链压平以后量的——铰链离地 5.5、在车中心往后 12.0 格；箱口在铰链前 15.7、上下两排离铰链 1.95 / 4.0、左右 −1.33 / +1.55）
--   12-11 第七十六包（用户「继续打磨」）：四条支腿切出来了（tools/models/legsplit.py，元数据 g = "Leg"）——行军时收起（千斤顶提起、支腿绕车架边上的铰链
--   往上折 75°，斜竖在四个角上），停稳以后先放支腿（先放平、再落千斤顶，legs.t 秒），支腿落地了发射架才起竖；收的时候反过来：发射架先转回正前、放平，
--   再收支腿，收好才走得了（Drive.lua st.legK；别人看见的照服务器的车模属性 Lg）。真车每侧两条支腿，行军收起宽 2.9 米、放下 6.55 米；
--   怎么收的没查到，折 75° 是量的：折 90° 前面两条插进放平的发射箱
D.patriot = wheeled({ cat = "aa", L = 28, W = 8.4, H = 10, hullH = 4.4, clear = 1.8, speed = 54.4, accel = 6, rev = 15.6, turn = 32, truck = true,
  axles = { -9.6, -5.8, 6.2, 9.6 }, steer = 1, wr = 1.6, ww = 1.1, wx = 3.4,
  turret = { pivot = V(0, 5.5, 12.0), size = V(5.0, 1.6, 3.6), style = "launcher", trav = 12, arc = { -110, 110 }, elev = { 0, 38 },
    erect = { deg = 38, up = 9, down = 7 } },
  gun = { pivot = V(0, 0, 0), len = 15.7, cal = 0, rest = 34, hit = { size = V(5.9, 5.8, 15.7), off = V(0.06, 3.2, -7.85) } },   -- hit：整包发射箱（放平时铰链系里的盒子）
  -- 支腿：t 放下（或收起）一共几秒；fold 收起时往上折几度；lift 千斤顶提几格；split 前多少用来放平支腿（剩下的落千斤顶）
  legs = { t = 4, fold = 75, lift = 0.9, split = 0.55 },
  sight = V(-4.2, 2.5, -6),
  sam = { tubes = { V(1.55, 4.0, -15.7), V(-1.33, 4.0, -15.7), V(1.55, 1.95, -15.7), V(-1.33, 1.95, -15.7) } },
  weapons = { "spac2" } })

-- 没有激光测距机的（用户 11-25「全部都做」⑤：战雷历史模式里这种车按 R 是车长估距——要等两秒、有误差）：
--   豹 1（体视测距仪，豹 1A5 才换激光）、M60A1（合像测距仪，M60A3 才有激光）、BMP-1；其余的车都有激光测距
local NO_LRF = { leo1 = true, m60a1 = true, bmp1 = true, t64a = true,   -- T-64A：TPD-2-49 合像测距瞄准镜（T-64B 才有激光）
  brdm2 = true, strela1 = true, type87rcv = true,   -- 11-27 补的：BRDM-2 的 PP-61AM、箭-1 的光学瞄准具、87 式的潜望瞄准镜都没有激光测距
  m60 = true, m60a1rise = true, leo1a1a1 = true,   -- 11-27 拆出来的：M60 / M60A1 RISE 合像测距仪、豹 1A1A1 体视测距仪
  type86 = true, m2a0 = true, m2a2 = true,   -- 86 式（同 BMP-1）、M2 / M2A2 的 ISU 都没有激光测距
  m42 = true,   -- 12-02：M42 只有光学瞄准具
  -- 12-16 二战的坦克都没有测距仪（车长、炮长目测 / 瞄准镜里的分划估距）
  pz3j = true, pz4h = true, tiger1 = true, sherman = true, m4a4 = true, m26 = true, t34m42 = true, kv1 = true, chiha = true, chinu = true, t26 = true }
-- 战斗全重（吨；用户「把123做掉」③ 撞车、翻车：VehCollide.lua 按它分撞击的速度变化——重车撞轻车，轻车的车组撞晕、重车几乎没事）：
--   上面各型注释里写过的照公开资料抄过来，没查到准数的标「估」（同底盘、同代的车比着估）
local MASS = {
  -- 中国：99A（估，公开 55～58）、99 式（估，见上）、96B / 96 / 96A、59 式、69-II（估）、04 式改、08 式改、PGZ-07（估）、PGL-625（估：6×6 卡车底盘）、
  --   LD-2000（估：8×8 卡车底盘）、PLZ（估：155 毫米履带自行榴弹炮）
  ztz99a = 55, ztz99base = 53, ztz96 = 43, ztz96base = 41, ztz96a = 42.8, type59 = 36, type69 = 37, zbd04g = 24.5, zbl08g = 21,
  pgz07 = 35, pgl625 = 23, ld2000 = 30, plz07 = 30, pgz95 = 22.5, hq17 = 32, fk2000 = 30,   -- 12-02：PGZ-09 约 35 吨、PGZ-95 22.5 吨、红旗-17 / FK-2000（估）
  -- 苏 / 俄：T-90M / T-90A、T-80U / T-80B / T-80BVM、T-64A / T-64B、T-72B3 / 乌拉尔 / T-72A / T-72B、BMPT、BMP-1 / BMP-2 / BMP-2M（估）、
  --   BRDM-2、箭-1、铠甲-S1（估：KamAZ-6560 底盘满载 30 吨上下）、T-34-85、SU-100
  t90m = 46.5, t90a = 46.5, t80u = 46, t80b = 42.5, t80bvm = 46, t64a = 38, t64b = 39, t72b3 = 46, t72ural = 41, t72a = 41.5, t72b = 44.5,
  bmpt = 47, bmp1 = 13.3, type86 = 13.3, bmp2 = 14.3, bmp2m = 15, brdm2 = 7, strela1 = 7, pantsir = 30, t3485 = 32, su100 = 31.6,
  -- 12-16 二战的坦克（照公开资料）：III 号 J、IV 号 H、虎式、M4 / M4A4、M26、T-34（1942）、KV-1、九七式、三式、T-26
  pz3j = 21.5, pz4h = 25, tiger1 = 57, sherman = 30.3, m4a4 = 31.6, m26 = 41.9, t34m42 = 30.9, kv1 = 47.5, chiha = 15, chinu = 18.8, t26 = 10.3,
  -- 德国：豹 2A6 / 2A7V / 2A4 / 2A0（估）/ 2A5（估）、豹 1 / 1A1A1 / 1A5、猎豹（1A2 同 1A1）、黄鼠狼 1A3、KPz 70
  leo2a6 = 59.9, leo2a7v = 66.5, leo2a4 = 55, leo2a0 = 55.2, leo2a5 = 59.5, leo1 = 40, leo1a1a1 = 42.4, leo1a5 = 42.4,
  gepard1a1 = 47.5, gepard1a2 = 47.5, marder1a3 = 35, kpz70 = 50,
  -- 美国：M1 / IPM1 / M1A1（1985）/ M1A1 HC（估）/ M1A2（估）/ SEP（估）/ SEPv3；老的 m1a1（带 ARAT、TUSK：按 M1A1 SA 估 63）、m1a2（SEPv2：估 64.6）；
  --   M60 / M60A1 / RISE（估）/ M60A3、M551、M2 / M2A2（估）/ M2A3、悍马（估：M1151 加装甲 4.4）、JLTV（估：6.4）、M163（估：M113 底盘 12.3）、
  --   M-SHORAD（估：斯特赖克 A1 20 吨上下）、C-RAM（估：陆基密集阵 + 卡车）、M109A7（估）、M270、爱国者（估：M901 发射车连牵引车）
  m1 = 54.4, m1ip = 55.7, m1a1base = 57.2, m1a1hc = 61, m1a2base = 62.5, m1a2sep = 63, m1a2sep3 = 66.8, m1a1 = 63, m1a2 = 64.6,
  m60 = 46.3, m60a1 = 49.7, m60a1rise = 50.5, m60a3 = 52.6, m551 = 15.2, m2a0 = 22.6, m2a2 = 30, m2a3 = 30.4, hmmwv = 4.4, jltv = 6.4,
  m163 = 12.3, mshorad = 20, cram = 24, m109a7 = 35.4, m270 = 24.8, patriot = 32, m42 = 22.5, adats = 15.8, nasams = 14,   -- 12-02：M42、ADATS（M113A2）、NASAMS 发射车（估）
  -- 法国、日本：勒克莱尔、10 式、74 式 / 74 式改、87 式侦察警戒车
  leclerc = 56.5, type10 = 44, type74 = 38, type74g = 38.7, type87rcv = 15,
}
VehDefs.MASS = MASS
-- 发动机功率（马力；12-27 机库的数据页上写「功率」「单位功率」。只给人看，跑多快照旧按 speed）：公开资料里各型的发动机；没查到准数的在行尾标「估」
local POWER = {
  -- 中国：59 式 12150L 520、69-II 580、96 式 12150L7 730、96A 800、96B 1000、99 式 / 99A 1500、86 式 300、04 式改 590、08 式改（道依茨）440、
  --   PGZ-95 450（估）、PGZ-09 800（估）、红旗-17 840（估：同道尔底盘）、PGL-625 420（估）、FK-2000 517（估）
  type59 = 520, type69 = 580, ztz96base = 730, ztz96a = 800, ztz96 = 1000, ztz99base = 1500, ztz99a = 1500, type86 = 300, zbd04g = 590, zbl08g = 440,
  pgz95 = 450, pgz07 = 800, hq17 = 840, pgl625 = 420, fk2000 = 517,
  -- 苏 / 俄：T-26 90、T-34 / T-34-85 / SU-100 500、KV-1 600、T-64 5TDF 700、T-72 / T-72A 780、T-72B 840、T-72B3 1130、T-80B 1100、T-80U / BVM 1250、
  --   T-90A 1000、T-90M 1130、BMPT 1000、BMP-1 / 2 300、BMP-2M 360（估）、BRDM-2 / 箭-1 140、铠甲-S1 400
  t26 = 90, t34m42 = 500, t3485 = 500, su100 = 500, kv1 = 600, t64a = 700, t64b = 700, t72ural = 780, t72a = 780, t72b = 840, t72b3 = 1130,
  t80b = 1100, t80u = 1250, t80bvm = 1250, t90a = 1000, t90m = 1130, bmpt = 1000, bmp1 = 300, bmp2 = 300, bmp2m = 360, brdm2 = 140, strela1 = 140, pantsir = 400,
  -- 德国：III 号 J / IV 号 H（HL 120）300、虎式 700、豹 1 / 猎豹 830、黄鼠狼 600、KPz 70 / 豹 2 1500
  pz3j = 300, pz4h = 300, tiger1 = 700, leo1 = 830, leo1a1a1 = 830, leo1a5 = 830, gepard1a1 = 830, gepard1a2 = 830, marder1a3 = 600, kpz70 = 1500,
  leo2a0 = 1500, leo2a4 = 1500, leo2a5 = 1500, leo2a6 = 1500, leo2a7v = 1500,
  -- 美国：M4（R975）400、M4A4（A57）425、M26 / M42 500、M551 300、M163 215、M60 各型 750、M2 500、M2A2 / A3 600、M1 各型 1500、
  --   C-RAM 500（估：牵引车）、ADATS（M113A2 底盘）275、M-SHORAD（斯特赖克）450、NASAMS 330（估：卡车底盘）、爱国者（M983 牵引车）450
  sherman = 400, m4a4 = 425, m26 = 500, m42 = 500, m551 = 300, m163 = 215, m60 = 750, m60a1 = 750, m60a1rise = 750, m60a3 = 750,
  m2a0 = 500, m2a2 = 600, m2a3 = 600, m1 = 1500, m1ip = 1500, m1a1base = 1500, m1a1hc = 1500, m1a1 = 1500, m1a2base = 1500, m1a2sep = 1500, m1a2 = 1500, m1a2sep3 = 1500,
  cram = 500, adats = 275, mshorad = 450, nasams = 330, patriot = 450,
  -- 日本、法国：九七式 170、三式 240、87 式侦察警戒车 305、74 式 720、10 式 1200、勒克莱尔 1500
  chiha = 170, chinu = 240, type87rcv = 305, type74 = 720, type74g = 720, type10 = 1200, leclerc = 1500,
}
VehDefs.POWER = POWER
-- 每个型号补上默认值、名字
for id, d in pairs(D) do
  d.id = id
  d.mass = d.mass or MASS[id] or (({ tank = 45, apc = 18, aa = 25, arty = 30 })[d.cat] or 20)   -- 没登记的新车：按类别估
  d.lrf = not NO_LRF[id]
  d.seats = d.seats or 1
  d.travel = d.travel or ((d.arch == "wheeled") and 0.75 or 0.55)   -- 悬架行程（上下各多少格）
  d.rev = d.rev or d.speed * 0.4
  if d.arch == "tracked" then d.rw.y = d.rw.y or d.rw.r end
end

-- 有原模型的型号（ImportedMeta：网页版装备模型原样转的，真实尺寸）：炮塔转轴、炮耳轴、炮口位置照原模型——
--   炮弹从看得见的炮口出去、炮长瞄准镜跟着真炮塔；不管导没导入都一样（服务器和客户端算出来一致）
do
  local ok, IM = pcall(function()
    local m = script and script.Parent and script.Parent:FindFirstChild("ImportedMeta")
    return m and require(m) or nil
  end)
  local VL = nil   -- 同模型各型的外观微调（VariantLooks：炮管长短、车顶机枪换手动的）
  pcall(function()
    local m = script and script.Parent and script.Parent:FindFirstChild("VariantLooks")
    VL = m and require(m) or nil
  end)
  if ok and type(IM) == "table" and IM.alias and IM.m then
    for id, key in pairs(IM.alias) do
      local d, info = D[id], IM.m[key]
      if d and info and (info.tur or info.gun) then
        -- 型号表原来的转轴、炮长留着：没导入原模型时零件拼的炮塔、炮还按它摆（不然炮塔离开车体顶，C-RAM、斯特赖克高出 2 格）
        d.turret.pivot0 = d.turret.pivot
        if d.gun then d.gun.pivot0, d.gun.len0 = d.gun.pivot, d.gun.len end
        -- 原模型没有单独的炮塔（爱国者只有会俯仰的发射架）：转轴照型号表，耳轴照原模型（客户端 VehModels 也是这么摆的）
        -- 元数据 off（12-11 第七十五包，M270：原模型整车偏右 1.1 格）：原模型坐标里的点加上它才是车的底座系（同 VehModels）
        local off = info.off and V(info.off[1], info.off[2], info.off[3]) or V(0, 0, 0)
        local tur = info.tur and (V(info.tur[1], info.tur[2], info.tur[3]) + off) or d.turret.pivot
        d.turret.pivot = tur   -- 瞄准镜、烟幕弹发射架都是相对炮塔转轴的，跟着挪
        if info.gun then
          d.gun.pivot = V(info.gun[1], info.gun[2], info.gun[3]) + off - tur
          if info.muz and info.muz > 1 then d.gun.len = info.muz end
        end
        -- 炮长主瞄准镜、并列机枪口照原模型（用户：观瞄系统位置要对）：瞄准镜视角从模型上那个镜头看出去
        if info.sight then d.sight = V(info.sight[1], info.sight[2], info.sight[3]) + off - tur end
        -- 并列机枪口（用户 11-29「机枪开火位置不对」）：tools/models/coaxmeasure.py 在原模型的防盾正面量的（原来手写的点没跟着原模型的炮塔挪），
        --   枪口就在防盾面上往前一点；原模型防盾上看不到机枪的（coax = false，「有的坦克没有机枪就别弄了」）把并列机枪那一栏去掉
        if info.coax == false then
          d.coax = nil
          for i = #d.weapons, 1, -1 do
            if d.weapons[i] == "coax" then table.remove(d.weapons, i) end
          end
        elseif info.coax then
          d.coax = V(info.coax[1], info.coax[2], info.coax[3]) - tur
          d.coaxLen = 0.3
        end
        -- 遥控武器站（M1A2 车长位的 CROWS + M2）：底座跟着炮塔转、自己再转，M2 自己俯仰；机枪那一栏从并列机枪换成它的 12.7 毫米机枪
        --   （用户：机枪也要能转动、开火位置和枪口对上、弹道顺着枪管）
        -- 同一个原模型的几型车各自微调（VariantLooks，用户 11-29）：炮管长短（豹 2A4 的 L/44、M1 的 105 毫米）——炮口跟着挪；
        --   早期型没有 CROWS（M1A2、SEP）：车顶换手动 M2，并列机枪照旧
        local LK = VL and VL.get(id)
        if LK and LK.gun and LK.gun.len and d.gun and d.gun.len then d.gun.len = d.gun.len * LK.gun.len end
        if info.rws and info.rws.p and info.rws.g then
          local rp = V(info.rws.p[1], info.rws.p[2], info.rws.p[3]) + off
          local rg = V(info.rws.g[1], info.rws.g[2], info.rws.g[3]) + off
          local mk = (LK and LK.rws) or info.rws.mk
          d.rws = { pivot = rp - tur, gun = rg - rp, len = info.rws.muz or 2.5, trav = 120, rate = 90, elev = { -20, 60 }, mk = mk }
          -- 手动的车长重机枪（99A 的 12.7 毫米；M1 一族、T-90 的车长机枪 keep：真车上另有一挺并列机枪）：并列机枪留着，第 3 栏是车顶重机枪
          if mk == "manual" or info.rws.keep then
            table.insert(d.weapons, "hmg")
          else
            for i, wid in ipairs(d.weapons) do
              if wid == "coax" then d.weapons[i] = "hmg" end
            end
          end
        end
        d.model = key
      end
    end
  end
end

-- 零件拼的坦克（没有原模型：M10）：车长位上一个会转的遥控武器站（用户 11-19：坦克的机枪要能转，开火位置要在机枪）——
--   机枪那一栏从并列机枪（主炮旁边）换成它的 12.7 毫米机枪；有原模型的坦克在元数据里给（tools/models/vehrws.py）
for _, d in pairs(D) do
  if d.cat == "tank" and not d.rws and not d.model and d.cupola and not d.noRoofMg then
    local top = (d.turret and d.turret.size and d.turret.size.Y) or 2.3
    d.rws = { pivot = V(d.cupola.X, top, d.cupola.Z), gun = V(0, 0.62, -0.45), len = 2.45, trav = 120, rate = 90, elev = { -15, 55 }, mk = "rws" }
    for i, wid in ipairs(d.weapons) do
      if wid == "coax" then d.weapons[i] = "hmg" end
    end
  end
end

-- 主战坦克的机枪：11-22 用户「坦克不要弄哪个机枪」时关掉过（并列机枪、车顶的遥控武器站 / 手动重机枪都去掉，只剩主炮）；
--   11-27「坦克的机枪就用空格键触发吧」、11-28 夜「为什么没有机枪 豹2a7」——开回来：并列机枪（主炮旁边）、车顶武器站照原车，
--   按住空格打（Drive.lua），机器人开的坦克打步兵也用（AIVeh.lua weaponsOf）。改成 false 又全去掉
VehDefs.TANK_MG = true
if not VehDefs.TANK_MG then
  for _, d in pairs(D) do
    if d.cat == "tank" then
      d.rws, d.noRoofMg = nil, true
      local keep = {}
      for _, wid in ipairs(d.weapons or {}) do
        if wid ~= "coax" and wid ~= "hmg" then table.insert(keep, wid) end
      end
      d.weapons = keep
    end
  end
end

function VehDefs.get(id) return D[id] end

-- 炮塔、炮的坐标系：base 是车底（着地中心）的 CFrame
function VehDefs.turretCF(d, base, yaw)
  return base * CFrame.new(d.turret.pivot) * CFrame.Angles(0, -math.rad(yaw or 0), 0)
end
function VehDefs.gunCF(d, base, yaw, pitch)
  return VehDefs.turretCF(d, base, yaw) * CFrame.new(d.gun.pivot) * CFrame.Angles(math.rad(pitch or 0), 0, 0)
end
-- 没有炮塔的车（自行火炮、歼击车：SU-100、ISU-152……炮装在车体正面的炮盾里）：turret.arc = { 左, 右 }（度，往右为正）是炮的方向射界——
--   用户 11-28「中国当年买过的坦克你也找模型」：SU-100 左右各 8°。yaw 按炮塔的存法（0～360，0 = 正前，往右为正）进出；
--   没写 arc 的车（转得了一圈的炮塔）原样返回
function VehDefs.arcYaw(d, yaw)
  local arc = d and d.turret and d.turret.arc
  if not arc then return yaw end
  local a = ((yaw or 0) + 180) % 360 - 180
  return math.clamp(a, arc[1], arc[2]) % 360
end
-- 想转到 want（度，同上）超出射界多少：超在右边为正、左边为负，没超 / 没有射界为 0（开车的人不打方向时车体自己转过去对准：同战雷的歼击车）
function VehDefs.arcOver(d, want)
  local arc = d and d.turret and d.turret.arc
  if not arc then return 0 end
  local a = ((want or 0) + 180) % 360 - 180
  if a > arc[2] then return a - arc[2] end
  if a < arc[1] then return a - arc[1] end
  return 0
end
-- 遥控武器站：底座跟炮塔转（yaw）再自己转（my，度，往右为正，同炮塔），M2 俯仰（mp，度，抬头为正）
function VehDefs.rwsCF(d, base, yaw, my, mp)
  local R = d.rws
  return VehDefs.turretCF(d, base, yaw) * CFrame.new(R.pivot) * CFrame.Angles(0, -math.rad(my or 0), 0) * CFrame.new(R.gun)
    * CFrame.Angles(math.rad(mp or 0), 0, 0)
end
-- 遥控武器站要转到多少才对着 target（世界坐标）：返回 my、mp（夹在俯仰范围里）
function VehDefs.rwsAim(d, base, yaw, target)
  local R = d.rws
  local piv = VehDefs.turretCF(d, base, yaw) * CFrame.new(R.pivot)
  local rel = piv:PointToObjectSpace(target)
  local my = math.deg(math.atan2(rel.X, -rel.Z))
  local horiz = math.sqrt(rel.X * rel.X + rel.Z * rel.Z)
  local mp = math.deg(math.atan2(rel.Y - R.gun.Y, math.max(horiz, 1)))
  return my, math.clamp(mp, R.elev[1], R.elev[2])
end
-- 炮口（主炮）；coax 并列机枪口；rws 遥控武器站的枪口（my、mp 是它的转角）；bi：双联炮（gun.barrels）第几门
function VehDefs.muzzle(d, base, yaw, pitch, which, my, mp, bi)
  if which == "rws" and d.rws then
    return VehDefs.rwsCF(d, base, yaw, my, mp) * CFrame.new(0, 0, -d.rws.len)
  end
  if which == "coax" and d.coax then
    -- 并列机枪装在炮上（跟炮一起绕炮耳轴俯仰）：炮耳轴的坐标系里挪到机枪口，再往前 coaxLen（原模型量的 0.3 格，手写的 1.2 格）
    local g = VehDefs.gunCF(d, base, yaw, pitch)
    return g * CFrame.new(d.coax - d.gun.pivot) * CFrame.new(0, 0, -(d.coaxLen or 1.2))
  end
  local b = bi and d.gun.barrels and d.gun.barrels[bi]
  local g = VehDefs.gunCF(d, base, yaw, pitch)
  if b then g = g * CFrame.new(b) end
  return g * CFrame.new(0, 0, -(d.gun.len > 0 and d.gun.len or 2))
end
-- 车体上的自动榴弹发射器第 i 具转到 yaw（度，往右为正）、el（度，往上为正）时的炮口（世界坐标）：炮管绕转轴（agl.piv）转；没给转轴的就是 at
function VehDefs.aglMuzzle(d, base, i, yaw, el)
  local A = d.agl
  local at, pv = A.at[i], A.piv and A.piv[i]
  if not pv then return (base * CFrame.new(at)).Position end
  local cf = base * CFrame.new(pv) * CFrame.Angles(0, -math.rad(yaw or 0), 0) * CFrame.Angles(math.rad(el or 0), 0, 0)
  return (cf * CFrame.new(at - pv)).Position
end
-- 车体上的自动榴弹发射器（BMPT 的 AG-30M，d.agl）第 i 具打 target（世界坐标）：在射界里、打得到就返回 true、出膛方向（低伸弹道：
--   按真重力 g = Gravity × drop 解 tanθ = (v² − √(v⁴ − g(g·x² + 2y·v²))) / (g·x)）、发射口、方位、俯仰（度）；打不到 false（方位、俯仰照样给：
--   射界外按边上那一度、打不到的俯仰按 0——客户端的炮管照它转）
function VehDefs.aglAim(d, base, i, target, w)
  local A = d and d.agl
  local at = A and A.at[i]
  if not at or typeof(target) ~= "Vector3" then return false end
  w = w or VehDefs.W.ag30
  local o = (base * CFrame.new((A.piv and A.piv[i]) or at)).Position   -- 按转轴解（炮口离转轴不到一格）
  local rel = base:VectorToObjectSpace(target - o)
  local yaw = math.deg(math.atan2(rel.X, -rel.Z))
  local arc = A.arc[i]
  local yc = math.clamp(yaw, arc[1], arc[2])
  if yaw < arc[1] or yaw > arc[2] then return false, nil, nil, yc, 0 end
  local x = math.sqrt(rel.X * rel.X + rel.Z * rel.Z)
  if x < 5 then return false, nil, nil, yc, 0 end
  local v, g = w.speed, workspace.Gravity * (w.drop or 0.14)
  local disc = v ^ 4 - g * (g * x * x + 2 * rel.Y * v * v)
  if disc < 0 then return false, nil, nil, yc, A.elev[2] end
  local th = math.atan((v * v - math.sqrt(disc)) / (g * x))
  local el = math.deg(th)
  if el < A.elev[1] or el > A.elev[2] then return false, nil, nil, yc, math.clamp(el, A.elev[1], A.elev[2]) end
  local ry = math.rad(yaw)
  local dl = Vector3.new(math.sin(ry) * math.cos(th), math.sin(th), -math.cos(ry) * math.cos(th))
  return true, base:VectorToWorldSpace(dl), VehDefs.aglMuzzle(d, base, i, yaw, el), yaw, el
end
-- 双联炮下一发用哪一门：cur 上一发是第几门（nil：第一门）；没有 barrels 的炮 nil
function VehDefs.nextBarrel(d, cur)
  local B = d and d.gun and d.gun.barrels
  if not B or #B == 0 then return nil end
  return ((cur or 0) % #B) + 1
end
-- 这件武器从哪个口出去：遥控站的 12.7 毫米机枪 → rws；别的机枪 → 并列机枪口；主炮 → nil
function VehDefs.mgWhich(d, wid)
  local w = VehDefs.W[wid]
  if not w or w.kind ~= "gun" then return nil end
  if wid == "hmg" and d.rws then return "rws" end
  return d.coax and "coax" or nil
end
-- 支腿（爱国者 d.legs，12-11 第七十六包）：展开程度 k（0 收起 … 1 放下）→ 支腿放平了几成 a、千斤顶落下了几成 b（各 0…1，缓起缓停）。
--   放下：k 从 0 到 split 放平支腿，split 到 1 落千斤顶；收起倒过来（先提千斤顶、再折起支腿）
function VehDefs.legAB(d, k)
  local s = (d.legs and d.legs.split) or 0.5
  local a = math.clamp(k / s, 0, 1)
  local b = math.clamp((k - s) / math.max(1 - s, 1e-3), 0, 1)
  return a * a * (3 - 2 * a), b * b * (3 - 2 * b)
end
-- 支腿一块的坐标系（车底座系里）：hinge 铰链（元数据 hp，车的坐标）、side 左 −1 右 +1、jack 是不是千斤顶那一块；
--   这一块放下时相对铰链的 CFrame 乘在后面就是它现在的样子。收起：绕铰链（沿 Z 的轴）往上折 fold 度（外端朝上），千斤顶沿支腿的「上」提 lift 格
function VehDefs.legCF(d, hinge, side, k, jack)
  local L = d.legs
  local a, b = VehDefs.legAB(d, k)
  local cf = CFrame.new(hinge) * CFrame.Angles(0, 0, side * math.rad(L.fold) * (1 - a))
  if jack then cf = cf * CFrame.new(0, L.lift * (1 - b), 0) end
  return cf
end
-- 火箭炮（M270）的发射架打多远抬多高（12-11 第七十五包）：最近 20°、最远 60°（真车的射表也是越远抬得越高；GPS 弹的射程不靠俯仰定——
--   这里管的是出箱方向，后面照 rocketPath 那条弧线拐到落点）。Drive.lua 照它抬发射架，ArtyView 照它画弧线
function VehDefs.mlrsElev(w, dist)
  local a = math.clamp((dist - (w.minR or 0)) / math.max(1, (w.maxR or 1) - (w.minR or 0)), 0, 1)
  return 20 + 40 * a
end
-- 火箭弹的弧线（12-11 第七十五包，M270 的 GMLRS）：服务器 Armor.lua 照它飞、客户端 Fx 照它画、炮兵视角 ArtyView 照它画弧线、报飞行时间——
--   三次贝塞尔：P0 箱口 → P3 落点；P1 顺着出箱方向 d0 往前上方（水平距离的 0.42 倍），P2 在落点上空往回一点（末段约 65° 往下扎：
--   GPS 弹末段近乎垂直落下，这里 70°～74°）；弧长 / 1600 + 1.5 秒飞完（6 公里约 6.3 秒、最高约 2000 格、最快约 590 米 / 秒；1.5 公里约 2.6 秒。
--   估：真弹最快 2.5 马赫以上，射程照游戏缩了、时间没按比例缩——不然一眨眼就到，看不见弧线）。返回四个点、总时间、助推段占时间的几成（2 秒，最多四成五）
VehDefs.RKT_BOOST = 2.0
function VehDefs.rocketPath(P0, d0, P3)
  local flat = Vector3.new(P3.X - P0.X, 0, P3.Z - P0.Z)
  local fd = math.max(flat.Magnitude, 1)
  local dirH
  if flat.Magnitude > 1 then
    dirH = flat.Unit
  else
    local h = Vector3.new(d0.X, 0, d0.Z)
    dirH = (h.Magnitude > 1e-3) and h.Unit or Vector3.new(0, 0, -1)
  end
  local P1 = P0 + d0 * (fd * 0.42)
  local P2 = P3 - dirH * (fd * 0.14) + Vector3.new(0, fd * 0.3 + math.max(0, P1.Y - P3.Y) * 0.5, 0)
  local len = ((P1 - P0).Magnitude + (P2 - P1).Magnitude + (P3 - P2).Magnitude + (P3 - P0).Magnitude) / 2
  local tf = 1.5 + len / 1600
  return { P0, P1, P2, P3 }, tf, math.min(0.45, VehDefs.RKT_BOOST / tf)
end
-- 弧线上的进度：时间 x（0～1）→ 曲线参数 u、du/dx。助推段 xb 里从出箱的速度（全速的一成五）匀加速到全速，之后匀速
function VehDefs.rocketU(x, xb)
  x = math.clamp(x, 0, 1)
  local v0 = 0.15
  local tot = (1 - xb) + xb * (1 + v0) / 2
  if x < xb then
    local a = (1 - v0) / xb
    return (v0 * x + 0.5 * a * x * x) / tot, (v0 + a * x) / tot
  end
  return (xb * (1 + v0) / 2 + (x - xb)) / tot, 1 / tot
end
-- 第 x（0～1，按时间）处的位置、速度（格 / 秒）
function VehDefs.rocketAt(P, tf, xb, x)
  local u, du = VehDefs.rocketU(x, xb)
  local a = 1 - u
  local pos = P[1] * (a * a * a) + P[2] * (3 * a * a * u) + P[3] * (3 * a * u * u) + P[4] * (u * u * u)
  local d = (P[2] - P[1]) * (3 * a * a) + (P[3] - P[2]) * (6 * a * u) + (P[4] - P[3]) * (3 * u * u)
  return pos, d * (du / tf)
end

-- 烟幕弹发射筒：返回 { { pos, dir }, … }（世界坐标）；装在炮塔上的随炮塔转，hull 的装在车体上
function VehDefs.smokeTubes(d, base, yaw)
  local out = {}
  local S = d.smoke
  if not S then return out end
  local tcf = VehDefs.turretCF(d, base, yaw)
  for _, b in ipairs(S.banks) do
    local frame = (b.hull and (base * CFrame.new(0, d.hullH, 0)) or tcf) * CFrame.new(b.at)
    for i = 1, S.n do
      local fan = (S.n > 1) and ((i - 1) / (S.n - 1) - 0.5) or 0
      local yaw2 = math.rad(b.yaw + fan * 40 * (b.yaw >= 0 and 1 or -1))
      local local_ = CFrame.Angles(0, -yaw2, 0) * CFrame.Angles(math.rad(35), 0, 0)
      local cf = frame * CFrame.new(fan * 0.9, (i % 2) * 0.35, 0) * local_
      table.insert(out, { pos = cf.Position, dir = cf.LookVector })
    end
  end
  return out
end

-- 地空导弹的射程照战雷资料卡的发射距离（12-05 用户「导弹还原不对 跟战雷全部对齐」；WtMissiles.C[武器].rng 公里 → 格，1 米 = 2.8 格）：
--   上面表里手写的 range 是老比例尺的（57E6 才 3.9 公里、毒刺 1.4 公里），这里盖掉——防空火控的「够不够得着」、服务器发射时的复核都看它。
--   飞行参数（速度、过载、制导时间、推力）在 AirDefs.W（同一张卡，AirDefs.applyCard）
do
  local okWM, WM = pcall(function() return require(script.Parent:WaitForChild("WtMissiles", 5)) end)
  if okWM and type(WM) == "table" and WM.C then
    for id, w in pairs(VehDefs.W) do
      local c = WM.C[id]
      if w.kind == "sam" and c and c.rng then w.range = c.rng * 1000 * 2.8 end
    end
  end
end

-- 开炮的后坐（12-06 夜用户「为什么步战车开机炮后坐力那么大」「给所有载具在所有环节的所有动作都还原物理引擎」）：
--   原来按「大炮 / 小炮」两档写死（坦克、自行火炮一档；别的一档），车里每打一发都按 120 毫米主炮那么震——步战车机炮一分钟两百发就一直猛晃。
--   现在按真的后坐冲量算：冲量 ≈ 弹丸动量 + 火药燃气动量（千牛·秒；公开的弹重、装药、初速估的，都标了估），行程 = 炮管往后坐多少（米）。
--   车被推多少看「冲量 ÷ 车重」，跟 M1A2 打 120 毫米（28 千牛·秒 ÷ 64.6 吨）比：一样就是 1，步战车的 25 毫米只有 0.03
--   估：120 / 125 毫米滑膛炮 ≈ 28～30（尾翼稳定脱壳穿甲弹连弹托 8～9 公斤 × 1600～1750 米 / 秒 + 装药 8～10 公斤的燃气），行程 0.34 米（M256 / 2A46 后坐长约 0.3～0.34 米）；
--   105 毫米 ≈ 19、行程 0.3；100 毫米 D-10T ≈ 23、0.5（后坐长 570 毫米）；85 毫米 ≈ 13；BMP-3 的 100 毫米低膛压炮 ≈ 6；BMP-1 的 73 毫米 ≈ 2；
--   30 毫米 ≈ 0.55（0.39 公斤 × 960 + 0.12 公斤燃气）、25 毫米 ≈ 0.35、35 毫米 ≈ 1.15、40 毫米 ≈ 1.2、20 毫米 ≈ 0.2；行程 2～6 厘米；
--   14.5 毫米 ≈ 0.1、12.7 毫米 ≈ 0.06、7.62 毫米 ≈ 0.02
local RECOIL = {
  { "^gun152k70", 36, 0.4 }, { "^gun125", 30, 0.34 }, { "^gun120", 28, 0.34 }, { "^gun105", 19, 0.3 }, { "^gun100d", 23, 0.5 }, { "^gun100s", 23, 0.5 },
  { "^gun100$", 6, 0.3 }, { "^gun152$", 18, 0.4 }, { "^gun85", 13, 0.45 },
  -- 12-16 二战的坦克炮（冲量 ≈ 弹重 × 初速 + 装药 × 1.5 倍初速，估）：45 毫米 1.5、5 厘米 L/60 3.5、57 毫米短炮 1、75 毫米 5～8、76.2 毫米 5.2、8.8 厘米 11、90 毫米 14
  { "^gun45$", 1.5, 0.25 }, { "^gun50l60", 3.5, 0.3 }, { "^gun57t97", 1.0, 0.2 }, { "^gun75m3", 5.1, 0.3 }, { "^gun75l48", 7.8, 0.35 }, { "^gun75t3", 5.8, 0.33 },
  { "^gun76", 5.2, 0.33 }, { "^gun88kwk36", 11.2, 0.45 }, { "^gun90m3", 14, 0.4 }, { "^gun73", 2, 0.2 },
  { "^bofors40", 1.2, 0.06 }, { "^ac35", 1.15, 0.05 }, { "^ac30", 0.55, 0.04 }, { "^ac2a42", 0.55, 0.04 }, { "^zpt99", 0.55, 0.04 }, { "^ac25", 0.35, 0.035 },
  { "^m242", 0.35, 0.035 }, { "^rh202", 0.2, 0.025 }, { "^vulcan", 0.2, 0.02 }, { "^kpvt", 0.1, 0.02 },
}
local RECOIL_REF = 28 / 64.6   -- M1A2 打 120 毫米：冲量 ÷ 车重
function VehDefs.recoilOf(wid)
  local w = VehDefs.W[wid or ""]
  for _, r in ipairs(RECOIL) do
    if string.find(wid or "", r[1]) then return r[2], r[3] end
  end
  if not w then return 0, 0 end
  if w.kind == "gun" then return ((w.snd == "mg127") and 0.06 or 0.02), 0.01 end
  if w.kind == "shell" and (w.rate or 1) < 0.5 then return 0.5, 0.04 end   -- 没登记的机关炮（估）
  if w.kind == "shell" then return (w.dmg or 0) >= 300 and 25 or 10, 0.3 end   -- 没登记的炮（估）
  return 0, 0
end
-- 这一发把这辆车推多少（跟 M1A2 打 120 毫米比，1 = 一样）
function VehDefs.recoilRel(d, wid)
  local I = VehDefs.recoilOf(wid)
  return (I / math.max((d and d.mass) or 30, 1)) / RECOIL_REF
end

-- 这辆车的这件武器（12-06 夜，用户「现在机枪弹道不太真实 不太还原」）：机枪照战雷那一辆车（WtMg.lua，tools/wt/mgtable.py 从官方维基生成）——
--   射速（发 / 分）、一条弹带几发、一共带几发、换弹带几秒（基础乘员）、默认弹带里哪几发是曳光弹（trc）、型号（wtName）、穿深（pen）。
--   原来所有坦克共用一挺 750 发 / 分、200 发一条的「并列机枪」：M240 实际 940、MG3A1 1200、PKT 700、M73 500……
--   不是机枪、或者战雷里没有这辆车（BRDM-2）的照 VehDefs.W。伤害、射程、声音、弹道（Ballistics.MG）照旧按武器
local WtMg = false
local wofCache = setmetatable({}, { __mode = "k" })
function VehDefs.wOf(d, wid)
  local w = VehDefs.W[wid]
  if not w or w.kind ~= "gun" or type(d) ~= "table" or not d.id then return w end
  if WtMg == false then
    WtMg = nil
    pcall(function()
      local m = script.Parent:FindFirstChild("WtMg") or script.Parent:WaitForChild("WtMg", 3)
      WtMg = m and require(m) or nil
    end)
  end
  local per = wofCache[d]
  if not per then
    per = {}
    wofCache[d] = per
  end
  local c = per[wid]
  if c ~= nil then return c or w end
  local m = WtMg and WtMg[d.id] and WtMg[d.id][wid]
  if type(m) ~= "table" or type(m.rof) ~= "number" or m.rof <= 0 then
    per[wid] = false
    return w
  end
  c = table.clone(w)
  c.base = w   -- 原来那张（按武器表查键的地方用：Ents.lua shotWid）
  c.rate = 60 / m.rof
  if type(m.belt) == "number" and m.belt > 0 then
    c.mag = m.belt
    if type(m.rounds) == "number" then c.reserve = math.max(0, m.rounds - m.belt) end
  end
  if type(m.rl) == "table" and type(m.rl[1]) == "number" then c.reload = m.rl[1] end
  c.trc = (type(m.tr) == "string" and #m.tr > 0) and m.tr or nil
  c.wtName = m.n
  c.pen = m.pen
  per[wid] = c
  return c
end

return VehDefs
