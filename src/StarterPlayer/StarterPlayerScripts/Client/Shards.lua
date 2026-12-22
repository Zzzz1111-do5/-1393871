--!optimize 2
-- 全面大战场（客户端）——带火的碎块（用户 12-03「……以及拖着火光和火花四处炸射出去的一堆零件 要能在光电吊舱清晰看清」）
--   爆炸、打爆的车、炮弹打在钢甲上：一块块烧着的零件往四面八方炸出去——抛物线飞、落地迸一把火星弹一下、停住接着烧几秒，凉了留一会儿再收。
--   每块自己算位置（重力、一点空气阻力、落地按地形高度弹；不走 Roblox 的物理：便宜、多远都能算，远处那一层 FarBoom.lua 照着同一批画）。
--   近处（看上去 1100 格以内）每块是一个真零件（钢板、钢条、负重轮几种样子，烧着的时候发暗红），身上：
--     · 火光：一道很短的亮带（Trail，0.09～0.12 秒：飞得快时七八格长、往后收成尖，慢下来就短）——是光带、不是一团团留在原地的火
--       （12-01 用户「爆炸弹出来的零件的尾焰很出戏」：那一版是火的颗粒留在原地、拖成一条又粗又长的火尾巴，像流星；这一版火苗跟着
--       碎块走（VelocityInheritance 0.85，只往后舔一两格），亮带又细又短）
--     · 火花：一路往后掉的火星（每秒十几颗，带着碎块三成五的速度甩出去、各自往下落，顺着飞的方向拉成短线）
--     · 一半的碎块再拖一道细的黑烟带（同 WreckFx 钢板碎块的烟带）
--   落地：迸一小把火星、一小团土；停住以后小火苗 + 一缕烟烧到烧完
--   远处（FarBoom 接手的那些爆炸）：不建零件，只算位置；FarBoom 按 p / v / hot 画亮点 + 拖的亮线
--   上限：同时最多 MAX 块在算（满了先收凉了、停住最久的），近处的零件最多 RIGS 套（池子，轮着用）；
--     火星、火苗常喷的发射器按 VfxLib.rateK 记进全局粒子预算（粒子太多时自动少喷）
--   G.shards.burst(p, o)：见下面；测试 tools/mock/blastfx.lua
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")

local Shards = {}

