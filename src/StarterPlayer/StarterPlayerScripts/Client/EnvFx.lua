--!native
--!optimize 2
-- Roblox全面大战场（客户端）——风沙、直升机贴地的气浪、机轮接地（12-27 第一百零四包，用户「全面把这个游戏的特效和音效做到极致」）
--   · 沙漠图（Map.DESERT）：贴着沙面一缕一缕跟着风跑的细沙，沙丘脊线上往背风面吹出去的沙幕；隔半分钟左右来一阵大的。
--     淡，只在离镜头二三百格里；开着镜（视场小）不画——不在镜子前面糊一层；镜头离地七十格以上（在天上）不画
--   · 旋翼气浪：桨盘正下方那一团照旧（Fly.lua），这里加贴着地往四周滚出去的一圈尘、被吹跑的碎土；颜色跟着脚下的地（雪地是白的），水面上是白水雾
--   · 固定翼接地：主轮各自一口——跑道上是轮胎的青烟，土地上是尘（原来整架只在机身中间冒一团）
local EnvFx = {}

function EnvFx.init(G)
  local VL = G.vfx
  if not VL then return end
  local Map = G.Map
  local V, RGB = Vector3.new, Color3.fromRGB
  local TX, ns, cs, upCF, lookCF = VL.TX, VL.ns, VL.cs, VL.upCF, VL.lookCF
  local NID = Enum.NormalId
  local rnd = math.random
  EnvFx.stat = { drift = 0, crest = 0, ring = 0, tyre = 0 }   -- 测试看
  G.envFxStat = EnvFx.stat
  local stat = EnvFx.stat

  local function matAt(x, z)
    local h = Map.height(x, z)
    local ok, m = pcall(function() return (Map.surface and Map.surface(x, z, h)) or Map.material(x, z, h, Map.slope(x, z)) end)
    return ok and m or nil, h
  end

  ---------------------------------------------------------------- 风沙
  local SAND = { RGB(216, 194, 156), RGB(206, 184, 144) }
  VL.def("sandDrift", function()   -- 贴着沙面跑的一缕
    return { tex = TX.SMOKE, life = { 1.8, 3.2 }, spd = { 16, 30 }, dir = NID.Front, spread = { 9, 2 }, vp = true, sq = ns(0, 1.1, 1, 1.5), site = false,
      size = VL.nsE(0, 2.2, 0.6, 0.4, 4.6, 1.4, 1, 7, 2), tr = ns(0, 1, 0.22, 0.5, 0.65, 0.62, 1, 1), col = cs(SAND[1], SAND[2]), li = 1, prio = 3 }
  end, true)
  VL.def("sandCrest", function()   -- 沙丘脊线上吹出去的沙幕
    return { tex = TX.SMOKE, life = { 2.2, 4 }, spd = { 15, 30 }, dir = NID.Front, spread = { 12, 6 }, drag = 0.15, acc = V(0, -1.6, 0), rot = 8, site = false,
      size = VL.nsE(0, 3, 0.8, 0.35, 8, 2.4, 1, 17, 4), tr = ns(0, 1, 0.12, 0.55, 0.5, 0.72, 1, 1), col = cs(SAND[1], SAND[2]), li = 1, prio = 3 }
  end, true)
  local gustT, gustTill, nextT = os.clock() + 12, 0, 0
  local crests = {}   -- 正在吹沙的脊线
  local function stepSand(t)
    if t < nextT then return end
    nextT = t + 0.12
    if not Map.DESERT then nextT = t + 2 return end
    local cam = workspace.CurrentCamera
    if not cam or cam.FieldOfView < 45 or (G.drive and G.drive.sight == true) then return end
    local C = cam.CFrame.Position
    if C.Y - Map.height(C.X, C.Z) > 70 then return end
    if t > gustT then
      gustTill = t + 5 + rnd() * 4
      gustT = gustTill + 22 + rnd() * 26
    end
    local gust = t < gustTill
    local w = VL.wind()
    w = V(w.X, 0, w.Z)
    w = (w.Magnitude > 0.5) and w.Unit or V(-0.87, 0, 0.48)
    local pk = VL.perfK()
    local L = cam.CFrame.LookVector
    local yaw = math.atan2(-L.X, -L.Z)
    local function spot(r0, r1)
      local a = yaw + (rnd() - 0.5) * 2.3
      local r = r0 + (r1 - r0) * math.sqrt(rnd())
      return C.X - math.sin(a) * r, C.Z - math.cos(a) * r
    end
    if rnd() < (gust and 1 or 0.45) * pk then
      for _ = 1, gust and 2 or 1 do
        local x, z = spot(22, 230)
        local h = Map.height(x, z)
        local h2 = Map.height(x + w.X * 14, z + w.Z * 14)
        VL.emit("sandDrift", 1, lookCF(V(x, h + 0.9, z), V(w.X * 14, h2 - h, w.Z * 14)), gust and 2 or 1)
        stat.drift += 1
      end
    end
    -- 沙丘的脊：先找几处（迎风面高上来、背风面掉下去，再顺着风挪到最高的那一点），每处连着吹几秒——一条往背风面飘的沙幕，不是东一团西一团
    if #crests < (gust and 7 or 3) then
      for _ = 1, 3 do
        local x, z = spot(70, 600)
        local h = Map.height(x, z)
        if h - Map.height(x + w.X * 110, z + w.Z * 110) > 4 and h > Map.height(x - w.X * 80, z - w.Z * 80) then
          local bx, bz, bh = x, z, h
          for i = -3, 3 do
            local qx, qz = x + w.X * i * 14, z + w.Z * i * 14
            local qh = Map.height(qx, qz)
            if qh > bh then bx, bz, bh = qx, qz, qh end
          end
          crests[#crests + 1] = { x = bx, z = bz, till = t + 4 + rnd() * 5 }
          break
        end
      end
    end
    for i = #crests, 1, -1 do
      local c = crests[i]
      local dx, dz = c.x - C.X, c.z - C.Z
      if t > c.till or dx * dx + dz * dz > 700 * 700 or dx * L.X + dz * L.Z < 0 then   -- 吹完了、远了、转到镜头后面去了
        table.remove(crests, i)
      elseif rnd() < (gust and 0.9 or 0.5) * pk then
        local o = (rnd() - 0.5) * 22   -- 顺着脊线排开
        local x, z = c.x - w.Z * o, c.z + w.X * o
        VL.emit("sandCrest", 1, lookCF(V(x, Map.height(x, z) + 0.8, z), w + V(0, 0.16, 0)), gust and 2 or 1)
        stat.crest += 1
      end
    end
  end

  ---------------------------------------------------------------- 旋翼气浪贴着地滚出去的一圈（Fly.lua 每帧叫：W 是那副旋翼的下洗，k 0～1 多强）
  local function em(a, o)
    local pe = Instance.new("ParticleEmitter")
    VL.apply(pe, o)
    pe.Rate = 0
    pe.Parent = a
    return pe
  end
  local function buildRing(W, r)
    local R = { a = {}, dust = {}, grit = {} }
    for i = 0, 5 do
      local a = i / 6 * math.pi * 2
      local o = V(math.cos(a), 0, math.sin(a))
      local at = Instance.new("Attachment")
      at.Name = "WashRing"
      at.CFrame = CFrame.lookAt(o * r * 0.62, o * (r * 0.62 + 10) + V(0, 0.9, 0))
      at.Parent = W.part
      R.dust[i + 1] = em(at, { tex = TX.SMOKE, life = { 1.1, 2.3 }, spd = { 16, 34 }, dir = NID.Front, spread = { 34, 6 }, drag = 1.4, acc = V(0, 4, 0), wind = true, rot = 26,
        size = VL.nsE(0, r * 0.12, r * 0.04, 0.4, r * 0.32, r * 0.1, 1, r * 0.6, r * 0.14), tr = ns(0, 1, 0.1, 0.5, 0.5, 0.72, 1, 1), col = cs(RGB(200, 184, 148)), li = 1 })
      if i % 2 == 0 then
        R.grit[#R.grit + 1] = em(at, { tex = TX.GRIT, life = { 0.45, 0.95 }, spd = { 26, 54 }, dir = NID.Front, spread = { 40, 10 }, drag = 1.1, acc = V(0, -14, 0), rot = 160,
          size = ns(0, 0.7, 1, 1.5), tr = ns(0, 0.25, 0.7, 0.5, 1, 1), col = cs(RGB(130, 110, 82)), li = 1 })
      end
    end
    stat.ring += 1
    return R
  end
  local function rate(pe, x)
    local c = pe.Rate
    if x <= 0.05 then
      if c ~= 0 then pe.Rate = 0 end
    elseif c == 0 or math.abs(x - c) > c * 0.12 then pe.Rate = x end
  end
  function G.washFx(W, r, k, water, dist, x, z)
    local R = W.ring
    -- 12-28 第一百一十三包：隔着一段距离看的用流体模拟渲的连续帧（SimFx.lua wash），粒子只留一点；自己开的、贴近了照旧粒子
    W.simOn = G.simFx and G.simFx.wash and G.simFx.wash(W, (not water and k > 0.03 and dist > 110 and dist < 2600) and math.min(1, k * 1.25) or 0, V(W.part.Position.X, W.part.Position.Y - 0.56, W.part.Position.Z), r) or nil
    if k <= 0.03 or dist > 900 then
      if R and R.on then
        R.on = false
        for _, pe in ipairs(R.dust) do rate(pe, 0) end
        for _, pe in ipairs(R.grit) do rate(pe, 0) end
      end
      return
    end
    if not R then
      R = buildRing(W, r)
      W.ring = R
    end
    R.on = true
    local t = os.clock()
    if t > (R.mt or 0) then   -- 颜色、浓淡跟着脚下的地
      R.mt = t + 0.4
      local D = (not water and G.dustOf) and G.dustOf((matAt(x, z))) or nil
      local key = water and "w" or (D and D.name or "")
      if R.key ~= key then
        R.key = key
        R.k = water and 1 or math.clamp((D and D.k or 0.5) * 1.1, 0.25, 1)
        R.soft = water and 0 or (D and D.soft or 0.4)
        local c = cs(water and RGB(232, 240, 243) or (D and D.col or RGB(170, 150, 118)))
        for _, pe in ipairs(R.dust) do
          pe.Color = c
          pe.Lifetime = water and NumberRange.new(0.5, 1.1) or NumberRange.new(1.1, 2.3)
          pe.Acceleration = V(0, water and -14 or 4, 0)
        end
        if D and D.clod then
          for _, pe in ipairs(R.grit) do pe.Color = cs(D.clod) end
        end
      end
    end
    local q = VL.perfK() * ((dist > 420) and 0.5 or 1) * (W.simOn and 0.3 or 1)
    for _, pe in ipairs(R.dust) do rate(pe, (2 + 9 * k) * R.k * q) end
    for _, pe in ipairs(R.grit) do rate(pe, (dist < 260) and 14 * k * R.soft * q or 0) end
  end

  ---------------------------------------------------------------- 机轮接地（Fly.lua touchdown）
  VL.def("tyrePuff", function(s, code)
    local P = code and code ~= "c" and G.groundPal and G.groundPal(code) or nil
    return { tex = TX.SMOKE, life = { 0.8, 1.9 }, spd = { 4 * s, 13 * s }, spread = 30, drag = 1.8, acc = V(0, 2.4, 0), wind = true, rot = 40,
      size = VL.nsE(0, 1 * s, 0.3, 0.35, 3.4 * s, 1, 1, 7.5 * s, 2), tr = ns(0, 0.3, 0.35, 0.55, 1, 1), col = cs(P and P.dust or RGB(226, 227, 226)), prio = 2 }
  end)
  function G.touchdownFx(cf, d, k)
    local g = d.gear and d.gear.main
    local gx, gz = g and g.x or (d.W or 12) * 0.12, g and g.z or 3
    local back = -cf.LookVector
    for _, s in ipairs({ -1, 1 }) do
      local w = cf * V(gx * s, 0, gz)
      local m, h = matAt(w.X, w.Z)
      local p = V(w.X, math.max(h, 0) + 0.5, w.Z)
      local D = G.dustOf and G.dustOf(m) or nil
      local code = "c"
      if D and D.soft > 0 and G.groundUnder then
        local ok, c = pcall(G.groundUnder, p, 6)
        code = ok and c or "d"
      end
      VL.emit("tyrePuff", 1, upCF(p, (back + V(0, 0.8, 0)).Unit), 5 + 10 * k, code)
      stat.tyre += 1
    end
  end

  G.frameConn("envfx", function() stepSand(os.clock()) end)
end

return EnvFx
