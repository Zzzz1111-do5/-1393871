--!native
--!optimize 2
-- 全面大战场（客户端）——微电影里的炮长镜（12-27 用户「把宣传片的画质和开镜准心在游戏里实现」；宣传片 = 微电影第四个镜头，tools/film/fx.py 的 ui_s04）
--   GunSight.lua 建它、每帧调（分划是 SightDefs 的 film 那一家）；尺寸在 SightDefs.FILM。画的东西：
--   · 圆形目镜：外面近黑，里面往边上平滑变暗，镜片边上一道很淡的冷光、一道更淡的暖光
--   · 荧光绿细线（1 像素；大屏上中心那几短截 2 像素），底下垫一层很淡的黑影——亮沙地上也看得清
--   · 中心一个点 + 左右两短横 + 下面一短竖；横的密位尺真按现在的视场画，格子疏密跟着倍率挑；
--     下面一列是这一发弹的距离横杠（装定了距离整列往上挪，同战雷那把尺）
--   · 目镜外的黑边：左边方位 / 俯仰 / 倍率 / 光电通道 / 稳定，右边测距 / 弹种 / 待发——全是真读数
--   · 打激光：数字跳一下再定住、中心一个圈、右边亮「激光」；打在车上：四个角收拢框住它写「目标」，两秒多自己淡掉
--     （只框你刚量过距离的、或者自动跟踪锁着的那辆，不是透视）；换倍率：一下就到，画面糊 0.16 秒再清楚
local FilmSight = {}

