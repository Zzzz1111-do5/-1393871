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

-- 兵种
--   men 满编人数 · hp 每人血量 · atk 近战攻击 · def 近战防御 · armor 护甲（减伤）· shield 盾（正面挡）· dmg 每下伤害 · ap 破甲（0～1）·
--   charge 冲锋加成 · antiCav 打骑兵加成 · reach 兵器够得着的距离（米）· cd 两次攻击间隔（秒）· morale 士气底子 ·
--   walk / run / chargeSp 速度（米 / 秒）· space 横向间距（米）· depth 纵向间距（米）· rows 默认几排 · weapon 兵器（动作按这个挑）
--   远程：range 射程（米）· ammo 箭数 · arrow 箭伤害 · arrowAp 箭破甲 · acc 准头
--   models：导入的模型（models/med/<名>.glb）；mounted 骑马（马 models/med/horse.glb）；general 主帅（死了全军士气大跌）
D.UNITS = {
  levy = {
    zh = "民兵矛手", en = "Levy Spearmen", short = "矛", models = { "levy_a", "levy_b" }, men = 40, hp = 9,
    atk = 7, def = 10, armor = 2, shield = 3, dmg = 6, ap = 0.1, charge = 4, antiCav = 12, reach = 2.3, cd = 1.9,
    morale = 45, walk = 1.3, run = 3.6, chargeSp = 4.8, space = 1.05, depth = 1.25, rows = 4, weapon = "spear", value = 1.0,
    desc = "便宜、人多，长矛顶住骑兵冲锋；士气不高",
  },
  maa = {
    zh = "披甲步兵", en = "Men-at-Arms", short = "剑", models = { "maa_a", "maa_b" }, men = 32, hp = 12,
    atk = 12, def = 11, armor = 6, shield = 4, dmg = 9, ap = 0.25, charge = 9, antiCav = 0, reach = 1.6, cd = 1.6,
    morale = 65, walk = 1.3, run = 3.8, chargeSp = 5.2, space = 1.0, depth = 1.2, rows = 4, weapon = "sword", value = 1.6,
    desc = "锁甲、罩袍、剑和鸢盾：正面硬碰硬的主力",
  },
  archer = {
    zh = "长弓手", en = "Longbowmen", short = "弓", models = { "archer_a", "archer_b" }, men = 32, hp = 8,
    atk = 5, def = 4, armor = 1, shield = 0, dmg = 4, ap = 0, charge = 2, antiCav = 0, reach = 1.3, cd = 1.8,
    morale = 40, walk = 1.3, run = 3.8, chargeSp = 4.8, space = 1.5, depth = 1.6, rows = 2, weapon = "bow", value = 1.2,
    range = 160, ammo = 24, arrow = 9, arrowAp = 0.15, acc = 0.55,
    desc = "射程远、齐射压人；近战就是送",
  },
  knight = {
    zh = "骑士", en = "Mounted Knights", short = "骑", models = { "knight" }, men = 12, hp = 16, mounted = true,
    atk = 14, def = 9, armor = 8, shield = 4, dmg = 10, ap = 0.35, charge = 30, antiCav = 0, reach = 2.8, cd = 2.0,
    morale = 75, walk = 1.8, run = 5.0, chargeSp = 9.0, space = 2.4, depth = 4.2, rows = 2, weapon = "lance", value = 3.2,
    desc = "重骑兵：从侧翼、背后冲进去最致命；别正面撞矛墙",
  },
  guard = {
    zh = "主帅卫队", en = "General's Guard", short = "帅", models = { "lord", "knight" }, men = 8, hp = 20, mounted = true, general = true,
    atk = 15, def = 12, armor = 9, shield = 4, dmg = 11, ap = 0.35, charge = 24, antiCav = 0, reach = 2.2, cd = 1.8,
    morale = 90, walk = 1.8, run = 5.0, chargeSp = 8.6, space = 2.4, depth = 4.2, rows = 2, weapon = "sword", value = 4.0,
    desc = "主帅和亲兵：在附近的兵士气更稳；主帅战死全军动摇",
  },
}
D.ORDER = { "guard", "knight", "maa", "levy", "archer" }

-- 一方的军队（开局编制，从左到右的部署顺序按 AI / 默认阵型排）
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

-- 动作选择（客户端按兵器挑动作；服务器只管什么时候出手、谁打谁、结果）
D.ATTACKS = {
  spear = { "spear_thrust" },
  sword = { "atk_a", "atk_b", "atk_c", "atk_lunge" },
  bow = { "atk_a" },
  lance = { "atk_a", "atk_b" },
}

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
