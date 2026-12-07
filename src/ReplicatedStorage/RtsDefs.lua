--!optimize 2
-- 建国（沙盘指挥）——单位、建筑、武器、弹头、装备体系、迷彩、电脑性格和难度（服务器、客户端共用）。设计见 docs/rts_design.md
--   射程、速度、血量是按玩法定的（不是真实数）；模型是游戏里已有的车、直升机、战机按 K 缩小。名字、阵营都是我们自己的
local D = {}

D.CELL = 8                 -- 网格一格多少格（studs）
D.N = 224                  -- 网格一边几格
D.MAP = D.CELL * D.N       -- 1792
D.HALF = D.MAP / 2
D.K = 0.25                 -- 车、飞机的模型：原来的真实尺寸（1 米 = 2.8 格）× K
D.INF_K = 0.25 * 1.5       -- 步兵放大一点看得清
D.TICK = 0.1               -- 服务器推演步长
D.START_CREDITS = 7000
D.BUILD_RANGE = 6          -- 新建筑离自己已有的建筑（不算围墙）最多几格
D.HQ_POP, D.HOUSE_POP, D.POP_MAX = 30, 15, 200
D.HQ_POWER = 20
D.HIGH_BONUS = 0.2         -- 站在高处打低处：射程 +20%
D.HIGH_DY = 8              -- 高出多少格算「高处」

---------------------------------------------------------------- 弹头 × 护甲（一眼看懂的克制）

-- 护甲：inf 步兵 · light 轻车 · heavy 重装甲 · heli 直升机 · jet 战机 · bldg 建筑
D.WH = {
  bullet  = { inf = 1.00, light = 0.35, heavy = 0.08, heli = 0.45, jet = 0.00, bldg = 0.12 },   -- 步枪、机枪
  ac      = { inf = 0.80, light = 0.85, heavy = 0.22, heli = 0.65, jet = 0.00, bldg = 0.30 },   -- 机关炮
  ap      = { inf = 0.30, light = 0.95, heavy = 1.00, heli = 0.00, jet = 0.00, bldg = 0.55 },   -- 坦克炮
  atgm    = { inf = 0.22, light = 1.00, heavy = 1.25, heli = 0.00, jet = 0.00, bldg = 0.55 },   -- 反坦克导弹、火箭筒
  he      = { inf = 1.10, light = 0.70, heavy = 0.40, heli = 0.00, jet = 0.00, bldg = 1.00 },   -- 榴弹
  cluster = { inf = 1.25, light = 0.80, heavy = 0.45, heli = 0.00, jet = 0.00, bldg = 0.60 },   -- 子母弹
  agm     = { inf = 0.45, light = 1.00, heavy = 1.15, heli = 0.00, jet = 0.00, bldg = 0.90 },   -- 机载对地导弹
  aa      = { inf = 0.00, light = 0.00, heavy = 0.00, heli = 1.00, jet = 1.00, bldg = 0.00 },   -- 防空导弹
  flak    = { inf = 0.00, light = 0.00, heavy = 0.00, heli = 1.00, jet = 0.80, bldg = 0.00 },   -- 高炮
}
function D.mult(wh, armor)
  local t = D.WH[wh]
  return (t and t[armor]) or 0
end

---------------------------------------------------------------- 武器

