--!optimize 2
-- 全面大战场（客户端）——《雾冠河谷》本机这一侧（12-21；Map.id == "mistfall" 时才干活）
--   看得见的东西是地点文件里 codex 摆的零件（Workspace.Rainforest）。codex 自己的工程里还有一套只在本机跑的东西
--   （它的 Botany、Monsoon 两个模块），并进游戏时它的脚本没带过来——这里照同样的数据重做一份：
--   · 小植物：蕨、露兜、姜、兰、芋、芭蕉、芦苇、睡莲、落叶、榕须、藤、垂叶 12 种（原型在 ReplicatedStorage.MistfallKit.Plants），
--     7905 处摆放（MistfallKit.Sites，11 个字符一处）。只摆镜头周围的：96 格一格地找，近的先摆，按零件数限总量（跟画质走），
--     走开了收回去（留一点在池子里下次用）
--   · 瀑布的水雾、林间的雾气和花粉（零件里的 ParticleEmitter「Vapour」）：远了关掉、稍远的减量；泡沫带（Beam「Foam ribbon」）宽窄跟着水流晃
--   · 雨燕：六只绕着北边的瀑布盘旋
--   · 倒树：小树、椰树（Map.TREES，710 棵；服务器 Trees.lua 记谁倒了）——地点文件里每棵树的零件收在名叫 T<编号> 的模型里，
--     这里绕树根把整棵放倒（1.3 秒，越倒越快，落地弹一下），后进来的人按 workspace 属性 TreesDown 直接摆成倒着的，新一局立回去
--   · 河水声、瀑布声：镜头离水面近了有流水声（Roblox 自带的风声采样截一段、削掉低音，两层叠着）；离瀑布落水的地方
--     （MistfallMeta.falls，十五处）近了多一层低沉的轰响，越近越响
--   阵雨不在这里：归游戏自己的天气（服务器 Battle.lua 给强度 StormK、Warfx.lua 画雨；这张图的参数在 MapMistfall 的 Map.STORM）
--   嫌吵：G.mfView.river.vol / falls.vol 改小，0 就没有；嫌卡：G.mfView.plants.off = true 不摆小植物
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local MistfallView = {}
local V, CF = Vector3.new, CFrame.new
local sin, cos, sqrt, max, min, floor, clamp = math.sin, math.cos, math.sqrt, math.max, math.min, math.floor, math.clamp

-- 小植物：种类的顺序、一棵算多少「份」（大致是零件数；codex 的 Botany 里的数）
local PLANT = { "Fern", "Pandan", "Ginger", "Orchid", "Taro", "Banana", "Reeds", "Lily", "Litter", "Ficus", "Liana", "Fronds" }
local COST = { 43, 16, 30, 30, 29, 45, 19, 16, 12, 46, 46, 91 }
local ALPHA = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz+-"
local STRIDE = 96
local LIFT = 20        -- codex 的水面在 20 格，游戏的在 0
local FALL_T = 1.3     -- 树倒下去要多久（同 Scenery.lua / Trees.lua）

