--!native
--!optimize 2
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
  local RunService = game:GetService("RunService")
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

  local function mixOr(name) return (G.mixHas and G.mixHas(name) and G.realSound and G.realSound("tubeThump") and G.realSound("boomS")) and name or SND[name] end   -- 真录音叠的（SfxMix.lua）；没载上用上面的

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

  -- 爆反炸开（服务器 Era.lua detonate）：11-29 用户「爆反爆炸效果必须能看得出来」——原来几个霓虹小球零点三秒就没了，离远一点看不出哪块炸了。
  --   照真车挨打的录像：一下很亮的白闪（夜里照亮车身和地面）、一团顺着块朝外喷的火（白热 → 橙 → 暗红，半秒多才暗下去）、
  --   一锥往外飞的火星、盖板（块那么大的钢板）翻着飞出去落地、几片小钢片、一大团灰黑的硝烟往上翻、顺风散（留六到九秒）、底下一层灰；
  --   「嘭」的脆响叠一声闷响；离得远（开镜看远处）画大一点。都用特效库的软贴图（不用硬边的霓虹块）
  local VLe = G.vfx
  local eraDefs = false
  local function eraRecipes()
    VLe = VLe or G.vfx
    if eraDefs or not VLe then return VLe ~= nil end
    eraDefs = true
    local TX, ns, cs = VLe.TX, VLe.ns, VLe.cs
    local FRONT = Enum.NormalId.Front
    VLe.def("eraFlash", function(S) return { tex = TX.GLOW, life = { 0.07, 0.12 }, spd = { 0, 0 }, size = ns(0, 5 * S, 1, 12 * S), tr = ns(0, 0, 1, 1),
      col = cs(RGB(255, 250, 232), RGB(255, 196, 120)), le = 1, li = 0, bright = 7, z = 3, prio = 1 } end)
    VLe.def("eraFire", function(S) return { tex = TX.CORE, life = { 0.4, 0.8 }, spd = { 9 * S, 24 * S }, spread = 40, dir = FRONT, drag = 5, acc = V(0, 7, 0), rot = 60,
      size = ns(0, 1.8 * S, 0.3, 4.4 * S, 1, 6 * S), tr = ns(0, 0, 0.3, 0.08, 0.65, 0.45, 1, 1),
      col = cs(0, RGB(255, 244, 214), 0.3, RGB(255, 166, 70), 0.7, RGB(160, 64, 28), 1, RGB(60, 40, 30)), le = 0.85, li = 0, bright = 3, z = 2, prio = 1 } end)
    VLe.def("eraSpark", function() return { tex = TX.GLOW, life = { 0.3, 0.85 }, spd = { 40, 115 }, spread = 42, dir = FRONT, drag = 1, acc = V(0, -60, 0),
      size = ns(0, 0.45, 1, 0.1), tr = ns(0, 0, 1, 0.3), col = cs(RGB(255, 236, 180), RGB(255, 150, 60)), le = 1, li = 0, bright = 4, vp = true,
      sq = ns(0, 2.4, 1, 1), prio = 3 } end, true)
    VLe.def("eraSoot", function(S) return { tex = TX.SOOT, life = { 6, 9 }, spd = { 3 * S, 10 * S }, spread = 55, dir = FRONT, drag = 1.6, acc = V(0, 2.6, 0), wind = true,
      rot = 6, wup = true, li = 1, le = 0, size = ns(0, 2.2 * S, 0.3, 6 * S, 1, 10 * S), tr = ns(0, 0.6, 0.05, 0.1, 0.45, 0.28, 0.8, 0.62, 1, 1),
      col = cs(RGB(255, 255, 255)), prio = 2 } end)
    VLe.def("eraHaze", function(S) return { tex = TX.SMOKE, life = { 3, 5 }, spd = { 4 * S, 11 * S }, spread = 75, dir = FRONT, drag = 2, acc = V(0, 1.2, 0), wind = true,
      rot = 10, size = ns(0, 2 * S, 1, 7.5 * S), tr = ns(0, 0.35, 0.6, 0.6, 1, 1), col = cs(RGB(150, 146, 138), RGB(178, 174, 166)), prio = 2 } end)
    return true
  end
  -- 盖板翻着飞出去：按真重力（格 / 秒²）飞一条抛物线、一边翻，落地停一下再淡掉
  local GRAV = 9.81 * 2.8
  local plateN = 0
  local function flyPlate(p, n, u, w, h, color)
    if plateN >= 8 then return end   -- 同时最多 8 块在飞
    plateN += 1
    local s = part(nil, V(math.max(0.4, w * 0.92), math.max(0.3, h * 0.92), 0.12), CFrame.fromMatrix(p, u, n:Cross(u).Unit, n), color, Enum.Material.Metal, 0)
    s.CastShadow = true
    local side = (u * (math.random() - 0.5) * 0.8 + V(0, 0.35 + math.random() * 0.4, 0))
    local vel = (n * (16 + math.random() * 10) + side * 10)
    local spin = V(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5).Unit * (6 + math.random() * 8)
    local t, cf = 0, s.CFrame
    local gy = p.Y - 4
    if G.groundUnder then
      local _, gp = G.groundUnder(p + V(0, 1, 0), 24)
      if typeof(gp) == "Vector3" then gy = gp.Y end
    end
    local conn
    conn = RunService.Heartbeat:Connect(function(dt)
      t += dt
      if not s.Parent or t > 3 then
        conn:Disconnect()
        plateN -= 1
        if s.Parent then s:Destroy() end
        return
      end
      if t < 2 then
        vel += V(0, -GRAV * dt, 0)
        local np = cf.Position + vel * dt
        if np.Y < gy + 0.1 then np = V(np.X, gy + 0.1, np.Z) vel = V(vel.X * 0.3, math.abs(vel.Y) * 0.2, vel.Z * 0.3) spin *= 0.4 end
        cf = CFrame.new(np) * CFrame.fromAxisAngle(spin.Magnitude > 0 and spin.Unit or V(0, 1, 0), spin.Magnitude * dt) * (cf - cf.Position)
        s.CFrame = cf
      else
        s.Transparency = math.clamp((t - 2) / 1, 0, 1)
      end
    end)
  end

  -- 从模型里切出来的那一块本身飞出去（12-04，用户「把那一块建模单独截取 然后做出爆反效果」）：克隆那块砖的网格（M.eraSpawn），
  --   熏黑，从它在车上的位置顺着朝外的方向崩出去——照真重力飞一条抛物线、一边翻，落地蹦一下停住、两秒后淡掉。
  --   返回 true 表示飞的是真的那块（调用方就不再画那片通用的盖板）
  local function flyBrick(v, M, ce, n)
    if plateN >= 8 or not (M.eraSpawn and ce.ek) then return false end
    local frame = (ce.g == "turret") and (v.tF or v.hullF) or v.hullF
    if not frame then return false end
    local items = M.eraSpawn(ce.ek)
    if #items == 0 then return false end
    plateN += 1
    local root0 = frame * ce.off   -- 块的中心（Z 朝外）
    local rel = {}
    for k, it in ipairs(items) do
      local mp = it[1]
      rel[k] = root0:ToObjectSpace(frame * it[3])
      mp.Parent = G.fxFolder or workspace
      mp.CastShadow = true
      -- 熏黑：零件颜色压暗，带贴图的把贴图的色调也压暗
      mp.Color = mp.Color:Lerp(Color3.new(0.04, 0.04, 0.04), 0.6)
      local sa = mp:FindFirstChildOfClass("SurfaceAppearance")
      if sa then pcall(function() sa.Color = Color3.new(0.38, 0.36, 0.34) end) end
      mp.CFrame = frame * it[3]
    end
    local side = Vector3.new(math.random() - 0.5, 0.25 + math.random() * 0.45, math.random() - 0.5)
    local vel = n * (18 + math.random() * 12) + side * 9
    if v.hullF and type(v.speed) == "number" then vel += v.hullF.LookVector * v.speed end   -- 车在跑：带着车速
    local spin = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5).Unit * (5 + math.random() * 9)
    local t, cf = 0, root0
    local gy = root0.Position.Y - 4
    if G.groundUnder then
      local _, gp = G.groundUnder(root0.Position + V(0, 1, 0), 24)
      if typeof(gp) == "Vector3" then gy = gp.Y end
    end
    local lift = math.max(ce.t or 0.2, 0.12) * 0.5 + 0.05
    local conn
    conn = RunService.Heartbeat:Connect(function(dt)
      t += dt
      if t > 4.5 or not items[1][1].Parent then
        conn:Disconnect()
        plateN -= 1
        for _, it in ipairs(items) do if it[1].Parent then it[1]:Destroy() end end
        return
      end
      if t < 3.2 then
        vel += V(0, -GRAV * dt, 0)
        local np = cf.Position + vel * dt
        if np.Y < gy + lift then
          np = V(np.X, gy + lift, np.Z)
          vel = V(vel.X * 0.35, math.abs(vel.Y) * 0.22, vel.Z * 0.35)
          spin *= 0.35
          if vel.Magnitude < 2.5 then vel, spin = V(0, 0, 0), V(0, 0, 0) end
        end
        if spin.Magnitude > 1e-3 then
          cf = CFrame.new(np) * CFrame.fromAxisAngle(spin.Unit, spin.Magnitude * dt) * (cf - cf.Position)
        else
          cf = (cf - cf.Position) + np
        end
        for k, it in ipairs(items) do it[1].CFrame = cf * rel[k] end
      else
        local a = math.clamp((t - 3.2) / 1.3, 0, 1)
        for _, it in ipairs(items) do it[1].Transparency = a end
      end
    end)
    G.eraBrickFx = (G.eraBrickFx or 0) + 1   -- 测试用
    return true
  end

  -- 炮管挨打（服务器 Wt.lua G.wtBarrelHit）：没打烂——一蓬火星、「当」的一声；打烂了（kill）——炮管炸开：一下白闪、一小团火、
  --   一大蓬火星、几片钢片飞出去、一团黑烟、「嘭」一声叠金属的尖响（用户 11-29「打烂炮管要有单独特效」）
  G.fxExtra.barrelHit = function(e)
    if typeof(e.p) ~= "Vector3" then return end
    local p = e.p
    local n = (typeof(e.n) == "Vector3" and e.n.Magnitude > 0.5) and e.n.Unit or V(0, 1, 0)
    local ok = eraRecipes()
    local out = CFrame.lookAt(p, p + n)
    if e.kill then
      if G.flash then G.flash(p + n, RGB(255, 196, 120), 30, 7, 0.25) end
      if ok then
        VLe.emit("eraFlash", 0.7, CF(p + n * 0.3), 1)
        VLe.emit("eraFire", 0.6, out, 6)
        VLe.emit("eraSpark", 1, out, 34)
        VLe.emit("eraSoot", 0.6, CFrame.lookAt(p + n * 0.6, p + n * 2 + V(0, 1, 0)), 4)
      end
      debris(p + n * 0.2, n, 7, RGB(58, 56, 52), 0.3)
      if G.sfx then G.sfx(mixOr("era"), p, { must = true }) end
      if G.sfx then G.sfx("clang", p, { vol = 1.2, rmin = 12, rmax = 400 }) end
      if G.shake and nearMe(p, 40) then G.shake((G.drive and G.drive.id == e.id) and 0.35 or 0.12) end
    else
      if ok then VLe.emit("eraSpark", 1, out, e.big and 22 or 12) end
      if G.flash then G.flash(p + n * 0.5, RGB(255, 214, 160), 14, 3, 0.1) end
      if G.sfx then G.sfx("clang", p, { vol = 1, rmin = 10, rmax = 320 }) end
    end
    G.barrelFxCount = (G.barrelFxCount or 0) + 1   -- 测试用
  end

  G.fxExtra.era = function(e)
    if typeof(e.p) ~= "Vector3" then return end
    local n = (typeof(e.n) == "Vector3" and e.n.Magnitude > 0.5) and e.n.Unit or V(0, 1, 0)
    local u = (typeof(e.u) == "Vector3" and e.u.Magnitude > 0.5) and e.u.Unit or ((math.abs(n.Y) < 0.9) and n:Cross(V(0, 1, 0)).Unit or V(1, 0, 0))
    local p = e.p
    local ok = eraRecipes()
    local tl, dd = 1, 0
    if ok and VLe.lod then tl, dd = VLe.lod(p) end
    local S = 1 + math.clamp((dd - 150) / 450, 0, 1.4)   -- 远了画大一点（开镜看远处也认得出哪块炸了）
    if G.flash then G.flash(p + n * 1.5, RGB(255, 186, 110), 46, 9, 0.35, { day = 1.5 }) end
    if ok then
      local out = CFrame.lookAt(p + n * 0.3, p + n * 2)
      VLe.emit("eraFlash", S, CF(p + n * 0.6), 1)
      VLe.emit("eraFire", S, out, (tl <= 2) and 10 or 5)
      if tl <= 2 then VLe.emit("eraSpark", 1, out, 26) end
      VLe.emit("eraSoot", S, CFrame.lookAt(p + n * 1.2, p + n * 2 + V(0, 1, 0)), (tl <= 2) and 7 or 3)
      if tl <= 2 then VLe.emit("eraHaze", S, out, 4) end
    else   -- 特效库还没好（不会：Fx 先初始化）——老的几样
      fireball(p + n * 0.3, n, 2.4)
      smokeAt(p + n * 0.8, n, RGB(70, 68, 64), 5, 3.2, 14)
    end
    if tl <= 2 then
      -- 这块是从模型里切出来的（车的模型已经建好、导入了切过的网格）：飞出去的就是它本身；不然还是一片盖板那么大的钢板
      local v = e.id and G.viewById and G.viewById(e.id)
      local M = v and v.M
      local ce = M and M.era and tonumber(e.i) and M.era[tonumber(e.i)]
      local real = false
      if ce and ce.ek then
        local okB, r = pcall(flyBrick, v, M, ce, n)
        real = okB and r == true
      end
      if not real then
        local col = RGB(78, 82, 62)   -- 爆反盒的钢板（橄榄绿、蒙着土）
        flyPlate(p + n * 0.25, n, u, tonumber(e.w) or 1.2, tonumber(e.h) or 0.8, col)
      end
      debris(p + n * 0.2, n, 5, RGB(64, 62, 54), 0.4)
    end
    if G.sfx then G.sfx(mixOr("era"), p, { must = true }) end
    if G.shake and nearMe(p, 70) then
      local mine = G.drive and G.drive.id == e.id
      G.shake(mine and 0.5 or 0.22)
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
      if G.sfx then G.sfx(mixOr("apsPop"), lp, { must = true }) end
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
        if G.sfx then G.sfx(mixOr("apsBoom"), hitAt, { must = true }) end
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
  -- 发动机烟幕（服务器 Armor.lua 的 essStep，战雷的 ESS）：排气口一团团浓白烟，慢慢胀大、贴地顺风散开，留二三十秒（车开着就拖成一道烟墙）
  local essDef = false
  G.fxExtra.essPuff = function(e)
    local p = e.p
    if typeof(p) ~= "Vector3" then return end
    if G.smokeAddC then G.smokeAddC(p, 9, 30) end   -- 挡视线（同服务器 ESS：半径 9、30 秒）：远处车辆那一层按它藏（FarSee）
    VLe = VLe or G.vfx
    if not VLe then return end
    if not essDef then
      essDef = true
      local TX, ns, cs = VLe.TX, VLe.ns, VLe.cs
      VLe.def("essSmoke", function() return { tex = TX.SMOKE, life = { 18, 26 }, spd = { 2, 6 }, spread = 60, drag = 1.2, acc = V(0, 0.6, 0), wind = true,
        rot = 6, wup = true, size = ns(0, 3, 0.15, 9, 0.6, 16, 1, 20), tr = ns(0, 0.25, 0.1, 0.1, 0.7, 0.35, 1, 1),
        col = cs(RGB(236, 236, 232), RGB(206, 206, 202)), li = 1, prio = 2 } end, true)
    end
    VLe.emit("essSmoke", 1, CFrame.lookAt(p, p + V(0, 1, 0)), 3)
    G.essFxCount = (G.essFxCount or 0) + 1   -- 测试用
  end
  -- 栅栏被打掉一段（服务器 Kit.lua slatOff，用户 11-29「很多坦克带的栏栅可以被打掉的」）：那一段的钢条（View 已经藏起来了）
  --   七八根带着框散架往下掉、翻着砸在地上、蹦一下停住，一蓬火星、一团灰、「哐啷」一声；几秒后淡掉
  local barN = 0
  G.fxExtra.slatOff = function(e)
    local p = e.p
    if typeof(p) ~= "Vector3" then return end
    local n = (typeof(e.n) == "Vector3" and e.n.Magnitude > 0.1) and e.n.Unit or V(0, 0, 1)
    local u = (typeof(e.u) == "Vector3" and e.u.Magnitude > 0.1) and e.u.Unit or V(1, 0, 0)
    local w, h = tonumber(e.w) or 6, tonumber(e.h) or 3
    sparks(p, n, 14, 12, RGB(255, 206, 130))
    smokeAt(p, n, RGB(140, 136, 128), 2.2, 2, 8)
    if G.sfx then G.sfx("clang", p, { vol = 1.3, rmin = 12, rmax = 380 }) end
    local gy = p.Y - h
    if G.groundUnder then
      local _, gp = G.groundUnder(p, 30)
      if typeof(gp) == "Vector3" then gy = gp.Y end
    end
    local nb = math.clamp(math.floor(w / 0.9), 4, 9)
    for k = 0, nb - 1 do
      if barN >= 40 then break end
      barN += 1
      local x = -w / 2 + w * (k + 0.5) / nb
      local c0 = CFrame.fromMatrix(p + u * x, u, n:Cross(u).Unit, n)
      local s = part(nil, V(0.07, h * (0.55 + math.random() * 0.45), 0.32), c0, RGB(70, 72, 64), Enum.Material.Metal, 0)
      local vel = n * (3 + math.random() * 6) + V((math.random() - 0.5) * 4, 2 + math.random() * 4, (math.random() - 0.5) * 4)
      local spin = V(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5).Unit * (2 + math.random() * 5)
      local t, cf, rest = 0, c0, false
      local conn
      conn = RunService.Heartbeat:Connect(function(dt)
        t += dt
        if not s.Parent or t > 6 then
          conn:Disconnect()
          barN -= 1
          if s.Parent then s:Destroy() end
          return
        end
        if t > 4.5 then s.Transparency = (t - 4.5) / 1.5 end
        if rest then return end
        vel += V(0, -GRAV * dt, 0)
        local np = cf.Position + vel * dt
        if np.Y < gy + 0.05 then
          np = V(np.X, gy + 0.05, np.Z)
          if math.abs(vel.Y) < 4 then rest = true end
          vel = V(vel.X * 0.35, math.abs(vel.Y) * 0.25, vel.Z * 0.35)
          spin *= 0.3
        end
        cf = CFrame.new(np) * CFrame.fromAxisAngle(spin.Magnitude > 0 and spin.Unit or V(0, 1, 0), spin.Magnitude * dt) * (cf - cf.Position)
        if rest then cf = CFrame.new(np) * CFrame.Angles(0, math.random() * 6, math.pi / 2) end
        s.CFrame = cf
      end)
    end
    G.slatFxCount = (G.slatFxCount or 0) + 1   -- 测试用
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
