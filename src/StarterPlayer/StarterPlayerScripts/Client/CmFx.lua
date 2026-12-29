--!native
--!optimize 2
-- Roblox全面大战场（客户端）——诱饵弹、箔条、弹射座椅、烟幕弹、垂直发射（12-27 第一百零四包，用户「全面把这个游戏的特效和音效做到极致」）
--   原来这几样在 Fx.lua 里，用实心的发光圆球、补间做的；现在全换成柔边贴图 + 真的弹道，Fx.lua 的 onFx 转过来：
--   · 热诱弹：往两侧下方弹出去，带着飞机的速度，被空气一下子拖慢、坠着往下掉（二次方阻力 + 重力）；芯是一团白热的柔光、一闪一闪，
--     往下滴火星；一路一条细白烟（MslSmoke 的烟绳，连着的，原来一颗颗烟团飞快了就断）；落到地上接着烧完。几公里外照样是一个亮点
--   · 箔条：几十片闪着银光的碎屑散开、打着转飘，外面淡淡一团——原来是一个越吹越大的银色椭球
--   · 弹射：座舱盖翻着飞走，座椅带着火和一道烟冲上去
--   · 烟幕弹：罐子带着白烟划一道弧，到了炸开——一下白光、一把往下洒的燃烧碎屑、四射的烟道，再胀成一堵有明有暗、边上翻卷的烟墙
--     （多大、挡多久照服务器给的，不改）
--   · 垂直发射：井口往上冲的火和白烟
--   闲着的诱饵弹留着重复用；每帧只算在飞的，一次 BulkMoveTo
local CmFx = {}

