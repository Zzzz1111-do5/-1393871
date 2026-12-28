--!optimize 2
-- 全面大战场（客户端）——飞机的挂载表（战雷机库的「挂载」窗口）
--   用户 12-01（发了战雷机库挂载窗口的截图，苏-30MK2V）：「主页飞机挂载ui复刻这个 导弹也要用这个角度 实拍图」——照截图的样子重做：
--   机库里那架飞机还停在背后（镜头往上让，飞机在上半屏），窗口是屏幕下面一整条深色面板：
--   · 左边一张表：一行一套挂载方案（左边名字，下面写一共挂几枚「×18」和挂了什么），一列一个挂点（左翼尖 → 右翼尖，表头写挂点编号）；
--     每一格一张圆形的写实小图——那枚弹的弹头迎着看、略偏一点（StorePics：Blender 按真弹尺寸建模渲的，HudArt.lua G.storePic），
--     圆底按类别上色（对空灰绿、对地橙褐、炸弹砖红、火箭赭、副油箱灰），多联挂架右下角写 ×N；对空的方案在前，
--     「对地面目标」一行分组标题隔开，后面是自定义的方案（整备里的「我的方案」）
--   · 右边：选中那一套的名字、挂了什么，「性能参数变化」（空重、寄生阻力、最大速度、爬升速率、回转时间——比不挂；变好绿、变差红），一行小注
--   · 底下：返回 / 筛选 / 复制 / 创建，右边 添加收藏标记 / 选择（这一屏唯一的主按钮）
--   点一行 = 选中（右边、背后的飞机跟着换成这一套），双击一行或「选择」= 换成这一套（即时存，同整备）、关窗；返回 / Esc / ✕ = 不换、关窗
--   筛选：全部 / 空空导弹 / 空地导弹 / 炸弹 / 火箭弹 / 副油箱 / 收藏；复制：把选中那一套存成一个自定义方案（tree.sets，三个）；
--   创建：去整备的挂载页一个挂点一个挂点配（存成「我的方案」）；收藏标记存档（tree.fav，Tech.lua treeLoadFav），出击页的挂载方案收藏的排前面
--   挂点、预设按科技树的版本（AirDefs.get(型号, 键)：F-16A 和 F-16C 各挂各的，照战雷那一版）
--   不在机库（出击页打开的、机库没停着这一架）：上半屏自己画一架 3D 的（ViewportFrame，左键拖着转）
--   打开：G.openLoadout(科技树键)——机库里飞机的「挂载」键、出击页左栏的「挂载表」
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local LoadoutWin = {}

