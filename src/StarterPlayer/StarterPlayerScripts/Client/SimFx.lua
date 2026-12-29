--!optimize 2
-- 全面大战场（客户端）——体积烟火（12-28 第一百一十二包；用户「烟雾和pod做的也不真实」「各个细节在……特效……上和3a差距较大」）
--   微电影里那套流体模拟（CC0 体积爆炸、自己算的残骸黑烟、殉爆火柱；tools/models/fxsheet.py）渲成连续帧，在朝着镜头的广告牌上放：
--   火怎么翻、烟怎么卷、哪面被太阳照亮，都是算出来的，不是一颗颗圆粒子叠的。
--   · 粒子（ParticleEmitter）画不了现场烤的图，BillboardGui 里的 ImageLabel 能画——所以大的几样（落地爆炸、殉爆、烧着的残骸）走这里，火星、碎块、扬尘圈照旧是粒子
--   · 光：战场的钟点是钉死的（太阳高 17.4°）。每种按太阳在镜头背后 / 右边 / 对面各渲了一套，放的时候按镜头方向挑，左边的翻过来用
--   · 两张图交叉淡化着换帧：前一张 1 − k，后一张按「叠起来不透明度不变」配，不会一明一暗地跳
--   数据和真模型一样放在 ServerStorage.Art（fx_<名>），RemoteFunction ArtGet 要；只在能现场烘焙时用，没有的话照旧全是粒子
--   · 坦克开炮（muzzle）：按炮管和视线的夹角渲了三套（炮后面、斜着、正侧面），朝左的翻过来，炮管有仰角就跟着转
--   · 烟幕弹（smoke，第一百一十三包）：炸开、堆成一堵墙的头五秒放一遍，后面那一圈一直翻滚到散；渲了两个模样，几团挨着不会一模一样；镜头钻进烟里换回粒子
--   · 别的坦克身后那条扬尘（trail，第一百一十三包）：跟着车走，按行进方向和视线的夹角挑一套、顺着坡转，车快就长就浓
--   G.simFx.ready(名) / .muzzle(炮口, 方向, 倍数) / .boom(地面点, 火球半径) / .cook(点, 倍数) / .burn(M) / .smoke(点, 半径, 秒) / .trail(视图, 浓淡) / .thermal(开没开热像)
local SimFx = {}

