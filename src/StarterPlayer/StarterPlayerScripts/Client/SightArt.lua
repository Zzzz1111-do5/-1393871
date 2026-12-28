--!native
--!optimize 2
-- 全面大战场（客户端）——真坦克炮长镜里看见的东西（用户 12-27：「瞄准镜需要改」「瞄准镜不够拟真硬核感」）。GunSight.lua 建它、每帧调。
--   哪辆车是哪种镜子、弹种代号怎么写在 ReplicatedStorage/SightDefs.lua（S.REAL、S.LETTER），这里只管画：
--   · 分划：一像素的细线、字形画的尖角（Λ 字：斜线是光滑的，转过角度的细方块在真机上全是锯齿），刻的数用细窄体
--   · 会动的都是整块动：距离表（苏式，跟着装定的距离往下滑）、下降表尺（往上滑）、距离盘（T-72，绕屏幕外面的圆心转）、
--     距离环（德国二战，绕镜子中心转）。装定的距离一变，表、盘、读数一起走到新的位置（约三分之一秒）
--   · 镜子下沿那条黑的：待发灯 + 数码管（有激光测距的）或者滚轮读数（老光学镜子）；再往下正好是弹药栏、损伤盘、小地图的黑底
--   · 热像通道：画面变成一块四边软的屏幕
--   · 主炮开火镜子一震、开车时轻轻晃：只动黑边，分划永远钉在正中（准头不受影响）
--   全部画在遮罩底下：线头自然没进黑边里
local RS = game:GetService("ReplicatedStorage")

local SightArt = {}

