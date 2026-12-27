--!optimize 2
-- 建国——首都（第②步，用户的设计方向「长线（存档）首都一直保存；住宅提供人口，工厂、电厂撑经济，离线有少量产出；科技树解锁新装备……
--   赢了带回资金和科技点给首都」）。服务器（Main/Rts/Capital.lua）和客户端（Client/Rts/Capital.lua）共用这一份：
--   首都的地块和道路、能盖什么、几级、产出怎么算、科技树、出征加成、打完带回多少。数都在这里调。
--   坐标：首都是一块 36 × 36 格的地（一格 8 格宽），中心在 (OX, GY, OZ)；格 (i, j) 从西北角数，i 往东、j 往南（+Z）
local CD = {}

CD.VERSION = 1
CD.STORE = "RtsCapital_v1"     -- DataStore 的名字（键 = "u" .. UserId）
CD.N, CD.CELL = 36, 8
CD.OX, CD.GY, CD.OZ = 0, 24, 5000   -- 首都在世界里的位置：离沙盘（原点、1792 格见方）很远，两边的东西互不挡
CD.HALF = CD.N * CD.CELL / 2
CD.START_FUNDS, CD.START_TP = 3000, 3
CD.OFFLINE_RATE = 0.1          -- 离线产出：在线时的一成
CD.OFFLINE_CAP = 8 * 3600      -- 最多算八个钟头
CD.MAX_BLDS = 180
CD.LV_MAX = 5
CD.LVK = { 1, 1.7, 2.5, 3.4, 4.4 }   -- 产出（人口、收入、电、科技点）× 几
CD.JK = { 1, 1.4, 1.8, 2.2, 2.6 }    -- 岗位、耗电 × 几
CD.UPK = { 1.2, 2.2, 3.6, 5.5 }      -- 从 lv 升到 lv + 1 花原价的几倍
CD.REFUND = 0.4                      -- 拆掉退回花过的四成

---------------------------------------------------------------- 地块

-- 道路：东西、南北两条大道（各两格宽）穿过中心广场；内环路（一格宽）围着一环城区
CD.AVE = { 17, 18 }
CD.RING = { 6, 29 }
CD.PLAZA = { 14, 21 }          -- 中心广场（8 × 8），国家大厦在正中 4 × 4
CD.PALACE_IJ = { 16, 16 }
function CD.isAve(v) return v == 17 or v == 18 end
-- 这一格是不是路 / 广场（不能盖）
function CD.roadAt(i, j)
  if i >= CD.PLAZA[1] and i <= CD.PLAZA[2] and j >= CD.PLAZA[1] and j <= CD.PLAZA[2] then return true end
  if CD.isAve(i) or CD.isAve(j) then return true end
  local inRing = i >= CD.RING[1] and i <= CD.RING[2] and j >= CD.RING[1] and j <= CD.RING[2]
  if inRing and (i == CD.RING[1] or i == CD.RING[2] or j == CD.RING[1] or j == CD.RING[2]) then return true end
  return false
end
-- 城区：1 = 内环以里（一开始就能盖）；2 = 内环外面一圈（研究「城区扩建」以后能盖）
function CD.zoneOf(i, j)
  if i > CD.RING[1] and i < CD.RING[2] and j > CD.RING[1] and j < CD.RING[2] then return 1 end
  return 2
end
function CD.inPlot(i, j) return i >= 0 and j >= 0 and i < CD.N and j < CD.N end
-- 格的中心（世界坐标）
function CD.cellCenter(i, j)
  return CD.OX - CD.HALF + (i + 0.5) * CD.CELL, CD.OZ - CD.HALF + (j + 0.5) * CD.CELL
end
-- 一座占 w × d 格、左上角在 (i, j) 的建筑的中心
function CD.bldCenter(i, j, w, d)
  return CD.OX - CD.HALF + (i + w / 2) * CD.CELL, CD.OZ - CD.HALF + (j + d / 2) * CD.CELL