-- C：{ G, SD, cam, root 镜里读数那一层, vroot 暗角那一层（垫在界面下面）, vig 十六块渐变, RC 静的画布, DC 每帧的画布, cur GunSight 的状态 }
function FilmSight.new(C)
  local G, SD, cam, RC, DC, cur = C.G, C.SD, C.cam, C.RC, C.DC, C.cur
  local W = SD.FILM
  local V2, UD2, RGB = Vector2.new, UDim2.new, Color3.fromRGB
  local BLACK = Color3.new(0, 0, 0)
  local MONO, SANS = Enum.Font.RobotoMono, Enum.Font.Roboto
  local floor, max, min, clamp = math.floor, math.max, math.min, math.clamp
  local o = { col = RGB(W.col[1], W.col[2], W.col[3]) }

  local function scaleOf(vp) return min(vp.X / 1920, vp.Y / 1080) end
  local function eyeR(vp) return min(vp.Y * W.R.h, vp.X * W.R.w) end
  o.scaleOf, o.eyeR = scaleOf, eyeR

  ---------------------------------------------------------------- 目镜（暗角那一层）
  local eyeF = Instance.new("Frame")
  eyeF.Name = "FilmEye"
  eyeF.BackgroundTransparency = 1
  eyeF.Size = UDim2.fromScale(1, 1)
  eyeF.ZIndex = 5
  eyeF.Visible = false
  eyeF.Parent = C.vroot
  local function ring(name, col, tr, parent, z)
    local f = Instance.new("Frame")
    f.Name = name
    f.BackgroundTransparency = 1
    f.AnchorPoint = V2(0.5, 0.5)
    f.Position = UDim2.fromScale(0.5, 0.5)
    f.ZIndex = z or 5
    f.Parent = parent
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = f
    local s = Instance.new("UIStroke")
    s.Color, s.Transparency = col, tr
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = f
    return { f = f, s = s }
  end
  local DARK = RGB(W.dark[1], W.dark[2], W.dark[3])
  -- 镜片边上的反光：冷的在外、暖的在里，各两道宽窄叠着（中间亮、两边淡：片子里是高斯的一圈，量过 (54,58,61) → (61,70,77)）
  local RIM = { { ring("RimCool", RGB(112, 166, 203), 0.945, eyeF), 10, 8 }, { ring("RimCool", RGB(112, 166, 203), 0.925, eyeF), 8.5, 5 },
    { ring("RimWarm", RGB(234, 156, 87), 0.965, eyeF), 14.5, 7 }, { ring("RimWarm", RGB(234, 156, 87), 0.965, eyeF), 12.8, 3.6 } }   -- { 圈, 里边离镜筒多远, 多宽 }
  -- 镜筒的边：八个像素里由淡到黑（四道两像素的圈，浓淡按 S 形，够窄、看不出一道道），再外面全黑
  local SOFT = {}
  for i, a in ipairs({ 0.05, 0.32, 0.68, 0.95 }) do SOFT[i] = ring("Soft", DARK, 1 - a, eyeF) end
  local EYE = ring("Eye", DARK, 0, eyeF)

  -- 里面的变暗：十六块转了角度的长方形，每块一条从里往外的线性渐变（同 GunSight.layoutVig，那种渐变真机上是平滑的）
  function o.eye(vp)
    local R, hd = eyeR(vp), 0.5 * math.sqrt(vp.X * vp.X + vp.Y * vp.Y)
    local k = scaleOf(vp)
    local a, b = R * W.vig.x0, R * W.vig.x1
    local xEnd = hd * 1.3
    local w, h = xEnd - a, hd * 2.8
    local tb = (b - a) / w
    local kp = {}
    for i = 0, 6 do
      local u = i / 6
      kp[#kp + 1] = NumberSequenceKeypoint.new(tb * u, 1 - W.vig.A * (u * u * (3 - 2 * u)) ^ W.vig.q)
    end
    kp[#kp + 1] = NumberSequenceKeypoint.new(1, 1 - W.vig.A)
    local seq = NumberSequence.new(kp)
    local n = #C.vig
    for i, v in ipairs(C.vig) do
      local th = (i - 1) * 2 * math.pi / n
      local c = (a + xEnd) / 2
      v.f.Size = UDim2.fromOffset(w, h)
      v.f.Position = UD2(0.5, math.cos(th) * c, 0.5, math.sin(th) * c)
      v.f.Rotation = math.deg(th)
      v.g.Transparency = seq
      v.f.Visible = true
    end
    local st = max(1, floor(2 * k + 0.5))
    local D = floor(R + 1.5 * st + 0.5) * 2   -- 渐黑那一圈跨在镜筒半径上：里面 2.5 份、外面 1.5 份
    EYE.f.Size, EYE.s.Thickness = UDim2.fromOffset(D, D), max(1600, floor(hd * 1.6))
    for i, r in ipairs(SOFT) do   -- 第四圈贴着镜筒、最黑；往里一圈比一圈淡
      local d = D - (5 - i) * 2 * st
      r.f.Size, r.s.Thickness = UDim2.fromOffset(d, d), st
    end
    for _, r in ipairs(RIM) do
      local d = 2 * floor(R - r[2] * k + 0.5)
      r[1].f.Size, r[1].s.Thickness = UDim2.fromOffset(d, d), max(1, r[3] * k)
    end
    eyeF.Visible = true
    o.R = R
    return { a, R }
  end

  ---------------------------------------------------------------- 两边的读数（界面那一层，写在目镜外的黑边上）
  local colF = Instance.new("Frame")
  colF.Name = "FilmRead"
  colF.BackgroundTransparency = 1
  colF.Size = UDim2.fromScale(1, 1)
  colF.ZIndex = 7
  colF.Visible = false
  colF.Parent = C.root
  local function txt(name, right, font)
    local t = Instance.new("TextLabel")
    t.Name = name
    t.BackgroundTransparency = 1
    t.Font = font
    t.Text = ""
    t.AnchorPoint = V2(right and 1 or 0, 0.5)
    t.TextXAlignment = right and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
    t.ZIndex = 7
    t.TextStrokeTransparency = 0.9   -- 荧光屏那一点点晕
    t.Parent = colF
    return { t = t, right = right, a = 1 }
  end
  local ROW = {
    { lab = txt("AzL", false, SANS), val = txt("Az", false, MONO) },
    { lab = txt("ElL", false, SANS), val = txt("El", false, MONO) },
    { lab = txt("MagL", false, SANS), val = txt("Mag", false, MONO) },
  }
  local OPT, STAB = txt("Optic", false, SANS), txt("Stab", false, SANS)
  local RNG = { lab = txt("RangeL", true, SANS), val = txt("Range", true, MONO) }
  local AMMO = { lab = txt("AmmoL", true, SANS), val = txt("Ammo", true, SANS) }
  local RDY = { lab = txt("ReadyL", true, SANS), val = txt("Ready", true, SANS), num = txt("ReadyS", true, MONO) }
  local LASER = txt("Laser", true, SANS)
  o.row, o.opt, o.stab, o.rng, o.ammo, o.rdy, o.laser = ROW, OPT, STAB, RNG, AMMO, RDY, LASER   -- 测试看
  -- 中心：一个圆点；打激光时一个圈
  local DOT = Instance.new("Frame")
  DOT.Name = "FilmDot"
  DOT.BorderSizePixel = 0
  DOT.AnchorPoint = V2(0.5, 0.5)
  DOT.Position = UDim2.fromScale(0.5, 0.5)
  DOT.ZIndex = 7
  DOT.Parent = colF
  do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = DOT
  end
  local RING = ring("FilmLaser", o.col, 0.1, colF, 7)
  RING.f.Visible = false
  o.dot, o.ring = DOT, RING.f

  local function setText(L, s, tr)
    if L.s ~= s then L.s = s L.t.Text = s end
    tr = floor((tr or 0) * 50 + 0.5) / 50
    if L.tr ~= tr then
      L.tr = tr
      L.t.TextTransparency = tr
      L.t.TextStrokeTransparency = 0.9 + 0.1 * tr
    end
  end
  local function setVis(L, on)
    if L.on ~= on then L.on = on L.t.Visible = on end
  end
  local placed = nil
  local function place(vp)
    local key = vp.X .. "x" .. vp.Y
    if placed == key then return end
    placed = key
    local k, R = scaleOf(vp), eyeR(vp)
    local x = min(R * W.colX, vp.X / 2 - 14)
    local labS, valS, wordS, tagS = max(12, floor(W.lab * k + 0.5)), max(17, floor(W.val * k + 0.5)), max(16, floor(W.word * k + 0.5)), max(14, floor(W.tag * k + 0.5))
    local wide = floor(260 * max(k, 0.7))
    local function put(L, y, size)
      L.t.TextSize = size
      L.t.Size = UDim2.fromOffset(wide, size + 4)
      L.t.Position = UD2(0.5, floor((L.right and x or -x) + 0.5), 0.5, floor(y + 0.5))
    end
    local gap = max(34 * k, labS * 0.5 + valS * 0.5 + 5)   -- 标签到下面那个数
    o.rowY = {}
    for i = 1, 3 do
      local y = W.row[i] * k - labS * 0.4
      put(ROW[i].lab, y, labS)
      put(ROW[i].val, y + gap - 4 * k, valS)
      local r = ({ RNG, AMMO, RDY })[i]
      put(r.lab, y, labS)
      put(r.val, y + gap - 4 * k, (r == RNG) and valS or wordS)
      if r.num then put(r.num, y + gap - 4 * k, valS) end
      o.rowY[i] = y - labS * 0.6   -- 这一行的顶（离中心）：击中画面盖到它就让开
    end
    put(OPT, W.row[4] * k - tagS * 0.35, tagS)
    put(STAB, max(W.row[5] * k, W.row[4] * k + tagS + 6) - tagS * 0.35, tagS)
    put(LASER, W.row[4] * k - tagS * 0.35, tagS)
    local d = (k >= 0.75) and 4 or 2
    DOT.Size = UDim2.fromOffset(d, d)
    local rd = floor(W.ring * k * 2 + 0.5)
    RING.f.Size, RING.s.Thickness = UDim2.fromOffset(rd, rd), max(1, 1.5 * k)
  end

  function o.color(col, tr)   -- 分划颜色、亮度变了（GunSight.mode）
    o.now, o.tr = col, tr
    for _, L in ipairs({ ROW[1].lab, ROW[1].val, ROW[2].lab, ROW[2].val, ROW[3].lab, ROW[3].val, OPT, STAB, RNG.lab, RNG.val, AMMO.lab, AMMO.val, RDY.lab, RDY.val, RDY.num, LASER }) do
      L.t.TextColor3, L.t.TextStrokeColor3 = col, col
    end
    DOT.BackgroundColor3, DOT.BackgroundTransparency = col, tr
    RING.s.Color = col
  end

  ---------------------------------------------------------------- 静的分划（视场、弹种、装定距离变了才重画）
  function o.draw(P, lad)
    local k, R, m = scaleOf(P.vp), eyeR(P.vp), P.m
    local col, base = cur.col, cur.tr
    local w2 = (k >= 0.9) and 2 or 1
    local t, big = SD.filmTicks(m(1), max(6, 9 * k))
    local x0, x1 = W.scale[1] * k, W.scale[2] * k
    local numS = max(10, floor(W.num * k + 0.5))
    RC.begin()
    RC.font = MONO
    o.nums, o.drops = {}, {}
    -- 距离横杠隔几格画一根：两根之间至少这么多像素
    local stride = 1
    if lad and lad[2] then
      local px = math.abs(m(lad[2].y) - m(lad[1].y))
      for _, n in ipairs({ 1, 2, 4, 10, 20 }) do
        stride = n
        if px * n >= max(5, 7 * k) then break end
      end
    end
    for pass = 1, 2 do   -- 先画一遍黑影、再画线（一根一根地画，影子会盖住先画的线）
      local function L(ax, ay, bx, by, w, a)
        if pass == 1 then
          RC.col, RC.tr = BLACK, 1 - (1 - base) * 0.26 * a
          RC.line(ax, ay, bx, by, w + 2)
        else
          RC.col, RC.tr = col, 1 - (1 - base) * a
          RC.line(ax, ay, bx, by, w)
        end
      end
      for s = -1, 1, 2 do
        L(s * W.bar[1] * k, 0, s * W.bar[2] * k, 0, w2, 1)
        L(s * x0, 0, s * x1, 0, 1, 0.75)
      end
      L(0, W.vbar[1] * k, 0, W.vbar[2] * k, w2, 1)
      local n = 1
      while m(n * t) < x1 do
        local x = m(n * t)
        if x > x0 then
          local isBig = n % big == 0
          local h = (isBig and W.tick[1] or W.tick[2]) * k
          for s = -1, 1, 2 do
            L(s * x, -h, s * x, h * W.tick[3], 1, 0.85)
            if isBig and pass == 2 and m(big * t) >= numS * 2 then
              RC.col, RC.tr = col, 1 - (1 - base) * 0.7
              RC.text(s * x, W.numY * k, string.format("%g", n * t), numS)
              if s == 1 then o.nums[#o.nums + 1] = n * t end
            end
          end
        end
        n += 1
      end
      -- 下面一列：这一发弹在各距离上落下去多少（每 200 米一根的倍数；宽的那根右边写百米数）
      for _, it in ipairs(lad or {}) do
        local y = m(it.y)
        if y > R * 0.8 then break end
        local idx = floor(it.r / 200 + 0.5)
        if y >= max(8, 10 * k) and idx % stride == 0 then
          local major = idx % (2 * stride) == 0
          local h = (major and W.drop[1] or W.drop[2]) * k
          if y > (W.vbar[1] - 5) * k and y < (W.vbar[2] + 4) * k then   -- 和中心那根短竖叠在一起的：中间断开，只留两边
            for s = -1, 1, 2 do L(s * max(3, 3.5 * k), y, s * h, y, 1, 0.75) end
          else
            L(-h, y, h, y, 1, 0.75)
          end
          if major and pass == 2 then
            local last = o.drops[#o.drops]
            if not last or y - last.y >= numS * 0.95 then
              RC.col, RC.tr = col, 1 - (1 - base) * 0.6
              RC.text(h + 5, y, tostring(floor(it.r / 100 + 0.5)), numS - 1, 0)
              o.drops[#o.drops + 1] = { r = it.r, y = y }
            end
          end
        end
      end
    end
    RC.col, RC.tr = col, base
    RC.finish()
  end

  ---------------------------------------------------------------- 每帧
  local AMMO_N = { ap = { "穿甲弹", "AP" }, heat = { "破甲弹", "HEAT" }, mpat = { "多用途弹", "HEAT-MP" }, he = { "榴弹", "HE" }, can = { "霰弹", "CANISTER" },
    jet = { "射流弹", "HEAT" }, atgm = { "炮射导弹", "ATGM" }, belt = { "机炮弹", "AUTOCANNON" }, smoke = { "烟幕弹", "SMOKE" } }
  local OPT_N = { day = { "昼光", "DAY" }, nv = { "微光", "NV" }, ir = { "红外", "IR" }, whot = { "白热", "WHOT" }, bhot = { "黑热", "BHOT" } }
  local function two(t) return G.L(t[1], t[2]) end
  local function ss(u) u = clamp(u, 0, 1) return u * u * (3 - 2 * u) end

  -- 顶上比分条的暗底：镜子里那一片本来就压暗了，再垫一条会露出一道硬边——开镜时只留数字和线
  local band, bandT = nil, nil
  function o.scoreBand(off)
    local b = G.scoreBar
    if not b then return end
    if off then
      if band ~= b then band, bandT = b, b.BackgroundTransparency end
      if b.BackgroundTransparency ~= 1 then b.BackgroundTransparency = 1 end
    elseif band then
      band.BackgroundTransparency = bandT
      band = nil
    end
  end

  function o.step(st, info, P, now)
    if not colF.Visible then colF.Visible = true end
    o.scoreBand(true)
    place(P.vp)
    local k = scaleOf(P.vp)
    local f = info.fcs or {}
    local vis = 1 - (cur.symTr or 0)                 -- 符号亮度旋钮
    local function T(a) return 1 - vis * a end
    -- 左边：方位、俯仰、倍率、光电通道、稳定
    setText(ROW[1].lab, G.L("方位", "AZIMUTH"), T(0.62))
    setText(ROW[1].val, string.format("%05.1f°", SD.heading(info.yaw or 0) % 360), T(1))
    setText(ROW[2].lab, G.L("俯仰", "ELEVATION"), T(0.62))
    setText(ROW[2].val, string.format("%+05.2f°", math.deg(info.pitch or 0)), T(1))
    setText(ROW[3].lab, G.L("倍率", "ZOOM"), T(0.62))
    setText(ROW[3].val, "×" .. string.format("%g", floor(SD.magOf(info.fovT or cam.FieldOfView) * 10 + 0.5) / 10), T(1))
    setText(OPT, two(OPT_N[cur.mode] or OPT_N.day), T(0.9))
    local jolt = cur.fireSeen and (now - cur.fireSeen) < 0.55 and floor(now * 24) % 3 == 0   -- 开炮那一震：稳定灯闪几下
    setText(STAB, (info.stab ~= false) and G.L("稳定", "STAB") or G.L("稳定 关", "STAB OFF"), T((info.stab == false or jolt) and 0.4 or 0.9))
    -- 右边：测距（打激光的头 0.17 秒数字在跳）、弹种、待发
    local lased = f.laseT and not f.man and not f.est and (now - f.laseT) or 99
    local run = f.estimating == true or lased < 0.17
    local flash = f.estimating == true or lased < 0.24
    local rs
    if run then rs = string.format("%04d", math.random(300, 3900))
    elseif f.R and f.R > 0 then rs = string.format("%04d", f.R)
    else rs = "----" end
    setText(RNG.lab, f.man and G.L("装定  米", "SET  m") or (f.est and G.L("估距  米", "EST  m") or G.L("测距  米", "RANGE  m")), T(0.62))
    setText(RNG.val, rs, T((run or (f.R and f.R > 0)) and 1 or 0.55))
    local am = info.am
    setText(AMMO.lab, G.L("弹种", "AMMO"), T(0.62))
    setText(AMMO.val, am and two(AMMO_N[am.cls or ""] or { am.sym or "", am.sym or "" }) or "", T(1))
    local left = info.relLeft or 0
    local ready = info.ready ~= false and not info.empty
    setText(RDY.lab, (ready or info.empty) and G.L("待发", "GUN") or G.L("装填  秒", "LOADING  s"), T(0.62))
    setText(RDY.val, info.empty and G.L("无弹", "EMPTY") or G.L("就绪", "READY"), T(info.empty and 0.55 or 1))
    setText(RDY.num, string.format("%.1f", max(left, 0)), T(0.9))
    setText(LASER, G.L("激光", "LASER"), T(1))
    -- 右上角的击中画面（WtHud）压过来时，被它盖住的那几行让开
    local cover = -1e9
    local hw = G.wtHitWin
    if hw and hw.Visible then cover = hw.Position.Y.Offset + 300 - P.hh end
    local rows = o.rowY
    local v1, v2, v3 = rows[1] > cover, rows[2] > cover and am ~= nil, rows[3] > cover
    setVis(RNG.lab, v1 and am ~= nil) setVis(RNG.val, v1 and am ~= nil)
    setVis(AMMO.lab, v2) setVis(AMMO.val, v2)
    setVis(RDY.lab, v3)
    setVis(RDY.val, v3 and (ready or info.empty == true))
    setVis(RDY.num, v3 and not ready and not info.empty)
    setVis(LASER, flash)
    if RING.f.Visible ~= flash then RING.f.Visible = flash end
    -- 炮管实际指着哪（机炮、机枪：炮塔还没转过来时一个小十字追着走）
    DC.col, DC.tr = cur.col, cur.tr
    if info.markPt and not info.markMouse then
      local sp, on = cam:WorldToViewportPoint(info.markPt)
      if on then
        local dx, dy = sp.X - P.hw, sp.Y - P.hh
        if dx * dx + dy * dy > 16 then
          DC.line(dx - 8, dy, dx - 3, dy, 1) DC.line(dx + 3, dy, dx + 8, dy, 1)
          DC.line(dx, dy - 8, dx, dy - 3, 1) DC.line(dx, dy + 3, dx, dy + 8, 1)
        end
      end
    end
    -- 目标框：自动跟踪锁着的那辆，或者刚打过激光的那辆（两秒六，最后半秒淡掉）
    local tm, t0, fade = nil, nil, 1
    if info.trk and info.trk.Parent then
      if o.trk ~= info.trk then o.trk, o.trkT = info.trk, now end
      tm, t0 = info.trk, o.trkT
    else
      o.trk = nil
      local b = f.box
      if b and b.m and b.m.Parent and now - b.t < 2.6 then tm, t0, fade = b.m, b.t, clamp((2.6 - (now - b.t)) / 0.5, 0, 1) end
    end
    o.boxed = nil
    if tm then
      -- 车在哪：每帧摆好的那个（View 的 v.cf，跟画面里的车一致）；没有就实体的 Root
      local v = G.views and G.views[tm]
      local pv = v and typeof(v.cf) == "CFrame" and v.cf or nil
      if not pv then
        local root = tm:FindFirstChild("Root")
        pv = root and root:IsA("BasePart") and root.CFrame or tm:GetPivot()
      end
      local sp, on = cam:WorldToViewportPoint(pv.Position)
      if on and sp.Z > 1 then
        local d = v and v.def
        local L, Wd, H = d and d.L or 18, d and d.W or 9, d and d.H or 6
        local to = (pv.Position - cam.CFrame.Position)
        to = Vector3.new(to.X, 0, to.Z)
        local cs = (to.Magnitude > 1e-3) and math.abs(pv.LookVector:Dot(to.Unit)) or 1
        local q = ss((now - t0) / 0.22)
        local kk = W.box.from - (W.box.from - 1) * q
        local bw = (0.5 * (L * math.sqrt(max(0, 1 - cs * cs)) + Wd * cs) / sp.Z * P.F + W.box.mx * k) * kk
        local bh = (0.5 * H / sp.Z * P.F + W.box.my * k) * kk
        local e = W.box.arm * k
        local w2 = (k >= 0.9) and 2 or 1
        local bx, by = sp.X - P.hw, sp.Y - P.hh
        DC.tr = 1 - (1 - cur.tr) * q * fade
        for sx = -1, 1, 2 do
          for sy = -1, 1, 2 do
            DC.line(bx + sx * bw, by + sy * bh, bx + sx * (bw - e), by + sy * bh, w2)
            DC.line(bx + sx * bw, by + sy * bh, bx + sx * bw, by + sy * (bh - e), w2)
          end
        end
        DC.font = SANS
        DC.text(bx + bw + 10 * k, by - bh + 7 * k, G.L("目标", "TARGET"), max(13, floor(19 * k + 0.5)), 0)
        DC.font = nil
        o.boxed = { m = tm, x = bx, y = by, w = bw, h = bh }
      end
    end
  end

  function o.hide()   -- 换成别的分划（防空镜、"wt" / "real"）
    if colF.Visible then colF.Visible = false end
    if eyeF.Visible then eyeF.Visible = false end
    o.scoreBand(false)
  end
  o.color(o.col, 0)
  return o
end

return FilmSight
