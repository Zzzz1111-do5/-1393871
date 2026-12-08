--!optimize 2
-- 大战略（用户 12-07「你把它当成一个3d大现代版钢4去做就行」→「一比一还原钢4」）——共用定义：时间、地形、资源、建筑、装备、营 / 连、
--   师的预设编制、科技、国策、法令、开局。服务器（Main/Rts/Gs*.lua）和客户端（Client/Rts/Gs*.lua）共用这一份。
--   只借这一类游戏（大战略）的玩法：省份、工厂、生产线、科技、国策、师编制、组织度和兵力的战斗；名字、内容、数值、公式都是我们自己的，
--   背景是现代（2030 年起），装备用游戏里已有的车、飞机模型。设计见 docs/gs_design.md
local G = {}

---------------------------------------------------------------- 时间

G.START = { 2030, 1, 1 }          -- 开局日期
-- 速度：真实几秒走一个钟头（1～5 档，0 = 暂停）
G.SPEED = { 0.5, 0.25, 0.12, 0.06, 0.025 }
G.MDAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
-- 第 n 个钟头（从开局算）→ 年、月、日、时
function G.dateOf(hours)
  local day = math.floor(hours / 24)
  local h = hours % 24
  local y, m, d = G.START[1], G.START[2], G.START[3] + day
  while true do
    local md = G.MDAYS[m] + ((m == 2 and y % 4 == 0) and 1 or 0)
    if d <= md then break end
    d -= md
    m += 1
    if m > 12 then m = 1 y += 1 end
  end
  return y, m, d, h
end
function G.dateText(hours)
  local y, m, d, h = G.dateOf(hours)
  return string.format("%d 年 %d 月 %d 日 %02d:00", y, m, d, h)
end

---------------------------------------------------------------- 地形

-- move：走过去的时间 ×；atk：在这里进攻的伤害 ×；def：在这里防守的防御 ×；width：战斗宽度；armorK：装甲在这里打得出几成
G.TERRAIN = {
  plains = { name = "平原", move = 1.0, atk = 1.0, def = 1.0, width = 84, armorK = 1.0 },
  forest = { name = "森林", move = 1.4, atk = 0.85, def = 1.15, width = 72, armorK = 0.7 },
  hills = { name = "丘陵", move = 1.5, atk = 0.8, def = 1.25, width = 72, armorK = 0.8 },
  mountain = { name = "山地", move = 2.2, atk = 0.62, def = 1.5, width = 60, armorK = 0.5 },
  urban = { name = "城市", move = 1.2, atk = 0.72, def = 1.4, width = 96, armorK = 0.6 },
  marsh = { name = "沼泽", move = 2.0, atk = 0.7, def = 1.2, width = 60, armorK = 0.45 },
  desert = { name = "荒漠", move = 1.1, atk = 1.0, def = 0.92, width = 96, armorK = 1.0 },
}
G.TERRAIN_ORDER = { "plains", "forest", "hills", "mountain", "urban", "marsh", "desert" }

---------------------------------------------------------------- 资源、建筑、工厂

G.RES = { "oil", "steel", "alu", "rare" }
G.RES_NAME = { oil = "石油", steel = "钢铁", alu = "铝", rare = "稀土" }
-- 建筑：cost = 建设点数；slot = 占地区的建筑位；prov = 按省份建（要塞）；max = 一个地区 / 省最多几级
G.BLD = {
  civ = { name = "民用工厂", cost = 7200, slot = true, max = 24 },
  mil = { name = "军用工厂", cost = 5600, slot = true, max = 24 },
  infra = { name = "基础设施", cost = 2600, max = 5 },
  aa = { name = "防空设施", cost = 1500, max = 5 },
  fort = { name = "陆上要塞", cost = 650, max = 5, prov = true },
}
G.BLD_ORDER = { "civ", "mil", "infra", "aa", "fort" }
G.CP_PER_CIV = 5.2            -- 一座民用工厂一天给多少建设点数
G.MAX_FACT_PROJ = 15          -- 一个建设项目最多几座民用工厂一起干
G.IC_PER_MIL = 5.2            -- 一座军用工厂一天的产能（乘生产效率）
G.MAX_FACT_LINE = 15          -- 一条生产线最多几座军用工厂
G.EFF_START = 0.12            -- 新开的生产线效率
G.EFF_CAP = 0.55              -- 效率上限（研究工业技术再往上）
G.EFF_GROW = 0.012            -- 每天往上限长（离上限越近长得越慢）
G.RES_PER_INFRA = 0.1         -- 地区的资源产出 × (0.7 + 基础设施 × 0.1)

