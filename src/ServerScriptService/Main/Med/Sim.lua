--!optimize 2
-- 「铁冠」服务器：一场仗的推演（每 0.1 秒一步）。到人：每个士兵有位置、朝向、血、当前对手；兵团有阵型、命令、士气。
--   近战：两军接触后每个人找最近的敌人、走到兵器够得着的距离、按兵器的节奏出手——出手和命中分开（命中时刻 = 客户端那套攻击动作挥到最前的那一帧），
--     命中时掷骰：中了扣血 / 打死（对面播受击、倒地动作），没中就是对面挡住了（有盾播举盾挡、没盾播格挡）。
--   冲锋：跑起来撞上去的第一下有冲锋加成，骑兵撞人有几率撞倒；矛兵正面顶着（蹲下斜举矛）的话骑兵反而吃亏。
--   远程：弓手一个个按自己的节奏拉弓、撒放；箭按抛物线飞、落点有散布，落地时砸到谁算谁（正面举盾的有几率挡住）。
--   士气：伤亡、侧面 / 背后挨打、被冲锋撞上、主帅战死、友军溃逃都掉；主帅在附近、没在打的时候慢慢回。掉到底就溃逃，跑出地图算散了；跑远了士气回来能重整一次。
-- 事件（给客户端放动作、特效）：S.ev 里一条条 { k, a, b, c, x, z, t }，见 Net.lua 的编码。
local Sim = {}

