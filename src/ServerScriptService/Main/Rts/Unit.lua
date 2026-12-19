--!optimize 2
-- 建国（服务器）——单位怎么动、怎么执行命令：
--   走（沿寻路拐点，车要先转过车头、步兵原地转身；卡住了重新寻路）、编队移动（终点按队形分位置）、攻击移动、驻守、追着打、
--   采矿车（找矿 → 挖 → 满了回精炼厂 → 卸货 → 再去）、工程兵（占油井、占半血以下的敌方建筑、修自己的建筑）、建设车展开、
--   直升机（贴地飞、直线去）、战机（停在机场 → 起飞出击 → 打完 / 没弹回机场 → 落地挂弹）、单位之间互相挤开
local Unit = {}

function Unit.init(S)
  local D = S.D
  local N, CELL = D.N, D.CELL
  local floor, sqrt, abs, min, max, atan2, sin, cos, pi = math.floor, math.sqrt, math.abs, math.min, math.max, math.atan2, math.sin, math.cos, math.pi
  local rad = math.rad

  local function wrap(a)
    a = (a + pi) % (2 * pi) - pi
    return a
  end
  S.wrap = wrap
  -- 朝 (dx, dz) 的偏航（Roblox：CFrame.Angles(0, yaw, 0) 的朝向是 (−sin, 0, −cos)）
  local function yawTo(dx, dz) return atan2(-dx, -dz) end
  S.yawTo = yawTo
  local function turnTo(cur, want, rate, dt)
    local d = wrap(want - cur)
    local s = rate * dt
    if abs(d) <= s then return want, 0 end
    return wrap(cur + ((d > 0) and s or -s)), d
  end
  S.turnTo = turnTo

  local function groundOK(x, z, fromX, fromZ)
    local i, j = D.toCell(x, z)
    if i < 0 or j < 0 or i >= N or j >= N then return false end
    local k = j * N + i + 1
    if not S.cellFree(k) then return false end
    if fromX then
      local fi, fj = D.toCell(fromX, fromZ)
      local fk = fj * N + fi + 1
      if fk ~= k and abs(S.map.cellH[k] - S.map.cellH[fk]) > 6.5 then return false end
    end
    return true
  end
  S.groundOK = groundOK

  ---------------------------------------------------------------- 下命令

  -- 清掉旧命令（不动 harv 的状态机：采矿车的命令另说）
  local function setOrder(u, ord)
    u.order = ord
    u.path, u.pi, u.pathReq = nil, 1, nil
    u.stuck, u.stuckN = 0, 0
    u.anchor = nil
    if ord and ord.k ~= "attack" then u.target = nil end
  end
  S.setOrder = setOrder

  -- 单个单位去一个点
  function S.moveUnit(u, x, z, am)
    if u.def.air then
      setOrder(u, { k = "move", x = x, z = z, am = am })
      return
    end
    setOrder(u, { k = "move", x = x, z = z, am = am })
    S.requestPath(u, x, z)
  end

  -- 一群单位去一个点：按队形分终点（步兵挤得近、车隔得开），每个单位自己寻路（近处直着走不排队）
  function S.orderMove(units, x, z, am)
    local ground, air = {}, {}
    for _, u in ipairs(units) do
      if u.def.air then air[#air + 1] = u else ground[#ground + 1] = u end
    end
    -- 地面：队形格（螺旋），间距按最大的车
    if #ground > 0 then
      local sp = 2.4
      for _, u in ipairs(ground) do sp = max(sp, u.def.radius * 2 + 0.6) end
      local slots = {}
      local ci, cj = D.toCell(x, z)
      local reg = nil
      do
        local ni, nj = S.nearestFree(ci, cj, nil, 20)
        if ni then
          local k = nj * N + ni + 1
          reg = S.map.region[k]
          if ni ~= ci or nj ~= cj then x, z = D.cellCenter(ni, nj) end
        end
      end
      local need = #ground
      local ring = 0
      while #slots < need and ring < 30 do
        if ring == 0 then
          slots[#slots + 1] = { x, z }
        else
          local n = ring * 6
          for a = 0, n - 1 do
            local ang = a / n * 2 * pi
            local px, pz = x + cos(ang) * ring * sp, z + sin(ang) * ring * sp
            local i, j = D.toCell(px, pz)
            if D.inMap(i, j) then
              local k = j * N + i + 1
              if S.cellFree(k) and (reg == nil or S.map.region[k] == reg) then slots[#slots + 1] = { px, pz } end
            end
            if #slots >= need then break end
          end
        end
        ring += 1
      end
      -- 离终点近的单位拿近的位置
      table.sort(ground, function(a, b)
        local da = (a.x - x) ^ 2 + (a.z - z) ^ 2
        local db = (b.x - x) ^ 2 + (b.z - z) ^ 2
        if da == db then return a.id < b.id end
        return da < db
      end)
      -- 三个以上一起走：从队伍中间算一条路，看得见路上第一个拐点的单位就跟着这条走（最后一段各去各的位置），省得每个单位各算一遍
      local lead = nil
      if #ground >= 3 then
        local cx, cz, cn = 0, 0, 0
        for _, u in ipairs(ground) do cx += u.x cz += u.z cn += 1 end
        cx, cz = cx / cn, cz / cn
        local i0, j0 = D.toCell(cx, cz)
        if D.inMap(i0, j0) and S.cellFree(j0 * N + i0 + 1) then
          local pts = S.findPath(cx, cz, x, z)
          if pts and #pts >= 1 then lead = pts end
        end
      end
      for i, u in ipairs(ground) do
        local s = slots[i] or slots[#slots] or { x, z }
        if u.harv and not am then u.harv.manual = true end
        if lead and #lead >= 2 and S.losClear(u.x, u.z, lead[1][1], lead[1][2]) then
          setOrder(u, { k = "move", x = s[1], z = s[2], am = am })
          local p = {}
          for k = 1, #lead - 1 do p[k] = { lead[k][1], lead[k][2] } end
          p[#p + 1] = { s[1], s[2] }
          u.path, u.pi = p, 1
        else
          S.moveUnit(u, s[1], s[2], am)
        end
      end
    end
    -- 天上：围一圈
    for i, u in ipairs(air) do
      local ang = (i - 1) / max(1, #air) * 2 * pi
      local r = (#air > 1) and 10 or 0
      S.moveUnit(u, x + cos(ang) * r, z + sin(ang) * r, am)
    end
  end

  function S.orderAttack(units, t)
    for _, u in ipairs(units) do
      if #u.def.weapons > 0 then
        if u.def.air == "jet" then
          setOrder(u, { k = "sortie", t = t })
        else
          setOrder(u, { k = "attack", t = t, forced = true })
          u.target = t
        end
      end
    end
  end

  function S.orderStop(units)
    for _, u in ipairs(units) do
      if u.def.air == "jet" then
        if u.jet and u.jet.state ~= "landed" then setOrder(u, { k = "rtb" }) end
      else
        setOrder(u, nil)
        u.target = nil
        if u.harv then u.harv.manual = true u.harv.state = "idle" end
      end
    end
  end
  function S.orderGuard(units)
    for _, u in ipairs(units) do
      if not u.def.air then
        setOrder(u, { k = "guard", x = u.x, z = u.z })
      end
    end
  end

  ---------------------------------------------------------------- 走

  local function arrived(u)
    local o = u.order
    if o and o.k == "move" then
      setOrder(u, nil)
      u.anchor = { u.x, u.z }
      if u.harv then
        u.harv.idleT = S.t
      end
    end
  end

  -- 沿拐点走一步；返回这一步有没有在动
  local function walk(u, dt, hold)
    local p = u.path
    if not p or hold then
      u.moving = false
      return false
    end
    local wp = p[u.pi]
    if not wp then
      u.path = nil
      u.moving = false
      arrived(u)
      return false
    end
    local dx, dz = wp[1] - u.x, wp[2] - u.z
    local d = sqrt(dx * dx + dz * dz)
    local last = (u.pi >= #p)
    if d < (last and 1.0 or 2.6) then
      u.pi += 1
      if u.pi > #p then
        u.path = nil
        u.moving = false
        arrived(u)
        return false
      end
      wp = p[u.pi]
      dx, dz = wp[1] - u.x, wp[2] - u.z
      d = sqrt(dx * dx + dz * dz)
    end
    local def = u.def
    local want = yawTo(dx, dz)
    local inf = def.armor == "inf"
    local diff
    u.yaw, diff = turnTo(u.yaw, want, rad(def.turn), dt)
    local spd = def.speed
    local ci, cj = D.toCell(u.x, u.z)
    if ci >= 0 and cj >= 0 and ci < N and cj < N and S.map.road[cj * N + ci + 1] then spd *= 1.15 end   -- 路上快一点
    if not inf then
      local n = S.nations[u.owner]
      if n and n.upg.turbine then spd *= 1.15 end   -- 研究：燃气轮机
    end
    if (u.sprintUntil or 0) > S.t then spd *= 1.7 end   -- 技能：冲刺
    if inf and (u.supUntil or 0) > S.t then spd *= 0.55 end   -- 被机枪压制
    if not inf then
      local ad = abs(wrap(want - u.yaw))
      if ad > 1.1 then spd = 0 else spd *= max(0.3, cos(ad)) end
    end
    local step = min(spd * dt, d)
    local mx, mz
    if inf then
      mx, mz = dx / max(d, 1e-6) * step, dz / max(d, 1e-6) * step
    else
      mx, mz = -sin(u.yaw) * step, -cos(u.yaw) * step
    end
    local nx, nz = u.x + mx, u.z + mz
    if step > 0 then
      u.moveT = S.t
      if groundOK(nx, nz, u.x, u.z) then
        u.x, u.z = nx, nz
        u.moving = true
      else
        -- 前面这一格过不去：沿着两个轴试一下（贴着墙滑）
        if groundOK(u.x + mx, u.z, u.x, u.z) then u.x += mx
        elseif groundOK(u.x, u.z + mz, u.x, u.z) then u.z += mz end
        u.moving = true
      end
    end
    -- 卡住：两秒没往拐点靠近
    u.stuckRef = u.stuckRef or d
    if d < u.stuckRef - 1.5 then
      u.stuckRef = d
      u.stuck = 0
    else
      u.stuck = (u.stuck or 0) + dt
      if u.stuck > 2.2 then
        u.stuck = 0
        u.stuckRef = nil
        u.stuckN = (u.stuckN or 0) + 1
        local o = u.order
        local fp = p[#p]
        if u.stuckN > 3 then
          u.path = nil
          if o and o.k == "move" then setOrder(u, nil) end
        else
          S.requestPath(u, fp[1], fp[2])
        end
      end
    end
    return true
  end
  S.walk = walk

  ---------------------------------------------------------------- 采矿车

  S.oreRes = {}   -- 格 → 占着这格的采矿车 id
  S.oreDirty = {} -- 这一段时间变了的矿格（同步给客户端）
  local function refineryOf(u)
    local best, bd = nil, 1e18
    for _, b in ipairs(S.blist) do
      if b.owner == u.owner and b.key == "refinery" and not b.dead and b.rise <= 0 then
        local d = (b.x - u.x) ^ 2 + (b.z - u.z) ^ 2
        if d < bd then bd, best = d, b end
      end
    end
    return best
  end
  S.refineryOf = refineryOf
  local function dockOf(b)
    -- 精炼厂正面（+Z）中间那一格的外面
    local i = b.i0 + floor(b.def.w / 2)
    local j = b.j0 + b.def.d
    local x, z = D.cellCenter(i, j)
    return x, z
  end
  S.dockOf = dockOf
  local function findOre(u, nearX, nearZ)
    local m = S.map
    local ore = m.ore
    local best, bd = nil, 1e18
    -- 先在离（nearX, nearZ）最近、还有矿的田里找
    for _, f in ipairs(m.fields) do
      local fd = (f.x - nearX) ^ 2 + (f.z - nearZ) ^ 2
      if fd < bd + 1 then
        for _, k in ipairs(f.cells) do
          if ore[k] >= 20 and (S.oreRes[k] == nil or S.oreRes[k] == u.id) and S.cellFree(k) then
            local i, j = (k - 1) % N, floor((k - 1) / N)
            local x, z = D.cellCenter(i, j)
            local d = (x - u.x) ^ 2 + (z - u.z) ^ 2 + fd * 0.5
            if d < bd then bd, best = d, k end
          end
        end
      end
    end
    return best
  end
  local function harvStep(u, dt)
    local h = u.harv
    if h.state == "idle" then
      -- 手动停下的：三秒后自己接着采
      if (S.t - (h.idleT or S.t)) > 3 and not u.order then h.state = "find" h.manual = false end
      return
    end
    if u.order and u.order.k == "move" then return end
    if h.manual and not u.order then
      h.manual = false
      h.state = "idle"
      h.idleT = S.t
      return
    end
    if h.state == "find" then
      if h.cell and S.oreRes[h.cell] == u.id then S.oreRes[h.cell] = nil end
      h.cell = nil
      if h.load >= D.HARV_CAP then h.state = "return" return end
      local ref = refineryOf(u)
      local nx, nz = u.x, u.z
      if ref then nx, nz = ref.x, ref.z end
      if h.prefX then nx, nz = h.prefX, h.prefZ end
      local k = findOre(u, nx, nz)
      if not k then
        if h.load > 0 then h.state = "return" else h.state = "wait" h.waitT = S.t end
        return
      end
      S.oreRes[k] = u.id
      h.cell = k
      local i, j = (k - 1) % N, floor((k - 1) / N)
      local x, z = D.cellCenter(i, j)
      h.tx, h.tz = x, z
      h.state = "go"
      S.requestPath(u, x, z)
      return
    end
    if h.state == "wait" then
      if S.t - (h.waitT or 0) > 2 then h.state = "find" end
      return
    end
    if h.state == "go" then
      local d2 = (u.x - h.tx) ^ 2 + (u.z - h.tz) ^ 2
      if d2 < 3.5 * 3.5 then
        u.path = nil
        h.state = "dig"
        h.timer = 0
      elseif not u.path and not u.pathReq then
        S.requestPath(u, h.tx, h.tz)
        h.goTries = (h.goTries or 0) + 1
        if h.goTries > 4 then h.goTries = 0 h.state = "find" end
      end
      return
    end
    if h.state == "dig" then
      u.digging = true
      h.timer += dt
      if h.timer >= D.HARV_SCOOP_T then
        h.timer = 0
        local m = S.map
        local k = h.cell
        local take = min(D.HARV_SCOOP, m.ore[k], D.HARV_CAP - h.load)
        if take > 0 then
          m.ore[k] -= take
          h.load += take
          S.oreDirty[k] = true
        end
        if h.load >= D.HARV_CAP then
          S.oreRes[k] = nil
          h.state = "return"
        elseif m.ore[k] < 20 then
          h.state = "find"
        end
      end
      return
    end
    u.digging = false
    if h.state == "return" then
      local ref = refineryOf(u)
      if not ref then h.state = "wait" h.waitT = S.t return end
      h.ref = ref.id
      local dx, dz = dockOf(ref)
      h.tx, h.tz = dx, dz
      h.state = "toDock"
      S.requestPath(u, dx, dz)
      return
    end
    if h.state == "toDock" then
      local ref = S.blds[h.ref]
      if not ref or ref.dead then h.state = "return" return end
      local d2 = (u.x - h.tx) ^ 2 + (u.z - h.tz) ^ 2
      if d2 < 4 * 4 then
        if ref.dockBy and ref.dockBy ~= u.id and S.units[ref.dockBy] then
          u.path = nil   -- 前面有车在卸：等着
          return
        end
        ref.dockBy = u.id
        u.path = nil
        h.state = "unload"
        h.timer = 0
        u.yaw = 0   -- 车头朝精炼厂（厂房在 −Z 那边）
      elseif not u.path and not u.pathReq then
        S.requestPath(u, h.tx, h.tz)
      end
      return
    end
    if h.state == "unload" then
      h.timer += dt
      if h.timer >= D.HARV_UNLOAD_T then
        local n = S.nations[u.owner]
        local ref = S.blds[h.ref]
        if n then
          local amt = floor(h.load * n.income * (n.upg.mining and 1.25 or 1) + 0.5)   -- 研究：高效采掘
          n.credits += amt
          n.stats.harvested += amt
          S.ev({ k = "cash", n = u.owner, a = amt, x = u.x, z = u.z })
        end
        if ref and ref.dockBy == u.id then ref.dockBy = nil end
        h.load = 0
        h.state = "find"
      end
      return
    end
  end

  ---------------------------------------------------------------- 工程兵、建设车

  -- 走到建筑旁边（外框外最近的能站的格）
  local function besideCell(u, b)
    local def = b.def
    local w, d = b.w or def.w, b.d or def.d
    local best, bd = nil, 1e18
    for j = b.j0 - 1, b.j0 + d do
      for i = b.i0 - 1, b.i0 + w do
        if (i == b.i0 - 1 or i == b.i0 + w or j == b.j0 - 1 or j == b.j0 + d) and D.inMap(i, j) then
          local k = j * N + i + 1
          if S.cellFree(k) then
            local x, z = D.cellCenter(i, j)
            local dd = (x - u.x) ^ 2 + (z - u.z) ^ 2
            if dd < bd then bd, best = dd, { x, z } end
          end
        end
      end
    end
    return best
  end
  S.besideCell = besideCell

  function S.orderCapture(u, b)
    if not u.def.engineer or not b or b.dead then return false end
    local p = besideCell(u, b)
    if not p then return false end
    setOrder(u, { k = "capture", b = b, x = p[1], z = p[2] })
    S.requestPath(u, p[1], p[2])
    return true
  end

  local function engStep(u)
    local o = u.order
    local b = o.b
    if not b or b.dead then setOrder(u, nil) return end
    local dist = S.distTo(u.x, u.z, { x = b.x, z = b.z, def = { w = (b.w or b.def.w), d = (b.d or b.def.d) } })
    if dist < 6.5 then   -- 站在外框旁边那一格（格中心离外框半格 = 4 格）
      local n = S.nations[u.owner]
      if b.owner == u.owner then
        -- 修好
        b.hp = b.def.hp
        b.dirty = true
        S.ev({ k = "repaired", id = b.id, x = b.x, z = b.z })
        S.removeUnit(u, nil)
        return
      end
      if b.def.oil or (S.enemy(u.owner, b.owner) and b.hp <= b.def.hp * 0.5 and not b.def.civ) or (b.owner == 0 and b.def.oil) then
        local old = b.owner
        b.owner = u.owner
        b.dirty = true
        b.repairing = false
        if old ~= 0 and S.nations[old] then
          S.nations[old].popDirty, S.nations[old].powDirty = true, true
          S.alert(old, "lostBld", b.x, b.z)
        end
        if n then n.popDirty, n.powDirty = true, true end
        S.ev({ k = "captured", id = b.id, n = u.owner, x = b.x, z = b.z })
        S.removeUnit(u, nil)
        return
      end
      setOrder(u, nil)
      return
    end
    if not u.path and not u.pathReq then
      local p = besideCell(u, b)
      if not p then setOrder(u, nil) return end
      o.x, o.z = p[1], p[2]
      S.requestPath(u, p[1], p[2])
    end
  end

  -- 建设车展开：4 × 4 的指挥中心摆在车底下（规则同摆建筑，不看离建筑多远、不算它自己）
  function S.deploySpot(u)
    local key = u.def.deploys
    local def = D.B[key]
    local ci, cj = D.toCell(u.x, u.z)
    local i0, j0 = ci - floor(def.w / 2) + 1, cj - floor(def.d / 2) + 1
    if S.canPlace(u.owner, key, i0, j0, { free = true, ignore = u }) then return i0, j0 end
    -- 附近挪一两格试试
    for r = 1, 2 do
      for dj = -r, r do
        for di = -r, r do
          if S.canPlace(u.owner, key, i0 + di, j0 + dj, { free = true, ignore = u }) then return i0 + di, j0 + dj end
        end
      end
    end
    return nil
  end
  function S.orderDeploy(u)
    if not u.def.deploys then return false end
    local i0, j0 = S.deploySpot(u)
    if not i0 then
      S.alert(u.owner, "cantDeploy", u.x, u.z)
      return false
    end
    local nid = u.owner
    S.units[u.id] = nil
    u.dead = true
    local n = S.nations[nid]
    if n then n.popDirty = true end
    S.ev({ k = "deploy", id = u.id, x = u.x, z = u.z })
    local b = S.addBuilding(nid, u.def.deploys, i0, j0)
    if b then b.rise = 2.2 end
    return true
  end

  ---------------------------------------------------------------- 天上

  -- 直升机：贴地飞、直线去；第六十七包起能落地（land：落在 x, z；unload = 落了就卸人）、机降（drop：飞过去落地卸人）、
  --   支援技能叫来的飞走（leave：到了就收走）。落在地上（alt 0.6）的时候算地面目标，坦克炮也打得着
  local LAND_ALT = 0.6
  local function heliStep(u, dt)
    local o = u.order
    local def = u.def
    local tx, tz = nil, nil
    local landing = false
    if o and (o.k == "move" or o.k == "land" or o.k == "drop" or o.k == "leave") then
      tx, tz = o.x, o.z
      landing = (o.k == "land" or o.k == "drop")
    elseif o and o.k == "attack" and o.t and not o.t.dead and S.enemy(u.owner, o.t.owner) then
      local t = o.t
      local d = S.distTo(u.x, u.z, t)
      if d > def.rangeG * 0.85 then tx, tz = t.x, t.z end
    elseif o and o.k == "guard" then tx, tz = o.x, o.z end
    if o and not landing then u.parked = false end
    local moving = false
    local near = false
    if tx then
      local dx, dz = tx - u.x, tz - u.z
      local d = sqrt(dx * dx + dz * dz)
      near = d <= 2.5
      -- 停在地上的：先升起来再走
      local climbing = (u.alt or 0) < 4 and not (landing and d < 10)
      if d > 1.5 and not climbing then
        local want = yawTo(dx, dz)
        u.yaw = turnTo(u.yaw, want, rad(def.turn), dt)
        local sp = min(def.speed, d * 1.6 + 2)
        u.vel = (u.vel or 0) + (sp - (u.vel or 0)) * min(1, dt * 1.5)
        local step = min(u.vel * dt, d)
        u.x += dx / d * step
        u.z += dz / d * step
        moving = true
      elseif d <= 1.5 and o.k == "move" then
        setOrder(u, nil)
      elseif d <= 1.5 and o.k == "leave" then
        S.removeUnit(u, nil, true)
        return
      end
    else
      u.vel = (u.vel or 0) * max(0, 1 - dt * 2)
    end
    -- 高度：巡航 alt；要落地的到了点上往下落；停着的就停着
    local wantAlt = def.alt
    if (landing and near) or (u.parked and not o) then wantAlt = LAND_ALT end
    local a = u.alt or 0
    u.alt = a + max(-9 * dt, min(10 * dt, wantAlt - a))
    if landing and near and u.alt <= LAND_ALT + 0.05 then
      u.alt = LAND_ALT
      u.parked = true
      u.vel = 0
      if o.k == "drop" or o.unload then S.unloadAll(u) end
      if u.temp then
        -- 支援技能的运输直升机：卸完人飞回去收走
        setOrder(u, { k = "leave", x = u.temp.hx, z = u.temp.hz })
      else
        setOrder(u, nil)
      end
    end
    -- 对着目标转机头
    if u.target and not u.target.dead and not moving then
      u.yaw = turnTo(u.yaw, yawTo(u.target.x - u.x, u.target.z - u.z), rad(def.turn), dt)
    end
    u.moving = moving
    -- 地图外不出去
    u.x = max(-D.HALF + 20, min(D.HALF - 20, u.x))
    u.z = max(-D.HALF + 20, min(D.HALF - 20, u.z))
    u.gy = S.map.surfaceY(u.x, u.z)
  end

  -- 无人机：飞得高、慢，到了地方就绕着那一点盘旋（打东西也是边绕边打）
  local function uavStep(u, dt)
    local o = u.order
    local def = u.def
    local cx, cz
    if o and o.k == "move" then cx, cz = o.x, o.z
    elseif o and o.k == "attack" and o.t and not o.t.dead and S.enemy(u.owner, o.t.owner) then cx, cz = o.t.x, o.t.z
    elseif o and o.k == "guard" then cx, cz = o.x, o.z end
    if not cx then
      u.anchor = u.anchor or { u.x, u.z }
      cx, cz = u.anchor[1], u.anchor[2]
    end
    local R = 22
    local dx, dz = cx - u.x, cz - u.z
    local d = max(sqrt(dx * dx + dz * dz), 1e-3)
    -- 绕圈：切线方向 + 往圈上拉（离得远主要往里飞，在圈里面往外推）——一个平滑的方向场，转弯慢也收得进圈
    local k = math.clamp((d - R) / R * 1.5, -1.5, 4)
    local want = yawTo(-dz / d + dx / d * k, dx / d + dz / d * k)
    if d <= R + 8 and o and o.k == "move" then
      local ax, az = o.x, o.z
      setOrder(u, nil)   -- 先清命令（会清掉 anchor）再记盘旋的中心
      u.anchor = { ax, az }
    end
    u.yaw = turnTo(u.yaw, want, rad(def.turn), dt)
    u.vel = def.speed
    u.x += -sin(u.yaw) * def.speed * dt
    u.z += -cos(u.yaw) * def.speed * dt
    u.x = max(-D.HALF + 20, min(D.HALF - 20, u.x))
    u.z = max(-D.HALF + 20, min(D.HALF - 20, u.z))
    u.alt = def.alt
    u.gy = S.map.surfaceY(u.x, u.z)
    u.moving = true
  end

  -- 轰炸机（支援技能「地毯轰炸」）：沿航线直飞，过了投弹点一颗颗丢，飞出地图边收走；路上能被打下来
  local function bomberStep(u, dt)
    local tm = u.temp
    if not tm then S.removeUnit(u, nil, true) return end
    local def = u.def
    u.yaw = yawTo(tm.dx, tm.dz)
    u.x += tm.dx * def.speed * dt
    u.z += tm.dz * def.speed * dt
    u.alt = def.alt
    u.gy = S.map.surfaceY(u.x, u.z)
    u.moving, u.vel = true, def.speed
    local along = (u.x - tm.tx) * tm.dx + (u.z - tm.tz) * tm.dz
    while tm.di <= tm.n do
      local off = (tm.di - (tm.n + 1) / 2) * tm.gap
      if along < off then break end
      local px, pz = tm.tx + tm.dx * off, tm.tz + tm.dz * off
      S.fireFrom(u.owner, D.W.bomb, u.x, u.z, px, pz, 0, (u.gy or 24) + u.alt)
      tm.di += 1
    end
    if tm.di > tm.n and (math.abs(u.x) > D.HALF - 12 or math.abs(u.z) > D.HALF - 12) then
      S.removeUnit(u, nil, true)
    end
  end

  -- 战机：停在机场的停机位上；出击 → 打 → 回来落地挂弹
  local function padPos(b, k)
    -- 机场 6 × 3：四个停机位沿跑道北边一排
    local x0 = b.x - b.def.w * CELL / 2
    return x0 + (k - 0.5) * (b.def.w * CELL / b.def.pads), b.z - CELL * 0.6
  end
  S.padPos = padPos
  local function homeOf(u)
    if u.jet and u.jet.pad then
      local b = S.blds[u.jet.pad]
      if b and not b.dead and b.owner == u.owner then return b end
    end
    -- 找一个有空位的机场
    for _, b in ipairs(S.blist) do
      if b.key == "airfield" and b.owner == u.owner and not b.dead then
        for k = 1, b.def.pads do
          local occ = b.padUse[k]
          if not occ or occ == u.id or not S.units[occ] then
            b.padUse[k] = u.id
            u.jet = u.jet or {}
            u.jet.pad, u.jet.k = b.id, k
            return b
          end
        end
      end
    end
    return nil
  end
  S.jetHome = homeOf
  local function jetStep(u, dt)
    local def = u.def
    u.jet = u.jet or { state = "air" }
    local j = u.jet
    local o = u.order
    local function fly(tx, tz, slow)
      local dx, dz = tx - u.x, tz - u.z
      local want = yawTo(dx, dz)
      u.yaw = turnTo(u.yaw, want, rad(def.turn), dt)
      local sp = slow and def.speed * 0.6 or def.speed
      u.vel = sp
      u.x += -sin(u.yaw) * sp * dt
      u.z += -cos(u.yaw) * sp * dt
      u.x = max(-D.HALF + 10, min(D.HALF - 10, u.x))
      u.z = max(-D.HALF + 10, min(D.HALF - 10, u.z))
      return sqrt(dx * dx + dz * dz)
    end
    u.gy = S.map.surfaceY(u.x, u.z)
    -- 战斗机：机场附近（停着的）/ 巡逻的那一片（飞着的）来了敌机，自动去拦（看得见的才拦）
    local function scramble(cx, cz, r)
      if not def.fighter or not u.ammo or (u.ammo[2] or 0) <= 0 or S.t < (j.scanT or 0) then return end
      j.scanT = S.t + 1
      local n = S.nations[u.owner]
      local team = n and n.team
      if not team then return end
      local best, bd = nil, r * r
      for _, t in ipairs(S.ulist) do
        if t.def.air and (t.alt or 0) >= 1 and not t.dead and S.enemy(u.owner, t.owner) and S.seeUnit(team, t) then
          local d = (t.x - cx) ^ 2 + (t.z - cz) ^ 2
          if d < bd then bd, best = d, t end
        end
      end
      if best then
        setOrder(u, { k = "sortie", t = best, auto = true })
        o = u.order
      end
    end
    if j.state == "landed" then
      u.alt = 0
      u.vel = 0
      u.moving = false
      j.rearm = (j.rearm or 0) - dt
      if j.rearm <= 0 and u.ammo and def.ammo then u.ammo[1], u.ammo[2] = def.ammo.g or 0, def.ammo.a or 0 end
      if not o and j.rearm <= 0 then scramble(u.x, u.z, def.fighter or 0) end
      if o and (o.k == "sortie" or o.k == "move") and (j.rearm <= 0) then
        j.state = "air"
        u.alt = 4
      end
      return
    end
    if o and o.k == "move" and o.orbit then scramble(o.x, o.z, 160) end
    u.moving = true
    -- 爬升 / 下降
    local want = def.alt
    if j.state == "land" then want = 0 end
    u.alt = u.alt + max(-14 * dt, min(14 * dt, want - u.alt))
    if o and o.k == "sortie" then
      local t = o.t
      -- 目标没了、被占走变成中立 / 自己人了（油井打光了血变回中立）、弹打光了：回机场
      if not t or t.dead or not S.enemy(u.owner, t.owner) or ((u.ammo[1] or 0) <= 0 and (u.ammo[2] or 0) <= 0) then
        setOrder(u, { k = "rtb" })
        return
      end
      local tairType = t.def and t.def.air and (t.alt or 0) >= 1   -- 停在地上的直升机算地面目标
      local slot = tairType and 2 or 1
      if (u.ammo[slot] or 0) <= 0 then setOrder(u, { k = "rtb" }) return end
      local d = fly(t.x, t.z)
      u.target = t
      if d < 30 and j.passT == nil then j.passT = S.t end
      -- 冲过头了：拉开再转回来
      if j.passT and S.t - j.passT > 1.2 then j.passT = nil end
      return
    end
    if o and o.k == "move" then
      local d = fly(o.x, o.z)
      if d < 20 then
        -- 到了：在那里盘旋（巡逻）——没有机场就一直转
        o.orbit = (o.orbit or 0) + dt
      end
      return
    end
    -- 回机场
    local home = homeOf(u)
    if not home then
      -- 没机场：在原地盘旋
      fly(u.x + cos(S.t * 0.6 + u.id) * 60, u.z + sin(S.t * 0.6 + u.id) * 60)
      return
    end
    local px, pz = padPos(home, u.jet.k)
    local dx, dz = px - u.x, pz - u.z
    local d = sqrt(dx * dx + dz * dz)
    if j.state ~= "land" and d < 70 then j.state = "land" end
    if j.state == "land" then
      if d > 2 then
        local sp = max(8, min(def.speed * 0.7, d * 0.9))
        u.yaw = turnTo(u.yaw, yawTo(dx, dz), rad(def.turn * 1.5), dt)
        u.x += dx / d * min(d, sp * dt)
        u.z += dz / d * min(d, sp * dt)
        u.vel = sp
      end
      if d <= 2.5 and u.alt <= 0.6 then
        u.x, u.z, u.alt, u.vel = px, pz, 0, 0
        u.yaw = 0
        j.state = "landed"
        j.rearm = 10
        if u.order and u.order.k == "rtb" then setOrder(u, nil) end
      end
      return
    end
    fly(px, pz)
  end

  ---------------------------------------------------------------- 上车 / 下车 / 进驻（第六十七包）

  function S.loadInto(u, t)
    if u.inside or u.dead or not t.cargo or t.dead then return false end
    if #t.cargo >= (t.def.cargo or 0) then return false end
    setOrder(u, nil)
    u.target, u.chase = nil, nil
    u.inside = t
    u.moving = false
    t.cargo[#t.cargo + 1] = u
    if t.def.w then t.dirty = true end
    S.ev({ k = "board", id = u.id, t = t.def.w and -t.id or t.id, n = u.owner, x = u.x, z = u.z })
    return true
  end
  -- 全部下来（围着车 / 碉堡站一圈）；直升机要先落地（CMD.unload 让它先落）
  function S.unloadAll(t)
    local list = t.cargo
    if not list or #list == 0 then return 0 end
    local isB = t.def.w ~= nil
    if not isB and t.def.air and (t.alt or 0) >= 1 then return 0 end
    t.cargo = {}
    local n = #list
    for k, p in ipairs(list) do
      p.inside = nil
      local a = (k - 0.5) / n * 2 * pi
      local r = isB and (t.def.w * CELL / 2 + 3) or ((t.def.radius or 2) + 2.5)
      local x, z = t.x + cos(a) * r, t.z + sin(a) * r
      local i, j = D.toCell(x, z)
      if not (D.inMap(i, j) and S.cellFree(j * N + i + 1)) then
        local ni, nj = S.nearestFree(i, j, nil, 8)
        if ni then x, z = D.cellCenter(ni, nj) end
      end
      p.x, p.z = x, z
      p.order, p.path, p.target, p.chase = nil, nil, nil, nil
      p.anchor = { x, z }
      S.ev({ k = "unload", t = isB and -t.id or t.id, id = p.id, n = p.owner, x = x, z = z })
    end
    if isB then t.dirty = true end
    return n
  end
  -- 直升机找个能落的地方（脚下这格不行就旁边找）
  function S.landSpot(u)
    local i, j = D.toCell(u.x, u.z)
    local ni, nj = S.nearestFree(i, j, nil, 8)
    if ni then return D.cellCenter(ni, nj) end
    return u.x, u.z
  end

  -- 间瞄武器（迫击炮、自行火炮、火箭炮）的射程：对地面开炮用
  function S.arcRange(u)
    local r = 0
    for _, wk in ipairs(u.def.weapons) do
      local w = D.W[wk]
      if w.arc and w.ground then r = max(r, w.range) end
    end
    return r
  end

  ---------------------------------------------------------------- 主动技能（第六十七包，D.ABIL）

  function S.abilCd(u)
    local A = D.ABIL[u.def.ability or ""]
    if not A then return 0 end
    local n = S.nations[u.owner]
    return A.cd * ((n and n.upg.drill) and 0.7 or 1)   -- 研究「战备演练」
  end
  function S.abilReady(u)
    return u.def.ability ~= nil and not u.inside and not u.dead and (u.abT or 0) <= S.t
  end
  -- 用技能：x, z（点地面的）、t（点建筑的）；返回用没用成
  function S.useAbility(u, x, z, t)
    local k = u.def.ability
    local A = k and D.ABIL[k]
    if not A or not S.abilReady(u) then return false end
    local n = S.nations[u.owner]
    local team = n and n.team
    if k == "sprint" then
      u.sprintUntil = S.t + A.dur
    elseif k == "rapid" then
      u.rapidUntil = S.t + A.dur
    elseif k == "flares" then
      u.flareUntil = S.t + A.dur
      S.ev({ k = "flares", id = u.id, x = u.x, z = u.z })
    elseif k == "smoke" then
      S.smokes[#S.smokes + 1] = { x = u.x, z = u.z, r = A.r, untilT = S.t + A.dur }
      S.ev({ k = "smoke", x = u.x, z = u.z, r = A.r, d = A.dur })
    elseif k == "mine" then
      if u.def.air then return false end
      local mine, oldest = 0, nil
      for i, m in ipairs(S.mines) do
        if m.owner == u.owner then
          if (m.x - u.x) ^ 2 + (m.z - u.z) ^ 2 < 9 then return false end   -- 脚下已经有一颗
          mine += 1
          oldest = oldest or i
        end
      end
      if mine >= A.max and oldest then
        local m = table.remove(S.mines, oldest)
        S.ev({ k = "mineGone", id = m.id, team = m.team, x = m.x, z = m.z })
      end
      local id = S.nextMine
      S.nextMine += 1
      S.mines[#S.mines + 1] = { id = id, x = u.x, z = u.z, owner = u.owner, team = team }
      S.ev({ k = "mine", id = id, x = u.x, z = u.z, n = u.owner, team = team })
    elseif k == "drone" then
      if not x or not z then return false end
      local dx, dz = x - u.x, z - u.z
      local d = sqrt(dx * dx + dz * dz)
      if d > A.range then x, z = u.x + dx / d * A.range, u.z + dz / d * A.range end
      S.reveals[#S.reveals + 1] = { team = team, x = x, z = z, r = A.r, untilT = S.t + A.dur, detect = true }
      S.ev({ k = "reveal", x = x, z = z, r = A.r, d = A.dur, n = u.owner, team = team, sx = u.x, sz = u.z })
    elseif k == "c4" then
      if not t or not t.def or not t.def.w or t.dead or not S.enemy(u.owner, t.owner) then return false end
      setOrder(u, { k = "c4", b = t })
      local p = besideCell(u, t)
      if p then S.requestPath(u, p[1], p[2]) end
      return true   -- 冷却从放下炸药开始算
    end
    u.abT = S.t + S.abilCd(u)
    return true
  end
  -- 特种兵：走到建筑边上，放炸药（5 秒后炸），对面收到「建筑被安放炸药」
  local function c4Step(u)
    local o = u.order
    local b = o.b
    if not b or b.dead or not S.enemy(u.owner, b.owner) then setOrder(u, nil) return end
    if S.distTo(u.x, u.z, b) < 6.5 then
      local A = D.ABIL.c4
      S.charges[#S.charges + 1] = { b = b, owner = u.owner, at = S.t + A.fuse, x = b.x, z = b.z, src = u }
      u.abT = S.t + S.abilCd(u)
      u.fireT = S.t   -- 放炸药会暴露
      S.ev({ k = "c4", id = b.id, x = b.x, z = b.z, f = A.fuse, n = u.owner })
      if b.owner ~= 0 then S.alert(b.owner, "c4Warn", b.x, b.z) end
      setOrder(u, nil)
      return
    end
    if not u.path and not u.pathReq then
      local p = besideCell(u, b)
      if not p then setOrder(u, nil) return end
      S.requestPath(u, p[1], p[2])
    end
  end

  ---------------------------------------------------------------- 每一步

  function S.unitsStep(dt)
    for _, u in ipairs(S.ulist) do
      if not u.dead then
        local def = u.def
        local o = u.order
        u.digging = false
        if def.air == "heli" then
          heliStep(u, dt)
        elseif def.air == "jet" then
          jetStep(u, dt)
        elseif def.air == "uav" then
          uavStep(u, dt)
        elseif def.air == "bomber" then
          bomberStep(u, dt)
        else
          local hold = false
          if o and o.k == "attack" then
            local t = o.t
            -- 第八十三包：目标被占走变成中立 / 自己人了（敌人的油井打光了血变回中立）也算打完——原来只看死没死，
            --   打下来的油井还当目标，整队兵一直守在那儿不走（电脑一波一波都耗在对面的油井边上）
            if not t or t.dead or not S.enemy(u.owner, t.owner) then
              setOrder(u, nil)
              o = nil
            else
              -- 打得着就站住；打不着往它那里走（它挪了就重新寻路）
              local rng = (t.def.air and def.rangeA or def.rangeG)
              if rng <= 0 then setOrder(u, nil) o = nil
              else
                local d = S.distTo(u.x, u.z, t)
                if d <= rng * 0.92 then
                  hold = true
                  u.path = nil
                else
                  local moved = (not o.lx) or ((t.x - o.lx) ^ 2 + (t.z - o.lz) ^ 2 > 64)
                  if (not u.path and not u.pathReq) or (moved and S.t - (o.pathT or 0) > 1.5) then
                    o.lx, o.lz, o.pathT = t.x, t.z, S.t
                    local tx, tz = t.x, t.z
                    if t.def.w then
                      local p = besideCell(u, t)
                      if p then tx, tz = p[1], p[2] end
                    end
                    S.requestPath(u, tx, tz)
                  end
                end
              end
            end
          elseif o and o.k == "move" and o.am then
            -- 攻击移动：路上有能打的就站住打
            local t = u.target
            if t and not t.dead then
              local rng = (t.def.air and def.rangeA or def.rangeG)
              if S.distTo(u.x, u.z, t) <= rng then hold = true end
            end
          elseif o and o.k == "capture" then
            engStep(u)
            o = u.order
          elseif o and o.k == "board" then
            -- 上车 / 进驻：走到车（碉堡）边上；直升机要落了地才上得去
            local t = o.t
            if not t or t.dead or not t.cargo or #t.cargo >= (t.def.cargo or 0) or t.owner ~= u.owner then
              setOrder(u, nil)
              o = nil
            else
              local isB = t.def.w ~= nil
              local d = isB and S.distTo(u.x, u.z, t) or sqrt((t.x - u.x) ^ 2 + (t.z - u.z) ^ 2)
              local ready = isB or not t.def.air or (t.alt or 0) < 1
              local reach = D.BOARD_R + (isB and 1 or (t.def.radius or 2))
              if d <= reach and ready then
                S.loadInto(u, t)
                o = nil
              elseif d <= reach + 8 and not ready then
                hold = true
                u.path = nil
              else
                local moved = (not o.lx) or ((t.x - o.lx) ^ 2 + (t.z - o.lz) ^ 2 > 36)
                if (not u.path and not u.pathReq) or (moved and S.t - (o.pathT or 0) > 1.2) then
                  o.lx, o.lz, o.pathT = t.x, t.z, S.t
                  local tx, tz = t.x, t.z
                  if isB then
                    local p = besideCell(u, t)
                    if p then tx, tz = p[1], p[2] end
                  end
                  S.requestPath(u, tx, tz)
                end
              end
            end
          elseif o and o.k == "fireAt" then
            -- 对地面开炮：够得着就站住打，够不着往那边走
            local rg = S.arcRange(u)
            if rg <= 0 then
              setOrder(u, nil)
              o = nil
            else
              local d = sqrt((o.x - u.x) ^ 2 + (o.z - u.z) ^ 2)
              if d <= rg * 0.95 then
                hold = true
                u.path = nil
              elseif not u.path and not u.pathReq then
                S.requestPath(u, o.x, o.z)
              end
            end
          elseif o and o.k == "c4" then
            c4Step(u)
            o = u.order
          elseif (not o) and u.chase and not u.dead then
            -- 闲着的单位：视野里有敌人、够不着就追一小段（离开站的地方 30 格就回去）
            local t = u.chase
            if t.dead then u.chase = nil
            else
              local a = u.anchor or { u.x, u.z }
              u.anchor = a
              if (u.x - a[1]) ^ 2 + (u.z - a[2]) ^ 2 > 30 * 30 then
                u.chase = nil
                S.requestPath(u, a[1], a[2])
              elseif not u.path and not u.pathReq then
                S.requestPath(u, t.x, t.z)
              end
              local rng = (t.def.air and def.rangeA or def.rangeG)
              if S.distTo(u.x, u.z, t) <= rng * 0.9 then hold = true u.path = nil end
            end
          end
          if u.harv then harvStep(u, dt) end
          if not u.inside then walk(u, dt, hold) end
        end
      end
    end
  end

  -- 地面单位互相挤开（动着的挤闲着的多一点）；挤不进障碍格
  function S.separate(dt)
    local k = min(1, dt * 6)
    for _, u in ipairs(S.ulist) do
      if not u.dead and not u.def.air then
        local ru = u.def.radius
        S.unitsNear(u.x, u.z, ru + 3.6, function(v, d2)
          if v ~= u and not v.def.air and not v.dead and v.id > u.id then
            local rr = ru + v.def.radius
            if d2 < rr * rr then
              local d = sqrt(d2)
              local nx, nz
              if d < 1e-3 then
                local a = (u.id * 7 + v.id * 13) % 360
                nx, nz, d = cos(rad(a)), sin(rad(a)), 0.001
              else
                nx, nz = (u.x - v.x) / d, (u.z - v.z) / d
              end
              local ov = (rr - d) * k
              -- 重的推得动轻的；闲着的让动着的
              local mu, mv = u.def.radius, v.def.radius
              local wu = mv / (mu + mv)
              if u.moving and not v.moving then wu *= 0.4 elseif v.moving and not u.moving then wu = 1 - (1 - wu) * 0.4 end
              local ux2, uz2 = u.x + nx * ov * wu, u.z + nz * ov * wu
              local vx2, vz2 = v.x - nx * ov * (1 - wu), v.z - nz * ov * (1 - wu)
              if groundOK(ux2, uz2, u.x, u.z) then u.x, u.z = ux2, uz2 end
              if groundOK(vx2, vz2, v.x, v.z) then v.x, v.z = vx2, vz2 end
            end
          end
          return false
        end)
      elseif not u.dead and u.def.air == "heli" then
        -- 直升机之间也别叠在一起
        S.unitsNear(u.x, u.z, 9, function(v, d2)
          if v ~= u and v.def.air == "heli" and v.id > u.id and d2 < 64 then
            local d = max(sqrt(d2), 0.01)
            local nx, nz = (u.x - v.x) / d, (u.z - v.z) / d
            local ov = (8 - d) * k * 0.5
            u.x += nx * ov
            u.z += nz * ov
            v.x -= nx * ov
            v.z -= nz * ov
          end
          return false
        end)
      end
    end
  end

  -- 从工厂里出来：门口那一格（被占了往外找），然后去集结点
  function S.spawnFromBuilding(b, key)
    local def = D.U[key]
    local nid = b.owner
    local x, z, yaw
    if def.air == "heli" or def.air == "uav" then
      x, z = b.x, b.z
      yaw = 0
    elseif def.air == "jet" then
      local u = S.spawnUnit(nid, key, b.x, b.z, 0)
      if u then
        u.jet = { state = "landed", rearm = 0 }
        local home = homeOf(u)
        if home then
          local px, pz = padPos(home, u.jet.k)
          u.x, u.z = px, pz
        end
        u.alt = 0
      end
      return u
    else
      local i = b.i0 + floor(b.def.w / 2)
      local j = b.j0 + b.def.d
      local ni, nj = S.nearestFree(i, j, nil, 6)
      if not ni then return nil end
      x, z = D.cellCenter(ni, nj)
      yaw = 0
    end
    local u = S.spawnUnit(nid, key, x, z, yaw)
    if u and b.rally and not def.harvester then
      if def.air then
        S.moveUnit(u, b.rally.x, b.rally.z)
      else
        S.moveUnit(u, b.rally.x + (math.random() - 0.5) * 6, b.rally.z + (math.random() - 0.5) * 6)
      end
    end
    return u
  end
end

return Unit