---------------------------------------------------------------- 装备（生产线造的东西）

-- ic：造一件要多少产能；res：一条线每座工厂每天要的资源；gens：几代（科技解锁，越新数值越高）；model：地图上、界面里的 3D 小图（RtsDefs 的单位键）
G.EQ = {
  inf = { name = "步兵武器", ic = 0.55, res = { steel = 0.2 }, model = "rifle" },
  sup = { name = "支援装备", ic = 4.2, res = { alu = 0.25 }, model = "engineer" },
  art = { name = "牵引火炮", ic = 3.8, res = { steel = 0.35 }, model = "mortar" },
  spg = { name = "自行火炮", ic = 12, res = { steel = 0.5, oil = 0.2 }, model = "arty" },
  mlrs = { name = "火箭炮", ic = 9, res = { steel = 0.4, alu = 0.2 }, model = "mlrs" },
  at = { name = "反坦克导弹", ic = 4.4, res = { rare = 0.2, alu = 0.15 }, model = "at" },
  aa = { name = "防空导弹", ic = 5, res = { rare = 0.2, alu = 0.2 }, model = "manpads" },
  ifv = { name = "步战车", ic = 10, res = { steel = 0.45, oil = 0.2 }, model = "ifv" },
  mbt = { name = "主战坦克", ic = 17, res = { steel = 0.7, rare = 0.15 }, model = "mbt" },
  recon = { name = "侦察车", ic = 6, res = { steel = 0.25, oil = 0.1 }, model = "recon" },
  uav = { name = "无人机", ic = 14, res = { alu = 0.4, rare = 0.25 }, model = "uav" },
}
G.EQ_ORDER = { "inf", "sup", "art", "spg", "mlrs", "at", "aa", "ifv", "mbt", "recon", "uav" }
-- 代际：数值 ×（一代 1、二代 1.18、三代 1.36）；要研究哪项才造得了这一代（见 G.TECH 的 eq）
G.GEN_K = { 1.0, 1.18, 1.36 }

---------------------------------------------------------------- 营、连（师的组成）