function Sim.init(S)
  local D, MM = S.D, S.MM
  local MO = D.MORALE
  local M = D.M
  local sqrt, abs, floor, min, max, sin, cos, atan2, random = math.sqrt, math.abs, math.floor, math.min, math.max, math.sin, math.cos, math.atan2, math.random
  local PI = math.pi

  S.units, S.soldiers = {}, {}
  S.ev = {}
  S.arrows = {}
  S.hits = {}
  S.t = 0
  S.phase = "lobby"

  local function fwd(dir) return -sin(dir), -cos(dir) end
  local function right(dir) return cos(dir), -sin(dir) end
  local function angOf(dx, dz) return atan2(-dx, -dz) end   -- 朝 (dx, dz) 的 dir
  local function wrap(a)
    a = a % (2 * PI)
    if a > PI then a = a - 2 * PI end
    return a
  end
  S.fwd, S.right, S.angOf, S.wrap = fwd, right, angOf, wrap

  local function ev(k, a, b, c, x, z)
    S.ev[#S.ev + 1] = { k = k, a = a, b = b, c = c, x = x, z = z, t = S.t }
  end
  S.emit = ev

  -- 动作的事件时刻（命中、撒放）：从 MedAnim 里读，读不到用默认
  local AN = S.anim
  local function evT(clip, name, dflt)
    local c = AN and AN.clips[clip]
    if c and c.ev and c.ev[name] then return c.ev[name] end
    return dflt
  end
  local ATK = {}
  for wpn, list in pairs(D.ATTACKS) do
    ATK[wpn] = {}
    for i, clip in ipairs(list) do
      ATK[wpn][i] = { clip = clip, hit = evT(clip, "hit", 0.35) }
    end
  end
  local RELEASE = evT("bow_volley", "release", 1.6)
  local CYCLE = 53 / 24
  if AN and AN.clips.bow_volley then CYCLE = (AN.clips.bow_volley.n - 1) / 24 end

  ---------------------------------------------------------------- 空间网格（找附近的人）
  local CELL = 16
  local grid = {}
  local function gkey(x, z) return floor(x / CELL) * 100003 + floor(z / CELL) end
  local function rebuild()
    grid = {}
    for _, s in ipairs(S.soldiers) do
      if s.alive and not s.gone then
        local k = gkey(s.x, s.z)
        local b = grid[k]
        if not b then b = {} grid[k] = b end
        b[#b + 1] = s
      end
    end
  end
  local function near(x, z, r, f)
    local c0x, c1x = floor((x - r) / CELL), floor((x + r) / CELL)
    local c0z, c1z = floor((z - r) / CELL), floor((z + r) / CELL)
    for cx = c0x, c1x do
      for cz = c0z, c1z do
        local b = grid[cx * 100003 + cz]
        if b then
          for i = 1, #b do f(b[i]) end
        end
      end
    end
  end
  S.near = near

  ---------------------------------------------------------------- 阵型
  -- 第 i 个人（1 起）在阵里的位置：锚点是第一排正中；列从左到右，排从前往后
  local function slotPos(u, i, ax, az, dir, cols)
    cols = cols or u.cols
    local def = u.def
    local c = (i - 1) % cols
    local r = floor((i - 1) / cols)
    local lat = (c - (cols - 1) / 2) * def.space * M
    local dep = r * def.depth * M
    -- 隔排错开半个身位（看起来更像人站的）
    if r % 2 == 1 then lat = lat + def.space * M * 0.25 end
    local fx, fz = fwd(dir)
    local rx, rz = right(dir)
    return ax + rx * lat - fx * dep, az + rz * lat - fz * dep
  end
  S.slotPos = slotPos

  local function colsFor(u, widthStuds)
    local def = u.def
    local n = u.alive
    local c = floor(widthStuds / (def.space * M) + 0.5)
    c = max(D.FORMATION.minCols, min(D.FORMATION.maxCols, c))
    return min(c, max(1, n))
  end
  S.colsFor = colsFor

  local function unitWidth(u, cols)
    return ((cols or u.cols) - 1) * u.def.space * M
  end
  S.unitWidth = unitWidth

  -- 兵团的重心（活着的人）
  local function center(u)
    local sx, sz, n = 0, 0, 0
    for _, s in ipairs(u.soldiers) do
      if s.alive and not s.gone then sx, sz, n = sx + s.x, sz + s.z, n + 1 end
    end
    if n == 0 then return u.x, u.z end
    return sx / n, sz / n
  end
  S.center = center

  -- 锚点是第一排正中、阵往后排：从重心换算锚点要往前挪半个阵深（不然每次原地重整都往后退半个阵）
  local function rowsOf(u) return math.max(1, math.ceil(u.alive / math.max(1, u.cols))) end
  local function anchorFromCenter(u, cx, cz)
    local fx, fz = fwd(u.dir)
    local half = (rowsOf(u) - 1) * u.def.depth * M / 2
    return cx + fx * half, cz + fz * half
  end
  S.anchorFromCenter = anchorFromCenter
  local function settle(u)
    local cx, cz = center(u)
    u.x, u.z = anchorFromCenter(u, cx, cz)
  end
  S.settle = settle

  -- 重新编排：活着的人按离新位置远近重新分配阵位（换阵时不交叉乱跑）
  local function reslot(u)
    local alive = {}
    for _, s in ipairs(u.soldiers) do
      if s.alive and not s.gone then alive[#alive + 1] = s end
    end
    u.alive = #alive
    if #alive == 0 then return end
    u.cols = min(u.cols, #alive)
    -- 按「横向位置」排：左边的人去左边的位子（简单的贪心，够用）
    local rx, rz = right(u.dir)
    local fx, fz = fwd(u.dir)
    table.sort(alive, function(a, b)
      local da = (a.x - u.x) * fx + (a.z - u.z) * fz
      local db = (b.x - u.x) * fx + (b.z - u.z) * fz
      if abs(da - db) > u.def.depth * M * 0.6 then return da > db end
      return (a.x - u.x) * rx + (a.z - u.z) * rz < (b.x - u.x) * rx + (b.z - u.z) * rz
    end)
    for i, s in ipairs(alive) do s.slot = i end
  end
  S.reslot = reslot

  ---------------------------------------------------------------- 开一场仗
  local nextId = 0
  local function newUnit(side, key, x, z, dir, cols, sizeK)
    local def = D.UNITS[key]
    nextId = nextId + 1
    local n = D.menOf(key, sizeK)
    local u = {
      id = nextId, side = side, key = key, def = def, n0 = n, alive = n, soldiers = {},
      x = x, z = z, dir = dir, cols = min(cols or 10, n),
      order = { k = "hold" }, state = "idle", morale = def.morale + 20, base = def.morale + 20,
      fatigue = 0, ammo = def.ammo and def.ammo * n or 0, ammo0 = def.ammo and def.ammo * n or 0, fire = true,
      kills = 0, losses = 0, rally = 1, flankT = 0, rearT = 0, lastHitT = -99, chargeT = -99, brace = false,
      speed = 0, routT = 0,
    }
    u.first = #S.soldiers + 1
    for i = 1, n do
      local sx, sz = slotPos(u, i, x, z, dir)
      local s = {
        id = #S.soldiers + 1, u = u, slot = i, x = sx, z = sz, vx = 0, vz = 0, dir = dir, hp = def.hp, alive = true,
        st = D.ST.idle, cd = random() * def.cd, shotT = 0, ammo = def.ammo or 0, var = (i % #def.models) + 1,
        jx = (random() - 0.5) * 0.25 * def.space * M, jz = (random() - 0.5) * 0.25 * def.depth * M,   -- 站位的一点点随机（不是机器人方阵）
      }
      S.soldiers[#S.soldiers + 1] = s
      u.soldiers[#u.soldiers + 1] = s
    end
    S.units[#S.units + 1] = u
    return u
  end
  S.newUnit = newUnit

  -- 默认阵型：弓手在最前、步兵一条线、骑士两翼、主帅在中间后面
  local function deployArmy(side, sizeK)
    local dz = S.map.deploy[side]
    local dir = dz.face
    local fx, fz = fwd(dir)
    local rx, rz = right(dir)
    local keys = D.ARMY
    local foot, arch, cav, gen = {}, {}, {}, {}
    for _, k in ipairs(keys) do
      local def = D.UNITS[k]
      if def.general then gen[#gen + 1] = k
      elseif def.mounted then cav[#cav + 1] = k
      elseif def.weapon == "bow" then arch[#arch + 1] = k
      else foot[#foot + 1] = k end
    end
    -- 步兵：maa 放两头、levy 中间
    table.sort(foot, function(a, b) return a < b end)
    local line = {}
    local maas, levies = {}, {}
    for _, k in ipairs(foot) do
      if k == "maa" then maas[#maas + 1] = k else levies[#levies + 1] = k end
    end
    if #maas > 0 then line[#line + 1] = maas[1] end
    for _, k in ipairs(levies) do line[#line + 1] = k end
    for i = 2, #maas do line[#line + 1] = maas[i] end
    local function place(list, depthOff, cols, gap)
      local ws = {}
      local total = 0
      for i, k in ipairs(list) do
        local def = D.UNITS[k]
        local n = D.menOf(k, sizeK)
        local c = min(cols or 10, n)
        ws[i] = (c - 1) * def.space * M
        total = total + ws[i] + (i > 1 and gap or 0)
      end
      local x0 = -total / 2
      local out = {}
      for i, k in ipairs(list) do
        local lat = x0 + ws[i] / 2
        x0 = x0 + ws[i] + gap
        local px = dz.x + rx * lat + fx * depthOff
        local pz = dz.z + rz * lat + fz * depthOff
        out[#out + 1] = newUnit(side, k, px, pz, dir, cols, sizeK)
      end
      return out
    end
    place(arch, 25 * M, 16, 12 * M)
    place(line, 0, 10, 6 * M)
    -- 骑士两翼
    local half = 0
    for _, k in ipairs(line) do half = half + (min(10, D.menOf(k, sizeK)) - 1) * D.UNITS[k].space * M + 6 * M end
    half = half / 2
    for i, k in ipairs(cav) do
      local s = (i % 2 == 1) and -1 or 1
      local lat = s * (half + 16 * M + floor((i - 1) / 2) * 20 * M)
      newUnit(side, k, dz.x + rx * lat - fx * 6 * M, dz.z + rz * lat - fz * 6 * M, dir, 6, sizeK)
    end
    for _, k in ipairs(gen) do
      newUnit(side, k, dz.x - fx * 28 * M, dz.z - fz * 28 * M, dir, 4, sizeK)
    end
  end

  function S.newBattle(cfg)
    S.cfg = cfg
    S.map = MM.new(cfg.seed or 1)
    S.units, S.soldiers, S.ev, S.arrows, S.hits = {}, {}, {}, {}, {}
    nextId = 0
    S.t = 0
    S.winner = nil
    S.stats = { [1] = { killed = 0, lost = 0, shot = 0 }, [2] = { killed = 0, lost = 0, shot = 0 } }
    for side = 1, 2 do deployArmy(side, cfg.sizeK or 0.75) end
    for _, u in ipairs(S.units) do reslot(u) end
    S.phase = "deploy"
    S.deployT = 0
    S.ready = { [1] = false, [2] = false }
    if S.onBattle then S.onBattle() end
  end

  function S.unitsOf(side)
    local out = {}
    for _, u in ipairs(S.units) do
      if u.side == side then out[#out + 1] = u end
    end
    return out
  end

  ---------------------------------------------------------------- 命令
  -- o = { k = "move" | "attack" | "halt", x, z, dir, width, run, target }
  local function inDeploy(side, x, z)
    local dz = S.map.deploy[side]
    return abs(x - dz.x) <= dz.w and abs(z - dz.z) <= dz.d
  end
  S.inDeploy = inDeploy

  function S.order(side, ids, o)
    if S.phase ~= "deploy" and S.phase ~= "battle" then return end
    for _, id in ipairs(ids) do
      local u = S.units[id]
      if u and u.side == side and u.alive > 0 and u.state ~= "rout" and u.state ~= "gone" then
        if o.k == "fire" then
          u.fire = o.on and true or false
        elseif S.phase == "deploy" then
          -- 布阵：直接摆过去（只能摆在自己的布阵区里）
          if o.k == "move" and type(o.x) == "number" and type(o.z) == "number" then
            local dz = S.map.deploy[side]
            local x = math.clamp(o.x, dz.x - dz.w, dz.x + dz.w)
            local z = math.clamp(o.z, dz.z - dz.d, dz.z + dz.d)
            u.dir = (type(o.dir) == "number") and o.dir or u.dir
            if type(o.width) == "number" then u.cols = colsFor(u, o.width) end
            u.x, u.z = x, z
            reslot(u)
            for _, s in ipairs(u.soldiers) do
              if s.alive then
                s.x, s.z = slotPos(u, s.slot, x, z, u.dir)
                s.dir = u.dir
              end
            end
          end
        else
          if o.k == "halt" then
            u.order = { k = "hold" }
            settle(u)
            reslot(u)
          elseif o.k == "move" and type(o.x) == "number" and type(o.z) == "number" then
            u.order = { k = "move", x = o.x, z = o.z, dir = (type(o.dir) == "number") and o.dir or nil,
              cols = (type(o.width) == "number") and colsFor(u, o.width) or nil, run = o.run and true or false }
          elseif o.k == "attack" and type(o.target) == "number" then
            local t = S.units[o.target]
            if t and t.side ~= side and t.alive > 0 then
              u.order = { k = "attack", target = t.id, run = o.run and true or false }
            end
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 战斗结算
  local function hpLoss(s, dmg, by)
    s.hp = s.hp - dmg
    s.lastHitT = S.t
    s.u.lastHitT = S.t
    return s.hp <= 0
  end

  local function kill(s, by, how)
    if not s.alive then return end
    s.alive = false
    s.st = D.ST.dead
    s.tgt = nil
    local u = s.u
    u.alive = max(0, u.alive - 1)
    u.losses = u.losses + 1
    u.morale = u.morale - MO.lossK / u.n0
    S.stats[u.side].lost = S.stats[u.side].lost + 1
    if by and by.u then
      by.u.kills = by.u.kills + 1
      S.stats[by.u.side].killed = S.stats[by.u.side].killed + 1
      by.u.morale = min(by.u.base + 10, by.u.morale + 0.6)
    end
    -- 倒地动作：1 往后倒 / 2 镜像 / 3 被撞飞 / 4 镜像
    local v = how or ((random() < 0.5) and 1 or 2)
    ev("die", s.id, by and by.id or 0, v)
    if u.def.general and u.alive == 0 then
      ev("gen", u.id)
      for _, o in ipairs(S.units) do
        if o.side == u.side then o.morale = o.morale - MO.generalDead end
      end
    end
  end
  S.kill = kill

  -- a 打 b 的一下：返回 "kill" / "hit" / "block"
  local function strike(a, b, bonus, knock)
    local ad, bd = a.u.def, b.u.def
    -- 从哪个方向挨打（相对 b 的兵团朝向）：正面 / 侧面 / 背后
    local dx, dz = a.x - b.x, a.z - b.z
    local from = angOf(dx, dz)
    local rel = abs(wrap(from - b.u.dir))
    local frontal = rel < 1.0
    if rel > 2.2 then b.u.rearT = 1.5 elseif rel > 1.2 then b.u.flankT = 1.5 end
    local atk = ad.atk + (bonus or 0)
    local def = bd.def
    if frontal and bd.shield > 0 then def = def + bd.shield * 2 end
    if not frontal then def = def * 0.5 end
    if b.u.state == "rout" then def = def * 0.3 end
    if b.st == D.ST.down then def = def * 0.2 end
    -- 骑兵对矛：打骑兵加成
    if bd.mounted and ad.antiCav > 0 then atk = atk + ad.antiCav end
    -- 动摇、累
    if a.u.morale < MO.waver then atk = atk * 0.8 end
    atk = atk * (1 - a.u.fatigue * 0.3)
    def = def * (1 - b.u.fatigue * 0.3)
    -- 居高临下
    local hA, hB = S.map.h(a.x, a.z), S.map.h(b.x, b.z)
    atk = atk + math.clamp((hA - hB) / M, -4, 4) * 0.5
    local p = math.clamp(0.42 + (atk - def) / 36, 0.06, 0.94)
    if random() < p then
      local dmg = max(1, (ad.dmg + (bonus or 0) * 0.3) - bd.armor * (1 - ad.ap) * 0.8)
      if bd.mounted and ad.antiCav > 0 then dmg = dmg + ad.antiCav * 0.6 end
      if hpLoss(b, dmg, a) then
        kill(b, a, knock and ((random() < 0.5) and 3 or 4) or nil)
        return "kill"
      end
      if knock and not bd.mounted and random() < 0.55 then
        b.st = D.ST.down
        b.downT = S.t + 2.4 + random() * 1.2
        b.tgt = nil
        ev("knock", b.id, a.id)
      else
        ev("hit", b.id, a.id, (random() < 0.5) and 1 or 2)
      end
      return "hit"
    end
    -- 挡住了：有盾正面举盾挡，没盾 / 侧面用兵器格挡
    ev("blk", b.id, a.id, (frontal and bd.shield > 0) and 1 or 2)
    return "block"
  end
  S.strike = strike

  ---------------------------------------------------------------- 每一步
  local function enemyOf(side) return (side == 1) and 2 or 1 end

  -- 兵团层面：命令 → 锚点怎么动、阵型朝哪
  local function stepUnit(u, dt)
    local def = u.def
    if u.alive <= 0 then
      if u.state ~= "gone" then u.state = "gone" end
      return
    end
    -- 溃逃：往自己那边的地图边上跑
    if u.state == "rout" then
      u.routT = u.routT + dt
      local ez = (u.side == 1) and (D.HALF + 80) or (-D.HALF - 80)
      u.x = u.x
      u.z = u.z
      -- 重整：跑开了、附近没敌人、士气回来了（只能一次）
      if u.rally > 0 and u.routT > 15 and u.morale >= MO.rally then
        local cx, cz = center(u)
        local foe = false
        near(cx, cz, 45 * M, function(o) if o.u.side ~= u.side and o.alive then foe = true end end)
        if not foe then
          u.rally = u.rally - 1
          u.state = "idle"
          u.order = { k = "hold" }
          u.dir = (u.side == 1) and 0 or PI
          settle(u)
          reslot(u)
          ev("rally", u.id)
        end
      end
      u.fleeZ = ez
      return
    end
    local o = u.order
    local running = o.run
    if o.k == "attack" then
      local t = S.units[o.target]
      if not t or t.alive <= 0 or t.state == "gone" then
        u.order = { k = "hold" }
        settle(u)
        reslot(u)
        return
      end
      local tx, tz = center(t)
      local cx, cz = center(u)
      if def.weapon == "bow" and u.ammo > 0 then
        -- 弓手：进射程就停下来射
        local d0 = sqrt((tx - cx) ^ 2 + (tz - cz) ^ 2)
        if d0 <= def.range * M * 0.95 then
          u.state = "shoot"
          u.shootAt = t.id
          u.dir = u.dir + wrap(angOf(tx - cx, tz - cz) - u.dir) * min(1, dt * 2)
          u.speed = 0
          return
        end
      end
      -- 锚点（第一排正中）朝对面的前沿走：停在对面阵深一半 + 兵器够得着的地方，剩下的交给每个人去贴身打
      local dx, dz = tx - u.x, tz - u.z
      local d = sqrt(dx * dx + dz * dz)
      local stopD = rowsOf(t) * t.def.depth * M / 2 + def.reach * M * 0.6
      u.dir = u.dir + wrap(angOf(dx, dz) - u.dir) * min(1, dt * 2.5)
      local near40 = d < 40 * M
      local sp = (running and (near40 and def.chargeSp or def.run) or def.walk) * M * S.map.slow(u.x, u.z) * (1 - u.fatigue * 0.25)
      if running and near40 then u.chargeT = S.t end
      if d > stopD then
        local st = min(sp * dt, d - stopD)
        u.x = u.x + dx / d * st
        u.z = u.z + dz / d * st
        u.speed = sp
      else
        u.speed = 0
      end
      u.state = (d < stopD + def.reach * M + 2 * M) and "melee" or "move"
      u.running = running
      return
    end
    if o.k == "move" then
      local dx, dz = o.x - u.x, o.z - u.z
      local d = sqrt(dx * dx + dz * dz)
      local sp = (running and def.run or def.walk) * M * S.map.slow(u.x, u.z) * (1 - u.fatigue * 0.25)
      if d < sp * dt + 0.5 then
        u.x, u.z = o.x, o.z
        if o.dir then u.dir = o.dir end
        if o.cols then u.cols = o.cols end
        reslot(u)
        u.order = { k = "hold" }
        u.state = "idle"
        u.speed = 0
      else
        u.x = u.x + dx / d * sp * dt
        u.z = u.z + dz / d * sp * dt
        -- 远距离行军：阵型朝走的方向；快到了转向目标朝向
        local want = (d > 12 * M or not o.dir) and angOf(dx, dz) or o.dir
        u.dir = u.dir + wrap(want - u.dir) * min(1, dt * 2.2)
        u.state = "move"
        u.speed = sp
        u.running = running
      end
      return
    end
    -- 原地：在打就是 melee，在射就是 shoot
    u.speed = 0
    u.running = false
    if u.state ~= "shoot" then u.state = "idle" end
  end

  -- 个人：找对手、走位、出手
  local function stepSoldier(s, dt)
    local u = s.u
    local def = u.def
    if not s.alive or s.gone then return end
    -- 撞倒在地上：躺着，到点爬起来
    if s.st == D.ST.down then
      if S.t >= (s.downT or 0) then
        s.st = D.ST.idle
        ev("up", s.id)
      end
      s.vx, s.vz = 0, 0
      return
    end
    -- 溃逃：各自往边上跑
    if u.state == "rout" then
      s.st = D.ST.rout
      s.tgt = nil
      local ez = u.fleeZ or ((u.side == 1) and (D.HALF + 80) or (-D.HALF - 80))
      local dz = ez - s.z
      local sp = def.run * M * 1.05
      local tx = s.x + (s.jx or 0) * 0.02
      local dx = (tx - s.x)
      local d = sqrt(dx * dx + dz * dz)
      s.vx, s.vz = dx / max(d, 1e-3) * sp, dz / max(d, 1e-3) * sp
      s.dir = angOf(s.vx, s.vz)
      s.x = s.x + s.vx * dt
      s.z = s.z + s.vz * dt
      if abs(s.z) > D.HALF + 40 then
        s.gone = true
        s.alive = false
        u.alive = max(0, u.alive - 1)
        ev("gone", s.id)
      end
      return
    end
    -- 找对手：兵团在打（或者敌人已经贴上来了）
    local reach = def.reach * M
    local tgt = s.tgt
    if tgt and (not tgt.alive or tgt.gone or tgt.u.state == "rout" and random() < 0.02) then tgt = nil s.tgt = nil end
    if tgt then
      local dx, dz = tgt.x - s.x, tgt.z - s.z
      if dx * dx + dz * dz > (reach + 6 * M) ^ 2 then tgt = nil s.tgt = nil end
    end
    local engage = (u.state == "melee") or (S.t - u.lastHitT < 3)
    local search = engage and (reach + 5 * M) or (reach + 1.8 * M)
    if not tgt and (u.state ~= "shoot" or S.t - u.lastHitT < 2) then
      local best, bd = nil, search * search
      near(s.x, s.z, search, function(o)
        if o.alive and o.u.side ~= u.side and not o.gone then
          local dx, dz = o.x - s.x, o.z - s.z
          local d2 = dx * dx + dz * dz
          -- 正前方的优先
          local f = (dx * -sin(s.dir) + dz * -cos(s.dir)) < 0 and 1.6 or 1
          if d2 * f < bd then best, bd = o, d2 * f end
        end
      end)
      if best then
        s.tgt = best
        tgt = best
        -- 冲锋撞上的第一下
        if u.running and S.t - u.chargeT < 2.5 and not s.charged then
          s.charged = true
          s.chargeHit = true
        end
      end
    end
    -- 期望位置
    local wx, wz
    local fighting = false
    if tgt then
      local dx, dz = tgt.x - s.x, tgt.z - s.z
      local d = sqrt(dx * dx + dz * dz)
      local want = reach * 0.85 + (tgt.u.def.mounted and 1.2 * M or 0)
      if d > 1e-3 then
        wx, wz = tgt.x - dx / d * want, tgt.z - dz / d * want
      else
        wx, wz = s.x, s.z
      end
      s.dir = angOf(dx, dz)
      fighting = d < reach + 0.8 * M
      -- 冲锋撞击：一到够得着的距离就结算一下（带冲锋加成、可能撞倒）
      if s.chargeHit and d < reach + 1.2 * M then
        s.chargeHit = false
        local bonus = def.charge * min(1, u.speed / (def.chargeSp * M))
        -- 矛兵正面顶着（蹲下斜举矛）：骑兵先吃一下
        if def.mounted and tgt.u.def.antiCav > 0 and tgt.u.brace then
          local rel = abs(wrap(angOf(s.x - tgt.x, s.z - tgt.z) - tgt.u.dir))
          if rel < 1.1 then
            strike(tgt, s, tgt.u.def.antiCav * 0.5)
            bonus = bonus * 0.3
          end
        end
        if s.alive and tgt.alive then
          strike(s, tgt, bonus, def.mounted or bonus > 6)
          ev("atk", s.id, tgt.id, 0)
          if tgt.u.lastChargedT == nil or S.t - tgt.u.lastChargedT > 5 then
            tgt.u.lastChargedT = S.t
            tgt.u.morale = tgt.u.morale - MO.charged * min(1, bonus / 10)
            ev("charge", u.id, tgt.u.id)
          end
        end
        s.cd = def.cd * (0.8 + random() * 0.4)
      end
    else
      -- 没对手：回阵位
      if u.state == "shoot" or u.order.k == "hold" or u.state == "idle" then
        local sx, sz = slotPos(u, s.slot, u.x, u.z, u.dir)
        wx, wz = sx + (s.jx or 0), sz + (s.jz or 0)
      else
        local sx, sz = slotPos(u, s.slot, u.x, u.z, u.dir)
        wx, wz = sx + (s.jx or 0), sz + (s.jz or 0)
      end
    end
    -- 出手
    s.cd = s.cd - dt
    if tgt and fighting and s.cd <= 0 and not s.pend then
      local list = ATK[def.weapon] or ATK.sword
      local pick = list[random(1, #list)]
      s.pend = { t = S.t + pick.hit, tgt = tgt }
      s.cd = def.cd * (0.85 + random() * 0.5) * (1 + u.fatigue * 0.5)
      ev("atk", s.id, tgt.id, 0)
    end
    if s.pend and S.t >= s.pend.t then
      local t = s.pend.tgt
      s.pend = nil
      if t.alive and not t.gone then
        local dx, dz = t.x - s.x, t.z - s.z
        if dx * dx + dz * dz < (reach * 1.35 + 0.8 * M) ^ 2 then
          strike(s, t, 0, false)
        end
      end
    end
    -- 射箭
    if u.state == "shoot" and not tgt and u.ammo > 0 and u.fire and def.weapon == "bow" then
      local tu = S.units[u.shootAt or 0]
      if tu and tu.alive > 0 then
        if not s.draw and S.t >= s.shotT then
          s.draw = S.t
          local cx, cz = center(tu)
          local d = sqrt((cx - s.x) ^ 2 + (cz - s.z) ^ 2)
          s.drawKind = (d > 70 * M) and 1 or 2
          ev("shoot", s.id, tu.id, s.drawKind)
        end
        if s.draw and S.t - s.draw >= RELEASE then
          s.draw = nil
          s.shotT = S.t + (CYCLE - RELEASE) + 0.4 + random() * 1.8
          if u.ammo > 0 then
            u.ammo = u.ammo - 1
            S.fire(s, tu)
          end
        end
      end
    else
      s.draw = nil
    end
    -- 走位（带分离：别跟旁边的人叠在一起）
    local dx, dz = (wx or s.x) - s.x, (wz or s.z) - s.z
    local d = sqrt(dx * dx + dz * dz)
    local maxSp
    if u.state == "move" or u.state == "melee" then
      maxSp = (u.speed > 0) and (u.speed * 1.25 + 0.5 * M) or (def.walk * M)
    else
      maxSp = def.walk * M * 1.3
    end
    if d > 6 * M then maxSp = max(maxSp, def.run * M) end
    local sp = min(maxSp, d * 2.5)
    local vx, vz = 0, 0
    if d > 0.05 then vx, vz = dx / d * sp, dz / d * sp end
    local rad = (def.mounted and 1.25 or 0.42) * M
    near(s.x, s.z, rad * 2.2, function(o)
      if o ~= s and o.alive and not o.gone then
        local ox, oz = s.x - o.x, s.z - o.z
        local od2 = ox * ox + oz * oz
        local rr = rad + (o.u.def.mounted and 1.25 or 0.42) * M
        if od2 < rr * rr and od2 > 1e-6 then
          local od = sqrt(od2)
          local push = (rr - od) / rr * 6 * M
          vx = vx + ox / od * push
          vz = vz + oz / od * push
        end
      end
    end)
    local slow = S.map.slow(s.x, s.z)
    s.vx, s.vz = vx * slow, vz * slow
    s.x = math.clamp(s.x + s.vx * dt, -D.HALF + 20, D.HALF - 20)
    s.z = math.clamp(s.z + s.vz * dt, -D.HALF + 20, D.HALF - 20)
    local spd = sqrt(s.vx * s.vx + s.vz * s.vz)
    if not tgt then
      if spd > 0.6 * M then
        s.dir = s.dir + wrap(angOf(s.vx, s.vz) - s.dir) * min(1, dt * 6)
      else
        s.dir = s.dir + wrap(u.dir - s.dir) * min(1, dt * 3)
      end
    end
    if fighting then s.st = D.ST.fight
    elseif s.draw then s.st = D.ST.shoot
    elseif spd > 0.5 * M then s.st = D.ST.move
    else s.st = D.ST.idle end
  end

  ---------------------------------------------------------------- 箭
  -- 抛物线：飞行时间按距离；落点 = 目标兵团里随机一个人的位置 + 提前量 + 散布
  function S.fire(s, tu)
    local alive = {}
    for _, o in ipairs(tu.soldiers) do
      if o.alive and not o.gone then alive[#alive + 1] = o end
    end
    if #alive == 0 then return end
    local o = alive[random(1, #alive)]
    local dx, dz = o.x - s.x, o.z - s.z
    local d = sqrt(dx * dx + dz * dz)
    local T = 0.9 + d / (48 * M)
    local acc = s.u.def.acc
    local sig = (1 - acc) * (0.6 + d / (40 * M)) * M
    local function gauss() return sqrt(-2 * math.log(max(1e-6, random()))) * cos(2 * PI * random()) end
    local lx, lz = o.x + o.vx * T * 0.7 + gauss() * sig, o.z + o.vz * T * 0.7 + gauss() * sig
    local a = { from = s, x0 = s.x, z0 = s.z, x = lx, z = lz, t0 = S.t, T = T, side = s.u.side, dmg = s.u.def.arrow, ap = s.u.def.arrowAp, dirx = dx / max(d, 1), dirz = dz / max(d, 1) }
    S.arrows[#S.arrows + 1] = a
    S.stats[s.u.side].shot = S.stats[s.u.side].shot + 1
    ev("arr", s.id, floor(T * 100), 0, lx, lz)
  end

  local function stepArrows()
    local keep = {}
    for _, a in ipairs(S.arrows) do
      if S.t >= a.t0 + a.T then
        -- 落地：砸到半径 0.45 米内最近的一个人
        local best, bd = nil, (0.45 * M) ^ 2
        near(a.x, a.z, 0.6 * M, function(o)
          if o.alive and not o.gone then
            local dx, dz = o.x - a.x, o.z - a.z
            local d2 = dx * dx + dz * dz
            local r = (o.u.def.mounted and 1.1 or 0.45) * M
            if d2 < r * r and d2 < bd * (o.u.def.mounted and 6 or 1) then best, bd = o, d2 end
          end
        end)
        if best then
          local od = best.u.def
          -- 正面举盾：箭从前面来的有几率扎在盾上
          local from = angOf(-a.dirx, -a.dirz)
          local rel = abs(wrap(from - best.dir))
          if od.shield > 0 and rel < 1.2 and random() < 0.12 * od.shield then
            ev("ahit", best.id, 1)
          else
            local dmg = max(1, a.dmg - od.armor * (1 - a.ap))
            if best.u.side == a.side then dmg = dmg * 0.5 end   -- 误伤轻一点
            if hpLoss(best, dmg, a.from) then
              kill(best, a.from, nil)
              ev("ahit", best.id, 3)
            else
              ev("ahit", best.id, 2)
            end
          end
          best.u.lastHitT = S.t
          -- 挨箭也掉一点士气
          best.u.morale = best.u.morale - 0.15
        end
      else
        keep[#keep + 1] = a
      end
    end
    S.arrows = keep
  end

  ---------------------------------------------------------------- 士气、疲劳、溃逃、胜负
  local function stepMorale(u, dt)
    if u.alive <= 0 or u.state == "gone" then return end
    if u.flankT > 0 then u.morale = u.morale - MO.flank * dt u.flankT = u.flankT - dt end
    if u.rearT > 0 then u.morale = u.morale - MO.rear * dt u.rearT = u.rearT - dt end
    -- 主帅在附近
    local gx, gz
    for _, g in ipairs(S.units) do
      if g.side == u.side and g.def.general and g.alive > 0 and g.state ~= "rout" then gx, gz = center(g) end
    end
    local cx, cz = center(u)
    local calm = S.t - u.lastHitT > 6
    if gx and (gx - cx) ^ 2 + (gz - cz) ^ 2 < (80 * M) ^ 2 then u.morale = u.morale + MO.generalNear * dt end
    if calm then u.morale = u.morale + 0.6 * dt end
    -- 伤亡过半又在挨打：越打越慌
    local frac = u.alive / u.n0
    if frac < 0.5 and not calm then u.morale = u.morale - (0.5 - frac) * 4 * dt end
    u.morale = math.clamp(u.morale, -10, u.base + 10)
    -- 疲劳：跑、打会累，站着歇
    if u.running or u.state == "melee" then u.fatigue = min(1, u.fatigue + dt * (u.def.mounted and 0.008 or 0.012))
    else u.fatigue = max(0, u.fatigue - dt * 0.01) end
    -- 溃逃
    if u.state ~= "rout" and (u.morale < MO.rout or (frac < 0.22 and u.morale < MO.waver)) then
      u.state = "rout"
      u.routT = 0
      u.order = { k = "hold" }
      if u.rally <= 0 then u.shattered = true end
      ev("rout", u.id)
      for _, o in ipairs(S.units) do
        if o ~= u and o.side == u.side and o.state ~= "rout" then
          local ox, oz = center(o)
          if (ox - cx) ^ 2 + (oz - cz) ^ 2 < (60 * M) ^ 2 then o.morale = o.morale - MO.allyRout end
        end
      end
    end
    -- 矛兵顶矛：没在打、站着、骑兵从正面冲过来时自动蹲下顶矛
    if u.def.antiCav > 0 then
      local brace = false
      if u.state == "idle" then
        near(cx, cz, 60 * M, function(o)
          if not brace and o.alive and o.u.side ~= u.side and o.u.def.mounted and o.u.running then
            local rel = abs(wrap(angOf(o.x - cx, o.z - cz) - u.dir))
            if rel < 0.9 then brace = true end
          end
        end)
      end
      if brace ~= u.brace then
        u.brace = brace
        ev("brace", u.id, brace and 1 or 0)
      end
    end
  end

  local function checkEnd()
    local live = { 0, 0 }
    for _, u in ipairs(S.units) do
      if u.alive > 0 and u.state ~= "rout" and u.state ~= "gone" then live[u.side] = live[u.side] + 1 end
    end
    local w
    if live[1] == 0 and live[2] == 0 then w = 0
    elseif live[1] == 0 then w = 2
    elseif live[2] == 0 then w = 1
    elseif S.t >= D.TIME_LIMIT then
      -- 到点：剩的兵力多的算赢
      local str = { 0, 0 }
      for _, u in ipairs(S.units) do
        if u.alive > 0 and u.state ~= "rout" then str[u.side] = str[u.side] + u.alive * u.def.value end
      end
      w = (str[1] > str[2]) and 1 or 2
    end
    if w then
      S.winner = w
      S.phase = "over"
      ev("end", w)
      if S.onEnd then S.onEnd(w) end
    end
  end

  function S.step(dt)
    if S.phase == "deploy" then
      S.deployT = S.deployT + dt
      if S.deployT >= D.DEPLOY_TIME or (S.ready[1] and S.ready[2]) then
        S.phase = "battle"
        S.t = 0
        ev("start", 0)
        if S.onStart then S.onStart() end
      end
      return
    end
    if S.phase ~= "battle" then return end
    S.t = S.t + dt
    rebuild()
    for _, u in ipairs(S.units) do stepUnit(u, dt) end
    for _, s in ipairs(S.soldiers) do stepSoldier(s, dt) end
    stepArrows()
    for _, u in ipairs(S.units) do
      -- 兵团在打：有人在打 / 刚挨打
      if u.alive > 0 and u.state ~= "rout" then
        local f = 0
        for _, s in ipairs(u.soldiers) do
          if s.alive and s.st == D.ST.fight then f = f + 1 end
        end
        if f > 0 and u.state ~= "shoot" then u.state = "melee"
        elseif u.state == "melee" and f == 0 and S.t - u.lastHitT > 4 then
          u.state = (u.order.k == "hold") and "idle" or "move"
          if u.order.k == "hold" then
            settle(u)
            reslot(u)
          end
        end
        u.fighting = f
      end
      stepMorale(u, dt)
    end
    checkEnd()
  end
end

return Sim
