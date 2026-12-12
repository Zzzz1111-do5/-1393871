--!optimize 2
-- 建国（服务器）——经济和生产：电力、人口、资金；生产队列（建筑造好了等摆、单位造好了从工厂出来）；
--   摆建筑的规则（地面平、没矿、没被占、离自己的建筑不远、敌人的车不挡）；卖、修；油井进账；矿慢慢长回来；支援技能「火箭炮齐射」
local Econ = {}

function Econ.init(S)
  local D = S.D
  local N, CELL = D.N, D.CELL
  local floor, max, min, sqrt, cos, sin, pi = math.floor, math.max, math.min, math.sqrt, math.cos, math.sin, math.pi
  local rng = Random.new(4321)

  ---------------------------------------------------------------- 电力、人口

  function S.recalc(n)
    local prod, use, cap = 0, 0, 0
    local day = D.isDay(S.clockNow())
    local cnt = {}
    for _, b in ipairs(S.blist) do
      if b.owner == n.id and not b.dead then
        local p = b.def.power or 0
        if b.rise <= 0 then
          -- 光伏只在白天发电
          if p > 0 and (b.def.fn ~= "solar" or day) then prod += p end
          cap += b.def.pop or 0
          cnt[b.key] = (cnt[b.key] or 0) + 1
        end
        if p < 0 then use -= p end
      end
    end
    n.cnt = cnt
    n.day = day
    n.powProd, n.powUse = prod, use
    n.popCap = min(D.POP_MAX, cap)
    local pu = 0
    for _, u in pairs(S.units) do
      if u.owner == n.id and not u.temp then pu += u.def.pop end   -- 支援技能叫来的飞机不占人口
    end
    n.popUse = pu
    n.popDirty, n.powDirty = false, false
  end
  function S.lowPower(n) return n.powUse > n.powProd end

  ---------------------------------------------------------------- 研究（升级）

  -- 血上限的倍数：复合装甲（车）、防弹插板（步兵）
  -- 血上限倍数：这一局研究的（插板、复合装甲）× 首都的（装备代际、单兵装备）
  local function slotOfDef(def)
    local slot = string.match(def.model or "", "^%a+:(%a+)$")
    if slot == "mbt" or slot == "ifv" or slot == "spaa" or slot == "heli" or slot == "jet" then return slot end
    return nil
  end
  S.slotOfDef = slotOfDef
  function S.hpMul(n, def)
    if not n then return 1 end
    local m = 1
    if def.armor == "inf" then
      if n.upg.plates then m = 1.25 end
      m *= 1 + ((n.perks and n.perks.inf) or 0)
    elseif (def.armor == "light" or def.armor == "heavy") and n.upg.armor then
      m = 1.25
    end
    local slot = slotOfDef(def)
    local g = slot and n.gen and n.gen[slot]
    if g and D.GEN_HP[g] then m *= D.GEN_HP[g] end
    return m
  end
  local function applyUpgrade(n, key)
    if n.upg[key] then return end
    n.upg[key] = true
    -- 已经在场上的也加
    if key == "armor" or key == "plates" then
      for _, u in pairs(S.units) do
        if u.owner == n.id then
          local want = u.def.hp * S.hpMul(n, u.def)
          if want > u.mhp then
            u.hp = u.hp * want / u.mhp
            u.mhp = want
          end
        end
      end
    end
    S.ev({ k = "researched", n = n.id, r = key })
    S.alert(n.id, "researched")
  end
  S.applyUpgrade = applyUpgrade

  ---------------------------------------------------------------- 摆建筑

  -- 两个矩形（格）之间隔几格（切比雪夫）
  local function rectGap(ai0, aj0, ai1, aj1, bi0, bj0, bi1, bj1)
    local dx = max(0, ai0 - bi1 - 1, bi0 - ai1 - 1)
    local dz = max(0, aj0 - bj1 - 1, bj0 - aj1 - 1)
    return max(dx, dz)
  end
  -- opts.free：不看离建筑多远（建设车展开）；opts.ignore：不算这个单位挡路
  function S.canPlace(nid, key, i0, j0, opts)
    local def = D.B[key]
    local m = S.map
    if not def or not m then return false, "bad" end
    local w, d = def.w, def.d
    if i0 < 2 or j0 < 2 or i0 + w > N - 2 or j0 + d > N - 2 then return false, "edge" end
    local lo, hi = 1e9, -1e9
    for j = j0, j0 + d - 1 do
      for i = i0, i0 + w - 1 do
        local k = j * N + i + 1
        if m.pass[k] ~= 1 or m.kind[k] ~= 0 then return false, "terrain" end
        if m.oreMax[k] > 0 and m.ore[k] > 0 then return false, "ore" end
        if S.occ[k] then return false, "occupied" end
        local h = m.cellH[k]
        if h < lo then lo = h end
        if h > hi then hi = h end
      end
    end
    if hi - lo > 4.5 then return false, "slope" end
    -- 敌人的地面单位挡着不让摆（自己的会让开）
    local x0, z0 = -D.HALF + i0 * CELL, -D.HALF + j0 * CELL
    local x1, z1 = x0 + w * CELL, z0 + d * CELL
    local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    local blocked = false
    S.unitsNear(cx, cz, max(w, d) * CELL, function(u)
      if u ~= (opts and opts.ignore) and not u.def.air and u.owner ~= nid then
        local r = u.def.radius
        if u.x > x0 - r and u.x < x1 + r and u.z > z0 - r and u.z < z1 + r then blocked = true return true end
      end
      return false
    end)
    if blocked then return false, "units" end
    if not (opts and opts.free) then
      local near = false
      for _, b in ipairs(S.blist) do
        if b.owner == nid and not b.dead and (not b.def.wall or def.wall) and b.key ~= "oil" then
          local bw, bd = b.w or b.def.w, b.d or b.def.d
          if rectGap(i0, j0, i0 + w - 1, j0 + d - 1, b.i0, b.j0, b.i0 + bw - 1, b.j0 + bd - 1) <= D.BUILD_RANGE then near = true break end
        end
      end
      if not near then return false, "far" end
    end
    return true
  end

  -- 摆下以后：压在底下的自己的单位挪出去
  local function pushOut(b)
    local def = b.def
    local x0, z0 = -D.HALF + b.i0 * CELL, -D.HALF + b.j0 * CELL
    local x1, z1 = x0 + def.w * CELL, z0 + def.d * CELL
    for _, u in pairs(S.units) do
      if not u.def.air and not u.inside and u.x > x0 - 1 and u.x < x1 + 1 and u.z > z0 - 1 and u.z < z1 + 1 then
        local i, j = D.toCell(u.x, u.z)
        local ni, nj = S.nearestFree(i, j, nil, 8)
        if ni then u.x, u.z = D.cellCenter(ni, nj) end
        u.path = nil
      end
    end
  end

  function S.place(nid, key, i0, j0)
    local n = S.nations[nid]
    local def = D.B[key]
    if not n or not def or n.defeated then return false end
    if def.wall then
      if not S.unlocked(nid, key) then return false end
      if n.credits < def.cost then S.alert(nid, "noCash") return false end
      local ok, why = S.canPlace(nid, key, i0, j0)
      if not ok then return false, why end
      n.credits -= def.cost
      local b = S.addBuilding(nid, key, i0, j0)
      if b then b.rise = 0.8 pushOut(b) end
      return true
    end
    local q = n.queues[def.cat]
    local head = q and q[1]
    if not head or head.key ~= key or not head.ready then return false, "notReady" end
    local ok, why = S.canPlace(nid, key, i0, j0)
    if not ok then return false, why end
    table.remove(q, 1)
    local b = S.addBuilding(nid, key, i0, j0)
    if b then
      pushOut(b)
      if def.freeUnit then b.freeUnit = def.freeUnit end
      S.ev({ k = "placed", n = nid, id = b.id })
    end
    return b ~= nil
  end

  ---------------------------------------------------------------- 生产队列

  local MAXQ = 10
  function S.queueCount(n, cat)
    return #n.queues[cat]
  end
  -- 排一个（count 个）
  function S.enqueue(nid, key, count)
    local n = S.nations[nid]
    if not n or n.defeated then return false end
    local cat = D.catOf(key)
    if not cat or not n.queues[cat] then return false end
    local ok, need = S.unlocked(nid, key)
    if not ok then return false, need end
    local def = D.U[key] or D.B[key] or D.R[key]
    if def.wall then return false end
    local q = n.queues[cat]
    if D.R[key] then
      -- 研究：研究过的、排着的不再排
      if n.upg[key] then return false end
      for _, it in ipairs(q) do if it.key == key then return false end end
      count = 1
    end
    count = math.clamp(math.floor(count or 1), 1, MAXQ)
    local added = 0
    for _ = 1, count do
      if #q >= ((cat == "bld" or cat == "def" or cat == "res") and 3 or MAXQ) then break end
      q[#q + 1] = { key = key, prog = 0, paid = 0, ready = false }
      added += 1
    end
    return added > 0
  end
  -- 撤一个：先撤队尾同类的（没开始的不花钱），都没有就撤正在造的（退已经花的钱）
  function S.dequeue(nid, key)
    local n = S.nations[nid]
    if not n then return false end
    local cat = D.catOf(key)
    local q = cat and n.queues[cat]
    if not q then return false end
    for i = #q, 1, -1 do
      if q[i].key == key then
        local it = table.remove(q, i)
        n.credits += it.paid
        return true
      end
    end
    return false
  end

  -- 从哪座建筑出来（那一类的工厂里挑：标了「主」的、没有就第一座）
  local function producer(n, key)
    local def = D.U[key]
    local best = nil
    for _, b in ipairs(S.blist) do
      if b.owner == n.id and not b.dead and b.key == def.from and b.rise <= 0 then
        if def.air == "jet" then
          -- 机场要有空的停机位
          local free = false
          for k = 1, b.def.pads do
            local o = b.padUse[k]
            if not o or not S.units[o] then free = true end
          end
          if free and (not best or b.primary) then best = b end
        elseif not best or b.primary then
          best = b
        end
      end
    end
    return best
  end
  S.producer = producer
  -- 同类工厂有几座（多一座快 40%，最多快到 2.2 倍）
  local function factoryBoost(n, from)
    local c = 0
    for _, b in ipairs(S.blist) do
      if b.owner == n.id and b.key == from and not b.dead and b.rise <= 0 then c += 1 end
    end
    return min(2.2, 1 + 0.4 * max(0, c - 1))
  end

  local function prodStep(n, dt)
    local low = S.lowPower(n)
    for cat, q in pairs(n.queues) do
      local it = q[1]
      if it then
        local def = D.U[it.key] or D.B[it.key] or D.R[it.key]
        -- 造它的建筑被拆了：暂停（不退钱，建回来接着造）
        local okU = S.unlocked(n.id, it.key)
        if not it.ready and okU then
          local speed = n.buildK * (low and 0.5 or 1)
          if D.U[it.key] then speed *= factoryBoost(n, def.from) end
          if D.B[it.key] then speed *= n.bldK or 1 end   -- 首都科技「快速建造」
          if D.R[it.key] then speed *= 1 + 0.3 * min(2, (n.cnt and n.cnt.university) or 0) end   -- 大学：研究快
          local dp = dt / max(0.5, def.time) * speed
          if it.prog + dp > 1 then dp = 1 - it.prog end
          local cost = def.cost * dp
          if n.credits < cost then
            -- 钱不够：能付多少付多少
            if n.credits > 0.01 then
              dp = n.credits / def.cost
              cost = n.credits
            else
              dp, cost = 0, 0
              S.alert(n.id, "noCash")
            end
          end
          n.credits -= cost
          it.paid += cost
          it.prog += dp
          if it.prog >= 0.9999 then
            it.prog = 1
            it.ready = true
            if D.B[it.key] then S.alert(n.id, "bldReady") end
          end
        end
        -- 研究完了：全国生效
        if it.ready and D.R[it.key] then
          table.remove(q, 1)
          applyUpgrade(n, it.key)
        end
        -- 单位造好了：从工厂出来（人口满了等着）
        if it.ready and D.U[it.key] then
          if n.popUse + def.pop > n.popCap then
            S.alert(n.id, "popCap")
          else
            local b = producer(n, it.key)
            if b then
              local u = S.spawnFromBuilding(b, it.key)
              if u then
                table.remove(q, 1)
                n.popUse += def.pop
                S.ev({ k = "trained", n = n.id, id = u.id, u = D.U_IDX[it.key] })
              end
            end
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 卖、修

  function S.sell(nid, b)
    if not b or b.dead or b.owner ~= nid or b.def.oil or b.def.civ then return false end
    local n = S.nations[nid]
    local back = floor(b.def.cost * D.SELL_BACK * (b.hp / b.def.hp))
    n.credits += back
    S.ev({ k = "sold", n = nid, id = b.id, a = back })
    S.removeBuilding(b, nil, true)
    return true
  end
  function S.setRepair(nid, b, on)
    if not b or b.dead or b.owner ~= nid then return false end
    if on == nil then on = not b.repairing end
    b.repairing = on and b.hp < b.def.hp
    b.dirty = true
    return true
  end
  function S.setPrimary(nid, b)
    if not b or b.dead or b.owner ~= nid or not b.def.makes then return false end
    for _, o in ipairs(S.blist) do
      if o.owner == nid and o.key == b.key then o.primary = false o.dirty = true end
    end
    b.primary = true
    b.dirty = true
    return true
  end
  function S.setRally(nid, b, x, z)
    if not b or b.dead or b.owner ~= nid or not b.def.makes then return false end
    b.rally = { x = x, z = z }
    b.dirty = true
    return true
  end

  ---------------------------------------------------------------- 支援技能

  function S.supportReady(n, which)
    local sp = D.SUPPORT[which]
    if not sp then return false end
    if not S.has(n.id, sp.from) then return false end
    local at = n.support[which]
    return at ~= nil and S.t >= at
  end
  function S.useSupport(nid, which, x, z)
    local n = S.nations[nid]
    local sp = D.SUPPORT[which]
    if not n or not sp or n.defeated or not S.supportReady(n, which) then return false end
    n.support[which] = S.t + sp.cd
    -- 侦察卫星：全图看得见一阵
    if which == "satellite" then
      S.satUntil[n.team] = S.t + sp.dur
      S.ev({ k = "support", n = nid, w = which, x = x, z = z })
      return true
    end
    -- 无人机侦察（雷达站）：一片地方看得见（隐蔽的也看得见）
    if which == "drone" then
      S.reveals[#S.reveals + 1] = { team = n.team, x = x, z = z, r = sp.r, untilT = S.t + sp.dur, detect = true }
      S.ev({ k = "reveal", x = x, z = z, r = sp.r, d = sp.dur, n = nid, team = n.team, big = 1 })
      S.ev({ k = "support", n = nid, w = which, x = x, z = z })
      return true
    end
    -- 电子干扰（电子战中心）：一片地方敌人的防御塔不打、导弹打不出去、近防炮不拦
    if which == "jam" then
      S.jams[#S.jams + 1] = { owner = nid, x = x, z = z, r = sp.r, untilT = S.t + sp.dur }
      S.ev({ k = "jam", x = x, z = z, r = sp.r, d = sp.dur, n = nid })
      S.ev({ k = "support", n = nid, w = which, x = x, z = z })
      for oid in pairs(S.nations) do
        if S.enemy(nid, oid) then
          local hit = false
          S.bldsNear(x, z, sp.r, function(b) if b.owner == oid then hit = true return true end return false end)
          if hit then S.alert(oid, "jammed", x, z) end
        end
      end
      return true
    end
    -- 机降突击（直升机坪）：运输直升机从坪上起飞，载 6 名步兵飞过去落地放人，再飞回去（收走）
    if which == "paradrop" then
      local pad = nil
      for _, b in ipairs(S.blist) do
        if b.owner == nid and b.key == sp.from and not b.dead and b.rise <= 0 then pad = b break end
      end
      if not pad then n.support[which] = S.t return false end
      local h = S.spawnUnit(nid, "theli", pad.x, pad.z, 0)
      if not h then return false end
      h.temp = { kind = "drop", hx = pad.x, hz = pad.z }
      h.alt = 2
      for _, key in ipairs(sp.squad) do
        local p = S.spawnUnit(nid, key, pad.x, pad.z, 0)
        if p then
          p.inside = h
          h.cargo[#h.cargo + 1] = p
        end
      end
      local lx, lz = x, z
      do
        local i, j = D.toCell(x, z)
        local ni, nj = S.nearestFree(i, j, nil, 8)
        if ni then lx, lz = D.cellCenter(ni, nj) end
      end
      S.setOrder(h, { k = "drop", x = lx, z = lz })
      S.ev({ k = "support", n = nid, w = which, x = x, z = z })
      return true
    end
    -- 地毯轰炸（机场）：轰炸机从自己老家那边的地图边飞进来，沿航线（老家 → 目标）丢一串炸弹，飞出对面的地图边
    if which == "bomber" then
      local bx, bz = n.sx, n.sz
      local dx, dz = x - bx, z - bz
      local L = sqrt(dx * dx + dz * dz)
      if L < 1 then dx, dz, L = 0, 1, 1 end
      dx, dz = dx / L, dz / L
      -- 起点：从目标往回退到地图边
      local lim = D.HALF - 14
      local back = 0
      while back < 3000 do
        local px, pz = x - dx * (back + 20), z - dz * (back + 20)
        if math.abs(px) > lim or math.abs(pz) > lim then break end
        back += 20
      end
      local sx, sz = x - dx * back, z - dz * back
      local u = S.spawnUnit(nid, "bomber", sx, sz, 0)
      if not u then return false end
      u.temp = { kind = "bomber", tx = x, tz = z, dx = dx, dz = dz, n = sp.bombs, gap = sp.gap, di = 1 }
      u.yaw = S.yawTo(dx, dz)
      S.ev({ k = "support", n = nid, w = which, x = x, z = z })
      for oid in pairs(S.nations) do
        if S.enemy(nid, oid) then S.alert(oid, "bomberWarn", x, z) end
      end
      return true
    end
    local w = D.W[sp.weapon]
    -- 战术导弹：从发射井竖着打上去、落在点的那里
    if which == "missile" then
      local sx, sz = n.sx, n.sz
      for _, b in ipairs(S.blist) do
        if b.owner == nid and b.key == "silo" and not b.dead then sx, sz = b.x, b.z break end
      end
      S.fireFrom(nid, w, sx, sz, x, z, 1.2)
      S.ev({ k = "support", n = nid, w = which, x = x, z = z })
      for oid in pairs(S.nations) do
        if S.enemy(nid, oid) then S.alert(oid, "nukeWarn", x, z) end
      end
      return true
    end
    -- 从自己的指挥中心后面打出去
    local sx, sz = n.sx, n.sz
    for _, b in ipairs(S.blist) do
      if b.owner == nid and b.key == sp.from and not b.dead then sx, sz = b.x, b.z - 10 break end
    end
    for k = 1, w.salvo do
      local a = rng:NextNumber() * 2 * pi
      local r = sqrt(rng:NextNumber()) * w.scatter
      S.fireFrom(nid, w, sx + (k % 4 - 1.5) * 3, sz, x + cos(a) * r, z + sin(a) * r, (k - 1) * w.sgap)
    end
    S.ev({ k = "support", n = nid, w = which, x = x, z = z })
    -- 被打的那一方：「火箭弹来袭」
    for oid, o in pairs(S.nations) do
      if S.enemy(nid, oid) then
        local hit = false
        S.unitsNear(x, z, 70, function(u) if u.owner == oid then hit = true return true end return false end)
        if not hit then S.bldsNear(x, z, 70, function(b) if b.owner == oid then hit = true return true end return false end) end
        if hit then S.alert(oid, "incoming", x, z) end
      end
    end
    return true
  end

  ---------------------------------------------------------------- 每一步

  -- 核电站被炸：殉爆（炸一大片，自己的、别人的都炸）
  S.onBuildingRemoved = function(b, killer)
    if b.key == "nuclear" and killer then
      local w = D.W.meltdown
      S.ev({ k = "meltdown", x = b.x, z = b.z, y = b.y })
      S.unitsNear(b.x, b.z, w.splash, function(u, d2)
        if not u.dead then S.hurt(u, w.dmg * (1 - 0.7 * math.sqrt(d2) / w.splash), w.wh, killer) end
        return false
      end)
      S.bldsNear(b.x, b.z, w.splash, function(o, d2)
        if o ~= b and not o.dead and o.owner ~= 0 then S.hurt(o, w.dmg * (1 - 0.7 * math.sqrt(d2) / w.splash), w.wh, killer) end
        return false
      end)
    end
  end

  local regrowAcc, slowAcc = 0, 0
  function S.econStep(dt)
    for _, n in pairs(S.nations) do
      if n.popDirty or n.powDirty then S.recalc(n) end
    end
    -- 建筑：建起来、送车、修、油井
    for _, b in ipairs(S.blist) do
      if not b.dead then
        if b.rise > 0 then
          b.rise -= dt
          if b.rise <= 0 then
            b.rise = 0
            b.dirty = true
            local n = S.nations[b.owner]
            if n then n.popDirty, n.powDirty = true, true end
          end
        end
        if b.rise <= 0 and b.freeUnit then
          local key = b.freeUnit
          b.freeUnit = nil
          local x, z = S.dockOf(b)
          local u = S.spawnUnit(b.owner, key, x, z + 4, 0)
          if u and u.harv then u.harv.state = "find" end
        end
        local n = S.nations[b.owner]
        if n and b.repairing then
          local heal = b.def.hp * D.REPAIR_RATE * dt
          local cost = b.def.cost * D.REPAIR_COST * (heal / b.def.hp)
          if b.hp >= b.def.hp then
            b.repairing = false
            b.dirty = true
          elseif n.credits >= cost then
            n.credits -= cost
            b.hp = min(b.def.hp, b.hp + heal)
            b.dirty = true
          else
            b.repairing = false
            b.dirty = true
          end
        end
        if n and b.def.oil and b.owner ~= 0 then
          local a = D.OIL_INCOME * dt * n.income * (1 + 0.5 * min(2, (n.cnt and n.cnt.oilplant) or 0))
          n.credits += a
          n.stats.oil += a
        end
      end
    end
    for _, n in pairs(S.nations) do
      if not n.defeated then prodStep(n, dt) end
      if n.popDirty or n.powDirty then S.recalc(n) end
    end
    -- 半秒一次：支援技能开放、天亮天黑重算电、商业区收税、银行利息、医院 / 维修厂回血
    slowAcc += dt
    if slowAcc >= 0.5 then
      local st = slowAcc
      slowAcc = 0
      local day = D.isDay(S.clockNow())
      for _, n in pairs(S.nations) do
        if not n.defeated then
          local cnt = n.cnt or {}
          for k, sp in pairs(D.SUPPORT) do
            if n.support[k] == nil and (cnt[sp.from] or 0) > 0 then n.support[k] = S.t + sp.first end
          end
          if n.day ~= day then n.powDirty = true end
          local tax = D.TAX * n.popUse * min(3, cnt.market or 0) * n.income * st
          if tax > 0 then n.credits += tax n.stats.tax = (n.stats.tax or 0) + tax end
          if (cnt.bank or 0) > 0 then
            local it = min(25, n.credits * D.BANK_RATE) * st
            n.credits += it
            n.stats.tax = (n.stats.tax or 0) + it
          end
        end
      end
      for _, b in ipairs(S.blist) do
        local fn = b.def.fn
        if (fn == "heal" or fn == "repair") and not b.dead and b.rise <= 0 and b.owner ~= 0 then
          local n = S.nations[b.owner]
          local lowP = n and S.lowPower(n)
          local R = (fn == "heal") and D.HEAL_R or D.FIX_R
          S.unitsNear(b.x, b.z, R, function(u)
            if u.owner == b.owner and not u.dead and u.hp < (u.mhp or u.def.hp) then
              if fn == "heal" and u.def.armor == "inf" then
                u.hp = min(u.mhp or u.def.hp, u.hp + D.HEAL_INF * st * (lowP and 0.5 or 1))
              elseif fn == "repair" and u.def.armor ~= "inf" and (u.alt or 0) < 30 then
                local mh = u.mhp or u.def.hp
                local heal = mh * D.FIX_VEH * st * (lowP and 0.5 or 1)
                local cost = u.def.cost * 0.25 * heal / mh
                if n and n.credits >= cost then
                  n.credits -= cost
                  u.hp = min(mh, u.hp + heal)
                end
              end
            end
            return false
          end)
        end
      end
      -- 第六十七包：医护兵（附近步兵回血，不叠加）、三星老兵自己回血、研究「战地救护」的步兵不挨打时回血
      local healed = {}
      for _, m in ipairs(S.ulist) do
        local md = m.def.medic
        if md and not m.dead and not m.inside then
          S.unitsNear(m.x, m.z, md.r, function(u)
            if u.owner == m.owner and not u.dead and u.def.armor == "inf" and not healed[u.id] and u.hp < (u.mhp or u.def.hp) then
              healed[u.id] = true
              u.hp = min(u.mhp or u.def.hp, u.hp + md.hp * st)
            end
            return false
          end)
        end
      end
      for _, u in ipairs(S.ulist) do
        if not u.dead and u.hp < (u.mhp or u.def.hp) and S.t - (u.hitT or -99) > 5 then
          local mh = u.mhp or u.def.hp
          if (u.rank or 0) >= 3 then u.hp = min(mh, u.hp + mh * D.RANK.regen * st) end
          local n = S.nations[u.owner]
          if n and n.upg.fieldmed and u.def.armor == "inf" then u.hp = min(mh, u.hp + 1.5 * st) end
        end
      end
    end
    -- 矿长回来（两秒一次）
    regrowAcc += dt
    if regrowAcc >= 2 then
      regrowAcc = 0
      local m = S.map
      for _, f in ipairs(m.fields) do
        for _, k in ipairs(f.cells) do
          local o, mx = m.ore[k], m.oreMax[k]
          if o < mx then
            local before = floor(o / mx * 4)
            m.ore[k] = min(mx, o + D.ORE_REGROW * 2)
            if floor(m.ore[k] / mx * 4) ~= before then S.oreDirty[k] = true end
          end
        end
      end
    end
  end
end

return Econ