function SimFx.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local Http = game:GetService("HttpService")
  local Lighting = game:GetService("Lighting")
  local Bake = require(RS:WaitForChild("Bake"))
  local Codec = require(RS:WaitForChild("ImgCodec"))
  local V, V2 = Vector3.new, Vector2.new
  local M2S = 2.8          -- 1 米 = 2.8 格
  local A0 = 0.7           -- 交叉淡化按这么浓的烟配
  local MAXN = 26          -- 同时最多放几处（多了返回 nil，照旧用粒子）
  local CAP = { smoke = 24, trail = 14, wash = 6 }   -- 这几样单算
  local cnt = {}
  local GLOW = { boom = { 0.9, 0.2 }, muzzle = { 1.4, 0.08 }, cookoff = { 0.4, 1.5 } }   -- 火刚出来那一下比白还亮（带泛光）：多亮、几秒暗下来
  local sets, live, free = {}, {}, {}
  local S = { why = "没开", live = live }
  G.simFx = S

  local root = Instance.new("Folder")
  root.Name = "SimFx"
  root.Parent = workspace

  ---------------------------------------------------------------- 装数据
  local keep = nil   -- 图都挂一份在角落里（几乎全透明的两个点）：不被卸掉，放的时候马上有
  local function load(name)
    local RF = RS:WaitForChild("ArtGet", 20)
    local raw = RF and RF:InvokeServer("fx_" .. name)
    if typeof(raw) ~= "buffer" or buffer.len(raw) < 16 or buffer.readstring(raw, 0, 3) ~= "FX1" then return "没要到数据" end
    local tick = Bake.ticker(G, 1)
    local nj = buffer.readu32(raw, 3)
    local J = Http:JSONDecode(buffer.readstring(raw, 7, nj))
    local rows = {}
    for a, row in ipairs(J.sheets) do
      rows[a] = {}
      for i, r in ipairs(row) do
        local b = buffer.create(r[2])
        buffer.copy(b, 0, raw, 7 + nj + r[1], r[2])
        local px, w, h = Codec.colorA(Codec.planes(Codec.unzip(b), tick), tick)
        local c = Bake.image(w, h, px)
        if not c then return "烤不成：" .. tostring(Bake.fail) end
        rows[a][i] = c
        if keep then
          local im = Instance.new("ImageLabel")
          im.BackgroundTransparency, im.ImageTransparency = 1, 0.98
          im.Size = UDim2.fromOffset(2, 2)
          im.ImageContent = c
          im.Parent = keep
        end
        task.wait()
      end
    end
    J.rows = rows
    sets[name] = J
    return nil
  end

  ---------------------------------------------------------------- 放
  local function newGui()
    local e = table.remove(free)      -- 广告牌重用，外面拿着的那张表每次都是新的（不然收走以后又被别的特效用上，拿着旧的以为还在）
    if e then return { p = e.p, g = e.g, im = e.im } end
    local p = Instance.new("Part")
    p.Name = "Sim"
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Transparency, p.Size = 1, V(0.2, 0.2, 0.2)
    local g = Instance.new("BillboardGui")
    g.LightInfluence, g.Brightness = 0, 1
    g.AlwaysOnTop, g.ClipsDescendants, g.ResetOnSpawn = false, false, false
    g.MaxDistance = math.huge
    g.Adornee = p
    g.Parent = p
    local im = {}
    for i = 1, 2 do
      local l = Instance.new("ImageLabel")
      l.BackgroundTransparency, l.ImageTransparency = 1, 1
      l.Size = UDim2.fromScale(1, 1)
      l.ZIndex = i
      l.Parent = g
      im[i] = { l = l }
    end
    return { p = p, g = g, im = im }
  end

  local sunT, sunX, sunZ = -99, 0.88, -0.47
  -- 太阳在这一处的哪边（从镜头看过去）→ 用哪一套、翻不翻
  local function side(J, x, z)
    local now = os.clock()
    if now - sunT > 4 then
      sunT = now
      local ok, d = pcall(function() return Lighting:GetSunDirection() end)
      if ok and d and d.X * d.X + d.Z * d.Z > 1e-4 then
        local m = math.sqrt(d.X * d.X + d.Z * d.Z)
        sunX, sunZ = d.X / m, d.Z / m
      end
    end
    local cp = workspace.CurrentCamera.CFrame.Position
    local fx, fz = x - cp.X, z - cp.Z
    local m = math.sqrt(fx * fx + fz * fz)
    if m < 1e-3 then return 1, false end
    fx, fz = fx / m, fz / m
    local a = math.deg(math.atan2(-sunX * fz + sunZ * fx, -(sunX * fx + sunZ * fz)))   -- 0 太阳在镜头背后，90 在右边，180 在对面
    if J.name == "wreck" then   -- 黑烟一律顺着风倒（模拟里往右倒，风往左吹就翻过来）；太阳不在那一边的时候用逆光那套，亮面不会画反
      local w = workspace.GlobalWind
      local wx, wz = w.X, w.Z
      if wx * wx + wz * wz < 0.25 then wx, wz = -0.87, 0.48 end
      local flip = (-fz * wx + fx * wz) < 0
      return ((a < 0) == flip and math.abs(a) < 135) and 1 or 2, flip
    end
    local best, bd = 1, 1e9
    for i, q in ipairs(J.az) do
      local d = math.abs(math.abs(a) - q)
      if d < bd then best, bd = i, d end
    end
    return best, a < 0
  end

  local function setFrame(e, slot, i)
    local q = e.im[slot]
    if q.i == i and q.row == e.row and q.flip == e.flip then return end
    q.i, q.row, q.flip = i, e.row, e.flip
    local J = e.J
    local k = i % J.per
    local c = J.rows[e.row][i // J.per + 1]
    if q.c ~= c then
      q.c = c
      q.l.ImageContent = c
    end
    local w, h = J.cell[1], J.cell[2]
    local x, y = k % J.cols * w, k // J.cols * h
    if e.flip then
      q.l.ImageRectOffset, q.l.ImageRectSize = V2(x + w - 0.5, y + 0.5), V2(1 - w, h - 1)
    else
      q.l.ImageRectOffset, q.l.ImageRectSize = V2(x + 0.5, y + 0.5), V2(w - 1, h - 1)
    end
  end

  -- 放一处：pos 贴地那个点；k 比原来的米制大几倍；o = { speed 快慢, alpha 浓淡, loop 一直放, fadeIn, fadeOut 秒, delay, model 跟着谁没, at() 位置, str() 浓淡 }
  local function play(name, pos, k, o)
    local J = sets[name]
    local grp = CAP[name] and name or ""
    if not J or (cnt[grp] or 0) >= (CAP[name] or MAXN) then return nil end
    cnt[grp] = (cnt[grp] or 0) + 1
    o = o or {}
    local e = newGui()
    e.J, e.name, e.grp, e.o, e.t0, e.k = J, name, grp, o, os.clock() + (o.delay or 0) - (o.skip or 0), k
    e.speed, e.alpha, e.i, e.stopT = o.speed or 1, o.alpha or 1, 0, nil
    e.vofs = 0
    if J.var then e.vofs = (math.random(J.var) - 1) * #J.az end   -- 几个模样里随便挑一个
    if o.row then e.row, e.flip = o.row, o.flip == true else e.row, e.flip = side(J, pos.X, pos.Z) e.row += e.vofs end
    e.sideT = os.clock()
    local W, H = J.box[1] * M2S * k, J.box[2] * M2S * k
    e.g.Size = UDim2.fromScale(W, H)
    e.g.StudsOffsetWorldSpace = V(0, J.lo * M2S * k + H / 2, 0)
    e.g.StudsOffset = V((e.flip and -1 or 1) * (J.cx or 0) * M2S * k, 0, 0)
    e.p.CFrame = CFrame.new(pos)
    for _, q in ipairs(e.im) do q.l.ImageTransparency = 1 q.l.Rotation = 0 q.i = nil end
    e.glow = GLOW[name]
    e.g.Brightness = e.glow and (1 + e.glow[1]) or 1
    e.g.Enabled = true
    e.p.Parent = root
    live[#live + 1] = e
    return e
  end
  S.play = play
  local function drop(n)
    local e = live[n]
    live[n] = live[#live]
    live[#live] = nil
    cnt[e.grp] -= 1
    e.g.Enabled = false
    e.p.Parent = nil
    e.o, e.J = nil, nil
    if #free < 12 then free[#free + 1] = { p = e.p, g = e.g, im = e.im } else e.p:Destroy() end
  end
  S.stop = function(e) if e and e.o and not e.stopT then e.stopT = os.clock() end end

  local thermal = false
  local function step()
    local now = os.clock()
    for n = #live, 1, -1 do
      local e = live[n]
      local J, o = e.J, e.o
      local t = o.clock and o.clock() or (now - e.t0) * e.speed
      if o.model and not o.model.Parent then drop(n)
      elseif t < 0 then   -- 还没到
      elseif not J.loop and not J.lf and t >= J.T then drop(n)
      elseif e.stopT and now - e.stopT > (o.fadeOut or 1.5) then drop(n)
      else
        if o.life and not e.stopT and now - e.t0 > o.life - (o.fadeOut or 1.5) then e.stopT = now end
        local i, k, j
        if J.lf and t >= J.t[J.lf + 1] then   -- 头一段放完了：后面那一圈转着放（慢一点）
          local t0 = J.t[J.lf + 1]
          local f = ((t - t0) * (o.rate or 0.55) + (o.ph or 0)) % (J.T - t0) / (J.T - t0) * (J.n - J.lf)
          i = f // 1
          k = f - i
          i += J.lf
          j = (i + 1 < J.n) and i + 1 or J.lf
        elseif J.loop then
          local f = (t % J.T) / J.T * J.n
          i = f // 1
          k = f - i
        else
          i = e.i
          while i < (J.lf or J.n - 1) - 1 and J.t[i + 2] <= t do i += 1 end
          e.i = i
          k = math.clamp((t - J.t[i + 1]) / (J.t[i + 2] - J.t[i + 1]), 0, 1)
        end
        if o.at then
          local p = o.at()
          if p then e.p.CFrame = CFrame.new(p) end
        end
        if o.upd then o.upd(e, now)
        elseif (J.loop or J.lf) and now - e.sideT > 0.7 then   -- 一直烧着的：镜头绕过去了换一套光
          e.sideT = now
          local p = e.p.Position
          e.row, e.flip = side(J, p.X, p.Z)
          e.row += e.vofs
          e.g.StudsOffset = V((e.flip and -1 or 1) * (J.cx or 0) * M2S * e.k, 0, 0)
        end
        local gl = e.glow
        if gl then
          local b = gl[1] * math.exp(-t / gl[2])
          if b < 0.02 then b, e.glow = 0, nil end
          e.g.Brightness = 1 + b
        end
        -- 两张图轮着当前一帧、后一帧：换帧只换淡完了的那张
        local s0 = i % 2 + 1
        setFrame(e, s0, i)
        setFrame(e, 3 - s0, j or (i + 1) % J.n)
        local a = e.alpha * (o.str and o.str() or 1)
        if o.fadeIn then a *= math.clamp((now - e.t0) / o.fadeIn, 0, 1) end
        if e.stopT then a *= 1 - (now - e.stopT) / (o.fadeOut or 1.5)
        elseif not J.loop and not J.lf then a *= math.clamp((J.T - t) / (J.T * (o.tail or 0.22)), 0, 1) end   -- 最后两成淡掉
        if thermal and o.hideHot then a = 0 end
        local x = 1 - k
        local A = math.max(A0 * a, 0.01)
        local y = (1 - (1 - A) / (1 - x * A)) / A      -- 两张叠起来正好是 A，淡出的时候也不闪
        e.im[s0].l.ImageTransparency = 1 - x * a
        e.im[3 - s0].l.ImageTransparency = 1 - y * a
      end
    end
  end

  ---------------------------------------------------------------- 给别的模块用的
  function S.ready(name) return sets[name] ~= nil and G.lightKey == "hoggar" end
  -- 落地爆炸：R 火球半径（格）。模拟里火球最宽时约 9 米
  function S.boom(p, R, o)
    if not S.ready("boom") then return nil end
    local k = R * 2 / (9 * M2S)
    o = o or {}
    o.speed = o.speed or math.clamp(1 / math.sqrt(math.max(k, 0.2)), 0.55, 1.5)   -- 大的慢、小的快
    return play("boom", p, k, o)
  end
  -- 按「方向和视线的夹角」渲的（炮口焰、扬尘）：P 原点、dir 朝哪 → 第几套、翻不翻、画面里斜多少（弧度，逆时针）、方向在画面里占几成
  local function aim(J, P, dir)
    local cam = workspace.CurrentCamera.CFrame
    local f = P - cam.Position
    if f.Magnitude < 0.5 then return nil end
    f = f.Unit
    local a = math.deg(math.acos(math.abs(math.clamp(dir:Dot(f), -1, 1))))
    local best, bd = 1, 1e9
    for i, q in ipairs(J.az) do
      local d = math.abs(a - q)
      if d < bd then best, bd = i, d end
    end
    local sv = math.sin(math.rad(J.az[best]))
    local dx, dy = dir:Dot(cam.RightVector), dir:Dot(cam.UpVector)
    local flip = dx < 0
    local s = flip and -1 or 1
    return best, flip, math.clamp(math.atan2(dy, math.max(math.abs(dx), 0.05)) * sv * s, -0.7, 0.7), sv * s
  end
  -- 坦克开炮：M 炮口、dir 炮管朝哪、k 大小（120 毫米 = 1）
  function S.muzzle(M, dir, k, o)
    if not S.ready("muzzle") then return nil end
    local J = sets.muzzle
    local row, flip, rho, sv = aim(J, M, dir)
    if not row then return nil end
    o = o or {}
    o.row, o.flip, o.fadeIn, o.tail = row, flip, o.fadeIn or 0.02, 0.35
    local e = play("muzzle", M, k, o)
    if not e then return nil end
    local ox, oy = J.cx * sv, J.lo + J.box[2] / 2 - 2.15                -- 画面正中离炮口多远（米；模拟里炮口离地 2.15 米）
    local cr, sr = math.cos(rho), math.sin(rho)
    e.g.StudsOffsetWorldSpace = Vector3.zero
    e.g.StudsOffset = V((ox * cr - oy * sr) * M2S * k, (ox * sr + oy * cr) * M2S * k, 0)
    for _, q in ipairs(e.im) do q.l.Rotation = -math.deg(rho) end
    return e
  end
  -- 导弹、火箭弹发射：箱尾喷出来的燃气打在地上，灰烟和沙尘往车后滚（炮口焰那套跳过前面的火）。p 箱尾下面的地面、back 往后的方向
  function S.launch(p, back, k)
    local b = V(back.X, 0, back.Z)
    if b.Magnitude < 0.2 then return nil end
    return S.muzzle(p + V(0, 2.15 * M2S * k, 0), b.Unit, k, { skip = 0.2, fadeIn = 0.3, speed = 0.8 })
  end
  -- 布景里一直烧着的残骸（Scars.lua）：str() 浓淡
  function S.hulk(p, k, str)
    if not S.ready("wreck") then return nil end
    return play("wreck", p, k, { loop = true, fadeIn = 1, fadeOut = 1, hideHot = true, str = str })
  end
  function S.cook(p, k, o)
    if not S.ready("cookoff") then return nil end
    return play("cookoff", p, k, o or { fadeIn = 0.15 })
  end
  -- 烟幕弹的一团：r 半径（格）、life 秒。模拟里那团约 14 米宽
  function S.smoke(p, r, life)
    if not S.ready("smoke") then return nil end
    local k = r * 2 / (14 * M2S) * (0.94 + math.random() * 0.12)
    local e
    e = play("smoke", p, k, { life = life, rate = 0.5 + math.random() * 0.12, ph = math.random() * 4, fadeOut = 7, str = function()   -- 镜头钻进烟里：这一张淡掉（CmFx.lua 那边粒子顶上）
      local d = (workspace.CurrentCamera.CFrame.Position - p).Magnitude
      return math.clamp((d / r - 1) / 0.6, 0, 1)
    end })
    return e
  end
  -- 别的坦克身后那条扬尘：want 浓淡（0～1，VehFx.lua 每秒给十次）
  local tr = setmetatable({}, { __mode = "k" })
  function S.trail(v, want)
    local q = tr[v]
    if want <= 0.02 or not v.hullF then
      if q then q.want = 0 end
      return q ~= nil and q.e.o ~= nil
    end
    if q and q.e.o then q.want = want return true end
    if not S.ready("trail") then return false end
    local J = sets.trail
    q = { want = want, a = 0, ph = math.random() * 2 }
    local last = os.clock()
    local e = play("trail", v.hullF.Position, 1, { row = 1, hideHot = true, clock = function() return q.ph end, model = v.M and v.M.model or nil, str = function() return q.a end, upd = function(e, now)
      local dt = math.min(now - last, 0.1)
      last = now
      q.a += math.clamp(q.want - q.a, -dt * 0.6, dt * 0.6)
      if q.want <= 0 and q.a <= 0.01 and not e.stopT then e.stopT = now - 1.5 return end
      local cf, d = v.hullF, v.def
      if not cf or not d then return end
      local sp = v.speed or 0
      local dir = cf.LookVector * ((sp < 0) and -1 or 1)
      q.ph += dt * math.clamp(math.abs(sp) / (9 * M2S), 0.5, 2.2)      -- 车快，尘往后跑得也快
      local base = cf.Position - cf.UpVector * (d.H * 0.5)
      local row, flip, rho, sv = aim(J, base, dir)
      if not row then return end
      e.row, e.flip = row, flip
      local P = base - dir * (6 * M2S)       -- 广告牌往车后挪一点：迎面来的车挡在尘前面，背过去的尘挡在车前面
      e.p.CFrame = CFrame.new(P)
      local W = d.W / (3.4 * M2S)            -- 99A 宽 3.4 米
      local kk = math.clamp(W, 0.6, 1.3) * (0.75 + 0.35 * math.clamp(math.abs(sp) / 40, 0, 1))
      if math.abs(kk - e.k) > 0.03 then
        e.k = kk
        e.g.Size = UDim2.fromScale(J.box[1] * M2S * kk, J.box[2] * M2S * kk)
      end
      local ox, oy = (J.cx * kk + 6) * sv, (J.lo + J.box[2] / 2) * kk
      local cr, sr = math.cos(rho), math.sin(rho)
      e.g.StudsOffsetWorldSpace = Vector3.zero
      e.g.StudsOffset = V((ox * cr - oy * sr) * M2S, (ox * sr + oy * cr) * M2S, 0)
      local deg = -math.deg(rho)
      for _, l in ipairs(e.im) do if math.abs(l.l.Rotation - deg) > 0.15 then l.l.Rotation = deg end end
    end })
    if not e then return false end
    q.e = e
    tr[v] = q
    return true
  end
  -- 直升机贴着沙地悬停吹起来的一圈：W 那副旋翼的表（Fly.lua），want 浓淡，p 桨盘正下方的地面，r 桨盘半径（格）
  function S.wash(W, want, p, r)
    local q = tr[W]
    if want <= 0.02 then
      if q then q.want = 0 end
      return q ~= nil and q.e.o ~= nil
    end
    if q and q.e.o then q.want, q.p = want, p return true end
    if not S.ready("wash") then return false end
    q = { want = want, a = 0, p = p }
    local last = os.clock()
    local e = play("wash", p, math.clamp(r / (5.6 * M2S), 0.6, 1.4), { hideHot = true, model = W.part, at = function() return q.p end, str = function()
      local now = os.clock()
      local dt = math.min(now - last, 0.1)
      last = now
      q.a += math.clamp(q.want - q.a, -dt * 0.7, dt * 0.7)
      if q.want <= 0 and q.a <= 0.01 and not q.e.stopT then q.e.stopT = now - 1.5 end
      return q.a
    end })
    if not e then return false end
    q.e = e
    tr[W] = q
    return true
  end
  -- 烧着的残骸：顶替车模上那几个火、烟的发射器（它们的 Rate 照旧由 View.lua 按烧了多久调，这里拿来当浓淡）
  function S.burn(M, k)
    if M.simBurn or not S.ready("wreck") or not M.model or not M.fire or not M.fire.Parent then return nil end
    local host = M.fire.Parent
    local function at()
      local cf = host:IsA("Attachment") and host.WorldCFrame or host.CFrame
      return cf.Position - V(0, 1.3 * M2S * (k or 1), 0)   -- 模拟里火从离地 1.3 米的车体上烧起
    end
    local R0 = G.wreckBurnRates and G.wreckBurnRates.black and G.wreckBurnRates.black[1] or 10
    local e = play("wreck", at(), k or 1, { loop = true, fadeIn = 1.2, fadeOut = 3, model = M.model, hideHot = true, at = at,
      str = function() return math.clamp(0.25 + 0.75 * ((M.blackRate or R0) / math.max(R0, 1)), 0, 1) end })
    if not e then return nil end
    M.simBurn = e
    for _, pe in ipairs({ M.fire, M.black, M.blackN or false }) do if pe then pe.Enabled = false end end
    return e
  end
  -- 热像里：烧着的残骸换回粒子那一套（那边专门给热像调过颜色）
  function S.thermal(on)
    on = on and true or false
    if on == thermal then return end
    thermal = on
    for _, v in pairs(G.views or {}) do
      local M = v.M
      if M and M.simBurn then
        for _, pe in ipairs({ M.fire or false, M.black or false, M.blackN or false }) do if pe then pe.Enabled = on end end
      end
    end
  end
  S.count = function() return #live end

  local begun = false
  local function go()
    if begun or workspace:GetAttribute("BakeArt") ~= true then return end
    begun = true
    if G.frameConn then G.frameConn("simFx", step) else game:GetService("RunService").RenderStepped:Connect(step) end
    task.spawn(function()
      local pg = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui", 30)
      if pg then
        keep = Instance.new("ScreenGui")
        keep.Name, keep.ResetOnSpawn, keep.DisplayOrder = "SimFxKeep", false, -1000
        keep.Parent = pg
      end
      S.why = "在装"
      -- 天空、沙丘、石头先（BakeArt.lua），这里最后
      local t0 = os.clock()
      while G.bakeArt and G.bakeArt.busy and os.clock() - t0 < 60 do task.wait(0.5) end
      for _, nm in ipairs({ "muzzle", "boom", "wreck", "cookoff", "smoke", "trail", "wash" }) do
        local ok, why = pcall(load, nm)
        if not ok or why then
          S.why = nm .. "：" .. tostring(why)
          warn("[全面大战场] 体积烟火 " .. S.why .. "（照旧用粒子）")
          return
        end
      end
      S.why = "好了"
    end)
  end
  go()
  workspace:GetAttributeChangedSignal("BakeArt"):Connect(go)
end

return SimFx
