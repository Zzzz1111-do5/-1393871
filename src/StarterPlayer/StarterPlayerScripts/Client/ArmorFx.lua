-- Roblox全面大战场（客户端）——爆反起爆、主动防御拦截的特效（用户 11-19：给坦克实现爆反和主动拦截，画质要惊艳）
--   era（服务器 Era.lua）：块的位置 p、朝外 n——顺着朝外喷出去的一团火（白热的芯、橙色的外焰）、一圈冲击波、一把火星、几片翻滚的钢片、
--     一团黑灰色的硝烟慢慢往上飘；一声干脆的爆响叠一声闷响；夜里一闪照亮车身和地面；自己在车里 / 离得近的震一下
--   aps（服务器 Aps.lua）：那一侧的发射器口一闪、一道拦截弹的亮线射到来袭弹那里，空中炸开（火球小、破片锥朝外喷）、来袭弹的碎片
--     顺着原来的方向散落；发射器「砰」一声、空中「嘭」一声
--   都登记在 G.fxExtra（Fx.lua 的 onFx 分发）
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local ArmorFx = {}

function ArmorFx.init(G)
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local BALL, CYL = Enum.PartType.Ball, Enum.PartType.Cylinder
  local NEON = Enum.Material.Neon
  local EXP = "rbxasset://sounds/impact_explosion_03.mp3"
  local THUD = "rbxasset://sounds/action_jump_land.mp3"
  local TICK = "rbxasset://sounds/volume_slider.ogg"
  local me = Players.LocalPlayer
  local part = G.fxPart
  local function tween(o, t, props, style, dir)
    local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
    tw:Play()
    return tw
  end
  local SND = {
    era = { { id = EXP, vol = 1.1, s = { 1.35, 1.5 }, reg = { 0.02, 0.7 }, eq = { 2, 4, 3 } }, { id = THUD, vol = 1.0, s = { 0.62, 0.7 }, eq = { 6, 0, -6 } } },
    apsPop = { { id = EXP, vol = 0.55, s = { 2.2, 2.5 }, reg = { 0.02, 0.25 }, eq = { -4, 4, 6 } }, { id = TICK, vol = 0.8, s = { 0.5, 0.6 } } },
    apsBoom = { { id = EXP, vol = 0.9, s = { 1.15, 1.3 }, reg = { 0.02, 0.9 }, eq = { 3, 2, 0 } } },
  }

  -- 一个地方冒一团烟（粒子一次喷出来，烟自己慢慢散）
  local function smokeAt(p, n, color, size, life, count)
    local holder = part(nil, V(0.2, 0.2, 0.2), CF(p), RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1)
    local em = Instance.new("ParticleEmitter")
    em.Texture = "rbxasset://textures/particles/smoke_main.dds"
    em.Color = ColorSequence.new(color, color:Lerp(RGB(30, 30, 30), 0.4))
    em.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.4), NumberSequenceKeypoint.new(0.4, size), NumberSequenceKeypoint.new(1, size * 1.8) })
    em.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(0.6, 0.55), NumberSequenceKeypoint.new(1, 1) })
    em.Lifetime = NumberRange.new(life * 0.6, life)
    em.Speed = NumberRange.new(3, 9)
    em.SpreadAngle = Vector2.new(50, 50)
    em.Acceleration = V(0, 2.2, 0)
    em.Drag = 2.2
    em.RotSpeed = NumberRange.new(-40, 40)
    em.Rotation = NumberRange.new(0, 360)
    em.LightInfluence = 0.85
    em.Enabled = false
    em.Parent = holder
    holder.CFrame = CFrame.lookAt(p, p + n)
    em.EmissionDirection = Enum.NormalId.Front
    em:Emit(count)
    Debris:AddItem(holder, life + 0.5)
  end

  -- 火星：count 颗沿着 n 周围的半球飞出去，划一道就灭
  local function sparks(p, n, count, speed, color)
    for _ = 1, count do
      local d = (n + V(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 1.6).Unit
      local len = speed * (0.5 + math.random() * 0.6)
      local s = part(nil, V(0.09, 0.09, 0.7), CFrame.lookAt(p, p + d), color or RGB(255, 196, 110), NEON, 0)
      tween(s, 0.28 + math.random() * 0.2, { CFrame = CFrame.lookAt(p + d * len + V(0, -len * 0.15, 0), p + d * (len + 1)), Size = V(0.04, 0.04, 0.25), Transparency = 1 })
      Debris:AddItem(s, 0.55)
    end
  end

  -- 翻滚飞出去的碎片（钢片），落一点再淡掉
  local function debris(p, n, count, color, sz)
    for _ = 1, count do
      local d = (n * 0.8 + V(math.random() - 0.5, math.random() * 0.6, math.random() - 0.5)).Unit
      local s = part(nil, V(sz * (0.6 + math.random()), sz * (0.5 + math.random() * 0.6), 0.06), CF(p), color, Enum.Material.CorrodedMetal, 0)
      local far = 4 + math.random() * 7
      local spin = CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
      tween(s, 0.9, { CFrame = CF(p + d * far + V(0, -2.5, 0)) * spin }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
      task.delay(0.9, function() if s.Parent then tween(s, 0.5, { Transparency = 1 }) end end)
      Debris:AddItem(s, 1.5)
    end
  end

  -- 一团火：白热的芯 + 橙色外焰，顺着 n 拉长
  local function fireball(p, n, r)
    local look = CFrame.lookAt(p, p + n)
    local core = part(BALL, V(r * 0.5, r * 0.5, r * 0.9), look * CF(0, 0, -r * 0.2), RGB(255, 246, 220), NEON, 0)
    tween(core, 0.14, { Size = V(r * 1.1, r * 1.1, r * 2.1), Transparency = 1 })
    Debris:AddItem(core, 0.2)
    local outer = part(BALL, V(r * 0.8, r * 0.8, r * 1.2), look * CF(0, 0, -r * 0.4), RGB(255, 142, 44), NEON, 0.1)
    tween(outer, 0.3, { Size = V(r * 2.2, r * 2.2, r * 3.4), CFrame = look * CF(0, 0, -r * 1.1), Transparency = 1 })
    Debris:AddItem(outer, 0.35)
    -- 冲击波：贴着块的面往外扩的一圈
    local ring = part(CYL, V(0.08, r * 0.6, r * 0.6), look * CFrame.Angles(0, math.pi / 2, 0), RGB(255, 226, 190), NEON, 0.35)
    tween(ring, 0.25, { Size = V(0.04, r * 4.5, r * 4.5), Transparency = 1 })
    Debris:AddItem(ring, 0.3)
  end

  local function nearMe(p, r)
    local cam = workspace.CurrentCamera
    return cam and (cam.CFrame.Position - p).Magnitude < r
  end

  G.fxExtra = G.fxExtra or {}

  G.fxExtra.era = function(e)
    if typeof(e.p) ~= "Vector3" then return end
    local n = (typeof(e.n) == "Vector3" and e.n.Magnitude > 0.5) and e.n.Unit or V(0, 1, 0)
    local p = e.p
    if G.flash then G.flash(p + n, RGB(255, 170, 90), 34, 7, 0.22) end
    fireball(p + n * 0.3, n, 2.4)
    sparks(p + n * 0.3, n, 18, 16)
    debris(p + n * 0.2, n, 4, RGB(64, 62, 54), 0.5)
    smokeAt(p + n * 0.8, n, RGB(70, 68, 64), 5, 3.2, 14)
    if G.sfx then G.sfx(SND.era, p, { must = true }) end
    if G.shake and nearMe(p, 60) then
      local mine = G.drive and G.drive.id == e.id
      G.shake(mine and 0.45 or 0.2)
    end
    G.eraFxCount = (G.eraFxCount or 0) + 1   -- 测试用
  end

  -- 主动防御拦截（用户 11-28 夜「部分有主动防御系统的坦克 可以选装 然后 要给aps加一个动画」）：原来零点一两秒一闪（亮球 + 一道线）就没了，看不清。
  --   现在照真的系统各一套：
  --   · Trophy（两侧能转的发射器）：离来袭弹最近的那个先转过去（0.1 秒）、打出一锥白热的爆炸成形弹丸，空中炸开；一秒以后慢慢转回去
  --   · GL5（四角的发射单元）：那一角打出一发拦截弹，拖一道白烟飞过去，空中炸开
  --   · 竞技场-M（座圈一圈的发射盒）：对抗弹往上抛到来袭弹上方，炸开往下打
  --   都有：发射口一闪、一团白烟慢慢散；空中一团火、往外的火星、来袭弹的碎片顺着原来的方向掉，一团黑烟留几秒；「砰」一声、「嘭」一声
  --   都用特效库的软贴图（不用硬边的霓虹块）
  local RunService = game:GetService("RunService")
  local VL = G.vfx
  local apsDefs = false
  local function apsRecipes()
    VL = VL or G.vfx
    if apsDefs or not VL then return end
    apsDefs = true
    local TX, ns, cs = VL.TX, VL.ns, VL.cs
    local FRONT = Enum.NormalId.Front
    VL.def("apsFlash", function() return { tex = TX.GLOW, life = { 0.07, 0.11 }, spd = { 0, 0 }, size = ns(0, 2.2, 1, 4.8), tr = ns(0, 0, 1, 1),
      col = cs(RGB(255, 246, 222), RGB(255, 196, 120)), le = 1, li = 0, bright = 6, z = 3, prio = 1 } end, true)
    VL.def("apsPuff", function() return { tex = TX.SMOKE, life = { 2.4, 3.8 }, spd = { 4, 10 }, spread = 25, dir = FRONT, drag = 2.4, acc = V(0, 1.6, 0), wind = true,
      rot = 10, wup = true, size = ns(0, 1.2, 0.3, 2.8, 1, 4.6), tr = ns(0, 0.15, 0.5, 0.45, 1, 1), col = cs(RGB(222, 220, 214), RGB(176, 174, 168)), prio = 2 } end, true)
    VL.def("apsTrail", function() return { tex = TX.SMOKE, life = { 1.0, 1.8 }, spd = { 0.5, 2 }, spread = 180, drag = 2, acc = V(0, 0.8, 0), wind = true, rot = 10,
      size = ns(0, 0.55, 1, 1.8), tr = ns(0, 0.25, 1, 1), col = cs(RGB(228, 226, 222)), prio = 2 } end, true)
    VL.def("apsFrag", function() return { tex = TX.GLOW, life = { 0.08, 0.16 }, spd = { 160, 260 }, spread = 7, dir = FRONT, size = ns(0, 0.38, 1, 0.12),
      tr = ns(0, 0, 1, 0.4), col = cs(RGB(255, 240, 196), RGB(255, 172, 92)), le = 1, li = 0, bright = 4, vp = true, sq = ns(0, 3, 1, 2), prio = 1 } end, true)
    VL.def("apsBurst", function() return { tex = TX.CORE, life = { 0.4, 0.7 }, spd = { 4, 14 }, spread = 180, drag = 5, acc = V(0, 4, 0), rot = 60,
      size = ns(0, 1.6, 0.3, 3.8, 1, 4.8), tr = ns(0, 0, 0.4, 0.15, 0.8, 0.6, 1, 1),
      col = cs(0, RGB(255, 240, 210), 0.35, RGB(255, 160, 70), 0.75, RGB(150, 64, 30), 1, RGB(60, 40, 30)), le = 0.85, li = 0, bright = 3, z = 2,
      shape = { "Sphere", "Volume", "Outward" }, box = V(1.5, 1.5, 1.5), prio = 1 } end, true)
    VL.def("apsSoot", function() return { tex = TX.SOOT, life = { 4, 7 }, spd = { 2, 6 }, spread = 180, drag = 1.6, acc = V(0, 1.8, 0), wind = true, rot = 6,
      wup = true, li = 1, le = 0, size = ns(0, 2, 0.3, 4.6, 1, 7.5), tr = ns(0, 0.6, 0.05, 0.15, 0.45, 0.3, 1, 1), col = cs(RGB(255, 255, 255)), prio = 2 } end, true)
    VL.def("apsSpark", function() return { tex = TX.GLOW, life = { 0.3, 0.8 }, spd = { 25, 60 }, spread = 70, dir = FRONT, drag = 1, acc = V(0, -50, 0),
      size = ns(0, 0.4, 1, 0.1), tr = ns(0, 0, 1, 0.3), col = cs(RGB(255, 228, 160), RGB(255, 140, 60)), le = 1, li = 0, bright = 3, vp = true,
      sq = ns(0, 2.2, 1, 1), prio = 3 } end, true)
  end
  local function emit(name, cf, n) if VL then VL.emit(name, 1, cf, n) end end

  G.fxExtra.aps = function(e)
    if typeof(e.p) ~= "Vector3" then return end
    apsRecipes()
    local p = e.p
    local v = G.viewById and G.viewById(e.id)
    local M = v and v.M
    local tF = v and v.tF
    local sys = e.sys
    local tv = (typeof(e.v) == "Vector3" and e.v.Magnitude > 0.5) and e.v.Unit or V(0, -1, 0)
    -- 哪一个发射口：离来袭弹最近的那个（车模记在炮塔系里：VehModels 的 apsMuz）
    local li, lcf = nil, nil
    if M and tF and M.apsMuz then
      local bd = math.huge
      for j, m in pairs(M.apsMuz) do
        local w = tF * m
        local dd = (w.Position - p).Magnitude
        if dd < bd then bd, li, lcf = dd, j, w end
      end
    end
    local lp = lcf and lcf.Position or ((v and v.root and (v.root.CFrame.Position + V(0, 3, 0))) or (p - tv * 10))
    -- Trophy：发射器先转过去（0.1 秒）再打；打完停一秒，再用一秒慢慢转回去（View 按 v.apsYaw 摆）
    local wait0 = 0
    if sys == "trophy" and M and M.apsPiv and li and M.apsPiv[li] and tF then
      local piv = tF * M.apsPiv[li]
      local lpos = piv:PointToObjectSpace(p)
      local want = math.clamp(math.atan2(lpos.X, lpos.Z), -math.rad(100), math.rad(100))
      v.apsYaw = v.apsYaw or {}
      local y0 = v.apsYaw[li] or 0
      local t0 = os.clock()
      v.apsAnimT = t0 + 2.3
      local conn
      conn = RunService.RenderStepped:Connect(function()
        local t = os.clock() - t0
        local y
        if t < 0.1 then y = y0 + (want - y0) * (t / 0.1)
        elseif t < 1.1 then y = want
        elseif t < 2.1 then
          local u = (t - 1.1) / 1.0
          y = want * (1 - u * u * (3 - 2 * u))
        else y = 0 end
        if v.apsYaw then v.apsYaw[li] = y end
        if t >= 2.1 or v.M ~= M then
          if v.apsYaw then v.apsYaw[li] = 0 end
          conn:Disconnect()
        end
      end)
      wait0 = 0.1
      lp = (piv * CFrame.Angles(0, want, 0) * CF(0, 0.05, 1.35)).Position
    end
    G.apsFxCount = (G.apsFxCount or 0) + 1   -- 测试用
    G.apsFxLast = { li = li, sys = sys, lp = lp, p = p }
    task.delay(wait0, function()
      local dir = p - lp
      local dist = dir.Magnitude
      dir = dist > 1e-3 and dir.Unit or V(0, 1, 0)
      -- 发射口一闪、一团白烟（慢慢散）
      if G.flash then G.flash(lp, RGB(255, 214, 150), 22, 5, 0.18) end
      emit("apsFlash", CF(lp), 1)
      emit("apsPuff", CFrame.lookAt(lp, lp + dir), 6)
      if G.sfx then G.sfx(SND.apsPop, lp, { must = true }) end
      local hitAt = p
      if sys == "trophy" then   -- 一锥白热的爆炸成形弹丸射向来袭弹
        emit("apsFrag", CFrame.lookAt(lp, p), 14)
      else   -- 拦截弹拖一道白烟飞过去（竞技场-M 往上抛到来袭弹上方）
        hitAt = (sys == "arenam") and (p + V(0, 3.5, 0)) or p
        local n = math.clamp(math.floor((hitAt - lp).Magnitude / 2.5), 3, 10)
        for i = 1, n do
          local q = lp:Lerp(hitAt, i / n)
          task.delay(0.012 * i, function() emit("apsTrail", CF(q), 1) end)
        end
      end
      task.delay((sys == "trophy") and 0.04 or 0.13, function()
        -- 空中炸开：一团火、往外（竞技场往下）的火星、来袭弹的碎片顺着原来的方向掉、一团黑烟留几秒
        if G.flash then G.flash(hitAt, RGB(255, 160, 80), 34, 7, 0.35) end
        emit("apsFlash", CF(hitAt), 1)
        emit("apsBurst", CF(hitAt), 8)
        emit("apsSoot", CF(hitAt), 5)
        local fd = (sys == "arenam") and V(0, -1, 0) or dir
        emit("apsSpark", CFrame.lookAt(hitAt, hitAt + fd), 18)
        debris(hitAt, tv, 6, RGB(80, 80, 76), 0.35)
        if G.sfx then G.sfx(SND.apsBoom, hitAt, { must = true }) end
        if G.shake and nearMe(hitAt, 70) then G.shake((G.drive and G.drive.id == e.id) and 0.3 or 0.12) end
      end)
    end)
  end

  -- 栅栏装甲卡住火箭弹（Kit.lua）：引信被栅条压坏、弹头没炸——一串火星、弹体碎片掉在地上、一点灰
  G.fxExtra.slat = function(e)
    local p = e.p
    if typeof(p) ~= "Vector3" then return end
    local n = (typeof(e.n) == "Vector3" and e.n.Magnitude > 0.1) and e.n.Unit or V(0, 1, 0)
    sparks(p, n, 16, 14, RGB(255, 200, 120))
    debris(p, n + V(0, 0.6, 0), 4, RGB(62, 66, 54), 0.25)
    smokeAt(p, n, RGB(150, 146, 136), 1.4, 1.4, 5)
    if G.playSound then G.playSound("ric", p, 1.1) end
  end
  -- 扫雷犁把雷翻到一边（Kit.lua）：一团土、一颗雷滚出去
  G.fxExtra.plowMine = function(e)
    local p = e.p
    if typeof(p) ~= "Vector3" then return end
    smokeAt(p + V(0, 0.5, 0), V(0, 1, 0), RGB(150, 128, 96), 2.2, 1.8, 10)
    local mine = part(CYL, V(0.35, 1.2, 1.2), CF(p + V(0, 0.4, 0)) * CFrame.Angles(0, 0, math.pi / 2), RGB(70, 76, 58), Enum.Material.Metal, 0)
    local side = (math.random() < 0.5) and -1 or 1
    tween(mine, 0.6, { CFrame = CF(p + V(side * 4, 0.3, 0)) * CFrame.Angles(math.rad(80), 0, math.pi / 2) })
    Debris:AddItem(mine, 6)
  end
  -- 激光压制（JD-3）：车上的干扰头一闪红光
  G.fxExtra.dazzle = function(e)
    local v = e.id and G.viewById and G.viewById(e.id)
    local cf = v and (v.tF or v.hullF)
    local p = cf and cf.Position
    if p and G.flash then G.flash(p + V(0, 2.5, 0), RGB(255, 60, 40), 26, 4, 0.25) end
  end
end

return ArmorFx
