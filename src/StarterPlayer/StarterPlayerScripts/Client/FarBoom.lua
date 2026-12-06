--!optimize 2
-- 全面大战场（客户端）——远处的爆炸里那些带火的碎块（用户 12-03「……拖着火光和火花四处炸射出去的一堆零件 要能在光电吊舱清晰看清」）
--   远处的爆炸本身（闪光、火、烟、火星、扬尘）是真的粒子：VfxLib.lua 把离镜头 900 格以外喷的缩小了摆在镜头跟前（见 VfxLib 文件开头
--   「远处的特效」）——同一套 Roblox 自带的火、烟，近处什么样远处就什么样。
--   12-03 的第一版在这里用零件（椭球、圆柱）拼火球和烟团，用户看了示意图：「你这个爆炸过于卡通 我要和现实一模一样的」「我记得roblox自带烟啊
--   你不需要用贴图 也不需要自己建模」——拆了，别再用色块拼火和烟。
--   这里只剩三样：
--   · 炮弹打在远处车上的那一下（F.hit）：一下白闪 + 一把火星（细长的亮条）画在 FarSee 那层视口里——远处的车是那一层的替身（界面层），
--     盖在所有粒子上面，打在车身上的粒子火花被它挡住；这一下画在同一层、在车前面，「击中先有火花」在吊舱里才看得见
--   · 带火的碎块（Shards.lua 算位置：一块块抛物线飞出去、落地弹、接着烧几秒）：远处不建真零件（零件上的火星、火苗离镜头远了引擎不画），
--     在 FarSee 那层视口里画一个亮点 + 后面拖的一道亮线（飞着的时候）；亮点不小于 3.6 个像素、亮线不短于 11 个像素；
--     颜色按 FarSee 的模式（热成像白热发白 / 黑热发黑 / 电视灰白 / 平时火的颜色）；停住以后一闪一闪，凉了收掉
--   · 「这一处」：F.blast / F.hit / F.pop / F.mark 给远处的一处爆炸登记一下（给碎块用：中间被山、楼挡住就不画，0.35 秒查一次）；
--     车被打爆时顺手让 FarSee 把那辆车的替身收起来一秒多（veil：替身是界面层，画在粒子上面——不收的话车一直盖在火球前面）
--   G.farFx.on(p)：这里的爆炸算不算远处（= VfxLib.farAt）
--   测试：tools/mock/farboom.lua
local RunService = game:GetService("RunService")

local FarBoom = {}

