--!optimize 2
-- 全面大战场——电脑开的飞机、直升机（用户 12-07「你现在把这个游戏给我做到真实 好玩 一百倍」）
--   原来电脑只开坦克、步战车（AIVeh.lua）：一个人开飞机、直升机时天上没有对手，开坦克时头上也没有威胁。照战雷的地面历史战：
--   两边都有人开着战斗机、攻击机、武装直升机。这里补上电脑机组，用的是跟玩家一模一样的飞机实体（Air.lua newAircraft）：
--   同一套伤害（WtAir 部件）、同一套武器（G.airFireStore 发导弹 / 炸弹 / 火箭弹，机炮走 stepGuns）、同一套诱饵弹，打下来照样记击落、扣兵力、上记分板
--   （电脑机组从 AIVeh 的名单里出人：G.aiCrewFor）。
--   三种任务（Config.AIAir：每队同时几架、一局最多派几架次、被毁后多久再派）：
--   · cap 战斗机：在自己这一侧的交战区上空巡航；发现敌机（真人、电脑的都算）就截击——咬尾追（带提前量）、雷达锁定（对方告警器报警，
--     半主动弹全程照射）、导弹进了发射条件（Air.lua validTarget：射程、离轴角、红外导引头看得见）就打；近了用机炮；
--     被导弹追：一阵阵放热诱弹，往导弹来向的侧面急转、压低（置零），速度推满；弹打光了回去
--   · cas 攻击机：挂对地弹的固定翼——找敌方地面车：制导弹（激光弹自己照射到命中）进了射程就打；炸弹按落点（水平匀速 + 自由落体）
--     飞到目标上方放；火箭弹、机炮俯冲打；打完拉起来绕回去再来
--   · heli 武装直升机：贴地飞（离地 40～60 米）到离目标几公里、看得见它的地方悬停；反坦克导弹（激光弹照射到命中）一发打完再打下一发；
--     近了用机炮（炮塔朝目标）、火箭弹（机头压过去）；被导弹追放诱饵弹、横着挪开；血掉到三成五以下回直升机坪
--   飞法（服务器每 1/15 秒走一步，客户端照别人的飞机插值画）：
--     固定翼：速度方向每秒最多转「过载 × 重力 ÷ 速度」；机身的上方 = 向心加速度 + 托住重力那份（转弯自然压坡度）；
--       爬升掉速、俯冲加速；看前方四秒的地面，低于安全高度就拉起；出了作战区往回转
--     直升机：水平速度按加速度追想要的速度（到点前减速）、高度贴地跟；机头朝运动方向，悬停时朝目标；加速时低头、侧移时压坡度（只是样子）
local RS = game:GetService("ReplicatedStorage")

local AIAir = {}

