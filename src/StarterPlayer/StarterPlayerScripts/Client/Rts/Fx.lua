--!optimize 2
-- 建国（客户端）——弹道和爆炸：
--   爆炸用原来的爆炸特效（Client/Fx.lua：火球、黑烟、土柱、冲击波、声音）——在一个单独的上下文里初始化它，地面高度换成这张沙盘的；
--     画的大小 = 武器原来的爆炸半径 × FX_K（0.45：比模型的 0.25 大一点，俯看也看得清）。原来的特效起不来就用这里自己的简单版
--   弹自己画：曳光（步枪、机枪、机关炮、高炮）、炮弹（亮点 + 短尾）、导弹（弹体、尾焰、白烟，追着目标飞）、火箭炮（抛物线、长烟）、
--   子母弹（到了上空散开，几颗小炸弹各炸一下：位置跟服务器按同一个种子算）；炮口焰、开火声
local Fx = {}

function Fx.init(C)
  local RS = game:GetService("ReplicatedStorage")
  local RunService = game:GetService("RunService")
  local Debris = game:GetService("Debris")
  local D, RM, G = C.D, C.RM, C.G
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local MAT = Enum.Material
  local max, min, sqrt, sin, cos, pi, floor = math.max, math.min, math.sqrt, math.sin, math.cos, math.pi, math.floor
  local hash2 = RM.hash2
  local FX_K = 0.45
  C.FX_K = FX_K
  local client = script.Parent.Parent

  local folder = Instance.new("Folder")
  folder.Name = "RtsFx"
  folder.Parent = workspace

  ---------------------------------------------------------------- 借原来的爆炸特效

  local FG = setmetatable({ perfFixed = false, perfT = {}, perfMax = {}, S = {} }, { __index = G })
  FG.onMap = function() end
  FG.frameConn = function(_, f) return RunService.RenderStepped:Connect(f) end
  local okW, errW = pcall(function()
    local MapM = require(RS:WaitForChild("Map"))
    MapM.height = function(x, z) return C.map and C.map.height(x, z) or RM.GROUND end
    MapM.ground = MapM.height
    MapM.DESERT = false
    local mod = client:WaitForChild("Fx", 5)
    require(mod).init(FG)
  end)
  if okW and FG.onFx then
    C.wtFx = FG
  else
    C.wtFx = nil
    warn("[建国] 原来的爆炸特效没起来，用简单版：" .. tostring(errW))
  end
  C.step("wtfx", 55, function(dt)
    if C.wtFx and FG.stepFx then FG.stepFx(dt) end
  end)

  local function snd(name, pos)
    if C.wtFx and FG.playSound then pcall(FG.playSound, name, pos) end
  end

  ---------------------------------------------------------------- 零件池

  local function mk(size, color, mat, shape)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.Color, p.Material = size, color, mat or MAT.Neon
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Parent = folder
    return p
  end
  local function trailOn(p, w, life, c0, c1, t0)
    local a0 = Instance.new("Attachment")
    a0.Position = V(0, w / 2, 0)
    a0.Parent = p
    local a1 = Instance.new("Attachment")
    a1.Position = V(0, -w / 2, 0)
    a1.Parent = p
    local tr = Instance.new("Trail")
    tr.Attachment0, tr.Attachment1 = a0, a1
    tr.Lifetime = life
    tr.FaceCamera = true
    tr.Color = ColorSequence.new(c0, c1 or c0)
    tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, t0 or 0.2), NumberSequenceKeypoint.new(1, 1) })
    tr.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 2.2) })
    tr.LightEmission = 0
    tr.Parent = p
    return tr
  end

  ---------------------------------------------------------------- 简单版爆炸（原来的特效起不来时）

  local function simpleBoom(p, r)
    local f = mk(V(1, 1, 1) * r, RGB(255, 200, 120), MAT.Neon, Enum.PartType.Ball)
    f.CFrame = CF(p)
    local l = Instance.new("PointLight")
    l.Range, l.Brightness, l.Color = r * 4, 3, RGB(255, 170, 90)
    l.Parent = f
    local TS = game:GetService("TweenService")
    TS:Create(f, TweenInfo.new(0.35), { Size = V(1, 1, 1) * r * 2.6, Transparency = 1 }):Play()
    TS:Create(l, TweenInfo.new(0.35), { Brightness = 0 }):Play()
    Debris:AddItem(f, 0.4)
    local s = mk(V(0.2, 0.2, 0.2), RGB(0, 0, 0), MAT.SmoothPlastic)
    s.Transparency = 1
    s.CFrame = CF(p)
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = "rbxasset://textures/particles/explosion01_smoke_main.dds"
    pe.Rate = 0
    pe.Lifetime = NumberRange.new(1.5, 2.5)
    pe.Speed = NumberRange.new(r * 0.6, r * 1.4)
    pe.SpreadAngle = Vector2.new(180, 180)
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, r * 0.8), NumberSequenceKeypoint.new(1, r * 2.2) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(RGB(50, 46, 42))
    pe.Drag = 3
    pe.Parent = s
    pe:Emit(6)
    Debris:AddItem(s, 3)
  end

  -- 炸一下：cat 是原来特效的类别（gun / nade / shell / rkt / msl / bomb / wreck），r 是原来的爆炸半径（格，真实尺寸）
  function C.boomAt(p, cat, r)
    if typeof(p) ~= "Vector3" then return end
    r = (r or 8) * FX_K
    if C.wtFx then
      local ok = pcall(FG.onFx, { { k = "boom", p = p, c = cat or "shell", r = r } })
      if ok then return end
    end
    simpleBoom(p, max(0.8, r * 0.5))
  end

  ---------------------------------------------------------------- 弹

  local flying = {}
  -- 炮口在哪：单位（正）/ 建筑（负）/ 支援（0：给 sx sz）
  local function muzzleOf(e)
    local s = e.s
    if s and s > 0 then
      local p, v = C.unitPos(s)
      if p and v then
        local def = v.def
        local h = (def.armor == "inf") and 1.3 or ((def.air and 0.3) or 1.7)
        local dir = V(-sin(v.cur.yaw), 0, -cos(v.cur.yaw))
        local tv = v.samples[#v.samples]
        if tv and def.turret then dir = V(-sin(tv.ty), 0, -cos(tv.ty)) end
        return p + V(0, h, 0) + dir * ((def.armor == "inf") and 0.6 or (def.radius or 2) * 0.9), dir, v
      end
    elseif s and s < 0 then
      local b = C.blds[-s]
      if b and b.origin then return b.origin.Position + V(0, (b.B and b.B.top or 4) * 0.8, 0), nil, nil end
    end
    if e.sx then return V(e.sx, (C.map and C.map.surfaceY(e.sx, e.sz) or 24) + 4, e.sz), nil, nil end
    return nil
  end
  local function targetPos(e)
    local t = e.t
    if t and t > 0 then
      local p = C.unitPos(t)
      if p then return p + V(0, 0.8, 0) end
    elseif t and t < 0 then
      local b = C.blds[-t]
      if b and b.origin then return b.origin.Position + V(0, 2, 0) end
    end
    return nil
  end

  local function flash(p, size, col, light)
    local f = mk(V(size, size, size), col or RGB(255, 220, 150), MAT.Neon, Enum.PartType.Ball)
    f.CFrame = CF(p)
    if light then
      local l = Instance.new("PointLight")
      l.Range, l.Brightness, l.Color = light, 2.5, RGB(255, 190, 120)
      l.Parent = f
    end
    Debris:AddItem(f, 0.06)
  end

  local PROJ = {
    bullet = { size = V(0.07, 0.07, 1.4), col = RGB(255, 226, 150) },
    ac = { size = V(0.12, 0.12, 1.8), col = RGB(255, 190, 110) },
    flak = { size = V(0.1, 0.1, 2.0), col = RGB(255, 210, 120) },
    shell = { size = V(0.3, 0.3, 0.9), col = RGB(255, 236, 190), trail = { 0.18, 0.25, RGB(255, 210, 160), RGB(160, 150, 140), 0.35 } },
    rpg = { size = V(0.18, 0.18, 0.6), col = RGB(80, 84, 70), mat = MAT.Metal, glow = true, trail = { 0.25, 0.7, RGB(210, 206, 196), RGB(160, 156, 150), 0.3 } },
    atgm = { size = V(0.2, 0.2, 0.8), col = RGB(90, 94, 80), mat = MAT.Metal, glow = true, trail = { 0.25, 1.0, RGB(226, 224, 218), RGB(180, 178, 172), 0.35 } },
    sam = { size = V(0.2, 0.2, 1.0), col = RGB(220, 220, 214), mat = MAT.Metal, glow = true, trail = { 0.35, 1.4, RGB(236, 236, 232), RGB(200, 200, 196), 0.25 } },
    agm = { size = V(0.24, 0.24, 1.1), col = RGB(200, 200, 194), mat = MAT.Metal, glow = true, trail = { 0.3, 1.2, RGB(230, 228, 222), RGB(190, 188, 184), 0.3 } },
    aam = { size = V(0.2, 0.2, 1.2), col = RGB(220, 220, 214), mat = MAT.Metal, glow = true, trail = { 0.3, 1.2, RGB(236, 236, 232), RGB(200, 200, 196), 0.3 } },
    rocket = { size = V(0.26, 0.26, 1.5), col = RGB(100, 104, 92), mat = MAT.Metal, glow = true, trail = { 0.5, 2.2, RGB(220, 214, 204), RGB(150, 146, 140), 0.2 } },
    -- 战术导弹（导弹发射井）：白色弹体、粗长的白烟
    tbm = { size = V(0.8, 0.8, 4.6), col = RGB(230, 230, 224), mat = MAT.SmoothPlastic, glow = true, trail = { 1.6, 6.0, RGB(240, 238, 232), RGB(196, 192, 186), 0.1 } },
  }

  -- 一大团烟柱（大爆炸以后、核电站殉爆）：慢慢往上冒、散开
  local function smokeColumn(p, r, dur, col)
    local s = mk(V(0.2, 0.2, 0.2), RGB(0, 0, 0), MAT.SmoothPlastic)
    s.Transparency = 1
    s.CFrame = CF(p)
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = "rbxasset://textures/particles/explosion01_smoke_main.dds"
    pe.Rate = 10
    pe.Lifetime = NumberRange.new(5, 8)
    pe.Speed = NumberRange.new(r * 0.25, r * 0.45)
    pe.SpreadAngle = Vector2.new(14, 14)
    pe.EmissionDirection = Enum.NormalId.Top
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, r * 0.35), NumberSequenceKeypoint.new(1, r * 1.2) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(0.7, 0.6), NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(col or RGB(52, 48, 44))
    pe.RotSpeed = NumberRange.new(-20, 20)
    pe.Drag = 0.6
    pe.Acceleration = V(1.5, 0.6, 0.5)
    pe.Parent = s
    task.delay(dur, function() pe.Enabled = false end)
    Debris:AddItem(s, dur + 9)
  end
  -- 大爆炸：主爆 + 一圈二次爆 + 一道亮光 + 烟柱
  local function bigBoom(p, R, cat)
    C.boomAt(p, cat or "bomb", R)
    local f = mk(V(1, 1, 1), RGB(255, 236, 200), MAT.Neon, Enum.PartType.Ball)
    f.CFrame = CF(p)
    local l = Instance.new("PointLight")
    l.Range, l.Brightness, l.Color, l.Shadows = 60, 6, RGB(255, 200, 140), false
    l.Parent = f
    local TS = game:GetService("TweenService")
    TS:Create(f, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = V(1, 1, 1) * R * 0.5, Transparency = 1 }):Play()
    TS:Create(l, TweenInfo.new(1.2), { Brightness = 0 }):Play()
    Debris:AddItem(f, 1.3)
    local rr = R * FX_K * 0.6
    for k = 1, 7 do
      local a = k / 7 * 2 * pi + hash2(k, floor(p.X), 91)
      local d = rr * (0.5 + hash2(k, floor(p.Z), 92) * 0.6)
      local x, z = p.X + cos(a) * d, p.Z + sin(a) * d
      local y = C.map and C.map.surfaceY(x, z) or p.Y
      task.delay(0.15 + k * 0.09, function() C.boomAt(V(x, y + 0.3, z), "shell", 14) end)
    end
    smokeColumn(p + V(0, 1, 0), R * FX_K * 0.5, 14)
    snd("boom", p)
  end
  C.bigBoom = bigBoom

  local function launch(e)
    local wk = D.W_LIST[e.w]
    local w = wk and D.W[wk]
    if not w then return end
    local a = muzzleOf(e)
    local b = V(e.x, e.y, e.z)
    if not a then
      if not (e.sx and e.sz) then return end
      a = V(e.sx, (C.map and C.map.surfaceY(e.sx, e.sz) or 24) + 3, e.sz)
    end
    -- 没打中的：落点偏一点
    if not e.h and w.acc < 1 and e.t ~= 0 then
      local ang = hash2(e.sd or 1, 3, 31) * 2 * pi
      b = b + V(cos(ang), 0, sin(ang)) * (1.5 + hash2(e.sd or 1, 4, 32) * 2.5)
      b = V(b.X, C.map and max(C.map.height(b.X, b.Z), RM.WATER) or b.Y, b.Z)
    end
    local proj = w.proj
    local spec = (w.big and PROJ.tbm) or PROJ[proj] or PROJ.bullet
    -- 炮口焰、声音
    if proj == "bullet" or proj == "ac" or proj == "flak" then
      flash(a, (proj == "bullet") and 0.35 or 0.6, RGB(255, 214, 140), (proj ~= "bullet") and 6 or nil)
      if hash2(e.sd or 0, 1, 1) < 0.5 then snd((proj == "bullet") and "rifle" or "lmg", a) end
    elseif proj == "shell" then
      flash(a, 1.1, RGB(255, 210, 140), 14)
      snd("boom", a)
      if C.wtFx then pcall(FG.onFx, { { k = "boom", p = a, c = "gun", r = 1.2 } }) end
    elseif w.big then
      -- 战术导弹：井口一大团白烟、亮光，过一会儿才看得见弹（服务器给的延迟）
      task.delay(e.dl or 0, function()
        flash(a, 3, RGB(255, 220, 160), 40)
        snd("rocket", a)
        smokeColumn(a, 6, 2.5, RGB(206, 202, 196))
      end)
    else
      flash(a, 0.7, RGB(255, 200, 130), 8)
      snd("rocket", a)
    end
    local p = mk(spec.size, spec.col, spec.mat or MAT.Neon)
    if spec.glow then
      -- 尾焰：一颗亮点跟在弹屁股后面
      local g = mk(V(0.22, 0.22, 0.22), RGB(255, 200, 120), MAT.Neon, Enum.PartType.Ball)
      local l = Instance.new("PointLight")
      l.Range, l.Brightness, l.Color = 6, 1.6, RGB(255, 180, 100)
      l.Parent = g
      flying[#flying + 1] = { glowOf = p, part = g, dead = false, follow = true }
    end
    if spec.trail then trailOn(p, spec.trail[1], spec.trail[2], spec.trail[3], spec.trail[4], spec.trail[5]) end
    local f = e.f or 0.2
    local arc = w.arc and ((b - a).Magnitude * 0.22 + 8) or 0
    flying[#flying + 1] = { part = p, a = a, b = b, t0 = os.clock() + (e.dl or 0), f = f, arc = arc, homing = (proj == "atgm" or proj == "sam" or proj == "agm" or proj == "aam"),
      e = e, w = w, proj = proj, hidden = (e.dl or 0) > 0 }
    if (e.dl or 0) > 0 then p.Transparency = 1 end
  end

  local function arrive(fl)
    local e, w = fl.e, fl.w
    local p = fl.cur or fl.b
    local proj = fl.proj
    if proj == "bullet" then
      -- 子弹：地上一小撮土
      if hash2(e.sd or 0, 2, 2) < 0.35 then flash(p, 0.25, RGB(255, 230, 180)) end
      return
    end
    if proj == "flak" then
      local s = mk(V(1.2, 1.2, 1.2), RGB(40, 38, 36), MAT.SmoothPlastic, Enum.PartType.Ball)
      s.Transparency = 0.3
      s.CFrame = CF(p)
      game:GetService("TweenService"):Create(s, TweenInfo.new(1.2), { Size = V(3, 3, 3), Transparency = 1 }):Play()
      Debris:AddItem(s, 1.3)
      flash(p, 0.6, RGB(255, 200, 120))
      return
    end
    if w.cluster then
      -- 子母弹：在目标上空散开，几颗小炸弹各炸一下（跟服务器的位置一样）
      flash(p + V(0, 7, 0), 1.0, RGB(255, 220, 160), 10)
      local R = (w.splash or 8) * 1.5
      for b = 1, (w.cluster or 1) do
        local ang = hash2(e.sd, b, 77) * 2 * pi
        local r = sqrt(hash2(e.sd, b + 100, 78)) * R
        local x, z = e.x + cos(ang) * r, e.z + sin(ang) * r
        local y = C.map and C.map.surfaceY(x, z) or p.Y
        task.delay(0.12 + hash2(e.sd, b, 79) * 0.35, function() C.boomAt(V(x, y + 0.2, z), "nade", 9) end)
      end
      return
    end
    if w.big then bigBoom(p, w.boomR or 60, w.boomC) return end
    C.boomAt(p, w.boomC or "shell", w.boomR or 6)
  end

  C.step("proj", 40, function(dt)
    local now = os.clock()
    local i = 1
    while i <= #flying do
      local fl = flying[i]
      local done = false
      if fl.glowOf then
        -- 尾焰跟着弹体
        local host = fl.glowOf
        if not host.Parent then done = true
        else
          fl.part.CFrame = host.CFrame * CF(0, 0, host.Size.Z / 2 + 0.1)
          fl.part.Transparency = (host.Transparency >= 1) and 1 or 0   -- 还没打出去（延迟）的弹，尾焰也先藏着
        end
      else
        local t = (now - fl.t0) / max(0.05, fl.f)
        if t >= 0 then
          if fl.hidden then fl.hidden = false fl.part.Transparency = 0 end
          local b = fl.b
          if fl.homing then
            local tp = targetPos(fl.e)
            if tp then b = tp fl.b = tp end
          end
          local tt = min(1, t)
          local pos = fl.a:Lerp(b, tt)
          if fl.arc > 0 then pos = pos + V(0, 4 * fl.arc * tt * (1 - tt), 0) end
          -- 朝向：沿着走的方向
          local nxt = fl.a:Lerp(b, min(1, tt + 0.02))
          if fl.arc > 0 then nxt = nxt + V(0, 4 * fl.arc * min(1, tt + 0.02) * (1 - min(1, tt + 0.02)), 0) end
          local dirv = nxt - pos
          if dirv.Magnitude > 1e-4 then fl.part.CFrame = CFrame.lookAt(pos, pos + dirv) else fl.part.CFrame = CF(pos) end
          fl.cur = pos
          if t >= 1 then
            done = true
            local ok, err = pcall(arrive, fl)
            if not ok then C.showError("弹落地：" .. tostring(err)) end
          end
        end
      end
      if done then
        local p = fl.part
        if p and p.Parent then
          -- 有烟尾的留一会儿让烟散掉
          local tr = p:FindFirstChildOfClass("Trail")
          if tr then
            p.Transparency = 1
            tr.Enabled = false
            Debris:AddItem(p, tr.Lifetime + 0.1)
          else
            p:Destroy()
          end
        end
        flying[i] = flying[#flying]
        flying[#flying] = nil
      else
        i += 1
      end
    end
  end)

  ---------------------------------------------------------------- 服务器来的事件

  function C.onFx(list)
    if C.scene ~= "match" then return end   -- 在首都：沙盘上的弹、爆炸不画
    for _, e in ipairs(list) do
      local k = e.k
      if k == "f" then
        local ok, err = pcall(launch, e)
        if not ok then C.showError("开火：" .. tostring(err)) end
      elseif k == "die" then
        local key = D.U_LIST[e.u or 0]
        local def = key and D.U[key]
        if def then
          local y = (C.map and C.map.surfaceY(e.x, e.z) or 24) + (e.y or 0)
          if def.armor ~= "inf" then C.boomAt(V(e.x, y + 1, e.z), def.air and "msl" or "wreck", def.air and 14 or 12) end
        end
        if C.unitDied then C.unitDied(e) end
      elseif k == "deploy" then
        C.boomAt(V(e.x, (C.map and C.map.surfaceY(e.x, e.z) or 24) + 0.5, e.z), "gun", 2)
      elseif k == "meltdown" then
        -- 核电站殉爆：大爆炸 + 很久不散的白汽烟柱
        local y = (C.map and C.map.surfaceY(e.x, e.z) or e.y or 24) + 2
        local p = V(e.x, y, e.z)
        bigBoom(p, (D.W.meltdown and D.W.meltdown.boomR) or 50, "bomb")
        smokeColumn(p + V(0, 3, 0), 9, 40, RGB(178, 176, 170))
      end
    end
  end
end

return Fx