function SightArt.new(G, SD, BAL, vroot, mroot)
  local K = require(RS:WaitForChild("UiKit"))
  local cam = workspace.CurrentCamera
  local V2, UD2, RGB = Vector2.new, UDim2.new, Color3.fromRGB
  local off = UDim2.fromOffset
  local mk = K.mk
  local floor, abs, max, min, clamp = math.floor, math.abs, math.max, math.min, math.clamp
  local function round(x) return floor(x + 0.5) end
  local A = {}

  local COND, ROB = "rbxasset://fonts/families/RobotoCondensed.json", "rbxasset://fonts/families/Roboto.json"
  local W = Enum.FontWeight
  local FN = {
    num = Font.new(COND, W.Light), numr = Font.new(COND, W.Regular), bold = Font.new(COND, W.Medium),
    thin = Font.new(ROB, W.Thin), light = Font.new(ROB, W.Light), reg = Font.new(ROB, W.Regular),
    mono = Font.new("rbxasset://fonts/families/RobotoMono.json", W.Medium),
  }
  -- 数码管的红、镜里射进来的绿数字、待发灯的绿：照公开的镜内截图量的
  local RED, GREEN, LAMP, AMBER, BONE = RGB(250, 60, 56), RGB(132, 214, 120), RGB(38, 232, 10), RGB(255, 206, 120), RGB(206, 201, 182)
  local BLACK = Color3.new(0, 0, 0)

  ---------------------------------------------------------------- 画线、画字的池子
  local function layer(parent, name, z)
    local L = { F = {}, T = {}, C = {}, nf = 0, nt = 0, nc = 0, ox = 0, oy = 0, lw = 1, col = BLACK, tr = 0 }
    local root = mk("Frame", parent, name, z)
    root.BackgroundTransparency = 1
    L.root = root
    function L.begin(ox, oy, lw, col, tr) L.nf, L.nt, L.nc, L.ox, L.oy, L.lw, L.col, L.tr = 0, 0, 0, ox, oy, lw, col, tr end
    function L.box(x, y, w, h, tr)   -- 左上角、宽高（相对原点的像素）
      L.nf += 1
      local f = L.F[L.nf]
      if not f then
        f = mk("Frame", root, "L", 1)
        L.F[L.nf] = f
      end
      f.Position, f.Size = off(L.ox + round(x), L.oy + round(y)), off(max(1, round(w)), max(1, round(h)))
      f.BackgroundColor3, f.BackgroundTransparency, f.Visible = L.col, tr or L.tr, true
      return f
    end
    -- 横线、竖线（中心那一格像素是 0；线宽往右、往下长）
    function L.h(x1, x2, y, w) return L.box(min(x1, x2), y, abs(x2 - x1), w or L.lw) end
    function L.v(x, y1, y2, w) return L.box(x, min(y1, y2), w or L.lw, abs(y2 - y1)) end
    -- 左右各一段（离中心 a～b），上下各一段
    function L.hh(a, b, y, w) L.h(-b, -a, y, w) L.h(a + L.lw, b + L.lw, y, w) end
    function L.vv(x, y1, y2, w) L.v(-x, y1, y2, w) L.v(x, y1, y2, w) end
    local function lab()
      L.nt += 1
      local t = L.T[L.nt]
      if not t then
        t = mk("TextLabel", root, "T", 1)
        t.BackgroundTransparency = 1
        L.T[L.nt] = t
      end
      t.TextColor3, t.TextTransparency, t.Visible = L.col, L.tr, true
      return t
    end
    function L.text(x, y, s, size, ax, font, rot)   -- ax 0 左对齐 / 0.5 居中 / 1 右对齐；y 是字的中线
      local t = lab()
      ax = ax or 0.5
      size = max(8, round(size))
      local w, h = (utf8.len(s) or #s) * math.ceil(size * 0.72) + 8, size + 5
      if w % 2 == 0 then w += 1 end
      if h % 2 == 0 then h += 1 end
      t.FontFace, t.Text, t.TextSize = font or FN.num, s, size
      t.TextXAlignment = (ax > 0.9) and Enum.TextXAlignment.Right or ((ax < 0.1) and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center)
      t.TextYAlignment = Enum.TextYAlignment.Center
      t.Rotation = rot or 0
      t.Size = off(w, h)
      t.Position = off(L.ox + round(x - (ax == 0.5 and (w - 1) / 2 or w * ax)), L.oy + round(y - (h - 1) / 2))
      return t
    end
    -- 尖角：尖在 (x, y)，高 h。字形 Λ：大写高 0.607 倍字号、字顶在行顶下面 0.185 倍字号（Roboto 的度量）
    function L.chev(x, y, h, font, ch)
      local t = lab()
      local ts = max(8, round(h / 0.607))
      local w = ts + 6
      if w % 2 == 0 then w += 1 end
      t.FontFace, t.Text, t.TextSize, t.Rotation = font or FN.light, ch or "Λ", ts, 0
      t.TextXAlignment, t.TextYAlignment = Enum.TextXAlignment.Center, Enum.TextYAlignment.Top
      t.Size, t.Position = off(w, ts + 4), off(L.ox + round(x) - (w - 1) / 2, L.oy + round(y - ts * 0.185))
      return t
    end
    -- 径向的刻度（距离盘、距离环）：字形 |，中心 (x, y)、长 len、转 rot 度
    function L.tick(x, y, len, rot, font)
      local ts = max(6, round(len / 0.719))
      local a, d = math.rad(rot), 0.0446 * ts
      return L.text(x + math.sin(a) * d, y - math.cos(a) * d, "|", ts, 0.5, font or FN.reg, rot)
    end
    function L.ring(x, y, r, w, col, tr)
      L.nc += 1
      local c = L.C[L.nc]
      if not c then
        local f = mk("Frame", root, "Ring", 1)
        f.BackgroundTransparency = 1
        local u = Instance.new("UICorner")
        u.CornerRadius = UDim.new(0.5, 0)
        u.Parent = f
        local s = Instance.new("UIStroke")
        s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        s.Parent = f
        c = { f = f, s = s }
        L.C[L.nc] = c
      end
      local d = max(2, round(r * 2))
      if d % 2 == 0 then d += 1 end
      c.f.Size, c.f.Position = off(d, d), off(L.ox + round(x) - (d - 1) / 2, L.oy + round(y) - (d - 1) / 2)
      c.s.Color, c.s.Transparency, c.s.Thickness, c.f.Visible = col or L.col, tr or L.tr, w or L.lw, true
      return c.f
    end
    function L.finish()
      for i = L.nf + 1, #L.F do if L.F[i].Visible then L.F[i].Visible = false end end
      for i = L.nt + 1, #L.T do if L.T[i].Visible then L.T[i].Visible = false end end
      for i = L.nc + 1, #L.C do if L.C[i].f.Visible then L.C[i].f.Visible = false end end
    end
    return L
  end

  ---------------------------------------------------------------- 层
  -- 分划（遮罩底下，跟着变倍一起放大缩小）
  local art = mk("Frame", vroot, "Art", 2)
  art.BackgroundTransparency, art.Visible = 1, false
  art.AnchorPoint = V2(0.5, 0.5)
  local zoom = Instance.new("UIScale")
  zoom.Parent = art
  local FX = layer(art, "Reticle", 2)   -- 固定的
  local function clipBox(name)
    local f = mk("Frame", art, name, 2)
    f.BackgroundTransparency, f.ClipsDescendants = 1, true
    return f
  end
  local sClip, bClip = clipBox("ScaleWin"), clipBox("DropWin")
  local SC = layer(sClip, "Scales", 1)   -- 距离表：往下滑
  local BC = layer(bClip, "Drop", 1)     -- 下降表尺：往上滑
  local DL = layer(art, "Dial", 2)       -- 距离盘 / 距离环：转
  DL.root.AnchorPoint = V2(0.5, 0.5)
  local lase = layer(art, "Lase", 3)     -- 测距时中间一个红圈（激光的光点）
  -- 镜片上几团灰：离眼睛近、对不上焦，只剩淡淡的暗斑，位置固定
  local dust = mk("Frame", vroot, "Dust", 3)
  dust.BackgroundTransparency, dust.Visible, dust.Size = 1, false, UDim2.fromScale(1, 1)
  local spots = {}
  for i = 1, 5 do
    spots[i] = K.tex(dust, K.TX.dark, "Spot", 1, 0.9, BLACK)
    spots[i].AnchorPoint = V2(0.5, 0.5)
  end
  -- 遮罩上面：下沿那条黑的、读数
  local panel = mk("Frame", vroot, "Panel", 7)
  panel.BackgroundTransparency, panel.Visible = 1, false
  panel.Size = UDim2.fromScale(1, 1)
  local strip = mk("Frame", panel, "Strip", 1)
  strip.BackgroundColor3 = BLACK
  local lip = mk("Frame", panel, "Lip", 1)
  lip.BackgroundColor3 = BLACK
  do
    local g = Instance.new("UIGradient")
    g.Rotation = 90
    g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.6), NumberSequenceKeypoint.new(1, 0) })
    g.Parent = lip
  end
  local box = mk("Frame", panel, "Readout", 3)
  box.BackgroundTransparency = 1
  -- 热像的屏幕：四块黑 + 四条软边
  local scr = mk("Frame", vroot, "Screen", 5)
  scr.BackgroundTransparency, scr.Visible = 1, false
  scr.Size = UDim2.fromScale(1, 1)
  local sb, sg = {}, {}
  for i = 1, 4 do
    sb[i] = mk("Frame", scr, "Side", 1)
    sb[i].BackgroundColor3 = BLACK
    sg[i] = mk("Frame", scr, "Soft", 1)
    sg[i].BackgroundColor3 = BLACK
    local g = Instance.new("UIGradient")
    g.Rotation = ({ 0, 180, 90, 270 })[i]
    g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.68), NumberSequenceKeypoint.new(1, 1) })
    g.Parent = sg[i]
  end
  local TK = layer(vroot, "Tokens", 7)   -- 热像 / 视频镜子四角的字

  ---------------------------------------------------------------- 分划的公用零件
  -- 刻在玻璃上的线、数全是一样黑、一样实（12-27 用户「有的颜色和透光度不太对」：原来没选着的弹种画成半透明的灰，真镜子没有这回事；
  --   选着哪种看镜子下沿的读数）。数的大小照公开的镜内截图：大写高约 0.016 屏高，笔画还是一像素的细
  local NUM = 0.0262   -- 刻的数：字号（屏高）

  -- 会滑的刻度：滑到固定横线底下的收起来（距离表）；滑进中间横向刻度那一排的收起来（下降表尺）。不靠裁剪框切：切出来是半截字
  local slS, slB = {}, {}   -- { o = 零件, y = 没滑之前的位置, on = 现在显示着没有 }
  local function put(list, o, y)
    list[#list + 1] = { o = o, y = y, on = true }
    return o
  end
  local function slideTo(list, a, lo, hi)
    for _, q in ipairs(list) do
      local y = q.y + a
      local on = y >= lo and y <= hi
      if q.on ~= on then
        q.on = on
        q.o.Visible = on
      end
    end
  end

  -- 目标高 2.7 米的测距曲线：底下一根基线，上面一级一级的短横，每级上面一根小竖线、隔一级写数；目标夹在基线和短横中间就是那个距离（百米）
  local function stadia(L, c, x0, x1, y0, list, flip)
    local w = (x1 - x0) / #list
    local fs = c.fs(NUM, 12, 40)
    L.h(x0, x1, y0)
    for i, r in ipairs(list) do
      local y = y0 - c.P.F * 2.7 / (r * 100)
      local x = flip and (x1 - i * w) or (x0 + (i - 1) * w)
      local xm = x + w * 0.5
      local big = (i - 1) % 2 == 0
      L.h(x + w * 0.05, x + w * 0.95, y)
      L.v(xm, y - c.H * (big and 0.021 or 0.012), y - c.H * 0.004)
      if big then L.text(xm, y - c.H * 0.023 - fs * 0.38, tostring(r), fs) end
    end
    L.text(flip and (x0 + fs * 0.6) or (x1 - fs * 0.6), y0 + fs * 0.62, c.fam.east and "2,7" or "2.7", fs)
  end
  local FAR, NEAR = { 28, 26, 24, 22, 20, 18, 16, 14, 12, 10 }, { 20, 18, 16, 14, 12, 10, 8, 6, 4 }

  -- 下降表尺（装定的距离在正中，往下是更远的）：默认画手里这件武器的弹道；th / rmax 换成别的（并列机枪）
  --   o：len 长格、short 短格（屏高的几倍）、side 1 画在竖轴右边 / -1 左边、x 离竖轴多远、line 每条都是左右对称的横线 { 半长, 半长 }、dash 中间的短横
  local function dropScale(c, o)
    local th, rmax = o.th or c.th, o.rmax or c.rmax
    if not th then return end
    local m, L, H = c.m, BC, c.H
    local fs = c.fs(o.fs or NUM, 12, 40)
    local step = SD.labelStep(th, m, fs * (o.gap or 0.74))
    local d = m(th(step))
    local sub = step / ((d / 4 >= 5.5) and 4 or ((d / 2 >= 5) and 2 or 1))
    local r, i, sd = sub, 0, o.side or 1
    while r <= rmax + 1 and i < 90 do
      i += 1
      local y = m(th(r))
      if y > c.hh + 400 then break end
      local big = r % step < 1
      if o.line then
        if big then
          local k = (floor(r / step + 0.5) % 2 == 0) and o.line[2] or o.line[1]
          local h = H * (o.hole or 0.008)
          put(slB, L.h(-H * k, -h, y), y)
          put(slB, L.h(h + L.lw, H * k + L.lw, y), y)
          put(slB, L.text(H * k + H * 0.01, y, tostring(floor(r / 100 + 0.5)), fs, 0), y)
        elseif o.dash then
          put(slB, L.h(-H * 0.004, H * 0.004 + L.lw, y), y)
        end
      else
        local len = H * (big and (o.len or 0.0245) or (o.short or 0.015))
        local x = (o.x or 0) * H
        put(slB, (sd > 0) and L.h(x, x + len, y) or L.h(-x - len, -x, y), y)
        if big then put(slB, L.text(sd * (x + len + H * 0.009), y, tostring(floor(r / 100 + 0.5)), fs, (sd > 0) and 0 or 1), y) end
      end
      r += sub
    end
  end

  -- 竖着的距离表（苏式）：横线那儿是装定的距离；整块跟着装定往下滑。长格的数左右交替写
  local function column(c, x, cl, yL)
    local m, L, H = c.m, SC, c.H
    local fs = c.fs(NUM, 12, 40)
    local step = SD.labelStep(cl.th, m, fs * 0.5)
    local d = m(cl.th(step))
    local sub = step / ((d / 4 >= 4.5) and 4 or ((d / 2 >= 4) and 2 or 1))
    local r, i, k = 0, 0, 0
    while r <= cl.rmax + 1 and i < 80 do
      local y = yL - m(cl.th(r))
      if y < -c.hh - 40 then break end
      local big = r % step < 1
      local half = not big and sub * 2 < step - 1 and (r % (step / 2)) < 1
      local len = H * (big and 0.021 or (half and 0.0145 or 0.0105))
      put(slS, L.h(x - len, x + len + L.lw, y), y)
      if big then
        local sd = (k % 2 == 0) and -1 or 1
        put(slS, L.text(x + sd * (len + H * 0.009), y, tostring(floor(r / 100 + 0.5)), fs, sd < 0 and 1 or 0), y + fs * 0.36)   -- 字的下沿碰到横线就收起来
        k += 1
      end
      r += sub
      i += 1
    end
  end
  -- 斜着排的距离表（穿甲弹初速太高，几百米只差一点点：错开着排才写得下）
  local function slant(c, x0, x1, cl, yL)
    local m, L, H = c.m, SC, c.H
    local fs = c.fs(NUM * 0.96, 12, 38)
    local sub = 200
    local n = floor(cl.rmax / sub + 0.5)
    local w = (x1 - x0) / (n + 1)
    for i = 0, n do
      local y = yL - m(cl.th(i * sub))
      local x = x0 + i * w
      local big = i % 2 == 0
      put(slS, L.h(x + (big and 0 or w * 0.16), x + w * (big and 1.0 or 0.84), y), y)
      if big then put(slS, L.text(x + w * 0.5, y - fs * 0.62, tostring(floor(i * sub / 100 + 0.5)), fs), y) end
    end
  end
  -- 两边的横向修正：每 8 密位一个小尖角，中间 4 密位长竖线、2 密位短竖线
  local function lateral(c, n, o)
    local L, m, H = FX, c.m, c.H
    o = o or {}
    local h = o.h or 0.024
    for i = 1, n do
      local x = m(i * 8)
      for _, sg2 in ipairs({ -1, 1 }) do
        L.chev(sg2 * x, 0, H * h, FN.light)
        L.v(sg2 * (x - m(4)), 0, H * h * 0.95)
        if m(2) >= 6 then
          L.v(sg2 * (x - m(2)), 0, H * h * 0.45)
          L.v(sg2 * (x - m(6)), 0, H * h * 0.45)
        end
      end
      if o.num and i % (o.num) == 0 then
        local fs = c.fs(NUM * 0.92, 12, 38)
        L.text(-x, H * h + fs * 0.6, tostring(i * 8), fs)
        L.text(x, H * h + fs * 0.6, tostring(i * 8), fs)
      end
    end
  end
  -- 竖轴：从尖角底下一直到镜子下沿，右边刻并列机枪的表尺（轴左下角写机枪的代号）；没装定距离时左边再给手里这种炮弹的下降表尺
  local function axis(c, ch)
    local H = c.H
    local y1 = (c.stripY or H * 0.4)
    FX.v(0, ch * 0.8, y1)
    local mg = nil
    for _, cl in ipairs(c.cls) do if cl.cls == "mg" then mg = cl end end
    if mg then
      dropScale(c, { th = mg.th, rmax = mg.rmax })
      FX.text(-H * 0.034, y1 - H * 0.026, c.let.mg or "", c.fs(0.03, 13, 44), 0.5, FN.numr)
    end
    if c.ck ~= "mg" and c.R0 < 1 then
      dropScale(c, { side = -1, len = 0.02, short = 0.012 })
      FX.text(-H * 0.064, H * 0.036, c.let[c.ck] or "", c.fs(NUM, 12, 40), 1, FN.numr)
    end
  end

  ---------------------------------------------------------------- 各种镜子
  local ART = {}

  -- 苏式老镜子（TSh-2、TMFD-7、TSh-16）：上面一根固定的横线，各弹种的距离表竖着排
  function ART.tsh(c)
    local H, m = c.H, c.m
    local small = c.fam.stop < 0.65
    local yL = -H * (small and 0.25 or 0.31)
    FX.h(-c.hw, c.hw, yL)
    local n = #c.cls
    local X = ({ { 0 }, { -0.12, 0.12 }, { -0.21, 0, 0.21 }, { -0.31, -0.105, 0.105, 0.31 } })[n] or {}
    local fs = c.fs(0.03, 13, 44)
    for i, cl in ipairs(c.cls) do
      local x = (X[i] or 0) * H
      column(c, x, cl, yL)
      FX.text(x, yL + fs * 0.62, c.let[cl.cls] or "", fs, 0.5, FN.numr)
    end
    c.scaleY = yL
    local ch = clamp(m(4), H * 0.034, H * 0.046)
    FX.chev(0, 0, ch, FN.light)
    lateral(c, 4, { h = 0.022, num = 1 })
    if not small then stadia(FX, c, H * 0.2, H * 0.44, H * 0.2, c.P.F > H * 7 and FAR or NEAR) end
    if c.R0 < 1 or c.ck == "mg" then
      c.ladLo = 0.062   -- 尖角下面那排数的底下
      dropScale(c, { x = 0.004 })
    end
  end

  -- TPD（T-64A、T-72）：距离盘从上面伸进视场，跟着装定的距离转；盘上面一盏红灯 = 装好了
  function ART.tpd(c)
    local H, m = c.H, c.m
    local Rd, yB = round(H * 0.64), -H * 0.27   -- 盘的半径、盘最低的那一点
    local D = DL
    D.ox, D.oy = Rd, Rd                    -- 盘自己的原点在盘心
    local PER = 0.034                      -- 一米转几度
    local bw = H * 0.062                   -- 刻度带有多宽
    D.root.Size = off(Rd * 2, Rd * 2)
    D.root.Position = off(c.cx, c.cy + round(yB) - Rd)
    D.ring(0, 0, Rd, D.lw)
    D.ring(0, 0, Rd - bw, D.lw)
    local fs = c.fs(0.028, 13, 42)
    for r = 0, 4000, 50 do
      local a = math.rad(r * PER)
      local big, mid = r % 200 == 0, r % 100 == 0
      local len = H * (big and 0.021 or (mid and 0.014 or 0.008))
      local rr = Rd - len / 2 - 1
      D.tick(math.sin(a) * rr, math.cos(a) * rr, len, -math.deg(a), FN.light)
      if big then
        local rn = Rd - H * 0.022 - fs * 0.5
        D.text(math.sin(a) * rn, math.cos(a) * rn, tostring(floor(r / 100 + 0.5)), fs, 0.5, FN.num, -math.deg(a))
      end
    end
    c.dial = function(v) return v * PER end
    -- 指标：一根竖线压着盘的最低点，旁边是这把表的弹种
    FX.v(0, yB - bw - H * 0.012, yB + H * 0.03)
    FX.text(H * 0.014, yB + H * 0.022, c.let[c.ck] or "", c.fs(0.03, 13, 44), 0, FN.numr)
    c.lampY = yB - bw - H * 0.052
    local ch = clamp(m(3.6), H * 0.034, H * 0.046)
    FX.chev(0, 0, ch, FN.light)
    lateral(c, 3, { h = 0.022 })
    stadia(FX, c, H * 0.19, H * 0.43, H * 0.17, FAR)
    axis(c, ch)
  end

  -- 1G42 / 1G46（T-64B、T-80、T-90A）
  function ART.g42(c)
    local H, m = c.H, c.m
    local yL = -H * 0.365
    FX.h(-c.hw, c.hw, yL)
    local fs = c.fs(0.031, 13, 46)
    local at = { he = 0.2, heat = 0.41 }
    for _, cl in ipairs(c.cls) do
      if cl.cls ~= "mg" then
        local lx
        if cl.cls == "ap" then
          slant(c, -H * 0.39, -H * 0.03, cl, yL)
          lx = -H * 0.38
        else
          lx = H * (at[cl.cls] or 0.2)
          column(c, lx, cl, yL)
        end
        FX.text(lx, yL + H * 0.03, c.let[cl.cls] or "", fs, 0.5, FN.numr)
      end
    end
    c.scaleY = yL
    local ch = clamp(m(3.4), H * 0.034, H * 0.044)
    FX.chev(0, 0, ch, FN.light)
    FX.h(-H * 0.0175, H * 0.0175 + FX.lw, 0)
    lateral(c, 2, { h = 0.024 })
    stadia(FX, c, H * 0.17, H * 0.41, H * 0.105, c.P.F > H * 7 and FAR or NEAR)
    axis(c, ch)
  end

  -- 国产 96、99 早期：细十字断开、中间一个尖角，下面数码管
  function ART.cnf(c)
    local H, m = c.H, c.m
    local ch = clamp(m(3), H * 0.03, H * 0.042)
    FX.chev(0, 0, ch, FN.light)
    local five = max(m(5), 14)
    FX.hh(max(five * 0.62, H * 0.03), five * 6, 0)
    for i = 1, 6 do
      FX.vv(five * i, -H * 0.011, H * 0.011 + FX.lw)
      if five >= 26 then FX.vv(five * (i - 0.5), 0, H * 0.0085) end
    end
    local fs = c.fs(NUM, 12, 40)
    for _, k in ipairs({ 2, 4, 6 }) do
      FX.text(-five * k, H * 0.011 + fs * 0.62, tostring(k * 5), fs)
      FX.text(five * k, H * 0.011 + fs * 0.62, tostring(k * 5), fs)
    end
    FX.v(0, -H * 0.26, -H * 0.03)
    for i = 1, 4 do FX.h(-H * (i % 2 == 0 and 0.011 or 0.007), H * (i % 2 == 0 and 0.011 or 0.007) + FX.lw, -five * i) end
    stadia(FX, c, -H * 0.46, -H * 0.22, H * 0.2, c.P.F > H * 7 and FAR or NEAR, true)
    axis(c, ch)
  end

  -- 视频瞄准镜（T-72B3、T-90M、99A、10 式……）：屏幕上画的分划，断开的十字；没装定距离时给下降表尺，装定了火控管抬炮、表尺收起
  function ART.vid(c)
    local H, m = c.H, c.m
    local u = max(m(1), H * 0.0075)
    if c.fam.let == "ruv" then
      local ch = max(u * 2.6, H * 0.03)
      FX.chev(0, 0, ch, FN.light)
      FX.hh(u * 4, u * 9, 0)
    else
      FX.box(0, 0, FX.lw + 1, FX.lw + 1)
      FX.hh(u * 1.4, u * 5, 0)
      FX.v(0, -u * 5, -u * 1.4)
      FX.v(0, u * 1.4, u * 5)
    end
    FX.hh(u * 12, u * 17, 0)
    FX.vv(u * 17, -H * 0.009, H * 0.009 + FX.lw)
    FX.hh(u * 21, u * 24, 0)
    if c.fam.let ~= "ruv" then FX.v(0, -u * 17, -u * 12) end
    for i = 1, 3 do FX.vv(u * (4 + i * 4), H * 0.006, H * 0.014) end
    if c.R0 < 1 or c.ck == "mg" then dropScale(c, { len = 0.021, short = 0.012, x = (c.fam.let == "ruv") and 0 or 0.004 }) end
  end

  -- M60 系列（M105D 一类的望远式）：上面的十字是炮膛轴线，往下每个距离一根横线、右边写数；中间一排断开的短横是提前量（5 密位一段）
  function ART.m105(c)
    local H, m = c.H, c.m
    local u = max(m(1), H * 0.0055)
    FX.hh(u * 0.7, u * 2.6, 0)
    FX.v(0, -u * 2.6, -u * 0.7)
    FX.v(0, u * 0.7, u * 2.6)
    for i = 1, 5 do
      local a = u * (i * 5)
      FX.hh(a, a + u * 2.5, 0)
    end
    local fs = c.fs(NUM, 12, 40)
    for _, k in ipairs({ 10, 20 }) do
      FX.text(-u * (k + 1.25), -fs * 0.62, tostring(k), fs)
      FX.text(u * (k + 1.25), -fs * 0.62, tostring(k), fs)
    end
    FX.v(0, -c.hh, -H * 0.2)
    c.ladLo = 0.022
    dropScale(c, { line = { 0.034, 0.058 }, hole = 0.007, dash = true })
  end

  -- M1 的主瞄准镜：射进来的淡红细分划；尺寸不跟着倍率变（分划在变倍的后面）
  function ART.gps(c)
    local H = c.H
    FX.ring(0, 0, max(4, H * 0.0085), FX.lw)
    FX.box(0, 0, FX.lw, FX.lw)
    FX.hh(H * 0.0125, H * 0.042, 0)
    FX.hh(H * 0.122, H * 0.162, 0)
    for _, sg2 in ipairs({ -1, 1 }) do FX.hh(H * 0.041, H * 0.081, sg2 * H * 0.017) end
    FX.v(0, -H * 0.049, -H * 0.033)
    FX.v(0, -H * 0.019, -H * 0.0125)
    FX.v(0, H * 0.0125, H * 0.019)
    FX.v(0, H * 0.033, H * 0.049)
    if c.R0 < 1 or c.ck == "mg" then
      c.ladLo = 0.054
      dropScale(c, { x = 0.004, len = 0.018, short = 0.01 })
    end
  end

  -- 德国：断开的横线三排、小十字；豹 1 的 TEM 2A 同一套，画得简单些
  function ART.emes(c)
    local H = c.H
    FX.hh(H * 0.007, H * 0.018, 0)
    FX.v(0, -H * 0.018, -H * 0.007)
    FX.v(0, H * 0.007, H * 0.018)
    FX.hh(H * 0.046, H * 0.094, 0)
    FX.hh(H * 0.131, H * 0.142, 0)
    if c.fam.key == "emes" then
      for _, sg2 in ipairs({ -1, 1 }) do FX.hh(H * 0.046, H * 0.142, sg2 * H * 0.036) end
    end
    FX.v(0, -H * 0.072, -H * 0.034)
    FX.v(0, H * 0.034, H * 0.072)
    if c.fam.key == "tem" then
      FX.hh(H * 0.18, H * 0.3, 0)
      FX.v(0, -c.hh, -H * 0.16)
      c.ladLo = 0.076
      dropScale(c, { x = 0.004 })
    elseif c.R0 < 1 or c.ck == "mg" then
      c.ladLo = 0.076
      dropScale(c, { x = 0.004, len = 0.018, short = 0.01 })
    end
  end

  -- 布雷德利：黑的长十字里细外粗，中间一个小圈一个点，右边目标高度的测距斜线
  function ART.isu(c)
    local H, m = c.H, c.m
    local thick = max(3, round(H * 0.0055))
    FX.hh(H * 0.03, H * 0.19, 0)
    FX.v(0, -H * 0.19, -H * 0.03)
    FX.v(0, H * 0.03, H * 0.19)
    FX.hh(H * 0.19, c.hw, -floor(thick / 2), thick)
    FX.v(-floor(thick / 2), -c.hh, -H * 0.19, thick)
    FX.ring(0, 0, max(4, H * 0.009), FX.lw)
    FX.box(0, 0, FX.lw, FX.lw)
    for _, y in ipairs({ -0.03, 0.03 }) do FX.hh(H * 0.05, H * 0.078, H * y) end
    for i = 1, 3 do FX.vv(max(m(5), 14) * i, -H * 0.006, H * 0.006 + FX.lw) end
    -- 测距斜线：3.0 2.0 1.0（千米），目标高 2.7 米正好夹住
    local fs = c.fs(NUM, 12, 40)
    local x0, x1, y0 = H * 0.24, H * 0.5, H * 0.21
    FX.h(x0, x1, y0)
    local L = { 30, 25, 20, 15, 10 }
    for i, r in ipairs(L) do
      local h = c.P.F * 2.7 / (r * 100)
      local w = (x1 - x0) / #L
      local x = x0 + (i - 1) * w
      FX.h(x, x + w * 0.9, y0 - h)
      if i % 2 == 1 then FX.text(x + w * 0.45, y0 - h - fs * 0.6, string.format("%.1f", r / 10), fs) end
    end
    c.ladLo = 0.036
    dropScale(c, { x = 0.004 })
  end

  -- 德国二战（TZF）：大三角、两边各三个小三角（4 密位一个），视场边上一圈距离刻度，转到正上方的指标底下
  function ART.tzf(c)
    local H, m = c.H, c.m
    local u = max(m(4), H * 0.0165)
    FX.chev(0, 0, u * 1.9, FN.light, "Δ")
    for i = 1, 3 do
      FX.chev(-u * i - u * 0.3, 0, u * 0.95, FN.light, "Δ")
      FX.chev(u * i + u * 0.3, 0, u * 0.95, FN.light, "Δ")
    end
    local Rd = round(H * 0.462)
    local D = DL
    D.ox, D.oy = Rd, Rd
    local rmax = (c.ck == "mg") and 1200 or 3000
    local PER = 300 / rmax
    D.root.Size, D.root.Position = off(Rd * 2, Rd * 2), off(c.cx, c.cy)
    local ri = Rd - H * 0.02
    D.ring(0, 0, ri, D.lw)
    local fs = c.fs(0.028, 13, 42)
    local step = (rmax > 2000) and 200 or 100
    for r = 0, rmax, step / 4 do
      local a = math.rad(r * PER)
      local big = r % step == 0
      local len = H * (big and 0.02 or ((r % (step / 2) == 0) and 0.013 or 0.008))
      local rr = ri + len / 2
      D.tick(math.sin(a) * rr, -math.cos(a) * rr, len, math.deg(a), FN.light)
      if big then
        local rn = ri - fs * 0.56
        D.text(math.sin(a) * rn, -math.cos(a) * rn, tostring(floor(r / 100 + 0.5)), fs, 0.5, FN.num, math.deg(a))
      end
    end
    c.dial = function(v) return -min(v, rmax) * PER end
    FX.chev(0, -ri - H * 0.041, H * 0.019, FN.reg, "V")   -- 正上方的指标：尖朝下，点着环的外沿
    c.ladLo = u * 2.1 / H
    dropScale(c, { x = 0.004 })
  end

  -- 美国二战（M70 / M71）：上面的十字是炮膛轴线，往下的横线一根是一个距离
  function ART.m70(c)
    local H = c.H
    FX.hh(H * 0.007, H * 0.024, 0)
    FX.v(0, -H * 0.024, -H * 0.007)
    FX.v(0, H * 0.007, H * 0.024)
    c.ladLo = 0.026
    dropScale(c, { line = { 0.034, 0.064 }, hole = 0.008, dash = true })
    FX.hh(H * 0.075, H * 0.105, 0)
    FX.hh(H * 0.13, H * 0.16, 0)
  end

  -- 微电影里那一只（99A）：中心一点、左右两短横、下面一短竖；横的密位尺（格子跟着倍率挑）；往下是这一发弹各个距离的横杠
  function ART.film(c)
    local W, k = SD.FILM, c.k
    local th = (k >= 0.9) and 2 or 1
    local d = (k >= 0.75) and W.dot or 2
    FX.box(-floor(d / 2), -floor(d / 2), d, d)
    FX.hh(W.bar[1] * k, W.bar[2] * k, -floor(th / 2), th)
    FX.v(-floor(th / 2), W.vbar[1] * k, W.vbar[2] * k, th)
    local x0, x1 = W.scale[1] * k, W.scale[2] * k
    FX.hh(x0, x1, 0)
    local t, big = SD.filmTicks(c.m(1), max(6, 9 * k))
    local fs = max(10, W.num * k)
    local n = 1
    while c.m(n * t) < x1 do
      local x = c.m(n * t)
      if x > x0 then
        local isBig = n % big == 0
        local h = (isBig and W.tick[1] or W.tick[2]) * k
        FX.vv(x, -h, h * W.tick[3])
        if isBig and c.m(big * t) >= fs * 2 then
          local s = string.format("%g", n * t)
          FX.text(-x, W.numY * k, s, fs) FX.text(x, W.numY * k, s, fs)
        end
      end
      n += 1
    end
    c.ladLo = (W.vbar[2] + 6) * k / c.H
    dropScale(c, { line = { W.drop[1] / 1080, W.drop[2] / 1080 }, hole = 0, fs = W.num / 1080 })   -- 12-28：半长是屏高的几倍，原来给成了像素，高倍下短横变成横贯全屏的长线
  end

  ---------------------------------------------------------------- 读数
  -- 圆灯：中间亮、往边上暗下去的一粒，外面一小团光（照截图：绿得很纯，不发白）
  local function bulb(parent, d)
    local f = mk("Frame", parent, "Bulb", 3)
    f.Size = off(d, d)
    local u = Instance.new("UICorner")
    u.CornerRadius = UDim.new(0.5, 0)
    u.Parent = f
    local s = Instance.new("UIStroke")
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Thickness = max(1, round(d * 0.12))
    s.Parent = f
    local g = K.tex(f, K.TX.pool, "Glow", 2, 0.5, LAMP)
    g.AnchorPoint, g.Position, g.Size = V2(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(2.9, 2.9)
    local o = { f = f }
    function o.set(on, col)
      if o.on == on and o.col == col then return end
      o.on, o.col = on, col
      f.BackgroundColor3 = on and col or RGB(20, 24, 18)
      s.Color, s.Transparency = on and col:Lerp(BLACK, 0.45) or RGB(44, 47, 40), on and 0.1 or 0.3
      g.ImageColor3, g.Visible = col, on
    end
    return o
  end
  -- 滚轮读数：四个转筒，低位过了 9 高位跟着翻
  local function drum(parent, h, x, y)
    local w = round(h * 0.74)
    local f = mk("Frame", parent, "Drum", 3)
    f.BackgroundColor3 = RGB(8, 8, 7)
    f.Size, f.Position = off(w * 4 + 5, h + 2), off(x - floor((w * 4 + 5) / 2), y - floor(h / 2) - 1)
    local s = Instance.new("UIStroke")
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Color, s.Thickness = RGB(74, 75, 66), 1
    s.Parent = f
    local cell = {}
    for i = 1, 4 do
      local b = mk("Frame", f, "Cell", 1)
      b.BackgroundColor3, b.ClipsDescendants = RGB(30, 30, 27), true
      b.Size, b.Position = off(w, h), off(1 + (i - 1) * (w + 1), 1)
      local q = { p = 10 ^ (4 - i), t = {} }
      for k = 1, 2 do
        local t = mk("TextLabel", b, "D", 1)
        t.BackgroundTransparency, t.FontFace, t.TextSize, t.TextColor3 = 1, FN.numr, round(h * 0.98), BONE
        t.Size = off(w, h)
        q.t[k] = t
      end
      local sh = mk("Frame", b, "Shade", 2)   -- 筒是圆的：上下暗、中间亮
      sh.Size, sh.BackgroundColor3 = UDim2.fromScale(1, 1), BLACK
      local g = Instance.new("UIGradient")
      g.Rotation = 90
      g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(0.32, 0.88), NumberSequenceKeypoint.new(0.62, 0.92), NumberSequenceKeypoint.new(1, 0.1) })
      g.Parent = sh
      cell[i] = q
    end
    local o = { f = f, w = w * 4 + 5 }
    function o.set(v)
      v = clamp(v, 0, 9999)
      if o.v == v then return end
      o.v = v
      for _, q in ipairs(cell) do
        local k = v / q.p
        local low = k - floor(k)
        local fr = (q.p == 1) and low or max(0, (low - 0.9) / 0.1)
        local n = floor(k) % 10
        local d = round(fr * h)
        if q.n ~= n then
          q.n = n
          q.t[1].Text, q.t[2].Text = tostring(n), tostring((n + 1) % 10)
        end
        if q.d ~= d then
          q.d = d
          q.t[1].Position, q.t[2].Position = off(0, -d), off(0, h - d)
        end
      end
    end
    return o
  end

  local ro = nil   -- 现在这套读数 { set(v, 状态) }
  local function word(parent, name, x, y, size, ax, col, font)
    local t = mk("TextLabel", parent, name, 3)
    t.BackgroundTransparency, t.FontFace, t.TextSize, t.TextColor3, t.Text = 1, font or FN.numr, size, col, ""
    t.AnchorPoint, t.Position, t.Size = V2(ax, 0.5), off(round(x), round(y)), off(320, size + 6)
    t.TextXAlignment = (ax > 0.9) and Enum.TextXAlignment.Right or ((ax < 0.1) and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center)
    return t
  end
  local LED7 = { ap = "6", heat = "H", he = "0", mg = "n", atgm = "y" }   -- 七段的 Б Н О П У
  local function buildReadout(c)
    for _, k in ipairs(box:GetChildren()) do k:Destroy() end
    local H, fam = c.H, c.fam
    box.Size, box.Position = off(1, 1), off(c.cx, 0)
    ro = { fam = fam }
    if fam.art == "film" then   -- 目镜外的黑边：左边方位 / 俯仰 / 倍率 / 光电通道 / 稳定，右边测距 / 弹种 / 待发，全是真读数
      local W, k = SD.FILM, c.k
      local x = min(min(H, c.cx * 2 / 1.6) * fam.stop * W.colX, c.cx - 14)
      local labS, valS, tagS = max(12, round(W.lab * k)), max(17, round(W.val * k)), max(14, round(W.tag * k))
      local F = { val = {}, lab = {} }
      local function row(side, i, key, s)
        local y = c.cy + W.row[i] * k
        local ax = (side > 0) and 1 or 0
        if s then
          F.lab[key] = word(box, "Lab", side * x, y - labS * 0.4, labS, ax, c.col, FN.num)
          F.lab[key].Text, F.lab[key].TextTransparency = s, 0.38
          F.val[key] = word(box, "Val", side * x, y - labS * 0.4 + max(30 * k, labS * 0.5 + valS * 0.5 + 3), valS, ax, c.col, FN.mono)
        else F.val[key] = word(box, "Tag", side * x, y - tagS * 0.35, tagS, ax, c.col, FN.reg) end
      end
      row(-1, 1, "az", G.L("方位", "AZIMUTH")) row(-1, 2, "el", G.L("俯仰", "ELEVATION")) row(-1, 3, "mag", G.L("倍率", "ZOOM"))
      row(-1, 4, "opt") row(-1, 5, "stab")
      row(1, 1, "rng", G.L("测距  米", "RANGE  m")) row(1, 2, "ammo", G.L("弹种", "AMMO")) row(1, 3, "gun", G.L("待发", "GUN")) row(1, 4, "stat")
      ro.film, ro.stat, ro.statCol, ro.x1, ro.h, ro.y = F, F.val.stat, AMBER, x, valS, c.cy
      ro.set = function(str, ck)
        F.val.rng.Text = str
        local n = F.names[ck]
        F.val.ammo.Text = n and G.L(n[1], n[2]) or ""
      end
      F.names = { ap = { "穿甲弹", "AP" }, heat = { "破甲弹", "HEAT" }, mpat = { "多用途弹", "MPAT" }, he = { "榴弹", "HE" }, can = { "霰弹", "CAN" }, jet = { "射流弹", "HEAT" },
        atgm = { "炮射导弹", "ATGM" }, mg = { "机枪", "MG" }, smoke = { "烟幕弹", "SMOKE" } }
      return
    end
    local vid = fam.art == "vid"
    if fam.strip then
      local h = c.ledH
      local y = c.stripY + c.cy + c.pad + floor(h / 2)
      local lamp = bulb(box, max(9, round(h * 0.46)))
      ro.lamp = lamp
      if fam.strip == "led" then
        local gap = round(h * 0.6)
        if fam.let == "ru" then
          local a = K.led(box, 1, h, RED, nil, 3)
          local d = K.led(box, 4, h, RED, nil, 3)
          local w = a.w + gap + d.w
          a.f.Position, d.f.Position = off(-floor(w / 2), y - floor(h / 2)), off(-floor(w / 2) + a.w + gap, y - floor(h / 2))
          ro.x0, ro.x1 = -w / 2, w / 2
          ro.set = function(str, ck) d.set(str) a.set(LED7[ck] or "") end
        else
          local d = K.led(box, 4, h, RED, nil, 3)
          local fs = (fam.let == "cn") and round(h * 0.96) or max(11, round(h * 0.62))
          local lw = (fam.let == "cn") and round(h * 1.1) or round(h * (fam.let == "isu" and 0.9 or 1.9))
          local w = lw + gap * 0.7 + d.w
          local l = word(box, "Let", -w / 2, y, fs, 0, RED, FN.bold)
          d.f.Position = off(round(w / 2 - d.w), y - floor(h / 2))
          ro.x0, ro.x1 = -w / 2, w / 2
          ro.set = function(str, ck) d.set(str) l.Text = c.let[ck] or "" end
        end
      else
        local d = drum(box, h, 0, y)
        local l = word(box, "Let", -d.w / 2 - h * 0.5, y, max(12, round(h * 0.66)), 1, BONE, FN.numr)
        local u = word(box, "Unit", d.w / 2 + h * 0.4, y, max(11, round(h * 0.56)), 0, RGB(150, 147, 134), FN.num)
        u.Text = (fam.let == "ru" or fam.let == "tsh") and "м" or "m"
        ro.x0, ro.x1 = -d.w / 2 - h * 1.9, d.w / 2 + h * 1.1
        ro.drum = d
        ro.set = function(_, ck, v) d.set(v) l.Text = c.let[ck] or "" end
      end
      lamp.f.Position = off(round(ro.x0 - h * 1.35), y - floor(lamp.f.Size.Y.Offset / 2))
      ro.lampOn = fam.art ~= "tpd"
      ro.stat, ro.statCol = word(box, "Status", ro.x1 + h * 0.9, y, max(13, round(h * 0.62)), 0, AMBER, FN.numr), AMBER
      if c.plate then word(box, "Plate", ro.x0 - h * 2.6, y, max(12, round(h * 0.56)), 1, RGB(112, 110, 98), FN.numr).Text = c.plate end   -- 镜身上刻的型号
      ro.y, ro.h = y, h
    else
      local h = clamp(round(H * 0.04), 18, 52)
      local y = c.cy + round(H * 0.29)
      local col = (fam.digits == "amber") and AMBER or GREEN
      if c.bhot then col = RGB(18, 20, 18) end   -- 黑热的画面是亮的：屏幕上的字跟着反过来
      local sh = K.tex(box, K.TX.dark, "Shade", 1, c.bhot and 1 or 0.78)   -- 数字后面一点点暗：亮沙地上也读得清
      sh.AnchorPoint, sh.Position, sh.Size = V2(0.5, 0.5), off(0, y), off(round(h * 8), round(h * 3.2))
      if vid then   -- 视频镜子：一行字，中间弹种和距离，左边倍率、右边火控在自动还是手动
        local fs = clamp(round(H * 0.031), 14, 44)
        local l = word(box, "Range", 0, y, fs, 0.5, col, FN.mono)
        ro.tl, ro.tr2 = word(box, "Zoom", -fs * 7, y, round(fs * 0.8), 0.5, col, FN.mono), word(box, "Lay", fs * 7, y, round(fs * 0.8), 0.5, col, FN.mono)
        ro.set = function(str, ck) l.Text = (c.let[ck] or "") .. "  " .. str end
        ro.x1 = fs * 8
      else
        local d = K.led(box, 4, h, col, nil, 3, 1, 0.68)
        d.f.Position = off(-floor(d.w / 2), y - floor(h / 2))
        local l = (fam.let == "de") and word(box, "Let", -d.w / 2 - h * 0.6, y, max(12, round(h * 0.72)), 1, col, FN.numr) or nil
        ro.set = function(str, ck)
          d.set(str)
          if l then l.Text = c.let[ck] or "" end
        end
        ro.x1 = d.w / 2
      end
      -- 待发：数字底下一条短横（M1 是等号那样两条）
      local bar = mk("Frame", box, "Ready", 3)
      bar.Size, bar.Position, bar.BackgroundColor3 = off(round(h * 1.6), max(2, round(h * 0.09))), off(-floor(h * 0.8), y + round(h * 0.82)), col
      ro.bar = bar
      ro.stat, ro.statCol = word(box, "Status", 0, y - h * 1.15, max(12, round(h * 0.5)), 0.5, col, FN.numr), col
      ro.y, ro.h = y, h
    end
  end

  ---------------------------------------------------------------- 每帧
  local st0 = { sig = nil, rsig = nil, rv = 0, x = 0, y = 0, vx = 0, vy = 0, sx = 0, sy = 0, dust = nil }
  A.st = st0
  local POL = { us = { "WHT HOT", "BLK HOT" }, ru = { "ТПВ +", "ТПВ −" }, cn = { "白热", "黑热" }, de = { "WBG +", "WBG −" } }
  local AUTO = { us = { "AUTO", "MAN" }, ru = { "АВТ", "РУЧ" }, cn = { "自动", "手动" }, de = { "AUTO", "MAN" } }
  local LET = { ru = "ru", ruv = "ru", cn = "cn", us = "us", us2 = "us", isu = "us", de = "de", de2 = "de", tsh = "ru" }

  function A.hide()
    if not A.on then return end
    A.on = false
    art.Visible, panel.Visible, scr.Visible, dust.Visible, TK.root.Visible = false, false, false, false, false
    mroot.Visible, mroot.Position = true, off(0, 0)
    G.sightStrip = nil
  end

  -- 弹种表：主炮带的每一类一把（穿甲、破甲、榴弹），加并列机枪
  local function classes(info, unit)
    local out, seen = {}, {}
    local function add(ck, a, mg)
      if seen[ck] or ck == "atgm" then return end
      local th, rmax = SD.elev(BAL, a, mg, unit)
      if not th then return end
      seen[ck] = true
      out[#out + 1] = { cls = ck, th = th, rmax = rmax }
    end
    if info.main then
      for _, k in ipairs(info.list or {}) do
        local a = BAL.ammo(info.main, k)
        if a then add(SD.classOf(BAL, a), a) end
      end
    end
    if info.am and #out == 0 then add(SD.classOf(BAL, info.am), info.am) end
    table.sort(out, function(a, b) return (SD.CLSORD[a.cls] or 9) < (SD.CLSORD[b.cls] or 9) end)
    add("mg", nil, BAL.MG.coax)
    return out
  end

  -- fam：SightDefs.S.REAL 的一项；mode：day / nv / ir / whot / bhot；geom(fov, unit) → 每密位多少像素；col / tr：分划颜色、亮度；
  -- night：分划照明开着；now / dt 秒
  function A.step(st, info, fam, mode, geom, col, tr, night, now, dt)
    if not A.on then
      A.on = true
      st0.sig, st0.rsig, st0.rv = nil, nil, info.R0 or 0
      st0.x, st0.y, st0.vx, st0.vy = 0, 0, 0, 0
      art.Visible, panel.Visible, dust.Visible, TK.root.Visible = true, true, true, true
    end
    local vp = cam.ViewportSize
    local thermal = mode == "whot" or mode == "bhot"
    local fovT = info.fovT or cam.FieldOfView
    local ck = info.am and SD.classOf(BAL, info.am) or "mg"
    local barTop = G.wtBarTop and G.wtBarTop() or nil
    local R0 = (info.am and info.R0) or 0
    local sig = table.concat({ fam.key, vp.X, vp.Y, floor(fovT * 1000), ck, info.amKey or info.wsel or "", mode, tostring(col), tr, tostring(night), barTop or 0,
      (R0 >= 1) and 1 or 0, info.main or "" }, "|")
    if sig ~= st0.sig then
      st0.sig = sig
      local P = geom(fovT, fam.unit)
      local H = vp.Y
      local c = { fam = fam, P = P, m = P.m, H = H, hw = P.hw, hh = P.hh, cx = floor(vp.X / 2), cy = floor(H / 2), ck = ck, R0 = R0,
        let = SD.LETTER[fam.let] or SD.LETTER.us, cls = classes(info, fam.unit), k = min(vp.X / 1920, H / 1080), col = col }
      c.fs = function(k, lo, hi) return clamp(round(H * k), lo, hi) end
      c.th, c.rmax = SD.elev(BAL, info.am, info.mg, fam.unit)
      -- 下沿那条黑的：数码管 / 滚轮读数正好落在弹药栏上面
      if fam.strip then
        c.ledH = clamp(round(H * 0.041), 18, 54)
        c.pad = max(7, round(c.ledH * 0.36))
        local bt = barTop or (H * 0.93)
        c.stripY = min(floor(bt) - max(5, round(c.ledH * 0.24)) - c.ledH - c.pad, H * 0.9) - c.cy
      end
      st0.c = c
      art.Size, art.Position = off(c.cx * 2, c.cy * 2), off(c.cx, c.cy)
      local lw = (H >= 1300) and 2 or 1
      local bot = (c.stripY or H * 0.47) + c.cy
      for _, L in ipairs({ FX, SC, BC, DL, lase }) do L.begin(c.cx, c.cy, lw, col, tr) end
      table.clear(slS)
      table.clear(slB)
      bClip.Position, bClip.Size = off(0, c.cy + 3), off(c.cx * 2, max(10, bot - c.cy - 3))
      BC.oy = -3
      ART[fam.art](c)
      sClip.Position, sClip.Size = off(0, 0), off(c.cx * 2, c.cy)
      sClip.Visible, DL.root.Visible = c.scaleY ~= nil, c.dial ~= nil
      SC.root.Size, BC.root.Size = off(c.cx * 2, 1), off(c.cx * 2, 1)
      for _, L in ipairs({ FX, SC, BC, DL }) do L.finish() end
      FX.root.Size = UDim2.fromScale(1, 1)
      lase.root.Size = UDim2.fromScale(1, 1)
      -- 读数、黑条
      local tk = st.em and st.em:GetAttribute("TreeKey")
      c.plate = tk and SD.PLATE[tk] or nil
      c.bhot = mode == "bhot"
      local rsig = table.concat({ fam.key, vp.X, vp.Y, c.stripY or 0, c.plate or "", c.bhot and 1 or 0, (fam.art == "film") and tostring(col) or "" }, "|")
      if rsig ~= st0.rsig then
        st0.rsig = rsig
        buildReadout(c)
        strip.Visible, lip.Visible = fam.strip ~= nil, fam.strip ~= nil
        if fam.strip then
          local y, e = c.cy + c.stripY, max(2, round(H * (fam.art == "isu" and 0.03 or 0.005)))
          strip.Position, strip.Size = off(-40, y), off(vp.X + 80, H - y + 40)
          lip.Position, lip.Size = off(-40, y - e), off(vp.X + 80, e)
        end
        for i, q in ipairs({ { -0.33, 0.13, 0.07, 0.962, 0.6, 24 }, { 0.27, -0.19, 0.03, 0.95, 1.35, -15 }, { 0.42, 0.07, 0.1, 0.972, 0.55, 70 }, { -0.12, -0.3, 0.022, 0.945, 0.8, 0 }, { 0.09, 0.27, 0.055, 0.968, 1.6, 38 } }) do
          local z = spots[i]
          z.Position, z.Size, z.ImageTransparency, z.Rotation = off(c.cx + round(H * q[1]), c.cy + round(H * q[2])), off(round(H * q[3] * 2), round(H * q[3] * 2 * q[5])), q[4], q[6]
        end
      else
        ro.c = c
      end
      -- 热像的屏幕
      scr.Visible, mroot.Visible, dust.Visible = thermal, not thermal, not thermal
      TK.begin(c.cx, c.cy, 1, (mode == "bhot") and RGB(20, 20, 20) or RGB(232, 234, 230), 0)
      if thermal then
        local w = min(vp.X * 0.96, H * 1.42)
        local x0, x1 = round(c.cx - w / 2), round(c.cx + w / 2)
        local y0, y1 = round(H * 0.028), fam.strip and round(c.cy + c.stripY) or round(H * 0.972)
        local e = max(8, round(H * 0.03))
        local B = { { -40, -40, x0 + 40, H + 80 }, { x1, -40, vp.X - x1 + 40, H + 80 }, { x0 - 1, -40, x1 - x0 + 2, y0 + 40 }, { x0 - 1, y1, x1 - x0 + 2, H - y1 + 40 } }
        local S = { { x0, y0, e, y1 - y0 }, { x1 - e, y0, e, y1 - y0 }, { x0, y0, x1 - x0, e }, { x0, y1 - e, x1 - x0, e } }
        for i = 1, 4 do
          sb[i].Position, sb[i].Size = off(B[i][1], B[i][2]), off(max(1, B[i][3]), max(1, B[i][4]))
          sg[i].Position, sg[i].Size = off(S[i][1], S[i][2]), off(S[i][3], S[i][4])
        end
        local fs = c.fs(0.021, 12, 30)
        local tx, ty = w / 2 - e * 1.5, -c.cy + y0 + e * 1.35
        TK.text(-tx, ty, (POL[LET[fam.let]] or POL.us)[(mode == "bhot") and 2 or 1], fs, 0, FN.mono)
        TK.text(tx, ty, string.format("%.4gX", floor(SD.magOf(fovT) * 10 + 0.5) / 10), fs, 1, FN.mono)
        if fam.key == "m35" then   -- M60A3 的热像：四角的框
          local a, b, k = H * 0.4, H * 0.3, H * 0.05
          for _, sx in ipairs({ -1, 1 }) do
            for _, sy in ipairs({ -1, 1 }) do
              TK.h(sx * a, sx * (a - k), sy * b)
              TK.v(sx * a, sy * b, sy * (b - k))
            end
          end
        end
      end
      TK.finish()
      TK.root.Size = UDim2.fromScale(1, 1)
      st0.moved = nil
      -- 弹药栏那一行名字让位给数码管；车速牌挪开（WtTank 看这个）
      G.sightStrip = { fam = fam.key, y = c.stripY and (c.cy + c.stripY) or nil, x1 = ro.x1, h = ro.h, ry = ro.y }
    end
    local c = st0.c

    -- 变倍的那一下：分划按目标倍率画好了，跟着镜头一起放大
    local z = math.tan(math.rad(fovT) / 2) / math.tan(math.rad(cam.FieldOfView) / 2)
    if abs(z - 1) < 0.004 then z = 1 end
    if fam.art == "gps" or fam.art == "emes" then z = 1 end   -- 分划在变倍后面的：一直那么大
    if zoom.Scale ~= z then zoom.Scale = z end

    -- 装定的距离：表、盘、滚轮一起走过去
    local want = R0
    local d = want - st0.rv
    if d ~= 0 then
      st0.rv = (abs(d) < 1.5) and want or st0.rv + d * (1 - math.exp(-dt * 9))
    end
    local f = info.fcs or {}
    if st0.moved ~= st0.rv then
      st0.moved = st0.rv
      local a = c.th and c.m(c.th(st0.rv)) or 0
      SC.root.Position = off(0, round(a))
      BC.root.Position = off(0, -round(a))
      if c.scaleY then slideTo(slS, a, -math.huge, c.scaleY + 1) end
      slideTo(slB, -a, c.H * (c.ladLo or 0.031), math.huge)
      if c.dial then DL.root.Rotation = c.dial(st0.rv) end
    end

    -- 读数
    local busy = f.estimating == true
    local measured = f.R ~= nil and info.am ~= nil
    local str = busy and "----" or (measured and string.format("%04d", clamp(floor(f.R + 0.5), 0, 9999)) or "0000")
    if ck == "mg" or ck == "atgm" then str = measured and str or "    " end
    ro.set(str, ck, st0.rv)
    local ready = info.ready == true and not busy
    if ro.lamp then ro.lamp.set(ready and ro.lampOn ~= false, LAMP) ro.lamp.f.Visible = ro.lampOn ~= false end
    if ro.tl then
      local a, b = not thermal and string.format("×%.4g", floor(SD.magOf(fovT) * 10 + 0.5) / 10) or "", (AUTO[LET[fam.let]] or AUTO.us)[info.man and 2 or 1]
      if ro.ta ~= a then ro.ta = a ro.tl.Text = a end
      if ro.tb ~= b then ro.tb = b ro.tr2.Text = b end
    end
    if ro.bar then ro.bar.Visible = ready end
    if ro.film and now - (ro.film.t or 0) > 0.05 then
      local V, lv = ro.film.val, cam.CFrame.LookVector
      ro.film.t = now
      V.az.Text = string.format("%05.1f°", SD.heading(info.yaw or 0) % 360)
      V.el.Text = string.format("%+05.2f°", math.deg(math.asin(clamp(lv.Y, -1, 1))))
      V.mag.Text = string.format("×%.4g", floor(SD.magOf(fovT) * 10 + 0.5) / 10)
      V.opt.Text = ({ day = G.L("昼光", "DAY"), nv = G.L("微光", "NV"), ir = G.L("红外", "IR"), whot = G.L("白热", "WHOT"), bhot = G.L("黑热", "BHOT") })[mode] or ""
      V.stab.Text = (st.stab ~= false) and G.L("稳定", "STAB") or G.L("稳定 关", "STAB OFF")
      V.gun.Text = ready and G.L("就绪", "READY") or (G.wtLoadLine and G.wtLoadLine ~= "" and G.wtLoadLine or G.L("装填", "LOADING"))
    end
    -- 旁边一行小字：主炮坏了 > 车长在估距 > 火控状态（应急、手动、跟踪……）> 还有几秒装好（数码管 / 滚轮那种镜子；别的写在弹药栏上）
    local bad = G.wtLoadBad == true and fam.strip ~= nil
    local msg = (bad and G.wtLoadLine) or (busy and info.lrf == false and G.T and G.T("wtt.est")) or (info.status ~= "" and info.status) or (fam.strip and G.wtLoadLine) or ""
    if ro.msg ~= msg or ro.bad ~= bad then
      ro.msg, ro.bad = msg, bad
      ro.stat.Text = msg
      ro.stat.TextColor3 = bad and RED or ro.statCol
    end

    -- 测距：正中一个红圈（激光光点）；T-72 盘上那盏红灯
    local lz = (busy and info.lrf ~= false and fam.art ~= "tzf") and 1 or 0
    local lit = (fam.art == "tpd" and ready) and 1 or 0
    if st0.lz ~= lz or st0.lit ~= lit or st0.lsig ~= sig then
      st0.lz, st0.lit, st0.lsig = lz, lit, sig
      lase.begin(c.cx, c.cy, 1, RED, 0)
      if lz == 1 then lase.ring(0, 0, max(6, c.m(1.1)), 1) end
      if fam.art == "tpd" then
        local r = max(4, round(c.H * 0.0085))
        local g = lase.ring(0, c.lampY, r, 1, RGB(24, 20, 16), 0.2)
        g.BackgroundTransparency, g.BackgroundColor3 = (lit == 1) and 0 or 0.35, (lit == 1) and RGB(255, 72, 44) or RGB(58, 22, 16)
      end
      lase.finish()
      if lz == 1 and lase.C[1] then lase.C[1].f.BackgroundTransparency = 1 end
    end

    -- 开火一震、行进中轻晃：动的是黑边（人眼跟目镜错开了一点），分划不动
    local fire = st.hazeT
    if fire and fire ~= st0.fire then
      if st0.fire ~= nil or now - fire < 0.25 then st0.vy, st0.vx = st0.vy - c.H * 0.62, st0.vx + c.H * 0.16 * ((floor(fire * 97) % 2 == 0) and 1 or -1) end
      st0.fire = fire
    end
    local h2 = min(dt, 0.05)
    st0.vx += (-430 * st0.x - 15 * st0.vx) * h2
    st0.vy += (-430 * st0.y - 15 * st0.vy) * h2
    st0.x += st0.vx * h2
    st0.y += st0.vy * h2
    local amp = clamp(abs(st.speed or 0) / 40, 0, 1) * c.H * 0.0042
    local wx = amp * (math.sin(now * 7.3) + 0.6 * math.sin(now * 12.1 + 1))
    local wy = amp * (math.sin(now * 8.9 + 2) + 0.7 * math.sin(now * 14.3))
    local px, py = round(st0.x + wx), round(st0.y + wy)
    if px ~= st0.px or py ~= st0.py then
      st0.px, st0.py = px, py
      mroot.Position = off(px, py)
    end
  end

  -- 测试用：现在画的是什么
  function A.state()
    local c = st0.c
    return { on = A.on == true, fam = c and c.fam.key, ck = c and c.ck, strip = c and c.stripY and (c.cy + c.stripY), rv = st0.rv, scale = SC.root.Position.Y.Offset,
      dial = DL.root.Rotation, art = art, panel = panel, box = box, screen = scr, mask = mroot, FX = FX, SC = SC, BC = BC, DL = DL, cls = c and c.cls, sig = st0.sig, zoom = zoom.Scale }
  end
  return A
end

return SightArt
