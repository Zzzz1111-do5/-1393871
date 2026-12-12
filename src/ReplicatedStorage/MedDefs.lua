--!optimize 2
-- 「铁冠」（中世纪战役 + 即时战斗，第八十八包起）共用定义：势力、兵种、数值、阵型、战斗常数。服务器推演、客户端显示、测试都读这一份。
--   设计见 docs/med_design.md。原创：势力、地名、兵种名都是自己起的，不照搬任何现成游戏。
--   单位：距离一律用「格」（Roblox stud）；1 米 = D.M 格（人高 1.8 米 ≈ 6.3 格）。时间秒。
local D = {}

D.GAME = { zh = "铁冠", en = "Iron Crown" }
D.M = 3.5                 -- 1 米 = 3.5 格
D.HALF = 1050             -- 战场半边长（格）：2100 × 2100 格 ≈ 600 米见方
D.TICK = 0.1              -- 服务器推演一步
D.SNAP = 0.2              -- 位置快照间隔（每秒 5 次）
D.DELAY = 0.3             -- 客户端插值往回看多久（两次快照之间平滑过渡）
D.TIME_LIMIT = 30 * 60    -- 一场仗最长 30 分钟（到点守方算赢）
D.DEPLOY_TIME = 90        -- 布阵最长 90 秒（双方都点「开战」就提前开打）
D.G = 9.8 * 3.5           -- 重力（格 / 秒²）

-- 兵团规模（大厅里选）：每个兵团的人数乘这个
D.SIZES = { { key = "small", zh = "小", k = 0.5 }, { key = "medium", zh = "中", k = 0.75 }, { key = "large", zh = "大", k = 1.0 } }
D.LEVELS = { { key = "easy", zh = "宽松", k = 0.8 }, { key = "normal", zh = "正常", k = 1.0 }, { key = "hard", zh = "艰难", k = 1.2 } }

-- 两个势力（颜色就是罩袍、盾面、马衣、旗子上的国色：模型贴图的透明处露出这个颜色）
D.SIDES = {
  [1] = { key = "valen", zh = "瓦伦王国", en = "Kingdom of Valen", rgb = { 150, 30, 26 }, rgb2 = { 222, 184, 96 }, motto = "王冠在前" },
  [2] = { key = "dunmark", zh = "邓马克公国", en = "Duchy of Dunmark", rgb = { 30, 58, 132 }, rgb2 = { 226, 226, 214 }, motto = "铁壁不退" },
}

