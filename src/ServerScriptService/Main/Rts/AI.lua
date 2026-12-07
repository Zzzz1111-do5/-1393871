--!optimize 2
-- 建国（服务器）——电脑对手。三种性格 × 四档难度（RtsDefs.PERSONA / LEVEL），跟玩家用同一套命令（排队、摆、下命令），不偷看、不白拿（难度只改造得快慢、收入倍数）：
--   猛攻型：先兵营、车辆厂，一分半左右开局的步兵、步战车就压过去，之后一波接一波
--   科技型：两座精炼厂、防御塔，攒坦克、火箭炮、直升机、战机，七八分钟一大波
--   偷袭型：快车、直升机专挑采矿车、油井、落单的建筑，打了就跑；后面再来一波大的
--   都会：开局展开建设车、工程兵抢最近的油井、步战车去看一眼；电不够造电厂、人口快满造住宅；看对面出什么兵就多出克它的；
--   家里挨打全体回防；火箭炮齐射砸在敌人扎堆的地方；困难以上集火残血、打不过就撤
local AI = {}

function AI.init(S)
  local D = S.D
  local floor, max, min, sqrt, abs = math.floor, math.max, math.min, math.sqrt, math.abs
  local rng = Random.new(777)

  -- 12-07 晚建筑扩充后：电脑也造光伏、商业区、医院、维修厂、研究所、核电站、炮塔、卫星中心、导弹发射井
  local ORDERS = {
    rush = { "power", "barracks", "refinery", "factory", "power", "housing", "mg", "house", "flakt", "housing", "radar", "market", "power", "depot",
      "refinery", "helipad", "lab", "housing", "solar", "hospital", "gunt", "power" },
    tech = { "power", "refinery", "barracks", "power", "factory", "housing", "refinery", "radar", "lab", "housing", "solar", "atgm", "market", "sam",
      "depot", "helipad", "tech", "nuclear", "university", "tower", "gunt", "airfield", "howitzer", "uplink", "hospital", "silo", "flakt", "tower" },
    raid = { "power", "barracks", "refinery", "factory", "power", "housing", "radar", "helipad", "house", "lab", "power", "market", "flakt", "helipad",
      "depot", "refinery", "housing", "tech", "uplink", "solar", "tower", "power" },
  }
  -- 研究的先后
  local RES = {
    rush = { "plates", "turbine", "sabot", "armor", "tandem", "nvg", "mining" },
    tech = { "mining", "armor", "sabot", "aesa", "dpicm", "datalink", "tandem", "nvg", "turbine", "plates" },
    raid = { "turbine", "datalink", "nvg", "tandem", "plates", "armor", "mining" },
  }
  -- 出兵的权重（再按对面的兵调）
  local MIX = {
    rush = { rifle = 3, at = 1.2, manpads = 0.3, ifv = 3, mbt = 2, spaa = 0.4, mlrs = 0.3, heli = 0.6, jet = 0 },
    tech = { rifle = 1, at = 1.2, manpads = 0.6, ifv = 1, mbt = 3, spaa = 1, mlrs = 1.6, heli = 1.2, jet = 1.2 },
    raid = { rifle = 1, at = 1, manpads = 0.4, ifv = 3, mbt = 1, spaa = 0.6, mlrs = 0.4, heli = 3, jet = 0.6 },
  }
  local FIRST_WAVE = { rush = { t = 90, v = 900 }, tech = { t = 270, v = 4200 }, raid = { t = 140, v = 1400 } }
  local NEXT_WAVE = { rush = { gap = 70, v = 1600, add = 300 }, tech = { gap = 120, v = 5000, add = 600 }, raid = { gap = 100, v = 2600, add = 400 } }

  local function stateOf(n)
    local st = n.aist
    if st then return st end
    local lvl = D.LEVEL[n.ai.level or "normal"] or D.LEVEL.normal
    st = {
      persona = n.ai.persona or "rush", lvl = lvl, acc = 0, step = 0, waves = 0, nextWaveT = nil,
      groups = {}, assigned = {}, defIdx = 0, seen = { inf = 0, armor = 0, air = 0, arty = 0 }, scouted = false,
      engTarget = {},
    }
    st.nextWaveT = FIRST_WAVE[st.persona].t / lvl.wave
    n.aist = st
    return st
  end

  local function myUnits(nid)
    local out = {}
    for _, u in ipairs(S.ulist) do
      if u.owner == nid and not u.dead then out[#out + 1] = u end
    end
    return out
  end
  local function myHQ(nid)
    for _, b in ipairs(S.blist) do
      if b.owner == nid and b.key == "hq" and not b.dead then return b end
    end
    return nil
  end
  local function count(nid, key)
    local c = 0
    for _, b in ipairs(S.blist) do
      if b.owner == nid and b.key == key and not b.dead then c += 1 end
    end
    return c
  end
  local function queued(n, key)
    local c = 0
    for _, q in pairs(n.queues) do
      for _, it in ipairs(q) do if it.key == key then c += 1 end end
    end
    return c
  end
  local function value(u) return u.def.cost * (u.hp / (u.mhp or u.def.hp)) end

  ---------------------------------------------------------------- 摆建筑：从一个锚点往外绕圈找能摆的地方（四周留一格路）

  local function marginFree(i0, j0, w, d)
    for j = j0 - 1, j0 + d do
      for i = i0 - 1, i0 + w do
        if (i == i0 - 1 or i == i0 + w or j == j0 - 1 or j == j0 + d) and D.inMap(i, j) then
          local b = S.bldAt(i, j)
          if b and not b.def.wall then return false end
        end
      end
    end
    return true
  end
  local function findSpot(n, key, ax, az, maxR)
    local def = D.B[key]
    local ci, cj = D.toCell(ax, az)
    maxR = maxR or 20
    for r = 0, maxR do
      for dj = -r, r do
        for di = -r, r do
          if abs(di) == r or abs(dj) == r then
            local i0 = ci + di - floor(def.w / 2)
            local j0 = cj + dj - floor(def.d / 2)
            if S.canPlace(n.id, key, i0, j0) and (def.wall or marginFree(i0, j0, def.w, def.d)) then return i0, j0 end
          end
        end
      end
    end
    return nil
  end
  -- 每种建筑往哪儿摆
  local function anchorFor(n, key, st)
    local hq = myHQ(n.id)
    local cx, cz = n.sx, n.sz
    if hq then cx, cz = hq.x, hq.z end
    local start = S.map.starts[n.start]
    if key == "refinery" then
      -- 朝最近的矿田那边
      local best, bd = nil, 1e18
      for _, f in ipairs(S.map.fields) do
        local d = (f.x - cx) ^ 2 + (f.z - cz) ^ 2
        local reg = 0
        for _, b in ipairs(S.blist) do
          if b.owner == n.id and b.key == "refinery" and ((b.x - f.x) ^ 2 + (b.z - f.z) ^ 2) < 140 * 140 then reg += 1 end
        end
        d *= (1 + reg * 1.5)
        if d < bd then bd, best = d, f end
      end
      if best then
        local dx, dz = best.x - cx, best.z - cz
        local L = sqrt(dx * dx + dz * dz)
        local k = min(1, 92 / max(L, 1))
        return cx + dx * k, cz + dz * k
      end
    elseif D.B[key].cat == "def" then
      st.defIdx += 1
      local dir = start.dirs[((st.defIdx - 1) % #start.dirs) + 1]
      return n.sx + dir[1] * 112, n.sz + dir[2] * 112
    elseif key == "airfield" then
      -- 机场长：放在离坡道远的那一边
      local dir = start.dirs[1]
      return n.sx - dir[1] * 60, n.sz - dir[2] * 60
    end
    -- 别的绕着指挥中心，稍微往里（离坡道远一点）
    local dir = start.dirs[1]
    return cx - dir[1] * 18 + (rng:NextNumber() - 0.5) * 30, cz - dir[2] * 18 + (rng:NextNumber() - 0.5) * 30
  end

  ---------------------------------------------------------------- 造什么建筑

  local function wantBuilding(n, st)
    -- 先满足底线：没电造电厂、人口快满造住宅、采矿车多于精炼厂能接的再造精炼厂
    local low = n.powUse + 15 > n.powProd
    if low and queued(n, "power") == 0 and queued(n, "nuclear") == 0 then return S.unlocked(n.id, "nuclear") and n.credits > 3500 and "nuclear" or "power" end
    if n.popCap < D.POP_MAX and n.popUse + 6 >= n.popCap and count(n.id, "barracks") > 0 then
      local hk = (S.unlocked(n.id, "tower") and n.credits > 1200) and "tower" or "housing"
      if queued(n, hk) == 0 and queued(n, "housing") == 0 and queued(n, "tower") == 0 then return hk end
    end
    -- 开局的顺序
    local order = ORDERS[st.persona]
    while st.step < #order do
      local key = order[st.step + 1]
      local want = 0
      for k = 1, st.step + 1 do if order[k] == key then want += 1 end end
      if count(n.id, key) + queued(n, key) >= want then
        st.step += 1
      else
        local ok = S.unlocked(n.id, key)
        if ok then return key end
        return nil   -- 前置还没好：等
      end
    end
    -- 顺序走完：后面看情况
    if S.t > 420 and count(n.id, "refinery") < 3 and n.credits < 1500 then return "refinery" end
    if count(n.id, "atgm") < 2 + floor(S.t / 400) and S.unlocked(n.id, "atgm") and st.persona ~= "rush" then return "atgm" end
    if st.seen.air > 2 and count(n.id, "sam") < 1 + floor(st.seen.air / 3) and S.unlocked(n.id, "sam") then return "sam" end
    if st.persona == "tech" and count(n.id, "factory") < 2 and S.t > 360 then return "factory" end
    return nil
  end

  local function buildStep(n, st)
    -- 急的插到前面：没电、人口快满了，队头那个还没怎么造就先退掉换电厂 / 住宅
    do
      local q = n.queues.bld
      local head = q[1]
      local urgent = nil
      if n.powUse > n.powProd and queued(n, "power") == 0 and queued(n, "nuclear") == 0 then urgent = "power"
      elseif n.popCap < D.POP_MAX and n.popUse + 4 >= n.popCap and queued(n, "housing") == 0 and queued(n, "tower") == 0 and count(n.id, "barracks") > 0 then urgent = "housing" end
      if urgent and head and not head.ready and head.prog < 0.3 and head.key ~= urgent then
        S.dequeue(n.id, head.key)
      end
      if urgent and #q == 0 and S.unlocked(n.id, urgent) then S.enqueue(n.id, urgent, 1) end
    end
    for _, cat in ipairs({ "bld", "def" }) do
      local q = n.queues[cat]
      local head = q[1]
      if head and head.ready then
        local ax, az = anchorFor(n, head.key, st)
        local i0, j0 = findSpot(n, head.key, ax, az, 22)
        if i0 then
          S.place(n.id, head.key, i0, j0)
        else
          -- 摆不下：退了（换一个）
          S.dequeue(n.id, head.key)
        end
      end
    end
    local want = wantBuilding(n, st)
    if want then
      local cat = D.B[want].cat
      if #n.queues[cat] == 0 then S.enqueue(n.id, want, 1) end
    end
  end

  ---------------------------------------------------------------- 造什么兵

  local function seeEnemies(n, st)
    local s = { inf = 0, armor = 0, air = 0, arty = 0 }
    local team = n.team
    for _, u in ipairs(S.ulist) do
      if S.enemy(n.id, u.owner) and S.visibleTo(team, u.x, u.z) then
        local c = u.def.cls
        if c == "步兵" then s.inf += 1
        elseif c == "直升机" or c == "战机" then s.air += 1
        elseif c == "炮兵" then s.arty += 1
        elseif c == "装甲" or c == "防空" then s.armor += 1 end
      end
    end
    -- 记住见过的（慢慢忘）
    for k, v in pairs(s) do st.seen[k] = max(v, (st.seen[k] or 0) * 0.97) end
  end

  local function pickUnit(n, st, cat)
    local mix = MIX[st.persona]
    local sn = st.seen
    local wts = {}
    local total = 0
    for _, key in ipairs(D.U_ORDER[cat]) do
      local w = mix[key] or 0
      if key == "spaa" or key == "manpads" then w += sn.air * 0.6 end
      if key == "at" or key == "mbt" or key == "heli" then w += sn.armor * 0.25 end
      if key == "ifv" or key == "rifle" then w += sn.inf * 0.15 end
      if key == "mlrs" then w += sn.arty * 0.1 + sn.inf * 0.05 end
      if w > 0 and S.unlocked(n.id, key) then
        wts[#wts + 1] = { key, w }
        total += w
      end
    end
    if total <= 0 then return nil end
    local r = rng:NextNumber() * total
    for _, it in ipairs(wts) do
      r -= it[2]
      if r <= 0 then return it[1] end
    end
    return wts[#wts][1]
  end

  local function trainStep(n, st, units)
    -- 采矿车：每座精炼厂两辆
    local harv, eng = 0, 0
    for _, u in ipairs(units) do
      if u.def.harvester then harv += 1 end
      if u.def.engineer then eng += 1 end
    end
    local refs = count(n.id, "refinery")
    if refs > 0 and harv + queued(n, "harvester") < refs * 2 and S.unlocked(n.id, "harvester") and #n.queues.veh < 2 then
      S.enqueue(n.id, "harvester", 1)
    end
    -- 工程兵：还有没占的油井就留一两个
    local freeOil = 0
    for _, b in ipairs(S.blist) do
      if b.def.oil and b.owner ~= n.id then freeOil += 1 end
    end
    if freeOil > 0 and eng + queued(n, "engineer") < 1 and S.t > 60 and S.unlocked(n.id, "engineer") and n.credits > 600 then
      S.enqueue(n.id, "engineer", 1)
    end
    -- 留点钱摆建筑
    local reserve = (#n.queues.bld > 0 and not n.queues.bld[1].ready) and 250 or 120
    if n.credits < reserve then return end
    for _, cat in ipairs({ "inf", "veh", "air" }) do
      local q = n.queues[cat]
      local cap = (cat == "inf") and 2 or 1
      if #q < cap then
        local key = pickUnit(n, st, cat)
        if key and key ~= "harvester" and key ~= "mcv" and key ~= "engineer" then
          -- 战机：机场有空位才造
          if key ~= "jet" or S.producer(n, "jet") then S.enqueue(n.id, key, 1) end
        end
      end
    end
  end

  ---------------------------------------------------------------- 开局：展开、抢油井、探路

  local function openingStep(n, st, units)
    for _, u in ipairs(units) do
      if u.def.deploys and not u.order and not myHQ(n.id) then
        S.orderDeploy(u)
      end
    end
    -- 工程兵：最近的没占的油井（不跟同伴抢同一口）
    for _, u in ipairs(units) do
      if u.def.engineer and not u.order then
        local best, bd = nil, 1e18
        for _, b in ipairs(S.blist) do
          if b.def.oil and b.owner ~= n.id and (b.owner == 0 or S.enemy(n.id, b.owner)) and not st.engTarget[b.id] then
            local d = (b.x - u.x) ^ 2 + (b.z - u.z) ^ 2
            if d < bd then bd, best = d, b end
          end
        end
        if best then
          st.engTarget[best.id] = u.id
          S.orderCapture(u, best)
        end
      end
    end
    for bid, uid in pairs(st.engTarget) do
      if not S.units[uid] then st.engTarget[bid] = nil end
    end
    -- 探路：第一辆步战车去对面方向看一眼
    if not st.scouted and S.t > 8 then
      for _, u in ipairs(units) do
        if u.key == "ifv" and not u.order then
          st.scouted = true
          local tx, tz = 0, 0
          for _, o in pairs(S.nations) do
            if S.enemy(n.id, o.id) then tx, tz = o.sx * 0.55, o.sz * 0.55 break end
          end
          S.orderMove({ u }, tx, tz, true)
          st.scout = u.id
          break
        end
      end
    end
  end

  ---------------------------------------------------------------- 打仗

  local function combatPool(units, st)
    local pool = {}
    for _, u in ipairs(units) do
      if #u.def.weapons > 0 and not u.def.harvester and not st.assigned[u.id] and u.id ~= st.scout then pool[#pool + 1] = u end
    end
    return pool
  end
  local function strength(list)
    local v = 0
    for _, u in ipairs(list) do if not u.dead then v += value(u) end end
    return v
  end
  local function centroid(list)
    local x, z, c = 0, 0, 0
    for _, u in ipairs(list) do
      if not u.dead then x += u.x z += u.z c += 1 end
    end
    if c == 0 then return nil end
    return x / c, z / c
  end
  -- 打哪儿：偷袭型挑采矿车、油井；别的挑离队伍最近的敌方建筑（看得见的优先，没有就去对面老家）
  local function pickTarget(n, st, gx, gz, raid)
    local best, bd = nil, 1e18
    if raid then
      for _, u in ipairs(S.ulist) do
        if S.enemy(n.id, u.owner) and (u.def.harvester or u.def.engineer) then
          local d = (u.x - gx) ^ 2 + (u.z - gz) ^ 2
          if d < bd then bd, best = d, u end
        end
      end
      for _, b in ipairs(S.blist) do
        if S.enemy(n.id, b.owner) and (b.def.oil or b.key == "refinery") then
          local d = (b.x - gx) ^ 2 + (b.z - gz) ^ 2 * 1.1
          if d < bd then bd, best = d, b end
        end
      end
      if best then return best end
    end
    for _, b in ipairs(S.blist) do
      if S.enemy(n.id, b.owner) and not b.def.wall then
        local d = (b.x - gx) ^ 2 + (b.z - gz) ^ 2
        if not S.explored[n.team] or not S.explored[n.team][S.map.idx(D.toCell(b.x, b.z))] then d *= 1.4 end
        if d < bd then bd, best = d, b end
      end
    end
    return best
  end

  local function stagingPoint(n)
    local dir = S.map.starts[n.start].dirs[1]
    return n.sx + dir[1] * 230, n.sz + dir[2] * 230
  end

  local function armyStep(n, st, units)
    -- 队伍里死掉的去掉
    for gi = #st.groups, 1, -1 do
      local g = st.groups[gi]
      local alive = {}
      for _, u in ipairs(g.units) do
        if not u.dead then alive[#alive + 1] = u else st.assigned[u.id] = nil end
      end
      g.units = alive
      if #alive == 0 then table.remove(st.groups, gi) end
    end
    local pool = combatPool(units, st)
    -- 家里挨打：全体（家里的 + 离家近的队伍）回防
    local hq = myHQ(n.id)
    local hx, hz = n.sx, n.sz
    if hq then hx, hz = hq.x, hq.z end
    local threat = nil
    local tn = 0
    S.unitsNear(hx, hz, 210, function(u)
      if S.enemy(n.id, u.owner) and not u.dead and S.visibleTo(n.team, u.x, u.z) then
        tn += 1
        threat = threat or u
      end
      return false
    end)
    if threat then
      local def = {}
      for _, u in ipairs(pool) do
        if (u.x - hx) ^ 2 + (u.z - hz) ^ 2 < 420 * 420 then def[#def + 1] = u end
      end
      for _, g in ipairs(st.groups) do
        local cx, cz = centroid(g.units)
        if cx and (cx - hx) ^ 2 + (cz - hz) ^ 2 < 360 * 360 and tn >= 3 then
          for _, u in ipairs(g.units) do def[#def + 1] = u end
          g.state = "defend"
        end
      end
      if #def > 0 and (S.t - (st.defT or -99) > 4) then
        st.defT = S.t
        S.orderMove(def, threat.x, threat.z, true)
      end
    elseif #pool > 0 and S.t - (st.homeT or -99) > 12 then
      -- 闲着的回集结点（坡道底下）
      st.homeT = S.t
      local idle = {}
      for _, u in ipairs(pool) do
        if not u.order and u.def.air ~= "jet" then
          local sx, sz = stagingPoint(n)
          if (u.x - sx) ^ 2 + (u.z - sz) ^ 2 > 90 * 90 then idle[#idle + 1] = u end
        end
      end
      if #idle > 0 then
        local sx, sz = stagingPoint(n)
        S.orderMove(idle, sx * 0.85 + hx * 0.15, sz * 0.85 + hz * 0.15, true)
      end
    end
    -- 组新的一波
    local raid = st.persona == "raid"
    local pv = strength(pool)
    local need = (st.waves == 0) and FIRST_WAVE[st.persona].v or (NEXT_WAVE[st.persona].v + NEXT_WAVE[st.persona].add * st.waves)
    need *= st.lvl.wave
    if S.t >= st.nextWaveT and pv >= need * 0.85 and #pool >= 3 then
      local keep = (st.persona == "tech") and 2 or 1
      table.sort(pool, function(a, b) return a.id < b.id end)
      local g = { units = {}, state = "gather", t0 = S.t, raid = false }
      for i, u in ipairs(pool) do
        if i > keep and u.def.air ~= "jet" then
          g.units[#g.units + 1] = u
          st.assigned[u.id] = true
        end
      end
      if #g.units > 0 then
        g.v0 = strength(g.units)
        st.groups[#st.groups + 1] = g
        st.waves += 1
        st.nextWaveT = S.t + NEXT_WAVE[st.persona].gap
        local sx, sz = stagingPoint(n)
        S.orderMove(g.units, sx, sz, true)
      end
    elseif raid and S.t >= 120 and S.t - (st.raidT or -999) > 75 then
      -- 偷袭小队：两三台快的
      local fast = {}
      for _, u in ipairs(pool) do
        if (u.key == "ifv" or u.key == "heli") and #fast < 4 then fast[#fast + 1] = u end
      end
      if #fast >= 2 then
        st.raidT = S.t
        local g = { units = fast, state = "attack", t0 = S.t, raid = true }
        for _, u in ipairs(fast) do st.assigned[u.id] = true end
        g.v0 = strength(fast)
        st.groups[#st.groups + 1] = g
      end
    end
    -- 每支队伍
    for gi = #st.groups, 1, -1 do
      local g = st.groups[gi]
      local gx, gz = centroid(g.units)
      if gx then
        local v = strength(g.units)
        if st.lvl.micro and g.state == "attack" and v < g.v0 * 0.32 then
          -- 打不过：撤回家、解散
          g.state = "retreat"
          S.orderMove(g.units, hx, hz, false)
        end
        if g.state == "gather" then
          local sx, sz = stagingPoint(n)
          local inN = 0
          for _, u in ipairs(g.units) do
            if (u.x - sx) ^ 2 + (u.z - sz) ^ 2 < 60 * 60 then inN += 1 end
          end
          if inN >= #g.units * 0.7 or S.t - g.t0 > 30 then g.state = "attack" g.tgt = nil end
        end
        if g.state == "attack" or g.state == "defend" then
          if g.state == "defend" and not threat then g.state = "attack" g.tgt = nil end
          local t = g.tgt
          if (not t or t.dead) and g.state == "attack" then
            t = pickTarget(n, st, gx, gz, g.raid)
            g.tgt = t
            if t then
              if g.raid and not t.def.w then S.orderAttack(g.units, t)
              else S.orderMove(g.units, t.x, t.z, true) end
              g.orderT = S.t
            else
              -- 找不到：去对面老家
              for _, o in pairs(S.nations) do
                if S.enemy(n.id, o.id) and not o.defeated then
                  S.orderMove(g.units, o.sx, o.sz, true)
                  break
                end
              end
            end
          elseif t and g.state == "attack" and S.t - (g.orderT or 0) > 10 then
            -- 隔一阵重发（被挤散、停在半路的）
            g.orderT = S.t
            local idle = {}
            for _, u in ipairs(g.units) do if not u.order then idle[#idle + 1] = u end end
            if #idle > 0 then
              if g.raid and not t.def.w then S.orderAttack(idle, t) else S.orderMove(idle, t.x, t.z, true) end
            end
          end
          -- 偷袭小队：打了一阵就撤
          if g.raid and (S.t - g.t0 > 50 or v < g.v0 * 0.55) then
            g.state = "retreat"
            S.orderMove(g.units, hx, hz, false)
          end
        end
        if g.state == "retreat" then
          if (gx - hx) ^ 2 + (gz - hz) ^ 2 < 120 * 120 or S.t - g.t0 > 240 then
            for _, u in ipairs(g.units) do st.assigned[u.id] = nil end
            table.remove(st.groups, gi)
          end
        end
      end
    end
    -- 战机：挂满弹的出击，打对面的坦克、直升机、防御塔
    for _, u in ipairs(units) do
      if u.def.air == "jet" and u.jet and u.jet.state == "landed" and not u.order and u.ammo and u.ammo[1] >= 2 then
        local best, bs = nil, 1e18
        for _, t in ipairs(S.ulist) do
          if S.enemy(n.id, t.owner) and S.visibleTo(n.team, t.x, t.z) and (t.key == "mbt" or t.key == "heli" or t.key == "mlrs") then
            local d = (t.x - u.x) ^ 2 + (t.z - u.z) ^ 2
            if d < bs then bs, best = d, t end
          end
        end
        if best then S.orderAttack({ u }, best) end
      end
    end
  end

  -- 研究：研究所在、钱够，按性格的先后一项项研究
  local function researchStep(n, st)
    if (n.cnt and n.cnt.lab or 0) == 0 or #n.queues.res > 0 or n.credits < 1600 then return end
    for _, key in ipairs(RES[st.persona] or RES.tech) do
      if not n.upg[key] and S.unlocked(n.id, key) then
        S.enqueue(n.id, key, 1)
        return
      end
    end
  end

  ---------------------------------------------------------------- 支援技能：砸在敌人扎堆的地方

  local function supportStep(n, st)
    if S.supportReady(n, "satellite") then S.useSupport(n.id, "satellite", n.sx, n.sz) end
    local which = S.supportReady(n, "missile") and "missile" or (S.supportReady(n, "barrage") and "barrage" or nil)
    if not which then return end
    local best, bs = nil, 0
    local team = n.team
    for _, u in ipairs(S.ulist) do
      if S.enemy(n.id, u.owner) and not u.def.air and S.visibleTo(team, u.x, u.z) then
        local sc = 0
        S.unitsNear(u.x, u.z, 30, function(v)
          if S.enemy(n.id, v.owner) and not v.def.air then sc += v.def.cost / 300 end
          return false
        end)
        if sc > bs then bs, best = sc, { u.x, u.z } end
      end
    end
    for _, b in ipairs(S.blist) do
      if S.enemy(n.id, b.owner) and S.visibleTo(team, b.x, b.z) then
        local sc = b.def.cost / 400
        if b.key == "refinery" or b.key == "factory" then sc *= 1.5 end
        if sc > bs then bs, best = sc, { b.x, b.z } end
      end
    end
    if best and bs >= ((which == "missile") and 8 or 5) then S.useSupport(n.id, which, best[1], best[2]) end
  end

  ---------------------------------------------------------------- 每一步

  function S.aiStep(dt)
    for _, n in pairs(S.nations) do
      if n.ai and not n.defeated then
        local st = stateOf(n)
        st.acc += dt
        if st.acc >= st.lvl.think then
          st.acc = 0
          local units = myUnits(n.id)
          seeEnemies(n, st)
          openingStep(n, st, units)
          buildStep(n, st)
          trainStep(n, st, units)
          armyStep(n, st, units)
          researchStep(n, st)
          supportStep(n, st)
          -- 修被打坏的建筑（钱多的时候）
          if n.credits > 800 then
            for _, b in ipairs(S.blist) do
              if b.owner == n.id and not b.repairing and b.hp < b.def.hp * 0.6 then S.setRepair(n.id, b, true) end
            end
          end
        end
      end
    end
  end
end

return AI