function CmFx.init(G)
  local VL = G.vfx
  if not VL then return end
  local Map = G.Map
  local MS = G.mslSmoke
  local Debris = game:GetService("Debris")
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local TX, ns, cs, upCF, lookCF = VL.TX, VL.ns, VL.cs, VL.upCF, VL.lookCF
  local NID = Enum.NormalId
  local UP = V(0, 1, 0)
  local GRAV = 27.5   -- 格 / 秒²
  local HIDE = CF(0, -2000, 0)
  local rnd = math.random
  local FXF = VL.folder.Parent
  CmFx.stat = { flare = 0, chaff = 0, eject = 0, can = 0, cloud = 0, made = 0 }   -- 测试看
  G.cmFxStat = CmFx.stat
  local stat = CmFx.stat

  local function em(parent, o)
    local pe = Instance.new("ParticleEmitter")
    VL.apply(pe, o)
    pe.Parent = parent
    return pe
  end
  local function solid(size, cf, color, material)
    local p = Instance.new("Part")
    p.Size, p.CFrame, p.Color, p.Material = size, cf, color, material or Enum.Material.Metal
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Parent = FXF
    return p
  end

  ---------------------------------------------------------------- 热诱弹
  local FLARE_MAX = 72
  local fly = {}       -- 在飞的
  local spare = {}     -- 收回来等着用的
  local made = 0
  local DRAG = 0.0026  -- 二次方阻力：终端速度约一百格 / 秒（三十多米）
  local function newFlare()
    local h = VL.holder("Flare")
    local core = em(h, { tex = TX.GLOW, rate = 30, life = { 0.07, 0.12 }, spd = { 0, 0 }, size = VL.nsE(0, 4.6, 1.4, 1, 3.4, 1.0), tr = ns(0, 0, 1, 0.35),
      col = cs(RGB(255, 250, 236)), le = 1, li = 0, bright = 8, z = 0.6 })
    local halo = em(h, { tex = TX.GLOW, rate = 26, life = { 0.08, 0.15 }, spd = { 0, 0 }, size = VL.nsE(0, 13, 4, 1, 9, 3), tr = ns(0, 0.45, 1, 0.8),
      col = cs(RGB(255, 214, 150)), le = 1, li = 0, bright = 4, z = 0.3 })
    pcall(function() core.LockedToPart, halo.LockedToPart = true, true end)
    local drip = em(h, { tex = TX.GLOW, rate = 16, life = { 0.35, 0.8 }, spd = { 4, 15 }, spread = 180, acc = V(0, -26, 0), drag = 1, size = ns(0, 0.42, 1, 0.1),
      tr = ns(0, 0, 0.7, 0.2, 1, 1), col = cs(RGB(255, 236, 190), RGB(255, 150, 70)), le = 1, li = 0, bright = 4, vp = true, sq = ns(0, 1.6, 1, 0.6) })
    local pl = Instance.new("PointLight")
    pl.Color, pl.Range, pl.Brightness, pl.Shadows, pl.Enabled = RGB(255, 222, 160), 46, 0, false, false
    pl.Parent = h
    local bb = Instance.new("BillboardGui")   -- 远处：几个像素的亮点（粒子一千格外就画不出来了）
    bb.Size = UDim2.fromOffset(16, 16)
    bb.LightInfluence = 0
    bb.MaxDistance = 15000
    pcall(function() bb.Brightness = 3 end)
    local img = Instance.new("ImageLabel")
    img.BackgroundTransparency = 1
    img.Size = UDim2.fromScale(1, 1)
    img.Image = TX.GLOW
    img.ImageColor3 = RGB(255, 242, 214)
    img.Parent = bb
    bb.Adornee = h
    bb.Parent = h
    made += 1
    stat.made = made
    return { h = h, pes = { core, halo, drip }, r0 = { 30, 26, 16 }, pl = pl, bb = bb, rope = nil }
  end
  local function lit(f, on)
    for i, pe in ipairs(f.pes) do pe.Rate = on and f.r0[i] or 0 end
    f.bb.Enabled = on
    if not on then f.pl.Enabled, f.pl.Brightness = false, 0 end
  end
  local function flares(e)   -- 一组几发（按住 X 连续放：服务器每 0.25 秒一组 2 发）
    local v0 = (typeof(e.v) == "Vector3") and e.v or V()
    local view = e.id and G.viewById and G.viewById(e.id)
    local fwd = (v0.Magnitude > 1) and v0.Unit or V(0, 0, -1)
    local rt = fwd:Cross(UP)
    rt = (rt.Magnitude > 0.05) and rt.Unit or V(1, 0, 0)
    local dn = -UP
    if view and view.cf then rt, dn = view.cf.RightVector, -view.cf.UpVector end   -- 跟着机身的滚转：从机腹两侧弹出去
    local t = os.clock()
    for i = 1, (e.n or 4) do
      local f = table.remove(spare)
      if not f then
        if made < FLARE_MAX then f = newFlare()
        else   -- 满了：最早放的那颗先收
          f = table.remove(fly, 1)
          if f and f.rope and MS then MS.ropeEnd(f.rope) f.rope = nil end
        end
      end
      if not f then break end
      local side = (i % 2 == 0) and 1 or -1
      local dir = (rt * side * (0.55 + rnd() * 0.5) + dn * (0.7 + rnd() * 0.35) - fwd * (rnd() * 0.4)).Unit
      f.p, f.v = e.p, v0 + dir * (58 + rnd() * 24)
      f.t0, f.burn, f.dead, f.gt = t, 3.4 + rnd() * 0.9, false, 0
      f.ground, f.gy = nil, nil
      f.h.CFrame = CF(e.p)
      if MS and MS.rope then
        f.rope = MS.rope("flare", 0.6, 1)
        f.rope.h.CFrame = CF(e.p)
        MS.ropeOn(f.rope, true)
      end
      lit(f, true)
      f.light = i <= 2   -- 夜里热诱弹把飞机照亮
      if f.light then f.pl.Enabled = true end
      fly[#fly + 1] = f
      stat.flare += 1
    end
  end

  -- 箔条：一把闪银光的碎屑 + 淡淡一团
  VL.def("chaffGlit", function()
    return { tex = TX.GLOW, life = { 2.4, 4.6 }, spd = { 7, 36 }, spread = 180, drag = 2.4, acc = V(0, -3.5, 0), wind = true, rot = 200, site = false,
      size = VL.nsE(0, 0.5, 0.2, 1, 0.36, 0.14),
      tr = ns(0, 0.05, 0.1, 0.8, 0.18, 0.1, 0.3, 0.88, 0.38, 0.12, 0.5, 0.9, 0.6, 0.25, 0.72, 0.94, 0.82, 0.45, 1, 1),   -- 打着转：一闪一闪
      col = cs(RGB(236, 242, 250)), le = 0.7, li = 0.4, bright = 2.4, prio = 2 }
  end, true)
  VL.def("chaffHaze", function()
    return { tex = TX.SMOKE, life = { 2.2, 3.8 }, spd = { 3, 10 }, spread = 180, drag = 2, acc = V(0, -1.5, 0), wind = true, rot = 14, site = false,
      size = VL.nsE(0, 4, 1, 0.35, 13, 3, 1, 22, 5), tr = ns(0, 0.72, 0.4, 0.86, 1, 1), col = cs(RGB(214, 220, 228)), li = 0.8, prio = 2 }
  end, true)
  local function chaff(e)
    local v0 = (typeof(e.v) == "Vector3") and e.v or V()
    local pk = VL.perfK()
    for k = 1, 2 do
      local q = e.p - v0 * (0.05 + 0.07 * k) + V((rnd() - 0.5) * 7, -2 - rnd() * 4, (rnd() - 0.5) * 7)
      VL.emit("chaffGlit", 1, CF(q), 26 * pk)
      VL.emit("chaffHaze", 1, CF(q), 2)
      stat.chaff += 1
    end
  end
  function G.cmFlares(e)
    if typeof(e.p) ~= "Vector3" then return end
    flares(e)
    chaff(e)
  end

  ---------------------------------------------------------------- 弹射座椅
  local seats = {}
  function G.cmEject(e)
    if typeof(e.p) ~= "Vector3" then return end
    stat.eject += 1
    local view = e.id and G.viewById and G.viewById(e.id)
    local v0 = (typeof(e.v) == "Vector3") and e.v or V()
    local cf = view and view.cf or CF(e.p)
    local up, back = cf.UpVector, -cf.LookVector
    -- 座舱盖：抛盖的火药把它顶起来，迎面的风一下子掀到后面去
    local cap = solid(V(2.6, 0.5, 6), cf.Rotation + e.p, RGB(40, 56, 66), Enum.Material.Glass)
    cap.Transparency = 0.35
    seats[#seats + 1] = { h = cap, p = e.p, v = v0 + up * 38 + back * 16, drag = 0.006, t0 = os.clock(), life = 3.2, ax = V(1, 0.3, 0.2).Unit, w = 9, rot = cf.Rotation }
    VL.emit("mzSmk", 2.2, upCF(e.p, up), 4)
    VL.flash(e.p + up * 2, RGB(255, 206, 140), 26, 4, 0.12)
    -- 座椅：四分之一秒后点火，火箭烧半秒
    task.delay(0.22, function()
      local p0 = e.p + v0 * 0.22
      local seat = solid(V(1.3, 3.4, 1.5), cf.Rotation + p0, RGB(46, 48, 46))
      local a = Instance.new("Attachment")
      a.CFrame = CF(0, -1.9, 0)
      a.Parent = seat
      local fire = em(a, { tex = TX.FIRE, rate = 90, life = { 0.08, 0.16 }, spd = { 26, 44 }, dir = NID.Bottom, spread = 7, size = ns(0, 1.5, 0.4, 2.1, 1, 0.5),
        tr = ns(0, 0.05, 0.6, 0.4, 1, 1), col = cs(RGB(255, 236, 190), RGB(255, 140, 50)), le = 1, li = 0, bright = 4 })
      local glow = em(a, { tex = TX.GLOW, rate = 40, life = { 0.05, 0.09 }, spd = { 0, 0 }, size = ns(0, 6, 1, 4), tr = ns(0, 0.2, 1, 0.7), col = cs(RGB(255, 210, 140)),
        le = 1, li = 0, bright = 5 })
      local pl = Instance.new("PointLight")
      pl.Color, pl.Range, pl.Brightness, pl.Shadows = RGB(255, 190, 110), 40, 6, false
      pl.Parent = a
      local rope = MS and MS.rope and MS.rope("rkt", 0.6, 1) or nil
      if rope then
        rope.h.CFrame = CF(p0)
        MS.ropeOn(rope, true)
      end
      seats[#seats + 1] = { h = seat, p = p0, v = v0 * 0.96 + up * 30, up = up, thrust = 150, burn = 0.5, drag = 0.0018, t0 = os.clock(), life = 4.5, ax = V(0.4, 0.2, 1).Unit, w = 1.6,
        rot = cf.Rotation, fire = fire, glow = glow, pl = pl, rope = rope }
    end)
  end

  ---------------------------------------------------------------- 烟幕弹
  local cans = {}
  VL.def("smkMouth", function()   -- 发射筒口：一小团白烟
    return { tex = TX.SMOKE, life = { 0.7, 1.5 }, spd = { 6, 16 }, dir = NID.Front, spread = 16, drag = 2.6, acc = V(0, 1.4, 0), wind = true, rot = 40,
      size = ns(0, 0.6, 0.3, 2, 1, 4), tr = ns(0, 0.2, 0.4, 0.55, 1, 1), col = cs(RGB(236, 236, 232)), prio = 2 }
  end, true)
  VL.def("smkFrag", function()   -- 炸开时洒下来的燃烧碎屑（黄磷 / 赤磷那样一把一把往下掉，拖着细烟）
    return { tex = TX.GLOW, life = { 0.7, 1.5 }, spd = { 20, 46 }, spread = 78, drag = 1.1, acc = V(0, -34, 0), size = ns(0, 0.62, 0.7, 0.4, 1, 0.12),
      tr = ns(0, 0, 0.75, 0.15, 1, 1), col = cs(RGB(255, 250, 232), RGB(255, 196, 120)), le = 1, li = 0, bright = 5, vp = true, sq = ns(0, 2.2, 1, 1), prio = 3 }
  end, true)
  VL.def("smkJet", function(s)   -- 四射的烟道
    return { tex = TX.SMOKE, life = { 1.0, 2.0 }, spd = { 15 * s, 34 * s }, spread = 82, drag = 2.6, acc = V(0, -3, 0), vp = true, sq = ns(0, 1.3, 1, 0.2),
      size = ns(0, 1.6 * s, 0.3, 4.6 * s, 1, 9 * s), tr = ns(0, 0.08, 0.5, 0.35, 1, 1), col = cs(RGB(244, 245, 244)), prio = 2 }
  end)
  function G.cmSmokeLaunch(e)
    local t = os.clock()
    local T0 = 0.9   -- 服务器 0.9 秒后在落点放烟（Armor.lua）
    for _, it in ipairs(e.list or {}) do
      local a, b = it.a, it.b
      if typeof(a) == "Vector3" and typeof(b) == "Vector3" then
        local v = (b - a) / T0 + V(0, 0.5 * GRAV * T0, 0)
        local h = solid(V(0.9, 0.42, 0.42), CF(a), RGB(74, 82, 66))
        h.Shape = Enum.PartType.Cylinder
        local rope = MS and MS.rope and MS.rope("can", 0.6, 1) or nil
        if rope then
          rope.h.CFrame = CF(a)
          MS.ropeOn(rope, true)
        end
        cans[#cans + 1] = { h = h, p = a, v = v, t0 = t, T = T0, rope = rope }
        VL.emit("smkMouth", 1, lookCF(a, v.Unit), 4)
        VL.flash(a + v.Unit, RGB(255, 214, 150), 12, 3, 0.07)
        stat.can += 1
      end
    end
  end
  -- 一团烟（r 半径、life 留多久照服务器给的；挡视线的判定在 Fx.lua / 服务器，不看这里画成什么样）
  function G.cmCloud(e)
    local r, life = e.r or 20, e.life or 30
    stat.cloud += 1
    local p = e.p
    local tl = VL.lod(p)
    if tl <= 2 then   -- 炸开那一下
      VL.flash(p + V(0, 3, 0), RGB(255, 246, 224), 40, 5, 0.12)
      VL.emit("smkFrag", 1, upCF(p + V(0, r * 0.3, 0), UP), (tl == 1) and 26 or 10)
      VL.emit("smkJet", r / 20, upCF(p + V(0, r * 0.2, 0), UP), (tl == 1) and 16 or 7)
    end
    -- 12-28 第一百一十三包：烟墙用流体模拟渲的连续帧（SimFx.lua smoke）；镜头钻进烟里那张广告牌淡掉，换成下面的粒子
    local sim = G.simFx and G.simFx.smoke and G.simFx.smoke(p, r, life)
    local h = VL.holder("SmokeCloud", V(r * 1.1, r * 0.5, r * 1.1))
    h.CFrame = CF(p + V(0, r * 0.22, 0))
    -- 亮的一层（顶上、被太阳照着的）、暗的一层（底下、背光的）：叠出一团团的明暗，不是一整块白
    local A = em(h, { tex = TX.SMOKE, life = { 6, 9.5 }, spd = { 1, 3.6 }, spread = 180, drag = 1.1, acc = V(0, 0.5, 0), rot = 7, wup = true,
      size = VL.nsE(0, r * 0.34, r * 0.08, 0.25, r * 0.66, r * 0.16, 1, r * 0.98, r * 0.22), tr = ns(0, 0.5, 0.05, 0.06, 0.65, 0.28, 1, 1), col = cs(RGB(236, 238, 236), RGB(222, 225, 224)), li = 0.85 })
    local B = em(h, { tex = TX.SMOKE, life = { 6, 9 }, spd = { 0.8, 2.6 }, spread = 180, drag = 1.2, acc = V(0, -0.15, 0), rot = 7, wup = true,
      size = VL.nsE(0, r * 0.4, r * 0.1, 0.25, r * 0.72, r * 0.16, 1, r * 1.05, r * 0.22), tr = ns(0, 0.5, 0.05, 0.1, 0.65, 0.32, 1, 1), col = cs(RGB(192, 197, 196), RGB(178, 183, 183)), li = 0.95, z = -1.5 })
    local t1 = os.clock() + math.max(1, life - 8)
    if sim then
      A.Rate, B.Rate = 0, 0
      task.spawn(function()
        local near = false
        while h.Parent and os.clock() < t1 do
          local on = (workspace.CurrentCamera.CFrame.Position - p).Magnitude < r * 1.75
          if on ~= near then
            near = on
            A.Rate, B.Rate = on and 9 or 0, on and 5.5 or 0
            if on then
              A:Emit(12)
              B:Emit(8)
            end
          end
          task.wait(0.2)
        end
        if h.Parent then A.Rate, B.Rate = 0, 0 end
      end)
    else
      A:Emit(24)
      B:Emit(16)
      A.Rate, B.Rate = 9, 5.5
      task.delay(math.max(1, life - 8), function()
        if A.Parent then A.Rate, B.Rate = 0, 0 end
      end)
    end
    Debris:AddItem(h, life + 11)
  end

  ---------------------------------------------------------------- 垂直发射：井口的火和往上冲的烟
  VL.def("vlsFire", function(s)
    return { tex = TX.FIRE, life = { 0.18, 0.42 }, spd = { 18 * s, 46 * s }, spread = 13, drag = 1.6, acc = V(0, 8, 0), rot = 60,
      size = ns(0, 3 * s, 0.35, 7 * s, 1, 3 * s), tr = ns(0, 0.05, 0.55, 0.3, 1, 1), col = cs(RGB(255, 244, 214), RGB(255, 150, 60)), le = 1, li = 0, bright = 4, prio = 1 }
  end)
  function G.cmVls(p, s)
    local q = upCF(p + V(0, 0.5, 0), UP)
    VL.emit("mFlash", s * 0.8, CF(p + V(0, 2 * s, 0)), 1)
    VL.emit("vlsFire", s, q, 16)
    VL.emit("smkJet", s * 0.9, q, 8)
    VL.emit("vlsCloud", s, CF(p + V(0, 2 * s, 0)), 9)
  end

  VL.def("cmHeal", function()
    return { tex = TX.GLOW, life = { 0.7, 1.3 }, spd = { 2, 7 }, spread = 50, drag = 1, acc = V(0, 3, 0), size = ns(0, 0.5, 1, 0.15), tr = ns(0, 0.2, 0.6, 0.45, 1, 1),
      col = cs(RGB(150, 255, 170)), le = 0.8, li = 0, bright = 2 }
  end, true)

  ---------------------------------------------------------------- 每帧
  local mvP, mvC = {}, {}
  G.frameConn("cmfx", function(dt)
    local nF, nS, nC = #fly, #seats, #cans
    if nF + nS + nC == 0 then return end
    local t = os.clock()
    local n = 0
    local function put(p, cf)
      n += 1
      mvP[n], mvC[n] = p, cf
    end
    for i = nF, 1, -1 do
      local f = fly[i]
      local a = t - f.t0
      if a > f.burn + 0.6 then
        f.h.CFrame = HIDE
        table.remove(fly, i)
        spare[#spare + 1] = f
      else
        if a >= f.burn and not f.dead then   -- 烧完：亮球灭，已经拖出去的烟留着慢慢散
          f.dead = true
          lit(f, false)
          if f.rope and MS then MS.ropeEnd(f.rope) f.rope = nil end
        end
        if not f.dead then
          if not f.ground then
            local sp = f.v.Magnitude
            f.v = f.v - f.v * math.min(0.8, DRAG * sp * dt) - V(0, GRAV * dt, 0)
            f.p = f.p + f.v * dt
            f.gt -= dt
            if f.gt <= 0 then
              f.gt = 0.1
              f.gy = Map.height(f.p.X, f.p.Z)
            end
            if f.gy and f.p.Y < f.gy + 0.4 then
              f.p = V(f.p.X, f.gy + 0.4, f.p.Z)
              f.ground = true
              if f.rope and MS then MS.ropeEnd(f.rope) f.rope = nil end
            end
          end
          put(f.h, CF(f.p))
          if f.rope then put(f.rope.h, CF(f.p)) end
          if f.light then f.pl.Brightness = 6 * (1 - a / f.burn) * (0.8 + rnd() * 0.4) end
        end
      end
    end
    for i = nS, 1, -1 do
      local s = seats[i]
      local a = t - s.t0
      if a > s.life then
        s.h:Destroy()
        table.remove(seats, i)
        if s.rope and MS then MS.ropeEnd(s.rope) end
      else
        local sp = s.v.Magnitude
        s.v = s.v - s.v * math.min(0.8, s.drag * sp * dt) - V(0, GRAV * dt, 0)
        if s.burn then
          if a < s.burn then s.v += s.up * (s.thrust * dt)
          elseif s.fire then
            s.fire.Rate, s.glow.Rate, s.pl.Enabled = 0, 0, false
            s.fire = nil
            if s.rope and MS then MS.ropeEnd(s.rope) s.rope = nil end
            s.w = 5
          end
        end
        s.p += s.v * dt
        s.rot = CFrame.fromAxisAngle(s.ax, s.w * dt) * s.rot
        put(s.h, s.rot + s.p)
        if s.rope then put(s.rope.h, CF(s.p - s.rot.UpVector * 2)) end
        if a > s.life - 0.8 then s.h.Transparency = math.max(s.h.Transparency, 1 - (s.life - a) / 0.8) end
      end
    end
    for i = nC, 1, -1 do
      local c = cans[i]
      c.v -= V(0, GRAV * dt, 0)
      c.p += c.v * dt
      if t - c.t0 >= c.T then
        c.h:Destroy()
        if c.rope and MS then MS.ropeEnd(c.rope) end
        table.remove(cans, i)
      else
        put(c.h, CFrame.lookAt(c.p, c.p + c.v) * CFrame.Angles(0, math.pi / 2, 0))
        if c.rope then put(c.rope.h, CF(c.p)) end
      end
    end
    for j = #mvP, n + 1, -1 do mvP[j], mvC[j] = nil, nil end
    if n > 0 then
      local ok = pcall(function() workspace:BulkMoveTo(mvP, mvC, Enum.BulkMoveMode.FireCFrameChanged) end)
      if not ok then for j = 1, n do mvP[j].CFrame = mvC[j] end end
    end
  end)
end

return CmFx