-- 兵种（第八十九包起 17 种：步兵 / 长兵 / 射手 / 骑兵四类；有的只有一国有）
--   men 满编人数 · hp 每人血量 · atk 近战攻击 · def 近战防御 · armor 护甲（减伤）· shield 盾（正面挡）· dmg 每下伤害 · ap 破甲（0～1）·
--   charge 冲锋加成 · antiCav 打骑兵加成 · reach 兵器够得着的距离（米）· cd 两次攻击间隔（秒）· morale 士气底子 ·
--   walk / run / chargeSp 速度（米 / 秒）· space 横向间距（米）· depth 纵向间距（米）· rows 默认几排 · weapon 兵器（动作按这个挑，见 D.WEAPONS）
--   远程：ranged 飞行物（"arrow" 箭 / "bolt" 弩矢 / "jav" 标枪）· range 射程（米）· ammo 每人几发 · arrow 一发的伤害 · arrowAp 破甲 · acc 准头
--     volley 能不能抛射（越过自己人头顶）· skirmish 游击（敌人近身就自己往后撤）· shootMove 边走边射（骑射）· pavise 正面挡箭的大盾
--   pikeWall 长枪阵（前几排一起够得着、正面顶住冲锋；侧后很脆、敌人贴身后不好使）
--   cost 招兵的价钱（金）· faction 只有哪一国有（没写 = 两国都有）· cat 分类 · models 模型（models/med/<名>.glb）· horse 骑的马
--   mounted 骑马 · general 主帅（死了全军士气大跌；每方一个，不用花钱）
D.CATS = {
  { key = "foot", zh = "步兵" }, { key = "pole", zh = "长兵" }, { key = "missile", zh = "射手" }, { key = "cav", zh = "骑兵" },
}
D.UNITS = {
  ---------------------------------------------------------------- 步兵
  maa = {
    zh = "披甲步兵", en = "Men-at-Arms", short = "剑", cat = "foot", cost = 560, models = { "maa_a", "maa_b" }, men = 32, hp = 12,
    atk = 12, def = 11, armor = 6, shield = 4, dmg = 9, ap = 0.25, charge = 9, antiCav = 0, reach = 1.6, cd = 1.6,
    morale = 65, walk = 1.3, run = 3.8, chargeSp = 5.2, space = 1.0, depth = 1.2, rows = 4, weapon = "sword", value = 1.6,
    desc = "锁甲、罩袍、剑和鸢盾：正面硬碰硬的主力",
  },
  axe = {
    zh = "长斧兵", en = "Axemen", short = "斧", cat = "foot", cost = 560, models = { "axe" }, men = 32, hp = 11,
    atk = 14, def = 7, armor = 5, shield = 0, dmg = 11, ap = 0.5, charge = 11, antiCav = 2, reach = 1.9, cd = 1.8,
    morale = 62, walk = 1.35, run = 4.0, chargeSp = 5.4, space = 1.1, depth = 1.3, rows = 4, weapon = "axe", value = 1.6,
    desc = "双手长斧劈得开锁甲；没有盾，怕箭",
  },
  gsword = {
    zh = "大剑士", en = "Greatswords", short = "锋", cat = "foot", cost = 820, models = { "gsword" }, men = 24, hp = 13,
    atk = 16, def = 10, armor = 7, shield = 0, dmg = 12, ap = 0.4, charge = 12, antiCav = 4, reach = 2.0, cd = 1.7,
    morale = 75, walk = 1.3, run = 3.9, chargeSp = 5.3, space = 1.15, depth = 1.3, rows = 3, weapon = "gsword", value = 2.2,
    desc = "老兵拿双手大剑：撕开敌阵的拳头，贵",
  },
  footknight = {
    zh = "徒步骑士", en = "Dismounted Knights", short = "锤", cat = "foot", faction = 1, cost = 950, models = { "footknight" }, men = 24, hp = 15,
    atk = 15, def = 14, armor = 10, shield = 4, dmg = 10, ap = 0.45, charge = 10, antiCav = 0, reach = 1.6, cd = 1.7,
    morale = 85, walk = 1.2, run = 3.4, chargeSp = 4.6, space = 1.05, depth = 1.25, rows = 3, weapon = "hammer", value = 2.6,
    desc = "下了马的骑士：全身板甲、战锤破甲，几乎打不穿（瓦伦专属）",
  },
  ---------------------------------------------------------------- 长兵
  levy = {
    zh = "民兵矛手", en = "Levy Spearmen", short = "矛", cat = "pole", cost = 280, models = { "levy_a", "levy_b" }, men = 40, hp = 9,
    atk = 7, def = 10, armor = 2, shield = 3, dmg = 6, ap = 0.1, charge = 4, antiCav = 12, reach = 2.3, cd = 1.9,
    morale = 45, walk = 1.3, run = 3.6, chargeSp = 4.8, space = 1.05, depth = 1.25, rows = 4, weapon = "spear", value = 1.0,
    desc = "便宜、人多，长矛顶住骑兵冲锋；士气不高",
  },
  pike = {
    zh = "长枪方阵", en = "Pike Square", short = "枪", cat = "pole", faction = 2, cost = 600, models = { "pike" }, men = 48, hp = 9,
    atk = 9, def = 12, armor = 3, shield = 0, dmg = 7, ap = 0.2, charge = 2, antiCav = 26, reach = 4.4, cd = 2.0,
    morale = 58, walk = 1.15, run = 3.2, chargeSp = 3.9, space = 0.95, depth = 1.1, rows = 6, weapon = "pike", value = 1.5, pikeWall = true,
    desc = "五米长枪、前四排一起刺：正面没人冲得进来，侧面背后一捅就散（邓马克专属）",
  },
  halberd = {
    zh = "戟兵", en = "Halberdiers", short = "戟", cat = "pole", faction = 2, cost = 640, models = { "halberd" }, men = 32, hp = 11,
    atk = 12, def = 9, armor = 6, shield = 0, dmg = 10, ap = 0.55, charge = 6, antiCav = 18, reach = 2.4, cd = 1.9,
    morale = 62, walk = 1.3, run = 3.6, chargeSp = 4.8, space = 1.1, depth = 1.3, rows = 4, weapon = "halberd", value = 1.7,
    desc = "又能钩骑兵、又能劈铁甲（邓马克专属）",
  },
  ---------------------------------------------------------------- 射手
  jav = {
    zh = "标枪兵", en = "Javelinmen", short = "标", cat = "missile", cost = 380, models = { "jav" }, men = 32, hp = 8,
    atk = 6, def = 6, armor = 1, shield = 2, dmg = 5, ap = 0.1, charge = 3, antiCav = 4, reach = 1.8, cd = 1.8,
    morale = 42, walk = 1.5, run = 4.4, chargeSp = 5.2, space = 1.4, depth = 1.5, rows = 2, weapon = "jav", value = 1.0,
    ranged = "jav", range = 42, ammo = 3, arrow = 15, arrowAp = 0.5, acc = 0.72, skirmish = true,
    desc = "近距离一轮标枪能扎穿盾牌；跑得快，敌人贴上来自己会撤",
  },
  hunter = {
    zh = "猎弓手", en = "Hunters", short = "猎", cat = "missile", cost = 300, models = { "hunter" }, men = 32, hp = 7,
    atk = 4, def = 3, armor = 1, shield = 0, dmg = 4, ap = 0, charge = 2, antiCav = 0, reach = 1.3, cd = 1.8,
    morale = 34, walk = 1.4, run = 4.0, chargeSp = 4.8, space = 1.5, depth = 1.6, rows = 2, weapon = "bow", value = 0.8,
    ranged = "arrow", range = 125, ammo = 20, arrow = 6, arrowAp = 0.05, acc = 0.5, volley = true,
    desc = "村里的猎户：便宜的弓手，射不穿铁甲",
  },
  archer = {
    zh = "长弓手", en = "Longbowmen", short = "弓", cat = "missile", faction = 1, cost = 520, models = { "archer_a", "archer_b" }, men = 32, hp = 8,
    atk = 5, def = 4, armor = 1, shield = 0, dmg = 4, ap = 0, charge = 2, antiCav = 0, reach = 1.3, cd = 1.8,
    morale = 40, walk = 1.3, run = 3.8, chargeSp = 4.8, space = 1.5, depth = 1.6, rows = 2, weapon = "bow", value = 1.2,
    ranged = "arrow", range = 160, ammo = 24, arrow = 9, arrowAp = 0.15, acc = 0.55, volley = true,
    desc = "射程最远、齐射压人；近战就是送（瓦伦专属）",
  },
  xbow = {
    zh = "弩手", en = "Crossbowmen", short = "弩", cat = "missile", cost = 480, models = { "xbow" }, men = 32, hp = 9,
    atk = 5, def = 5, armor = 3, shield = 0, dmg = 4, ap = 0.05, charge = 2, antiCav = 0, reach = 1.3, cd = 1.8,
    morale = 45, walk = 1.3, run = 3.6, chargeSp = 4.6, space = 1.4, depth = 1.6, rows = 2, weapon = "xbow", value = 1.3,
    ranged = "bolt", range = 135, ammo = 16, arrow = 13, arrowAp = 0.6, acc = 0.68,
    desc = "上弦慢，但一箭能钉穿锁甲；只能平射",
  },
  pavise = {
    zh = "大盾弩手", en = "Pavise Crossbowmen", short = "盾", cat = "missile", faction = 2, cost = 600, models = { "pavise" }, men = 32, hp = 10,
    atk = 6, def = 7, armor = 5, shield = 0, dmg = 5, ap = 0.1, charge = 2, antiCav = 0, reach = 1.3, cd = 1.8,
    morale = 52, walk = 1.2, run = 3.4, chargeSp = 4.4, space = 1.45, depth = 1.6, rows = 2, weapon = "xbow", value = 1.6,
    ranged = "bolt", range = 135, ammo = 16, arrow = 13, arrowAp = 0.6, acc = 0.68, pavise = 0.5,
    desc = "背着一人高的大盾：对射不怕，站稳了一半的箭钉在盾上（邓马克专属）",
  },
  ---------------------------------------------------------------- 骑兵
  sergeant = {
    zh = "侍从骑兵", en = "Mounted Sergeants", short = "侍", cat = "cav", cost = 600, models = { "sergeant" }, horse = "horse_light", men = 16, hp = 12, mounted = true,
    atk = 10, def = 7, armor = 4, shield = 3, dmg = 7, ap = 0.15, charge = 16, antiCav = 0, reach = 2.4, cd = 1.9,
    morale = 55, walk = 1.9, run = 5.6, chargeSp = 10.0, space = 2.2, depth = 4.0, rows = 2, weapon = "cspear", value = 1.9,
    desc = "轻骑兵：最快，追溃兵、抄弓手；正面别硬冲",
  },
  hbow = {
    zh = "骑射手", en = "Horse Archers", short = "射", cat = "cav", cost = 680, models = { "hbow" }, horse = "horse_light", men = 16, hp = 10, mounted = true,
    atk = 6, def = 5, armor = 3, shield = 0, dmg = 5, ap = 0.1, charge = 6, antiCav = 0, reach = 1.4, cd = 1.9,
    morale = 50, walk = 1.9, run = 5.8, chargeSp = 10.2, space = 2.4, depth = 4.0, rows = 2, weapon = "bow", value = 1.8,
    ranged = "arrow", range = 110, ammo = 20, arrow = 7, arrowAp = 0.1, acc = 0.45, skirmish = true, shootMove = true,
    desc = "边跑边射，谁追就往回跑；被骑兵咬住就完了",
  },
  knight = {
    zh = "骑士", en = "Mounted Knights", short = "骑", cat = "cav", cost = 900, models = { "knight" }, horse = "horse", men = 12, hp = 16, mounted = true,
    atk = 14, def = 9, armor = 8, shield = 4, dmg = 10, ap = 0.35, charge = 30, antiCav = 0, reach = 2.8, cd = 2.0,
    morale = 75, walk = 1.8, run = 5.0, chargeSp = 9.0, space = 2.4, depth = 4.2, rows = 2, weapon = "lance", value = 3.2,
    desc = "重骑兵：从侧翼、背后冲进去最致命；别正面撞矛墙",
  },
  hknight = {
    zh = "铁甲骑士", en = "Barded Knights", short = "铁", cat = "cav", faction = 1, cost = 1250, models = { "hknight" }, horse = "horse_heavy", men = 12, hp = 18, mounted = true,
    atk = 16, def = 11, armor = 11, shield = 4, dmg = 11, ap = 0.4, charge = 38, antiCav = 0, reach = 2.8, cd = 2.0,
    morale = 85, walk = 1.6, run = 4.6, chargeSp = 8.4, space = 2.5, depth = 4.4, rows = 2, weapon = "lance", value = 4.0,
    desc = "人马都披铁甲：冲锋撞穿一切，箭射不透；慢、贵（瓦伦专属）",
  },
  guard = {
    zh = "主帅卫队", en = "General's Guard", short = "帅", cat = "cav", cost = 0, models = { "lord", "knight" }, horse = "horse_heavy", men = 8, hp = 20, mounted = true, general = true,
    atk = 15, def = 12, armor = 9, shield = 4, dmg = 11, ap = 0.35, charge = 24, antiCav = 0, reach = 2.2, cd = 1.8,
    morale = 90, walk = 1.8, run = 5.0, chargeSp = 8.6, space = 2.4, depth = 4.2, rows = 2, weapon = "sword", value = 4.0,
    desc = "主帅和亲兵：在附近的兵士气更稳；主帅战死全军动摇",
  },
}
-- 显示 / 招兵的顺序
D.ORDER = { "maa", "axe", "gsword", "footknight", "levy", "pike", "halberd", "jav", "hunter", "archer", "xbow", "pavise", "sergeant", "hbow", "knight", "hknight", "guard" }

