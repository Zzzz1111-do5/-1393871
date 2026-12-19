--!optimize 2
-- 全面大战场（服务器）——武器测试场（用户 12-01「然后我需要一个训练场测试 我可以用我的准心发射所有可发射物
--   然后所有坦克 飞机 直升机排成三排 来测试不同角度的效果」）
--   · 进：机库「武器测试场」（客户端 TechUI → Act armoryEnter）。在哪摆：同试驾（Tech.lua chooseRM）——Studio、只发布了一个地点、战场这张图上
--     没在打一局时就在战场这张图上（找一长条最平、没房子、不碰试驾靶道和空中靶区的地）；正在打一局时去训练场区块（射击线南边那片平地）；
--     有训练场地点时传送过去（到了自动进）。进场前跟试驾一样先把那一片地形写好、送过来（同一个加载画面），靶子摆好了才掀开
--   · 人：不出生（没有角色、不坐车），客户端自己一个能飞 / 能走的镜头（Client/Armory.lua），屏幕正中的准星打出去：
--     这里照真游戏那套发（ArmoryDefs 的 how：同 Armor.lua / Air.lua / Weapons.lua / Forts.lua / Tactical.lua / WtMatch.lua 发射时给的参数，
--     同一个 G.launch / G.shell / G.botShot、同一套导引）——伤害、穿深、跳弹、爆反、超压、特效、命中回放都跟对局里一样；
--     有弹道修正（默认开，客户端可关）：按这一发真实的重力、阻力算好抬多少，打在准星那一点上（同车上火控的弹道计算）
--   · 靶子：三排（地面车、固定翼、直升机：ArmoryDefs.rows，科技树每一型 + 树外能生成的），一排里一辆一个朝向（比上一辆多转 30°）；
--     朝向能换成「正面 / 侧面 / 尾部朝我」、整体再转、炮塔转——全服一个靶场，在测试场里的人共用；没人开、不还手、不给分（同试驾的靶车），
--     打掉 20 秒后原处再来一个，R 键把打过的、打掉的一起重摆。一帧最多花 BUDGET 秒摆靶子（几十辆一起摆会卡一下）
--   · 出：客户端长按 H / 点「返回机库」（Act armoryLeave）；这张图要开打一局了（匹配到了）、排进了一局，也送回机库
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Armory = {}