function FarBoom.init(G)
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local clamp, max, min, floor = math.clamp, math.max, math.min, math.floor
  local RNG = Random.new(floor((os.clock() % 811) * 1e4) + 29)
  local function xr(a, b) return RNG:NextNumber(a or 0, b or 1) end

  local F = {}
  G.farFx = F
  F.MAXB = 48          -- 同时最多画几块碎块
  F.stat = { events = 0, made = 0, bits = 0, hidden = 0, blasts = 0, hits = 0, pops = 0 }

  local FS = nil       -- G.farSee（FarSee.lua：视口、颜色模式、挡没挡着、收起替身）
  local folder = nil   -- 视口里放这些零件的模型
  local function ready()
    FS = FS or G.farSee
    if not FS or not FS.world then return false end
    if not folder or folder.Parent ~= FS.world then
      folder = Instance.new("Model")
      folder.Name = "FarFx"
      folder.Parent = FS.world
    end
    return true
  end

  -- 这里的爆炸算不算远处（返回 算不算、离镜头多远）：同 VfxLib 缩小了画粒子的那条线
  function F.on(p)
    if F.off or typeof(p) ~= "Vector3" then return false, 0 end
    local VL = G.vfx
    if not (VL and VL.farAt) then return false, 0 end
    return VL.farAt(p)
  end

  ---------------------------------------------------------------- 一处爆炸
  local events = {}
  -- 登记远处的一处（不是远处返回 nil）
  function F.mark(p, secs)
    if not F.on(p) then return nil end
    local ev = { p = p, los = true, losT = 0, till = os.clock() + (secs or 10), show = true }
    events[#events + 1] = ev
    F.stat.events += 1
    return ev
  end
  -- 爆炸（Fx.lua boom、WreckFx）：R 火有多大；o.wreck 车被打爆——那辆车的替身先收起来一秒多，让火球盖住它
  function F.blast(p, R, o)
    local ev = F.mark(p, 16)
    if not ev then return nil end
    F.stat.blasts += 1
    if o and o.wreck and ready() and FS.veil then FS.veil(p, max(12, (R or 16) * 1.2), 1.3) end
    return ev
  end
  local sparkHit   -- 下面定义：白闪 + 火星（画在视口里）
  function F.hit(p, n, s)   -- 炮弹打在钢甲上（n 装甲面朝哪、s 大小 1～3）
    local ev = F.mark(p, 4)
    if ev then
      F.stat.hits += 1
      -- 12-06 夜（用户「爆炸的火花是一个动图 非常诡异」）：不再在界面层画那一下白闪 + 一把扁平的亮条（界面层的零件不发光、不晕开，
      --   看着是贴上去的动图）；远处中弹的火花照真的粒子喷（Fx.lua）
    end
    return ev
  end
  function F.pop(p)   -- 车里的弹一发发殉爆
    local ev = F.mark(p, 5)
    if ev then F.stat.pops += 1 end
    return ev
  end

  ---------------------------------------------------------------- 零件池（亮点：方块 + 球形网格；亮线：细长方块）
  local pool = { Ball = {}, Block = {} }
  local function take(shape)
    local p = table.remove(pool[shape])
    if not p then
      p = Instance.new("Part")
      p.Name = "Far" .. shape
      if shape == "Ball" then
        local m = Instance.new("SpecialMesh")
        m.MeshType = Enum.MeshType.Sphere
        m.Parent = p
      end
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
      p.Material = Enum.Material.Neon
      F.stat.made += 1
    end
    return p
  end
  local function give(s)
    if s and s.part then
      s.part.Parent = nil
      local L = pool[s.shape]
      L[#L + 1] = s.part
      s.part = nil
    end
  end
  local function showPart(s, on)
    local p = s.part
    if on then
      if not p then
        p = take(s.shape)
        s.part = p
        s.cm, s.ch = nil, -1
      end
      if p.Parent ~= folder then p.Parent = folder end
    elseif p and p.Parent then
      p.Parent = nil
    end
    return p
  end

  ---------------------------------------------------------------- 颜色（mode：white 白热 / black 黑热 / gray 电视黑白 / color 平时）
  local HOT = { RGB(120, 48, 24), RGB(255, 140, 56), RGB(255, 214, 140), RGB(255, 250, 232) }
  local function hotColor(mode, h)   -- h：1 白热 → 0 快凉了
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
    if h > 0.66 then return HOT[3]:Lerp(HOT[4], (h - 0.66) / 0.34) end
    if h > 0.33 then return HOT[2]:Lerp(HOT[3], (h - 0.33) / 0.33) end
    return HOT[1]:Lerp(HOT[2], h / 0.33)
  end
  F.hotColor = hotColor   -- 测试用
  local function paint(s, p, mode, h)   -- 颜色、材质只在模式变了 / 热度变了一档（1 / 16）时才写
    local hq = floor(h * 16 + 0.5)
    if s.cm == mode and s.ch == hq then return end
    s.cm, s.ch = mode, hq
    p.Color = hotColor(mode, hq / 16)
    p.Material = (mode == "black") and Enum.Material.SmoothPlastic or Enum.Material.Neon
  end

  ---------------------------------------------------------------- 打在车上的那一下：白闪（椭球，一下胀开就没）+ 火星（细长的亮条，带重力落下）
  local live = {}
  F.MAXS = 160   -- 同时最多几个（火星先让路）
  local UP = V(0, 1, 0)
  local function rndDir(axis, deg)   -- axis 四周 deg 度以内随机一个方向
    local sd = axis:Cross((math.abs(axis.Y) < 0.95) and UP or V(1, 0, 0)).Unit
    local fw = sd:Cross(axis)
    local c = 1 - xr() * (1 - math.cos(math.rad(deg)))
    local sn = math.sqrt(max(0, 1 - c * c))
    local a = xr(0, 2 * math.pi)
    return (axis * c + (sd * math.cos(a) + fw * math.sin(a)) * sn).Unit
  end
  sparkHit = function(ev, p, n, s)
    s = clamp(tonumber(s) or 1, 0.6, 3)
    n = (typeof(n) == "Vector3" and n.Magnitude > 0.5) and n.Unit or UP
    local now = os.clock()
    live[#live + 1] = { ev = ev, shape = "Ball", p = p + n * 0.4, v = V(), t0 = now, life = 0.1, s0 = 2.2 * s, s1 = 5.5 * s, minPx = 10, h0 = 1, h1 = 1 }
    local k = clamp(G.perfK or 1, 0.5, 1)
    local axis = (n + UP * 0.3).Unit
    for i = 1, floor((7 + 3 * s) * k + 0.5) do
      if #live >= F.MAXS then break end
      local slow = i % 4 == 0   -- 四颗里一颗慢一点、飞得久一点
      live[#live + 1] = { ev = ev, shape = "Block", p = p + n * 0.3, v = rndDir(axis, slow and 40 or 68) * (slow and xr(25, 60) or xr(45, 130)), t0 = now + (slow and 0.04 or 0),
        life = slow and xr(0.6, 1.2) or xr(0.3, 0.75), minPx = 2, h0 = 1, h1 = 0.4 }
    end
  end

  ---------------------------------------------------------------- 带火的碎块
  local bits = {}
  -- b：Shards 的一块（p 位置、v 速度、hot 0～1、rest 停住了没、sz 多大、dead 没了）；ev：这块是哪一处爆炸的（F.blast / F.hit / F.mark 返回的）
  function F.bit(b, ev)
    if not ev or not ready() then return false end
    if #bits >= F.MAXB then return false end
    bits[#bits + 1] = { b = b, ev = ev, head = nil, tail = nil, fl = 1, flT = 0 }
    F.stat.bits += 1
    return true
  end

  local function step(dt)
    if #bits == 0 and #events == 0 and #live == 0 then return end
    if not ready() then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    dt = min(dt or 1 / 60, 0.1)
    local now = os.clock()
    local camPos = cam.CFrame.Position
    local pxK = 2 * math.tan(math.rad(cam.FieldOfView / 2)) / max(200, cam.ViewportSize.Y)   -- 一格远处一个像素合多少格（× 距离）
    local mode = FS.mode()
    for i = #events, 1, -1 do   -- 每一处：挡没挡着（0.35 秒查一次）
      local ev = events[i]
      if now > ev.till then
        table.remove(events, i)
        ev.gone = true
      else
        ev.losT -= dt
        if ev.losT <= 0 then
          ev.losT = 0.35 + (i % 4) * 0.03
          ev.los = FS.clear(camPos, ev.p + V(0, 3, 0)) or FS.clear(camPos, ev.p + V(0, 14, 0))
        end
        ev.show = ev.los
      end
    end
    local hidden = 0
    for i = #live, 1, -1 do   -- 打在车上的白闪、火星
      local s = live[i]
      local t = now - s.t0
      if t >= s.life then
        give(s)
        live[i] = live[#live]
        live[#live] = nil
      elseif t >= 0 then
        local u = t / s.life
        if s.shape == "Block" then
          s.v = (s.v + V(0, -42 * dt, 0)) * max(0, 1 - 1.1 * dt)
          s.p += s.v * dt
        end
        if not s.ev.show then
          showPart(s, false)
          hidden += 1
        else
          local p = showPart(s, true)
          local px = pxK * (s.p - camPos).Magnitude
          paint(s, p, mode, s.h0 + (s.h1 - s.h0) * u)
          if s.shape == "Block" then
            local sp = s.v.Magnitude
            local wd = max(0.32, s.minPx * px)
            local len = max(sp * 0.065, 9 * px, wd)
            local dir = (sp > 0.5) and (s.v / sp) or UP
            local back = s.p - dir * (len / 2)
            p.Size = V(wd, wd, len)
            p.CFrame = (math.abs(dir.Y) > 0.99) and CFrame.lookAt(back, s.p, V(1, 0, 0)) or CFrame.lookAt(back, s.p)
            p.Transparency = 0.85 * u * u * u
          else
            local D = max(s.s0 + (s.s1 - s.s0) * (1 - (1 - u) * (1 - u)), s.minPx * px)
            p.Size = V(D, D, D)
            p.CFrame = CF(s.p)
            p.Transparency = u
          end
        end
      end
    end
    for i = #bits, 1, -1 do
      local it = bits[i]
      local b = it.b
      local hot = b.hot or 0
      if b.dead or it.ev.gone or (hot <= 0.03 and b.rest) then
        give(it.head)
        give(it.tail)
        bits[i] = bits[#bits]
        bits[#bits] = nil
      elseif not it.ev.show then
        if it.head then showPart(it.head, false) end
        if it.tail then showPart(it.tail, false) end
        hidden += 1
      else
        it.head = it.head or { shape = "Ball", cm = nil, ch = -1 }
        local hp = showPart(it.head, true)
        local px = pxK * (b.p - camPos).Magnitude
        if now >= it.flT then   -- 一闪一闪（每秒十来次）
          it.flT = now + 0.07
          it.fl = xr(0.75, 1.3)
        end
        local base = max((b.sz or 1) * 1.4, 3.6 * px) * (0.55 + 0.45 * hot)
        local D = base * ((b.rest and it.fl) or 1)
        paint(it.head, hp, mode, hot)
        hp.Size = V(D, D, D)
        hp.CFrame = CF(b.p)
        hp.Transparency = (hot > 0.25) and 0 or (1 - hot * 4)
        local sp = b.v and b.v.Magnitude or 0
        if not b.rest and sp > 6 and hot > 0.15 then   -- 飞着、烧着：后面拖一道亮线（火光）
          it.tail = it.tail or { shape = "Block", cm = nil, ch = -1 }
          local tp = showPart(it.tail, true)
          local wd = max(base * 0.5, 1.8 * px)
          local len = max(sp * 0.1, 11 * px)
          local dir = b.v / sp
          local back = b.p - dir * (len / 2)
          paint(it.tail, tp, mode, hot * 0.8)
          tp.Size = V(wd, wd, len)
          tp.CFrame = (math.abs(dir.Y) > 0.99) and CFrame.lookAt(back, b.p, V(1, 0, 0)) or CFrame.lookAt(back, b.p)
          tp.Transparency = 0.25
        elseif it.tail then
          showPart(it.tail, false)
        end
      end
    end
    F.stat.hidden = hidden
  end
  F.step = step   -- 测试用

  -- 现在画着的零件（测试用）：{ shape, kind bit 亮点 / bitTail 亮线, p, size, tr, color, cf, mat }
  function F.dump()
    local out = {}
    if not folder then return out end
    local function put(s, kind)
      local p = s and s.part
      if p and p.Parent == folder then
        out[#out + 1] = { shape = s.shape, kind = kind, p = p.CFrame.Position, cf = p.CFrame, size = p.Size, tr = p.Transparency, color = p.Color, mat = p.Material }
      end
    end
    for _, it in ipairs(bits) do
      put(it.head, "bit")
      put(it.tail, "bitTail")
    end
    for _, s2 in ipairs(live) do put(s2, (s2.shape == "Block") and "spark" or "flash") end
    return out
  end
  function F.counts() return #bits, #events, #live end
  function F.clear()   -- 全收掉（换图、测试）
    for _, it in ipairs(bits) do
      give(it.head)
      give(it.tail)
    end
    for _, s2 in ipairs(live) do give(s2) end
    bits, events, live = {}, {}, {}
  end

  if G.frameConn then G.frameConn("FarBoom", function(dt) G.try_(step, dt) end)
  else RunService.RenderStepped:Connect(step) end
  if G.onMap then G.onMap(function() F.clear() end) end
end

return FarBoom