-- 兵器 → 动作（客户端挑；服务器按 attacks 里各动作的命中帧对齐出手）
--   carry 走路 / 站着没打仗时上半身的姿势 · ready 接敌后站着的整身架势 · readyUp 接敌后在走的上半身 · brace 蹲下顶骑兵 · rear 长枪阵后排（枪斜举）
--   attacks 近战出手 · shoot 射击（远程）
D.WEAPONS = {
  spear = { carry = "spear_idle", readyUp = "spear_ready", brace = "spear_brace", attacks = { "spear_thrust" } },
  sword = { ready = "idle_guard", attacks = { "atk_a", "atk_b", "atk_c", "atk_lunge" } },
  hammer = { ready = "idle_guard", attacks = { "atk_a", "atk_b", "atk_c" } },
  axe = { carry = "axe_carry", ready = "axe_ready", readyUp = "axe_readyup", attacks = { "axe_chop", "axe_swing" } },
  gsword = { carry = "gs_carry", ready = "gs_ready", readyUp = "gs_readyup", attacks = { "gs_swing_a", "gs_swing_b", "gs_thrust" } },
  halberd = { carry = "hal_carry", ready = "hal_ready", readyUp = "hal_readyup", attacks = { "hal_chop", "hal_thrust" } },
  pike = { carry = "pike_carry", idle = "pike_idle", ready = "pike_level", readyUp = "pike_levelup", rear = "pike_high", brace = "pike_brace", attacks = { "pike_thrust" } },
  jav = { carry = "spear_idle", readyUp = "spear_ready", attacks = { "spear_thrust" }, shoot = { "jav_throw" } },
  bow = { attacks = { "atk_a" }, shoot = { "bow_volley", "bow_direct" } },
  xbow = { carry = "xbow_carry", attacks = { "atk_a" }, shoot = { "xbow_shoot" } },
  lance = { attacks = { "atk_a", "atk_b" } },
  cspear = { attacks = { "spear_thrust" } },
}
-- 旧名字（服务器 Sim 按它读命中帧）
D.ATTACKS = {}
for k, w in pairs(D.WEAPONS) do D.ATTACKS[k] = w.attacks end