function LoadoutWin.init(G)
  local TH = require(RS:WaitForChild("Theme"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local TT = require(RS:WaitForChild("TechTree"))
  local FM = nil
  pcall(function() FM = require(RS:WaitForChild("FlightModel", 5)) end)
  local AM = nil
  pcall(function() AM = require(script.Parent:WaitForChild("AirModels", 5)) end)
  local me = Players.LocalPlayer
  local RGB, U2, V2, V3 = Color3.fromRGB, UDim2, Vector2.new, Vector3.new
  local function L(zh, en) return G.L(zh, en) end
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local TEXT, MUTE, FAINT, GOOD, BAD, AMBER = TH.C.TEXT, TH.C.MUTE, TH.C.FAINT, TH.C.GOOD, TH.C.BAD, TH.C.WARN
  local WHITE, INK, BG, PANEL, RAISE = RGB(255, 255, 255), RGB(0, 0, 0), TH.C.BG, TH.C.PANEL, TH.C.RAISE
  local function reduced()
    local ok, v = pcall(function() return GuiService.ReducedMotionEnabled end)
    return (ok and v == true) or (G.reducedMotion and G.reducedMotion()) or false
  end
  local function tw(o, props, t, ease, delay)
    if reduced() then for k, v in pairs(props) do pcall(function() o[k] = v end) end return nil end
    return TH.tween(o, props, t, ease, delay)
  end

  -- 画布：1280 × 720 是 1 倍，铺满窗口；窗口矮了不跟着缩字（最小 0.82 倍），宽出来的给表和雷达反射截面图（layout）。
  --   面板在下面，上半屏留给背后的飞机。12-27：窗口框、钢板、图标、按钮换成 UiKit（G.Kit）那一套
  local K = G.Kit
  local W, H = 1280, 720
  local P = { x = 24, y = 342, w = 1232, h = 360 }        -- 面板
  local GR = { x = 14, y = 54, w = 884, h = 252 }          -- 左边的表（面板里）
  local RI = { x = 916, y = 54, w = 302, h = 252 }         -- 右边的资料
  local NAMEW, ROWH, GROUPH, HEADH = 204, 52, 28, 22
  local HERO = { x = 260, y = 62, w = 760, h = 272 }      -- 不在机库时自己画的 3D

  local gui = Instance.new("ScreenGui")
  gui.Name = "LoadoutWin"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 22   -- 机库（12）、出击页（13）、观战（15）上面，设置（30）下面
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")
  G.loadoutGui = gui   -- 测试用

  local function frame(parent, size, pos, col, tr, name)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or U2.new()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or PANEL, tr or 0, 0
    if name then f.Name = name end
    f.Parent = parent
    return f
  end
  local function text(parent, s, size, pos, ts, col, font, xa, name)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Text, t.Size, t.Position = s or "", size, pos or U2.new()
    t.TextSize, t.TextColor3, t.Font = ts or TH.S.body, col or TEXT, font or TH.F.body
    t.TextXAlignment = xa or Enum.TextXAlignment.Left
    t.TextTruncate = Enum.TextTruncate.AtEnd
    if name then t.Name = name end
    t.Parent = parent
    return t
  end
  local function line(parent, x, y, w, h, tr, col, name)
    return frame(parent, U2.fromOffset(w, h), U2.fromOffset(x, y), col or WHITE, tr or TH.A.line, name)
  end
  local function stroke(o, col, tr, th)
    local s = Instance.new("UIStroke")
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Color, s.Transparency, s.Thickness = col or WHITE, tr or TH.A.line, th or 1
    s.Parent = o
    return s
  end
  local function round(o, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = r or UDim.new(0, TH.R)
    c.Parent = o
    return c
  end
  local function vgrad(o, pts, rot)   -- 透明度渐变：pts = { { 位置, 透明度 }, … }
    local kp = {}
    for _, p in ipairs(pts) do kp[#kp + 1] = NumberSequenceKeypoint.new(p[1], p[2]) end
    local g = Instance.new("UIGradient")
    g.Transparency = NumberSequence.new(kp)
    g.Rotation = rot or 90
    g.Parent = o
    return g
  end
  -- 按钮：主按钮白底黑字（这一屏只有「选择」一个）；次按钮透明底 + 1 像素细线，悬停线变亮
  local function btn(parent, s, size, pos, name, primary)
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text, b.Size, b.Position = s, size, pos or U2.new()
    b.Font, b.TextSize = primary and TH.F.title or TH.F.bold, TH.S.body
    b.TextColor3 = primary and BG or TEXT
    b.BackgroundColor3, b.BackgroundTransparency, b.BorderSizePixel = primary and TEXT or RAISE, primary and 0 or 1, 0
    if name then b.Name = name end
    b.Parent = parent
    round(b)
    if not primary then
      local st = stroke(b, WHITE, TH.A.line)
      b.MouseEnter:Connect(function() tw(st, { Transparency = TH.A.lineHi }, "hover", "hover") tw(b, { BackgroundTransparency = 0.55 }, "hover", "hover") end)
      b.MouseLeave:Connect(function() tw(st, { Transparency = TH.A.line }, "hover", "hover") tw(b, { BackgroundTransparency = 1 }, "hover", "hover") end)
    else
      b.MouseEnter:Connect(function() tw(b, { BackgroundColor3 = WHITE }, "hover", "hover") end)
      b.MouseLeave:Connect(function() tw(b, { BackgroundColor3 = TEXT }, "hover", "hover") end)
    end
    return b
  end
  local function hex(c) return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5)) end

  ---------------------------------------------------------------- 底子：上面透明（背后机库里停着的飞机）、往下压暗接上面板；挡住下面的机库界面不让点

  local dim = frame(gui, U2.fromScale(1, 1), nil, BG, 0, "Dim")
  dim.Active = true
  vgrad(dim, { { 0, 1 }, { 0.38, 0.92 }, { 0.62, 0.45 }, { 1, 0.2 } })
  local box = frame(gui, U2.fromOffset(W, H), U2.fromScale(0.5, 0.5), INK, 1, "Box")
  box.AnchorPoint = V2(0.5, 0.5)
  local fit = Instance.new("UIScale")
  fit.Parent = box
  local win = frame(box, U2.fromScale(1, 1), U2.fromScale(0.5, 0.5), INK, 1, "Win")
  win.AnchorPoint = V2(0.5, 0.5)

  -- 上半屏：左键拖着转（机库里转机库的镜头；不在机库时转自己画的 3D）
  local drag = Instance.new("TextButton")
  drag.Name = "HeroDrag"
  drag.Text, drag.AutoButtonColor = "", false
  drag.BackgroundTransparency = 1
  drag.Size, drag.Position = U2.fromOffset(W, P.y - 8), U2.fromOffset(0, 0)
  drag.Parent = win
  local dragHint = text(win, L("拖动旋转", "Drag to rotate"), U2.fromOffset(200, 16), U2.fromOffset(W - P.x - 200, P.y - 24), TH.S.tiny, FAINT, TH.F.body, Enum.TextXAlignment.Right, "DragHint")

  -- 不在机库时自己画的 3D（ViewportFrame）
  local vp = Instance.new("ViewportFrame")
  vp.Name = "Hero"
  vp.Size, vp.Position = U2.fromOffset(HERO.w, HERO.h), U2.fromOffset(HERO.x, HERO.y)
  vp.BackgroundTransparency = 1
  vp.Ambient = RGB(150, 156, 166)   -- 镜头在前下方：机腹、翼下朝着镜头，环境光亮一点，不然一片黑
  vp.LightColor = RGB(255, 246, 232)
  vp.LightDirection = V3(0.55, -0.35, 0.75)
  vp.Visible = false
  vp.Parent = win
  local world = Instance.new("WorldModel")
  world.Parent = vp
  local vcam = Instance.new("Camera")
  vcam.FieldOfView = 24
  vcam.Parent = vp
  vp.CurrentCamera = vcam

  ---------------------------------------------------------------- RCS 方位图
  -- 12-08 用户「挂导弹要能影响隐身 你把rcs做的细节一点」（Rcs.lua）：俯视、平视一圈的雷达反射截面（对数刻度，圈是 0.001 / 0.1 / 10 / 1000 m²）——
  --   灰线不挂、琥珀色选中的这一套；机头朝上。隐身机挂了外挂整圈胀出去一大块（侧面最明显：圆柱形的弹侧面是镜面），
  --   前缘的尖峰、斜垂尾的侧闪、尾后的喷口在图上都看得见；底下两行写迎头、侧面（不挂 → 这一套）
  local RCP = { x = 24, y = 74, w = 226, h = 240, cx = 113, cy = 130, R = 72, db0 = -40, db1 = 30, n = 120, clean = {}, load = {}, key = nil }
  -- 窗口窄的时候浮在左上角（自己一块钢板）；窗口够宽就摆进面板里、表和性能参数中间（layout）
  RCP.box = frame(win, U2.fromOffset(RCP.w, RCP.h), U2.fromOffset(RCP.x, RCP.y), PANEL, 1, "RcsPlot")
  RCP.plate = K.back(RCP.box, "panel", { t = 0.03, spread = 20, r = 3 })
  text(RCP.box, L("雷达反射截面", "Radar cross-section"), U2.fromOffset(RCP.w - 60, 16), U2.fromOffset(10, 7), TH.S.small, TEXT, TH.F.body, nil, "RcsTitle")   -- 别叫 Title：窗口标题叫 Title（测试按名字找）
  text(RCP.box, L("俯视", "Top view"), U2.fromOffset(80, 16), U2.fromOffset(RCP.w - 90, 7), TH.S.tiny, FAINT, TH.F.body, Enum.TextXAlignment.Right, "RcsView")
  do
    local lg = frame(RCP.box, U2.fromOffset(RCP.w - 20, 14), U2.fromOffset(10, 25), INK, 1, "Legend")
    line(lg, 0, 6, 16, 1, 0.05, MUTE, "SwClean")
    text(lg, L("不挂", "Clean"), U2.fromOffset(60, 14), U2.fromOffset(20, 0), TH.S.tiny, MUTE, TH.F.body, nil, "Clean")
    line(lg, 70, 6, 16, 2, 0, AMBER, "SwLoad")
    text(lg, L("这一套", "This loadout"), U2.fromOffset(110, 14), U2.fromOffset(90, 0), TH.S.tiny, MUTE, TH.F.body, nil, "Load")
    -- 刻度圈（对数）：0.001、0.1、10、1000 m²
    for _, v in ipairs({ -30, -10, 10, 30 }) do
      local r = RCP.R * (v - RCP.db0) / (RCP.db1 - RCP.db0)
      local c = frame(RCP.box, U2.fromOffset(r * 2, r * 2), U2.fromOffset(RCP.cx, RCP.cy), INK, 1, "Ring" .. v)
      c.AnchorPoint = V2(0.5, 0.5)
      round(c, UDim.new(1, 0))
      stroke(c, WHITE, 0.86)
      local lab = (v == -30) and "0.001" or ((v == -10) and "0.1" or ((v == 10) and "10" or "1000"))
      text(RCP.box, lab, U2.fromOffset(40, 12), U2.fromOffset(RCP.cx + 3, RCP.cy + r - 13), TH.S.tiny, FAINT, TH.F.num, nil, "RingLab" .. v)   -- 竖轴下半截、每圈里面
    end
    line(RCP.box, RCP.cx, RCP.cy - RCP.R, 1, RCP.R * 2, 0.9, WHITE, "AxisV")
    line(RCP.box, RCP.cx - RCP.R, RCP.cy, RCP.R * 2, 1, 0.9, WHITE, "AxisH")
    text(RCP.box, L("机头", "Nose"), U2.fromOffset(60, 12), U2.fromOffset(RCP.cx - 30, RCP.cy - RCP.R - 13), TH.S.tiny, FAINT, TH.F.body, Enum.TextXAlignment.Center, "Nose")
    for i = 1, RCP.n do
      for _, k in ipairs({ "clean", "load" }) do
        local f = frame(RCP.box, U2.fromOffset(2, (k == "load") and 2 or 1), U2.new(), (k == "load") and AMBER or MUTE, (k == "load") and 0 or 0.05, "Seg_" .. k .. "_" .. i)
        f.AnchorPoint = V2(0.5, 0.5)
        f.ZIndex = (k == "load") and 3 or 2
        RCP[k][i] = f
      end
    end
    RCP.nums = text(RCP.box, "", U2.fromOffset(RCP.w - 20, 30), U2.fromOffset(10, RCP.cy + RCP.R + 5), TH.S.tiny, MUTE, TH.F.num, nil, "Nums")
    RCP.nums.TextWrapped = true
    RCP.nums.TextYAlignment = Enum.TextYAlignment.Top
  end
  -- σ（m²）→ 半径（对数，最小留一点免得缩成一个点）
  function RCP.rOf(sg)
    local d = 10 * math.log10(math.max(sg, 1e-6))
    return RCP.R * math.clamp((d - RCP.db0) / (RCP.db1 - RCP.db0), 0.02, 1)
  end
  -- 画一条：n 段，每段取这 3° 里最大的（窄尖峰不丢）
  function RCP.draw(k, sig)
    local per = #sig // RCP.n
    local pts = {}
    for i = 1, RCP.n do
      local m = 0
      for j = (i - 1) * per + 1, i * per do m = math.max(m, sig[j]) end
      local a = math.rad((i - 0.5) * 360 / RCP.n)
      local r = RCP.rOf(m)
      pts[i] = { RCP.cx + r * math.sin(a), RCP.cy - r * math.cos(a) }
    end
    for i = 1, RCP.n do
      local p0, p1 = pts[i], pts[i % RCP.n + 1]
      local f = RCP[k][i]
      local dx, dy = p1[1] - p0[1], p1[2] - p0[2]
      f.Size = U2.fromOffset(math.sqrt(dx * dx + dy * dy) + 1, f.Size.Y.Offset)
      f.Position = U2.fromOffset((p0[1] + p1[1]) / 2, (p0[2] + p1[2]) / 2)
      f.Rotation = math.deg(math.atan2(dy, dx))
    end
  end
  function RCP.fmt(v) return (AD.Rcs and AD.Rcs.fmt) and AD.Rcs.fmt(v) or string.format("%.2g", v) end
  -- 选中这一套（load）：重画（同一型同一套不重算）；返回 { front0, front1 }（性能参数里那两行用）
  function RCP.show(a, key, load)
    local RCm = AD.Rcs
    if not (RCm and a) then RCP.box.Visible = false return nil end
    RCP.box.Visible = RCP.fits ~= false
    local ks = {}
    for i = 1, #(a.st or {}) do ks[i] = (load and load[i]) or "" end
    local sig = (a.id or "") .. "|" .. tostring(key) .. "|" .. table.concat(ks, ",")
    if RCP.key ~= sig then
      RCP.key = sig
      local S0 = RCm.build(a, { key = key, W = AD.W })
      local S1 = RCm.build(a, { key = key, load = load, W = AD.W })
      RCP.draw("clean", RCm.polar(S0, 360, 0))
      RCP.draw("load", RCm.polar(S1, 360, 0))
      local m0, m1 = RCm.summary(S0), RCm.summary(S1)
      RCP.res = { f0 = m0.front, f1 = m1.front, s0 = m0.side, s1 = m1.side }
      RCP.nums.Text = L("迎头 ", "Front ") .. RCP.fmt(m0.front) .. " → " .. RCP.fmt(m1.front) .. " m²\n"
        .. L("侧面 ", "Side ") .. RCP.fmt(m0.side) .. " → " .. RCP.fmt(m1.side) .. " m²"
      RCP.box:SetAttribute("Front0", m0.front)
      RCP.box:SetAttribute("Front1", m1.front)
      RCP.box:SetAttribute("Side1", m1.side)
    end
    return RCP.res
  end

  ---------------------------------------------------------------- 面板

  local panel = frame(win, U2.fromOffset(P.w, P.h), U2.fromOffset(P.x, P.y), PANEL, 1, "Panel")
  local fu = K.frameUp(panel, { icon = "loadout", title = "", sub = "", close = function() G.closeLoadout() end })
  local title, subT = fu.title, fu.sub
  local midLine = K.line(panel, U2.fromOffset(1, GR.h), U2.fromOffset(RI.x - 12, GR.y), 0.86, WHITE, 1)

  -- 左边的表：表头（挂点编号）+ 滚动的行
  local head = frame(panel, U2.fromOffset(GR.w, HEADH), U2.fromOffset(GR.x, GR.y), INK, 1, "GridHead")
  local tableF = Instance.new("ScrollingFrame")
  tableF.Name = "Table"
  tableF.Size, tableF.Position = U2.fromOffset(GR.w, GR.h - HEADH - 4), U2.fromOffset(GR.x, GR.y + HEADH + 4)
  tableF.BackgroundTransparency, tableF.BorderSizePixel = 1, 0
  tableF.ScrollBarThickness = 4
  tableF.ScrollBarImageColor3 = MUTE
  tableF.ScrollBarImageTransparency = 0.35
  tableF.ScrollingDirection = Enum.ScrollingDirection.Y
  tableF.CanvasSize = U2.new()
  tableF.Parent = panel

  -- 右边：选中那一套的名字、挂了什么、性能参数变化、小注
  local info = frame(panel, U2.fromOffset(RI.w, RI.h), U2.fromOffset(RI.x, RI.y), INK, 1, "Info")
  local selName = text(info, "", U2.fromOffset(RI.w, 24), U2.fromOffset(0, -2), TH.S.title, TEXT, TH.F.title, nil, "SelName")
  local selSub = text(info, "", U2.fromOffset(RI.w, 32), U2.fromOffset(0, 24), TH.S.small, MUTE, TH.F.body, nil, "SelSub")
  selSub.TextWrapped = true
  selSub.TextYAlignment = Enum.TextYAlignment.Top
  selSub.TextTruncate = Enum.TextTruncate.AtEnd
  local _, perfHead = K.section(info, "speed", L("性能参数变化", "Changes in flight performance"), U2.fromOffset(0, 60), U2.new(1, 0, 0, 20))
  perfHead.Name = "PerfHead"
  local PERF = {
    { id = "m", label = L("空重", "Empty weight"), unit = L("千克", "kg"), worseUp = true, fmt = "%+.1f" },
    { id = "d", label = L("寄生阻力", "Parasitic drag"), unit = L("千克力", "kgf"), worseUp = true, fmt = "%+.5f" },
    { id = "v", label = L("最大速度", "Max speed"), unit = "km/h", worseUp = false, fmt = "%+.1f" },
    { id = "c", label = L("爬升速率", "Climb rate"), unit = L("米 / 秒", "m/s"), worseUp = false, fmt = "%+.1f" },
    { id = "t", label = L("回转时间", "Turn time"), unit = L("秒", "s"), worseUp = true, fmt = "%+.1f" },
    -- 12-08 用户「挂导弹要能影响隐身 你把rcs做的细节一点」（Rcs.lua）：迎头的雷达反射截面多了多少、被雷达发现的距离远了几成（比不挂）
    { id = "r", label = L("迎头雷达反射截面", "Radar cross-section, front"), unit = "m²", worseUp = true, fmt = "%+.3g" },
    { id = "k", label = L("被雷达发现的距离", "Radar detection range"), unit = "%", worseUp = true, fmt = "%+.0f" },
  }
  for i, m in ipairs(PERF) do   -- 名字在左、数在右；变差的一个朝下的红三角、变好的绿三角，数本身不上色
    local y = 84 + (i - 1) * 21
    local row = frame(info, U2.fromOffset(RI.w, 21), U2.fromOffset(0, y), RAISE, (i % 2 == 0) and 0.82 or 1, "PerfRow_" .. m.id)
    m.row = row
    m.lab = text(row, m.label, U2.new(1, -140, 1, 0), U2.fromOffset(6, 0), TH.S.small, MUTE, TH.F.body, nil, "Label")
    m.val = text(row, "", U2.fromOffset(150, 21), U2.new(1, -172, 0, 0), TH.S.body, TEXT, TH.F.num, Enum.TextXAlignment.Right, "Val")
    m.mark = text(row, "", U2.fromOffset(14, 21), U2.new(1, -18, 0, 0), 9, FAINT, TH.F.body, Enum.TextXAlignment.Center, "Mark")
  end
  local note = text(info, "", U2.fromOffset(RI.w, 14), U2.fromOffset(6, 234), TH.S.tiny, FAINT, TH.F.body, nil, "Note")

  -- 底下一排键
  local foot = frame(panel, U2.new(1, -28, 0, 34), U2.new(0, 14, 1, -44), INK, 1, "Foot")
  local footLine = K.line(panel, U2.new(1, -28, 0, 1), U2.new(0, 14, 1, -52), 0.88, WHITE, 1)
  local _ = footLine
  local function fbtn(name, icon, s, w, x, right, kind)
    return K.button(foot, { name = name, icon = icon, iconSize = 15, text = s, align = "center", mark = false, kind = kind or "btn",
      size = U2.fromOffset(w, 34), pos = right and U2.new(1, x, 0, 0) or U2.fromOffset(x, 0), anchor = right and V2(1, 0) or nil })
  end
  local bBack = fbtn("Back", "back", L("返回", "Back"), 100, 0)
  local bFilter, pFilter = fbtn("Filter", "three-sliders-horizontal", L("筛选", "Filter"), 168, 108)
  local bCopy, pCopy = fbtn("Copy", "two-stacked-squares", L("复制", "Copy"), 104, 284)
  local bCreate = fbtn("Create", "add", L("创建", "Create"), 104, 396)
  local bSel, pSel = fbtn("Select", "ok", L("选择", "Select"), 160, 0, true, "main")
  local bFav, pFav = fbtn("Fav", "fav", L("添加收藏标记", "Add favorite mark"), 190, -168, true)
  local hint = text(foot, L("双击一行直接换上", "Double-click a row to equip it"), U2.fromOffset(260, 34), U2.fromOffset(514, 0), TH.S.tiny, FAINT, TH.F.body, nil, "Hint")

  -- 筛选的小窗（「筛选」键上面）
  local fPop = frame(panel, U2.fromOffset(236, 10), U2.new(0, 122, 1, -52), PANEL, 1, "FilterPop")
  fPop.AnchorPoint = V2(0, 1)
  fPop.Visible = false
  fPop.ZIndex = 5
  K.back(fPop, "panel", { t = 0, spread = 18, r = 3 })
  -- 格子上的说明（悬停一格：型号 × 枚数 · 类别 · 导引）
  local tip = text(win, "", U2.fromOffset(0, 24), U2.fromOffset(0, 0), TH.S.small, TEXT, TH.F.body, Enum.TextXAlignment.Center, "Tip")
  tip.BackgroundColor3, tip.BackgroundTransparency = RGB(16, 18, 19), 0.04
  tip.AutomaticSize = Enum.AutomaticSize.X   -- 宽度跟着字
  tip.TextTruncate = Enum.TextTruncate.None
  tip.AnchorPoint = V2(0.5, 1)
  tip.ZIndex = 8
  tip.Visible = false
  round(tip)
  stroke(tip, WHITE, 0.78)
  do
    local pd = Instance.new("UIPadding")
    pd.PaddingLeft, pd.PaddingRight = UDim.new(0, 9), UDim.new(0, 9)
    pd.Parent = tip
  end

  ---------------------------------------------------------------- 数据

  local cur = nil   -- { it, a（这一版的型号表）, D 飞行物理, cols 挂点顺序（左翼尖 → 右翼尖）, team, hangar = 背后是机库里停着的这一架 }
  local rows = {}   -- 表里每一行：{ r 按钮, kind = "preset" | "custom" | "current", key, slot, load, fuel, title }
  local sel = nil   -- 选中的那一行
  local filter = "all"
  local function shortName(wid)
    local s = T("aws." .. wid)
    if s == "aws." .. wid then s = T("aw." .. wid) end
    if s == "aw." .. wid then s = wid end
    return s
  end
  local function fullName(wid)
    local s = T("aw." .. wid)
    return (s == "aw." .. wid) and shortName(wid) or s
  end
  local function countOf(a, i, wid)
    local s = a.st and a.st[i]
    if not s or not wid then return 0 end
    return AD.count(s, wid)
  end
  local function same(x, y)
    for i = 1, math.max(#(x or {}), #(y or {})) do
      if ((x or {})[i] or false) ~= ((y or {})[i] or false) then return false end
    end
    return true
  end
  -- 类别：aam 空空、agm 空地（反辐射也算）、bomb / gbomb 炸弹、rkt 火箭巢、tank 副油箱
  local function catOf(w)
    if not w then return nil end
    if w.arm then return "arm" end
    if w.kind == "bomb" and w.guided then return "gbomb" end
    return w.kind
  end
  local CATN = {
    aam = { "空空导弹", "AAM" }, agm = { "空地导弹", "AGM" }, bomb = { "炸弹", "Bomb" }, gbomb = { "制导炸弹", "Guided bomb" }, rkt = { "火箭", "Rockets" },
    tank = { "副油箱", "Drop tank" }, gun = { "机炮吊舱", "Gun pod" }, sam = { "导弹", "Missile" }, arm = { "反辐射导弹", "Anti-radiation" },
  }
  -- 圆底的颜色（战雷的格子：对空灰绿、对地橙褐；规范不用蓝色，副油箱用中性灰）
  local TINT = { aam = RGB(72, 86, 76), agm = RGB(116, 82, 52), arm = RGB(116, 82, 52), bomb = RGB(104, 66, 54), gbomb = RGB(104, 66, 54),
    rkt = RGB(112, 92, 56), tank = RGB(76, 80, 80), gun = RGB(80, 80, 76), sam = RGB(72, 86, 76) }
  -- 一套挂载：挂了什么（型号 × 枚数，按出现的顺序）、一共几枚（副油箱不算；火箭巢按巢算）
  local function summary(a, load)
    local order, n, total = {}, {}, 0
    for i, wid in ipairs(load or {}) do
      local w = wid and AD.W[wid]
      if w then
        if not n[wid] then n[wid] = 0 table.insert(order, wid) end
        local c = (w.kind == "rkt") and 1 or countOf(a, i, wid)
        n[wid] += c
        if w.kind ~= "tank" then total += c end
      end
    end
    local parts = {}
    for _, wid in ipairs(order) do table.insert(parts, shortName(wid) .. " ×" .. n[wid]) end
    return parts, total, order
  end
  local function isAirOnly(load)
    for _, wid in ipairs(load or {}) do
      local w = wid and AD.W[wid]
      if w and w.kind ~= "aam" and w.kind ~= "tank" then return false end
    end
    return true
  end
  -- 性能（同整备：FlightModel.loadout + perf）：比不挂的差，满内油
  local perfCache = {}
  local function perfOf(load)
    if not (FM and FM.loadout and cur and cur.a) then return nil end
    local key = table.concat((function() local t = {} for i, w in ipairs(load) do t[i] = w or "" end return t end)(), ",")
    if perfCache[key] ~= nil then return perfCache[key] or nil end
    local ok, Lo = pcall(FM.loadout, cur.a, load, 1, { key = cur.it.key, AD = AD })
    if not ok or not Lo then perfCache[key] = false return nil end
    local r = { Lo = Lo }
    if cur.D and FM.perf and Lo.m then
      local ok2, p = pcall(FM.perf, cur.D, Lo.m, Lo.dCD0)
      if ok2 and p then r.p = p end
    end
    perfCache[key] = r
    return r
  end

  ---------------------------------------------------------------- 格子里的圆形小图（写实图；没有图的退回方块拼的正面图：圆弹体 + 十字翼 / 一圈管口）

  local function fallbackGlyph(parent, w, D)
    local g = frame(parent, U2.fromOffset(D, D), U2.fromScale(0.5, 0.5), INK, 1, "Glyph")
    g.AnchorPoint = V2(0.5, 0.5)
    local kind = w and w.kind
    local function disc(d, col, tr, name)
      local c = frame(g, U2.fromOffset(d, d), U2.fromScale(0.5, 0.5), col, tr or 0, name)
      c.AnchorPoint = V2(0.5, 0.5)
      round(c, UDim.new(0.5, 0))
      return c
    end
    if kind == "rkt" then   -- 火箭巢：一圈管口
      disc(D * 0.78, RGB(150, 154, 140), 0.05)
      for k = 0, 6 do
        local a = k / 7 * math.pi * 2
        local h = frame(g, U2.fromOffset(D * 0.16, D * 0.16), U2.new(0.5, math.cos(a) * D * 0.24, 0.5, math.sin(a) * D * 0.24), INK, 0.1)
        h.AnchorPoint = V2(0.5, 0.5)
        round(h, UDim.new(0.5, 0))
      end
    elseif kind == "tank" then
      disc(D * 0.72, RGB(176, 180, 178), 0.05)
    else   -- 导弹 / 炸弹：十字翼 + 圆弹体
      for k = 0, 1 do
        local f = frame(g, U2.fromOffset(D * 0.86, math.max(2, D * 0.06)), U2.fromScale(0.5, 0.5), RGB(210, 212, 208), 0.1)
        f.AnchorPoint = V2(0.5, 0.5)
        f.Rotation = 45 + 90 * k
      end
      disc((kind == "bomb") and D * 0.5 or D * 0.32, (kind == "bomb") and RGB(110, 116, 84) or RGB(220, 222, 218), 0)
    end
    return g
  end
  local function storeIcon(parent, wid, D)
    local w = AD.W[wid]
    local c = (w and TINT[catOf(w) or ""]) or RGB(80, 80, 80)
    local disc = frame(parent, U2.fromOffset(D, D), U2.fromScale(0.5, 0.5), c, 0, "Disc")
    disc.AnchorPoint = V2(0.5, 0.5)
    round(disc, UDim.new(0.5, 0))
    local g = Instance.new("UIGradient")   -- 上亮下暗一点（像战雷那块圆底的光）
    g.Color = ColorSequence.new(RGB(120, 120, 120), RGB(255, 255, 255))   -- 上暗下亮：凹下去的一个圆窝
    g.Rotation = 90
    g.Parent = disc
    stroke(disc, RGB(6, 7, 8), 0.2)
    local img = Instance.new("ImageLabel")
    img.Name = "Pic"
    img.BackgroundTransparency = 1
    img.Size = U2.fromScale(1, 1)
    img.ScaleType = Enum.ScaleType.Fit
    img.Parent = disc
    local ok = G.storePicOn and G.storePicOn(img, wid)
    if not ok then
      img:Destroy()
      fallbackGlyph(disc, w, D)
    end
    return disc
  end

  ---------------------------------------------------------------- 背后的飞机：机库里停着的那一架（换成选中的这一套），不在机库就自己画

  local hero = { az = math.rad(28), el = math.rad(15), M = nil, pts = nil, center = nil, dist = 60 }
  local function shapeOf(M)
    local pts = {}
    local x0, y0, z0, x1, y1, z1 = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
    for _, p in ipairs(M.model:GetDescendants()) do
      if p:IsA("BasePart") and p.Transparency < 0.95 then
        local s = p.Size / 2
        for _, c in ipairs({ { 1, 1, 1 }, { 1, 1, -1 }, { 1, -1, 1 }, { 1, -1, -1 }, { -1, 1, 1 }, { -1, 1, -1 }, { -1, -1, 1 }, { -1, -1, -1 } }) do
          local q = p.CFrame * V3(s.X * c[1], s.Y * c[2], s.Z * c[3])
          pts[#pts + 1] = q
          x0, y0, z0 = math.min(x0, q.X), math.min(y0, q.Y), math.min(z0, q.Z)
          x1, y1, z1 = math.max(x1, q.X), math.max(y1, q.Y), math.max(z1, q.Z)
        end
      end
    end
    if #pts == 0 then return nil, nil end
    return pts, V3((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
  end
  -- 取景：从 hero.az / hero.el 的方向看包围盒中心，距离按投影后正好装下
  local function fitCam()
    local c0 = hero.center or V3()
    local dir = V3(-math.sin(hero.az) * math.cos(hero.el), -math.sin(hero.el), -math.cos(hero.az) * math.cos(hero.el))
    local look = -dir
    local rt = look:Cross(V3(0, 1, 0)).Unit
    local up = rt:Cross(look).Unit
    local tanV = math.tan(math.rad(vcam.FieldOfView / 2))
    local tanH = tanV * HERO.w / HERO.h
    local need = 10
    for _, p in ipairs(hero.pts or {}) do
      local q = p - c0
      need = math.max(need, math.abs(q:Dot(rt)) / (tanH * 0.9) - q:Dot(look), math.abs(q:Dot(up)) / (tanV * 0.82) - q:Dot(look))
    end
    hero.dist = need
    vcam.CFrame = CFrame.lookAt(c0 + dir * need, c0)
  end
  local function setHeroModel(load)
    if hero.M then pcall(function() hero.M.model:Destroy() end) hero.M = nil end
    hero.pts, hero.center = nil, nil
    if not (AM and cur) then return end
    local ok, M = pcall(AM.build, cur.a, cur.team, load)
    if ok and M then
      M.model.Parent = world
      pcall(AM.pose, M, CFrame.new(), { gear = 0, bay = 1, bayS = 1, can = 0, fold = 0, thr = 0, rpm = 0, flap = 0 }, 0, world)
      hero.M = M
      hero.pts, hero.center = shapeOf(M)
    end
    fitCam()
  end
  local function showLoad(load)
    if not cur then return end
    if cur.hangar then
      if G.hangarAirLoad then pcall(G.hangarAirLoad, load) end
    else
      setHeroModel(load)
    end
  end
  -- 机库：镜头往上让（面板盖着下半屏）、略低一点从前左方看（翼下的弹看得见）
  local function hangarFrame(on)
    local S = G.hangarStage
    if not (S and S.focus and S.viewState) then return end
    if on then
      local v = S.viewState()
      pcall(S.focus, { yaw = math.pi - 0.62, pitch = 0.06, dist = (v.base or 58) * 1.18, tilt = math.rad(-14) })
    else
      pcall(S.home)
    end
  end

  ---------------------------------------------------------------- 右边、按键

  local function rowTitle(r) return r and r.title or "" end
  local function setInfo(r)
    if not (cur and r) then
      selName.Text, selSub.Text = "", ""
      return
    end
    selName.Text = rowTitle(r)
    local parts, total = summary(cur.a, r.load)
    selSub.Text = (#parts > 0) and (string.format("×%d    ", total) .. table.concat(parts, "，")) or L("不挂", "Clean")
    -- 性能参数变化（比不挂）
    local empty = {}
    for i = 1, #(cur.a.st or {}) do empty[i] = false end
    local P1, P0 = perfOf(r.load), perfOf(empty)
    local vals = {}
    if P1 and P0 then
      vals.m = (P1.Lo.ext or 0) - (P0.Lo.ext or 0)
      vals.d = (P1.Lo.dS or 0) - (P0.Lo.dS or 0)   -- 外挂的阻力面积（平方米）= 动压 1 千克力 / 平方米 时多出来的阻力（千克力），同战雷的写法
      if P1.p and P0.p then
        vals.v = ((P1.p.vAB or P1.p.vMil or 0) - (P0.p.vAB or P0.p.vMil or 0)) * 3.6
        vals.c = (P1.p.roc or 0) - (P0.p.roc or 0)
        local t1 = (P1.p.str or 0) > 0 and (2 * math.pi / P1.p.str) or 0
        local t0 = (P0.p.str or 0) > 0 and (2 * math.pi / P0.p.str) or 0
        vals.t = t1 - t0
      end
    end
    -- RCS（Rcs.lua：平视迎头 ±5° 平均；被发现的距离 ∝ σ 的四次方根）
    local rr = RCP.show(cur.a, cur.it and cur.it.key, r.load)
    if rr and AD.Rcs then
      vals.r = rr.f1 - rr.f0
      vals.k = (AD.Rcs.rangeK(rr.f1) / AD.Rcs.rangeK(rr.f0) - 1) * 100
    end
    for _, m in ipairs(PERF) do
      local v = vals[m.id]
      if v == nil then
        m.val.Text, m.mark.Text = "—", ""
        m.val.TextColor3 = FAINT
      else
        local zero = math.abs(v) < (((m.id == "d") and 5e-6) or ((m.id == "r") and 5e-5) or ((m.id == "k") and 0.5) or 0.05)
        local worse = (v > 0) == m.worseUp
        m.val.Text = (zero and string.format(m.fmt, 0):gsub("^[%+%-]", "") or string.format(m.fmt, v)) .. " " .. m.unit
        m.val.TextColor3 = zero and MUTE or TEXT
        m.mark.Text = zero and "" or (worse and "▼" or "▲")
        m.mark.TextColor3 = worse and BAD or GOOD
      end
      m.row:SetAttribute("Value", v)
    end
    note.Text = (cur.D and L("相对无挂载，满内油，1000 米", "Relative to clean, full internal fuel, 1000 m"))
      or L("直升机：只算重量和阻力", "Helicopter: weight and drag only")
  end
  local function favKey(r)
    if not r then return nil end
    if r.kind == "preset" then return r.key end
    if r.kind == "custom" then return "c" .. r.slot end
    return nil
  end
  local function isFav(r)
    local k = favKey(r)
    return k ~= nil and G.treeFav ~= nil and G.treeFav(cur.it.key, k)
  end
  local function refreshButtons()
    local k = favKey(sel)
    local on = k ~= nil and isFav(sel)
    pFav.label.Text = on and L("取消收藏标记", "Remove favorite mark") or L("添加收藏标记", "Add favorite mark")
    pFav.iconCol = on and AMBER or nil
    K.setIcon(pFav.icon, nil, on)
    pFav.off(k == nil)
    pCopy.off(not (sel and sel.load))
    pSel.off(not (sel and sel.load))
    local fn = {
      all = nil, aam = L("空空导弹", "Air-to-air missiles"), agm = L("空地导弹", "Air-to-ground missiles"), bomb = L("炸弹", "Bombs"),
      rkt = L("火箭弹", "Rockets"), tank = L("副油箱", "Drop tanks"), fav = L("收藏", "Favorites"),
    }
    pFilter.label.Text = fn[filter] and (L("筛选", "Filter") .. "    " .. fn[filter]) or L("筛选", "Filter")
  end

  ---------------------------------------------------------------- 表

  local buildRows   -- 下面定义
  local function paintRow(r)
    local on = sel == r
    TH.tween(r.r, { BackgroundColor3 = on and RGB(74, 80, 83) or (r.hover and RGB(62, 67, 70) or RGB(48, 52, 54)), BackgroundTransparency = on and 0 or (r.hover and 0.05 or 0.35) }, "hover", "hover")
    if r.selBar then r.selBar.Visible = on end
    if r.st then r.st.Color, r.st.Transparency = on and AMBER or RGB(6, 7, 8), on and 0.3 or 0.5 end
    if r.star then r.star.Visible = isFav(r) end
  end
  local function choose(r, quiet)
    if not r or not r.load then return end
    local prev = sel
    sel = r
    if prev and prev ~= r and prev.r.Parent then paintRow(prev) end
    paintRow(r)
    setInfo(r)
    refreshButtons()
    if not quiet then showLoad(r.load) end
  end
  local function apply(r)
    if not (cur and r and r.load) then return end
    local _, _, f = G.treeAirLoad(cur.it)
    G.treeSaveLoad(cur.it.key, r.load, (r.kind == "preset") and r.key or false, (r.kind == "custom" and r.fuel) or f, true)
  end
  local function inFilter(r)
    if filter == "all" then return true end
    if filter == "fav" then return isFav(r) end
    for _, wid in ipairs(r.load or {}) do
      local c = wid and catOf(AD.W[wid])
      if c == filter or (filter == "agm" and c == "arm") or (filter == "bomb" and c == "gbomb") then return true end
    end
    return false
  end

  local function buildHead(cols, cw)
    for _, c in ipairs(head:GetChildren()) do c:Destroy() end
    text(head, L("方案", "Preset"), U2.fromOffset(NAMEW - 16, HEADH), U2.fromOffset(12, 0), TH.S.tiny, MUTE, TH.F.body, nil, "HeadName")
    -- 挂点编号：战雷的数法（从左翼尖数起）；中线那一列写「中」
    for ci, si in ipairs(cols) do
      local x = NAMEW + (ci - 1) * cw
      local s = cur.a.st[si]
      local mid = math.abs(s.pos.X) < 0.3
      text(head, mid and L("中", "C") or tostring(ci), U2.fromOffset(cw, HEADH), U2.fromOffset(x, 0), TH.S.small, mid and AMBER or MUTE, TH.F.num,
        Enum.TextXAlignment.Center, "Num_" .. ci)
    end
    K.line(head, U2.fromOffset(GR.w - 8, 1), U2.fromOffset(0, HEADH - 1), 0.84, WHITE, 1, true)
  end

  buildRows = function(keepSel)
    for _, c in ipairs(tableF:GetChildren()) do if c:IsA("GuiObject") then c:Destroy() end end
    local oldSel = keepSel and sel and { kind = sel.kind, key = sel.key, slot = sel.slot } or nil
    table.clear(rows)
    sel = nil
    tip.Visible = false
    local a = cur.a
    local cols = cur.cols
    local nCols = #cols
    local cw = math.clamp(math.floor((GR.w - NAMEW - 10) / math.max(nCols, 1)), 44, 78)
    buildHead(cols, cw)
    local D = math.min(cw - 10, ROWH - 12)
    local y = 0
    local curL = G.treeAirLoad(cur.it)
    local idx = 0
    local GICON = { GroupAir = "arrow-large-up", GroupGnd = "arrow-large-down", GroupCustom = "pencil", GroupCur = "ok" }
    local function header(s, name)
      local sec, h = K.section(tableF, GICON[name or ""], s, U2.fromOffset(2, y + 3), U2.fromOffset(GR.w - 20, GROUPH - 6))
      sec.Name, h.Name = "Sec_" .. (name or "Group"), "T"
      sec:SetAttribute("Text", s)
      sec.Name = name or "Group"
      y += GROUPH
      return h
    end
    local function row(e)
      idx += 1
      local r = Instance.new("TextButton")
      r.Name = e.name
      r.AutoButtonColor = false
      r.Text = ""
      r.Size, r.Position = U2.fromOffset(NAMEW + nCols * cw, ROWH - 4), U2.fromOffset(0, y)
      r.BorderSizePixel = 0
      r.Parent = tableF
      K.skin(r, "card", { grain = false })
      e.r = r
      e.st = r:FindFirstChild("SkinS")
      e.selBar = frame(r, U2.new(0, 3, 1, 0), U2.fromOffset(0, 0), AMBER, 0, "SelBar")
      e.selBar.Visible = false
      -- 名字、下面一行：一共几枚（×N）+ 挂了什么
      local parts, total = summary(a, e.load)
      local nm = text(r, e.title, U2.fromOffset(NAMEW - 36, 20), U2.fromOffset(12, 5), TH.S.body, e.load and TEXT or MUTE, TH.F.body, nil, "Name")
      local sub = text(r, "", U2.fromOffset(NAMEW - 20, 16), U2.fromOffset(12, 27), TH.S.tiny, MUTE, TH.F.body, nil, "Sub")
      sub.RichText = true
      if e.load then
        sub.Text = string.format('<font face="RobotoCondensed" color="%s">×%d</font>  %s', hex(AMBER), total,
          (#parts > 0) and table.concat(parts, "，") or L("不挂", "Clean"))
      else
        sub.Text = e.subText or ""
      end
      e.star = K.icon(r, "fav", 13, AMBER, true, 2)
      e.star.Name, e.star.Position = "Star", U2.fromOffset(NAMEW - 24, 8)
      e.star.Visible = false
      if e.load and same(e.load, curL) then   -- 现在装着的这一套
        local tg = K.icon(r, "ok", 14, GOOD, true, 2)
        tg.Name, tg.Position = "CurTag", U2.fromOffset(NAMEW - 24, 27)
        tg:SetAttribute("Current", true)
        e.isCur = true
      end
      local _ = nm
      for ci, si in ipairs(cols) do
        local x = NAMEW + (ci - 1) * cw
        local cell = frame(r, U2.fromOffset(cw - 4, ROWH - 8), U2.fromOffset(x + 2, 2), INK, 0.72, "Cell_" .. ci)
        round(cell)
        local wid = e.load and e.load[si]
        if wid and AD.W[wid] then
          cell.BackgroundTransparency = 0.6
          cell:SetAttribute("Store", wid)
          storeIcon(cell, wid, D)
          local n = countOf(a, si, wid)
          if n > 1 then
            local nb = text(cell, "×" .. n, U2.fromOffset(28, 14), U2.new(1, -30, 1, -15), TH.S.tiny, TEXT, TH.F.num, Enum.TextXAlignment.Right, "Count")
            nb.TextStrokeTransparency, nb.TextStrokeColor3 = 0.3, INK
          end
          cell.MouseEnter:Connect(function()
            local w = AD.W[wid]
            local cat = CATN[catOf(w) or ""]
            local gd = w and w.guide and T("gds." .. w.guide)
            tip.Text = fullName(wid) .. ((n > 1) and (" ×" .. n) or "") .. (cat and ("    " .. L(cat[1], cat[2])) or "")
              .. ((gd and gd ~= "gds." .. w.guide and w.guide ~= "none") and ("    " .. gd) or "")
            local ap, sc = cell.AbsolutePosition, (fit.Scale > 0) and fit.Scale or 1
            local bp = box.AbsolutePosition
            tip.Position = U2.fromOffset((ap.X - bp.X) / sc + (cw - 4) / 2, (ap.Y - bp.Y) / sc - 4)
            tip.Visible = true
          end)
          cell.MouseLeave:Connect(function() tip.Visible = false end)
        else
          local d0 = frame(cell, U2.fromOffset(4, 4), U2.fromScale(0.5, 0.5), WHITE, 0.82, "Empty")
          d0.AnchorPoint = V2(0.5, 0.5)
          round(d0, UDim.new(0.5, 0))
        end
      end
      local lastClick = 0
      r.MouseEnter:Connect(function() e.hover = true paintRow(e) end)
      r.MouseLeave:Connect(function() e.hover = false paintRow(e) end)
      r.MouseButton1Click:Connect(function()
        if e.onClick then e.onClick() return end
        local now = os.clock()
        local dbl = sel == e and now - lastClick < 0.4
        lastClick = now
        if dbl then
          apply(e)
          G.closeLoadout()
          return
        end
        choose(e)
      end)
      if not reduced() then   -- 进场：一行一行从下面浮上来
        r.Position = U2.fromOffset(0, y + 8)
        tw(r, { Position = U2.fromOffset(0, y) }, "panel", "out", TH.stagger(idx))
      end
      table.insert(rows, e)
      paintRow(e)
      y += ROWH
      return e
    end
    -- 预设：对空的一组、对地的一组（战雷的「对地面目标」那一行分组标题）
    local airP, gndP = {}, {}
    for _, pr in ipairs(a.presets or {}) do
      local load = AD.presetLoad(a, pr.key)
      local k = "preset." .. pr.key
      local nm = T(k)
      if nm == k then nm = pr.key end
      if AD.loadNuke and AD.loadNuke(load) then nm = "☢ " .. nm end
      local e = { kind = "preset", key = pr.key, load = load, title = nm, name = "Preset_" .. pr.key }
      table.insert(isAirOnly(load) and airP or gndP, e)
    end
    -- 自定义：整备里存的「我的方案」（tree.sets[键]["1"～"3"]）
    local t = G.treeState and G.treeState()
    local sets = t and t.sets and t.sets[cur.it.key] or {}
    local custom = {}
    for i = 1, 3 do
      local v = sets[tostring(i)]
      if type(v) == "table" and type(v.l) == "table" then
        table.insert(custom, { kind = "custom", slot = i, load = AD.cleanLoad(a, v.l), fuel = AD.cleanFuel(v.f), title = string.format(L("编组方案 #%d", "Custom #%d"), i),
          name = "Custom_" .. i })
      end
    end
    -- 现在装着的不在上面任何一行（整备里一个挂点一个挂点改的）：最上面一行「当前挂载」
    local found = false
    for _, list in ipairs({ airP, gndP, custom }) do for _, e in ipairs(list) do if same(e.load, curL) then found = true end end end
    local shown = 0
    if not found and curL then
      local e = { kind = "current", load = curL, title = L("当前挂载  已修改", "Current loadout  modified"), name = "Current" }
      if inFilter(e) then
        header(L("当前挂载", "Current loadout"), "GroupCur")
        row(e)
        shown += 1
      end
    end
    local function group(list, label, gname)
      local vis = {}
      for _, e in ipairs(list) do if inFilter(e) then vis[#vis + 1] = e end end
      if #vis == 0 then return end
      header(label, gname)
      for _, e in ipairs(vis) do row(e) shown += 1 end
    end
    group(airP, L("对空中目标", "Air targets"), "GroupAir")
    group(gndP, L("对地面目标", "Ground targets"), "GroupGnd")
    group(custom, L("自定义武器", "Custom"), "GroupCustom")
    -- 自定义没满三个：最后一行「＋ 新建自定义方案」（同「创建」键）
    if #custom < 3 and filter == "all" then
      if #custom == 0 then header(L("自定义武器", "Custom"), "GroupCustom") end
      local e = { kind = "new", title = L("＋ 新建自定义方案", "+ New custom preset"), name = "CustomNew",
        subText = L("复制选中的方案，或在整备中逐个挂点配置", "Copy the selected preset, or configure each pylon in the workshop") }
      e.onClick = function() if G.loadoutCreate then G.loadoutCreate() end end
      row(e)
    end
    if shown == 0 then
      text(tableF, L("没有符合筛选的方案", "No presets match the filter"), U2.fromOffset(GR.w - 20, 30), U2.fromOffset(8, y + 6), TH.S.small, FAINT, TH.F.body, nil, "Empty")
      y += 40
    end
    tableF.CanvasSize = U2.fromOffset(0, y + 6)
    -- 选中：原来选的那一行（重建以后）> 现在装着的那一行 > 第一行
    local pick = nil
    for _, e in ipairs(rows) do
      if oldSel and e.kind == oldSel.kind and e.key == oldSel.key and e.slot == oldSel.slot then pick = e end
    end
    if not pick then for _, e in ipairs(rows) do if e.isCur and e.load then pick = pick or e end end end
    if not pick then for _, e in ipairs(rows) do if e.load then pick = pick or e end end end
    if pick then choose(pick, true) else setInfo(nil) refreshButtons() end
  end

  ---------------------------------------------------------------- 筛选

  local FILTERS = { { "all", "全部", "All" }, { "aam", "空空导弹", "Air-to-air missiles" }, { "agm", "空地导弹", "Air-to-ground missiles" },
    { "bomb", "炸弹", "Bombs" }, { "rkt", "火箭弹", "Rockets" }, { "tank", "副油箱", "Drop tanks" }, { "fav", "收藏", "Favorites" } }
  local function buildFilterPop()
    for _, c in ipairs(fPop:GetChildren()) do if c:IsA("GuiButton") then c:Destroy() end end
    local yy = 6
    for _, f in ipairs(FILTERS) do
      local b, bp = K.button(fPop, { name = "F_" .. f[1], text = L(f[2], f[3]), ts = TH.S.small, kind = "tab", size = U2.fromOffset(224, 26), pos = U2.fromOffset(6, yy), z = 6, onClick = function()
        filter = f[1]
        fPop.Visible = false
        buildRows(true)
        refreshButtons()
      end })
      if filter == f[1] then bp.set(true) end
      local _ = b
      yy += 28
    end
    fPop.Size = U2.fromOffset(236, yy + 4)
  end

  ---------------------------------------------------------------- 开、关

  local function fitScale()
    local vs = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or V2(1280, 720)
    local s = math.clamp(math.min(vs.X / 1280, vs.Y / 720), 0.82, 2.2)
    s = math.max(math.min(s, vs.X / 1240, vs.Y / 470), 0.4)
    fit.Scale = s
    W, H = vs.X / s, vs.Y / s
    box.Size = U2.fromOffset(W, H)
    P.w = math.min(W - 48, 1560)
    P.h = math.clamp(math.floor(H * 0.5), 352, 470)
    P.x, P.y = math.floor((W - P.w) / 2), math.floor(H - P.h - 18)
    panel.Size = U2.fromOffset(P.w, P.h)
    K.rebase(panel, U2.fromOffset(P.x, P.y))
    local bodyH = P.h - GR.y - 58
    local wide = P.w >= 1232 + RCP.w + 16   -- 够宽：雷达反射截面图摆进面板
    RI.x, RI.h = P.w - RI.w - 14, bodyH
    info.Position, info.Size = U2.fromOffset(RI.x, RI.y), U2.fromOffset(RI.w, RI.h)
    midLine.Position, midLine.Size = U2.fromOffset(RI.x - 12, GR.y), U2.fromOffset(1, bodyH)
    GR.w, GR.h = RI.x - 24 - GR.x - (wide and (RCP.w + 14) or 0), bodyH
    head.Size = U2.fromOffset(GR.w, HEADH)
    tableF.Size = U2.fromOffset(GR.w, GR.h - HEADH - 4)
    RCP.fits = wide or (P.y - 74 >= RCP.h)
    RCP.box.Parent = wide and panel or win
    RCP.box.Position = wide and U2.fromOffset(RI.x - 18 - RCP.w, GR.y - 4) or U2.fromOffset(P.x, 74)
    RCP.plate.Visible = not wide
    RCP.box.Shadow.Visible = not wide
    RCP.box.Visible = RCP.fits and cur ~= nil
    drag.Size = U2.fromOffset(W, P.y - 8)
    dragHint.Position = U2.fromOffset(P.x + P.w - 206, P.y - 26)
    HERO.w, HERO.h = math.min(760, W - 2 * (RCP.w + 60)), P.y - 70
    HERO.x = (W - HERO.w) / 2
    vp.Size, vp.Position = U2.fromOffset(HERO.w, HERO.h), U2.fromOffset(HERO.x, HERO.y)
    note.Visible = bodyH >= 246
    hint.Visible = P.w >= 1180
  end
  local hangarWs = false   -- 开窗时把机库界面收起来了（G.hangarWsMode），关窗时放回去
  function G.openLoadout(key)
    local it = type(key) == "string" and TT.get(key)
    local a = it and AD.get(it.play, it.key)
    if not a or not a.st or #a.st == 0 then
      if G.toast then G.toast(L("这一型没有挂点", "No hardpoints on this aircraft"), "info") end
      return false
    end
    local D = nil
    if FM and a.kind == "jet" then D = FM.get(a.id, it.key) or (a.like and FM.get(a.like)) or nil end
    local cols = {}
    for i in ipairs(a.st) do cols[#cols + 1] = i end
    table.sort(cols, function(i, j)   -- 从左翼尖到右翼尖（同一个横坐标，前面的先）
      local pi, pj = a.st[i].pos, a.st[j].pos
      if math.abs(pi.X - pj.X) > 1e-3 then return pi.X < pj.X end
      return pi.Z < pj.Z
    end)
    -- 背后是不是机库里停着的这一架（出击页打开的、机库停着别的：自己画 3D）
    local ha = G.hangarAir and G.hangarAir()
    local S = G.hangarStage
    local inHangar = ha ~= nil and ha.key == it.key and S ~= nil and S.active and S.active() == true
    cur = { it = it, a = a, D = D, cols = cols, team = me:GetAttribute("Side") or "atk", hangar = inHangar }
    table.clear(perfCache)
    filter = "all"
    fPop.Visible = false
    local nm = G.L(it.name, it.en)
    title.Text = tostring(nm)
    subT.Text = L("挂载", "Loadout") .. "    " .. ((a.kind == "heli") and L("直升机", "Helicopter") or L("固定翼", "Fixed-wing")) .. "    " .. string.format(L("%d 个挂点", "%d hardpoints"), #a.st)
    fitScale()
    gui.Enabled = true
    vp.Visible = not inHangar
    dragHint.Visible = true
    if inHangar then
      if G.hangarWsMode and not hangarWs then
        hangarWs = true
        pcall(G.hangarWsMode, true)
      end
      hangarFrame(true)
    else
      hero.az, hero.el = math.rad(28), math.rad(15)
    end
    buildRows(false)
    if not inHangar and sel then setHeroModel(sel.load) elseif not inHangar then setHeroModel(G.treeAirLoad(it)) end
    if not reduced() then   -- 面板从下面滑上来
      K.enter(panel, "down", 1, 26)
    end
    return true
  end
  function G.closeLoadout()
    if not gui.Enabled then return end
    gui.Enabled = false
    fPop.Visible = false
    tip.Visible = false
    if cur and cur.hangar then
      if G.hangarAirLoad then pcall(G.hangarAirLoad, nil) end   -- 背后的飞机换回存着的那套
      hangarFrame(false)
    end
    if hangarWs then
      hangarWs = false
      if G.hangarWsMode then pcall(G.hangarWsMode, false) end
    end
    if hero.M then pcall(function() hero.M.model:Destroy() end) hero.M = nil end
    cur, sel = nil, nil
    table.clear(rows)
    if G.refreshLineup then pcall(G.refreshLineup) end   -- 机库里摆的飞机、阵容卡（☢）按新挂载
  end
  G.loadoutOpen = function() return gui.Enabled end
  -- 测试用：选中的那一行、筛选、每一行
  G.loadoutState = function()
    return { sel = sel and { kind = sel.kind, key = sel.key, slot = sel.slot, name = sel.r and sel.r.Name, load = sel.load } or nil, filter = filter,
      rows = rows, hangar = cur and cur.hangar, a = cur and cur.a }
  end
  -- 创建：去整备的挂载页一个挂点一个挂点配（存成「我的方案」）
  G.loadoutCreate = function()
    local it = cur and cur.it
    G.closeLoadout()
    if it and G.openWorkshop then pcall(G.openWorkshop, it, "arms") end
  end

  bBack.MouseButton1Click:Connect(G.closeLoadout)
  bSel.MouseButton1Click:Connect(function()
    if not (sel and sel.load) then return end
    apply(sel)
    G.closeLoadout()
  end)
  bCreate.MouseButton1Click:Connect(function() G.loadoutCreate() end)
  bFilter.MouseButton1Click:Connect(function()
    if fPop.Visible then fPop.Visible = false return end
    buildFilterPop()
    fPop.Visible = true
  end)
  bFav.MouseButton1Click:Connect(function()
    local k = favKey(sel)
    if not (cur and k and G.treeSaveFav) then return end
    G.treeSaveFav(cur.it.key, k, not isFav(sel))
    paintRow(sel)
    refreshButtons()
    if filter == "fav" then buildRows(true) end
  end)
  -- 复制：选中那一套存成一个自定义方案（第一个空着的；三个都满了提示）
  bCopy.MouseButton1Click:Connect(function()
    if not (cur and sel and sel.load and G.treeSaveSet) then return end
    local t = G.treeState and G.treeState()
    local sets = t and t.sets and t.sets[cur.it.key] or {}
    local slot = nil
    for i = 1, 3 do if not slot and type(sets[tostring(i)]) ~= "table" then slot = i end end
    if not slot then
      if G.toast then G.toast(L("自定义方案已满", "Custom presets are full"), "info") end
      return
    end
    local _, _, f = G.treeAirLoad(cur.it)
    G.treeSaveSet(cur.it.key, slot, sel.load, (sel.kind == "custom" and sel.fuel) or f)
    filter = "all"
    sel = { kind = "custom", slot = slot }
    buildRows(true)
    if G.toast then G.toast(string.format(L("已复制到自定义方案 #%d", "Copied to custom preset #%d"), slot), "info") end
  end)

  -- 拖着转：机库里转机库的镜头，不在机库转自己画的 3D
  local dragging, lastX, lastY = false, 0, 0
  drag.InputBegan:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
      dragging, lastX, lastY = true, io.Position.X, io.Position.Y
      dragHint.Visible = false
      fPop.Visible = false
    end
  end)
  UIS.InputChanged:Connect(function(io)
    if not dragging or not cur then return end
    if io.UserInputType == Enum.UserInputType.MouseMovement or io.UserInputType == Enum.UserInputType.Touch then
      local dx, dy = io.Position.X - lastX, io.Position.Y - lastY
      lastX, lastY = io.Position.X, io.Position.Y
      if cur.hangar then
        local S = G.hangarStage
        if S and S.drag then pcall(S.drag, dx, dy) end
      else
        hero.az -= dx * 0.009
        hero.el = math.clamp(hero.el + dy * 0.006, math.rad(-35), math.rad(40))
        fitCam()
      end
    end
  end)
  UIS.InputEnded:Connect(function(io)
    if dragging and (io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch) then dragging = false end
  end)
  UIS.InputBegan:Connect(function(io)
    if not gui.Enabled then return end
    if io.KeyCode == Enum.KeyCode.Escape then
      if fPop.Visible then fPop.Visible = false else G.closeLoadout() end
    end
  end)
  local cam = workspace.CurrentCamera
  if cam then cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
    if not gui.Enabled then return end
    fitScale()
    if cur then
      buildRows(true)
      if not cur.hangar then fitCam() end
    end
  end) end
  local _ = { perfHead, hint, INK, bCopy, bSel, H }
end

return LoadoutWin