end
function CD.toCell(x, z)
  return math.floor((x - (CD.OX - CD.HALF)) / CD.CELL), math.floor((z - (CD.OZ - CD.HALF)) / CD.CELL)
end

---------------------------------------------------------------- 建筑

-- art：用 Client/Rts/BldArt.lua 的哪个模型（"civ:<种类>" = 城里民房那种）；cat：建造面板哪一页
-- pop 人口 · jobs 岗位 · power 发电（正）/ 耗电（负）· income 每分钟收入 · tax 每个人口每分钟的税 · tp 每小时科技点
-- popK 人口上限加成 · interest / cap 银行每小时利息（国库的几分之几、最多多少）· perk 出征加成（inf 开局多步枪兵、credits 开局多资金）
-- req：要先研究的科技
CD.B = {
  palace = { name = "国家大厦", art = "palace", w = 4, d = 4, fixed = true, cost = 5000, jobs = 40, power = 60, income = 40,
    tip = "首都的中心 · 别的建筑最高升到它的等级" },
  house = { name = "平房区", art = "house", cat = "home", w = 2, d = 2, cost = 400, pop = 60, power = -2 },
  housing = { name = "公寓楼", art = "housing", cat = "home", w = 2, d = 2, cost = 1200, pop = 160, power = -5 },
  tower = { name = "高层住宅", art = "tower", cat = "home", w = 2, d = 2, cost = 4000, pop = 420, power = -12, req = { "urban" } },
  workshop = { name = "轻工业区", art = "civ:warehouse", cat = "ind", w = 3, d = 3, cost = 900, jobs = 50, power = -8, income = 24 },
  factory = { name = "重工业厂", art = "factory", cat = "ind", w = 4, d = 3, cost = 2600, jobs = 120, power = -22, income = 70 },
  techpark = { name = "科技园", art = "tech", cat = "ind", w = 3, d = 3, cost = 7000, jobs = 100, power = -30, income = 150, req = { "automation" } },
  market = { name = "商业区", art = "market", cat = "com", w = 3, d = 2, cost = 1800, jobs = 60, power = -6, tax = 0.025 },
  bank = { name = "银行", art = "bank", cat = "com", w = 2, d = 2, cost = 6000, jobs = 30, power = -4, interest = 0.006, cap = 300, req = { "finance" } },
  power = { name = "发电厂", art = "power", cat = "pow", w = 2, d = 2, cost = 1000, jobs = 30, power = 100 },
  solar = { name = "光伏电站", art = "solar", cat = "pow", w = 2, d = 2, cost = 1500, jobs = 6, power = 55 },
  nuclear = { name = "核电站", art = "nuclear", cat = "pow", w = 3, d = 3, cost = 12000, jobs = 80, power = 420, req = { "nuclear" } },
  hospital = { name = "医院", art = "hospital", cat = "pub", w = 3, d = 2, cost = 3000, jobs = 60, power = -10, popK = 0.08 },
  university = { name = "大学", art = "university", cat = "pub", w = 3, d = 3, cost = 5000, jobs = 80, power = -12, tp = 0.6 },
  lab = { name = "研究所", art = "lab", cat = "pub", w = 3, d = 2, cost = 3500, jobs = 40, power = -15, tp = 0.4 },
  park = { name = "公园", art = "park", cat = "pub", w = 2, d = 2, cost = 300, popK = 0.03 },
  barracks = { name = "军营", art = "barracks", cat = "mil", w = 3, d = 2, cost = 1500, jobs = 20, power = -5, perk = "inf" },
  depot = { name = "兵工厂", art = "depot", cat = "mil", w = 3, d = 3, cost = 3000, jobs = 60, power = -15, perk = "credits" },
}
CD.CATS = {
  { id = "home", name = "住宅" }, { id = "ind", name = "工业" }, { id = "com", name = "商业" },
  { id = "pow", name = "能源" }, { id = "pub", name = "公共" }, { id = "mil", name = "军事" },
}
CD.B_ORDER = {
  home = { "house", "housing", "tower" },
  ind = { "workshop", "factory", "techpark" },
  com = { "market", "bank" },
  pow = { "power", "solar", "nuclear" },
  pub = { "park", "hospital", "lab", "university" },
  mil = { "barracks", "depot" },
}
-- 新建的国家：国家大厦 + 两片平房、一座发电厂、一片轻工业区（贴着广场）
CD.STARTER = {
  { k = "house", i = 14, j = 11 }, { k = "house", i = 11, j = 14 }, { k = "power", i = 22, j = 11 }, { k = "workshop", i = 22, j = 14 },
}

