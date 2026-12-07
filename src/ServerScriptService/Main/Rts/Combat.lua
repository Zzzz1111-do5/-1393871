--!optimize 2
-- 建国（服务器）——开火、弹在飞、命中、伤害：
--   每个单位、防御建筑每半秒左右挑一次目标（打得动的、近的、正在打的优先；困难以上的电脑集火残血），炮塔转过去才打；
--   弹按速度飞（炮弹、子弹命中率看目标动没动；导弹必中；火箭炮瞄的是开火时的位置，散开）；
--   伤害 = 弹头 × 护甲；溅射只伤敌人；子母弹落地散成几颗小炸弹（位置按种子算，客户端算出来一样）
local Combat = {}

function Combat.init(S)
  local D, RM = S.D, S.RM
  local sqrt, abs, min, max, sin, cos, pi = math.sqrt, math.abs, math.min, math.max, math.sin, math.cos, math.pi
  local rad = math.rad
  local hash2 = RM.hash2
  local shots = {}
  S.shots = shots
  local rng = Random.new(1234)
  S.reseedRng = function(s) rng = Random.new(s) end

  local function armorOf(t)
    if t.def.w then return "bldg" end
    if t.def.air then
      if (t.alt or 0) < 1 then return "light" end
      return t.def.armor
    end
    return t.def.armor
  end
  S.armorOf = armorOf

  -- 这件武器能不能打这个目标
  local function canHit(w, t)
    if t.dead then return false end
    if t.def.w then
      return w.ground == true and not w.infOnly and D.mult(w.wh, "bldg") > 0 and not t.def.civ and t.owner ~= 0
    end
    local a = t.def.air
    if a and (t.alt or 0) >= 1 then
      if not w.air then return false end
      if w.air == "heli" and a ~= "heli" then return false end
      return true
    end
    if not w.ground then return false end
    if w.infOnly and t.def.armor ~= "inf" then return false end
    return D.mult(w.wh, armorOf(t)) > 0
  end
  S.canHit = canHit

  local function posY(o)
    if o.def.w then return o.y + 3 end
    return (o.gy or S.map.surfaceY(o.x, o.z)) + (o.alt or 0) + 1.2
  end

  -- 研究过的升级：伤害倍数（开火那一下按开火的国家算好记在弹上）
  function S.dmgMul(nid, w, src)
    local n = S.nations[nid]
    if not n then return 1 end
    local u = n.upg
    local m = 1
    if u.sabot and (w.key == "gun125" or w.key == "tgun") then m *= 1.2 end
    if u.tandem and w.wh == "atgm" then m *= 1.2 end
    if u.dpicm and (w.key == "mlrs" or w.key == "how" or w.key == "barrage") then m *= 1.2 end
    if u.datalink and src and src.def and src.def.air then m *= 1.2 end
    -- 首都科技树的装备代际：一代伤害低一点、三代高一点（只算单位打的，建筑、支援技能不算）
    if src and src.def and not src.def.w and n.gen and S.slotOfDef then
      local slot = S.slotOfDef(src.def)
      local g = slot and n.gen[slot]
      if g and D.GEN_DMG[g] then m *= D.GEN_DMG[g] end
    end
    return m
  end
  local function rangeOf(src, w, t)
    local r = w.range
    local n = S.nations[src.owner]
    if n then
      if n.upg.aesa and w.air then r *= 1.2 end
      if n.upg.dpicm and (w.key == "mlrs" or w.key == "how") then r *= 1.15 end
      if w.key == "mlrs" and n.perks and n.perks.mlrs then r *= 1 + n.perks.mlrs end   -- 首都科技「远程火箭」
    end
    -- 站在高处打低处：射程 +20%
    if not (src.def.air) and S.map.isHigh(src.x, src.z) and not (t.def.air) and not S.map.isHigh(t.x, t.z) then
      r *= (1 + D.HIGH_BONUS)
    end
    return r
  end
  S.rangeOf = rangeOf

  ---------------------------------------------------------------- 伤害

  local function hurt(t, amount, wh, byNid)
    if t.dead then return end
    local m = D.mult(wh, armorOf(t))
    local dmg = amount * m
    if dmg <= 0 then return end
    t.hp -= dmg
    t.hitT, t.hitBy = S.t, byNid
    if t.def.w then
      t.dirty = true
      if t.owner ~= 0 then S.alert(t.owner, "baseHit", t.x, t.z) end
    else
      if t.owner ~= 0 then S.alert(t.owner, "unitHit", t.x, t.z) end
    end
    if t.hp <= 0 then
      if t.def.oil then
        -- 油井打不坏：血打光了变回中立（谁的工程兵都能再占）
        local old = t.owner
        t.owner, t.hp, t.dirty, t.repairing = 0, t.def.hp, true, false
        if S.nations[old] then
          S.nations[old].popDirty, S.nations[old].powDirty = true, true
          S.alert(old, "lostBld", t.x, t.z)
        end
        S.ev({ k = "captured", id = t.id, n = 0, x = t.x, z = t.z })
      elseif t.def.w then S.removeBuilding(t, byNid) else S.removeUnit(t, byNid) end
    end
  end
  S.hurt = hurt

  -- 溅射：半径里的敌人（中心满伤、边上 30%），天上的不伤
  local function splash(x, z, r, dmg, wh, byNid, skip)
    S.unitsNear(x, z, r, function(u, d2)
      if u ~= skip and not u.dead and S.enemy(byNid, u.owner) and not (u.def.air and (u.alt or 0) >= 1) then
        local f = 1 - 0.7 * sqrt(d2) / r
        hurt(u, dmg * f, wh, byNid)
      end
      return false
    end)
    S.bldsNear(x, z, r, function(b, d2)
      if b ~= skip and not b.dead and S.enemy(byNid, b.owner) then
        local f = 1 - 0.7 * sqrt(d2) / r
        hurt(b, dmg * f, wh, byNid)
      end
      return false
    end)
  end
  S.splash = splash

  -- 子母弹散开的位置（客户端 RtsFx 用同一个算法画）
  function S.bomblets(w, x, z, seed)
    local out = {}
    local R = (w.splash or 8) * 1.5
    for b = 1, (w.cluster or 1) do
      local a = hash2(seed, b, 77) * 2 * pi
      local r = sqrt(hash2(seed, b + 100, 78)) * R
      out[b] = { x + cos(a) * r, z + sin(a) * r }
    end
    return out
  end

  ---------------------------------------------------------------- 开火

  local seedN = 0
  local function fire(src, isB, wi, w, t, ax, az)
    local sx, sz = src.x, src.z
    local tx, tz, ty
    if ax then tx, tz = ax, az ty = S.map.surfaceY(ax, az) else tx, tz, ty = t.x, t.z, posY(t) end
    local sy = isB and (src.y + 4) or posY(src)
    local dx, dz, dy = tx - sx, tz - sz, ty - sy
    local d = sqrt(dx * dx + dz * dz + dy * dy)
    local flight = d / w.spd
    if w.arc then flight *= 1.35 end
    flight = max(0.05, flight)
    local hit = true
    if t and w.acc < 1 and not t.def.w then
      local p = w.acc
      if t.moving then p *= 0.85 else p = min(1, p + 0.1) end
      hit = rng:NextNumber() < p
    end
    -- 火箭炮（散开）：瞄的点随机偏一点
    if w.scatter and w.arc and not ax then
      local a = rng:NextNumber() * 2 * pi
      local r = rng:NextNumber() * w.scatter * 0.6
      tx += cos(a) * r
      tz += sin(a) * r
      ty = S.map.surfaceY(tx, tz)
    end
    seedN = (seedN % 9000) + 1
    local s = { w = w, wk = w.key, by = src.owner, src = src, t = t, at = S.t + flight, x = tx, z = tz, y = ty, hit = hit, seed = seedN,
      homing = (w.proj == "atgm" or w.proj == "sam" or w.proj == "agm" or w.proj == "aam"), mul = S.dmgMul(src.owner, w, src) }
    shots[#shots + 1] = s
    S.ev({ k = "f", w = D.W_IDX[w.key], s = isB and -src.id or src.id, t = t and (t.def.w and -t.id or t.id) or 0,
      x = tx, y = ty, z = tz, f = flight, h = hit, sd = seedN, n = src.owner, sx = sx, sz = sz })
    return s
  end
  S.fire = fire

  -- 远处飞来的（支援技能）：从 (sx, sz) 打到 (tx, tz)
  function S.fireFrom(nid, w, sx, sz, tx, tz, delay)
    local ty = S.map.surfaceY(tx, tz)
    local sy = 60
    local d = sqrt((tx - sx) ^ 2 + (tz - sz) ^ 2 + (ty - sy) ^ 2)
    local flight = d / w.spd * 1.25
    seedN = (seedN % 9000) + 1
    local s = { w = w, wk = w.key, by = nid, src = nil, at = S.t + (delay or 0) + flight, x = tx, z = tz, y = ty, hit = false, seed = seedN, fireAt = S.t + (delay or 0),
      mul = S.dmgMul(nid, w, nil) }
    shots[#shots + 1] = s
    S.ev({ k = "f", w = D.W_IDX[w.key], s = 0, t = 0, x = tx, y = ty, z = tz, f = flight, h = false, sd = seedN, n = nid, sx = sx, sz = sz, sy = sy, dl = delay or 0 })
    return s
  end

  local function impact(s)
    local w = s.w
    local t = s.t
    local x, z = s.x, s.z
    if s.homing and t and not t.dead then x, z = t.x, t.z end
    local dmg = w.dmg * (s.mul or 1)
    if s.hit and t and not t.dead and canHit(w, t) then
      hurt(t, dmg, w.wh, s.by)
      if w.splash then splash(x, z, w.splash, dmg * 0.5, w.wh, s.by, t) end
    elseif w.cluster then
      for _, p in ipairs(S.bomblets(w, x, z, s.seed)) do
        splash(p[1], p[2], w.splash * 0.55, dmg, w.wh, s.by, nil)
      end
    elseif w.splash then
      splash(x, z, w.splash, dmg, w.wh, s.by, nil)
    elseif s.homing and t and t.dead then
      -- 目标先没了：导弹砸在原地
    end
  end

  ---------------------------------------------------------------- 挑目标

  -- 一个单位（或防御建筑）这件武器打 t 好不好：越小越好（−1 = 不行）
  local function score(src, w, t, d, cur)
    if not canHit(w, t) then return -1 end
    local m = D.mult(w.wh, armorOf(t))
    local sc = d / max(0.15, m)
    if t == cur then sc *= 0.6 end
    -- 会还手的先打
    if not t.def.w then
      local tw = t.def.weapons
      if #tw > 0 then sc *= 0.8 end
    else
      sc *= 1.6   -- 建筑放后面（除非手动下命令）
      if t.def.weapons then sc *= 0.5 end   -- 防御塔照打
    end
    local n = S.nations[src.owner]
    if n and n.ai and D.LEVEL[n.ai.level or "normal"].micro then
      sc *= 0.5 + 0.5 * (t.hp / (t.mhp or t.def.hp))   -- 集火残血
    end
    return sc
  end

  local function acquire(src, isB, radius)
    local best, bs = nil, 1e18
    local cur = src.target
    local team = S.nations[src.owner] and S.nations[src.owner].team
    local ws = src.def.weapons or {}
    local function consider(t, d)
      if not S.enemy(src.owner, t.owner) or t.dead then return end
      if team and not S.visibleTo(team, t.x, t.z) then return end
      for _, wk in ipairs(ws) do
        local w = D.W[wk]
        local sc = score(src, w, t, d, cur)
        if sc >= 0 and sc < bs then bs, best = sc, t end
      end
    end
    S.unitsNear(src.x, src.z, radius, function(u, d2)
      consider(u, sqrt(d2))
      return false
    end)
    S.bldsNear(src.x, src.z, radius, function(b, d2)
      if b.owner ~= 0 then consider(b, sqrt(d2)) end
      return false
    end)
    return best
  end

  ---------------------------------------------------------------- 瞄准、打

  -- 炮塔 / 车头转向目标；对准了返回 true
  local function aim(src, isB, t, dt)
    local want = S.yawTo(t.x - src.x, t.z - src.z)
    local def = src.def
    if def.turret then
      local diff
      src.tyaw, diff = S.turnTo(src.tyaw or src.yaw or 0, want, rad(def.tturn or 120), dt)
      return abs(diff) < 0.14
    end
    if isB then return true end
    if def.air == "heli" then
      return abs(S.wrap(want - src.yaw)) < 0.35
    end
    if def.air == "jet" then
      return abs(S.wrap(want - src.yaw)) < 0.6
    end
    -- 步兵：原地转身
    if not src.moving then src.yaw = want end
    return not src.moving
  end

  local function weaponsStep(src, isB, dt)
    local def = src.def
    local ws = def.weapons
    if not ws or #ws == 0 then return end
    local n = S.nations[src.owner]
    -- 建着的建筑不打；没电的防御塔打得慢
    local slow = 1
    if isB then
      if src.rise > 0 then return end
      if def.needPower and n and n.powUse > n.powProd then slow = 2 end
    end
    -- 选目标
    local o = src.order
    local forced = (not isB) and o and (o.k == "attack" or o.k == "sortie") and o.t and not o.t.dead and o.t or nil
    if forced then
      src.target = forced
    elseif S.t >= (src.scanAt or 0) then
      src.scanAt = S.t + 0.45 + ((src.id % 7) * 0.02)
      local r = max(def.rangeG or 0, def.rangeA or 0)
      if not isB then
        if S.map.isHigh(src.x, src.z) then r *= (1 + D.HIGH_BONUS) end
        -- 闲着、攻击移动：看得见的都算（够不着的会追 / 站住打）
        local idle = (o == nil) or (o.k == "move" and o.am) or o.k == "guard"
        if idle and not def.air and def.armor ~= "inf" or (idle and def.armor == "inf") then r = max(r, def.sight) end
        if def.air == "jet" then r = 0 end   -- 战机只打命令的目标
      end
      if r > 0 then
        local t = acquire(src, isB, r)
        src.target = t
        -- 闲着的地面单位：够不着就追一小段（Unit.lua）
        if not isB and t and o == nil and not def.air and not def.harvester and not def.engineer then
          local rng0 = t.def.air and def.rangeA or def.rangeG
          if rng0 > 0 and S.distTo(src.x, src.z, t) > rng0 then src.chase = t else src.chase = nil end
        end
      else
        src.target = nil
      end
    end
    local t = src.target
    if t and (t.dead or not S.enemy(src.owner, t.owner)) then src.target = nil t = nil end
    -- 沿着走（只动车头、炮塔不打的时候回正）
    if not t then
      if def.turret and not isB then src.tyaw = S.turnTo(src.tyaw or src.yaw, src.yaw, rad(def.tturn or 90) * 0.5, dt) end
      return
    end
    -- 移动中：没炮塔的（步兵、直升机除外）不打
    if not isB and src.moving and not def.turret and not def.air then
      local am = o and o.k == "move" and o.am
      if not am then return end
    end
    local aimed = aim(src, isB, t, dt)
    local d = S.distTo(src.x, src.z, t)
    for i, wk in ipairs(ws) do
      local w = D.W[wk]
      src.cd[i] = (src.cd[i] or 0) - dt
      if src.cd[i] <= 0 and canHit(w, t) then
        local rg = rangeOf(src, w, t)
        local inRange = d <= rg and d >= (w.minR or 0)
        local ammoOK = true
        if src.ammo then
          local slot = (t.def.air and (t.alt or 0) >= 1) and 2 or 1
          ammoOK = (w.ammo == nil) or ((src.ammo[slot] or 0) > 0 and ((slot == 2) == (w.air ~= nil)))
          if ammoOK and w.ammo then
            -- 用掉一发
            src.ammo[slot] -= 1
          end
        end
        if inRange and aimed and ammoOK then
          local salvo = w.salvo or 1
          if salvo > 1 then
            src.salvo[i] = salvo
            src.salvoAt = src.salvoAt or {}
            src.salvoAt[i] = S.t
            src.salvoT = src.salvoT or {}
            src.salvoT[i] = t
          else
            fire(src, isB, i, w, t)
          end
          src.cd[i] = w.rof * slow * (0.92 + rng:NextNumber() * 0.16)
          src.fireT = S.t
        elseif src.ammo and w.ammo and ammoOK then
          -- 没打成：把扣掉的那发还回去
          local slot = (t.def.air and (t.alt or 0) >= 1) and 2 or 1
          src.ammo[slot] += 1
        end
      end
      -- 一轮里剩下的几发（火箭炮、防空阵地）
      if (src.salvo[i] or 0) > 0 then
        local st = src.salvoT and src.salvoT[i]
        if src.salvoAt[i] <= S.t then
          if st and not st.dead then fire(src, isB, i, w, st) else fire(src, isB, i, w, nil, src.lastAimX or src.x, src.lastAimZ or src.z) end
          src.salvo[i] -= 1
          src.salvoAt[i] = S.t + (w.sgap or 0.15)
        end
      end
    end
    src.lastAimX, src.lastAimZ = t.x, t.z
  end

  function S.combatStep(dt)
    for _, u in ipairs(S.ulist) do
      if not u.dead then weaponsStep(u, false, dt) end
    end
    for _, b in ipairs(S.blist) do
      if not b.dead and b.def.weapons and b.owner ~= 0 then weaponsStep(b, true, dt) end
    end
    -- 飞到的弹
    local i = 1
    while i <= #shots do
      local s = shots[i]
      if S.t >= s.at then
        shots[i] = shots[#shots]
        shots[#shots] = nil
        impact(s)
      else
        i += 1
      end
    end
  end
end

return Combat