function Shards.init(G)
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local clamp, max, min, floor = math.clamp, math.max, math.min, math.floor
  local Map = require(RS:WaitForChild("Map"))
  local VL = G.vfx
  if not VL then error("Shards 要先有 Fx（VfxLib）") end
  local TX = VL.TX
  local seq, cs = VL.ns, VL.cs
  local upCF = VL.upCF
  local xr = VL.rand
  local UP = V(0, 1, 0)
  local HIDE = CF(0, -2000, 0)
  local FXF = G.fxFolder or workspace

  local S = {}
  G.shards = S
  S.MAX = 44        -- 同时最多几块在算
  S.RIGS = 26       -- 近处的真零件最多几套
  S.GRAV = 45       -- 重力（格 / 秒²）：同 WreckFx 钢板碎块抵掉一部分以后的 45——飞得起二三十格高、几十格远
  S.KD = 0.0016     -- 空气阻力（按速度平方）：100 格 / 秒时减速 16 格 / 秒²
  S.stat = { bursts = 0, bits = 0, rigs = 0, made = 0, bounce = 0, rest = 0, far = 0, capKill = 0, noRig = 0 }
  local list = {}
  local DARK, RED = RGB(46, 43, 40), RGB(186, 82, 30)
  local freeFarRig, takeFarRig, dressFar   -- 远处那一套（下面定义）

  VL.def("sbSpark", function()   -- 碎块落地迸的火星
    return { tex = TX.GLOW, life = { 0.3, 0.75 }, spd = { 12, 36 }, spread = 70, drag = 0.6, acc = V(0, -40, 0),
      size = seq(0, 0.34, 1, 0.08), tr = seq(0, 0, 1, 0.3), col = cs(RGB(255, 232, 170), RGB(255, 140, 56)), le = 1, li = 0, bright = 3.5,
      vp = true, sq = seq(0, 2, 1, 0.8), prio = 3 }
  end, true)
  VL.def("sbDust", function(_, v)   -- 碎块落地扬的一小团土（按脚下的地上色）
    local P = (G.groundPal and G.groundPal(v)) or { dust = RGB(140, 124, 98), dust2 = RGB(170, 160, 142), life = 1 }
    return { tex = TX.SMOKE, life = { 0.7, 1.4 }, spd = { 3, 9 }, spread = 70, drag = 2.5, acc = V(0, -3, 0), wind = true, rot = 25,
      size = seq(0, 0.8, 1, 3.4), tr = seq(0, 0.35, 1, 1), col = cs(P.dust, P.dust2), prio = 3 }
  end, true)
  VL.prewarmLater({ { "sbSpark", 1, nil, 3 } })

  -- 黑烟（WreckFx 的烟绳：几层带子一整套开关；12-06 用户「爆炸零件拖拽的黑烟不连贯」）
  local function smokeOn(t, on)
    if G.wreckSmokeOn then G.wreckSmokeOn(t, on) elseif t then t.Enabled = on end
  end
  local function smokeClear(t)
    if G.wreckSmokeClear then G.wreckSmokeClear(t) elseif t then pcall(function() t:Clear() end) end
  end

  ---------------------------------------------------------------- 近处的真零件（池子）
  local rigs = {}   -- { part, glow, smoke, sp, fl, sm, busy }
  local function emitter(part, o)
    local pe = Instance.new("ParticleEmitter")
    VL.apply(pe, o)
    pe.Rate = 0
    pe.Parent = part
    return pe
  end
  local function newRig()
    local p = Instance.new("Part")
    p.Name = "Shard"
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Material = Enum.Material.CorrodedMetal
    p.Color = DARK
    p.CFrame = HIDE
    p.Parent = FXF
    local r = { part = p, busy = false }
    -- 火光：一道很短的亮带，往后收成尖、越往后越红越淡
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    a0.Name, a1.Name = "G0", "G1"
    a0.Parent, a1.Parent = p, p
    r.a0, r.a1 = a0, a1
    local t = Instance.new("Trail")
    t.Name = "Glow"
    t.Attachment0, t.Attachment1 = a0, a1
    t.FaceCamera = true
    t.Lifetime = 0.09
    t.MinLength = 0.05
    t.WidthScale = seq(0, 1, 0.5, 0.55, 1, 0)
    t.Transparency = seq(0, 0.15, 0.5, 0.45, 1, 1)
    t.Color = cs(0, RGB(255, 240, 200), 0.35, RGB(255, 170, 70), 1, RGB(200, 60, 20))
    t.LightEmission, t.LightInfluence = 1, 0
    pcall(function() t.Brightness = 3 end)
    t.Enabled = false
    t.Parent = p
    r.glow = t
    -- 火花：一路往后掉的火星
    r.sp = emitter(p, { tex = TX.GLOW, life = { 0.35, 0.9 }, spd = { 2, 11 }, spread = 180, drag = 0.5, acc = V(0, -36, 0),
      size = seq(0, 0.34, 0.5, 0.2, 1, 0.06), tr = seq(0, 0, 0.7, 0.15, 1, 1), col = cs(0, RGB(255, 244, 200), 0.4, RGB(255, 190, 90), 1, RGB(255, 96, 36)),
      le = 1, li = 0, bright = 3.5, vp = true, sq = seq(0, 1.6, 1, 0.6), prio = 3 })
    r.sp.Name = "Sparks"
    pcall(function() r.sp.VelocityInheritance = 0.35 end)
    -- 火苗：跟着碎块走，只往后舔一两格
    r.fl = emitter(p, { tex = TX.FIRE, life = { 0.1, 0.2 }, spd = { 0, 2 }, spread = 180, drag = 2, acc = V(0, 3, 0), rot = 90,
      size = seq(0, 1, 0.4, 1.5, 1, 0.4), tr = seq(0, 0.1, 0.6, 0.3, 1, 1),
      col = cs(0, RGB(255, 250, 238), 0.3, RGB(255, 226, 158), 0.65, RGB(255, 158, 64), 1, RGB(150, 52, 22)), le = 0.95, li = 0, bright = 3.5, z = 1, prio = 2 })
    r.fl.Name = "Flame"
    pcall(function() r.fl.VelocityInheritance = 0.85 end)
    -- 停住以后的一缕烟
    r.sm = emitter(p, { tex = TX.SOOT, life = { 1.4, 2.4 }, spd = { 1, 3 }, spread = 25, acc = V(0, 4, 0), drag = 0.8, wind = true, rot = 20,
      size = seq(0, 0.9, 1, 4), tr = seq(0, 0.2, 1, 1), col = cs(RGB(255, 255, 255)), prio = 3 })
    r.sm.Name = "Smoke"
    rigs[#rigs + 1] = r
    S.stat.made += 1
    return r
  end
  local function freeRig(r)
    r.busy = false
    r.glow.Enabled = false
    if r.smoke then smokeOn(r.smoke, false) end
    r.sp.Rate, r.fl.Rate, r.sm.Rate = 0, 0, 0
    r.part.Transparency = 0
    r.part.CFrame = HIDE
    pcall(function() r.part.AssemblyLinearVelocity = V() end)
    S.stat.rigs -= 1
  end
  local function takeRig()
    for _, r in ipairs(rigs) do
      if not r.busy then return r end
    end
    if #rigs < S.RIGS then return newRig() end
    -- 都占着：收一块停住、凉了的（最早停的那块）
    local old = nil
    for _, b in ipairs(list) do
      if b.rig and b.rest and b.hot <= 0 and (not old or b.restT < old.restT) then old = b end
    end
    if old then
      local r = old.rig
      old.rig = nil
      freeRig(r)
      return r
    end
    return nil
  end
  local function dress(b, r, tl)
    local p = r.part
    r.busy = true
    S.stat.rigs += 1
    b.rig = r
    pcall(function() p.Shape = b.wheel and Enum.PartType.Cylinder or Enum.PartType.Block end)
    p.Size = b.size
    p.Color = DARK:Lerp(RED, 0.5)
    p.Transparency = 0
    p.CFrame = b.cf + b.p
    local w = b.sz * 0.45
    r.a0.Position, r.a1.Position = V(0, w, 0), V(0, -w, 0)
    r.glow.Lifetime = b.big and 0.12 or 0.09
    pcall(function() r.glow:Clear() end)
    r.glow.Enabled = true
    if b.smoke then
      if not r.smoke and G.wreckSmokeTrail then
        local ok, tr = pcall(G.wreckSmokeTrail, p, false)
        r.smoke = ok and tr or nil
      end
      if r.smoke then
        smokeClear(r.smoke)
        smokeOn(r.smoke, true)
      end
    end
    -- 火星、火苗：记进全局粒子预算（粒子太多时少喷）；中远（400～1100 格）火星减半、不画火苗
    local k = (tl == 1) and 1 or 0.5
    local rate = (b.big and 17 or 13) * (b.sparkK or 1) * k
    b.spRate = rate * VL.rateK(rate, b.burn, 0.6, 3)
    r.sp.Rate = b.spRate
    local z = clamp(b.sz, 0.5, 2.6)
    r.fl.Size = seq(0, 0.8 * z, 0.4, 1.3 * z, 1, 0.35 * z)
    b.flRate = (tl == 1) and (5 * VL.rateK(5, b.burn, 0.15, 2)) or 0
    r.fl.Rate = b.flRate
    r.sm.Rate = 0
  end

  ---------------------------------------------------------------- 远处的碎块（12-06）
  -- 用户「远处看那个爆炸的带着火光的零件有bug」：远处（看上去 900 格以外，FarBoom 登记了的那一处）原来交给 FarBoom 画在 FarSee 那层视口里——
  --   那是一整层界面（全屏 ViewportFrame）、压在画面最上面：亮点、亮线盖在爆炸自己的火球和黑烟前面（烟挡不住），被山挡住要等 0.35 秒才藏，
  --   界面层的 Neon 不发光，看着是贴在屏幕上的橙色小方块、小棍；停住以后还按大小一跳一跳地闪。
  --   现在画在 3D 世界里（同导弹的远处亮点，Fx.lua FARM）：每块一个看不见的小零件，身上
  --   · 亮点（BillboardGui，AlwaysOnTop 关着：按深度被山、楼、车挡住，烟一层层盖在它前面）：白热的芯 + 一圈火色，按距离撑到 3～4 像素，
  --     烧完了慢慢暗下去；停住以后不再一跳一跳
  --   · 火光：一道很短的亮带（同近处那道），宽度按距离撑到 1.8 个像素、长度撑到 11 个像素左右（Lifetime 按速度算）
  --   · 一半的碎块拖黑烟（同近处的烟绳，按距离加粗，远处至少两个像素粗）
  --   吊舱热成像（白热 / 黑热）、电视黑白：照 FarSee 的模式换颜色（主画面的调色管不到 BillboardGui）
  local farRigs = {}
  S.FARS = 40
  local HOTC = { RGB(120, 48, 24), RGB(255, 140, 56), RGB(255, 214, 140), RGB(255, 250, 232) }
  local function hotColor(mode, h)   -- h：1 白热 → 0 快凉了（同 FarBoom 原来那套）
    if mode == "white" then
      local l = floor(150 + 105 * h + 0.5)
      return RGB(l, l, l)
    elseif mode == "black" then
      local l = floor(62 - 52 * h + 0.5)
      return RGB(l, l, l)
    elseif mode == "gray" then
      local l = floor(150 + 100 * h + 0.5)
      return RGB(l, l, l)
    end
    if h > 0.66 then return HOTC[3]:Lerp(HOTC[4], (h - 0.66) / 0.34) end
    if h > 0.33 then return HOTC[2]:Lerp(HOTC[3], (h - 0.33) / 0.33) end
    return HOTC[1]:Lerp(HOTC[2], h / 0.33)
  end
  S.hotColor = hotColor   -- 测试用
  local function circle(parent, scale, col, tr)
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromScale(0.5, 0.5)
    f.Size = UDim2.fromScale(scale, scale)
    f.BackgroundColor3 = col
    f.BackgroundTransparency = tr
    f.BorderSizePixel = 0
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = f
    f.Parent = parent
    return f
  end
  local function newFarRig()
    local p = Instance.new("Part")
    p.Name = "ShardFar"
    p.Size = V(0.2, 0.2, 0.2)
    p.Transparency = 1
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.CFrame = HIDE
    p.Parent = FXF
    local r = { part = p, busy = false }
    local bb = Instance.new("BillboardGui")
    bb.Name = "Dot"
    bb.Size = UDim2.fromOffset(4, 4)
    bb.LightInfluence = 0
    bb.AlwaysOnTop = false   -- 按深度被挡：山、楼、车后面的看不见
    bb.MaxDistance = 40000
    pcall(function() bb.Brightness = 2.5 end)
    bb.Adornee = p
    bb.Enabled = false
    r.outer = circle(bb, 1, HOTC[2], 0.35)
    r.core = circle(r.outer, 0.5, HOTC[4], 0)
    bb.Parent = p
    r.bb = bb
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    a0.Name, a1.Name = "G0", "G1"
    a0.Parent, a1.Parent = p, p
    r.a0, r.a1 = a0, a1
    local t = Instance.new("Trail")
    t.Name = "Glow"
    t.Attachment0, t.Attachment1 = a0, a1
    t.FaceCamera = true
    t.Lifetime = 0.12
    t.MinLength = 0.05
    t.WidthScale = seq(0, 1, 0.5, 0.55, 1, 0)
    t.Transparency = seq(0, 0.1, 0.5, 0.4, 1, 1)
    t.Color = cs(0, RGB(255, 240, 200), 0.35, RGB(255, 170, 70), 1, RGB(200, 60, 20))
    t.LightEmission, t.LightInfluence = 1, 0
    pcall(function() t.Brightness = 3 end)
    t.Enabled = false
    t.Parent = p
    r.glow = t
    farRigs[#farRigs + 1] = r
    S.stat.farMade = (S.stat.farMade or 0) + 1
    return r
  end
  function freeFarRig(r)
    r.busy = false
    r.bb.Enabled = false
    r.glow.Enabled = false
    if r.smoke then smokeOn(r.smoke, false) end
    r.smokeLive = false
    r.part.CFrame = HIDE
    S.stat.farRigs = (S.stat.farRigs or 1) - 1
  end
  function takeFarRig()
    for _, r in ipairs(farRigs) do
      if not r.busy then return r end
    end
    if #farRigs < S.FARS then return newFarRig() end
    return nil
  end
  function dressFar(b, r)
    r.busy = true
    S.stat.farRigs = (S.stat.farRigs or 0) + 1
    b.frig = r
    r.part.CFrame = CF(b.p)
    r.cm, r.ch, r.px, r.tr = nil, -1, -1, -1
    r.bb.Enabled = true
    pcall(function() r.glow:Clear() end)
    r.glow.Enabled = true
    if b.smoke then
      if not r.smoke and G.wreckSmokeTrail then
        local ok, tr = pcall(G.wreckSmokeTrail, r.part, false)
        r.smoke = ok and tr or nil
      end
      if r.smoke then
        smokeClear(r.smoke)
        smokeOn(r.smoke, true)
        r.smokeLive = true
      end
    elseif r.smoke then
      smokeOn(r.smoke, false)
      r.smokeLive = false
    end
  end
  -- 每帧：摆到碎块的位置；亮点、火光按距离撑到看得见；颜色按热度和模式
  local function stepFar(b, r, hot, camPos, pxK, mode)
    r.part.CFrame = CF(b.p)
    local spx = max(pxK * (b.p - camPos).Magnitude, 1e-4)   -- 这么远一个像素合几格
    local px = clamp(floor(max(b.sz * 1.4 / spx, 3.4) * (0.55 + 0.45 * hot) + 0.5), 2, 16)
    if px ~= r.px then
      r.px = px
      r.bb.Size = UDim2.fromOffset(px, px)
    end
    local hq = floor(hot * 16 + 0.5)
    if r.cm ~= mode or r.ch ~= hq then
      r.cm, r.ch = mode, hq
      local c = hotColor(mode, hq / 16)
      if mode == "color" then   -- 平时：外圈是火的橙色、芯白黄
        r.outer.BackgroundColor3 = hotColor(mode, hq / 16 * 0.55)
        r.core.BackgroundColor3 = c:Lerp(HOTC[4], 0.5)
      else
        r.outer.BackgroundColor3 = c
        r.core.BackgroundColor3 = c
      end
    end
    local tr = (hot > 0.25) and 0 or (1 - hot * 4)
    if tr ~= r.tr then
      r.tr = tr
      r.outer.BackgroundTransparency = 0.35 + 0.65 * tr
      r.core.BackgroundTransparency = tr
      local on = tr < 0.98
      if r.bb.Enabled ~= on then r.bb.Enabled = on end
    end
    local sp = b.v and b.v.Magnitude or 0
    local flying = not b.rest and sp > 6 and hot > 0.15
    if flying then
      local w = max(b.sz * 0.9, 1.8 * spx)
      r.a0.Position, r.a1.Position = V(0, w / 2, 0), V(0, -w / 2, 0)
      r.glow.Lifetime = clamp(11 * spx / sp, 0.1, 0.45)
    end
    if r.glow.Enabled ~= flying then r.glow.Enabled = flying end
    if r.smoke and r.smokeLive then
      if b.rest then   -- 停住：不再拖新的烟（拖出去的自己淡完）
        smokeOn(r.smoke, false)
        r.smokeLive = false
      elseif G.wreckSmokeScale then
        G.wreckSmokeScale(r.smoke, clamp(2.2 * spx / 0.7, 1, 4))
      end
    end
  end
  S.farRigs = function() return farRigs end   -- 测试用

  ---------------------------------------------------------------- 炸出去
  local function rndDir(axis, deg)   -- axis 四周 deg 度以内随机一个方向
    local sd = axis:Cross((math.abs(axis.Y) < 0.95) and UP or V(1, 0, 0)).Unit
    local fw = sd:Cross(axis)
    local c = 1 - xr() * (1 - math.cos(math.rad(deg)))
    local sn = math.sqrt(max(0, 1 - c * c))
    local a = xr(0, 2 * math.pi)
    return (axis * c + (sd * math.cos(a) + fw * math.sin(a)) * sn).Unit
  end
  local function room(need)   -- 满了：先收凉了、停住最久的
    while #list + need > S.MAX do
      local oi, ot = nil, math.huge
      for i, b in ipairs(list) do
        local key = (b.rest and b.hot <= 0) and (b.restT or 0) or ((b.rest and (b.restT or 0) + 1e6) or 1e9)
        if key < ot then oi, ot = i, key end
      end
      if not oi or ot >= 1e9 then break end
      local b = list[oi]
      b.dead = true
      if b.rig then freeRig(b.rig) b.rig = nil end
      if b.frig then freeFarRig(b.frig) b.frig = nil end
      table.remove(list, oi)
      S.stat.capKill += 1
    end
    return max(0, S.MAX - #list)
  end
  -- p 从哪炸出来；o：
  --   n 几块、big 前几块是大块（钢板、负重轮：慢一点、烧得久）、v0 / v1 初速（格 / 秒）、
  --   axis + deg：绕这个方向张开多少度随机（炮弹打在钢甲上：顺着装甲面朝外）；不给 axis：四面八方——方位角均匀错开、仰角 22～78°，
  --     low 成的贴着地飞（仰角 6～18°）
  --   burn { 短, 长 } 烧几秒、size 小块的大小倍数、carry 带着的速度、spread 出生点四周散开几格、
  --   owner 残骸的模型（没了一起收）、keep 停住凉了以后留几秒、sparkK 火星多少（倍数）、
  --   ev 远处那一层的这一处（FarBoom.blast / hit 返回的：远处照着画）、near false：只算位置不建零件
  function S.burst(p, o)
    o = o or {}
    local n = floor((o.n or 6) + 0.5)
    n = min(n, room(n))
    if n < 1 then return {} end
    local tl = VL.lod(p)
    -- 近处才建真零件；远处那一层（o.ev：吊舱、瞄准镜里看远处）接手的不建——那边画亮点和亮线，真零件上的粒子离镜头远了引擎也不画
    local near = o.near ~= false and tl <= 2 and not o.ev
    local now = os.clock()
    local v0, v1 = o.v0 or 35, o.v1 or 90
    local b0, b1 = (o.burn and o.burn[1]) or 2.5, (o.burn and o.burn[2]) or 5.5
    local a0 = xr(0, 2 * math.pi)
    local out = {}
    S.stat.bursts += 1
    for i = 1, n do
      local big = i <= (o.big or 0)
      local dir
      if o.axis then
        dir = rndDir(o.axis, o.deg or 60)
      else
        local az = a0 + (i - 1) * 2 * math.pi / n + xr(-0.5, 0.5) * (2 * math.pi / n)
        local el = (xr() < (o.low or 0.25)) and math.rad(xr(6, 18)) or math.rad(xr(22, 78))
        dir = V(math.cos(az) * math.cos(el), math.sin(el), math.sin(az) * math.cos(el))
      end
      local z = o.size or 1
      local wheel = big and xr() < 0.4
      local size
      if wheel then size = V(0.8, 2.2, 2.2) * z
      elseif big then size = V(xr(1.6, 2.6), xr(0.2, 0.35), xr(1.2, 2.0)) * z
      elseif xr() < 0.35 then size = V(xr(0.25, 0.4), xr(0.25, 0.4), xr(1.2, 2.2)) * z   -- 钢条
      else size = V(xr(0.5, 1.2), xr(0.15, 0.4), xr(0.4, 0.95)) * z end
      local sz = max(size.X, size.Y, size.Z)
      local sp = o.spread or 0
      local q = p + V(xr(-sp, sp), xr(0, sp * 0.5), xr(-sp, sp))
      local wax = rndDir(UP, 180)
      local b = {
        p = q, v = dir * (xr(v0, v1) * (big and 0.72 or 1)) + (o.carry or V()), cf = CFrame.Angles(xr(0, 6.28), xr(0, 6.28), xr(0, 6.28)),
        w = wax, wr = xr(4, 14) * (big and 0.6 or 1), size = size, sz = sz, half = min(size.X, size.Y, size.Z) * 0.5 + 0.1,
        t0 = now, burn = xr(b0, b1) * (big and 1.25 or 1), hot = 1, rest = false, bounces = 0, big = big, wheel = wheel,
        owner = o.owner, keep = o.keep or 9, sparkK = o.sparkK, smoke = big or (i % 2 == 0), dead = false,
      }
      list[#list + 1] = b
      out[#out + 1] = b
      S.stat.bits += 1
      if near then
        local r = takeRig()
        if r then dress(b, r, tl) else S.stat.noRig += 1 end
      end
      if o.ev then   -- 远处的（FarBoom 登记了的那一处）：3D 世界里的亮点 + 火光 + 黑烟（12-06，见上面「远处的碎块」）
        local fr = takeFarRig()
        if fr then
          dressFar(b, fr)
          b.far = true
          S.stat.far += 1
        else
          S.stat.noFar = (S.stat.noFar or 0) + 1
        end
      end
    end
    return out
  end
  function S.list() return list end
  function S.count() return #list end
  function S.clear()
    for _, b in ipairs(list) do
      b.dead = true
      if b.rig then freeRig(b.rig) b.rig = nil end
      if b.frig then freeFarRig(b.frig) b.frig = nil end
    end
    list = {}
  end

  ---------------------------------------------------------------- 每帧
  local function landFx(b, p, vy)
    S.stat.bounce += 1
    if not b.rig then return end
    local tl = VL.lod(p)
    if tl > 2 then return end
    local k = clamp(vy / 40, 0.4, 1.4) * ((tl == 1) and 1 or 0.5)
    if b.hot > 0.2 then VL.emit("sbSpark", 1, upCF(p, UP), (b.big and 9 or 6) * k) end
    if tl == 1 then
      local hs = G.groundUnder and G.groundUnder(p + V(0, 3, 0), 10)
      VL.emit("sbDust", 1, upCF(p, UP), (b.big and 4 or 2) * k, (G.groundCode and G.groundCode(hs)) or "d")
    end
  end
  local function step(dt)
    local n = #list
    if n == 0 then return end
    dt = min(dt or 1 / 60, 1 / 20)
    local now = os.clock()
    local grav = V(0, -S.GRAV * dt, 0)
    local farCtx = nil   -- 远处那一套要的镜头位置、一格合几个像素、颜色模式（这一帧第一次用到时算）
    for i = n, 1, -1 do
      local b = list[i]
      local age = now - b.t0
      if not b.dead and b.owner and b.rest and not b.owner.Parent then b.dead = true end   -- 残骸没了：一起收
      if not b.dead and b.rest and b.hot <= 0 and now - b.restT > b.keep + 1.6 then b.dead = true end
      if not b.dead and not b.rest and age > 14 then b.dead = true end   -- 一直没落地（掉出地图）
      if b.dead then
        if b.rig then freeRig(b.rig) b.rig = nil end
        if b.frig then freeFarRig(b.frig) b.frig = nil end
        table.remove(list, i)
      else
        local r = b.rig
        if not b.rest then
          local v = b.v + grav
          local sp = v.Magnitude
          if sp > 1 then v -= v * min(0.5, S.KD * sp * dt) end
          local np = b.p + v * dt
          local gy0 = Map.height(np.X, np.Z)
          local gy = max(gy0, 0) + b.half
          if np.Y <= gy and v.Y < 0 then
            np = V(np.X, gy, np.Z)
            b.bounces += 1
            local vy = -v.Y
            landFx(b, np, vy)
            if gy0 < -0.5 then   -- 掉进海里：沉了
              b.dead = true
            elseif b.bounces >= 3 or vy < 9 then
              b.rest, b.restT = true, now
              v = V()
              S.stat.rest += 1
              if r then   -- 停住：亮带、烟带不再拖；接着烧的换成小火苗 + 一缕烟
                r.glow.Enabled = false
                if r.smoke then smokeOn(r.smoke, false) end
                r.sp.Rate = (b.hot >= 1) and (b.spRate or 0) * 0.2 or 0   -- 还烧着的偶尔蹦几颗；半空就烧完了的不再掉
                pcall(function() r.part.AssemblyLinearVelocity = V() end)
              end
            else
              v = V(v.X * 0.55, vy * 0.3, v.Z * 0.55)
              b.wr *= 0.5
            end
          end
          b.p, b.v = np, v
          if b.wr > 0.05 then b.cf = CFrame.fromAxisAngle(b.w, b.wr * dt) * b.cf end
        end
        -- 多热：烧着是 1，烧完 1.5 秒里凉下去
        local hot = (age < b.burn) and 1 or max(0, 1 - (age - b.burn) / 1.5)
        if r then
          if hot ~= b.hot then
            if hot < 1 and b.hot >= 1 then   -- 烧完了：火星、火苗停，亮带收
              r.sp.Rate, r.fl.Rate = 0, 0
              r.glow.Enabled = false
              b.cool = true
            end
            r.part.Color = DARK:Lerp(RED, 0.5 * hot)
          end
          if b.rest then
            if hot >= 1 and not b.grounded then   -- 停住还烧着：小火苗往上、一缕烟
              b.grounded = true
              r.fl.Rate = (b.flRate or 0) * 1.1
              r.sm.Rate = 1.5
            elseif hot < 1 and b.grounded and not b.out then
              b.out = true
              r.sm.Rate = 0.6
            elseif hot <= 0 and not b.smOff and now - b.restT > 3 then
              b.smOff = true
              r.sm.Rate = 0
            end
            if hot <= 0 and not b.fade and now - b.restT > b.keep then   -- 留够了：淡掉
              b.fade = now
            end
            if b.fade then r.part.Transparency = clamp((now - b.fade) / 1.5, 0, 1) end
            if not b.placed then
              b.placed = true
              r.part.CFrame = b.cf + b.p
            end
          else
            r.part.CFrame = b.cf + b.p
            pcall(function() r.part.AssemblyLinearVelocity = b.v end)   -- 火星、火苗带着它的速度甩出去（VelocityInheritance）
          end
        end
        if b.frig then
          if not farCtx then
            local cam = workspace.CurrentCamera
            local FSx = G.farSee
            farCtx = { cam and cam.CFrame.Position or V(), cam and (2 * math.tan(math.rad(cam.FieldOfView / 2)) / max(200, cam.ViewportSize.Y)) or 0.0013,
              (FSx and FSx.mode and FSx.mode()) or "color" }
          end
          stepFar(b, b.frig, hot, farCtx[1], farCtx[2], farCtx[3])
        end
        b.hot = hot
      end
    end
  end
  S.step = step   -- 测试用

  -- 预建：进局几秒以后一套套把近处的真零件建好（14 套：一次殉爆的量；一套一个零件、三个发射器、一条亮带），第一次殉爆不用现建
  task.spawn(function()
    task.wait(5)
    for _ = 1, 14 do
      if #rigs < 14 then newRig() end
      task.wait(0.15)
    end
  end)

  if G.frameConn then G.frameConn("Shards", function(dt) G.try_(step, dt) end)
  else RunService.RenderStepped:Connect(step) end
  if G.onMap then G.onMap(function() S.clear() end) end
end

return Shards