-- proj：客户端画什么（bullet 曳光 · ac 机关炮 · shell 炮弹 · rpg 火箭筒 · atgm 反坦克导弹 · sam 防空导弹 · flak 高炮 · rocket 火箭炮 · agm / aam 机载导弹）
-- air：能打天上的什么（"heli" 只打直升机、"both" 直升机和战机）；ground：能打地面
-- acc：打会动的目标的命中率（导弹 1）；salvo / sgap：一轮几发、隔多久；cluster：子母弹一发散成几颗、scatter 散多大
-- boomC / boomR：客户端的爆炸按哪一类、多大画（原来的爆炸特效，半径按真实尺寸，画的时候 × K）
D.W = {
  rifle   = { wh = "bullet", dmg = 11, range = 26, rof = 0.85, proj = "bullet", spd = 300, acc = 0.80, ground = true },
  coax    = { wh = "bullet", dmg = 6, range = 30, rof = 0.30, proj = "bullet", spd = 320, acc = 0.70, ground = true, infOnly = true },
  hmg     = { wh = "bullet", dmg = 9, range = 36, rof = 0.16, proj = "bullet", spd = 320, acc = 0.75, ground = true, air = "heli" },
  rpg     = { wh = "atgm", dmg = 62, range = 34, rof = 3.2, proj = "rpg", spd = 70, acc = 0.90, ground = true, boomC = "rkt", boomR = 6 },
  manpads = { wh = "aa", dmg = 75, range = 52, rof = 4.5, proj = "sam", spd = 110, acc = 1, air = "both", boomC = "msl", boomR = 6 },
  ac30    = { wh = "ac", dmg = 13, range = 36, rof = 0.32, proj = "ac", spd = 240, acc = 0.75, ground = true, air = "heli", boomC = "gun", boomR = 3 },
  gun125  = { wh = "ap", dmg = 88, range = 44, rof = 2.8, proj = "shell", spd = 280, acc = 0.85, ground = true, boomC = "shell", boomR = 9.6 },
  flak    = { wh = "flak", dmg = 16, range = 58, rof = 0.22, proj = "flak", spd = 320, acc = 0.80, air = "both", boomC = "gun", boomR = 4 },
  mlrs    = { wh = "cluster", dmg = 24, range = 180, minR = 40, rof = 11, salvo = 8, sgap = 0.18, proj = "rocket", spd = 75, arc = true, acc = 1,
              scatter = 16, splash = 9, cluster = 6, ground = true, boomC = "rkt", boomR = 8 },
  hatgm   = { wh = "atgm", dmg = 100, range = 48, rof = 3.2, proj = "atgm", spd = 90, acc = 1, ground = true, boomC = "msl", boomR = 8 },
  hgun    = { wh = "ac", dmg = 9, range = 32, rof = 0.25, proj = "ac", spd = 260, acc = 0.70, ground = true, air = "heli", boomC = "gun", boomR = 2.5 },
  jagm    = { wh = "agm", dmg = 170, range = 64, rof = 0.7, ammo = 2, proj = "agm", spd = 130, acc = 1, ground = true, boomC = "msl", boomR = 12 },
  jaam    = { wh = "aa", dmg = 150, range = 72, rof = 0.7, ammo = 2, proj = "aam", spd = 160, acc = 1, air = "both", boomC = "msl", boomR = 6 },
  tatgm   = { wh = "atgm", dmg = 84, range = 50, rof = 2.6, proj = "atgm", spd = 95, acc = 1, ground = true, boomC = "msl", boomR = 8 },
  sams    = { wh = "aa", dmg = 115, range = 84, rof = 2.4, salvo = 2, sgap = 0.35, proj = "sam", spd = 150, acc = 1, air = "both", boomC = "msl", boomR = 8 },
  -- 防御建筑（12-07 晚扩充）：加农炮塔、防空炮塔、火炮阵地
  tgun    = { wh = "ap", dmg = 96, range = 54, rof = 2.6, proj = "shell", spd = 300, acc = 0.88, ground = true, boomC = "shell", boomR = 9.6 },
  tflak   = { wh = "flak", dmg = 15, range = 62, rof = 0.17, proj = "flak", spd = 330, acc = 0.82, air = "both", boomC = "gun", boomR = 4 },
  how     = { wh = "he", dmg = 78, range = 210, minR = 50, rof = 6.5, proj = "shell", spd = 120, arc = true, acc = 1, scatter = 10, splash = 13,
              ground = true, boomC = "shell", boomR = 14 },
  -- 支援技能「战术导弹」（导弹发射井）：一发、炸一大片
  tbm     = { wh = "he", dmg = 900, range = 99999, rof = 0, salvo = 1, proj = "rocket", spd = 200, arc = true, acc = 1, scatter = 0, splash = 36,
              ground = true, boomC = "bomb", boomR = 60, big = true },
  -- 核电站被炸：殉爆
  meltdown = { wh = "he", dmg = 420, range = 0, rof = 0, proj = "shell", spd = 1, acc = 1, splash = 30, ground = true, boomC = "bomb", boomR = 50 },
  -- 支援技能「火箭炮齐射」：指挥中心呼叫，从地图边上打过来
  barrage = { wh = "cluster", dmg = 34, range = 99999, rof = 0, salvo = 16, sgap = 0.12, proj = "rocket", spd = 110, arc = true, acc = 1,
              scatter = 34, splash = 10, cluster = 8, ground = true, boomC = "rkt", boomR = 9 },
}
D.W_LIST = {}
D.W_IDX = {}
do
  local keys = {}
  for k in pairs(D.W) do keys[#keys + 1] = k end
  table.sort(keys)
  for i, k in ipairs(keys) do D.W_LIST[i] = k D.W_IDX[k] = i D.W[k].key = k end
end

---------------------------------------------------------------- 单位

-- cls：克制表上的一类（步兵 / 装甲 / 防空 / 直升机 / 战机 / 炮兵 / 车辆）；good / weak：选中面板上「克 / 怕」那两行
-- from：在哪造（barracks 兵营 · factory 车辆厂 · helipad 直升机坪 · airfield 机场）；req：还要有哪些建筑
-- model：veh:<槽> / air:<槽> 按装备体系换真模型；inf:<兵种> / harv / mcv 自己拼
-- turret：武器装在炮塔上（转得快慢 tturn 度 / 秒）；没有炮塔的要车头对着打
D.U = {
  rifle = { name = "步枪兵", cls = "步兵", armor = "inf", hp = 100, cost = 100, time = 5, pop = 1, speed = 5.6, turn = 720, sight = 52, radius = 0.9,
    weapons = { "rifle" }, from = "barracks", model = "inf:rifle", good = { "步兵" }, weak = { "装甲", "炮兵" } },
  at = { name = "反坦克兵", cls = "步兵", armor = "inf", hp = 90, cost = 250, time = 8, pop = 1, speed = 5.2, turn = 720, sight = 52, radius = 0.9,
    weapons = { "rpg" }, from = "barracks", model = "inf:at", good = { "装甲" }, weak = { "步兵" } },
  manpads = { name = "防空兵", cls = "步兵", armor = "inf", hp = 90, cost = 300, time = 9, pop = 1, speed = 5.2, turn = 720, sight = 60, radius = 0.9,
    weapons = { "manpads" }, from = "barracks", model = "inf:aa", good = { "直升机", "战机" }, weak = { "步兵", "装甲" } },
  engineer = { name = "工程兵", cls = "步兵", armor = "inf", hp = 80, cost = 400, time = 10, pop = 1, speed = 6.5, turn = 720, sight = 44, radius = 0.9,
    weapons = {}, from = "barracks", model = "inf:eng", engineer = true, tip = "占油井 · 修建筑" },
  harvester = { name = "采矿车", cls = "车辆", armor = "heavy", hp = 700, cost = 1200, time = 20, pop = 2, speed = 9, turn = 90, sight = 40, radius = 3.2,
    weapons = {}, from = "factory", model = "harv", harvester = true, tip = "采矿运回精炼厂" },
  mcv = { name = "建设车", cls = "车辆", armor = "heavy", hp = 1000, cost = 3000, time = 30, pop = 4, speed = 6, turn = 70, sight = 48, radius = 3.6,
    weapons = {}, from = "factory", req = { "tech" }, model = "mcv", deploys = "hq", tip = "展开成指挥中心" },
  ifv = { name = "步战车", cls = "装甲", armor = "light", hp = 300, cost = 600, time = 10, pop = 2, speed = 12, turn = 180, sight = 60, radius = 2.6,
    weapons = { "ac30" }, turret = true, tturn = 140, from = "factory", model = "veh:ifv", good = { "步兵", "直升机" }, weak = { "装甲" } },
  mbt = { name = "主战坦克", cls = "装甲", armor = "heavy", hp = 650, cost = 900, time = 14, pop = 3, speed = 8.5, turn = 110, sight = 56, radius = 3.0,
    weapons = { "gun125", "coax" }, turret = true, tturn = 90, from = "factory", model = "veh:mbt", good = { "装甲", "建筑" }, weak = { "直升机", "反坦克" } },
  spaa = { name = "防空车", cls = "防空", armor = "light", hp = 320, cost = 800, time = 12, pop = 2, speed = 10, turn = 150, sight = 70, radius = 2.8,
    weapons = { "flak" }, turret = true, tturn = 160, from = "factory", model = "veh:spaa", good = { "直升机", "战机" }, weak = { "装甲" } },
  mlrs = { name = "火箭炮", cls = "炮兵", armor = "light", hp = 260, cost = 1300, time = 18, pop = 3, speed = 7.5, turn = 100, sight = 50, radius = 3.0,
    weapons = { "mlrs" }, turret = true, tturn = 60, from = "factory", req = { "radar" }, model = "veh:mlrs", good = { "步兵", "建筑" }, weak = { "装甲", "直升机" } },
  heli = { name = "武装直升机", cls = "直升机", armor = "heli", hp = 420, cost = 1500, time = 20, pop = 3, speed = 18, turn = 180, sight = 64, radius = 4,
    weapons = { "hatgm", "hgun" }, from = "helipad", model = "air:heli", air = "heli", alt = 18, good = { "装甲" }, weak = { "防空", "战机" } },
  jet = { name = "战机", cls = "战机", armor = "jet", hp = 300, cost = 1800, time = 22, pop = 3, speed = 48, turn = 120, sight = 70, radius = 4,
    weapons = { "jagm", "jaam" }, from = "airfield", req = { "tech" }, model = "air:jet", air = "jet", alt = 42, good = { "直升机", "装甲" }, weak = { "防空" },
    tip = "出击一个目标，回机场挂弹" },
}
-- 每类在建造面板里的顺序
D.U_ORDER = {
  inf = { "rifle", "at", "manpads", "engineer" },
  veh = { "harvester", "ifv", "mbt", "spaa", "mlrs", "mcv" },
  air = { "heli", "jet" },
}

---------------------------------------------------------------- 建筑

-- 用户 12-07 晚「建筑画质和种类过于少 体系不够丰富」：扩成一整套建国的科技树——
--   经济（能源、资源、税收）· 城市（住房、医院、大学）· 军事（生产、维修、情报、科研、战略）· 防御（墙、炮塔、阵地），每一座都有实际作用。
-- w × d：占几格（宽 × 深，正面朝 +Z）；power：正的发电、负的耗电；pop：加多少人口上限
-- cat：进哪条生产队列（bld 建筑 / def 防御；同一条队列一次造一座）；tab：建造面板的哪一页
-- makes：造哪一类单位（inf / veh / air）；req：要先有哪些建筑；fn：这座建筑的作用（Econ.lua 按它算）
D.B = {
  -- 指挥
  hq = { name = "指挥中心", cat = "bld", tab = "mil", hp = 3000, cost = 3000, time = 0, power = D.HQ_POWER, pop = D.HQ_POP, w = 4, d = 4, sight = 80, noBuild = true,
    tip = "建造一切 · 火箭炮齐射" },
  -- 经济：能源
  power = { name = "发电厂", cat = "bld", tab = "eco", hp = 800, cost = 300, time = 8, power = 100, w = 2, d = 2, sight = 36, tip = "电力 +100" },
  solar = { name = "光伏电站", cat = "bld", tab = "eco", hp = 500, cost = 250, time = 7, power = 70, w = 2, d = 2, sight = 30, req = { "power" }, fn = "solar",
    tip = "白天电力 +70 · 夜里不发电" },
  nuclear = { name = "核电站", cat = "bld", tab = "eco", hp = 1600, cost = 2500, time = 26, power = 350, w = 3, d = 3, sight = 40, req = { "tech" }, fn = "nuclear",
    tip = "电力 +350 · 被炸会殉爆" },
  -- 经济：资源、税收
  refinery = { name = "精炼厂", cat = "bld", tab = "eco", hp = 1300, cost = 1500, time = 16, power = -25, w = 3, d = 3, sight = 40, req = { "power" },
    freeUnit = "harvester", tip = "送一辆采矿车" },
  oilplant = { name = "炼油厂", cat = "bld", tab = "eco", hp = 1100, cost = 1200, time = 16, power = -30, w = 3, d = 2, sight = 36, req = { "refinery" }, fn = "oil",
    tip = "油井收入 +50%（最多两座）" },
  market = { name = "商业区", cat = "bld", tab = "eco", hp = 900, cost = 1000, time = 14, power = -20, w = 3, d = 2, sight = 32, req = { "housing" }, fn = "tax",
    tip = "按人口收税（最多三座）", city = true },
  bank = { name = "银行", cat = "bld", tab = "eco", hp = 1000, cost = 2000, time = 20, power = -15, w = 2, d = 2, sight = 30, req = { "market" }, fn = "bank",
    tip = "存款生息：每分钟 +2%", city = true },
  -- 城市
  house = { name = "平房区", cat = "bld", tab = "city", hp = 350, cost = 150, time = 5, power = -2, pop = 8, w = 2, d = 2, sight = 28, req = { "power" },
    tip = "人口 +8", city = true },
  housing = { name = "公寓楼", cat = "bld", tab = "city", hp = 500, cost = 300, time = 8, power = -5, pop = D.HOUSE_POP, w = 2, d = 2, sight = 32, req = { "power" },
    tip = "人口 +" .. D.HOUSE_POP, city = true },
  tower = { name = "高层住宅", cat = "bld", tab = "city", hp = 900, cost = 900, time = 16, power = -15, pop = 35, w = 2, d = 2, sight = 40, req = { "market" },
    tip = "人口 +35", city = true },
  hospital = { name = "医院", cat = "bld", tab = "city", hp = 900, cost = 800, time = 14, power = -15, pop = 5, w = 3, d = 2, sight = 36, req = { "housing" }, fn = "heal",
    tip = "附近的步兵回血 · 人口 +5", city = true },
  university = { name = "大学", cat = "bld", tab = "city", hp = 1000, cost = 1200, time = 18, power = -20, pop = 5, w = 3, d = 3, sight = 36, req = { "lab" }, fn = "edu",
    tip = "研究快 30%（最多两座）", city = true },
  -- 军事：生产
  barracks = { name = "兵营", cat = "bld", tab = "mil", hp = 900, cost = 400, time = 10, power = -10, w = 3, d = 2, sight = 40, req = { "power" }, makes = "inf" },
  factory = { name = "车辆厂", cat = "bld", tab = "mil", hp = 1800, cost = 1500, time = 18, power = -30, w = 4, d = 3, sight = 44, req = { "refinery" }, makes = "veh" },
  depot = { name = "维修厂", cat = "bld", tab = "mil", hp = 1200, cost = 800, time = 12, power = -20, w = 3, d = 3, sight = 36, req = { "factory" }, fn = "repair",
    tip = "附近的车辆、直升机回血" },
  helipad = { name = "直升机坪", cat = "bld", tab = "mil", hp = 700, cost = 700, time = 10, power = -15, w = 2, d = 2, sight = 36, req = { "radar" }, makes = "air" },
  airfield = { name = "机场", cat = "bld", tab = "mil", hp = 1500, cost = 1500, time = 18, power = -35, w = 6, d = 3, sight = 44, req = { "tech" }, makes = "air", pads = 4 },
  -- 军事：情报、科研、战略
  radar = { name = "雷达站", cat = "bld", tab = "mil", hp = 1000, cost = 1000, time = 14, power = -40, w = 2, d = 2, sight = 90, req = { "factory" }, tip = "火箭炮 · 直升机坪" },
  lab = { name = "研究所", cat = "bld", tab = "mil", hp = 1100, cost = 1200, time = 16, power = -30, w = 3, d = 2, sight = 36, req = { "radar" }, tip = "研究升级" },
  tech = { name = "科研中心", cat = "bld", tab = "mil", hp = 1500, cost = 2000, time = 22, power = -60, w = 3, d = 3, sight = 40, req = { "lab" }, tip = "战机 · 核电站 · 战略武器" },
  uplink = { name = "卫星中心", cat = "bld", tab = "mil", hp = 1200, cost = 1500, time = 20, power = -50, w = 2, d = 2, sight = 60, req = { "tech" }, tip = "侦察卫星：全图看得见" },
  silo = { name = "导弹发射井", cat = "bld", tab = "mil", hp = 2000, cost = 4000, time = 40, power = -80, w = 3, d = 3, sight = 36, req = { "tech" }, tip = "战术导弹" },
  -- 防御
  wall = { name = "防爆墙", cat = "def", tab = "def", hp = 500, cost = 50, time = 2, power = 0, w = 1, d = 1, sight = 8, req = { "barracks" }, wall = true },
  cwall = { name = "混凝土墙", cat = "def", tab = "def", hp = 1500, cost = 100, time = 2, power = 0, w = 1, d = 1, sight = 8, req = { "factory" }, wall = true },
  mg = { name = "机枪堡", cat = "def", tab = "def", hp = 700, cost = 400, time = 8, power = 0, w = 1, d = 1, sight = 44, req = { "barracks" }, weapons = { "hmg" }, turret = true, tturn = 180,
    good = { "步兵", "直升机" } },
  gunt = { name = "加农炮塔", cat = "def", tab = "def", hp = 1200, cost = 900, time = 14, power = -25, w = 2, d = 2, sight = 60, req = { "factory" }, weapons = { "tgun" }, turret = true, tturn = 70,
    needPower = true, good = { "装甲", "建筑" } },
  atgm = { name = "导弹塔", cat = "def", tab = "def", hp = 850, cost = 700, time = 12, power = -20, w = 1, d = 1, sight = 56, req = { "barracks" }, weapons = { "tatgm" }, turret = true, tturn = 120,
    needPower = true, good = { "装甲" } },
  flakt = { name = "防空炮塔", cat = "def", tab = "def", hp = 800, cost = 600, time = 10, power = -15, w = 1, d = 1, sight = 64, req = { "barracks" }, weapons = { "tflak" }, turret = true, tturn = 200,
    needPower = true, good = { "直升机", "战机" } },
  sam = { name = "防空导弹阵地", cat = "def", tab = "def", hp = 700, cost = 900, time = 12, power = -25, w = 2, d = 2, sight = 90, req = { "radar" }, weapons = { "sams" }, turret = true, tturn = 140,
    needPower = true, good = { "直升机", "战机" } },
  howitzer = { name = "火炮阵地", cat = "def", tab = "def", hp = 1100, cost = 1500, time = 18, power = -35, w = 2, d = 2, sight = 50, req = { "radar" }, weapons = { "how" }, turret = true, tturn = 40,
    needPower = true, good = { "步兵", "建筑" } },
  -- 中立：油井（工程兵占了每秒进账）、城镇的楼（挡路）
  oil = { name = "油井", cat = "neutral", hp = 900, cost = 0, time = 0, power = 0, w = 2, d = 2, sight = 24, oil = true, noBuild = true, tip = "工程兵占领 · 每秒进账" },
  civ = { name = "民房", cat = "neutral", hp = 1200, cost = 0, time = 0, power = 0, w = 2, d = 2, sight = 0, noBuild = true, civ = true },
}
-- 建造面板每一页的顺序
D.B_ORDER = {
  eco = { "power", "solar", "refinery", "oilplant", "market", "bank", "nuclear" },
  city = { "house", "housing", "tower", "hospital", "university" },
  mil = { "barracks", "factory", "depot", "radar", "helipad", "lab", "tech", "airfield", "uplink", "silo" },
  def = { "wall", "cwall", "mg", "atgm", "flakt", "gunt", "sam", "howitzer" },
}
D.OIL_INCOME = 6            -- 每座油井每秒
D.HARV_CAP = 600            -- 采矿车一车
D.HARV_SCOOP, D.HARV_SCOOP_T = 60, 0.8   -- 一铲多少、多久
D.HARV_UNLOAD_T = 2.5
D.ORE_CELL = 400            -- 一格矿多少（富矿 × 1.6）
D.ORE_REGROW = 0.6          -- 每格每秒长回来多少（到满为止）
D.REPAIR_RATE = 0.025       -- 修建筑：每秒回满血的几分之几
D.REPAIR_COST = 0.3         -- 修一点血花原价的几成（按比例）
D.SELL_BACK = 0.5
D.TAX = 0.05                -- 商业区：每个人口每秒收多少（× 商业区座数，最多三座）
D.BANK_RATE = 0.02 / 60     -- 银行：每秒存款的几分之几（每分钟 2%），一秒最多 25
D.HEAL_INF, D.HEAL_R = 3, 110   -- 医院：附近（格）的步兵每秒回多少血
D.FIX_VEH, D.FIX_R = 0.03, 30   -- 维修厂：附近的车、直升机每秒回满血的几分之几（花原价的两成五按比例）
D.DAY = { 6, 18.5 }         -- 白天（光伏发电、视野）几点到几点；一局每分钟走 0.6 个钟头（Client/Rts/Look.lua 同）
D.CLOCK_RATE = 0.6 / 60
D.NIGHT_SIGHT = 0.75        -- 夜里视野 × 0.75（研究「夜视装备」以后不减）
-- 支援技能：哪座建筑给、第一次多久以后能用、冷却
D.SUPPORT = {
  barrage = { name = "火箭炮齐射", from = "hq", first = 150, cd = 180, weapon = "barrage", tip = "子母弹覆盖一片" },
  satellite = { name = "侦察卫星", from = "uplink", first = 60, cd = 240, dur = 18, tip = "全图看得见 18 秒" },
  missile = { name = "战术导弹", from = "silo", first = 240, cd = 360, weapon = "tbm", tip = "一发炸平一片" },
}
D.SUPPORT_ORDER = { "barrage", "satellite", "missile" }

---------------------------------------------------------------- 研究（研究所里一项一项研究，研究完对全国生效）

-- icon：建造卡上的 3D 小图用哪个单位 / 建筑；eff：作用（Sim / Combat / Econ / Unit 按它算）
D.R = {
  armor = { name = "复合装甲", cost = 1500, time = 40, req = { "lab" }, icon = "mbt", tip = "车辆血 +25%" },
  sabot = { name = "贫铀穿甲弹", cost = 1200, time = 35, req = { "lab" }, icon = "mbt", tip = "坦克炮、加农炮伤害 +20%" },
  tandem = { name = "串联破甲", cost = 1200, time = 35, req = { "lab" }, icon = "at", tip = "反坦克导弹、火箭筒伤害 +20%" },
  plates = { name = "防弹插板", cost = 800, time = 25, req = { "lab" }, icon = "rifle", tip = "步兵血 +25%" },
  aesa = { name = "相控阵雷达", cost = 1400, time = 40, req = { "lab", "radar" }, icon = "spaa", tip = "防空射程 +20%" },
  mining = { name = "高效采掘", cost = 1000, time = 30, req = { "lab" }, icon = "harvester", tip = "采矿 +25%" },
  nvg = { name = "夜视装备", cost = 900, time = 30, req = { "lab" }, icon = "rifle", tip = "夜里视野不缩小" },
  turbine = { name = "燃气轮机", cost = 1000, time = 30, req = { "lab", "factory" }, icon = "ifv", tip = "车辆快 15%" },
  dpicm = { name = "增程子母弹", cost = 1600, time = 45, req = { "lab", "tech" }, icon = "mlrs", tip = "火箭炮、火炮伤害 +20%、射程 +15%" },
  datalink = { name = "数据链", cost = 1800, time = 45, req = { "lab", "tech" }, icon = "heli", tip = "直升机、战机伤害 +20%" },
}
D.R_ORDER = { "plates", "armor", "sabot", "tandem", "turbine", "mining", "nvg", "aesa", "dpicm", "datalink" }

-- 建造面板的页签
D.TABS = {
  { id = "eco", name = "经济" }, { id = "city", name = "城市" }, { id = "mil", name = "军事" }, { id = "def", name = "防御" }, { id = "res", name = "研究" },
  { id = "inf", name = "步兵" }, { id = "veh", name = "车辆" }, { id = "air", name = "空中" },
}

-- 打包用的编号（快照里一个字节）
D.U_LIST, D.U_IDX, D.B_LIST, D.B_IDX = {}, {}, {}, {}
do
  local ks = {}
  for k in pairs(D.U) do ks[#ks + 1] = k end
  table.sort(ks)
  for i, k in ipairs(ks) do D.U_LIST[i] = k D.U_IDX[k] = i D.U[k].key = k end
  ks = {}
  for k in pairs(D.B) do ks[#ks + 1] = k end
  table.sort(ks)
  for i, k in ipairs(ks) do D.B_LIST[i] = k D.B_IDX[k] = i D.B[k].key = k end
  for k, r in pairs(D.R) do r.key = k end
end
-- 每个单位的最大射程、最大打空射程（选目标、电脑编队用）
for _, u in pairs(D.U) do
  local rg, ra = 0, 0
  for _, wk in ipairs(u.weapons) do
    local w = D.W[wk]
    if w.ground then rg = math.max(rg, w.range) end
    if w.air then ra = math.max(ra, w.range) end
  end
  u.rangeG, u.rangeA = rg, ra
end
for _, b in pairs(D.B) do
  local rg, ra = 0, 0
  for _, wk in ipairs(b.weapons or {}) do
    local w = D.W[wk]
    if w.ground then rg = math.max(rg, w.range) end
    if w.air then ra = math.max(ra, w.range) end
  end
  b.rangeG, b.rangeA = rg, ra
end

-- 造这个要哪些建筑（单位：from + req；建筑、研究：req）
function D.needs(key)
  local u = D.U[key]
  if u then
    local out = { u.from }
    for _, r in ipairs(u.req or {}) do out[#out + 1] = r end
    return out
  end
  local b = D.B[key] or D.R[key]
  return (b and b.req) or {}
end
function D.catOf(key)
  local u = D.U[key]
  if u then
    if u.from == "barracks" then return "inf" elseif u.from == "factory" then return "veh" else return "air" end
  end
  if D.R[key] then return "res" end
  local b = D.B[key]
  return b and b.cat
end
-- 建造面板哪一页
function D.tabOf(key)
  local c = D.catOf(key)
  if c == "inf" or c == "veh" or c == "air" or c == "res" then return c end
  local b = D.B[key]
  return b and b.tab
end
-- 白天吗（钟点）
function D.isDay(h) return h >= D.DAY[1] and h < D.DAY[2] end

---------------------------------------------------------------- 阵营

-- 用户 12-07「然后就分成两个阵营吧 北约和华约」→「中俄一伙 其他国家一伙就行」→「不要分国家了 就把北约跟华约的混在一起就行」：
--   就两个阵营——北约、华约（华约这边是中俄的装备）。玩家建国时选阵营（照样给自己的国家起名）；同阵营是盟友，另一个阵营是敌人。
--   各自的装备混编：同一种兵有两三种车型轮着出（按单位编号挑，所有客户端看到的一样），数值都一样（公平）。
--   models：veh / air 槽有哪几型真模型（游戏里原有的，等比缩小）；phl03 / grad 两型火箭炮游戏里没有，自己拼
--   sub：建造卡上名字下面那一行小字（型号）
D.CAMPS = {
  west = { id = "west", name = "北约", code = "NATO", camo = 1, bld = "west",
    models = { mbt = { "m1a2", "leo2a6" }, ifv = { "m2a3", "marder1a3" }, spaa = { "gepard1a2", "mshorad" }, mlrs = { "m270" },
      heli = { "ah64d", "tiger" }, jet = { "f16", "f35" } },
    sub = { mbt = "M1A2 · 豹 2A6", ifv = "M2A3 · 黄鼠狼", spaa = "猎豹 · M-SHORAD", mlrs = "M270", heli = "AH-64D · 虎", jet = "F-16C · F-35A",
      harvester = "重型矿车", mcv = "建设车", rifle = "M4 · G36", at = "标枪", manpads = "毒刺", engineer = "工兵" },
    -- 三代装备（首都科技树解锁：一代 → 二代 → 三代）
    gens = {
      { mbt = { "m60a3", "leo1a5" }, ifv = { "m2a0", "marder1a3" }, spaa = { "m42", "m163" }, heli = { "ah1s", "ah1w" }, jet = { "a10c", "f14" } },
      { mbt = { "m1a1", "leo2a4" }, ifv = { "m2a2", "marder1a3" }, spaa = { "gepard1a1", "gepard1a2" }, heli = { "ah64a", "tiger" }, jet = { "f16", "f15" } },
      { mbt = { "m1a2sep3", "leo2a7v" }, ifv = { "m2a3", "marder1a3" }, spaa = { "mshorad", "adats" }, heli = { "ah64d", "ah1z" }, jet = { "f35", "f22" } },
    },
    genSub = {
      { mbt = "M60A3 · 豹 1A5", ifv = "M2 · 黄鼠狼", spaa = "M42 · M163", heli = "AH-1S · AH-1W", jet = "A-10C · F-14A" },
      { mbt = "M1A1 · 豹 2A4", ifv = "M2A2 · 黄鼠狼", spaa = "猎豹 1A1 · 1A2", heli = "AH-64A · 虎", jet = "F-16C · F-15C" },
      { mbt = "M1A2 SEPv3 · 豹 2A7V", ifv = "M2A3 · 黄鼠狼", spaa = "M-SHORAD · ADATS", heli = "AH-64D · AH-1Z", jet = "F-35A · F-22" },
    } },
  east = { id = "east", name = "华约", code = "WP", camo = 3, bld = "east",
    models = { mbt = { "t90m", "ztz99a" }, ifv = { "bmp2", "zbd04g" }, spaa = { "pantsir", "pgz07" }, mlrs = { "grad", "phl03" },
      heli = { "mi28", "z10" }, jet = { "su35", "j10" } },
    sub = { mbt = "T-90M · 99A", ifv = "BMP-2 · 04 式", spaa = "铠甲 · 07 式", mlrs = "BM-21 · 03 式", heli = "米-28 · 直-10", jet = "苏-35 · 歼-10C",
      harvester = "重型矿车", mcv = "建设车", rifle = "AK-12 · 95 式", at = "短号 · 红箭", manpads = "针 · 前卫", engineer = "工兵" },
    gens = {
      { mbt = { "t64b", "type69" }, ifv = { "bmp1", "type86" }, spaa = { "strela1", "pgz95" }, heli = { "mi24", "z9w" }, jet = { "su25", "j8" } },
      { mbt = { "t80u", "ztz96a" }, ifv = { "bmp2", "zbl08g" }, spaa = { "pgz07", "ld2000" }, heli = { "mi28", "z10" }, jet = { "mig29", "j10" } },
      { mbt = { "t90m", "ztz99a" }, ifv = { "bmp2m", "zbd04g" }, spaa = { "pantsir", "hq17" }, heli = { "ka52", "z10w" }, jet = { "su57", "j20" } },
    },
    genSub = {
      { mbt = "T-64B · 69 式", ifv = "BMP-1 · 86 式", spaa = "箭-1 · 95 式", heli = "米-24 · 直-9W", jet = "苏-25 · 歼-8II" },
      { mbt = "T-80U · 96A", ifv = "BMP-2 · 08 式", spaa = "07 式 · 陆盾 2000", heli = "米-28 · 直-10", jet = "米格-29 · 歼-10C" },
      { mbt = "T-90M · 99A", ifv = "BMP-2M · 04 式", spaa = "铠甲 · 红旗-17", heli = "卡-52 · 直-10W", jet = "苏-57 · 歼-20" },
    } },
}
-- 代际的数值（首都科技树：一代 / 二代 / 三代）：血 × 、伤害 ×（坦克、步战车、防空车、武装直升机、战机这五槽）
D.GEN_HP = { 0.88, 1.0, 1.12 }
D.GEN_DMG = { 0.92, 1.0, 1.08 }
-- 单位在哪一槽（"veh:mbt" → "mbt"；不分代的返回 nil）
function D.slotOf(key)
  local u = D.U[key]
  local slot = u and string.match(u.model or "", "^%a+:(%a+)$")
  if slot == "mbt" or slot == "ifv" or slot == "spaa" or slot == "heli" or slot == "jet" then return slot end
  return nil
end
D.CAMP_ORDER = { "west", "east" }
function D.otherCamp(camp) return (camp == "east") and "west" or "east" end
-- 单位用哪个模型：返回 模型键、来源（veh / air 用游戏里原有的车、飞机；own 自己拼）。uid：单位编号（同一种兵轮着用几型）
-- gen：这一国各槽是第几代（{ mbt = 2, … }，首都科技树给的；nil = 不分代的老写法，用 models）
function D.modelOf(key, camp, uid, gen)
  local u = D.U[key]
  local c = D.CAMPS[camp] or D.CAMPS.west
  local m = u and u.model or ""
  local kind, slot = string.match(m, "^(%a+):(%a+)$")
  if kind == "veh" or kind == "air" then
    local list = c.models[slot]
    local g = gen and gen[slot]
    if g and c.gens and c.gens[g] and c.gens[g][slot] then list = c.gens[g][slot] end
    local id = list[((uid or 0) % #list) + 1]
    if id == "phl03" or id == "grad" then return id, "own" end
    return id, kind
  end
  return m, "own"
end
function D.subOf(key, camp, gen)
  local c = D.CAMPS[camp]
  if not c then return nil end
  local slot = D.slotOf(key)
  local g = slot and gen and gen[slot]
  if g and c.genSub and c.genSub[g] and c.genSub[g][slot] then return c.genSub[g][slot] end
  return c.sub[key]
end

-- 迷彩：VehModels.build 的 paint（{ base, dark, light } 各是 RGB 三元组）
D.CAMO = {
  { id = "wood", name = "林地", base = { 86, 100, 68 }, dark = { 60, 70, 48 }, light = { 118, 126, 90 } },
  { id = "desert", name = "荒漠", base = { 176, 158, 116 }, dark = { 128, 114, 84 }, light = { 198, 184, 146 } },
  { id = "steppe", name = "草原", base = { 122, 120, 86 }, dark = { 86, 84, 60 }, light = { 152, 148, 110 } },
  { id = "urban", name = "城市", base = { 112, 114, 114 }, dark = { 74, 76, 78 }, light = { 148, 150, 150 } },
  { id = "snow", name = "雪地", base = { 196, 198, 196 }, dark = { 128, 132, 134 }, light = { 222, 224, 222 } },
  { id = "rust", name = "铁锈", base = { 128, 94, 72 }, dark = { 88, 64, 50 }, light = { 160, 124, 96 } },
}
-- 国色（国旗、建筑上的色带）：压暗的、不用蓝
D.NATION_COLORS = {
  { 168, 58, 48 }, { 196, 160, 72 }, { 78, 120, 82 }, { 210, 210, 204 }, { 120, 64, 96 }, { 52, 52, 54 }, { 182, 104, 52 }, { 92, 128, 124 },
}
-- 电脑的国名
D.AI_NAMES = { "赤原联邦", "北岭共和国", "铁湾自治领", "长河公国", "灰石联合体", "南岬共和国", "白沙王国", "黑松联邦" }

---------------------------------------------------------------- 电脑：性格 × 难度

D.PERSONA = {
  rush = { name = "猛攻型" },
  tech = { name = "科技型" },
  raid = { name = "偷袭型" },
}
D.PERSONA_ORDER = { "rush", "tech", "raid" }
-- build：造东西快慢；income：收入倍数；think：几秒想一次；micro：集火、残血撤；wave：第一波多少兵力（人口）的倍数
-- gen：电脑用第几代装备（简单、普通一代，困难二代，残酷三代：首都研究了新一代，打简单 / 普通就占装备的便宜，想多拿奖励就打更难的）
D.LEVEL = {
  easy = { name = "简单", build = 0.7, income = 0.8, think = 2.5, micro = false, wave = 0.7, gen = 1 },
  normal = { name = "普通", build = 1.0, income = 1.0, think = 1.4, micro = false, wave = 1.0, gen = 1 },
  hard = { name = "困难", build = 1.2, income = 1.2, think = 0.8, micro = true, wave = 1.2, gen = 2 },
  brutal = { name = "残酷", build = 1.45, income = 1.5, think = 0.5, micro = true, wave = 1.5, gen = 3 },
}
D.LEVEL_ORDER = { "easy", "normal", "hard", "brutal" }

-- 开局给的东西（建设车 + 一小队人：前两分钟就有事干）
D.START_UNITS = { "mcv", "rifle", "rifle", "rifle", "engineer", "ifv" }

---------------------------------------------------------------- 网格坐标

function D.cellCenter(i, j) return -D.HALF + (i + 0.5) * D.CELL, -D.HALF + (j + 0.5) * D.CELL end
function D.toCell(x, z)
  local i = math.floor((x + D.HALF) / D.CELL)
  local j = math.floor((z + D.HALF) / D.CELL)
  return i, j
end
function D.inMap(i, j) return i >= 0 and j >= 0 and i < D.N and j < D.N end
-- 建筑左上角那一格（i0, j0）→ 中心的世界坐标
function D.bldCenter(key, i0, j0)
  local b = D.B[key]
  return -D.HALF + (i0 + b.w / 2) * D.CELL, -D.HALF + (j0 + b.d / 2) * D.CELL
end

return D
