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
    if t.dead or t.inside then return false end
    if t.def.w then
      return w.ground == true and not w.infOnly and D.mult(w.wh, "bldg") > 0 and not t.def.civ and t.owner ~= 0
    end
    local a = t.def.air
    if a and (t.alt or 0) >= 1 then
      if not w.air then return false end
      -- 只打直升机的（机枪、机关炮）：够不着战机、飞得高的无人机、轰炸机
      if w.air == "heli" and (a ~= "heli" or t.def.high) then return false end
      return true
    end
    if not w.ground then return false end
    if w.infOnly and t.def.armor ~= "inf" then return false end
    return D.mult(w.wh, armorOf(t)) > 0
  end
  S.canHit = canHit

  ---------------------------------------------------------------- 烟幕、电子干扰（第六十七包）

  -- 在哪一团烟里（返回那团烟）
  local function smokeAt(x, z)
    for _, s in ipairs(S.smokes or {}) do
      if s.untilT > S.t and (s.x - x) ^ 2 + (s.z - z) ^ 2 <= s.r * s.r then return s end
    end
    return nil
  end
  S.smokeAt = smokeAt
  -- 直瞄武器（不是曲射的）从烟外面打不着烟里面的
  local function smokeBlocks(src, w, t)
    if w.arc or t.def.w or (t.def.air and (t.alt or 0) >= 1) then return false end
    local s = smokeAt(t.x, t.z)
    if not s then return false end
    return smokeAt(src.x, src.z) ~= s
  end
  -- 被电子干扰了吗（干扰别人的那一方不算）
  local function jammed(x, z, nid)
    for _, j in ipairs(S.jams or {}) do
      if j.untilT > S.t and S.enemy(j.owner, nid) and (j.x - x) ^ 2 + (j.z - z) ^ 2 <= j.r * j.r then return true end
    end
    return false
  end
  S.jammed = jammed
  local function guided(w) return w.proj == "atgm" or w.proj == "sam" or w.proj == "agm" or w.proj == "aam" end

  ---------------------------------------------------------------- 老兵（第六十七包）

  -- 升到 rank 星：血上限、现在的血按比例涨；silent = 不发「晋升」（研究「实战训练」出厂就是一星）
  function S.setRank(u, rank, silent)
    rank = math.clamp(rank, 0, 3)
    if rank <= (u.rank or 0) then return end
    local old = u.rank or 0
    u.rank = rank
    u.xp = math.max(u.xp or 0, D.rankNeed(u.def, rank))
    local k = (1 + D.RANK.hp * rank) / (1 + D.RANK.hp * old)
    u.mhp *= k
    u.hp *= k
    if not silent then S.ev({ k = "rank", id = u.id, r = rank, n = u.owner, x = u.x, z = u.z }) end
  end
  local function giveXp(src, victim)
    if not src or src.dead or src.def.w or not victim then return end
    local v = victim.def.w and (victim.def.cost * 0.5) or victim.def.cost
    src.xp = (src.xp or 0) + max(40, v)
    local r = src.rank or 0
    while r < 3 and src.xp >= D.rankNeed(src.def, r + 1) do r += 1 end
    if r > (src.rank or 0) then S.setRank(src, r) end
  end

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
    if u.guided and w.arc then m *= 1.1 end   -- 研究「精确制导炮弹」
    -- 首都科技树的装备代际：一代伤害低一点、三代高一点（只算单位打的，建筑、支援技能不算）
    if src and src.def and not src.def.w and n.gen and S.slotOfDef then
      local slot = S.slotOfDef(src.def)
      local g = slot and n.gen[slot]
      if g and D.GEN_DMG[g] then m *= D.GEN_DMG[g] end
    end
    -- 老兵：一星伤害 +10%
    if src and src.rank and src.rank > 0 and not src.def.w then m *= 1 + D.RANK.dmg * src.rank end
    return m
  end
  local function rangeOf(src, w, t)
    local r = w.range
    local n = S.nations[src.owner]
    if n then
      if n.upg.aesa and w.air then r *= 1.2 end
      if n.upg.dpicm and (w.key == "mlrs" or w.key == "how" or w.key == "spg") then r *= 1.15 end
      if n.upg.lrm and (w.proj == "sam" or w.proj == "atgm") then r *= 1.15 end   -- 研究「增程导弹」
      if w.key == "mlrs" and n.perks and n.perks.mlrs then r *= 1 + n.perks.mlrs end   -- 首都科技「远程火箭」
    end
    -- 碉堡里的步兵：射程 +20%
    if src.inside then r *= D.GARRISON_K end
    -- 站在高处打低处：射程 +20%
    if not (src.def.air) and S.map.isHigh(src.x, src.z) and not (t.def.air) and not S.map.isHigh(t.x, t.z) then
      r *= (1 + D.HIGH_BONUS)
    end
    return r
  end
  S.rangeOf = rangeOf

  ---------------------------------------------------------------- 伤害

  -- src：打的那个单位（老兵经验算给它）；sup：压制几秒（机枪打中步兵）
  local function hurt(t, amount, wh, byNid, src, sup)
    if t.dead then return end
    local m = D.mult(wh, armorOf(t))
    local dmg = amount * m
    if dmg <= 0 then return end
    local tn = S.nations[t.owner]
    if tn and not t.def.w then
      local veh = (t.def.armor == "light" or t.def.armor == "heavy") and not t.def.air
      if tn.upg.era and veh and wh == "atgm" then dmg *= 0.75 end   -- 研究「反应装甲」
      if tn.upg.ecm and t.def.air and wh == "aa" then dmg *= 0.75 end   -- 研究「电子对抗」
    end
    if sup and t.def.armor == "inf" and not t.def.w then t.supUntil = S.t + sup end
    t.hp -= dmg
    t.hitT, t.hitBy = S.t, byNid
    if t.hp <= 0 and src then giveXp(src, t) end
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
  local function splash(x, z, r, dmg, wh, byNid, skip, src)
    S.unitsNear(x, z, r, function(u, d2)
      if u ~= skip and not u.dead and S.enemy(byNid, u.owner) and not (u.def.air and (u.alt or 0) >= 1) then
        local f = 1 - 0.7 * sqrt(d2) / r
        hurt(u, dmg * f, wh, byNid, src)
      end
      return false
    end)
    S.bldsNear(x, z, r, function(b, d2)
      if b ~= skip and not b.dead and S.enemy(byNid, b.owner) then
        local f = 1 - 0.7 * sqrt(d2) / r
        hurt(b, dmg * f, wh, byNid, src)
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
    -- 火箭炮、火炮（散开）：瞄的点随机偏一点（研究「精确制导炮弹」偏一半）；对地面开炮也一样散
    if w.scatter and w.arc then
      local n = S.nations[src.owner]
      local k = (n and n.upg.guided) and 0.5 or 1
      local a = rng:NextNumber() * 2 * pi
      local r = rng:NextNumber() * w.scatter * 0.6 * k
      tx += cos(a) * r
      tz += sin(a) * r
      ty = S.map.surfaceY(tx, tz)
    end
    seedN = (seedN % 9000) + 1
    local s = { w = w, wk = w.key, by = src.owner, src = src, t = t, at = S.t + flight, x = tx, z = tz, y = ty, hit = hit, seed = seedN,
      homing = guided(w), mul = S.dmgMul(src.owner, w, src), t0 = S.t, sx = sx, sz = sz }
    shots[#shots + 1] = s
    S.ev({ k = "f", w = D.W_IDX[w.key], s = isB and -src.id or src.id, t = t and (t.def.w and -t.id or t.id) or 0,
      x = tx, y = ty, z = tz, f = flight, h = hit, sd = seedN, n = src.owner, sx = sx, sz = sz })
    return s
  end
  S.fire = fire

  -- 远处飞来的（支援技能）：从 (sx, sz) 打到 (tx, tz)；absY：从多高丢下来（轰炸机的炸弹，世界坐标）
  function S.fireFrom(nid, w, sx, sz, tx, tz, delay, absY)
    local ty = S.map.surfaceY(tx, tz)
    local sy = absY or 60
    local d = sqrt((tx - sx) ^ 2 + (tz - sz) ^ 2 + (ty - sy) ^ 2)
    local flight = d / w.spd * 1.25
    seedN = (seedN % 9000) + 1
    local s = { w = w, wk = w.key, by = nid, src = nil, at = S.t + (delay or 0) + flight, x = tx, z = tz, y = ty, hit = false, seed = seedN, fireAt = S.t + (delay or 0),
      mul = S.dmgMul(nid, w, nil), t0 = S.t + (delay or 0), sx = sx, sz = sz }
    shots[#shots + 1] = s
    S.ev({ k = "f", w = D.W_IDX[w.key], s = 0, t = 0, x = tx, y = ty, z = tz, f = flight, h = false, sd = seedN, n = nid, sx = sx, sz = sz, sy = sy, dl = delay or 0,
      ay = absY and 1 or nil })
    return s
  end

  local function impact(s)
    local w = s.w
    local t = s.t
    local x, z = s.x, s.z
    if s.homing and t and not t.dead then x, z = t.x, t.z end
    local dmg = w.dmg * (s.mul or 1)
    local src = s.src
    if src and (src.dead or src.def.w) then src = nil end
    local hitT = s.hit and t and not t.dead and canHit(w, t)
    -- 诱饵弹：导弹打不着（砸在旁边）
    if hitT and s.homing and (t.flareUntil or 0) > S.t then
      hitT = false
      S.ev({ k = "decoy", id = t.id, x = t.x, z = t.z })
    end
    -- 研究「主动防护」：车每 8 秒有七成拦下一发反坦克弹（火箭筒、反坦克导弹）
    if hitT and w.wh == "atgm" and not t.def.w and not t.def.air then
      local tn = S.nations[t.owner]
      if tn and tn.upg.aps and S.t >= (t.apsT or 0) then
        t.apsT = S.t + 8
        if rng:NextNumber() < 0.7 then
          S.ev({ k = "aps", id = t.id, x = t.x, z = t.z })
          return
        end
      end
    end
    if hitT then
      hurt(t, dmg, w.wh, s.by, src, w.sup)
      if w.splash then splash(x, z, w.splash, dmg * 0.5, w.wh, s.by, t, src) end
    elseif w.cluster then
      for _, p in ipairs(S.bomblets(w, x, z, s.seed)) do
        splash(p[1], p[2], w.splash * 0.55, dmg, w.wh, s.by, nil, src)
      end
    elseif w.splash then
      splash(x, z, w.splash, dmg, w.wh, s.by, nil, src)
    elseif s.homing and t and t.dead then
      -- 目标先没了：导弹砸在原地
    end
  end

  ---------------------------------------------------------------- 挑目标

  -- 一个单位（或防御建筑）这件武器打 t 好不好：越小越好（−1 = 不行）
  local function score(src, w, t, d, cur)
    if not canHit(w, t) then return -1 end
    if smokeBlocks(src, w, t) then return -1 end   -- 烟幕：外面的直瞄武器打不着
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
      if team then
        if t.def.w then
          if not S.visibleTo(team, t.x, t.z) then return end
        elseif not S.seeUnit(team, t) then
          return   -- 看不见（包括隐蔽着没被侦察到的）
        end
      end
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

  -- 炮塔 / 车头转向目标（或者地面上一点 px, pz）；对准了返回 true
  local function aim(src, isB, t, dt, px, pz)
    local tx, tz = px or t.x, pz or t.z
    local want = S.yawTo(tx - src.x, tz - src.z)
    local def = src.def
    if src.inside then return true end   -- 碉堡里：从射击孔打
    if def.turret then
      local diff
      src.tyaw, diff = S.turnTo(src.tyaw or src.yaw or 0, want, rad(def.tturn or 120), dt)
      return abs(diff) < 0.14
    end
    if isB then return true end
    if def.air == "uav" then return true end   -- 无人机：边绕边打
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
    -- 建着的建筑不打；没电的防御塔打得慢；被电子干扰的防御塔不打
    local slow = 1
    if isB then
      if src.rise > 0 then return end
      if def.needPower and n and n.powUse > n.powProd then slow = 2 end
      if jammed(src.x, src.z, src.owner) then return end
    end
    -- 急速射：射速翻倍；被压制的步兵：打得慢
    if (src.rapidUntil or 0) > S.t then slow *= 0.5 end
    local cdK = 1
    if not isB and def.armor == "inf" and (src.supUntil or 0) > S.t then cdK = 0.6 end
    local jamU = (not isB) and jammed(src.x, src.z, src.owner)
    -- 选目标
    local o = src.order
    -- 对地面开炮（迫击炮、自行火炮、火箭炮）：只用曲射的武器打那一点
    if not isB and o and o.k == "fireAt" then
      src.target = nil
      local aimed = aim(src, isB, nil, dt, o.x, o.z)
      local d = sqrt((o.x - src.x) ^ 2 + (o.z - src.z) ^ 2)
      for i, wk in ipairs(ws) do
        local w = D.W[wk]
        src.cd[i] = (src.cd[i] or 0) - dt * cdK
        if w.arc and w.ground and src.cd[i] <= 0 then
          local rg = rangeOf(src, w, { x = o.x, z = o.z, def = {} })
          if d <= rg and d >= (w.minR or 0) and aimed and not src.moving then
            local salvo = w.salvo or 1
            src.lastAimX, src.lastAimZ = o.x, o.z
            if salvo > 1 then
              src.salvo[i] = salvo
              src.salvoAt = src.salvoAt or {}
              src.salvoAt[i] = S.t
              src.salvoT = src.salvoT or {}
              src.salvoT[i] = nil
            else
              fire(src, isB, i, w, nil, o.x, o.z)
            end
            src.cd[i] = w.rof * slow * (0.92 + rng:NextNumber() * 0.16)
            src.fireT = S.t
          end
        end
        if (src.salvo[i] or 0) > 0 and src.salvoAt[i] <= S.t then
          fire(src, isB, i, w, nil, src.lastAimX or o.x, src.lastAimZ or o.z)
          src.salvo[i] -= 1
          src.salvoAt[i] = S.t + (w.sgap or 0.15)
        end
      end
      return
    end
    local forced = (not isB) and o and (o.k == "attack" or o.k == "sortie") and o.t and not o.t.dead and S.enemy(src.owner, o.t.owner) and o.t or nil
    if forced then
      src.target = forced
    elseif S.t >= (src.scanAt or 0) then
      src.scanAt = S.t + 0.45 + ((src.id % 7) * 0.02)
      local r = max(def.rangeG or 0, def.rangeA or 0)
      if not isB then
        if S.map.isHigh(src.x, src.z) then r *= (1 + D.HIGH_BONUS) end
        if src.inside then r *= D.GARRISON_K end
        -- 闲着、攻击移动：看得见的都算（够不着的会追 / 站住打）
        local idle = (o == nil) or (o.k == "move" and o.am) or o.k == "guard"
        if idle and not def.air and def.armor ~= "inf" or (idle and def.armor == "inf") then r = max(r, def.sight) end
        if src.inside then r = min(r, max(def.rangeG or 0, def.rangeA or 0) * D.GARRISON_K) end   -- 碉堡里的不追
        if def.air == "jet" then r = 0 end   -- 战机只打命令的目标
      end
      if r > 0 then
        local t = acquire(src, isB, r)
        src.target = t
        -- 闲着的地面单位：够不着就追一小段（Unit.lua）
        if not isB and not src.inside and t and o == nil and not def.air and not def.harvester and not def.engineer then
          local rng0 = t.def.air and def.rangeA or def.rangeG
          if rng0 > 0 and S.distTo(src.x, src.z, t) > rng0 then src.chase = t else src.chase = nil end
        end
      else
        src.target = nil
      end
    end
    local t = src.target
    if t and (t.dead or t.inside or not S.enemy(src.owner, t.owner)) then src.target = nil t = nil end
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
      src.cd[i] = (src.cd[i] or 0) - dt * cdK
      local blocked = (jamU and guided(w)) or smokeBlocks(src, w, t)
      if src.cd[i] <= 0 and canHit(w, t) and not blocked then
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
      if not u.dead and not u.inside then weaponsStep(u, false, dt) end
    end
    for _, b in ipairs(S.blist) do
      if not b.dead and b.def.weapons and b.owner ~= 0 then weaponsStep(b, true, dt) end
      -- 碉堡里的步兵：站在碉堡的位置上开火（射程 +20%）
      if not b.dead and b.cargo and b.def.garrison and #b.cargo > 0 and b.rise <= 0 then
        for _, p in ipairs(b.cargo) do
          if not p.dead then
            p.x, p.z = b.x, b.z
            p.moving = false
            weaponsStep(p, false, dt)
          end
        end
      end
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

  ---------------------------------------------------------------- 拦截、地雷、烟幕、炸药、到时间的效果（第六十七包）

  -- 拦得下的：曲射的（炮弹、迫击炮、火箭弹、战术导弹）、对地导弹、炸弹
  local function interceptable(s)
    local w = s.w
    return w.arc or w.proj == "agm" or w.proj == "bomb" or w.big
  end
  local function interceptStep(src, isB)
    local ic = src.def.intercept
    if S.t < (src.icT or 0) then return end
    if isB then
      if src.rise > 0 then return end
      local n = S.nations[src.owner]
      if src.def.needPower and n and n.powUse > n.powProd then return end
    end
    if jammed(src.x, src.z, src.owner) then return end
    local best, bt = nil, 1e9
    local r2 = ic.r * ic.r
    for _, s in ipairs(shots) do
      if interceptable(s) and S.enemy(src.owner, s.by) and S.t >= (s.fireAt or 0) and s.at - S.t >= 0.35 then
        if (s.x - src.x) ^ 2 + (s.z - src.z) ^ 2 <= r2 and s.at < bt then bt, best = s.at, s end
      end
    end
    if not best then return end
    src.icT = S.t + ic.gap
    src.fireT = S.t
    src.tyaw = S.yawTo(best.x - src.x, best.z - src.z)
    -- 拦的那一刻弹在哪（开火点 → 落点按时间插一下，曲射的再往上抬一点）
    local f = math.clamp((S.t - (best.t0 or S.t)) / max(0.05, best.at - (best.t0 or S.t)), 0, 1)
    local px = (best.sx or best.x) + (best.x - (best.sx or best.x)) * f
    local pz = (best.sz or best.z) + (best.z - (best.sz or best.z)) * f
    local py = S.map.surfaceY(px, pz) + (best.w.arc and (4 * 22 * f * (1 - f) + 6) or 10)
    local p = best.w.big and ic.pBig or ic.p
    local ok = rng:NextNumber() < p
    if ok then
      for k, s in ipairs(shots) do
        if s == best then
          shots[k] = shots[#shots]
          shots[#shots] = nil
          break
        end
      end
    end
    S.ev({ k = "icpt", sd = best.seed, ok = ok, s = isB and -src.id or src.id, x = px, y = py, z = pz, n = src.owner })
  end

  local mineAcc = 0
  function S.miscStep(dt)
    -- 拦截（近防炮车、近防炮塔）
    for _, u in ipairs(S.ulist) do
      if not u.dead and u.def.intercept then interceptStep(u, false) end
    end
    for _, b in ipairs(S.blist) do
      if not b.dead and b.def.intercept and b.owner ~= 0 then interceptStep(b, true) end
    end
    -- 地雷：敌人的车压上去就炸（步兵、天上的不炸）
    mineAcc += dt
    if mineAcc >= 0.2 then
      mineAcc = 0
      local k = 1
      while k <= #S.mines do
        local m = S.mines[k]
        local hitU = nil
        S.unitsNear(m.x, m.z, D.MINE.r, function(u)
          if not u.dead and not u.def.air and u.def.armor ~= "inf" and S.enemy(m.owner, u.owner) then hitU = u return true end
          return false
        end)
        if hitU then
          table.remove(S.mines, k)
          local src = nil
          hurt(hitU, D.MINE.dmg, D.MINE.wh, m.owner, src)
          splash(m.x, m.z, D.MINE.splash, D.MINE.dmg * 0.4, D.MINE.wh, m.owner, hitU)
          S.ev({ k = "mineBoom", id = m.id, x = m.x, z = m.z, team = m.team })
          if not hitU.dead and hitU.owner ~= 0 then S.alert(hitU.owner, "mineHit", m.x, m.z) end
        else
          k += 1
        end
      end
    end
    -- 炸药到时间：炸
    local i = 1
    while i <= #S.charges do
      local c = S.charges[i]
      if S.t >= c.at then
        table.remove(S.charges, i)
        local A = D.ABIL.c4
        if c.b and not c.b.dead then
          local src = (c.src and not c.src.dead) and c.src or nil
          hurt(c.b, A.dmg, "c4", c.owner, src)
        end
        S.ev({ k = "c4boom", x = c.x, z = c.z, n = c.owner })
      else
        i += 1
      end
    end
    -- 到时间的：烟幕、无人机侦察、电子干扰
    for _, list in ipairs({ S.smokes, S.reveals, S.jams }) do
      local j = 1
      while j <= #list do
        if list[j].untilT <= S.t then table.remove(list, j) else j += 1 end
      end
    end
  end
end

return Combat