-- 一座建筑这一级的一行字（建造卡、选中面板）
function CD.effectText(key, lv)
  local d = CD.B[key]
  if not d then return "" end
  lv = lv or 1
  local k, kj = CD.LVK[lv], CD.JK[lv]
  local out = {}
  local function add(s) out[#out + 1] = s end
  if d.pop then add(string.format("人口 +%d", math.floor(d.pop * k))) end
  if d.income then add(string.format("收入 +%d / 分", math.floor(d.income * k))) end
  if d.tax then add(string.format("每人税 %.3f / 分", d.tax * k)) end
  if d.tp then add(string.format("科技点 +%.1f / 时", d.tp * k)) end
  if d.power and d.power > 0 then add(string.format("电力 +%d", math.floor(d.power * k))) end
  if d.popK then add(string.format("人口上限 +%d%%", math.floor(d.popK * (1 + 0.25 * (lv - 1)) * 100 + 0.5))) end
  if d.interest then add(string.format("利息 %.1f%% / 时", d.interest * k * 100)) end
  if d.perk == "inf" then add(string.format("出征多 %d 个步枪兵", lv)) end
  if d.perk == "credits" then add(string.format("出征资金 +%d", 300 * lv)) end
  if d.jobs then add(string.format("岗位 %d", math.floor(d.jobs * kj))) end
  if d.power and d.power < 0 then add(string.format("耗电 %d", math.floor(-d.power * kj))) end
  return table.concat(out, " · ")
end
-- 从 lv 升到 lv + 1 要多少
function CD.upCost(key, lv)
  local d = CD.B[key]
  if not d or lv >= CD.LV_MAX then return nil end
  return math.floor(d.cost * CD.UPK[lv] + 0.5)
end
-- 拆掉退多少（盖的时候花的 + 升级花的，退四成）
function CD.refund(key, lv)
  local d = CD.B[key]
  if not d then return 0 end
  local spent = d.cost
  for l = 1, (lv or 1) - 1 do spent += CD.upCost(key, l) or 0 end
  return math.floor(spent * CD.REFUND)
end

---------------------------------------------------------------- 科技树

-- br：哪一支（arm 陆军装备 · air 航空装备 · log 出征后勤 · nat 国家建设）；tp 科技点、cost 资金；req 先要研究的
-- gen = { 兵种槽, 第几代 }：出征时这一槽的车 / 飞机换成这一代（模型和数值，见 RtsDefs 的 CAMPS.gens、GEN_HP、GEN_DMG）
-- perk：出征加成（credits 开局资金、units 开局多给的单位、bld 建筑造得快几成、inf 步兵血多几成、mlrs 火箭炮射程远几成）
-- unlock：首都里能盖的建筑；zone：能盖到第几圈；ind / tpK：首都工业收入、科技点产出多几成
CD.T = {
  mbt2 = { name = "二代主战坦克", br = "arm", tp = 6, cost = 2000, gen = { "mbt", 2 } },
  mbt3 = { name = "三代主战坦克", br = "arm", tp = 16, cost = 8000, gen = { "mbt", 3 }, req = { "mbt2" } },
  ifv2 = { name = "二代步战车", br = "arm", tp = 4, cost = 1500, gen = { "ifv", 2 } },
  ifv3 = { name = "三代步战车", br = "arm", tp = 10, cost = 5000, gen = { "ifv", 3 }, req = { "ifv2" } },
  aa2 = { name = "二代防空车", br = "arm", tp = 4, cost = 1500, gen = { "spaa", 2 } },
  aa3 = { name = "三代防空车", br = "arm", tp = 10, cost = 5000, gen = { "spaa", 3 }, req = { "aa2" } },
  heli2 = { name = "二代武装直升机", br = "air", tp = 6, cost = 2500, gen = { "heli", 2 } },
  heli3 = { name = "三代武装直升机", br = "air", tp = 14, cost = 7000, gen = { "heli", 3 }, req = { "heli2" } },
  jet2 = { name = "二代战机", br = "air", tp = 8, cost = 3000, gen = { "jet", 2 } },
  jet3 = { name = "隐身战机", br = "air", tp = 18, cost = 10000, gen = { "jet", 3 }, req = { "jet2" } },
  fund1 = { name = "战备资金 Ⅰ", br = "log", tp = 3, cost = 1000, perk = { credits = 1000 }, tip = "出征开局资金 +1000" },
  fund2 = { name = "战备资金 Ⅱ", br = "log", tp = 8, cost = 4000, perk = { credits = 2000 }, req = { "fund1" }, tip = "出征开局资金再 +2000" },
  vanguard = { name = "先遣部队", br = "log", tp = 6, cost = 3000, perk = { units = { "ifv", "at" } }, tip = "开局多一辆步战车、一个反坦克兵" },
  rapid = { name = "快速建造", br = "log", tp = 8, cost = 4000, perk = { bld = 0.18 }, tip = "建筑造得快 18%" },
  kit = { name = "单兵装备", br = "log", tp = 4, cost = 1500, perk = { inf = 0.15 }, tip = "步兵血 +15%" },
  rockets = { name = "远程火箭", br = "log", tp = 6, cost = 3000, perk = { mlrs = 0.15 }, tip = "火箭炮射程 +15%" },
  urban = { name = "城市规划", br = "nat", tp = 3, cost = 1500, unlock = { "tower" }, tip = "能盖高层住宅" },
  suburb = { name = "城区扩建", br = "nat", tp = 5, cost = 3000, zone = 2, req = { "urban" }, tip = "内环外面一圈也能盖" },
  finance = { name = "金融体系", br = "nat", tp = 4, cost = 2500, unlock = { "bank" }, tip = "能盖银行" },
  automation = { name = "自动化", br = "nat", tp = 8, cost = 5000, unlock = { "techpark" }, ind = 0.2, tip = "能盖科技园 · 工业收入 +20%" },
  edu = { name = "高等教育", br = "nat", tp = 6, cost = 3000, tpK = 0.5, tip = "科技点产出 +50%" },
  nuclear = { name = "核能", br = "nat", tp = 10, cost = 6000, unlock = { "nuclear" }, req = { "urban" }, tip = "能盖核电站" },
}
CD.BRANCHES = { { id = "arm", name = "陆军装备" }, { id = "air", name = "航空装备" }, { id = "log", name = "出征后勤" }, { id = "nat", name = "国家建设" } }
CD.T_ORDER = {
  arm = { "mbt2", "mbt3", "ifv2", "ifv3", "aa2", "aa3" },
  air = { "heli2", "heli3", "jet2", "jet3" },
  log = { "fund1", "fund2", "vanguard", "rapid", "kit", "rockets" },
  nat = { "urban", "suburb", "finance", "automation", "edu", "nuclear" },
}
CD.GEN_SLOTS = { "mbt", "ifv", "spaa", "heli", "jet" }
CD.GEN_NAMES = { "一代", "二代", "三代" }

-- 这座建筑能不能盖（科技）：能 → true；不能 → false, 要研究的那项
function CD.bldUnlocked(cap, key)
  local d = CD.B[key]
  if not d then return false end
  for _, r in ipairs(d.req or {}) do
    if not (cap.tech and cap.tech[r]) then return false, r end
  end
  return true
end
-- 这一项科技能不能研究：能 → true；不能 → false, 为什么（"done" 研究过、"req" 先研究 x、"tp" 科技点不够、"funds" 资金不够）, x
function CD.techOk(cap, tk)
  local t = CD.T[tk]
  if not t then return false, "bad" end
  if cap.tech and cap.tech[tk] then return false, "done" end
  for _, r in ipairs(t.req or {}) do
    if not (cap.tech and cap.tech[r]) then return false, "req", r end
  end
  if (cap.tp or 0) < t.tp then return false, "tp" end
  if (cap.funds or 0) < t.cost then return false, "funds" end
  return true
end
-- 每一槽现在是第几代
function CD.gensOf(cap)
  local g = { mbt = 1, ifv = 1, spaa = 1, heli = 1, jet = 1 }
  for tk, on in pairs((cap and cap.tech) or {}) do
    local t = CD.T[tk]
    if on and t and t.gen and (g[t.gen[1]] or 0) < t.gen[2] then g[t.gen[1]] = t.gen[2] end
  end
  return g
end

---------------------------------------------------------------- 摆放

-- 哪一格被哪座占着：[k = j * N + i + 1] = 建筑 id
function CD.occupancy(cap)
  local occ = {}
  for _, b in ipairs(cap.blds or {}) do
    local d = CD.B[b.k]
    if d then
      for j = b.j, b.j + d.d - 1 do
        for i = b.i, b.i + d.w - 1 do
          if CD.inPlot(i, j) then occ[j * CD.N + i + 1] = b.id end
        end
      end
    end
  end
  return occ
end
-- 能不能摆在这（不管钱）：能 → true；不能 → false, 为什么（"edge" 出了地块、"road" 压路、"zone" 外圈还没开、"occupied" 有东西）
function CD.canPlace(cap, key, i, j, occ)
  local d = CD.B[key]
  if not d then return false, "bad" end
  occ = occ or CD.occupancy(cap)
  local zone2 = cap.tech and cap.tech.suburb
  for jj = j, j + d.d - 1 do
    for ii = i, i + d.w - 1 do
      if not CD.inPlot(ii, jj) then return false, "edge" end
      if CD.roadAt(ii, jj) then return false, "road" end
      if CD.zoneOf(ii, jj) == 2 and not zone2 then return false, "zone" end
      if occ[jj * CD.N + ii + 1] then return false, "occupied" end
    end
  end
  return true
end

---------------------------------------------------------------- 产出

-- 整座首都的数：人口、岗位、就业率、发电 / 用电、每分钟收入、每小时科技点、出征加成
function CD.rates(cap)
  local tech = cap.tech or {}
  local pop, popK, jobs, powP, powU = 0, 0, 0, 0, 0
  local ind, tax, tpH, bankR, bankCap, base = 0, 0, 0, 0, 0, 0
  local inf, credits = 0, 0
  for _, b in ipairs(cap.blds or {}) do
    local d = CD.B[b.k]
    if d then
      local lv = math.clamp(b.lv or 1, 1, CD.LV_MAX)
      local k, kj = CD.LVK[lv], CD.JK[lv]
      if d.pop then pop += d.pop * k end
      if d.popK then popK += d.popK * (1 + 0.25 * (lv - 1)) end
      if d.jobs then jobs += d.jobs * kj end
      if d.power then
        if d.power > 0 then powP += d.power * k else powU += -d.power * kj end
      end
      if d.income then
        if d.fixed then base += d.income * k else ind += d.income * k end   -- 国家大厦的是财政拨款：不看人手、电
      end
      if d.tax then tax += d.tax * k end
      if d.tp then tpH += d.tp * k end
      if d.interest then
        bankR += d.interest * k
        bankCap += d.cap * k
      end
      if d.perk == "inf" then inf += lv elseif d.perk == "credits" then credits += lv end
    end
  end
  popK = math.min(popK, 0.4)
  pop *= 1 + popK
  local emp = (jobs > 0) and math.min(1, pop / jobs) or 1
  local pw = (powU > 0) and math.min(1, powP / powU) or 1
  local pk = 0.4 + 0.6 * pw                    -- 缺电：产出最少剩四成
  local eff = emp * pk
  local indK = 1
  local tpK = 1
  for tk, on in pairs(tech) do
    local t = CD.T[tk]
    if on and t then
      indK += t.ind or 0
      tpK += t.tpK or 0
    end
  end
  local indInc = ind * eff * indK
  local taxInc = math.min(pop * tax, pop * 0.12) * pk
  return {
    pop = math.floor(pop), jobs = math.floor(jobs), emp = emp, powP = math.floor(powP), powU = math.floor(powU), pw = pw,
    income = base + indInc + taxInc, base = base, ind = indInc, tax = taxInc, tpH = tpH * eff * tpK, bankR = bankR, bankCap = bankCap,
    inf = math.min(4, inf), credits = math.min(3000, credits * 300),
  }
end
-- 出征加成：开局资金、开局多的单位、建筑快、步兵血、火箭炮射程（首都的军营、兵工厂 + 后勤科技）
function CD.perksOf(cap)
  local r = CD.rates(cap)
  local p = { credits = r.credits, units = {}, bld = 0, inf = 0, mlrs = 0 }
  for _ = 1, r.inf do p.units[#p.units + 1] = "rifle" end
  for tk, on in pairs(cap.tech or {}) do
    local t = CD.T[tk]
    if on and t and t.perk then
      p.credits += t.perk.credits or 0
      for _, u in ipairs(t.perk.units or {}) do p.units[#p.units + 1] = u end
      p.bld += t.perk.bld or 0
      p.inf += t.perk.inf or 0
      p.mlrs += t.perk.mlrs or 0
    end
  end
  return p
end

---------------------------------------------------------------- 打完带回首都的

-- 每个敌人按难度给（赢）；输了一成半到两成半（打满五分钟才有）；击毁的另算（最多加五成）
CD.REWARD = {
  easy = { f = 1500, tp = 2 }, normal = { f = 2500, tp = 4 }, hard = { f = 4000, tp = 7 }, brutal = { f = 6000, tp = 10 },
}
CD.LOSS_MIN_SEC = 300
-- levels：对手的难度（一个对手一项）；won 赢没赢；st：这一国的战绩（killed / killedB）；sec 打了多少秒；allies 有没有电脑盟友
function CD.reward(levels, won, st, sec, allies)
  local f, tp = 0, 0
  for _, lv in ipairs(levels or {}) do
    local r = CD.REWARD[lv] or CD.REWARD.normal
    f += r.f
    tp += r.tp
  end
  if allies and allies > 0 then
    f *= 0.8
    tp *= 0.8
  end
  if not won then
    if (sec or 0) < CD.LOSS_MIN_SEC then return 0, 0 end
    f *= 0.25
    tp *= 0.25
  end
  st = st or {}
  local bonus = math.min(f * 0.5, (st.killed or 0) * 8 + (st.killedB or 0) * 40)
  f = math.floor(f + bonus + 0.5)
  tp = math.floor(tp + 0.5)
  if won and tp < 1 then tp = 1 end
  return f, tp
end

---------------------------------------------------------------- 新档

function CD.fresh(now)
  local cap = {
    v = CD.VERSION, name = "", camp = "west", camo = 1, color = 1,
    funds = CD.START_FUNDS, tp = CD.START_TP, tech = {}, blds = {}, nid = 1,
    t = now or 0, made = now or 0, st = { games = 0, wins = 0 },
  }
  local function add(k, i, j)
    cap.blds[#cap.blds + 1] = { id = cap.nid, k = k, i = i, j = j, lv = 1 }
    cap.nid += 1
  end
  add("palace", CD.PALACE_IJ[1], CD.PALACE_IJ[2])
  for _, s in ipairs(CD.STARTER) do add(s.k, s.i, s.j) end
  return cap
end

return CD