function AIAir.init(G)
  local Config, Map = G.Config, G.Map
  local AD = require(RS:WaitForChild("AirDefs"))
  local V, CF = Vector3.new, CFrame.new
  local now = os.clock
  local M, GRAV = AD.M, AD.GRAV
  local C = Config.AIAir or {}
  local list = {}
  G.aiAircraft = list
  if C.on == false then return end

  local function surface(x, z) return (G.airSurface and G.airSurface(x, z)) or Map.height(x, z) end
  local function ground(x, z) return math.max(surface(x, z), 0) end
  local function flat(v) return V(v.X, 0, v.Z) end
  local function clamp(x, a, b) return math.max(a, math.min(b, x)) end
  local function angle(a, b) return math.acos(clamp(a:Dot(b), -1, 1)) end

  ---------------------------------------------------------------- 挑型号、挂载

  -- 这一型能干这个任务吗：返回挑好的挂载预设键（没有 nil）
  local KIND_OF = { cap = { aam = 3 }, cas = { agm = 3, bomb = 2, rkt = 1 }, heli = { agm = 3, rkt = 1 } }
  local function presetFor(d, role)
    local want = KIND_OF[role]
    local best, bs = nil, 0
    for _, p in ipairs(d.presets or {}) do
      local sc = 0
      for _, wid in pairs(p.map or {}) do
        local w = AD.W[wid]
        if w and want[w.kind] then sc += want[w.kind] end
      end
      if sc > bs then best, bs = p.key, sc end
    end
    return best
  end
  local function usable(id, role)
    local d = AD.get(id)
    if not d then return nil end
    if role == "heli" then
      if d.kind ~= "heli" or d.transport then return nil end
    else
      if d.kind ~= "jet" or d.drone or d.bomber then return nil end
    end
    local key = presetFor(d, role)
    if not key then return nil end
    return d, key
  end
  local function pickModel(team, role)
    local V0 = Config.Vehicles[team] or {}
    local ids = {}
    for _, id in ipairs(V0[(role == "heli") and "heli" or "jet"] or {}) do
      if usable(id, role) then table.insert(ids, id) end
    end
    -- 对面的也能开（CrossVehicles）：自己这边没有这一类的，从对面那份里挑
    if #ids == 0 then
      local other = (team == "atk") and "def" or "atk"
      for _, id in ipairs((Config.Vehicles[other] or {})[(role == "heli") and "heli" or "jet"] or {}) do
        if usable(id, role) then table.insert(ids, id) end
      end
    end
    if #ids == 0 then return nil end
    local id = ids[math.random(#ids)]
    local d, key = usable(id, role)
    return id, d, key
  end

  ---------------------------------------------------------------- 派机

  local spawned = { atk = {}, def = {} }   -- 这一局每种任务派过几架次
  local nextAt = { atk = {}, def = {} }
  local serial = 0
  local function countRole(team, role)
    local n = 0
    for _, e in ipairs(list) do if e.alive and e.team == team and e.ai and e.ai.role == role then n += 1 end end
    return n
  end
  local function wanted(team, role)
    local n = C[role] or 0
    if n <= 0 then return 0 end
    local W = Config.Wt or {}
    if W.on and G.matchPlayers then   -- 战雷式：这一队真人满了就不补电脑飞机（同 AIVeh 补车）
      local real = G.matchPlayers(team) or 0
      if real >= (W.teamSize or 8) then return 0 end
    end
    return n
  end
  local CREW_SUFFIX = { cap = "", cas = "", heli = "" }
  local function setup(e, team, role, home)
    serial += 1
    local crew = G.aiCrewFor and G.aiCrewFor(team) or { team = team, name = "AI " .. serial, k = 0, d = 0, s = 0, c = 0, vk = 0, ak = 0, ai = true }
    crew.e = e
    local d = e.def
    local cf = e.root.CFrame
    e.ai = { role = role, crew = crew, home = home, mode = "go", spd = (e.vel and e.vel.Magnitude > 1) and e.vel.Magnitude or (d.vMil or 200) * 0.8,
      dir = cf.LookVector, up = cf.UpVector, t0 = now(), nextMsl = now() + 4, nextFlare = 0, nextSeek = 0, tgt = nil, hold = nil, holdT = 0,
      burst = 0, yaw = math.atan2(-cf.LookVector.X, -cf.LookVector.Z), hv = flat(e.vel or V()), pitch = 0, roll = 0, orbitA = math.random() * math.pi * 2,
      gMax = (role == "cap") and (C.capG or 7) or (C.casG or 5.5) }
    e.aiSrc = { team = team, name = crew.name .. (CREW_SUFFIX[role] or ""), bot = crew }
    e.emptyAt, e.resP, e.resUntil = nil, nil, nil
    e.onGround = false
    e.model:SetAttribute("Driver", -1)   -- 有人开着：客户端不出「E 上车」
    e.model:SetAttribute("AI", true)
    e.model:SetAttribute("Crew", crew.name)
    e.model:SetAttribute("Gear", 0)
    if d.kind == "heli" then e.model:SetAttribute("Rpm", 100) end
    table.insert(list, e)
    return e
  end
  local function spawn(team, role)
    local B = Map.BASES and Map.BASES[team]
    if not B or not G.spawnAircraftAir then return nil end
    local id, d, key = pickModel(team, role)
    if not id then return nil end
    local load = AD.presetLoad(d, key)
    local e
    if role == "heli" then
      local hx, hz = B.heli.x + (math.random() - 0.5) * 120, B.heli.z + (math.random() - 0.5) * 120
      local pos = V(hx, ground(hx, hz) + 140, hz)
      local to = V(-pos.X, 0, -pos.Z)
      if to.Magnitude < 1 then to = B.fx and V(B.fx, 0, B.fz) or V(0, 0, B.face or 1) end
      e = G.spawnAircraftAir(team, id, CFrame.lookAt(pos, pos + to.Unit), load, nil, nil, 0)
      if e then setup(e, team, role, V(hx, 0, hz)) end
    else
      local AS = Map.AIR_START or {}
      local face = B.face or 1
      local n = (spawned[team][role] or 0) + ((role == "cas") and 3 or 0)
      local bx = B.x + ((n % 5) - 2) * (AS.spread or 600)
      local bz = B.z - face * (AS.back or 14000)
      local fwd = V(0, 0, face)
      if B.fx then   -- 东西向的图（赤桥雪谷）：同 Depots.lua 的 airStart
        fwd = V(B.fx, 0, B.fz)
        local off = ((n % 5) - 2) * (AS.spread or 600)
        bx = B.x - B.fx * (AS.back or 14000) - B.fz * off
        bz = B.z - B.fz * (AS.back or 14000) + B.fx * off
      end
      local alt = math.max(AS.alt or 0, ground(bx, bz) + 1200)
      local pos = V(bx, alt, bz)
      local spd = (d.vMil or 200) * 0.8
      e = G.spawnAircraftAir(team, id, CFrame.lookAt(pos, pos + fwd), load, nil, nil, spd)
      if e then setup(e, team, role, V(bx, alt, bz)) end
    end
    if e then spawned[team][role] = (spawned[team][role] or 0) + 1 end
    return e
  end
  G.aiAirSpawn = spawn   -- 测试用

  ---------------------------------------------------------------- 看什么

  local function enemiesAir(e)
    local out = {}
    for _, x in ipairs(G.aircraft or {}) do
      if x.alive and not x.wreck and x.team ~= e.team and not x.onGround and x.root and x.root.Parent then out[#out + 1] = x end
    end
    return out
  end
  local function enemiesGround(e)
    local out = {}
    for _, x in ipairs(G.vehicles or {}) do
      if x.alive and x.team ~= e.team and x.root and x.root.Parent and not x.air and x.cat ~= "fort" then out[#out + 1] = x end
    end
    return out
  end
  local losP = RaycastParams.new()
  losP.FilterType = Enum.RaycastFilterType.Include
  losP.FilterDescendantsInstances = { workspace.Terrain }
  local function los(a, b)
    local d = b - a
    if d.Magnitude < 1 then return true end
    -- 地形挡不挡（只看体素地形；远处没写体素的按高度函数在路上采几个点）
    local hit = workspace:Raycast(a, d, losP)
    if hit then return false end
    for i = 1, 5 do
      local p = a + d * (i / 6)
      if p.Y < surface(p.X, p.Z) + 2 then return false end
    end
    return true
  end
  -- 电脑飞行员看不看得见这架（12-08 用户「挂导弹要能影响隐身 你把rcs做的细节一点」，Rcs.lua）：原来 detect 以内谁都看得见（隐身机对电脑没用）。
  --   ① 目视：eyeR 米以内（直升机 eyeHeli）不管 RCS 都看得见；
  --   ② 自己的雷达（AirDefs.radarOf：没有对空雷达的只能目视）：机头万向架以内、作用距离 × 这架这一刻的 RCS 倍数（G.rcsK：外形、三维方位、
  --      还挂着的外挂、空挂架、弹舱门、起落架、损伤）；下视时脉冲多普勒打 ldK 的折。隐身机迎头、干净构型要很近才看得见，挂了外挂远远就看见
  --   返回 看得见吗、雷达作用距离倍数（雷达弹锁定按它）
  local function radarOfAi(e)
    local rd = e.aiRd
    if rd == nil then
      rd = AD.radarOf(e.def.id, e.model:GetAttribute("TreeKey")) or false
      e.aiRd = rd
    end
    return rd or nil
  end
  local function sees(e, x, dist)
    local p = e.root.CFrame.Position
    local rd = radarOfAi(e)
    local rk = 1
    local inGimbal = false
    if rd and dist > 1 then
      local to = (x.root.CFrame.Position - p) / dist
      local l = e.root.CFrame:VectorToObjectSpace(to)
      local az = math.deg(math.atan2(l.X, -l.Z))
      local el = math.deg(math.asin(clamp(l.Y, -1, 1)))
      inGimbal = math.abs(az) <= rd.az and el <= rd.elU and el >= -rd.elD
      rk = (G.rcsK and G.rcsK(x, p, rd.band)) or 1
      if to.Y < -0.035 and rd.kind == "pd" then rk = rk * (rd.ldK or 1) end
    end
    local eye = (((x.def and x.def.kind == "heli") and C.eyeHeli or C.eyeR) or 4000) * M
    if dist <= eye then return true, rk end
    if rd and inGimbal and dist <= rd.range * rk then return true, rk end
    return false, rk
  end
  G.aiAirSees = sees   -- 测试用
  -- 正在追这架的导弹（最近的那一发、多远）
  local function incoming(e)
    local best, bd = nil, math.huge
    local p = e.root.CFrame.Position
    for _, s in ipairs(G.shots or {}) do
      if s.kind == "missile" and not s.gone and s.tgt == e and s.pos then
        local dd = (s.pos - p).Magnitude
        if dd < bd then best, bd = s, dd end
      end
    end
    return best, bd
  end
  -- 挂着的弹：按种类找一个还有的（返回 wid、AD.W）
  local function storeOf(e, pred)
    local best, bw = nil, nil
    for i, wid in ipairs(e.load or {}) do
      local w = wid and AD.W[wid]
      if w and (e.stores[i] or 0) > 0 and pred(w, wid) then
        if not bw or (w.range or 0) > (bw.range or 0) then best, bw = wid, w end
      end
    end
    return best, bw
  end
  local function myShotAt(e, tgt)
    for _, s in ipairs(G.shots or {}) do
      if s.byEnt == e.id and not s.gone and (s.kind == "missile" or s.kind == "bomb") and (tgt == nil or s.tgt == tgt or s.tgId == (tgt and tgt.id)) then return s end
    end
    return nil
  end
  local function tPos(x) return x.root.CFrame.Position end
  local function tVel(x) return x.vel or V() end

  ---------------------------------------------------------------- 固定翼飞法

  local function setAttr(e, name, v)
    if e.model:GetAttribute(name) ~= v then e.model:SetAttribute(name, v) end
  end
  local function jetFly(e, A, dt, want, wantSpd, gK)
    local d = e.def
    local cf = e.root.CFrame
    local p = cf.Position
    local dir = A.dir
    local spd = A.spd
    want = (want.Magnitude > 1e-3) and want.Unit or dir
    -- 安全高度：看现在、前方两秒、四秒的地面；低于离地 minH 就往上拉（越低拉得越狠）
    local minH = (C.jetMinAgl or 220) * M
    local worst = math.huge
    for _, k in ipairs({ 0, 2, 4 }) do
      local q = p + dir * spd * k
      local h = q.Y - ground(q.X, q.Z)
      if h < worst then worst = h end
    end
    if worst < minH then
      local need = clamp((minH - worst) / minH, 0, 1)
      local horiz = flat(want)
      horiz = (horiz.Magnitude > 1e-3) and horiz.Unit or flat(dir).Unit
      want = (horiz * (1 - need * 0.6) + V(0, 0.35 + need * 1.2, 0)).Unit
    end
    local ceiling = (C.jetCeil or 9000) * M
    if p.Y > ceiling and want.Y > 0 then want = (want - V(0, want.Y * 1.2, 0)).Unit end
    -- 作战区：出去了往回转
    local play = (Map.PLAY or 88000) * 0.85
    if math.abs(p.X) > play or math.abs(p.Z) > play then
      local back = V(-p.X, 0, -p.Z)
      want = (back.Unit + V(0, want.Y, 0)).Unit
    end
    -- 转：每秒最多 gMax × 重力 ÷ 速度
    local gMax = (gK or 1) * (A.gMax or 6.5)
    local omega = gMax * GRAV / math.max(spd, 50)
    local a = angle(dir, want)
    local nd = want
    local step = omega * dt
    if a > step then
      local axis = dir:Cross(want)
      if axis.Magnitude < 1e-4 then axis = A.up or V(0, 1, 0) end
      nd = CFrame.fromAxisAngle(axis.Unit, step):VectorToWorldSpace(dir).Unit
    end
    -- 速度：油门追想要的速度；爬升掉速、俯冲加速（重力沿航迹那份的一半）
    local acc = clamp(wantSpd - spd, -40 * dt, 26 * dt)
    spd = spd + acc - GRAV * nd.Y * 0.55 * dt
    spd = clamp(spd, (d.stall or 120) * 1.15, d.vMax or 900)
    -- 机身的上方：向心加速度 + 托住重力那份（转弯自然压坡度、拉起时机腹朝外）
    local cen = (nd - dir) / math.max(dt, 1e-3) * spd
    local upW = cen + V(0, GRAV, 0)
    upW = upW - nd * upW:Dot(nd)
    if upW.Magnitude < 1e-3 then upW = V(0, 1, 0) - nd * nd.Y end
    if upW.Magnitude < 1e-3 then upW = A.up or V(0, 1, 0) end
    local up = (A.up or upW.Unit):Lerp(upW.Unit, math.min(1, dt * 5))
    up = up - nd * up:Dot(nd)
    up = (up.Magnitude > 1e-3) and up.Unit or V(0, 1, 0)
    local np = p + nd * spd * dt
    local gy = ground(np.X, np.Z)
    if np.Y < gy + 40 then np = V(np.X, gy + 40, np.Z) end   -- 兜底：不钻地
    A.dir, A.spd, A.up = nd, spd, up
    e.vel = nd * spd
    G.moveEnt(e, CFrame.lookAt(np, np + nd, up))
    -- 客户端看的：油门、舵面（只是样子）
    local thr = math.floor(clamp(70 + 60 * (wantSpd / math.max(d.vMax or 900, 1)) + ((acc > 0.5) and 15 or 0), 50, 130))
    setAttr(e, "Thr", thr)
    local lr = up:Dot(cf.RightVector)
    setAttr(e, "Rol", math.floor(clamp(-lr * 3, -1, 1) * 20 + 0.5) / 20)
    setAttr(e, "Pit", math.floor(clamp(a / math.max(step, 1e-3) * 0.3, 0, 1) * 20 + 0.5) / 20)
  end

  ---------------------------------------------------------------- 直升机飞法

  local function heliFly(e, A, dt, goal, faceTo, aglT, pitchAim)
    local d = e.def
    local p = e.root.CFrame.Position
    local vmax = (d.vMax or 220) * 0.85
    local accMax = 18 * M * 0.5   -- 约 9 米 / 秒²
    local hv = A.hv or V()
    local want = V()
    if goal then
      local to = flat(goal - p)
      local dist = to.Magnitude
      if dist > 6 then
        local sp = math.min(vmax, math.sqrt(2 * accMax * 0.8 * dist))
        want = to.Unit * sp
      end
    end
    -- 高度：贴地跟——往前看四秒（沙丘一起一伏几十米，只看眼前会一头撞上去），取路上最高的地面；
    --   前面要爬得多（离想要的高度差 15 米以上）先减速，等高度上去了再走
    local gy = ground(p.X, p.Z)
    local hdir = (want.Magnitude > 1) and want or hv
    for _, k in ipairs({ 0.5, 1, 2, 3, 4 }) do
      local q = p + hdir * k
      gy = math.max(gy, ground(q.X, q.Z))
    end
    local y = gy + (aglT or 140)
    if y - p.Y > 15 * M then want = want * clamp(1 - (y - p.Y - 15 * M) / (40 * M), 0.25, 1) end
    local dv = want - hv
    local maxDv = accMax * dt
    if dv.Magnitude > maxDv then dv = dv.Unit * maxDv end
    local nhv = hv + dv
    local vy = clamp((y - p.Y) * 2, -10 * M, 20 * M)   -- 每秒最多爬 20 米、降 10 米
    local np = p + nhv * dt + V(0, vy * dt, 0)
    if np.Y < ground(np.X, np.Z) + 20 then np = V(np.X, ground(np.X, np.Z) + 20, np.Z) end   -- 兜底：离地不到 7 米就托住
    -- 机头：有要盯的朝它，不然朝运动方向
    local yawT = A.yaw
    local fdir = faceTo and flat(faceTo - p) or ((nhv.Magnitude > 8) and nhv or nil)
    if fdir and fdir.Magnitude > 1 then yawT = math.atan2(-fdir.X, -fdir.Z) end
    local dy = (yawT - A.yaw + math.pi) % (2 * math.pi) - math.pi
    local yawRate = math.rad(d.yaw or 60)
    A.yaw = A.yaw + clamp(dy, -yawRate * dt, yawRate * dt)
    -- 样子：加速低头、侧向加速压坡度；要打火箭弹时机头压过去对着目标（pitchAim，弧度，往下为负）
    local fwdH = V(-math.sin(A.yaw), 0, -math.cos(A.yaw))
    local rtH = V(-fwdH.Z, 0, fwdH.X)
    local accW = dv / math.max(dt, 1e-3)
    local pT = clamp(-accW:Dot(fwdH) / (GRAV * 1.2), -0.35, 0.35)
    if pitchAim then pT = clamp(pitchAim, -0.45, 0.2) end
    local rT = clamp(accW:Dot(rtH) / (GRAV * 1.2), -0.4, 0.4)
    A.pitch = A.pitch + (pT - A.pitch) * math.min(1, dt * 3)
    A.roll = A.roll + (rT - A.roll) * math.min(1, dt * 3)
    A.hv = nhv
    e.vel = nhv + V(0, vy, 0)
    G.moveEnt(e, CF(np) * CFrame.Angles(0, A.yaw, 0) * CFrame.Angles(A.pitch, 0, -A.roll))
    setAttr(e, "Rpm", 100)
    setAttr(e, "Col", math.floor(clamp(0.5 + vy / (14 * M) * 0.4, 0, 1) * 20 + 0.5) / 20)
  end

  ---------------------------------------------------------------- 打

  local function flareStep(e, A, t)
    local s, dd = incoming(e)
    if s and dd < (C.flareR or 3500) * M and t >= A.nextFlare and (e.flares or 0) > 0 then
      A.nextFlare = t + 0.45
      if G.airFlare then G.airFlare(e) end
    end
    return s, dd
  end
  -- 发一枚：发射前雷达锁定（照射、对方报警）/ 激光照射；Air.lua 自己再按射程、离轴角、导引头看不看得见卡一遍
  local function fireAt(e, A, wid, w, tgt, t)
    if G.airLockOn and w.kind == "aam" and w.seeker == "radar" then G.airLockOn(e, tgt.id, true) end
    if G.airLase and (w.guide == "laser") then G.airLase(e, tPos(tgt), tgt.id) end
    if G.airValidTarget and (w.kind == "aam" or w.kind == "agm") and not G.airValidTarget(e, w, tgt.id) then return false end
    local n0 = #(G.shots or {})
    G.airFireStore(e, wid, tgt.id, tPos(tgt), 1)
    local fired = #(G.shots or {}) > n0
    if fired then
      A.lastWid = wid
      A.guideT = tgt
    end
    return fired
  end
  -- 自己打出去的弹还在飞：半主动弹一直照射、激光弹一直照着它
  local function guideStep(e, A)
    local s = myShotAt(e, nil)
    if not s then A.guideT = nil return end
    local tg = A.guideT
    if not (tg and tg.alive and tg.root) then return end
    local w = s.w
    if w and w.kind == "aam" and w.seeker == "radar" and G.airLockOn then G.airLockOn(e, tg.id, true) end
    if w and w.guide == "laser" and G.airLase then G.airLase(e, tPos(tg), tg.id) end
  end

  ---------------------------------------------------------------- 战斗机

  local function capThink(e, A, dt, t)
    local d = e.def
    local p = e.root.CFrame.Position
    local want, wantSpd, gK = nil, (d.vMil or 400) * 0.85, 1
    e.trig = false
    -- 被导弹追：放诱饵弹、往导弹来向的侧面急转、压低（置零）
    local s, dd = flareStep(e, A, t)
    if s and dd < (C.evadeR or 4500) * M then
      local from = flat(p - s.pos)
      from = (from.Magnitude > 1) and from.Unit or flat(A.dir).Unit
      local side = V(-from.Z, 0, from.X)
      if side:Dot(A.dir) < 0 then side = -side end
      want = (side + V(0, -0.15, 0)).Unit
      wantSpd, gK = d.vMax or 900, 1.25
      jetFly(e, A, dt, want, wantSpd, gK)
      return
    end
    -- 找敌机（每秒看一次）
    if t >= A.nextSeek then
      A.nextSeek = t + 1
      local best, bd = nil, (C.detect or 9000) * M
      local keep = false
      for _, x in ipairs(enemiesAir(e)) do
        local dd2 = (tPos(x) - p).Magnitude
        if dd2 < (C.detect or 9000) * M then
          local ok = sees(e, x, dd2)
          if ok and x == A.tgt then keep = true end
          if ok and dd2 < bd then best, bd = x, dd2 end
        end
      end
      if best then
        A.tgt, A.seenT = best, t
      elseif A.tgt and not keep and t - (A.seenT or t) > (C.memT or 4) then
        A.tgt = nil   -- 看不见了（隐身机转成迎头、钻到雷达扇区外面）几秒还没再看见：丢了
      end
    end
    local tg = A.tgt
    if tg and not (tg.alive and tg.root and tg.root.Parent and not tg.wreck) then tg, A.tgt = nil, nil end
    guideStep(e, A)
    if tg then
      local tp, tv = tPos(tg), tVel(tg)
      local to = tp - p
      local dist = to.Magnitude
      -- 追：近了按炮弹飞行时间带提前量，远了直追（纯追踪 + 一点提前量）
      local gw = AD.W[d.gun or ""]
      local bulletV = (gw and gw.speed) or 1000
      local tl = clamp(dist / (bulletV + A.spd * 0.5), 0, 2.5)
      local lead = tp + tv * ((dist < 3000 * M) and tl or tl * 0.4)
      want = (lead - p).Unit
      wantSpd = (dist > 2500 * M) and (d.vMax or 900) * 0.92 or math.max((d.vMil or 400) * 0.85, tv.Magnitude * 1.05)
      -- 导弹：雷达弹提前锁上（照射、对方报警）；进了发射条件就打（每发之间隔几秒，自己的弹还在飞就不再打）
      local wid, w = storeOf(e, function(x) return x.kind == "aam" end)
      -- 雷达弹要雷达锁得上（锁定距离 × 这架这一刻的 RCS）；锁不上的换红外弹，都没有就先不打
      local lockOk = true
      if wid and w and w.seeker == "radar" then
        local rd = radarOfAi(e)
        local _, rk = sees(e, tg, dist)
        lockOk = rd ~= nil and dist <= rd.lock * rk
        if not lockOk then
          local wid2, w2 = storeOf(e, function(x) return x.kind == "aam" and x.seeker ~= "radar" end)
          if wid2 then wid, w, lockOk = wid2, w2, true end
        end
      end
      if wid and w and lockOk and t >= A.nextMsl and not myShotAt(e, tg) then
        if w.seeker == "radar" and G.airLockOn then G.airLockOn(e, tg.id, true) end
        local off = math.deg(angle(A.dir, to.Unit))
        local rng = (w.range or 3200)
        if dist < rng * 0.8 and dist > 350 * M and off < (w.cone or 20) * 0.9 then
          if fireAt(e, A, wid, w, tg, t) then A.nextMsl = t + (C.mslGap or 7) + math.random() * 4 end
        end
      end
      -- 机炮：一公里以内、提前量点离机头不到 3°
      if gw and e.gunAmmo and e.gunAmmo > 0 and dist < (C.gunR or 1000) * M then
        local off = math.deg(angle(A.dir, (lead - p).Unit))
        e.aim, e.stick = lead, true
        e.trig = off < 3
      end
      -- 弹都打光了：回去
      if not wid and (not e.gunAmmo or e.gunAmmo <= 0) then A.mode = "rtb" end
    end
    if A.mode == "rtb" then
      local home = A.home
      want = (V(home.X, math.max(home.Y, p.Y), home.Z) - p).Unit
      wantSpd = (d.vMil or 400) * 0.8
      if flat(home - p).Magnitude < 3000 then G.removeEnt(e) return end
    end
    if not want then
      -- 巡航：自己这一侧、交战区上空绕大圈（离地 jetAlt 米）
      local B = Map.BASES[e.team]
      local cx, cz = B.x * 0.45, B.z * 0.45
      local R = (C.orbitR or 3000) * M
      A.orbitA = A.orbitA + (A.spd / R) * dt
      local tx, tz = cx + math.cos(A.orbitA + 0.4) * R, cz + math.sin(A.orbitA + 0.4) * R
      local ty = math.max(ground(tx, tz) + (C.jetAlt or 1500) * M, (Map.AIR_START and Map.AIR_START.alt) or 0)
      want = (V(tx, ty, tz) - p).Unit
      wantSpd = (d.vMil or 400) * 0.75
    end
    jetFly(e, A, dt, want, wantSpd, gK)
  end

  ---------------------------------------------------------------- 攻击机

  -- 炸弹的落点（水平匀速、自由落体；炸弹的阻力不算——近似，放早一点点）
  local function bombImpact(p, v)
    local h = p.Y - ground(p.X, p.Z)
    local vy = -v.Y
    local tf = (vy + math.sqrt(math.max(0, vy * vy + 2 * GRAV * math.max(h, 0)))) / GRAV
    return V(p.X + v.X * tf, 0, p.Z + v.Z * tf), tf
  end
  local function casThink(e, A, dt, t)
    local d = e.def
    local p = e.root.CFrame.Position
    local want, wantSpd = nil, (d.vMil or 400) * 0.8
    e.trig = false
    local s, dd = flareStep(e, A, t)
    if s and dd < (C.evadeR or 4500) * M then
      local from = flat(p - s.pos)
      from = (from.Magnitude > 1) and from.Unit or flat(A.dir).Unit
      local side = V(-from.Z, 0, from.X)
      if side:Dot(A.dir) < 0 then side = -side end
      jetFly(e, A, dt, (side + V(0, -0.1, 0)).Unit, d.vMax or 900, 1.25)
      return
    end
    guideStep(e, A)
    if t >= A.nextSeek then
      A.nextSeek = t + 2
      local best, bd = nil, math.huge
      for _, x in ipairs(enemiesGround(e)) do
        local q = tPos(x)
        if math.abs(q.X) < (Map.ZONE or 11200) * 1.3 and math.abs(q.Z) < (Map.ZONE or 11200) * 1.3 then
          local dd2 = flat(q - p).Magnitude
          if dd2 < bd then best, bd = x, dd2 end
        end
      end
      if best ~= A.tgt then A.run = nil end
      A.tgt = best
    end
    local tg = A.tgt
    if tg and not (tg.alive and tg.root and tg.root.Parent) then tg, A.tgt, A.run = nil, nil, nil end
    local agm, wa = storeOf(e, function(x) return x.kind == "agm" end)
    local bomb, wb = storeOf(e, function(x) return x.kind == "bomb" end)
    local rkt, wr = storeOf(e, function(x) return x.kind == "rkt" end)
    if not (agm or bomb or rkt) and (not e.gunAmmo or e.gunAmmo <= 0) then A.mode = "rtb" end
    if A.mode == "rtb" then
      local home = A.home
      want = (V(home.X, math.max(home.Y, p.Y), home.Z) - p).Unit
      if flat(home - p).Magnitude < 3000 then G.removeEnt(e) return end
      jetFly(e, A, dt, want, wantSpd, 1)
      return
    end
    if tg then
      local tp = tPos(tg)
      local hto = flat(tp - p)
      local hd = hto.Magnitude
      local runAlt = ground(tp.X, tp.Z) + (C.casAlt or 900) * M
      if A.egressT and t < A.egressT then   -- 打完一轮：拉起来、往前飞一段再绕回来
        local away = flat(A.dir)
        want = ((away.Magnitude > 1e-3 and away.Unit or V(0, 0, 1)) + V(0, 0.25, 0)).Unit
        jetFly(e, A, dt, want, wantSpd, 1)
        return
      end
      if agm and wa and hd < (wa.range or 8000) * 0.75 then
        -- 制导弹：机头大致对着目标就打（Air.lua 按离轴角卡），激光弹自己一直照着
        want = (V(tp.X, runAlt, tp.Z) - p).Unit
        if t >= A.nextMsl and not myShotAt(e, tg) and fireAt(e, A, agm, wa, tg, t) then
          A.nextMsl = t + (C.agmGap or 6)
        end
      elseif bomb and wb then
        -- 炸弹：平飞对着目标，算落点，落点到目标 40 格以内就放
        want = (V(tp.X, runAlt, tp.Z) - p)
        want = V(want.X, want.Y * 0.3, want.Z).Unit
        local imp = bombImpact(p, e.vel or A.dir * A.spd)
        local miss = (imp - flat(tp)).Magnitude
        if miss < 35 * M and t >= A.nextMsl then
          G.airFireStore(e, bomb, tg.id, tp, 2)
          A.nextMsl = t + 1.5
          A.egressT = t + 9
        elseif hto:Dot(flat(A.dir)) < 0 and hd < 1500 * M then
          A.egressT = t + 6   -- 冲过头了（目标到身后了）：拉起来绕回来再来
        end
      elseif (rkt and wr) or (e.gunAmmo or 0) > 0 then
        -- 火箭弹、机炮：两公里外开始俯冲，对着目标（带一点抬高），一公里半以内打
        local dive = hd < 2200 * M
        local aimP = tp + V(0, hd * 0.02, 0)
        want = dive and (aimP - p).Unit or (V(tp.X, runAlt, tp.Z) - p).Unit
        local off = math.deg(angle(A.dir, (aimP - p).Unit))
        if dive and hd < 1500 * M and off < 2.5 then
          if rkt then G.airFireStore(e, rkt, tg.id, tp, 1) end
          e.aim, e.stick, e.trig = aimP, true, true
        end
        if hd < 600 * M then A.egressT = t + 7 end   -- 太近了：拉起来
      end
      jetFly(e, A, dt, want or A.dir, (d.vMil or 400) * 0.8, 1)
      return
    end
    -- 没目标：自己这一侧巡航（同战斗机）
    local B = Map.BASES[e.team]
    local cx, cz = B.x * 0.35, B.z * 0.35
    local R = (C.orbitR or 3000) * M
    A.orbitA = A.orbitA + (A.spd / R) * dt
    local tx, tz = cx + math.cos(A.orbitA + 0.4) * R, cz + math.sin(A.orbitA + 0.4) * R
    jetFly(e, A, dt, (V(tx, ground(tx, tz) + (C.casAlt or 900) * M, tz) - p).Unit, (d.vMil or 400) * 0.7, 1)
  end

  ---------------------------------------------------------------- 武装直升机

  -- 找一个悬停的地方：离目标 standoff 米、在自己这一侧（±60°），从那里看得见目标
  local function holdPoint(e, A, tp)
    local B = Map.BASES[e.team]
    local toHome = flat(V(B.x, 0, B.z) - tp)
    toHome = (toHome.Magnitude > 1) and toHome.Unit or V(0, 0, 1)
    local D = (A.standoff or 2800) * M
    local aglT = (C.heliAgl or 45) * M
    for i = 0, 8 do
      local a = ((i % 2 == 0) and 1 or -1) * math.ceil(i / 2) * math.rad(15)
      local dir = CFrame.Angles(0, a, 0):VectorToWorldSpace(toHome)
      local q = tp + dir * D
      local qy = ground(q.X, q.Z) + aglT
      local eye = V(q.X, qy, q.Z)
      if los(eye, tp + V(0, 6, 0)) then return V(q.X, 0, q.Z) end
    end
    local q = tp + toHome * D
    return V(q.X, 0, q.Z)
  end
  local function heliThink(e, A, dt, t)
    local d = e.def
    local p = e.root.CFrame.Position
    e.trig = false
    local aglT = (C.heliAgl or 45) * M
    local s, dd = flareStep(e, A, t)
    -- 血少了：回直升机坪
    if e.hp < e.maxHp * (C.heliRetreat or 0.35) then A.mode = "rtb" end
    local agm, wa = storeOf(e, function(x) return x.kind == "agm" end)
    local rkt, wr = storeOf(e, function(x) return x.kind == "rkt" end)
    if not agm and not rkt and (not e.gunAmmo or e.gunAmmo <= 0) then A.mode = "rtb" end
    if A.mode == "rtb" then
      local home = A.home
      heliFly(e, A, dt, home, nil, aglT * 2)
      if flat(home - p).Magnitude < 200 then G.removeEnt(e) end
      return
    end
    guideStep(e, A)
    -- 被导弹追：横着挪开 300 米（悬停点跟着换）
    if s and dd < 3000 * M and (not A.dodgeT or t > A.dodgeT) then
      local from = flat(p - s.pos)
      from = (from.Magnitude > 1) and from.Unit or V(1, 0, 0)
      local side = V(-from.Z, 0, from.X) * ((math.random() < 0.5) and 1 or -1)
      A.hold = flat(p) + side * 300 * M
      A.dodgeT = t + 4
    end
    -- 找目标（两秒一次）：射程里、看得见的敌方地面车，最近的
    if t >= A.nextSeek then
      A.nextSeek = t + 2
      local best, bd = nil, math.huge
      local rng = ((wa and wa.range) or 6000) * 1.4
      for _, x in ipairs(enemiesGround(e)) do
        local dd2 = (tPos(x) - p).Magnitude
        if dd2 < bd and dd2 < math.max(rng, 9000 * M) then best, bd = x, dd2 end
      end
      A.tgt = best
      A.standoff = wa and math.min((wa.range or 6000) / M * 0.6, 3500) or 1500
      if best and (not A.hold or t > A.holdT) then
        A.hold = holdPoint(e, A, tPos(best))
        A.holdT = t + 25
      end
    end
    local tg = A.tgt
    if tg and not (tg.alive and tg.root and tg.root.Parent) then tg, A.tgt = nil, nil end
    if not tg then
      -- 没目标：飞到交战区自己这一侧的那片等着
      local B = Map.BASES[e.team]
      local q = V(B.x * 0.5, 0, B.z * 0.5)
      heliFly(e, A, dt, q, nil, aglT * 1.5)
      return
    end
    local tp = tPos(tg)
    local dist = (tp - p).Magnitude
    local atHold = A.hold and flat(A.hold - p).Magnitude < 250
    local see = los(p + V(0, -2, 0), tp + V(0, 6, 0))
    local pitchAim = nil
    -- 反坦克导弹：悬停到位、看得见、射程里、自己上一发已经没了
    if agm and wa and see and dist < (wa.range or 6000) * 0.95 and t >= A.nextMsl and not myShotAt(e, nil) then
      if fireAt(e, A, agm, wa, tg, t) then A.nextMsl = t + (C.agmGap or 6) end
    end
    -- 近了：机炮（炮塔朝目标，按炮弹飞行时间带提前量）、火箭弹（机头压过去）
    local gw = AD.W[d.gun or ""]
    if gw and see and dist < (C.heliGunR or 1500) * M and (e.gunAmmo or 0) > 0 then
      local tof = dist / math.max(gw.speed or 900, 1)
      e.aim = tp + tVel(tg) * tof + V(0, 2, 0)
      A.burst = (A.burst + dt) % 3.5
      e.trig = A.burst < 2   -- 两秒一个点射、歇一秒半
    end
    if rkt and wr and see and dist < (C.heliRktR or 2000) * M and t >= A.nextMsl then
      local to = tp - p
      pitchAim = math.atan2(to.Y, flat(to).Magnitude) + 0.02
      local fwd = e.root.CFrame.LookVector
      if math.deg(angle(fwd, to.Unit)) < 2 then
        G.airFireStore(e, rkt, tg.id, tp, 1)
        if (A.rktN or 0) >= 7 then A.rktN, A.nextMsl = 0, t + 5 else A.rktN = (A.rktN or 0) + 1 end
      end
    end
    heliFly(e, A, dt, A.hold, (atHold or dist < 4000 * M) and tp or nil, aglT, pitchAim)
  end

  ---------------------------------------------------------------- 每帧

  local acc = 0
  local STEP = 1 / 15
  local battleSeen = false
  local function manage(t)
    local R = G.round
    if not R or R.phase ~= "battle" then return end
    if G.aiAirOff or G.aiVehOff then return end   -- 测试要干净的战场（同 AIVeh 的开关）：不派电脑飞机
    if not battleSeen then
      battleSeen = true
      for _, team in ipairs({ "atk", "def" }) do
        for _, role in ipairs({ "cap", "cas", "heli" }) do nextAt[team][role] = t + (C.firstAt or 40) + math.random() * 20 end
      end
    end
    for _, team in ipairs({ "atk", "def" }) do
      for _, role in ipairs({ "cap", "cas", "heli" }) do
        local want = wanted(team, role)
        if want > 0 and countRole(team, role) < want and (spawned[team][role] or 0) < want * (C.lives or 3) and t >= (nextAt[team][role] or 0) then
          local ok, e = pcall(spawn, team, role)
          if not ok then G.reportError("电脑飞机出机", e) end
          nextAt[team][role] = t + (C.redo or 60)
        end
      end
    end
  end
  G.onFrame(function(dt)
    acc += dt
    if acc < STEP then return end
    local step = math.min(acc, 0.2)
    acc = 0
    local t = now()
    G.try("电脑飞机", manage, t)
    for i = #list, 1, -1 do
      local e = list[i]
      if not e.alive or not e.model or not e.model.Parent or e.driver then
        e.trig = false
        table.remove(list, i)
      elseif G.round and G.round.phase == "battle" then
        local A = e.ai
        local ok, err = pcall(function()
          if A.role == "heli" then heliThink(e, A, step, t)
          elseif A.role == "cas" then casThink(e, A, step, t)
          else capThink(e, A, step, t) end
        end)
        if not ok then
          G.reportError("电脑飞机", err)
          A.errN = (A.errN or 0) + 1
          if A.errN > 5 then G.removeEnt(e) end
        end
      end
    end
  end)
  G.on("roundStart", function()
    table.clear(list)
    spawned, nextAt = { atk = {}, def = {} }, { atk = {}, def = {} }
    battleSeen = false
  end)
end

return AIAir