function MistfallView.init(G)
  local Map = G.Map
  local st = {
    on = false,
    river = { r = 240, vol = 0.55, k = 0, want = 0, t = 0 },
    falls = { r = 460, vol = 0.8, k = 0, want = 0 },
    plants = { n = 0, slots = 0, cache = 0, sites = 0, off = false, t = 0 },
    mist = { n = 0, on = 0, beams = 0, t = 0 },
    trees = { down = 0, shown = 0 },
    birds = { n = 0 },
  }
  G.mfView = st
  local folder, META = nil, nil
  local clock = os.clock
  local function moveAll(parts, cfs)
    if #parts == 0 then return end
    local ok = pcall(function() workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged) end)
    if not ok then
      for i, p in ipairs(parts) do p.CFrame = cfs[i] end
    end
  end
  -- 画质：G.perfK（设置里的画质档 / 自动画质，0.4～1.2）；手机没定档的降一级
  local function quality()
    local q = G.perfK or 1
    if G.mobile and (not G.gfx or G.gfx == "auto") then q = min(q, 0.8) end
    return q
  end

  ---------------------------------------------------------------- 声音
  local function layer(parent, id, lo, hi, speed, eq, far)
    local s = Instance.new("Sound")
    s.Name = "Water"
    s.SoundId = id
    s.Looped = true
    s.Volume = 0
    s.PlaybackSpeed = speed
    s.RollOffMode = Enum.RollOffMode.InverseTapered
    s.RollOffMinDistance, s.RollOffMaxDistance = 70, far
    pcall(function()
      s.PlaybackRegionsEnabled = true
      s.LoopRegion = NumberRange.new(lo, hi)
    end)
    local e = Instance.new("EqualizerSoundEffect")
    e.LowGain, e.MidGain, e.HighGain = eq[1], eq[2], eq[3]
    e.Parent = s
    if G.sndOutside then pcall(G.sndOutside, s) end
    s.Parent = parent
    return s
  end
  local function ghost(name, size)
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored, p.Transparency = true, 1
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.CastShadow = false
    p.Size = size or V(1, 1, 1)
    p.Parent = folder
    return p
  end
  local function fade(Q, dt)
    Q.k += (Q.want - Q.k) * min(1, dt * 1.5)
    if Q.k < 0.01 and Q.want == 0 then
      Q.k = 0
      if Q.a and Q.a.IsPlaying then
        Q.a:Stop()
        Q.b:Stop()
      end
      return false
    end
    return true
  end
  local function stepSound(cp, now, dt)
    local ids = G.sndIds
    if not (ids and ids.WIND) then return end
    local RV, FA = st.river, st.falls
    if now - RV.t > 0.4 then
      RV.t = now
      -- 离镜头最近的水面：脚下就是的话就是脚下，不然周围三圈各 12 个方向找
      local bx, bz, bd = nil, nil, 1e9
      if Map.terrain(cp.X, cp.Z) < -0.6 then
        bx, bz, bd = cp.X, cp.Z, 0
      else
        for ring = 1, 3 do
          local r = ring * RV.r / 3
          for k = 0, 11 do
            local a = k * math.pi / 6 + ring * 0.26
            local x, z = cp.X + sin(a) * r, cp.Z + cos(a) * r
            if not bx and Map.terrain(x, z) < -0.6 then bx, bz, bd = x, z, r end
          end
          if bx then break end
        end
      end
      if bx and RV.vol > 0 then
        local up = max(cp.Y, 0)
        RV.want = clamp(1 - (sqrt(bd * bd + up * up) - 50) / (RV.r - 50), 0, 1)
        RV.pos = V(bx, 1, bz)
      else
        RV.want = 0
      end
      -- 最近的瀑布
      local best, bp = 1e9, nil
      for _, f in ipairs(META.falls) do
        local d = (V(f[1], f[2], f[3]) - cp).Magnitude
        if d < best then best, bp = d, f end
      end
      if bp and best < FA.r and FA.vol > 0 then
        FA.want = clamp(1 - (best - 60) / (FA.r - 60), 0, 1)
        FA.pos = V(bp[1], bp[2] + 6, bp[3])
      else
        FA.want = 0
      end
      st.nearFall = bp and best or nil
    end
    if fade(RV, dt) then
      if not RV.part then
        RV.part = ghost("RiverSound")
        RV.a = layer(RV.part, ids.WIND, 2.0, 5.2, 1.35, { -20, -3, 3 }, RV.r * 1.6)
        RV.b = layer(RV.part, ids.WIND, 2.6, 4.9, 0.8, { -12, 0, -6 }, RV.r * 1.6)
      end
      if RV.pos then RV.part.CFrame = CF(RV.pos) end
      RV.a.Volume, RV.b.Volume = RV.k * RV.vol, RV.k * RV.vol * 0.75
      if not RV.a.IsPlaying then
        RV.a:Play()
        RV.b:Play()
      end
    end
    if fade(FA, dt) then
      if not FA.part then
        FA.part = ghost("FallsSound")
        FA.a = layer(FA.part, ids.WIND, 1.2, 5.6, 0.62, { 2, -2, -14 }, FA.r * 1.5)   -- 低沉的轰响
        FA.b = layer(FA.part, ids.WIND, 2.2, 5.0, 1.1, { -16, -2, 2 }, FA.r * 1.5)    -- 水砸下来的哗哗声
      end
      if FA.pos then FA.part.CFrame = CF(FA.pos) end
      FA.a.Volume, FA.b.Volume = FA.k * FA.vol, FA.k * FA.vol * 0.6
      if not FA.a.IsPlaying then
        FA.a:Play()
        FA.b:Play()
      end
    end
  end
  local function stopSound()
    for _, Q in ipairs({ st.river, st.falls }) do
      Q.k, Q.want = 0, 0
      if Q.a and Q.a.IsPlaying then
        Q.a:Stop()
        Q.b:Stop()
      end
    end
  end

  ---------------------------------------------------------------- 小植物
  local PL = { cells = nil, active = {}, free = {}, queue = {}, cursor = 1, limit = 0, kit = nil, layer = nil, tried = 0 }
  -- 摆放表：一处 11 个字符——种类 1、x 2、y 2、z 2、朝向 2、大小 2（64 进制；x − 1664、y / 8、z − 1408、朝向 × π / 1800）
  local function loadSites()
    local kit = RS:FindFirstChild("MistfallKit")
    local sites = kit and kit:FindFirstChild("Sites")
    local plants = kit and kit:FindFirstChild("Plants")
    if not (sites and plants and type(sites.Value) == "string") then return false end
    local data = sites.Value
    local dig = {}
    for i = 1, #ALPHA do dig[string.byte(ALPHA, i)] = i - 1 end
    local byte = string.byte
    local function get(i) return dig[byte(data, i)] * 64 + dig[byte(data, i + 1)] end
    local cells, n = {}, 0
    for i = 1, #data - 10, 11 do
      local kind = 1 + dig[byte(data, i)]
      if PLANT[kind] then
        local x, y, z = get(i + 1) - 1664, get(i + 3) / 8 - LIFT, get(i + 5) - 1408
        local key = floor(x / STRIDE) * 1024 + floor(z / STRIDE)
        local list = cells[key]
        if not list then
          list = {}
          cells[key] = list
        end
        -- { 位置, 种类, 朝向, 大小档（2～9：ScaleTo 档 × 0.24）, 排序用的键 }
        list[#list + 1] = { V(x, y, z), kind, get(i + 7) * math.pi / 1800, clamp(floor(get(i + 9) / 24 + 0.5), 2, 9), 0 }
        n += 1
      end
    end
    PL.cells, PL.kit = cells, plants
    st.plants.sites = n
    return true
  end
  local function retire(p)
    local a = PL.active[p]
    PL.active[p] = nil
    st.plants.n -= 1
    st.plants.slots -= COST[p[2]]
    local m, group = a[1], a[2]
    m.Parent = nil
    if #group < 3 and st.plants.cache + COST[p[2]] < 490 then
      st.plants.cache += COST[p[2]]
      group[#group + 1] = m
    else
      m:Destroy()
    end
  end
  local function spawnPlant(p)
    local key = p[2] * 16 + p[4]
    local group = PL.free[key]
    if not group then
      group = {}
      PL.free[key] = group
    end
    local m = table.remove(group)
    if m then
      st.plants.cache -= COST[p[2]]
    else
      local src = PL.kit:FindFirstChild(PLANT[p[2]])
      if not src then return end
      m = src:Clone()
      pcall(function() m:ScaleTo(p[4] * 0.24) end)
    end
    m:PivotTo(CF(p[1]) * CFrame.Angles(0, p[3], 0))
    m.Parent = PL.layer
    PL.active[p] = { m, group }
    st.plants.n += 1
    st.plants.slots += COST[p[2]]
  end
  local function clearPlants()
    for p in pairs(PL.active) do
      local a = PL.active[p]
      a[1]:Destroy()
    end
    table.clear(PL.active)
    for _, group in pairs(PL.free) do
      for _, m in ipairs(group) do m:Destroy() end
    end
    table.clear(PL.free)
    PL.queue, PL.cursor = {}, 1
    st.plants.n, st.plants.slots, st.plants.cache = 0, 0, 0
  end
  local function selectPlants(cf, q)
    local origin, front = cf.Position, cf.LookVector
    local radius = (q > 1.05) and 208 or ((q > 0.85) and 155 or ((q > 0.65) and 112 or 78))
    PL.limit = (q > 1.05) and 3280 or ((q > 0.85) and 1780 or ((q > 0.65) and 900 or 385))
    local found = {}
    for i = floor((origin.X - radius) / STRIDE), floor((origin.X + radius) / STRIDE) do
      for j = floor((origin.Z - radius) / STRIDE), floor((origin.Z + radius) / STRIDE) do
        local cell = PL.cells[i * 1024 + j]
        if cell then
          for _, p in ipairs(cell) do
            local delta = p[1] - origin
            local d = delta.Magnitude
            if d < radius then
              -- 已经摆着的、在眼前的优先留着；背后的往后排；落叶只摆脚边的
              local view = front:Dot(delta) / max(1, d)
              local key = d * (PL.active[p] and 0.76 or 1) * ((view < -0.05) and 1.66 or 1)
              if key <= radius and not (p[2] == 9 and d > 66) then
                p[5] = key
                found[#found + 1] = p
              end
            end
          end
        end
      end
    end
    table.sort(found, function(a, b) return a[5] < b[5] end)
    local required, budget = {}, 0
    PL.queue, PL.cursor = {}, 1
    for _, p in ipairs(found) do
      local k = COST[p[2]]
      if budget + k <= PL.limit then
        budget += k
        required[p] = true
        if not PL.active[p] then PL.queue[#PL.queue + 1] = p end
      end
    end
    local gone = {}
    for p in pairs(PL.active) do
      if not required[p] then gone[#gone + 1] = p end
    end
    for _, p in ipairs(gone) do retire(p) end
  end
  local function stepPlants(cf, now)
    local S = st.plants
    if S.off then
      if S.n > 0 or S.cache > 0 then clearPlants() end
      return
    end
    if not PL.cells then
      if now < PL.tried then return end
      PL.tried = now + 3   -- 地点文件里没有（主地点硬开这张图）：隔三秒再看一眼
      if not loadSites() then return end
    end
    if not PL.layer or not PL.layer.Parent then
      PL.layer = Instance.new("Folder")
      PL.layer.Name = "Plants"
      PL.layer.Parent = folder
    end
    local q = quality()
    if now >= S.t then
      S.t = now + 0.34
      selectPlants(cf, q)
    end
    -- 一帧摆一点（按份数算），不卡
    local budget, cap = 0, (q > 1.05) and 103 or 65
    if G.preload then cap *= 5 end
    while PL.cursor <= #PL.queue and budget < cap do
      local p = PL.queue[PL.cursor]
      PL.cursor += 1
      if S.slots + COST[p[2]] <= PL.limit and not PL.active[p] then
        spawnPlant(p)
        budget += COST[p[2]]
      end
    end
  end

  ---------------------------------------------------------------- 水雾、泡沫带（codex 的零件里带的）
  local MI = { streams = {}, sheets = {}, conns = {}, hooked = nil }
  local function register(e)
    if e.Name == "Vapour" and e:IsA("ParticleEmitter") then
      if MI.streams[e] == nil then
        MI.streams[e] = e.Rate
        st.mist.n += 1
      end
    elseif e.Name == "Foam ribbon" and e:IsA("Beam") then
      if MI.sheets[e] == nil then
        MI.sheets[e] = e.Width1
        st.mist.beams += 1
      end
    end
  end
  local function forget(e)
    if MI.streams[e] ~= nil then
      MI.streams[e] = nil
      st.mist.n -= 1
    end
    if MI.sheets[e] ~= nil then
      MI.sheets[e] = nil
      st.mist.beams -= 1
    end
  end
  local function hookWorld(world)
    if MI.hooked == world then return end
    for _, c in ipairs(MI.conns) do c:Disconnect() end
    table.clear(MI.conns)
    table.clear(MI.streams)
    table.clear(MI.sheets)
    st.mist.n, st.mist.beams = 0, 0
    MI.hooked = world
    if not world then return end
    MI.conns[1] = world.DescendantAdded:Connect(register)
    MI.conns[2] = world.DescendantRemoving:Connect(forget)
    for _, name in ipairs({ "Falls", "Cloud forest" }) do
      local group = world:FindFirstChild(name)
      if group then
        for _, e in ipairs(group:GetDescendants()) do register(e) end
      end
    end
  end
  -- 0.42 秒一次：离镜头远的发射器关掉、稍远的减量。瀑布（Foam / Veil / Plunge）看得远，林间的雾气、花粉近处才有
  local function stepMist(eye, now)
    if now < st.mist.t then return end
    st.mist.t = now + 0.42
    local q = quality()
    local on = 0
    for v, base in pairs(MI.streams) do
      local host = v.Parent
      if host and host:IsA("BasePart") then
        local d = (host.Position - eye).Magnitude
        local name = host.Name
        local range = (name == "Foam" or name == "Veil" or name == "Plunge") and 2200 or ((name == "Pollen") and 200 or 900)
        local want = d < range * ((q > 0.6) and 1 or 0.63)
        if v.Enabled ~= want then v.Enabled = want end
        if want then
          on += 1
          local rate = base * min(q, 1.14) * ((d > 420) and 0.45 or 1)
          if math.abs(v.Rate - rate) > 0.01 then v.Rate = rate end
        end
      end
    end
    st.mist.on = on
  end
  local function stepSheets(eye, t)
    for b, w in pairs(MI.sheets) do
      local host = b.Parent
      if host and host:IsA("BasePart") and (host.Position - eye).Magnitude < 2400 then
        b.Width1 = w * (1 + 0.142 * sin(t * 3.3 + host.Position.X))
      end
    end
  end

  ---------------------------------------------------------------- 雨燕（六只，绕着北边的瀑布飞；codex 的 Monsoon 里那一群）
  local BD = { parts = {}, frames = {}, t = 0 }
  local function swarm()
    for _ = 1, 6 do
      local body = ghost("Swift", V(0.38, 0.38, 1.61))
      body.Transparency = 0.04
      body.Color = Color3.fromRGB(39, 55, 53)
      BD.parts[#BD.parts + 1] = body
      for _ = 1, 2 do
        local wing = ghost("Wing", V(1.95, 0.122, 0.65))
        wing.Transparency = 0.04
        wing.Color = Color3.fromRGB(46, 61, 62)
        pcall(function() wing.Shape = Enum.PartType.Wedge end)
        BD.parts[#BD.parts + 1] = wing
      end
    end
    st.birds.n = 6
  end
  local function stepBirds(eye, t, now)
    if now < BD.t then return end
    BD.t = now + ((quality() > 1.05) and 0.041 or 0.091)
    -- 离得远（一千八百格以外）就不动它们
    if (eye - V(-10, 106, -229)).Magnitude > 1800 then return end
    if #BD.parts == 0 then swarm() end
    for j = 1, 6 do
      local a = t * 0.192 + j * 0.066
      local radius = 188 + 26 * sin(j * 2)
      local p = V(-10 + sin(a) * radius, 126 - LIFT + 17 * sin(0.68 * a + j * 0.51) + j * 1.67, -229 + cos(a) * radius * 1.62)
      local f = CF(p) * CFrame.Angles(0, a - 1.571, 0)
      local flap = sin(t * 10 + j) * (0.23 + 0.32 * sin(t * 0.91 + j))
      BD.frames[(j - 1) * 3 + 1] = f
      for side = -1, 1, 2 do
        BD.frames[(j - 1) * 3 + ((side < 0) and 2 or 3)] = f * CFrame.Angles(0, 0, side * flap) * CF(side * 0.96, 0, 0) * CFrame.Angles(0, 0, math.pi)
      end
    end
    moveAll(BD.parts, BD.frames)
  end

  ---------------------------------------------------------------- 倒树（服务器 Trees.lua 记谁倒了；这张图的树是 codex 的零件，归这里放倒）
  --   down[编号] = { yaw 往哪边倒（方位角）, t0 开始倒的时刻, m 这棵的模型（T<编号>）, parts / orig 零件和它们立着时的位置, final 倒到多少度 }
  local TR = { down = {}, index = {}, conns = {}, hooked = nil, anim = {}, slow = 0 }
  local function indexTree(d)
    if d:IsA("Model") then
      local id = tonumber(string.match(d.Name, "^T(%d+)$"))
      if id then TR.index[id] = d end
    end
  end
  local function hookTrees(world)
    if TR.hooked == world then return end
    for _, c in ipairs(TR.conns) do c:Disconnect() end
    table.clear(TR.conns)
    table.clear(TR.index)
    TR.hooked = world
    if not world then return end
    for _, name in ipairs({ "Understorey", "Coconut palms" }) do
      local group = world:FindFirstChild(name)
      if group then
        TR.conns[#TR.conns + 1] = group.DescendantAdded:Connect(indexTree)
        for _, d in ipairs(group:GetDescendants()) do indexTree(d) end
      end
    end
  end
  local function fallAngle(e, age)
    local u = age / FALL_T
    if u < 1 then return e.final * u * u end
    local v = (age - FALL_T) / 0.4
    if v < 1 then return e.final - sin(v * math.pi) * 0.07 * (1 - v) end
    return e.final
  end
  -- 把这棵摆到倒了 ang 弧度的样子；模型刚送到（或者换了一个新的：走远了卸掉又送回来）先记下立着时每个零件的位置
  local function poseTree(id, e, ang)
    local m = TR.index[id]
    if not m or not m.Parent then
      e.m = nil
      return false
    end
    local kids = m:GetChildren()
    if e.m ~= m or e.n ~= #kids then
      -- 认零件：原来记过的（按零件本身）留着它立着时的位置；新来的这时候还是立着的
      local old = {}
      if e.m == m and e.parts then
        for i, p in ipairs(e.parts) do old[p] = e.orig[i] end
      end
      e.m, e.n = m, #kids
      e.parts, e.orig, e.cfs = {}, {}, {}
      for _, p in ipairs(kids) do
        if p:IsA("BasePart") then
          e.parts[#e.parts + 1] = p
          e.orig[#e.orig + 1] = old[p] or p.CFrame
        end
      end
    end
    local rot = CF(e.base) * CFrame.fromAxisAngle(e.axis, ang) * CF(-e.base)
    for i = 1, #e.parts do e.cfs[i] = rot * e.orig[i] end
    moveAll(e.parts, e.cfs)
    e.ang = ang
    return true
  end
  local function fall(id, yaw, animate)
    local t = Map.TREES and Map.TREES[id]
    if not t or TR.down[id] then return end
    local sx, sz = sin(yaw), cos(yaw)
    -- 倒到贴着地面：往倒的方向量一下树梢落在哪，坡往下就多倒一点、往上就少倒一点；枝叶撑着，留五度
    local tipH = Map.height(t.x + sx * t.h * 0.9, t.z + sz * t.h * 0.9)
    local e = { yaw = yaw, t0 = animate and clock() or (clock() - 10), base = V(t.x, t.y, t.z), axis = V(sz, 0, -sx),
      final = clamp(math.pi / 2 - math.atan2(tipH - t.y, t.h * 0.9) - 0.09, 0.9, 1.9) }
    TR.down[id] = e
    st.trees.down += 1
    if animate then
      TR.anim[id] = e
      if G.sfx then pcall(G.sfx, "treeFall", V(t.x, t.y + 4, t.z), { rmax = 700 }) end
    else
      poseTree(id, e, e.final)
    end
  end
  local function stepTrees(now)
    for id, e in pairs(TR.anim) do
      local age = now - e.t0
      poseTree(id, e, fallAngle(e, age))
      if age > FALL_T + 0.45 then TR.anim[id] = nil end
    end
    -- 半秒一次：倒着的树里，模型才送到的（或者零件数变了的）补摆成倒着的
    if now < TR.slow then return end
    TR.slow = now + 0.5
    local shown = 0
    for id, e in pairs(TR.down) do
      if not TR.anim[id] then
        local m = TR.index[id]
        if m and m.Parent then
          if e.m ~= m or e.n ~= #m:GetChildren() then poseTree(id, e, e.final) end
          shown += 1
        end
      else
        shown += 1
      end
    end
    st.trees.shown = shown
  end
  local function resetTrees()
    for id, e in pairs(TR.down) do
      local m = TR.index[id]
      if e.m and e.m == m and m.Parent and e.parts then moveAll(e.parts, e.orig) end
    end
    table.clear(TR.down)
    table.clear(TR.anim)
    st.trees.down, st.trees.shown = 0, 0
  end
  local function syncAttr()
    if not st.on then return end
    local str = workspace:GetAttribute("TreesDown")
    if type(str) ~= "string" then return end
    for item in string.gmatch(str, "[^,]+") do
      local id, deg = string.match(item, "^(%d+):(%-?%d+)")
      local n = tonumber(id)
      if n and not TR.down[n] then fall(n, math.rad(tonumber(deg) or 0), false) end
    end
  end
  -- 属性和 fx 是同一帧写的：属性变了等 1.5 秒再补（fx 先播倒下去的那一下），进图时那一次马上摆
  local syncQueued = false
  workspace:GetAttributeChangedSignal("TreesDown"):Connect(function()
    if syncQueued or not st.on then return end
    syncQueued = true
    task.delay(1.5, function()
      syncQueued = false
      pcall(syncAttr)
    end)
  end)
  -- 接过前面的模块登记的那几个口子（Drive.lua 撞树、Fx.lua 收到倒树的特效都走这里）：在这张图上归这里，别的图照旧给原来的
  local base = { knock = G.treeKnock, fx = G.onTreeFx, state = G.plantState, isDown = G.treeIsDown }
  function G.treeKnock(t, dir, why, crush)
    if not st.on then
      if base.knock then return base.knock(t, dir, why, crush) end
      return
    end
    if not t or TR.down[t.id] or crush then return end
    fall(t.id, math.atan2(dir.X, dir.Z), true)
    pcall(function() G.R.Act:FireServer("treeHit", t.id, dir.X, dir.Z, false) end)
  end
  function G.onTreeFx(e)
    if not st.on then
      if base.fx then return base.fx(e) end
      return
    end
    if e.k == "treeReset" then
      resetTrees()
    elseif type(e.id) == "number" and type(e.d) == "number" then
      fall(e.id, e.d, true)
    end
  end
  function G.plantState(id)
    if not st.on then
      if base.state then return base.state(id) end
      return nil
    end
    local e = TR.down[id]
    if not e then return nil end
    return "down", clock() - e.t0, e.yaw
  end
  function G.treeIsDown(id)
    if not st.on then return base.isDown ~= nil and base.isDown(id) end
    return TR.down[id] ~= nil
  end
  G.mfDown = function() return TR.down end   -- 测试用

  ---------------------------------------------------------------- 每帧
  local tAll, worldAt = 0, 0
  local function step(cf, now, dt)
    tAll += dt
    local eye = cf.Position
    if now >= worldAt then   -- 两秒看一眼 codex 的零件在不在（流式加载：进图头几秒可能还没到）
      worldAt = now + 2
      local world = workspace:FindFirstChild("Rainforest")
      hookWorld(world)
      hookTrees(world)
    end
    stepSound(eye, now, dt)
    stepPlants(cf, now)
    stepMist(eye, now)
    stepSheets(eye, tAll)
    stepBirds(eye, tAll, now)
    stepTrees(now)
  end
  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("mistfall", function(dt)
    local on = Map.id == "mistfall"
    if on ~= st.on then
      st.on = on
      if on then
        META = META or require(RS:WaitForChild("MistfallMeta"))
        if not folder or not folder.Parent then
          folder = Instance.new("Folder")
          folder.Name = "MistfallView"
          folder.Parent = workspace
        end
        worldAt = 0
        task.defer(function() pcall(syncAttr) end)
      else
        stopSound()
        clearPlants()
        resetTrees()
        hookWorld(nil)
        hookTrees(nil)
      end
    end
    if not on then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    -- st.camCF：测试用（人还在机库里时镜头被机库占着：照这个位置算）
    local ok, err = pcall(step, st.camCF or cam.CFrame, clock(), (type(dt) == "number" and dt > 0) and min(dt, 0.1) or 1 / 60)
    if not ok and st.err ~= err then
      st.err = err
      warn("[雾冠河谷] 本机这一侧出错：" .. tostring(err))
    end
  end))
end

return MistfallView
