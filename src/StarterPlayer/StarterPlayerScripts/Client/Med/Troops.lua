--!optimize 2
-- 「铁冠」客户端：战场上的每一个人和马。
--   位置：服务器每 0.2 秒一张快照，客户端往回看 D.DELAY 秒在两张之间插值（走得顺）；朝向同样插值。
--   样子：导入了模型（ReplicatedStorage.Imported.Med.<兵种>）就复制蒙皮模型、MeshPart.Color 设成国色；没导入就零件拼一个人（Anim.fallback）。
--   动作：脚下按实际速度混合 idle / 走 / 小跑 / 冲刺（同一个步伐相位）；矛兵扛矛走、接敌举矛；骑兵整个人坐在马鞍上（跟着马背颠）；
--     服务器的事件（出手、挡、挨打、倒下、撞倒、拉弓……）按服务器时刻对齐播放；倒下的停在最后一帧当尸体。
--   省：离镜头近的每帧动所有骨头，远一点隔帧、只动大骨头，再远隔好几帧；屏幕外的不动；一帧最多写 C.boneBudget 根骨头（轮着来）。
local Troops = {}

function Troops.init(C)
  local RS = game:GetService("ReplicatedStorage")
  local D, A = C.D, C.Anim
  local M = D.M
  local CFn, V3, ANG = CFrame.new, Vector3.new, CFrame.Angles
  local sqrt, floor, random = math.sqrt, math.floor, math.random
  local PI = math.pi

  local folder = Instance.new("Folder")
  folder.Name = "MedTroops"
  folder.Parent = workspace
  C.troopFolder = folder

  C.sold = {}         -- [士兵 id] = 客户端的这个人
  C.boneBudget = 3600
  C.stats = { bones = 0, posed = 0, moved = 0 }

  ---------------------------------------------------------------- 模板（导入的模型），每种只绑一次
  local binds = {}
  local function template(name)
    if binds[name] ~= nil then return binds[name] or nil end
    local imp = RS:FindFirstChild("Imported")
    local med = imp and imp:FindFirstChild("Med")
    local m = med and med:FindFirstChild(name)
    if not m then binds[name] = false return nil end
    local ok, b, why = pcall(A.bind, m, (string.sub(name, 1, 5) == "horse") and "horse" or "men")
    if not ok or not b then
      binds[name] = false
      C.showError("模型 " .. name .. " 认不出骨架：" .. tostring(ok and why or b))
      return nil
    end
    b.model = m
    binds[name] = b
    return b
  end
  C.template = template

  local function sideColor(side) return D.rgb(D.SIDES[side].rgb) end
  local function makeRig(name, side, look)
    local b = template(name)
    if b then
      local clone = b.model:Clone()
      for _, d in ipairs(clone:GetDescendants()) do
        if d:IsA("MeshPart") then
          d.Color = sideColor(side)   -- 贴图透明处露出国色
          d.Anchored = true
          d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
        end
      end
      clone.Parent = folder
      return A.rigFrom(b, clone)
    end
    local isHorse = string.sub(name, 1, 5) == "horse"
    local lk = look
    if isHorse then lk = setmetatable({ horseKind = name }, { __index = look }) end
    local rig = A.fallback(isHorse and "horse" or "men", lk)
    rig.model.Parent = folder
    return rig
  end

  ---------------------------------------------------------------- 开一场：给每个人建模型
  local GREY, MAIL, QUILT = Color3.fromRGB(120, 122, 126), Color3.fromRGB(104, 106, 110), Color3.fromRGB(150, 132, 100)
  local LOOK = {
    levy = { weapon = "spear", shield = true, helm = true, cloth = Color3.fromRGB(130, 110, 80) },
    maa = { weapon = "sword", shield = true, helm = true, cloth = GREY },
    axe = { weapon = "axe", helm = true, cloth = MAIL },
    gsword = { weapon = "gsword", helm = true, cloth = GREY },
    footknight = { weapon = "hammer", shield = true, helm = true, cloth = Color3.fromRGB(196, 198, 202), legs = Color3.fromRGB(180, 182, 186) },
    pike = { weapon = "pike", helm = true, cloth = QUILT },
    halberd = { weapon = "halberd", helm = true, cloth = MAIL },
    jav = { weapon = "jav", shield = true, small = true, cloth = Color3.fromRGB(110, 96, 70) },
    hunter = { weapon = "bow", cloth = Color3.fromRGB(96, 84, 60) },
    archer = { weapon = "bow", cloth = Color3.fromRGB(96, 104, 70) },
    xbow = { weapon = "xbow", helm = true, cloth = QUILT },
    pavise = { weapon = "xbow", helm = true, pavise = true, cloth = MAIL },
    sergeant = { weapon = "spear", shield = true, helm = true, cloth = QUILT },
    hbow = { weapon = "bow", cloth = MAIL },
    knight = { weapon = "lance", shield = true, helm = true, cloth = GREY },
    hknight = { weapon = "lance", shield = true, helm = true, cloth = Color3.fromRGB(196, 198, 202), legs = Color3.fromRGB(180, 182, 186) },
    guard = { weapon = "sword", shield = true, helm = true, cloth = Color3.fromRGB(150, 130, 70) },
  }

  local function clearAll()
    for _, s in pairs(C.sold) do
      if s.rig and s.rig.model then s.rig.model:Destroy() end
      if s.horse and s.horse.model then s.horse.model:Destroy() end
    end
    C.sold = {}
    folder:ClearAllChildren()
  end
  C.clearTroops = clearAll

  function C.buildTroops(units)
    clearAll()
    C.units = {}
    for _, info in ipairs(units) do
      local def = D.UNITS[info.key]
      local u = { id = info.id, side = info.side, key = info.key, def = def, n0 = info.n, first = info.first, alive = info.n, morale = 100,
        state = "idle", ammo = 0, fatigue = 0, soldiers = {} }
      C.units[u.id] = u
      local look = setmetatable({ team = sideColor(info.side) }, { __index = LOOK[info.key] or LOOK.levy })
      for i = 1, info.n do
        local id = info.first + i - 1
        local var = def.models[((i - 1) % #def.models) + 1]
        local s = { id = id, u = u, idx = i, alive = true, x = 0, z = 0, dir = 0, has = false, seed = random() * 10,
          st = { t = 0, seed = random() * 10, loco = {}, act = nil, prev = nil } }
        s.rig = makeRig(var, info.side, look)
        if def.mounted then s.horse = makeRig(def.horse or "horse", info.side, look) end
        C.sold[id] = s
        u.soldiers[i] = s
      end
    end
    C.emit("troopsBuilt")
  end

  ---------------------------------------------------------------- 快照
  local B = {}
  for i = 1, 64 do B[string.byte(D.B64, i)] = i - 1 end
  local HALF = D.HALF
  local SCALE = 262143 / (HALF * 2 + 200)
  local byte = string.byte
  local UST = { [0] = "idle", "move", "melee", "shoot", "rout", "gone" }

  function C.onSnap(t, phase, sol, uni)
    if not C.units then return end
    C.lastSnapT = t
    C.lastSnapClock = os.clock()
    local p = 1
    local id = 1
    local n = #sol
    while p <= n do
      local s = C.sold[id]
      local ch = byte(sol, p)
      if ch == 46 then   -- "."
        if s and s.alive then s.deadSnap = true end
        p = p + 1
      else
        local x = ((B[byte(sol, p)] * 4096 + B[byte(sol, p + 1)] * 64 + B[byte(sol, p + 2)]) / SCALE) - HALF - 100
        local z = ((B[byte(sol, p + 3)] * 4096 + B[byte(sol, p + 4)] * 64 + B[byte(sol, p + 5)]) / SCALE) - HALF - 100
        local d = (B[byte(sol, p + 6)] * 64 + B[byte(sol, p + 7)]) / 4096 * 2 * PI
        local st = B[byte(sol, p + 8)]
        if s then
          if not s.has then
            s.x0, s.z0, s.d0, s.t0 = x, z, d, t - D.SNAP
            s.has = true
          else
            s.x0, s.z0, s.d0, s.t0 = s.x1, s.z1, s.d1, s.t1
          end
          s.x1, s.z1, s.d1, s.t1 = x, z, d, t
          s.code = st
        end
        p = p + 9
      end
      id = id + 1
    end
    -- 兵团（每个 8 个字符）
    local q = 1
    for i = 1, #uni // 8 do
      local u = C.units[i]
      if u then
        u.morale = B[byte(uni, q)] * 2 - 2
        u.alive = B[byte(uni, q + 1)] * 64 + B[byte(uni, q + 2)]
        local st = B[byte(uni, q + 3)]
        u.state = UST[st % 8] or "idle"
        u.brace = (st // 8) % 2 == 1
        u.running = (st // 16) % 2 == 1
        u.fire = (st // 32) % 2 == 0
        u.ammo = B[byte(uni, q + 4)] * 64 + B[byte(uni, q + 5)]
        u.fatigue = B[byte(uni, q + 6)] / 63
        local f2 = B[byte(uni, q + 7)] or 0
        u.skirm = f2 % 2 == 1
        u.blocked = (f2 // 2) % 2 == 1
        u.evading = (f2 // 4) % 2 == 1
      end
      q = q + 8
    end
  end

  -- 服务器现在大概几点（最后一张快照的时刻 + 本机过了多久）
  function C.serverNow()
    if not C.lastSnapT then return 0 end
    return C.lastSnapT + (os.clock() - C.lastSnapClock)
  end

  ---------------------------------------------------------------- 事件 → 动作
  local queue = {}
  -- 编号跟服务器 Med/init.lua 的 KIND 一一对应（atk = 1 …）
  local KIND = { "atk", "hit", "blk", "die", "knock", "up", "shoot", "arr", "ahit", "rout", "rally", "gen", "charge", "brace", "start", "end", "gone", "evade" }
  function C.onEv(t, list)
    for _, e in ipairs(list) do
      queue[#queue + 1] = { k = KIND[e[1]] or "?", a = e[2], b = e[3], c = e[4], x = e[5], z = e[6], t = e[7], msg = e[8] }
    end
  end

  local function play(s, clip, opt)
    local st = s.st
    if not A.decode(clip, s.rig.conv) then return end
    opt = opt or {}
    if st.act and not st.act.hold then
      st.prev = st.act
      st.prev.fadeOut = 1
      st.prev.fadeT = st.t
    end
    st.act = { clip = clip, cl = A.decode(clip, s.rig.conv), t0 = opt.t0 or st.t, rate = opt.rate or 1, upper = opt.upper, hold = opt.hold, fadeIn = opt.fadeIn or 0.12, loopAct = opt.loop }
  end
  C.playOn = play

  local function weaponAtk(s)
    local def = s.u.def
    if def.mounted then
      if def.weapon == "cspear" then return "spear_thrust", true end
      return (random() < 0.5) and "atk_a" or "atk_b", true
    end
    local list = D.ATTACKS[def.weapon] or D.ATTACKS.sword
    return list[random(1, #list)], false
  end

  local function handle(e)
    local k = e.k
    if k == "atk" then
      local s = C.sold[e.a]
      if s and s.alive then
        local clip, upper = weaponAtk(s)
        play(s, clip, { upper = upper, t0 = e.t })
        C.emit("strike", s, C.sold[e.b])
      end
    elseif k == "hit" then
      local s = C.sold[e.a]
      if s and s.alive then
        play(s, (e.c == 1) and "hit_a" or "hit_b", { upper = s.u.def.mounted, t0 = e.t })
        C.emit("hurt", s)
      end
    elseif k == "blk" then
      local s = C.sold[e.a]
      if s and s.alive then
        play(s, (e.c == 1) and "shield_hit" or "block", { upper = s.u.def.mounted, t0 = e.t })
        C.emit("clash", s, e.c == 1)
      end
    elseif k == "die" then
      local s = C.sold[e.a]
      if s and s.alive then
        s.alive = false
        s.deadT = e.t
        local clip = ({ "die_a", "die_b", "knock", "knock_b" })[e.c] or "die_a"
        if s.horse then
          s.fallen = true
          play(s, clip, { hold = true, t0 = e.t, fadeIn = 0.05 })
          s.horse.st = s.horse.st or { t = 0, loco = {} }
          s.horseDie = e.t
        else
          play(s, clip, { hold = true, t0 = e.t, fadeIn = 0.08 })
        end
        C.emit("died", s)
      end
    elseif k == "knock" then
      local s = C.sold[e.a]
      if s and s.alive then
        play(s, "knock", { hold = true, t0 = e.t, fadeIn = 0.05 })
        s.down = true
        C.emit("hurt", s)
      end
    elseif k == "up" then
      local s = C.sold[e.a]
      if s and s.alive then
        s.down = false
        play(s, "getup", { t0 = e.t })
      end
    elseif k == "shoot" then
      local s = C.sold[e.a]
      if s and s.alive then
        local clip = ({ "bow_volley", "bow_direct", "xbow_shoot", "jav_throw" })[e.c] or "bow_direct"
        play(s, clip, { t0 = e.t, upper = s.u.def.mounted })
      end
    elseif k == "arr" then
      C.emit("arrow", C.sold[e.a], e.x, e.z, e.b / 100, e.t, ({ "arrow", "bolt", "jav" })[e.c] or "arrow")
    elseif k == "ahit" then
      C.emit("arrowHit", C.sold[e.a], e.b)
    elseif k == "gone" then
      local s = C.sold[e.a]
      if s then
        s.alive = false
        s.gone = true
        if s.rig and s.rig.model then s.rig.model:Destroy() end
        if s.horse and s.horse.model then s.horse.model:Destroy() end
      end
    elseif k == "brace" or k == "rout" or k == "rally" or k == "charge" or k == "gen" or k == "evade" then
      C.emit(k, C.units[e.a], e)
    elseif k == "start" then
      C.emit("battleStart")
    elseif k == "end" then
      C.emit("battleEnd", e.a)
    end
    if e.msg then C.showError(e.msg) end
  end

  ---------------------------------------------------------------- 每个人每帧选什么底子动作
  local function chooseLoco(s, sp)
    local def = s.u.def
    local u = s.u
    local L = s.st.loco
    L.speed = sp
    local engaged = (u.state == "melee") or (s.code == D.ST.fight)
    if def.mounted then
      L.idle, L.walk, L.jog, L.run = "ride", "ride", nil, nil
      local charging = u.running or u.state == "melee"
      if def.weapon == "lance" then s.st.upper = charging and "ride_lance" or nil
      elseif def.weapon == "cspear" then s.st.upper = charging and "spear_ready" or nil
      else s.st.upper = nil end
      return
    end
    if u.state == "rout" then
      L.idle, L.walk, L.jog, L.run = "idle", "walk", "jog", "run"
      s.st.upper = nil
      return
    end
    L.walk = (u.state == "move" and not u.running) and "march" or "walk"
    L.jog, L.run = "jog", "run"
    local W = D.WEAPONS[def.weapon] or {}
    local still = sp < 0.5
    local wp = def.weapon
    if wp == "spear" or wp == "jav" then
      if u.brace and still and W.brace then
        L.idle = W.brace
        s.st.upper = nil
      else
        L.idle = "idle"
        s.st.upper = engaged and W.readyUp or W.carry
      end
    elseif wp == "pike" then
      local fighting = s.code == D.ST.fight
      if u.brace and still then
        L.idle, s.st.upper = "pike_brace", nil
      elseif fighting then
        -- 够得着敌人的（前三排）平端着刺；后排斜举着等
        if still then L.idle, s.st.upper = "pike_level", nil else L.idle, s.st.upper = "idle", "pike_levelup" end
      elseif engaged or u.state == "melee" then
        if still then L.idle, s.st.upper = "pike_high", nil else L.idle, s.st.upper = "idle", "pike_carry" end
      else
        L.idle = "idle"
        s.st.upper = still and "pike_idle" or "pike_carry"
      end
    elseif W.ready and W.readyUp then
      -- 戟、长斧、大剑：接敌站着是整身架势，走着是上半身架势；没打仗扛着 / 拄着
      if engaged then
        if still then L.idle, s.st.upper = W.ready, nil else L.idle, s.st.upper = "idle", W.readyUp end
      else
        L.idle, s.st.upper = "idle", W.carry
      end
    elseif wp == "xbow" then
      L.idle, s.st.upper = "idle", "xbow_carry"
    elseif wp == "bow" then
      L.idle, s.st.upper = "idle", nil
    else
      L.idle = engaged and "idle_guard" or "idle"
      s.st.upper = nil
    end
  end

  ---------------------------------------------------------------- 每帧
  local cam = workspace.CurrentCamera
  local round = 0
  local partsBuf, cfsBuf = {}, {}

  local function lerpAng(a, b, t)
    local d = (b - a + PI) % (2 * PI) - PI
    return a + d * t
  end

  local function hAt(x, z)
    return C.map and C.map.h(x, z) or 0
  end

  local function addMove(rig, modelCF)
    if rig.kind == "bones" then
      local pcf = modelCF * rig.base
      local movers, offs = rig.movers, rig.offs
      for i = 1, #movers do
        partsBuf[#partsBuf + 1] = movers[i]
        cfsBuf[#cfsBuf + 1] = pcf * offs[i]
      end
    end
  end

  function C.troopsStep(dt)
    if not C.units then return end
    -- 事件：到了插值的时刻才放（跟位置对齐）
    local rt = C.serverNow() - D.DELAY
    if #queue > 0 then
      local keep = {}
      for _, e in ipairs(queue) do
        if (e.t or 0) <= rt + 0.02 then
          local ok, err = pcall(handle, e)
          if not ok then C.showError("事件 " .. tostring(e.k) .. "：" .. tostring(err)) end
        else
          keep[#keep + 1] = e
        end
      end
      queue = keep
    end
    cam = workspace.CurrentCamera
    local cpos = cam.CFrame.Position
    round = round + 1
    local budget = C.boneBudget
    local used = 0
    local posed = 0
    table.clear(partsBuf)
    table.clear(cfsBuf)
    for _, s in pairs(C.sold) do
      if s.has and not s.gone then
        -- 位置插值
        local a = 1
        if s.t1 and s.t0 and s.t1 > s.t0 then a = math.clamp((rt - s.t0) / (s.t1 - s.t0), 0, 1.25) end
        local frozen = (not s.alive) and s.deadT and (rt - s.deadT > 3.5)
        if not frozen then
          local nx = s.x0 + (s.x1 - s.x0) * a
          local nz = s.z0 + (s.z1 - s.z0) * a
          local vx, vz = 0, 0
          if s.t1 > s.t0 then vx, vz = (s.x1 - s.x0) / (s.t1 - s.t0), (s.z1 - s.z0) / (s.t1 - s.t0) end
          if not s.alive then vx, vz = 0, 0 end
          s.x, s.z = nx, nz
          s.dir = lerpAng(s.d0, s.d1, math.clamp(a, 0, 1))
          s.spd = sqrt(vx * vx + vz * vz) / M
        end
        local y = hAt(s.x, s.z)
        -- 离镜头多远、在不在屏幕里 → 动不动、动几根骨头
        local dx, dy, dz = s.x - cpos.X, y - cpos.Y, s.z - cpos.Z
        local dist = sqrt(dx * dx + dy * dy + dz * dz)
        local lod, every
        if dist < 160 then lod, every = 1, 1
        elseif dist < 420 then lod, every = 2, 2
        elseif dist < 1000 then lod, every = 3, 4
        else lod, every = 3, 10 end
        local _, onScreen = cam:WorldToViewportPoint(V3(s.x, y + 4, s.z))
        local due = ((round + s.id) % every == 0)
        local yaw = ANG(0, s.dir, 0)
        local st = s.st
        st.t = rt
        if not frozen then
          if s.horse then
            -- 马：速度挑走 / 跑；骑手坐在马鞍上
            local hs = s.horse
            hs.st = hs.st or { t = rt, seed = s.seed, loco = { idle = "h_idle", walk = "h_walk", jog = "h_gallop", run = nil } }
            hs.st.t = rt
            hs.st.loco.speed = s.spd or 0
            hs.st.loco.idle, hs.st.loco.walk, hs.st.loco.jog = "h_idle", "h_walk", "h_gallop"
            if s.horseDie and not hs.st.act then
              hs.st.act = { clip = "h_die", cl = A.decode("h_die", hs.conv), t0 = s.horseDie, hold = true, fadeIn = 0.1 }
            end
            A.advance(hs.st, dt)
            local hcf = CFn(s.x, y, s.z) * yaw
            s.hcf = hcf
            if onScreen and due and used < budget then
              local _, list = A.pose(hs, hs.st, lod)
              used = used + A.write(hs, list, hcf)
              posed = posed + 1
            end
            addMove(hs, hcf)
            -- 骑手：马背座位（马动作里每帧算好的 seat，glTF 坐标）→ 世界
            local seatW
            local hcl = (not s.alive) and nil or A.decode(hs.st.loco.speed > 3.5 and "h_gallop" or ((hs.st.loco.speed > 0.4) and "h_walk" or "h_idle"), hs.conv)
            if hcl and hcl.seat then
              local fi = floor(((hs.st.loco.speed > 0.4) and (hs.st.loco.phase or 0) * (hcl.n - 1) or 0)) + 1
              local sp = hcl.seat[math.clamp(fi, 1, #hcl.seat)]
              seatW = hcf * hs.g2m * (sp * hs.k)
            end
            local rk = s.rig.k
            local rcf
            if s.alive and seatW then
              rcf = CFn(seatW - V3(0, A.seatUp * rk, 0)) * yaw
            else
              -- 落马：躺在马旁边的地上
              local rx, rz = s.x + math.cos(s.dir) * 1.6 * M, s.z - math.sin(s.dir) * 1.6 * M
              rcf = CFn(rx, hAt(rx, rz), rz) * yaw
            end
            chooseLoco(s, 0)
            A.advance(st, dt)
            if onScreen and due and used < budget then
              local _, list = A.pose(s.rig, st, lod)
              used = used + A.write(s.rig, list, rcf)
              posed = posed + 1
            end
            addMove(s.rig, rcf)
          else
            chooseLoco(s, s.alive and (s.spd or 0) or 0)
            A.advance(st, dt)
            local mcf = CFn(s.x, y, s.z) * yaw
            s.mcf = mcf
            if onScreen and due and used < budget then
              local _, list = A.pose(s.rig, st, lod)
              used = used + A.write(s.rig, list, mcf)
              posed = posed + 1
            end
            addMove(s.rig, mcf)
          end
        end
        -- 动作放完了：清掉（倒下的留着最后一帧）
        local act = st.act
        if act and not act.hold and act.cl and (rt - act.t0) * (act.rate or 1) > act.cl.len then
          st.prev = act
          st.prev.fadeOut = 0
          st.act = nil
        end
        if st.prev and st.prev.fadeOut ~= nil then
          st.prev.fadeOut = st.prev.fadeOut - dt / 0.18
          if st.prev.fadeOut <= 0 then st.prev = nil end
        end
      end
    end
    if #partsBuf > 0 then workspace:BulkMoveTo(partsBuf, cfsBuf, Enum.BulkMoveMode.FireCFrameChanged) end
    C.stats.bones = used
    C.stats.posed = posed
    C.stats.moved = #partsBuf
  end

  -- 兵团现在大概在哪（插值后的位置）
  function C.unitPos(u)
    local sx, sz, n = 0, 0, 0
    for _, s in ipairs(u.soldiers) do
      if s.alive and s.has then sx, sz, n = sx + s.x, sz + s.z, n + 1 end
    end
    if n == 0 then return nil end
    return sx / n, sz / n, n
  end

  C.step("troops", 20, function(dt)
    local ok, err = pcall(C.troopsStep, dt)
    if not ok then C.showError("士兵：" .. tostring(err)) end
  end)
end

return Troops