-- 飞行物：飞行时间 T = t0 + 距离 / 平均速度；hgt 弹道最高点（给客户端画）；mesh 客户端画的样子
D.MISSILES = {
  arrow = { zh = "箭", t0 = 0.9, v = 48, len = 0.8 },
  bolt = { zh = "弩矢", t0 = 0.25, v = 72, len = 0.38, flat = true },
  jav = { zh = "标枪", t0 = 0.45, v = 21, len = 1.7 },
}

-- 招兵编军
D.BUDGET = 8000           -- 每方的军费（金）
D.MAX_UNITS = 16          -- 每方最多几个兵团（主帅卫队另算）
-- 某一国没有的兵种，现成编制里换成这个
D.SUBST = { archer = "xbow", footknight = "maa", hknight = "knight", pike = "levy", halberd = "axe", pavise = "xbow" }
-- 现成编制（不含主帅卫队，开战时自动加上）
D.PRESETS = {
  { key = "balanced", zh = "均衡", list = { "knight", "knight", "maa", "maa", "axe", "levy", "levy", "halberd", "archer", "archer", "hunter", "sergeant" } },
  { key = "cavalry", zh = "重骑", list = { "hknight", "hknight", "knight", "sergeant", "hbow", "maa", "levy", "levy", "pike", "archer" } },
  { key = "missile", zh = "弓弩", list = { "archer", "archer", "archer", "xbow", "pavise", "jav", "jav", "levy", "levy", "maa", "sergeant", "hbow" } },
  { key = "wall", zh = "长枪阵", list = { "pike", "pike", "pike", "halberd", "halberd", "pavise", "pavise", "xbow", "gsword", "knight", "sergeant" } },
  { key = "shock", zh = "重步", list = { "footknight", "gsword", "gsword", "axe", "axe", "maa", "levy", "archer", "xbow", "knight", "sergeant" } },
}