function Armory.init(G)
  local Config, Map = G.Config, G.Map
  local AR = require(RS:WaitForChild("ArmoryDefs"))
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local V, CF = Vector3.new, CFrame.new
  local now = os.clock
  local M = 2.8
  local GY = workspace.Gravity * 0.55   -- 弹道用的重力（同 Ents.lua GRAV）
  local TICK = Config.Tick or 0.1       -- 飞行中的弹每步多少秒（Ents.lua stepShots）
  local BUDGET = 0.004                  -- 摆靶子每帧最多花几秒
  local RangeMap = Map.Range

  -- 测试场自己的远程事件（瞄准一秒十次、按住连发；不挤 Act 的限流）
  local remote = Instance.new("RemoteEvent")
  remote.Name = "Armory"
  remote.Parent = RS:WaitForChild("Remotes")
  G.R.Armory = remote

  local sessions = {}   -- [P] = 会话（见 enterNow）
  local field = nil     -- 全服一个靶场（见 newField）
  G.armorySessions = function() return sessions end   -- 测试用
  G.armoryField = function() return field end         -- 测试用
  function G.armoryOf(P) return sessions[P] end

  local function msg(P, kind, key, ...) if P and P.pl then G.msg(P.pl, kind, key, ...) end end

  ---------------------------------------------------------------- 靶场摆在哪

  -- 每排的型号、每辆占多大一圈（半对角线：怎么转都碰不到旁边那辆）
  local ROWS = { "ground", "air", "heli" }
  local GAP = { ground = 12, air = 20, heli = 16 }
  local function radiusOf(kind, id)
    if kind == "ground" then
      local d = VD.get(id)
      return d and 0.5 * math.sqrt(d.L * d.L + d.W * d.W) or 12
    end
    local d = AD.get(id)
    if not d then return 20 end
    local rot = d.rotor and (d.rotor.r or d.rotor.R) or 0
    local w = math.max(d.W or 0, rot * 2)
    return 0.5 * math.sqrt(d.L * d.L + w * w)
  end
  -- 三排的布局（跟地点无关）：每排的长度、每辆沿排的位置、排和排隔多远
  local plan = nil
  local function layoutPlan()
    if plan then return plan end
    local rows = AR.rows()
    plan = { rows = {}, len = 0 }
    local off = 0
    local prevR = nil
    for ri, kind in ipairs(ROWS) do
      local list, x, maxR = {}, 0, 0
      for _, it in ipairs(rows[kind] or {}) do
        local r = radiusOf(kind, it.id)
        maxR = math.max(maxR, r)
        list[#list + 1] = { it = it, r = r }
      end
      for i, s in ipairs(list) do
        if i > 1 then x += list[i - 1].r + s.r + GAP[kind] end
        s.x = x
      end
      for _, s in ipairs(list) do s.x -= x / 2 end   -- 排的正中在场地中线上
      if prevR then off += prevR + maxR + 60 end
      plan.rows[ri] = { kind = kind, list = list, off = off, len = x, maxR = maxR }
      plan.len = math.max(plan.len, x + 2 * maxR)
      prevR = maxR
    end
    plan.depth = off + (prevR or 0) + (plan.rows[1] and plan.rows[1].maxR or 0)
    return plan
  end
  G.armoryPlan = layoutPlan   -- 测试用

  -- 训练场区块（MapRange）：射击线（w = 3000，往北打）南边那片平地——靶道、直升机坪（u 3950）、跑道（西边）都不碰；
  --   人站在射击线和第一排之间往南看，打出去都往南飞，不会落进别人的靶道
  local function siteZone()
    local P0 = layoutPlan()
    local u, w = 0, 3650 + P0.depth / 2
    local x, z = RangeMap.toWorld(u, w)
    return { c = V(x, Map.height(x, z), z), dir = V(1, 0, 0), right = V(0, 0, 1), where = "zone" }
  end

  -- 起伏的战场图（阿哈加尔……）：找一长条最平、没房子、不在试驾靶道 / 空中靶区上的地。先粗扫（每 400 格一个候选，东西、南北两个方向，
  --   每个只看 6 个点），留最平的 40 个再细看（13 × 5 个点）。一张图算一次（开服第一次进测试场时，中间让帧）
  local siteCache = {}
  local function distSeg(px, pz, ax, az, bx, bz)
    local dx, dz = bx - ax, bz - az
    local L2 = dx * dx + dz * dz
    local t = (L2 > 1e-6) and math.clamp(((px - ax) * dx + (pz - az) * dz) / L2, 0, 1) or 0
    local qx, qz = ax + dx * t - px, az + dz * t - pz
    return math.sqrt(qx * qx + qz * qz)
  end
  local function siteScan(rm, where)
    local key = tostring(Map.id) .. ":" .. where
    if siteCache[key] then return siteCache[key] end
    local P0 = layoutPlan()
    local half, dep = P0.len / 2 + 80, P0.depth / 2 + 260   -- 排的半长、场地的半宽（第一排前面再留人站的地方）
    local SR = (Map.SEA_R or Map.R or 12288) - math.max(half, dep) - 400
    local B = Map.BASES or {}
    local camps = {}
    for _, b in pairs(B) do if b.camp then camps[#camps + 1] = b.camp end end
    local air = rm and rm.airTarget and rm.airTarget() or nil
    -- 不碰：两头基地之间那条试驾靶道（坦克往对面基地那边打）、空中靶区、据点（村子、房子）
    local function bad(x, z)
      if #camps >= 2 and distSeg(x, z, camps[1].x, camps[1].z, camps[2].x, camps[2].z) < 2100 then return true end
      if air and (V(x, 0, z) - V(air.X, 0, air.Z)).Magnitude < 3000 then return true end
      for _, p in ipairs(Map.POINTS or {}) do
        if (p.x - x) ^ 2 + (p.z - z) ^ 2 < 900 * 900 then return true end
      end
      if Map.inBase and Map.inBase(x, z, 200) then return true end
      return false
    end
    local function score(c, dir, right, nu, nw)
      local lo, hi, n = 1e9, -1e9, 0
      for i = 0, nu - 1 do
        for k = 0, nw - 1 do
          local p = c + dir * (-half + 2 * half * i / (nu - 1)) + right * (-dep + 2 * dep * k / (nw - 1))
          if bad(p.X, p.Z) then return nil end
          local h = Map.height(p.X, p.Z)
          if h < 1 then return nil end   -- 水
          lo, hi = math.min(lo, h), math.max(hi, h)
          if Map.bldAt and Map.bldAt(p.X, p.Z, 30) then n += 1 end
        end
      end
      return (hi - lo) + n * 60
    end
    local cand, nT, tScan = {}, 0, now()
    local DIRS = { { V(1, 0, 0), V(0, 0, 1) }, { V(0, 0, 1), V(-1, 0, 0) } }
    for x = -SR, SR, 400 do
      for z = -SR, SR, 400 do
        for _, D in ipairs(DIRS) do
          local c = V(x, 0, z)
          local sc = score(c, D[1], D[2], 3, 2)
          if sc then cand[#cand + 1] = { c = c, d = D, s = sc } end
          nT += 1
          if nT % 60 == 0 then task.wait() end
        end
      end
    end
    table.sort(cand, function(a, b) return a.s < b.s end)
    local best = nil
    for i = 1, math.min(40, #cand) do
      local k = cand[i]
      local sc = score(k.c, k.d[1], k.d[2], 13, 5)
      if sc and (not best or sc < best.s) then best = { c = k.c, d = k.d, s = sc } end
      if i % 4 == 0 then task.wait() end
    end
    local site
    if best then
      -- 朝哪边是「第一排前面」：人站在离图中心近的那一边往外看（打出去往图外飞，不往试驾靶道那边飞）
      local right = best.d[2]
      if right:Dot(V(-best.c.X, 0, -best.c.Z)) > 0 then right = -right end
      site = { c = V(best.c.X, Map.height(best.c.X, best.c.Z), best.c.Z), dir = best.d[1], right = right, where = where, relief = best.s }
    else
      -- 没找到（整张图都是山）：退回试驾的第一条靶道前面
      local p, d = V(0, 0, 0), V(0, 0, -1)
      if rm and rm.lane then p, d = rm.lane(1) end
      local c = p + d * 900
      site = { c = V(c.X, Map.height(c.X, c.Z), c.Z), dir = V(-d.Z, 0, d.X), right = d, where = where }
    end
    siteCache[key] = site
    G.armoryScanT = now() - tScan   -- 测试用：找地方花了多久（中间让帧：一帧最多看 60 个候选）
    return site
  end
  G.armorySiteScan = siteScan   -- 测试用

  ---------------------------------------------------------------- 靶场（全服一个）

  -- 一辆靶子朝哪（单位向量，水平）：错开（第一排前面那一侧算正面，一辆比一辆多转 30°）/ 正面 / 侧面 / 尾部朝着点「朝向」时的镜头；再整体转 rot 度
  local function rotY(v, deg)
    local a = math.rad(deg)
    local c, s = math.cos(a), math.sin(a)
    return V(v.X * c - v.Z * s, 0, v.X * s + v.Z * c)
  end
  local function faceOf(F, s)
    local f
    if F.mode ~= "stagger" and F.cam then
      local to = V(F.cam.X - s.pos.X, 0, F.cam.Z - s.pos.Z)
      to = (to.Magnitude > 1) and to.Unit or -F.site.right
      if F.mode == "front" then f = to
      elseif F.mode == "side" then f = rotY(to, 90)
      else f = -to end
    else
      f = rotY(-F.site.right, 30 * (s.i - 1))
    end
    f = rotY(f, F.rot or 0)
    return (f.Magnitude > 0.01) and f.Unit or V(0, 0, -1)
  end

  local function newField(rm, where)
    local P0 = layoutPlan()
    local site = (where == "zone") and siteZone() or siteScan(rm, where)
    local F = { where = where, rm = rm, site = site, slots = {}, queue = {}, mode = "stagger", rot = 0, tur = 0, gen = 0,
      team = "def", players = {}, born = now(), emptyAt = now() }   -- emptyAt：开了没人进来（加载半路走了）也会收掉
    local c, dir, right = site.c, site.dir, site.right
    local first = -P0.depth / 2 + P0.rows[1].maxR
    for ri, row in ipairs(P0.rows) do
      for i, e in ipairs(row.list) do
        local p = c + dir * e.x + right * (first + row.off)
        local s = { row = ri, i = i, kind = row.kind, id = e.it.id, key = e.it.key, keys = e.it.keys, nat = e.it.nat, extra = e.it.extra, r = e.r,
          pos = V(p.X, Map.height(p.X, p.Z), p.Z) }
        table.insert(F.slots, s)
      end
    end
    F.total = #F.slots
    -- 人从哪开始看：第一排正中前面 150 格、离地 17 格（约 6 米），面朝靶子
    local s0 = c + right * (first - P0.rows[1].maxR - 150)
    local eye = V(s0.X, Map.height(s0.X, s0.Z) + 17, s0.Z)
    F.start = CFrame.lookAt(eye, c + V(0, 4, 0))
    return F
  end

  -- 收掉这一格现在的靶子（活着的、残骸都收）：活着就收走的车 / 飞机还在 Armor.lua / Air.lua 的车表里（G.removeEnt 不管那两张表，
  --   被打掉的它们自己会去掉）——一起拿掉，不然重摆几次以后每帧都要多扫几百辆死车
  local function unlist(list, e)
    if not list then return end
    for i, x in ipairs(list) do
      if x == e then table.remove(list, i) return end
    end
  end
  local function slotGone(s)
    local e = s.e
    s.e, s.deadAt, s.hit = nil, nil, nil
    if e then
      e.armSlot = nil
      pcall(G.removeEnt, e)
      unlist(e.air and G.aircraft or G.vehicles, e)
    end
  end
  local function enqueue(F, s)
    if s.queued then return end
    s.queued = true
    table.insert(F.queue, s)
  end

  -- 摆一辆：照试驾的靶车（Tech.lua markDummy）——不给分、电脑车不打、没人开的不收走；Driver 0：灯不亮、发动机不响（几十辆一起亮灯太费）
  local function spawnSlot(F, s)
    s.queued = nil
    if s.e then slotGone(s) end
    local face = faceOf(F, s)
    local e
    if s.kind == "ground" then
      local ok, ee = pcall(G.spawnGroundVeh, F.team, s.id, CFrame.lookAt(s.pos, s.pos + face), false, nil, nil)
      if ok then e = ee else G.reportError("武器测试场摆车 " .. s.id, ee) end
    else
      local d = AD.get(s.id)
      local g = AD.ground(Map, s.pos.X, s.pos.Z)
      local p = V(s.pos.X, g + ((d and d.gearH) or 5), s.pos.Z)
      local ok, ee = pcall(G.spawnAircraft, F.team, s.id, CFrame.lookAt(p, p + face), nil, nil, 1)
      if ok then e = ee else G.reportError("武器测试场摆飞机 " .. s.id, ee) end
    end
    if not e then s.fail = true return end
    s.fail = nil
    e.noScore, e.testDummy = true, true
    e.emptyAt, e.resP = nil, nil
    e.armSlot = s
    s.e = e
    if e.air then e.fuel = 1 end
    -- 炮塔转了的（F.tur）新摆出来的也跟着转
    if not e.air and F.tur ~= 0 and e.def and e.def.turret then
      e.ty = VD.arcYaw(e.def, F.tur % 360)
      e.model:SetAttribute("Ty", e.ty)
    end
    local m = e.model
    m:SetAttribute("TestDummy", true)
    m:SetAttribute("ArmTarget", true)
    m:SetAttribute("ArmRow", s.row)
    m:SetAttribute("ArmNo", s.i)
    if s.key then m:SetAttribute("TreeKey", s.key) end
    if s.keys and #s.keys > 1 then m:SetAttribute("ArmKeys", table.concat(s.keys, ",")) end
    if s.extra then m:SetAttribute("ArmExtra", true) end
    local od = e.onDeath
    e.onDeath = function(self, src)
      if od then od(self, src) end
      if s.e == self then s.deadAt = now() end
    end
  end

  local function fieldPlayers(F)
    local n = 0
    for _ in pairs(F.players) do n += 1 end
    return n
  end
  local function destroyField(F)
    if not F then return end
    for _, s in ipairs(F.slots) do slotGone(s) end
    table.clear(F.queue)
    F.dead = true
    if field == F then field = nil end
  end
  G.armoryDestroyField = function() destroyField(field) end   -- 测试用

  -- 全部按现在的朝向摆一遍（换了朝向、整体转、炮塔转）：活着的挪过去，打掉的等重摆时按新朝向出来
  local function applyFacing(F)
    for _, s in ipairs(F.slots) do
      local e = s.e
      if e and e.alive and e.root then
        local face = faceOf(F, s)
        if not e.air then
          local d = e.def
          local ok, base = pcall(G.vehBaseAt, d, s.pos.X, s.pos.Z, face)
          if ok and base then G.moveEnt(e, base * CF(0, d.H / 2, 0)) end
          if d.turret then
            e.ty = VD.arcYaw(d, F.tur % 360)
            e.model:SetAttribute("Ty", e.ty)
          end
        else
          local p = e.root.CFrame.Position
          G.moveEnt(e, CFrame.lookAt(p, p + face))
          e.vel = V()
        end
      end
    end
  end

  ---------------------------------------------------------------- 打中的靶子记一下（重摆时只换打过的、打掉的）
  --   炮弹 / 火箭弹 / 导弹直接打中（Wt.lua G.wtShellHit：穿深、跳弹、弹孔）、别的伤害（Ents.lua G.damageEnt：爆炸、机枪、航炮）都先过这里
  local shellHit0, damage0 = G.wtShellHit, G.damageEnt
  if shellHit0 then
    G.wtShellHit = function(e, s, res)
      if e and e.armSlot then e.armSlot.hit = true end
      return shellHit0(e, s, res)
    end
  end
  if damage0 then
    G.damageEnt = function(e, amt, src, head)
      if e and e.armSlot then e.armSlot.hit = true end
      return damage0(e, amt, src, head)
    end
  end
  -- 靶子被打掉不发 entDied：WtMatch.lua 那条全服击杀信息（左边那一栏）会把打靶刷到正在打仗的人屏幕上；
  --   记击毁、计分本来就跳过 noScore 的靶子，打的人自己照样有「击毁」（Wt.lua 命中提示、Armor / Air 的 ui.vehKilled）
  local emit0 = G.emit
  G.emit = function(ev, a, ...)
    if ev == "entDied" and type(a) == "table" and a.armSlot then return end
    return emit0(ev, a, ...)
  end

  ---------------------------------------------------------------- 进、出

  local function pushInfo(P, S)
    local F = S.field
    if not F or not P.pl then return end
    local site = F.site
    local P0 = layoutPlan()
    local nG, nA, nH = #P0.rows[1].list, #P0.rows[2].list, #P0.rows[3].list
    remote:FireClient(P.pl, { op = "on", start = F.start, c = site.c, dir = site.dir, right = site.right, R = AR.R, up = AR.UP, where = F.where,
      n = { nG, nA, nH }, mode = F.mode, rot = F.rot, tur = F.tur, nukeOk = F.where ~= "zone" })
  end
  local function pushState(F)
    for P in pairs(F.players) do
      if P.pl then remote:FireClient(P.pl, { op = "state", mode = F.mode, rot = F.rot, tur = F.tur, left = #F.queue, total = F.total }) end
    end
  end

  local function leaveNow(P, why)
    local S = sessions[P]
    if not S then return end
    sessions[P] = nil
    P.inArmory = nil
    local F = S.field
    if F then
      F.players[P] = nil
      if fieldPlayers(F) == 0 then F.emptyAt = now() end
    end
    if P.pl then
      pcall(function() P.pl:SetAttribute("Armory", nil) end)
      pcall(function() P.pl:SetAttribute("TestDriveAt", nil) end)
      remote:FireClient(P.pl, { op = "off" })
      msg(P, "info", why or "arm.back")
    end
    if G.pushOne then G.pushOne(P) end
  end
  G.armoryLeave = leaveNow

  local waiting = {}   -- [P] = true：靶场还没好，等着（好了自动进）
  local building = false   -- 正在找地方、开靶场（见 enterNow）
  local function enterNow(P)
    if sessions[P] or P.alive or not P.pl then return end
    if G.inMatch and G.inMatch(P) then return end   -- 局内（这一局算他的）不能去，同试驾
    if P.queued then msg(P, "bad", "arm.queued") return end
    if now() < (P.canDeployAt or 0) then msg(P, "info", "tree.waitDeploy", math.ceil((P.canDeployAt or 0) - now())) return end
    -- 有训练场地点（Places.lua）：传送过去（到了自动进）；传不过去就在本服务器
    if G.teleport and G.placeFor and G.placeFor("range") and not (G.placeTpOffFor and G.placeTpOffFor[P.pl]) then
      local function here()
        G.placeTpOffFor = G.placeTpOffFor or {}
        G.placeTpOffFor[P.pl] = true
        msg(P, "info", "place.rangeHere")
        if G.P[P.pl] == P and not P.alive then task.defer(G.ACT.armoryEnter, P) end
      end
      if G.teleport(P, "range", { arm = true }, here) then return end
    end
    if not G.testRM then return end
    local rm, where, ready = G.testRM()
    if not ready then   -- 开服头一会儿：战场的图还在生成 / 训练场区块还在后台建——好了自动接着进
      if where == "zone" and G.ensureRange then G.ensureRange() end
      msg(P, "info", (where == "zone") and "arm.busyZone" or "arm.busySnow")
      if waiting[P] then return end
      waiting[P] = true
      task.spawn(function()
        local t0 = now()
        while now() - t0 < 180 do
          task.wait(0.5)
          if G.P[P.pl] ~= P or not waiting[P] then break end
          local _, w, ok = G.testRM()
          if ok then break end
          if w == "zone" and G.ensureRange then G.ensureRange() end
        end
        local go = waiting[P]
        waiting[P] = nil
        if go and G.P[P.pl] == P and not P.alive and not sessions[P] then
          local _, _, ok = G.testRM()
          if ok then G.try("武器测试场", enterNow, P) end
        end
      end)
      return
    end
    waiting[P] = nil
    if where == "zone" and G.testBattleSnow and G.testBattleSnow() then msg(P, "info", "arm.inZone") end
    -- 靶场：全服一个；在别处（战场的图开打了，这次在训练场区块）的那个先收掉，同在测试场里的人送回机库
    if field and (field.where ~= where or field.dead) then
      for Q, S in pairs(sessions) do if S.field == field then leaveNow(Q, "arm.moved") end end
      destroyField(field)
    end
    -- 两个人几乎同时点（第一次找地方要算一会儿、中间让帧）：后点的等先点的算完，用同一个靶场
    local tb = now()
    while building and now() - tb < 90 do task.wait(0.2) end
    if G.P[P.pl] ~= P or P.alive or sessions[P] then return end
    local F = field
    if not F or F.dead or F.where ~= where then
      msg(P, "info", "arm.building")
      building = true
      local okB, F2 = pcall(newField, rm, where)
      building = false
      if not okB then error(F2, 0) end
      F = F2
      field = F
      F.team = (P.team == "def") and "atk" or "def"   -- 靶子算第一个进来的人对面那一队（界面上是敌人的颜色）
    end
    -- 先把那一片地形写好、送过来（同试驾：加载画面「武器测试场」）：三排靶子沿排每 600 格一圈、人站的地方
    local pts = { { p = F.start.Position, rad = 4 } }
    local P0 = layoutPlan()
    for _, row in ipairs(P0.rows) do
      for x = -row.len / 2, row.len / 2 + 1, 600 do
        local p = F.site.c + F.site.dir * x + F.site.right * (-P0.depth / 2 + P0.rows[1].maxR + row.off)
        table.insert(pts, { p = p, rad = 2 })
      end
    end
    -- 第五个参数：客户端的镜头先摆到人站的地方（进图前先加载，Tech.lua prepArea ④）
    if G.testPrep and not G.testPrep(P, F.start.Position, pts, "armory", { cf = (typeof(F.start) == "CFrame") and F.start or nil, where = "test" }) then
      if G.P[P.pl] == P then pcall(G.msg, P.pl, "testLoad", 1, "fail") end
      return
    end
    if G.P[P.pl] ~= P or P.alive or (G.inMatch and G.inMatch(P)) or F.dead then
      pcall(G.msg, P.pl, "testLoad", 1, "fail")
      return
    end
    local S = { P = P, field = F, next = {}, o = F.start.Position, d = F.start.LookVector, aimT = now(), t0 = now(), belt = {} }
    -- 打出去算哪一队：本队（靶子是对面的）；跟靶子同一队的人（靶场是对面那队的人先开的）算「训练场」——不然打不动自己队的车
    S.team = (P.team ~= F.team) and P.team or "range"
    sessions[P] = S
    F.players[P] = true
    F.emptyAt = nil
    P.inArmory = true
    pcall(function() P.pl:SetAttribute("Armory", true) end)
    -- 客户端 DayNight：测试场里一直是白天（同试驾）
    pcall(function() P.pl:SetAttribute("TestDriveAt", workspace:GetServerTimeNow()) end)
    pushInfo(P, S)
    -- 还没摆的（新开的靶场；上一个人加载半路走了、靶场开着却是空的）都排上
    for _, s in ipairs(F.slots) do
      if not s.e and not s.queued then enqueue(F, s) end
    end
    -- 靶子都摆好了再掀开加载画面（几十辆一起出来，客户端搭模型那几秒盖着）：进度接着 0.94 往上走
    local t0 = now()
    while #F.queue > 0 and now() - t0 < 60 and sessions[P] == S do
      pcall(G.msg, P.pl, "testLoad", 0.94 + 0.05 * (1 - #F.queue / math.max(1, F.total)), "targets", "armory")
      task.wait(0.25)
    end
    if sessions[P] ~= S then return end
    G.armoryReadyT = now() - t0   -- 测试用：摆靶子等了多久
    pcall(G.msg, P.pl, "testLoad", 1, "in")
    local P1 = layoutPlan()
    msg(P, "info", "arm.on", #P1.rows[1].list, #P1.rows[2].list, #P1.rows[3].list)
    pushState(F)
    if G.pushOne then G.pushOne(P) end
  end

  G.ACT.armoryEnter = function(P)
    if P.armBusy and now() - P.armBusy < 10 then return end   -- 加载的这几秒里再点一下不算
    P.armBusy = now()
    local ok, err = pcall(enterNow, P)
    P.armBusy = nil
    if not ok then error(err, 0) end
  end
  G.ACT.armoryLeave = function(P) waiting[P] = nil leaveNow(P) end

  -- 在测试场里的人点了试驾 / 出击 / 开战（机库这时候藏着，正常点不到；客户端晚一步的、传送来的）：先退出测试场再照常走
  for _, op in ipairs({ "testDrive", "deployVeh", "matchJoin" }) do
    local f0 = G.ACT[op]
    if f0 then
      G.ACT[op] = function(P, ...)
        if sessions[P] then leaveNow(P) end
        waiting[P] = nil
        return f0(P, ...)
      end
    end
  end
  -- 这张图要开打一局了（匹配到了）：在这张图上的测试场收掉（靶场就在战场里），人回机库；排进了一局的也回去
  G.on("matchFound", function()
    if field and field.where == "battle" then
      for Q, S in pairs(sessions) do if S.field == field then leaveNow(Q, "arm.match") end end
      destroyField(field)
    end
  end)
  G.on("left", function(P)
    waiting[P] = nil
    leaveNow(P)
  end)

  ---------------------------------------------------------------- 发射

  -- 弹道修正：按这一发真实的重力（gs 倍 Ents 的 GRAV）、阻力（drag：速度平方阻力）、每步 TICK 秒一格一格地算（同 Ents.lua stepShots），
  --   抬多少能落在 aim 那一点上（同车上火控的超高角）；打不到返回 nil（照准星方向直接打）
  local function arcHeight(o, vel, gs, drag, horizD, hd)
    local pos, v, t = o, vel, 0
    local g = V(0, -GY * gs * TICK, 0)
    while t < 40 do
      v += g
      if drag then v -= v * math.min(0.5, drag * v.Magnitude * TICK) end
      local np = pos + v * TICK
      local d0, d1 = (pos - o):Dot(hd), (np - o):Dot(hd)
      if d1 >= horizD then
        local f = (horizD - d0) / math.max(d1 - d0, 1e-6)
        return pos.Y + (np.Y - pos.Y) * f
      end
      if np.Y < o.Y - 6000 or d1 <= d0 then return nil end
      pos = np
      t += TICK
    end
    return nil
  end
  local function solve(o, aim, speed, gs, drag)
    if typeof(aim) ~= "Vector3" or speed <= 0 then return nil end
    local to = aim - o
    local hz = V(to.X, 0, to.Z)
    local D = hz.Magnitude
    if D < 4 then return nil end
    local hd = hz / D
    local th = math.atan2(to.Y, D)
    local function dirOf(a) return hd * math.cos(a) + V(0, math.sin(a), 0) end
    for _ = 1, 10 do
      local y = arcHeight(o, dirOf(th) * speed, gs, drag, D, hd)
      if not y then return nil end
      local err = aim.Y - y
      if math.abs(err) < 0.25 then break end
      th = math.clamp(th + math.atan2(err, D) * 0.9, -1.4, 1.2)
    end
    return dirOf(th)
  end
  G.armorySolve = solve   -- 测试用

  local function spread(dir, deg)
    if not deg or deg <= 0 then return dir end
    local s = math.rad(deg)
    return (dir + V((math.random() - 0.5) * 2 * s, (math.random() - 0.5) * 2 * s, (math.random() - 0.5) * 2 * s)).Unit
  end
  local function gauss() return (math.random() + math.random() + math.random() - 1.5) * 2 end
  -- 顺着准星线导引（同 Armor.lua G.atgmStep 的半自动有线制导：车上是「炮长瞄准线」——这里人就是炮长，线从镜头顺着准星出去，
  --   客户端一秒十次报镜头）：出筒先加速到 vmax，往线上靠，转弯角速度有上限；人走了（退出测试场）就直着飞
  local function lineStep(s, dt)
    s.age = (s.age or 0) + dt
    local sp = s.vel.Magnitude
    local vmax = s.vmax or sp
    sp = math.min(vmax, sp + vmax * 1.2 * dt)
    local dir = (sp > 0.01 and s.vel.Unit) or V(0, 0, -1)
    local S = s.armSes
    if S and sessions[S.P] == S and s.age > 0.2 then
      local o, ld = S.o, S.d
      local along = math.max(0, (s.pos - o):Dot(ld))
      local want = (o + ld * (along + sp * 0.4)) - s.pos
      if want.Magnitude > 0.01 then
        want = want.Unit
        local ang = math.acos(math.clamp(dir:Dot(want), -1, 1))
        local maxA = (s.turn or 2.4) * dt
        if ang > 1e-4 then dir = dir:Lerp(want, math.min(1, maxA / ang)).Unit end
      end
    end
    s.vel = dir * sp
    s.fixT = (s.fixT or 0) - dt
    if s.fixT <= 0 then
      s.fixT = 0.15
      G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel })
    end
    return false
  end
  -- 航空火箭弹：同 Air.lua guideRocket（四分之一重力往下沉；飞行用的重力 AirDefs.GRAV）
  local function airRocketStep(s, dt)
    s.age = (s.age or 0) + dt
    s.vel += V(0, -AD.GRAV * 0.25, 0) * dt
    return false
  end
  local function aimDir(S, o, dir, aim, speed, gs, drag)
    if S.fcs == false or not aim then return dir end
    return solve(o, aim, speed, gs, drag) or dir
  end
  local function groundAt(x, z) return V(x, Map.ground and Map.ground(x, z) or Map.height(x, z), z) end
  local function flatDist(a, b) return V(a.X - b.X, 0, a.Z - b.Z).Magnitude end

  -- FIRE[how](S, e 武器表项, src, o 出膛点, dir 准星方向, aim 准星那一点或 nil, tgt 准星下的靶子或 nil)
  local FIRE = {}
  -- 坦克炮、双联机关炮（Ballistics 认得的炮）：同 Armor.lua fire 的 shell 分支——弹种真实初速、重力、阻力；霰弹按弹丸射线；炮射导弹顺着准星线
  FIRE.bal = function(S, E, src, o, dir, aim)
    local w = VD.W[E.wid]
    local ww, a = G.tankWeaponOf(E.wid, w, E.am)
    local trf
    ww, a, trf = G.beltRound(S.belt, E.wid, w, ww, a)
    if a and a.pellets then
      local pw = ww.pelletW
      if not pw then
        pw = { dmg = w.dmg * a.pdmg, range = a.range * BAL.S, vs = ww.vs, fx = "lmg", spread = a.coneDeg }
        ww.pelletW = pw
      end
      local d = aim and (aim - o).Unit or dir
      for _ = 1, a.pellets do G.botShot(o, o + d * pw.range, pw, src, {}, a.coneDeg) end
    elseif a and a.cls == "atgm" then
      local vm = a.v0 * BAL.S
      G.launch({ kind = "missile", pos = o + dir * 2, vel = dir * vm * 0.7, w = ww, src = src, ignore = {},
        life = (a.range or 5000) * BAL.S / vm + 2, step = lineStep, armSes = S, vmax = vm, turn = a.turn or 2.2, age = 0 })
    elseif a then
      local v0, drag, gs = BAL.launchArgs(a)
      local d = aimDir(S, o, dir, aim, v0, gs, drag)
      G.launch({ kind = "shell", pos = o, vel = d * v0, grav = true, gscale = gs, drag = drag, tracer = G.trOf and G.trOf(a, trf) or a.tr, cls = a.cls, w = ww, src = src, ignore = {},
        life = 60, sab = BAL.sabotOf and BAL.sabotOf(a) or nil })
    end
  end
  -- 别的车载炮（机关炮、高炮、BMP 的低压炮……）：同 Armor.lua 没有弹种表的 shell
  FIRE.vshell = function(S, E, src, o, dir, aim)
    local w = VD.W[E.wid]
    local gs = w.drop / 0.55
    local d = aimDir(S, o, dir, aim, w.speed, gs, nil)
    G.launch({ kind = "shell", pos = o, vel = d * w.speed, grav = true, gscale = gs, w = w, src = src, ignore = {}, life = 60 })
  end
  -- 自动榴弹发射器（AG-30M）：同 Armor.lua agl
  FIRE.agl = function(S, E, src, o, dir, aim)
    local w = VD.W[E.wid]
    local gs = w.drop / 0.55
    local d = aimDir(S, o, dir, aim, w.speed, gs, nil)
    G.launch({ kind = "shell", pos = o, vel = d * w.speed, grav = true, gscale = gs, w = w, src = src, ignore = {}, life = 30, cls = "he" })
  end
  -- 车载机枪：直射判定（G.botShot，同 Armor.lua gun）
  FIRE.vgun = function(S, E, src, o, dir, aim)
    local w = VD.W[E.wid]
    local d = aim and (aim - o).Unit or dir
    G.botShot(o, o + spread(d, w.spread) * w.range, w, src, {}, 0)
  end
  -- 反坦克导弹：顺着准星线（同 Armor.lua atgm）；「攻击-T」按选的那种弹
  FIRE.vatgm = function(S, E, src, o, dir)
    local w = VD.W[E.wid]
    local ww = w
    if E.am and G.tankWeaponOf then ww = G.tankWeaponOf(E.wid, w, E.am) end
    G.launch({ kind = "missile", pos = o + dir * 1.5, vel = dir * w.speed * 0.5, w = ww, src = src, ignore = {}, life = w.range / w.speed + 3,
      step = lineStep, armSes = S, vmax = w.speed, turn = w.turn or 2.4, age = 0 })
  end
  -- 车载火箭巢：无控（G.vehRocketStep：四分之一重力）
  FIRE.vrkt = function(S, E, src, o, dir, aim)
    local w = VD.W[E.wid]
    local d = aimDir(S, o, dir, aim, w.speed, 0.25 / 0.55, nil)
    local sp = w.spread or 0.01
    d = (d + V((math.random() - 0.5) * 2 * sp, (math.random() - 0.5) * 2 * sp, (math.random() - 0.5) * 2 * sp)).Unit
    G.launch({ kind = "rocket", pos = o + d * 0.6, vel = d * w.speed, w = w, src = src, ignore = {}, life = w.range / w.speed + 1,
      step = G.vehRocketStep, age = 0 })
  end
  -- 地空导弹（铠甲、箭-1、PGL-625）：飞行参数 AirDefs.W，同 Armor.lua sam——准星下有靶子就追它，没有就飞向那一点
  FIRE.vsam = function(S, E, src, o, dir, aim, tgt)
    local aw = AD.W[E.wid]
    G.launch({ kind = "missile", pos = o, vel = dir * 80 + V(0, 12, 0), w = aw, src = src, ignore = {}, life = aw.life or 13,
      step = G.airGuideMissile, age = 0, tgt = tgt, tgId = tgt and tgt.id or nil, aimPt = (not tgt) and aim or nil, team = S.team })
  end
  -- 车载榴弹炮、火箭炮：落在准星那一点（同 Armor.lua arty 的散布、飞行时间；不管射程）
  FIRE.varty = function(S, E, src, o, dir, aim)
    if not aim then return false end
    local w = VD.W[E.wid]
    local dist = flatDist(aim, o)
    local sc = (w.scatter or 10) + dist * (w.scatterK or 0.01)
    local a, r = math.random() * math.pi * 2, math.sqrt(math.random()) * sc
    local x, z = aim.X + math.cos(a) * r, aim.Z + math.sin(a) * r
    if w.rkt and G.mlrsFire then   -- 火箭炮（M270，12-11 第七十五包）：同 Armor.lua——看得见的火箭弹，出去的方向按射程抬（VehDefs.mlrsElev），照弧线落到点上
      local h = V(aim.X - o.X, 0, aim.Z - o.Z)
      h = (h.Magnitude > 1) and h.Unit or V(0, 0, -1)
      local el = math.rad(VD.mlrsElev(w, dist))
      G.mlrsFire(o, h * math.cos(el) + V(0, math.sin(el), 0), groundAt(x, z), w, src, {}, nil)
      return
    end
    G.shell(groundAt(x, z), w, src, w.flight + dist / 700, o)
  end
  -- 航炮：同 Air.lua stepGuns（一发一发、高斯散布）
  local agunW = {}
  FIRE.agun = function(S, E, src, o, dir, aim)
    local w = AD.W[E.wid]
    local d = aimDir(S, o, dir, aim, w.speed, 0.08, nil)
    local sp = (w.disp or 0.0045) + (w.door and 0.01 or 0)
    local right = d:Cross(V(0, 1, 0))
    if right.Magnitude < 1e-3 then right = V(1, 0, 0) end
    right = right.Unit
    local up = right:Cross(d).Unit
    d = (d + right * (gauss() * sp) + up * (gauss() * sp)).Unit
    local ww = agunW[E.wid]
    if not ww then
      ww = { dmg = w.dmg, splash = w.splash, vs = w.vs, id = w.id, fx = "agun" }   -- 同 Air.lua stepGuns 给每发的那份
      agunW[E.wid] = ww
    end
    G.launch({ kind = "shell", pos = o + d * 2, vel = d * w.speed, grav = true, gscale = 0.08, w = ww, src = src, ignore = {}, life = w.range / w.speed + 0.2 })
  end
  -- 空空 / 空地导弹：同 Air.lua fireStore（抛射、从 0 加速、导引头）；准星下有靶子就追它，空地弹没有靶子飞向那一点，
  --   空空弹没有靶子照「不锁就打」自己找（主动雷达弹疯狗、红外弹盯前面）
  local function missile(S, E, src, o, dir, aim, tgt)
    local w = AD.W[E.wid]
    local ej = w.eject
    local EJ = ej and (type(ej) == "table" and ej or AD.EJ[ej]) or nil
    local search = nil
    if not tgt and w.kind == "aam" then search = (w.seeker == "radar" and w.act and "arh") or (w.seeker ~= "radar" and "ir") or nil end
    G.launch({ kind = "missile", pos = o, vel = EJ and (dir * EJ.f - V(0, EJ.d, 0)) or (dir * 4),
      w = w, src = src, ignore = {}, life = (w.life or 8) + (EJ and EJ.t or 0),
      step = G.airGuideMissile, age = 0, ejT = EJ and EJ.t or nil, ax = dir, tgt = tgt, tgId = tgt and tgt.id or nil,
      aimPt = (not tgt and w.kind == "agm") and aim or nil, search = search, team = S.team, wid = E.wid })
  end
  FIRE.aam = missile
  FIRE.agm = missile
  -- 炸弹：从镜头这儿按俯冲投弹的速度扔出去（200 米 / 秒，弹道修正按真实重力算好落在准星那一点）；制导炸弹再往准星下的靶子 / 那一点滑（同 Air.lua guideBomb）
  FIRE.bomb = function(S, E, src, o, dir, aim, tgt)
    local w = AD.W[E.wid]
    local sp = 200 * M
    local d = aimDir(S, o, dir, aim, sp, AD.GRAV / GY, nil)
    G.launch({ kind = "bomb", pos = o + d * 3, vel = d * sp, w = w, src = src, ignore = {}, life = 30,
      step = G.airBombStep, age = 0, tgt = tgt, tgId = tgt and tgt.id or nil, aimPt = aim })
  end
  -- 航空火箭弹（同 Air.lua 的 rkt）
  FIRE.arkt = function(S, E, src, o, dir, aim)
    local w = AD.W[E.wid]
    local d = aimDir(S, o, dir, aim, w.speed, AD.GRAV * 0.25 / GY, nil)
    d = (d + V((math.random() - 0.5) * 0.02, (math.random() - 0.5) * 0.02, (math.random() - 0.5) * 0.02)).Unit
    G.launch({ kind = "rocket", pos = o + d * 3, vel = d * w.speed, w = w, src = src, ignore = {}, life = w.range / w.speed + 1,
      step = airRocketStep, age = 0 })
  end
  -- 步兵：火箭筒（同 Weapons.lua proj：整个重力往下掉）、便携防空导弹（lock：追准星下的靶子）、迫击炮、手雷、枪
  FIRE.proj = function(S, E, src, o, dir, aim)
    local w = Config.Weapons[E.wid]
    local d = aimDir(S, o, dir, aim, w.speed, w.drop and 1 or 0, nil)
    d = spread(d, w.spread)
    G.launch({ kind = "rocket", pos = o, vel = d * w.speed, grav = w.drop, w = w, src = src, ignore = {}, life = w.range / w.speed + 1 })
  end
  FIRE.lock = function(S, E, src, o, dir, aim, tgt)
    local w = Config.Weapons[E.wid]
    local d = tgt and (tgt.root.CFrame.Position - o).Unit or dir
    G.launch({ kind = "missile", pos = o, vel = d * w.speed, w = w, src = src, ignore = {}, target = tgt, life = w.range / w.speed + 2 })
  end
  FIRE.mortar = function(S, E, src, o, dir, aim)
    if not aim then return false end
    local w = Config.Weapons[E.wid]
    local d = flatDist(aim, o)
    local sc = d * 0.025
    local a = math.random() * math.pi * 2
    local x, z = aim.X + math.cos(a) * sc * math.random(), aim.Z + math.sin(a) * sc * math.random()
    G.shell(groundAt(x, z), w, src, w.flight + d / 400, o)
  end
  FIRE.throw = function(S, E, src, o, dir, aim)
    local w = Config.Weapons[E.wid]
    local tp = aim or (o + dir * w.range)
    local flat = V(tp.X - o.X, 0, tp.Z - o.Z)
    local d = math.min(flat.Magnitude, w.range)
    local hd = (flat.Magnitude > 0.1) and flat.Unit or V(dir.X, 0, dir.Z).Unit
    local sp = math.clamp(math.sqrt(math.max(1, d) * GY), 20, w.speed)   -- 45° 抛出去（同 Weapons.lua throw）
    G.launch({ kind = "grenade", pos = o, vel = hd * sp * 0.7071 + V(0, sp * 0.7071, 0), grav = true, fuse = w.fuse, w = w, src = src, ignore = {}, life = w.fuse + 0.5 })
  end
  FIRE.igun = function(S, E, src, o, dir, aim)
    local w = Config.Weapons[E.wid]
    local d = aim and (aim - o).Unit or dir
    for _ = 1, (w.pellets or 1) do G.botShot(o, o + d * w.range, w, src, {}, (w.pellets and w.spread) or 0.15) end
  end
  -- 望远镜呼叫炮火（同 Weapons.lua spot strike：八发、半径 26 格里散开、一发隔 0.45 秒）
  FIRE.binoc = function(S, E, src, o, dir, aim)
    if not aim then return false end
    local w = Config.Weapons[E.wid]
    local St = w.strike
    for i = 1, St.n do
      task.delay((i - 1) * 0.45, function()
        local a, r = math.random() * math.pi * 2, math.sqrt(math.random()) * St.r
        local x, z = aim.X + math.cos(a) * r, aim.Z + math.sin(a) * r
        G.shell(groundAt(x, z), St, src, St.flight)
      end)
    end
  end
  -- 坦克呼叫的火炮支援（同 WtMatch.lua wtArty：先标出那一圈，延迟几秒落一轮；参数照 Config.Wt.arty，没有就照 WtMatch 的默认）
  local WTARTY = ((Config.Wt or {}).arty) or { delay = 4, n = 12, r = 70, spread = 6,
    w = { id = "wtarty", dmg = 300, splash = 22, vs = { inf = 1, light = 1, armor = 0.6, air = 0, ship = 0.5, fort = 1.2 } } }
  FIRE.wtarty = function(S, E, src, o, dir, aim)
    if not aim then return false end
    local AR2 = WTARTY
    G.fx({ k = "artyMark", p = groundAt(aim.X, aim.Z), r = AR2.r, t = AR2.delay + AR2.spread + 1, team = S.P.team })
    for i = 1, AR2.n do
      task.delay(AR2.delay - 1.2 + (i - 1) * AR2.spread / AR2.n, function()
        local a, r = math.random() * math.pi * 2, math.sqrt(math.random()) * AR2.r
        local x, z = aim.X + math.cos(a) * r, aim.Z + math.sin(a) * r
        G.shell(groundAt(x, z), AR2.w, src, 1.2)
      end)
    end
  end
  -- 地图工事的炮：机枪（直射）、岸防炮（炮弹）、高炮（近炸引信：Forts.lua flakStep）、榴弹炮
  local FD = require(RS:WaitForChild("FortDefs"))
  FIRE.fgun = function(S, E, src, o, dir, aim)
    local w = FD.W[E.wid]
    local d = aim and (aim - o).Unit or dir
    G.botShot(o, o + d * w.range, w, src, {}, w.spread)
  end
  FIRE.fshell = function(S, E, src, o, dir, aim)
    local w = FD.W[E.wid]
    local d = aimDir(S, o, dir, aim, w.speed, w.gscale or 1, nil)
    G.launch({ kind = "shell", pos = o, vel = d * w.speed, grav = true, gscale = w.gscale, w = w, src = src, ignore = {}, life = w.range / w.speed * 1.8 + 1 })
  end
  FIRE.flak = function(S, E, src, o, dir, aim)
    local w = FD.W[E.wid]
    local d = spread(aimDir(S, o, dir, aim, w.speed, w.gscale or 1, nil), w.spread)
    local tf = aim and ((aim - o).Magnitude / w.speed) or (w.range / w.speed)   -- 定时引信：飞到准星那一点
    G.launch({ kind = "shell", pos = o, vel = d * w.speed, grav = true, gscale = w.gscale, w = w, src = src, ignore = {},
      life = w.range / w.speed + 0.5, step = G.fortFlakStep, team = S.team, tfuse = tf })
  end
  FIRE.farty = function(S, E, src, o, dir, aim)
    if not aim then return false end
    local w = FD.W[E.wid]
    local dist = flatDist(aim, o)
    local sc = (w.scatter or 12) + dist * 0.012
    local a, r = math.random() * math.pi * 2, math.random() * sc
    G.shell(groundAt(aim.X + math.cos(a) * r, aim.Z + math.sin(a) * r), w, src, w.flight + dist / 700, o)
  end
  -- 平板的空中打击（Tactical.lua 的 RUN：同一套落弹；飞来的飞机客户端照 tac 画）——方向按人到那一点
  FIRE.tac = function(S, E, src, o, dir, aim)
    if not aim or not G.tacRun then return false end
    local it = Config.TacPad.items[E.wid]
    local run = it and G.tacRun[it.kind]
    if not run then return false end
    local hd = V(aim.X - o.X, 0, aim.Z - o.Z)
    hd = (hd.Magnitude > 1) and hd.Unit or V(0, 0, -1)
    local gy = Map.ground(aim.X, aim.Z)
    G.fx({ k = "tac", kind = it.kind, id = E.wid, p = V(aim.X, gy, aim.Z), d = hd, t = it.flight, team = S.P.team, by = S.P.pl.UserId,
      len = it.len, n = it.hits or it.bombs })
    run(S.srcP, it, aim.X, aim.Z, hd)
  end
  -- 核导弹（惊雷-1，选单里默认藏着；只在没有对战的服务器里能打）：同 Air.lua fireStore 的 nuke——空射弹道导弹的弹道、G.nukeAt 爆炸；
  --   不走 G.nukeArm（那里给这一队记 7 分钟冷却、全服报警：测试场打一发不该影响下一局）
  FIRE.nuke = function(S, E, src, o, dir, aim)
    if not G.nukeGuide then return false end
    local w = AD.W[E.wid]
    local tp = aim or (o + dir * 9000)
    local tgt = V(tp.X, math.max(Map.ground(tp.X, tp.Z), 0), tp.Z)
    local H = { phase = "drop", tgt = tgt, team = S.team }
    local s2 = table.clone(src)
    s2.wid = E.wid
    G.launch({ kind = "missile", pos = o, vel = dir * 30, w = w, src = s2, ignore = {}, life = w.life or 90, step = G.nukeGuide, age = 0, hyper = H })
  end

  -- 打一发：武器、出膛点（镜头前面一点）、方向、准星那一点、准星下的靶子；返回打没打出去
  local function fire(S, E, o, dir, aim, tgt)
    local f = FIRE[E.how]
    if not f then return false end
    local P = S.P
    local src = { P = P, team = S.team, name = P.pl and P.pl.DisplayName or "?" }
    if E.how == "tac" then
      -- Tactical.lua 的 RUN 用 src(P)（P.team）：跟靶子同一队的人借一个改了队的 P（kill 提示照样发给他）
      S.srcP = (S.team ~= P.team) and setmetatable({ team = S.team }, { __index = P }) or P
    end
    local ok, r = pcall(f, S, E, src, o, dir, aim, tgt)
    if not ok then G.reportError("武器测试场开火 " .. E.key, r) return false end
    S.shots = (S.shots or 0) + 1
    G.armoryShots = (G.armoryShots or 0) + 1   -- 测试用
    return r ~= false
  end
  G.armoryFire = fire   -- 测试用

  ---------------------------------------------------------------- 客户端发来的

  -- 出膛点只认测试场那一片（镜头飞不出去：客户端也夹着），方向要是单位向量；准星那一点、准星下的靶子只认这片里的
  local function okVec(v) return typeof(v) == "Vector3" and v.X == v.X and v.Y == v.Y and v.Z == v.Z and math.abs(v.X) < 1e6 and math.abs(v.Z) < 1e6 end
  local function inField(F, p, extra)
    local c = F.site.c
    return flatDist(p, c) < AR.R + (extra or 0) and p.Y < c.Y + AR.UP + 400 and p.Y > c.Y - 600
  end
  local function targetOf(S, id)
    local e = type(id) == "string" and G.entById[id] or nil
    if e and e.alive and e.armSlot and e.root then return e end
    return nil
  end
  local function aimOk(S, aim) return okVec(aim) and inField(S.field, aim, 3000) end

  local OP = {}
  -- 镜头（一秒十次）：位置、朝向、准星下的靶子、准星那一点（按住连发按它修弹道）
  OP.aim = function(P, S, o, d, tid, aim)
    if not okVec(o) or not okVec(d) or d.Magnitude < 0.5 then return end
    if not inField(S.field, o, 300) then return end
    S.o, S.d, S.aimT = o, d.Unit, now()
    S.tid = (type(tid) == "string") and tid or nil
    S.aimPt = aimOk(S, aim) and aim or nil
  end
  OP.fire = function(P, S, key, o, d, tid, aim, fcs)
    local E = AR.list().byKey[type(key) == "string" and key or ""]
    if not E or E.auto then return end
    if E.nuke and S.field.where == "zone" then msg(P, "bad", "arm.nukeNo") return end
    if not okVec(o) or not okVec(d) or d.Magnitude < 0.5 or not inField(S.field, o, 300) then return end
    local t = now()
    if t < (S.next[E.key] or 0) then return end
    S.next[E.key] = t + E.rate - 0.02
    S.fcs = fcs ~= false
    if not fire(S, E, o, d.Unit, aimOk(S, aim) and aim or nil, targetOf(S, tid)) and (E.how == "varty" or E.how == "farty" or E.how == "mortar"
      or E.how == "binoc" or E.how == "wtarty" or E.how == "tac") then
      msg(P, "bad", "arm.needGround")
    end
  end
  -- 按住连发：按下（武器键）/ 松开（false）；连发的方向按镜头（OP.aim 一秒十次）
  OP.trig = function(P, S, key, fcs)
    local E = (type(key) == "string") and AR.list().byKey[key] or nil
    if E and E.auto then
      S.trig, S.trigT = E, 0
      S.fcs = fcs ~= false
    else
      S.trig = nil
    end
  end
  -- 朝向：stagger 错开 / front 正面 / side 侧面 / rear 尾部朝着人（cam：点的时候镜头在哪）
  OP.mode = function(P, S, mode, cam)
    local F = S.field
    if mode ~= "stagger" and mode ~= "front" and mode ~= "side" and mode ~= "rear" then return end
    F.mode = mode
    if okVec(cam) then F.cam = cam end
    applyFacing(F)
    pushState(F)
  end
  OP.rot = function(P, S, deg)
    local F = S.field
    deg = tonumber(deg) or 30
    if deg ~= deg then return end
    F.rot = ((F.rot or 0) + math.clamp(deg, -180, 180)) % 360
    applyFacing(F)
    pushState(F)
  end
  OP.turret = function(P, S, deg)
    local F = S.field
    deg = tonumber(deg) or 45
    if deg ~= deg then return end
    F.tur = ((F.tur or 0) + math.clamp(deg, -180, 180)) % 360
    applyFacing(F)
    pushState(F)
  end
  -- 重摆：打过的、打掉的、没摆出来的全部换新的（没挨过打的不动：几十辆一起重搭模型会卡一下）；朝向、转角照旧
  OP.reset = function(P, S)
    local F = S.field
    local n = 0
    for _, s in ipairs(F.slots) do
      if not s.e or not s.e.alive or s.hit or s.fail then
        slotGone(s)
        enqueue(F, s)
        n += 1
      end
    end
    msg(P, "info", "arm.reset", n)
    pushState(F)
  end
  OP.info = function(P, S) pushInfo(P, S) pushState(S.field) end

  local tok = {}   -- 限流：每人一秒 40 条（瞄准一秒十次 + 点击）
  remote.OnServerEvent:Connect(function(pl, op, ...)
    local P = G.P[pl]
    if not P or type(op) ~= "string" then return end
    local t = now()
    local b = tok[pl] or { n = 40, t = t }
    b.n = math.min(40, b.n + (t - b.t) * 40)
    b.t = t
    tok[pl] = b
    if b.n < 1 then return end
    b.n -= 1
    local S = sessions[P]
    local f = OP[op]
    if S and f and S.field and not S.field.dead then G.try("武器测试场 " .. op, f, P, S, ...) end
  end)
  game:GetService("Players").PlayerRemoving:Connect(function(pl) tok[pl] = nil end)

  ---------------------------------------------------------------- 每帧：摆靶子（每帧最多 BUDGET 秒）、按住连发；每半秒：重摆打掉的、地形跟着镜头、没人了收靶场

  G.armorySpawnT, G.armorySpawnN, G.armorySpawnMax = 0, 0, 0   -- 测试用：摆靶子一共花了多少秒、摆了几辆、最慢的一辆
  local slowT = 0
  RunService.Heartbeat:Connect(function(dt)
    local F = field
    if F and not F.dead and #F.queue > 0 then
      local t0 = os.clock()
      while #F.queue > 0 and os.clock() - t0 < BUDGET do
        local s = table.remove(F.queue, 1)
        local t1 = os.clock()
        spawnSlot(F, s)
        local d = os.clock() - t1
        G.armorySpawnT += d
        G.armorySpawnN += 1
        if d > G.armorySpawnMax then G.armorySpawnMax = d end
      end
      if #F.queue == 0 then pushState(F) end
    end
    for P, S in pairs(sessions) do
      local E = S.trig
      if E then
        if now() - S.aimT > 1 then
          S.trig = nil   -- 一秒多没收到镜头（掉线、卡住）：松开
        else
          S.trigT += dt
          local n = 0
          while S.trigT >= E.rate and n < 8 do
            S.trigT -= E.rate
            n += 1
            local o = S.o + S.d * 3 - V(0, 1.2, 0)   -- 镜头前下方一点（同客户端单发的出膛点）
            local tgt = targetOf(S, S.tid)
            fire(S, E, o, S.d, S.aimPt or (tgt and tgt.root.CFrame.Position) or nil, tgt)
          end
          if S.trigT > E.rate * 8 then S.trigT = 0 end
        end
      end
    end
    slowT += dt
    if slowT < 0.5 then return end
    slowT = 0
    if not F or F.dead then return end
    local t = now()
    for _, s in ipairs(F.slots) do
      if s.deadAt and t - s.deadAt >= AR.RESPAWN and not s.queued then enqueue(F, s) end
    end
    -- 没人了：20 秒后收掉（马上又进来的不用重摆）
    if fieldPlayers(F) == 0 and F.emptyAt and t - F.emptyAt > 20 then destroyField(F) return end
    -- 人在测试场里飞：他那儿的地形排到后台写地形的最前面（人没有角色，World.lua 不知道他在哪）
    if G.terrainWant then
      for P, S in pairs(sessions) do
        if S.field == F and (not S.wantT or t - S.wantT > 3) then
          S.wantT = t
          if S.wantTok and G.terrainUnwant then G.terrainUnwant(S.wantTok) end
          S.wantTok = G.terrainWant({ { p = S.o, rad = 4 } }, S.o, 6)
        end
      end
    end
    -- 排进了一局（匹配到了、半路加入）：回机库；人出生了（别处出车）：测试场就结束
    for P, S in pairs(sessions) do
      if G.inMatch and G.inMatch(P) then leaveNow(P, "arm.match")
      elseif P.alive then leaveNow(P) end
    end
  end)
end

return Armory