-- 数值是这个游戏自己定的（不照搬任何游戏）：
--   hp 兵力 · org 组织度 · soft 对软攻击 · hard 对硬攻击 · def 防御（守的时候挡多少）· brk 突破（攻的时候挡多少）·
--   armor 装甲 / pierce 穿深（毫米，装甲比对面穿深厚：打它的伤害少一截、它打出去多一截）· hardness 硬度（0 软～1 硬：挨对软还是对硬）·
--   width 宽度 · speed 公里 / 时 · man 人力 · eq 要的装备 {类 = 件数} · need 要先研究的科技
-- support = 支援连（宽度 0，五个格子）；line = 战斗营（五列、每列五个）
G.BAT = {
  inf = { name = "步兵营", line = true, width = 3, man = 900, eq = { inf = 110 }, hp = 28, org = 68, soft = 8, hard = 1.4, def = 26, brk = 6,
    armor = 0, pierce = 60, hardness = 0, speed = 4.5, model = "rifle" },
  mech = { name = "机械化步兵营", line = true, width = 3, man = 750, eq = { inf = 80, ifv = 42 }, hp = 30, org = 56, soft = 14, hard = 6, def = 28, brk = 18,
    armor = 140, pierce = 320, hardness = 0.62, speed = 9, model = "ifv", need = "mech1" },
  armor = { name = "装甲营", line = true, width = 3, man = 420, eq = { mbt = 46 }, hp = 15, org = 26, soft = 16, hard = 22, def = 10, brk = 46,
    armor = 640, pierce = 700, hardness = 0.92, speed = 8, model = "mbt", need = "mbt1" },
  art = { name = "炮兵营", line = true, width = 2, man = 520, eq = { art = 20, inf = 30 }, hp = 8, org = 10, soft = 30, hard = 3, def = 9, brk = 4,
    armor = 0, pierce = 80, hardness = 0, speed = 4.5, model = "mortar" },
  spg = { name = "自行火炮营", line = true, width = 2, man = 460, eq = { spg = 20 }, hp = 9, org = 12, soft = 32, hard = 4, def = 10, brk = 9,
    armor = 40, pierce = 80, hardness = 0.5, speed = 8, model = "arty", need = "spg1" },
  mlrs = { name = "火箭炮营", line = true, width = 2, man = 400, eq = { mlrs = 14 }, hp = 7, org = 8, soft = 44, hard = 4, def = 6, brk = 7,
    armor = 30, pierce = 60, hardness = 0.45, speed = 7, model = "mlrs", need = "mlrs1" },
  at = { name = "反坦克营", line = true, width = 1, man = 480, eq = { at = 38, inf = 30 }, hp = 9, org = 14, soft = 3, hard = 19, def = 9, brk = 4,
    armor = 0, pierce = 820, hardness = 0, speed = 4.5, model = "at" },
  aa = { name = "防空营", line = true, width = 1, man = 420, eq = { aa = 26 }, hp = 8, org = 14, soft = 4, hard = 3, def = 7, brk = 2,
    armor = 0, pierce = 60, hardness = 0, speed = 6, air = 22, model = "manpads" },
  -- 支援连
  recon = { name = "侦察连", support = true, man = 150, eq = { sup = 12, recon = 8 }, hp = 2, soft = 3, hard = 1, def = 2, brk = 3, speed = 12, model = "recon",
    eff = { initiative = 0.1 }, tip = "开战先手：攻击 +10%" },
  eng = { name = "工兵连", support = true, man = 300, eq = { sup = 30 }, hp = 2, soft = 1, def = 6, brk = 3, speed = 4.5, model = "engineer",
    eff = { entrench = 0.25 }, tip = "防御 +6、挖工事快 25%" },
  med = { name = "医疗连", support = true, man = 220, eq = { sup = 18 }, hp = 3, speed = 4.5, model = "medic", eff = { orgRegen = 0.2, hpLoss = 0.15 }, tip = "组织度恢复 +20%、兵力损失 −15%" },
  log = { name = "后勤连", support = true, man = 220, eq = { sup = 26 }, hp = 1, speed = 6, model = "recon", eff = { speed = 0.1, orgRegen = 0.1 }, tip = "行军 +10%、组织度恢复 +10%" },
  sart = { name = "炮兵连", support = true, man = 260, eq = { art = 10 }, hp = 2, soft = 13, hard = 1, def = 2, brk = 1, speed = 4.5, model = "mortar", tip = "对软 +13" },
  sat = { name = "反坦克连", support = true, man = 220, eq = { at = 14 }, hp = 2, soft = 1, hard = 8, def = 2, pierce = 760, speed = 4.5, model = "at", tip = "对硬 +8" },
  saa = { name = "防空连", support = true, man = 180, eq = { aa = 10 }, hp = 2, soft = 1, hard = 1, def = 2, speed = 6, air = 10, model = "manpads", tip = "防空 +10" },
  drone = { name = "无人机连", support = true, man = 120, eq = { uav = 6, sup = 6 }, hp = 1, soft = 8, hard = 4, def = 1, brk = 2, speed = 10, model = "uav",
    eff = { initiative = 0.08 }, need = "uav1", tip = "对软 +8、对硬 +4、先手 +8%" },
}
G.LINE_ORDER = { "inf", "mech", "armor", "art", "spg", "mlrs", "at", "aa" }
G.SUP_ORDER = { "recon", "eng", "med", "log", "sart", "sat", "saa", "drone" }
G.COLS, G.ROWS, G.SUP_SLOTS = 5, 5, 5

-- 预设编制（每国开局都有；玩家能改、能存新的）
G.TEMPLATES = {
  { name = "步兵师", cols = { { "inf", "inf", "inf" }, { "inf", "inf", "inf" }, { "art", "art" } }, sup = { "eng", "recon" } },
  -- 机械化、装甲师开局不带牵引炮（拖慢全师），用支援炮兵连；研究了自行火炮再加一列（电脑自己会加，GsAI）
  { name = "机械化师", cols = { { "mech", "mech", "mech" }, { "mech", "mech", "mech" } }, sup = { "eng", "recon", "log", "sart" }, need = "mech1" },
  { name = "装甲师", cols = { { "armor", "armor", "armor" }, { "mech", "mech" } }, sup = { "recon", "eng", "saa", "sart" }, need = "mbt1" },
  { name = "守备师", cols = { { "inf", "inf", "inf" }, { "inf", "inf" }, { "at" } }, sup = { "eng" } },
}