-- 这一国能招的兵种（按显示顺序）
function D.roster(side)
  local out = {}
  for _, k in ipairs(D.ORDER) do
    local u = D.UNITS[k]
    if not u.general and (u.faction == nil or u.faction == side) then out[#out + 1] = k end
  end
  return out
end

-- 现成编制换成这一国的兵、按军费砍到买得起（从后往前砍）
function D.presetFor(side, idx, budget)
  local p = D.PRESETS[idx] or D.PRESETS[1]
  local list = {}
  for _, k in ipairs(p.list) do
    local u = D.UNITS[k]
    if u.faction and u.faction ~= side then k = D.SUBST[k] or "maa" end
    list[#list + 1] = k
  end
  budget = budget or D.BUDGET
  while #list > 0 and D.armyCost(list) > budget do table.remove(list) end
  return list
end

function D.armyCost(list)
  local c = 0
  for _, k in ipairs(list) do
    local u = D.UNITS[k]
    c = c + (u and u.cost or 0)
  end
  return c
end

-- 检查一支军队能不能用（兵种这一国有、不超军费、不超数量）：返回整理过的表（不行的去掉）
function D.validArmy(side, list, budget)
  local out = {}
  budget = budget or D.BUDGET
  local cost = 0
  if type(list) ~= "table" then return out end
  for i, k in ipairs(list) do
    if i > 40 then break end
    local u = type(k) == "string" and D.UNITS[k]
    if u and not u.general and (u.faction == nil or u.faction == side) and #out < D.MAX_UNITS and cost + u.cost <= budget then
      out[#out + 1] = k
      cost = cost + u.cost
    end
  end
  return out
end

-- 默认军队（旧代码、测试用）
D.ARMY = { "guard", "knight", "knight", "maa", "maa", "levy", "levy", "levy", "archer", "archer" }

-- 士气
D.MORALE = {
  waver = 28,          -- 低于这个：动摇（打得差）
  rout = 12,           -- 低于这个：溃逃
  lossK = 110,         -- 伤亡 1 人掉的士气 ≈ lossK / 满编人数
  flank = 3.0,         -- 侧面挨打每秒掉
  rear = 6.0,          -- 背后挨打每秒掉
  charged = 12,        -- 被冲锋撞上一次掉
  generalNear = 0.8,   -- 主帅 80 米内每秒回
  generalDead = 30,    -- 主帅战死全军一次掉
  allyRout = 6,        -- 附近友军溃逃一次掉
  rally = 25,          -- 溃逃中士气回到这个以上、附近没敌人：重整
}

-- 阵型
D.FORMATION = { minCols = 4, maxCols = 40 }


-- 快照编码（位置 3 个字符 = 18 位：0 … 262143 对应 −HALF … +HALF）
D.B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

-- 士兵状态（快照里一个字符）
D.ST = { idle = 0, move = 1, fight = 2, shoot = 3, dead = 4, rout = 5, down = 6 }

function D.rgb(t)
  return Color3.fromRGB(t[1], t[2], t[3])
end

-- 兵团实际人数
function D.menOf(key, sizeK)
  local u = D.UNITS[key]
  local n = math.floor(u.men * (sizeK or 1) + 0.5)
  if u.mounted then n = math.max(4, n) else n = math.max(8, n) end
  return n
end

return D
