--!optimize 2
-- 建国（服务器）——一局的状态：国家、单位、建筑、占格、空间索引、视野、胜负，以及每一步的顺序。
--   别的模块（Path 寻路、Unit 单位行为、Combat 开火和伤害、Econ 经济和生产、AI 电脑、Net 同步）都往同一个上下文 S 上挂函数
local Sim = {}

function Sim.init(S)
  local D, RM = S.D, S.RM
  local N, CELL, HALF = D.N, D.CELL, D.HALF
  local floor, sqrt, max = math.floor, math.sqrt, math.max

  S.phase = "lobby"   -- lobby 等开局 · play 打着 · over 打完
  S.t = 0
  S.tickN = 0
  S.units, S.blds = {}, {}
  S.ulist, S.blist = {}, {}   -- 遍历用（每步重建）
  S.nations = {}
  S.occ = {}       -- 格 → 建筑 id（动态占格）
  S.events = {}    -- 这一步要发给客户端的（开火、命中、死亡、提示）
  S.nextU, S.nextB = 1, 1
  S.mines, S.smokes, S.reveals, S.jams, S.charges = {}, {}, {}, {}, {}

  ---------------------------------------------------------------- 关系、国家

  function S.nation(nid) return S.nations[nid] end
  -- 是不是敌人：中立（0）不是谁的敌人；同一个盟（team）不是
  function S.enemy(a, b)
    if a == 0 or b == 0 or a == b then return false end
    local na, nb = S.nations[a], S.nations[b]
    if not na or not nb then return false end
    return na.team ~= nb.team
  end
  function S.ev(e) S.events[#S.events + 1] = e end
  -- 给某个国家的提示（客户端按 key 显示几个字）
  function S.alert(nid, key, x, z)
    local n = S.nations[nid]
    if not n then return end
    local last = n.alertT[key]
    if last and S.t - last < 8 then return end   -- 同一种提示 8 秒内只报一次
    n.alertT[key] = S.t
    S.ev({ k = "alert", n = nid, a = key, x = x, z = z })
  end

  ---------------------------------------------------------------- 单位

  function S.spawnUnit(nid, key, x, z, yaw)
    local def = D.U[key]
    if not def then return nil end
    local id = S.nextU
    S.nextU = (S.nextU % 65000) + 1
    while S.units[S.nextU] do S.nextU = (S.nextU % 65000) + 1 end
    local u = {
      id = id, key = key, def = def, owner = nid, x = x, z = z, yaw = yaw or 0, tyaw = yaw or 0, hp = def.hp, mhp = def.hp,
      alt = 0, order = nil, path = nil, pi = 1, target = nil, cd = {}, salvo = {}, born = S.t, scanAt = S.t + (id % 5) * 0.1,
      moving = false, vel = 0, flags = 0,
    }
    for i = 1, #def.weapons do u.cd[i], u.salvo[i] = 0, 0 end
    -- 研究过装甲 / 插板：血上限高一截
    local hm = S.hpMul and S.hpMul(S.nations[nid], def) or 1
    u.mhp = def.hp * hm
    u.hp = u.mhp
    u.rank, u.xp = 0, 0
    if def.air then
      u.alt = def.alt
      -- 飞机一次挂几发（[1] 对地、[2] 对空）
      if def.ammo then u.ammo = { def.ammo.g or 0, def.ammo.a or 0 } end
    end
    if def.harvester then u.harv = { load = 0, state = "find" } end
    if def.cargo then u.cargo = {} end
    S.units[id] = u
    local n = S.nations[nid]
    if n then
      n.popDirty = true
      n.stats.built += (S.phase == "play" and S.t > 1) and 1 or 0
      -- 研究「实战训练」：新造的直接是一星老兵
      if n.upg and n.upg.vet and S.setRank then S.setRank(u, 1, true) end
    end
    return u
  end

  -- 载着的人：车在地上（或者碉堡）被打掉，人跳出来（半血）；飞着的直升机被打下来，人跟着没了
  local function dropCargo(host, killer, isB)
    local list = host.cargo
    if not list or #list == 0 then return end
    host.cargo = {}
    local inAir = (not isB) and host.def.air and (host.alt or 0) > 3
    for k, p in ipairs(list) do
      p.inside = nil
      if inAir then
        S.units[p.id] = p
        p.dead = false
        S.removeUnit(p, killer)
      else
        local a = k / #list * 2 * math.pi
        local x, z = host.x + math.cos(a) * 4, host.z + math.sin(a) * 4
        local i, j = D.toCell(x, z)
        local ni, nj = nil, nil
        if S.nearestFree then ni, nj = S.nearestFree(i, j, nil, 8) end
        if ni and nj then x, z = D.cellCenter(ni, nj) end
        p.x, p.z = x, z
        p.hp = math.max(1, p.hp * 0.5)
        p.order, p.path, p.target = nil, nil, nil
        S.ev({ k = "unload", t = isB and -host.id or host.id, id = p.id, n = p.owner, x = p.x, z = p.z })
      end
    end
  end
  S.dropCargo = dropCargo

  -- quiet：悄悄收走（上车、支援技能叫来的飞机飞走了）——客户端不画爆炸
  function S.removeUnit(u, killer, quiet)
    if not S.units[u.id] then return end
    S.units[u.id] = nil
    u.dead = true
    local n = S.nations[u.owner]
    if n then
      n.popDirty = true
      if killer then n.stats.lost += 1 end
    end
    if killer then
      local kn = S.nations[killer]
      if kn then kn.stats.killed += 1 end
    end
    if u.cargo then dropCargo(u, killer, false) end
    if quiet then
      S.ev({ k = "gone", id = u.id, x = u.x, z = u.z })
    else
      S.ev({ k = "die", id = u.id, u = D.U_IDX[u.key], x = u.x, z = u.z, y = u.alt, by = killer or 0 })
    end
    if S.onUnitDied then S.onUnitDied(u, killer) end
  end

  ---------------------------------------------------------------- 建筑

  local function cellsOf(key, i0, j0)
    local b = D.B[key]
    return i0, j0, i0 + b.w - 1, j0 + b.d - 1
  end
  S.cellsOf = cellsOf

  function S.addBuilding(nid, key, i0, j0, opts)
    local def = D.B[key]
    if not def then return nil end
    local id = S.nextB
    S.nextB = (S.nextB % 65000) + 1
    while S.blds[S.nextB] do S.nextB = (S.nextB % 65000) + 1 end
    local x, z = D.bldCenter(key, i0, j0)
    local y = 0
    local cnt = 0
    for j = j0, j0 + def.d - 1 do
      for i = i0, i0 + def.w - 1 do
        if D.inMap(i, j) then
          local k = S.map.idx(i, j)
          y += S.map.cellH[k]
          cnt += 1
          S.occ[k] = id
        end
      end
    end
    y = (cnt > 0) and (y / cnt) or RM.GROUND
    local b = {
      id = id, key = key, def = def, owner = nid, i0 = i0, j0 = j0, x = x, z = z, y = y, hp = def.hp,
      rise = (opts and opts.instant) and 0 or 1.6, born = S.t, cd = {}, salvo = {}, tyaw = 0, target = nil, scanAt = S.t,
      repairing = false, dirty = true,
    }
    for i = 1, #(def.weapons or {}) do b.cd[i], b.salvo[i] = 0, 0 end
    if def.cargo then b.cargo = {} end
    if def.makes then
      -- 集结点：门口往前三格
      b.rally = { x = x, z = z + def.d * CELL / 2 + 3 * CELL }
    end
    if def.pads then b.padUse = {} end
    S.blds[id] = b
    local n = S.nations[nid]
    if n then n.popDirty, n.powDirty = true, true end
    if S.onBuildingAdded then S.onBuildingAdded(b) end
    return b
  end

  function S.removeBuilding(b, killer, quiet)
    if not S.blds[b.id] then return end
    S.blds[b.id] = nil
    b.dead = true
    local def = b.def
    for j = b.j0, b.j0 + def.d - 1 do
      for i = b.i0, b.i0 + def.w - 1 do
        if D.inMap(i, j) then
          local k = S.map.idx(i, j)
          if S.occ[k] == b.id then S.occ[k] = nil end
        end
      end
    end
    local n = S.nations[b.owner]
    if n then
      n.popDirty, n.powDirty = true, true
      if killer then n.stats.lostB += 1 end
    end
    if killer then
      local kn = S.nations[killer]
      if kn then kn.stats.killedB += 1 end
    end
    if b.cargo then dropCargo(b, killer, true) end   -- 碉堡里的人跳出来
    S.ev({ k = "bdie", id = b.id, b = D.B_IDX[b.key], x = b.x, z = b.z, y = b.y, by = killer or 0, q = quiet and 1 or 0 })
    if S.onBuildingRemoved then S.onBuildingRemoved(b, killer) end
  end

  -- 这一格有没有建筑（返回建筑）
  function S.bldAt(i, j)
    if not D.inMap(i, j) then return nil end
    local id = S.occ[S.map.idx(i, j)]
    return id and S.blds[id] or nil
  end

  -- 某国有没有这种建好的建筑（rise 结束的）；count = 几座
  function S.has(nid, key)
    local c = 0
    for _, b in pairs(S.blds) do
      if b.owner == nid and b.key == key and b.rise <= 0 then c += 1 end
    end
    return c > 0, c
  end
  -- 造这个要的建筑都有了吗（缺的第一个返回出去：界面写「需 雷达站」）
  function S.unlocked(nid, key)
    for _, r in ipairs(D.needs(key)) do
      if not S.has(nid, r) then return false, r end
    end
    if D.B[key] and D.B[key].noBuild then return false, nil end
    if D.U[key] and D.U[key].noBuild then return false, nil end
    -- 研究的前置研究（界面写「需 复合装甲」）
    local r = D.R[key]
    if r and r.pre then
      local n = S.nations[nid]
      for _, p in ipairs(r.pre) do
        if not (n and n.upg[p]) then return false, p end
      end
    end
    return true
  end

  ---------------------------------------------------------------- 空间索引（32 格一桶）

  local BK = 32
  local NB = floor(D.MAP / BK) + 1
  S.BK = BK
  local ubuck = {}
  local function bkey(x, z)
    local bi = floor((x + HALF) / BK)
    local bj = floor((z + HALF) / BK)
    if bi < 0 then bi = 0 elseif bi >= NB then bi = NB - 1 end
    if bj < 0 then bj = 0 elseif bj >= NB then bj = NB - 1 end
    return bj * NB + bi
  end
  function S.rebuildIndex()
    table.clear(ubuck)
    local ul = S.ulist
    table.clear(ul)
    for _, u in pairs(S.units) do
      -- 坐在车里 / 碉堡里的不在场上（不动、不挨打、不发给客户端；碉堡里的由 Combat 单独让它们开火）
      if not u.inside then
        ul[#ul + 1] = u
        local k = bkey(u.x, u.z)
        local b = ubuck[k]
        if not b then b = {} ubuck[k] = b end
        b[#b + 1] = u
      end
    end
    local bl = S.blist
    table.clear(bl)
    for _, b in pairs(S.blds) do bl[#bl + 1] = b end
    -- 稳定的顺序（模拟测试结果可重复）
    table.sort(ul, function(a, b) return a.id < b.id end)
    table.sort(bl, function(a, b) return a.id < b.id end)
  end
  -- 半径 r 以内的单位：fn(u, d2)，fn 返回 true 就停
  function S.unitsNear(x, z, r, fn)
    local bi0 = floor((x - r + HALF) / BK)
    local bi1 = floor((x + r + HALF) / BK)
    local bj0 = floor((z - r + HALF) / BK)
    local bj1 = floor((z + r + HALF) / BK)
    if bi0 < 0 then bi0 = 0 end
    if bj0 < 0 then bj0 = 0 end
    if bi1 >= NB then bi1 = NB - 1 end
    if bj1 >= NB then bj1 = NB - 1 end
    local r2 = r * r
    for bj = bj0, bj1 do
      for bi = bi0, bi1 do
        local b = ubuck[bj * NB + bi]
        if b then
          for _, u in ipairs(b) do
            if not u.dead then
              local dx, dz = u.x - x, u.z - z
              local d2 = dx * dx + dz * dz
              if d2 <= r2 and fn(u, d2) then return end
            end
          end
        end
      end
    end
  end
  -- 半径 r 以内的建筑（按到外框的距离算）
  function S.bldsNear(x, z, r, fn)
    for _, b in ipairs(S.blist) do
      if not b.dead then
        local hw, hd = b.def.w * CELL / 2, b.def.d * CELL / 2
        local dx = max(0, math.abs(x - b.x) - hw)
        local dz = max(0, math.abs(z - b.z) - hd)
        local d2 = dx * dx + dz * dz
        if d2 <= r * r and fn(b, d2) then return end
      end
    end
  end
  -- 两个东西之间的距离（建筑按外框）
  function S.distTo(x, z, t)
    if t.def.w then
      local hw, hd = t.def.w * CELL / 2, t.def.d * CELL / 2
      local dx = max(0, math.abs(x - t.x) - hw)
      local dz = max(0, math.abs(z - t.z) - hd)
      return sqrt(dx * dx + dz * dz)
    end
    local dx, dz = t.x - x, t.z - z
    return sqrt(dx * dx + dz * dz)
  end

  ---------------------------------------------------------------- 视野（每个盟一张格子图，半秒更新一次）

  S.vis = {}       -- team → { [格] = 盖章 }
  S.visStamp = {}
  S.explored = {}  -- team → { [格] = true }（电脑用、结算用）
  local circles = {}
  local function circle(r)
    local c = circles[r]
    if c then return c end
    c = {}
    for dj = -r, r do
      for di = -r, r do
        if di * di + dj * dj <= r * r + r then c[#c + 1] = { di, dj } end
      end
    end
    circles[r] = c
    return c
  end
  -- 钟点（跟客户端 Look.lua 一样走）；夜里视野缩小（研究「夜视装备」不缩）
  function S.clockNow() return ((S.clock0 or 15) + S.t * D.CLOCK_RATE) % 24 end
  function S.sightOf(nid, sight)
    if D.isDay(S.clockNow()) then return sight end
    local n = S.nations[nid]
    if n and n.upg.nvg then return sight end
    return sight * D.NIGHT_SIGHT
  end
  function S.visionStep()
    local teams = {}
    for _, n in pairs(S.nations) do teams[n.team] = true end
    for team in pairs(teams) do
      local st = (S.visStamp[team] or 0) + 1
      S.visStamp[team] = st
      local v = S.vis[team]
      if not v then v = {} S.vis[team] = v end
      local ex = S.explored[team]
      if not ex then ex = {} S.explored[team] = ex end
      local function mark(x, z, sight)
        local ci, cj = D.toCell(x, z)
        local r = floor(sight / CELL + 0.5)
        for _, o in ipairs(circle(r)) do
          local i, j = ci + o[1], cj + o[2]
          if i >= 0 and j >= 0 and i < N and j < N then
            local k = j * N + i + 1
            v[k] = st
            ex[k] = true
          end
        end
      end
      for _, u in ipairs(S.ulist) do
        local n = S.nations[u.owner]
        if n and n.team == team and not u.dead then mark(u.x, u.z, S.sightOf(u.owner, u.def.sight)) end
      end
      for _, b in ipairs(S.blist) do
        local n = S.nations[b.owner]
        if n and n.team == team and not b.dead and b.def.sight > 0 then mark(b.x, b.z, S.sightOf(b.owner, b.def.sight)) end
      end
      -- 无人机侦察（支援技能、侦察车的技能）：一片地方看得见
      for _, r in ipairs(S.reveals or {}) do
        if r.team == team and r.untilT > S.t then mark(r.x, r.z, r.r) end
      end
    end
    S.detectStep()
  end
  function S.visibleTo(team, x, z)
    if S.satUntil and (S.satUntil[team] or 0) > S.t then return true end   -- 侦察卫星：全图看得见
    local v = S.vis[team]
    if not v then return false end
    local i, j = D.toCell(x, z)
    if i < 0 or j < 0 or i >= N or j >= N then return false end
    return v[j * N + i + 1] == S.visStamp[team]
  end

  ---------------------------------------------------------------- 隐蔽和侦察（第六十七包）

  -- 现在隐蔽吗：狙击手、特种兵不开火 4 秒；研究「伪装网」的车停 6 秒、不开火 6 秒
  function S.camoNow(u)
    if u.inside or u.dead then return false end
    local def = u.def
    local quiet = S.t - (u.fireT or -99)
    if def.camo then return quiet > D.CAMO_T end
    if not def.air and (def.armor == "light" or def.armor == "heavy") and not def.harvester then
      local n = S.nations[u.owner]
      if n and n.upg.camonet and quiet > 6 and S.t - (u.moveT or -99) > 6 then return true end
    end
    return false
  end
  -- 每半秒：谁在隐蔽、每个盟看得见哪些隐蔽单位（离得近、侦察单位、电子战中心、无人机侦察、卫星）
  S.detect = {}
  function S.detectStep()
    local camoList = {}
    for _, u in ipairs(S.ulist) do
      u.camo = S.camoNow(u)
      if u.camo then camoList[#camoList + 1] = u end
    end
    S.detect = {}
    if #camoList == 0 then return end
    for _, u in ipairs(camoList) do
      local un = S.nations[u.owner]
      for _, n in pairs(S.nations) do
        local team = n.team
        if un and team ~= un.team then
          local dt = S.detect[team]
          if not dt then dt = {} S.detect[team] = dt end
          if not dt[u.id] then
            local seen = (S.satUntil and (S.satUntil[team] or 0) > S.t)
            if not seen then
              for _, r in ipairs(S.reveals or {}) do
                if r.team == team and r.untilT > S.t and r.detect and (r.x - u.x) ^ 2 + (r.z - u.z) ^ 2 <= r.r * r.r then seen = true break end
              end
            end
            if not seen then
              S.unitsNear(u.x, u.z, 130, function(v, d2)
                local vn = S.nations[v.owner]
                if vn and vn.team == team and not v.dead then
                  local th = vn.upg.thermal and 2 or 1
                  local r = D.DETECT * th
                  if v.def.detector then r = math.max(r, v.def.sight * (vn.upg.thermal and 1 or 0.7)) end
                  if d2 <= r * r then seen = true return true end
                end
                return false
              end)
            end
            if not seen then
              S.bldsNear(u.x, u.z, 100, function(b, d2)
                local bn = S.nations[b.owner]
                if bn and bn.team == team and not b.dead and b.rise <= 0 then
                  local r = (b.def.detect or D.DETECT) * (bn.upg.thermal and 1.25 or 1)
                  if d2 <= r * r then seen = true return true end
                end
                return false
              end)
            end
            if seen then dt[u.id] = true end
          end
        end
      end
    end
  end
  -- 这个单位这个盟看得见吗（视野里、没隐蔽或者被侦察到了）
  function S.seeUnit(team, u)
    if not S.visibleTo(team, u.x, u.z) then return false end
    if u.camo then
      local dt = S.detect[team]
      return dt ~= nil and dt[u.id] == true
    end
    return true
  end

  ---------------------------------------------------------------- 开一局

  -- cfg = { seed, nations = { { name, color, camo, camp = "west"（北约）/ "east"（华约）, team（默认 = 阵营；第八十四包起开局的是 "A" / "B"）, human = Player 或 nil,
  --   pname（真人的玩家名，结算表上写）, ai = { persona, level } 或 nil, start,
  --   gen = { mbt = 1～3, … }（各槽第几代装备，首都科技树 / 电脑按难度；nil = 老的一套）, perks = { credits, units, bld, inf, mlrs }（首都的出征加成） } ... }, clock }
  function S.newMatch(cfg)
    S.units, S.blds, S.occ, S.events = {}, {}, {}, {}
    S.ulist, S.blist = {}, {}
    S.vis, S.visStamp, S.explored = {}, {}, {}
    S.satUntil = {}
    -- 第六十七包：地雷、烟幕、无人机侦察、电子干扰、安放的炸药
    S.mines, S.smokes, S.reveals, S.jams, S.charges = {}, {}, {}, {}, {}
    S.detect = {}
    S.nextMine = 1
    S.nations = {}
    S.t, S.tickN = 0, 0
    S.nextU, S.nextB = 1, 1
    S.seed = cfg.seed or 1
    S.map = RM.new(S.seed)
    S.clock0 = cfg.clock or 15
    S.winner = nil
    for nid, c in ipairs(cfg.nations) do
      local st = S.map.starts[c.start or nid]
      S.nations[nid] = {
        id = nid, name = c.name, color = c.color or 1, camo = c.camo or 1, camp = c.camp or "west", team = c.team or c.camp or "west",
        human = c.human, pname = c.pname, ai = c.ai, start = c.start or nid, sx = st.x, sz = st.z,
        credits = D.START_CREDITS + ((c.perks and tonumber(c.perks.credits)) or 0), powProd = 0, powUse = 0, popUse = 0, popCap = 0, popDirty = true, powDirty = true,
        gen = c.gen, perks = c.perks or {}, bldK = 1 + ((c.perks and tonumber(c.perks.bld)) or 0),
        queues = { bld = {}, def = {}, inf = {}, veh = {}, air = {}, res = {} }, ready = { bld = nil, def = nil },
        support = {}, alertT = {}, upg = {}, cnt = {},
        stats = { built = 0, lost = 0, killed = 0, lostB = 0, killedB = 0, harvested = 0, oil = 0 },
        defeated = false, income = (c.ai and D.LEVEL[c.ai.level or "normal"].income) or 1, buildK = (c.ai and D.LEVEL[c.ai.level or "normal"].build) or 1,
      }
    end
    -- 中立：油井、城镇
    for _, o in ipairs(S.map.oils) do S.addBuilding(0, "oil", o.i0, o.j0, { instant = true }) end
    for _, c in ipairs(S.map.civs) do
      local b = S.addBuilding(0, "civ", c.i0, c.j0, { instant = true })
      if b then
        -- 城镇的楼不止 2 × 2：按地图给的大小重新占格
        b.civ = c
        b.w, b.d = c.w, c.d
        for j = c.j0, c.j0 + c.d - 1 do
          for i = c.i0, c.i0 + c.w - 1 do
            if D.inMap(i, j) then S.occ[S.map.idx(i, j)] = b.id end
          end
        end
        b.x, b.z = -HALF + (c.i0 + c.w / 2) * CELL, -HALF + (c.j0 + c.d / 2) * CELL
      end
    end
    -- 开局的人和车：建设车在高地中间，其余围着它
    for nid, n in pairs(S.nations) do
      local cx, cz = n.sx, n.sz
      local dir = S.map.starts[n.start].dirs[1]
      local yaw = math.atan2(-dir[1], -dir[2])
      -- 首都的出征加成：开局多给的单位（军营的步枪兵、先遣部队）排在后面，围成第二圈
      local list = table.clone(D.START_UNITS)
      for _, key in ipairs((n.perks and n.perks.units) or {}) do
        if D.U[key] and #list < 14 then list[#list + 1] = key end
      end
      local n1 = #D.START_UNITS
      for k, key in ipairs(list) do
        local a, r
        if k <= n1 then
          a = (k - 1) / n1 * math.pi * 2
          r = (k == 1) and 0 or 26
        else
          a = (k - n1 - 0.5) / math.max(1, #list - n1) * math.pi * 2
          r = 38
        end
        S.spawnUnit(nid, key, cx + math.cos(a) * r + dir[1] * 10, cz + math.sin(a) * r + dir[2] * 10, yaw)
      end
    end
    S.phase = "play"
    S.rebuildIndex()
    S.visionStep()
    if S.onMatchStart then S.onMatchStart(cfg) end
  end

  ---------------------------------------------------------------- 胜负

  function S.checkDefeat()
    for nid, n in pairs(S.nations) do
      if not n.defeated then
        local alive = false
        for _, b in pairs(S.blds) do
          if b.owner == nid and not b.def.wall then alive = true break end
        end
        if not alive then
          for _, u in pairs(S.units) do
            if u.owner == nid and u.def.deploys then alive = true break end
          end
        end
        if not alive then
          n.defeated = true
          n.defeatT = S.t
          S.ev({ k = "defeat", n = nid })
          -- 剩下的兵一个个炸掉（干净收场）
          local list = {}
          for _, u in pairs(S.units) do if u.owner == nid then list[#list + 1] = u end end
          for i, u in ipairs(list) do u.selfDestructAt = S.t + 0.5 + i * 0.15 end
        end
      end
    end
    -- 只剩一个盟没输：打完
    local teams = {}
    for _, n in pairs(S.nations) do
      if not n.defeated then teams[n.team] = true end
    end
    local cnt, last = 0, nil
    for t in pairs(teams) do cnt += 1 last = t end
    if cnt <= 1 and S.phase == "play" then
      S.phase = "over"
      S.winner = last
      S.overAt = S.t
      S.ev({ k = "over", team = last or 0 })
      if S.onMatchOver then S.onMatchOver(last) end
    end
  end

  ---------------------------------------------------------------- 一步

  local visAcc, defAcc = 0, 0
  function S.step(dt)
    if S.phase ~= "play" and S.phase ~= "over" then return end
    S.t += dt
    S.tickN += 1
    S.rebuildIndex()
    if S.pathStep then S.pathStep() end
    if S.econStep then S.econStep(dt) end
    if S.unitsStep then S.unitsStep(dt) end
    if S.combatStep then S.combatStep(dt) end
    if S.miscStep then S.miscStep(dt) end   -- 地雷、烟幕、炸药、拦截、到时间的效果（Combat.lua）
    if S.separate then S.separate(dt) end
    visAcc += dt
    if visAcc >= 0.5 then
      visAcc = 0
      S.visionStep()
    end
    if S.aiStep and S.phase == "play" then S.aiStep(dt) end
    defAcc += dt
    if defAcc >= 1 then
      defAcc = 0
      if S.phase == "play" then S.checkDefeat() end
    end
    -- 输了的国家剩下的兵
    for _, u in ipairs(S.ulist) do
      if u.selfDestructAt and S.t >= u.selfDestructAt and not u.dead then S.removeUnit(u, nil) end
    end
    if S.netStep then S.netStep(dt) end
    table.clear(S.events)
  end
  -- 测试用：快进
  function S.fastForward(sec)
    local n = floor(sec / D.TICK + 0.5)
    for _ = 1, n do S.step(D.TICK) end
  end
end

return Sim