-- 一个编制的数值（给服务器、界面共用）：cols = { { 营键 … } … }，sup = { 连键 … }；gen = 这一国各类装备第几代（{ inf = 2, … }）
--   兵力、攻击、防御、突破加起来；组织度、硬度按宽度平均；装甲 = 0.35 × 最厚 + 0.65 × 平均，穿深 = 0.3 × 最高 + 0.7 × 平均；
--   速度 = 战斗营里最慢的；装备、人力加起来
function G.divStats(tpl, gen)
  local s = { hp = 0, org = 0, soft = 0, hard = 0, def = 0, brk = 0, armor = 0, pierce = 0, hardness = 0, width = 0, speed = 99, man = 0, air = 0, eq = {},
    eff = {}, nLine = 0, train = 0 }
  local wsum, armSum, armMax, pSum, pMax, n = 0, 0, 0, 0, 0, 0
  -- 补员领到的装备新旧混着：代可以是小数（1.4 代），在两代之间插值
  local function genK(b)
    local k, c = 0, 0
    for e in pairs(b.eq) do
      local g = math.clamp((gen and gen[e]) or 1, 1, #G.GEN_K)
      local lo = math.floor(g)
      local hi = math.min(#G.GEN_K, lo + 1)
      k += G.GEN_K[lo] + (G.GEN_K[hi] - G.GEN_K[lo]) * (g - lo)
      c += 1
    end
    return (c > 0) and (k / c) or 1
  end
  local function add(key, isLine)
    local b = G.BAT[key]
    if not b then return end
    local k = genK(b)
    s.hp += b.hp
    s.soft += (b.soft or 0) * k
    s.hard += (b.hard or 0) * k
    s.def += (b.def or 0) * k
    s.brk += (b.brk or 0) * k
    s.man += b.man
    s.air += (b.air or 0) * k
    for e, c in pairs(b.eq) do s.eq[e] = (s.eq[e] or 0) + c end
    for ek, ev in pairs(b.eff or {}) do s.eff[ek] = (s.eff[ek] or 0) + ev end
    if isLine then
      local w = b.width
      s.width += w
      s.org += b.org * w
      s.hardness += (b.hardness or 0) * w
      wsum += w
      armSum += (b.armor or 0) * k
      armMax = math.max(armMax, (b.armor or 0) * k)
      n += 1
      s.speed = math.min(s.speed, b.speed)
    end
    pSum += (b.pierce or 0) * k
    pMax = math.max(pMax, (b.pierce or 0) * k)
  end
  local nAll = 0
  for _, col in ipairs(tpl.cols or {}) do
    for _, key in ipairs(col) do add(key, true) nAll += 1 end
  end
  for _, key in ipairs(tpl.sup or {}) do add(key, false) nAll += 1 end
  if wsum > 0 then
    s.org /= wsum
    s.hardness /= wsum
  end
  s.nLine = n
  if n > 0 then s.armor = 0.35 * armMax + 0.65 * armSum / n end
  if nAll > 0 then s.pierce = 0.3 * pMax + 0.7 * pSum / nAll end
  if s.speed > 50 then s.speed = 4.5 end
  s.speed *= 1 + (s.eff.speed or 0)
  s.train = 50 + n * 2   -- 训练天数
  return s
end

---------------------------------------------------------------- 战斗（每个钟头结算一次；Main/Rts/GsWar.lua）

G.HIT_BLOCKED, G.HIT_OPEN = 0.07, 0.32   -- 被防御 / 突破挡住的攻击、没挡住的，各有几成打中
G.ORG_DMG, G.HP_DMG = 0.1, 0.045          -- 一次打中扣多少组织度、兵力（两个步兵师打一个：守方一天半左右打崩）
G.ARMOR_BONUS = 0.35                     -- 装甲比对面穿深厚：打出去 +35%、挨打 −50%
G.WIDTH_EXTRA = 34                       -- 每多一个进攻方向：战斗宽度 +34（最多两次）
G.ENTRENCH_MAX, G.ENTRENCH_DAYS = 0.25, 8   -- 守着不动：最多防御 +25%（8 天挖满）
G.ORG_REGEN = 0.9                        -- 不打仗：每个钟头组织度回多少
G.RETREAT_ORG = 0                        -- 组织度到 0 撤退
G.KM_PER_STUD = 1.0                      -- 地图上一格 = 一公里
G.REINFORCE = 0.04                       -- 每天能补回缺编的几成（有装备、人力才补得上）
G.RIVER_ATK = 0.7                        -- 过河进攻（两省中心连线压着河，GsMap.riverCross）：打出去只有七成

---------------------------------------------------------------- 科技（三个研究格起，国策加到五个）

-- days：基础研究天数（一格一天一点）；year：哪一年的技术（提前研究要多花）；req：前置；
-- eff：作用——eq = { 装备 = 代 }（解锁 / 升代）、bat = 营 / 连、effCap 生产效率上限 +、cons 建设速度 +、res 资源产出 +、
--      doctrine 学说（ground 地面部队的加成）、slots 研究格 +、prodK 军用工厂产出 +
G.TECH_CATS = { { id = "inf", name = "步兵" }, { id = "armor", name = "装甲" }, { id = "art", name = "火力" }, { id = "ind", name = "工业" },
  { id = "elec", name = "电子" }, { id = "doc", name = "学说" } }
G.TECH = {
  -- 步兵
  inf1 = { cat = "inf", name = "模块化步枪", days = 90, year = 2030, eff = { eq = { inf = 2 } } },
  inf2 = { cat = "inf", name = "单兵数字化", days = 140, year = 2033, req = { "inf1" }, eff = { eq = { inf = 3 } } },
  sup1 = { cat = "inf", name = "野战通信网", days = 100, year = 2030, eff = { eq = { sup = 2 } } },
  sup2 = { cat = "inf", name = "野战指挥系统", days = 150, year = 2034, req = { "sup1" }, eff = { eq = { sup = 3 } } },
  at1 = { cat = "inf", name = "便携式反坦克导弹", days = 110, year = 2031, eff = { eq = { at = 2 } } },
  at2 = { cat = "inf", name = "攻顶反坦克导弹", days = 160, year = 2034, req = { "at1" }, eff = { eq = { at = 3 } } },
  aa1 = { cat = "inf", name = "便携式防空导弹", days = 110, year = 2031, eff = { eq = { aa = 2 } } },
  aa2 = { cat = "inf", name = "近程防空网", days = 160, year = 2034, req = { "aa1" }, eff = { eq = { aa = 3 } } },
  -- 装甲
  mech1 = { cat = "armor", name = "履带式步战车", days = 120, year = 2030, eff = { bat = { "mech" }, eq = { ifv = 1 } } },
  mech2 = { cat = "armor", name = "重型步战车", days = 160, year = 2033, req = { "mech1" }, eff = { eq = { ifv = 2 } } },
  mech3 = { cat = "armor", name = "无人炮塔步战车", days = 200, year = 2036, req = { "mech2" }, eff = { eq = { ifv = 3 } } },
  mbt1 = { cat = "armor", name = "三代主战坦克", days = 140, year = 2030, eff = { bat = { "armor" }, eq = { mbt = 1 } } },
  mbt2 = { cat = "armor", name = "主动防护坦克", days = 180, year = 2033, req = { "mbt1" }, eff = { eq = { mbt = 2 } } },
  mbt3 = { cat = "armor", name = "下一代主战坦克", days = 230, year = 2037, req = { "mbt2" }, eff = { eq = { mbt = 3 } } },
  recon1 = { cat = "armor", name = "轮式侦察车", days = 90, year = 2030, eff = { eq = { recon = 2 } } },
  -- 火力
  art1 = { cat = "art", name = "数字化火控", days = 110, year = 2030, eff = { eq = { art = 2 } } },
  art2 = { cat = "art", name = "制导炮弹", days = 160, year = 2034, req = { "art1" }, eff = { eq = { art = 3 } } },
  spg1 = { cat = "art", name = "自行榴弹炮", days = 130, year = 2031, req = { "art1" }, eff = { bat = { "spg" }, eq = { spg = 1 } } },
  spg2 = { cat = "art", name = "自动装填榴弹炮", days = 180, year = 2035, req = { "spg1" }, eff = { eq = { spg = 2 } } },
  mlrs1 = { cat = "art", name = "远程火箭炮", days = 140, year = 2031, req = { "art1" }, eff = { bat = { "mlrs" }, eq = { mlrs = 1 } } },
  mlrs2 = { cat = "art", name = "制导火箭弹", days = 190, year = 2035, req = { "mlrs1" }, eff = { eq = { mlrs = 2 } } },
  -- 工业
  ind1 = { cat = "ind", name = "柔性生产线", days = 120, year = 2030, eff = { effCap = 0.1 } },
  ind2 = { cat = "ind", name = "工业机器人", days = 170, year = 2032, req = { "ind1" }, eff = { effCap = 0.1, prodK = 0.05 } },
  ind3 = { cat = "ind", name = "智能制造", days = 220, year = 2035, req = { "ind2" }, eff = { effCap = 0.1, prodK = 0.1 } },
  cons1 = { cat = "ind", name = "装配式建筑", days = 110, year = 2030, eff = { cons = 0.1 } },
  cons2 = { cat = "ind", name = "建筑机器人", days = 160, year = 2033, req = { "cons1" }, eff = { cons = 0.15 } },
  mine1 = { cat = "ind", name = "深层开采", days = 120, year = 2031, eff = { res = 0.15 } },
  mine2 = { cat = "ind", name = "稀土提纯", days = 170, year = 2034, req = { "mine1" }, eff = { res = 0.15 } },
  -- 电子
  elec1 = { cat = "elec", name = "相控阵雷达", days = 120, year = 2030, eff = { ground = { air = 0.15 } } },
  uav1 = { cat = "elec", name = "察打一体无人机", days = 150, year = 2031, req = { "elec1" }, eff = { bat = { "drone" }, eq = { uav = 1 } } },
  uav2 = { cat = "elec", name = "无人机蜂群", days = 210, year = 2035, req = { "uav1" }, eff = { eq = { uav = 2 } } },
  ew1 = { cat = "elec", name = "电子战", days = 160, year = 2032, req = { "elec1" }, eff = { ground = { def = 0.05, brk = 0.05 } } },
  comp1 = { cat = "elec", name = "量子计算", days = 240, year = 2036, req = { "ew1" }, eff = { research = 0.1 } },
  -- 学说（三条路，选一条往下走：机动战 / 火力优势 / 纵深防御）
  docA1 = { cat = "doc", name = "机动战", days = 120, year = 2030, excl = { "docB1", "docC1" }, eff = { ground = { brk = 0.1, speed = 0.1 } } },
  docA2 = { cat = "doc", name = "装甲突击群", days = 170, year = 2032, req = { "docA1" }, eff = { ground = { brk = 0.1, org = 5 } } },
  docA3 = { cat = "doc", name = "纵深突击", days = 220, year = 2035, req = { "docA2" }, eff = { ground = { soft = 0.08, hard = 0.08 } } },
  docB1 = { cat = "doc", name = "火力优势", days = 120, year = 2030, excl = { "docA1", "docC1" }, eff = { ground = { soft = 0.1 } } },
  docB2 = { cat = "doc", name = "侦察打击一体", days = 170, year = 2032, req = { "docB1" }, eff = { ground = { soft = 0.1, hard = 0.05 } } },
  docB3 = { cat = "doc", name = "精确打击", days = 220, year = 2035, req = { "docB2" }, eff = { ground = { hard = 0.1, def = 0.05 } } },
  docC1 = { cat = "doc", name = "纵深防御", days = 120, year = 2030, excl = { "docA1", "docB1" }, eff = { ground = { def = 0.12 } } },
  docC2 = { cat = "doc", name = "预设阵地", days = 170, year = 2032, req = { "docC1" }, eff = { ground = { def = 0.1, org = 8 } } },
  docC3 = { cat = "doc", name = "全民国防", days = 220, year = 2035, req = { "docC2" }, eff = { ground = { def = 0.08 }, manpower = 0.1 } },
}
G.TECH_LIST = {}
do
  for k, t in pairs(G.TECH) do
    t.key = k
    G.TECH_LIST[#G.TECH_LIST + 1] = k
  end
  table.sort(G.TECH_LIST, function(a, b)
    local ta, tb = G.TECH[a], G.TECH[b]
    if ta.cat ~= tb.cat then return ta.cat < tb.cat end
    if ta.year ~= tb.year then return ta.year < tb.year end
    return a < b
  end)
end
G.RESEARCH_SLOTS = 3
G.AHEAD_PENALTY = 0.4         -- 每提前一年：研究要多花 40%

---------------------------------------------------------------- 国策（原创的一棵树：四支）

-- days：多少天；req：前置（全部）；any：前置（任一）；excl：互斥；eff：完成时的效果——
--   civ / mil = { 加几座 }（加在国内有空位的地区）· infra = 全国基础设施 +1 的地区数 · pp 政治点数一次 · ppDay 每天 + · slots 研究格 + ·
--   research 研究速度 + · man 人力 + 千 · manK 人力比例 + · stab 稳定度 + · ws 战争支持度 + · eff 生产效率上限 + · res 资源 + ·
--   camp 加入阵营（"west" 北约 / "east" 华约 / "neutral" 中立）· tech 直接给一项研究的 X% 进度（{ cat, k }）· ground 地面部队加成
G.FOCUS = {
  -- 经济
  plan = { name = "国家发展纲要", days = 42, x = 1, y = 1, eff = { ppDay = 0.3, stab = 5 } },
  heavy = { name = "重工业振兴", days = 56, x = 1, y = 2, req = { "plan" }, eff = { civ = 2 } },
  infraF = { name = "交通网建设", days = 49, x = 2, y = 2, req = { "plan" }, eff = { infra = 6 } },
  milInd = { name = "军工联合体", days = 63, x = 1, y = 3, req = { "heavy" }, eff = { mil = 3 } },
  survey = { name = "资源普查", days = 49, x = 2, y = 3, req = { "infraF" }, eff = { res = 0.15 } },
  autom = { name = "制造业升级", days = 70, x = 1, y = 4, req = { "milInd" }, eff = { eff = 0.1, civ = 1 } },
  rare = { name = "战略矿产", days = 63, x = 2, y = 4, req = { "survey" }, eff = { res = 0.15, mil = 1 } },
  arsenal = { name = "国防工业基地", days = 77, x = 1, y = 5, any = { "autom", "rare" }, eff = { mil = 4 } },
  -- 军事
  reform = { name = "军队改革", days = 42, x = 4, y = 1, eff = { research = 0.05, ws = 5 } },
  mobil = { name = "动员体系", days = 49, x = 3, y = 2, req = { "reform" }, eff = { manK = 0.25 } },
  armorF = { name = "装甲兵建设", days = 56, x = 4, y = 2, req = { "reform" }, eff = { tech = { cat = "armor", k = 0.5 } } },
  artF = { name = "炮兵现代化", days = 56, x = 5, y = 2, req = { "reform" }, eff = { tech = { cat = "art", k = 0.5 } } },
  reserve = { name = "预备役制度", days = 63, x = 3, y = 3, req = { "mobil" }, eff = { man = 60 } },
  combined = { name = "合成化改革", days = 70, x = 4, y = 3, any = { "armorF", "artF" }, eff = { ground = { org = 5 } } },
  doctrine = { name = "联合作战学院", days = 70, x = 5, y = 3, req = { "artF" }, eff = { tech = { cat = "doc", k = 0.5 } } },
  elite = { name = "精锐部队", days = 77, x = 4, y = 4, req = { "combined" }, eff = { ground = { soft = 0.05, hard = 0.05 } } },
  -- 科研
  lab = { name = "国家实验室", days = 56, x = 6, y = 1, eff = { slots = 1 } },
  chips = { name = "芯片自主", days = 63, x = 6, y = 2, req = { "lab" }, eff = { research = 0.08, tech = { cat = "elec", k = 0.5 } } },
  univ = { name = "科研人才计划", days = 63, x = 7, y = 2, req = { "lab" }, eff = { research = 0.07 } },
  frontier = { name = "前沿科技", days = 84, x = 6, y = 3, req = { "chips", "univ" }, eff = { slots = 1 } },
  -- 外交、政治
  stance = { name = "外交方针", days = 35, x = 9, y = 1, eff = { pp = 50 } },
  joinW = { name = "加入北约", days = 49, x = 8, y = 2, req = { "stance" }, excl = { "joinE", "nonAl" }, eff = { camp = "west", ws = 10 } },
  joinE = { name = "加入华约", days = 49, x = 9, y = 2, req = { "stance" }, excl = { "joinW", "nonAl" }, eff = { camp = "east", ws = 10 } },
  nonAl = { name = "不结盟", days = 49, x = 10, y = 2, req = { "stance" }, excl = { "joinW", "joinE" }, eff = { stab = 10, ppDay = 0.4 } },
  warPrep = { name = "战争准备", days = 56, x = 8, y = 3, any = { "joinW", "joinE" }, eff = { ws = 15, mil = 2 } },
  defense = { name = "全民国防", days = 56, x = 10, y = 3, req = { "nonAl" }, eff = { ground = { def = 0.1 }, man = 40 } },
  unity = { name = "举国一致", days = 70, x = 9, y = 4, any = { "warPrep", "defense" }, eff = { stab = 10, ws = 10, ppDay = 0.3 } },
}
G.FOCUS_LIST = {}
for k, f in pairs(G.FOCUS) do f.key = k G.FOCUS_LIST[#G.FOCUS_LIST + 1] = k end
table.sort(G.FOCUS_LIST, function(a, b)
  local fa, fb = G.FOCUS[a], G.FOCUS[b]
  if fa.y ~= fb.y then return fa.y < fb.y end
  return fa.x < fb.x
end)

---------------------------------------------------------------- 法令、政治

-- 征兵：人口的几成能当兵；out = 工厂产出 ×；needWs = 战争支持度要到多少；war = 只有打仗时能用
G.LAW_CONS = {
  { key = "vol", name = "志愿兵役", man = 0.015, out = 1.0 },
  { key = "lim", name = "有限征召", man = 0.03, out = 1.0, needWs = 10 },
  { key = "ext", name = "普遍兵役", man = 0.05, out = 0.95, needWs = 40 },
  { key = "all", name = "全民动员", man = 0.08, out = 0.85, needWs = 70, war = true },
}
-- 经济：民用工厂留给民生的几成；build = 建设速度 ×；mil = 军工产出 ×
G.LAW_ECO = {
  { key = "civ", name = "民用经济", cons = 0.32, build = 1.0, mil = 0.9 },
  { key = "part", name = "部分动员", cons = 0.24, build = 1.0, mil = 1.0, needWs = 15 },
  { key = "war", name = "战时经济", cons = 0.15, build = 1.1, mil = 1.1, needWs = 40 },
  { key = "total", name = "全面战争", cons = 0.08, build = 1.15, mil = 1.2, needWs = 70, war = true },
}
G.LAW_COST = 120              -- 改一次法令多少政治点数
G.PP_DAY = 2                  -- 每天的政治点数
G.JUSTIFY_COST, G.JUSTIFY_DAYS = 60, 20   -- 对中立国宣战要先「准备战争理由」
G.CAPITULATE = 0.65           -- 投降进度到 65% 就投降：进度 = 开局的胜利点里丢了几成（首都丢了再加一成）

---------------------------------------------------------------- 国家、地图

G.NATIONS = 12
G.NATION_NAMES = { "赤原联邦", "北岭共和国", "铁湾自治领", "长河公国", "灰石联合体", "南岬共和国", "白沙王国", "黑松联邦", "云峰共和国", "碧海联盟",
  "金原合众国", "霜岭王国", "青丘公国", "落日共和国", "苍岩联邦", "雪原自治邦" }
G.NATION_COLORS = {
  { 168, 74, 60 }, { 70, 104, 150 }, { 196, 164, 82 }, { 92, 130, 88 }, { 128, 84, 120 }, { 184, 120, 70 }, { 210, 200, 168 }, { 58, 92, 96 },
  { 150, 150, 160 }, { 64, 128, 138 }, { 176, 146, 60 }, { 120, 140, 176 }, { 140, 110, 84 }, { 196, 104, 104 }, { 96, 96, 72 }, { 170, 186, 200 },
}
G.CAMPS = { west = { name = "北约" }, east = { name = "华约" }, neutral = { name = "中立" } }

return G
