--!optimize 2
-- 建国（客户端）——指挥台界面（用户 12-07：深色底、细线条、数字等宽、字少，建造卡用真 3D 模型预览，不用表情符号和发光渐变）。
--   颜色、字体、透明度全从 Theme（docs/style.md）：中性深灰的面板、1 像素白细线、颜色只表意思（自己 / 好 = 绿、敌人 / 坏 = 红、进行中 / 注意 = 琥珀）
--   顶栏：国色条 + 国名 · 钟点和打了多久 · 资金 · 电力（条）· 人口
--   右栏：小地图（Mini.lua）· 八个页签（经济 城市 军事 防御 研究 步兵 车辆 空中）· 两列建造卡（研究卡打勾表示研究完）· 三个支援技能
--   左下：选中的单位 / 建筑（3D 小图、名字型号、血、克 / 怕、命令键）
--   战场上：选中的和受了伤的单位头上一根细血条、拖框、鼠标旁边「右键会做什么」两个字、正上方的提示
local UI = {}

function UI.init(C)
  local Players = game:GetService("Players")
  local UIS = game:GetService("UserInputService")
  local D, Th = C.D, C.Theme
  local T, F, S, A = Th.C, Th.F, Th.S, Th.A
  local L = C.G.L or function(zh) return zh end
  local U2, RGB = UDim2.new, Color3.fromRGB
  local floor, max, min = math.floor, math.max, math.min
  local cam = workspace.CurrentCamera
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")

  local gui = Instance.new("ScreenGui")
  gui.Name = "RtsHud"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.DisplayOrder = 5
  gui.Enabled = false
  gui.Parent = pg
  C.hud = gui
  -- 缩放：每块面板贴着自己那条屏幕边（锚点在边上）自己缩，整屏宽 / 高的那几块按缩放反算大小
  local scales = {}
  local function scaled(f)
    local sc = Instance.new("UIScale")
    sc.Parent = f
    scales[#scales + 1] = sc
    return f
  end
  local UIK = 1
  local relayout   -- 下面定义
  -- 世界里跟着单位的东西（血条、鼠标旁的字）：不缩放
  local world = Instance.new("ScreenGui")
  world.Name = "RtsWorldHud"
  world.ResetOnSpawn = false
  world.IgnoreGuiInset = true
  world.DisplayOrder = 4
  world.Enabled = false
  world.Parent = pg

  ---------------------------------------------------------------- 小工具

  local K = {}
  C.ui = K
  function K.frame(parent, size, pos, color, tr, z)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or U2()
    f.BackgroundColor3 = color or T.PANEL
    f.BackgroundTransparency = tr or A.panel
    f.BorderSizePixel = 0
    if z then f.ZIndex = z end
    f.Parent = parent
    return f
  end
  function K.line(parent, size, pos, tr, col)
    return K.frame(parent, size, pos, col or T.LINE, tr or A.line)
  end
  function K.stroke(o, tr, col)
    local s = Instance.new("UIStroke")
    s.Color = col or T.LINE
    s.Transparency = tr or A.line
    s.Thickness = 1
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = o
    return s
  end
  function K.text(parent, str, size, font, col, xa, pos, sz)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Text = str or ""
    l.TextSize = size or S.body
    l.Font = font or F.body
    l.TextColor3 = col or T.TEXT
    l.TextXAlignment = xa or Enum.TextXAlignment.Left
    l.Size = sz or U2(1, 0, 0, (size or S.body) + 4)
    l.Position = pos or U2()
    l.Parent = parent
    return l
  end
  function K.button(parent, str, size, pos, primary)
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Size, b.Position = size, pos or U2()
    b.BackgroundColor3 = primary and T.SEL or T.RAISE
    b.BackgroundTransparency = primary and 0 or 0.25
    b.BorderSizePixel = 0
    b.Text = str
    b.TextSize = S.body
    b.Font = F.body
    b.TextColor3 = T.TEXT
    b.Parent = parent
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, Th.R)
    c.Parent = b
    b.MouseEnter:Connect(function() b.BackgroundTransparency = primary and 0 or 0.05 end)
    b.MouseLeave:Connect(function() b.BackgroundTransparency = primary and 0 or 0.25 end)
    return b
  end
  -- 键位小框（14 × 14，等宽 12 灰）
  function K.key(parent, k, pos)
    local f = K.frame(parent, U2(0, 14, 0, 14), pos, T.PANEL, 1)
    K.stroke(f, 0.6, T.MUTE)
    local t = K.text(f, k, S.tiny, F.mono, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, -1), U2(1, 0, 1, 0))
    t.TextYAlignment = Enum.TextYAlignment.Center
    return f
  end
  local function fmtT(sec)
    sec = floor(sec)
    return string.format("%02d:%02d", floor(sec / 60), sec % 60)
  end
  K.fmtT = fmtT

  -- 3D 小图：ViewportFrame 里放一份模型，镜头四分之三角度看过去
  function K.preview(parent, model, size, pos, yawDeg)
    local vp = Instance.new("ViewportFrame")
    vp.Size, vp.Position = size, pos or U2()
    vp.BackgroundTransparency = 1
    vp.Ambient = RGB(150, 150, 150)
    vp.LightColor = RGB(255, 246, 232)
    vp.LightDirection = Vector3.new(-0.6, -1, -0.4)
    vp.Parent = parent
    if not model then return vp end
    local wm = Instance.new("WorldModel")
    wm.Parent = vp
    model.Parent = wm
    local ok, cf, ext = pcall(function() return model:GetBoundingBox() end)
    if not ok then cf, ext = CFrame.new(), Vector3.new(6, 4, 6) end
    local r = max(ext.X, ext.Z, ext.Y * 1.4) * 0.62
    local c = Instance.new("Camera")
    c.FieldOfView = 30
    local yaw = math.rad(yawDeg or 145)
    local dir = Vector3.new(math.sin(yaw), 0.62, math.cos(yaw)).Unit
    c.CFrame = CFrame.lookAt(cf.Position + dir * r * 3.2, cf.Position + Vector3.new(0, -ext.Y * 0.08, 0))
    c.Parent = vp
    vp.CurrentCamera = c
    return vp
  end

  ---------------------------------------------------------------- 顶栏

  local top = scaled(K.frame(gui, U2(1, 0, 0, 34), U2(), T.PANEL, A.panel))
  top.Active = true
  K.line(top, U2(1, 0, 0, 1), U2(0, 0, 1, -1))
  local nBar = K.frame(top, U2(0, 4, 0, 18), U2(0, 14, 0, 8), T.GOOD, 0)
  local nName = K.text(top, "", S.body, F.body, T.TEXT, nil, U2(0, 26, 0, 7), U2(0, 260, 0, 20))
  local nCamp = K.text(top, "", S.tiny, F.mono, T.MUTE, nil, U2(0, 26, 0, 7), U2(0, 260, 0, 20))
  local clock = K.text(top, "", S.body, F.mono, T.TEXT, Enum.TextXAlignment.Center, U2(0.5, -90, 0, 7), U2(0, 100, 0, 20))
  local elapsed = K.text(top, "", S.small, F.mono, T.MUTE, Enum.TextXAlignment.Left, U2(0.5, 12, 0, 8), U2(0, 80, 0, 18))
  local function readout(x, label)
    local l = K.text(top, label, S.tiny, F.cond, T.MUTE, Enum.TextXAlignment.Right, U2(1, x, 0, 9), U2(0, 40, 0, 16))
    local v = K.text(top, "", S.sub, F.mono, T.TEXT, Enum.TextXAlignment.Left, U2(1, x + 46, 0, 6), U2(0, 110, 0, 22))
    return l, v
  end
  -- 第八十七包：读数整体左挪 70，右头放「设置」
  local _, cash = readout(-630, L("资金", "Funds"))
  local _, power = readout(-450, L("电力", "Power"))
  local powBar = K.frame(top, U2(0, 64, 0, 3), U2(1, -404 + 76, 0, 25), T.LINE, 0.85)
  local powFill = K.frame(powBar, U2(0.5, 0, 1, 0), U2(), T.GOOD, 0)
  local _, popv = readout(-260, L("人口", "Pop"))
  local prefsB = K.button(top, L("设置", "Settings"), U2(0, 60, 0, 24), U2(1, -70, 0, 5))
  prefsB.TextSize = S.small
  prefsB.MouseButton1Click:Connect(function() if C.openPrefs then C.openPrefs() end end)
  local cashShown = 0

  ---------------------------------------------------------------- 右栏：小地图 + 页签 + 建造卡 + 支援

  local RW = 320
  local right = scaled(K.frame(gui, U2(0, RW, 1, -34), U2(1, 0, 0, 34), T.PANEL, A.panel))
  right.AnchorPoint = Vector2.new(1, 0)
  right.Active = true
  K.line(right, U2(0, 1, 1, 0), U2())
  C.miniHolder = K.frame(right, U2(0, RW - 16, 0, RW - 16), U2(0, 8, 0, 8), T.BG, 0)
  K.stroke(C.miniHolder, 0.7)
  local tabsY = RW
  local tabs = K.frame(right, U2(1, -16, 0, 30), U2(0, 8, 0, tabsY), T.PANEL, 1)
  local tabBtns = {}
  C.tab = "eco"
  -- 支援技能七个（第六十七包）：两列、每列四行
  local SUP_ROWS = math.ceil(#D.SUPPORT_ORDER / 2)
  local SUP_H = SUP_ROWS * 32 + 6
  local grid = Instance.new("ScrollingFrame")
  grid.Size = U2(1, -16, 1, -(tabsY + 40 + SUP_H + 16))
  grid.Position = U2(0, 8, 0, tabsY + 38)
  grid.BackgroundTransparency = 1
  grid.BorderSizePixel = 0
  grid.ScrollBarThickness = 3
  grid.ScrollBarImageColor3 = T.MUTE
  grid.CanvasSize = U2()
  grid.AutomaticCanvasSize = Enum.AutomaticSize.Y
  grid.Parent = right
  local gl = Instance.new("UIGridLayout")
  gl.CellSize = U2(0, 148, 0, 118)
  gl.CellPadding = U2(0, 8, 0, 8)
  gl.SortOrder = Enum.SortOrder.LayoutOrder
  gl.Parent = grid

  -- 支援技能（最下面两列：火箭炮齐射、无人机侦察、机降突击、电子干扰、地毯轰炸、侦察卫星、战术导弹）
  local sup = K.frame(right, U2(1, -16, 0, SUP_H), U2(0, 8, 1, -(SUP_H + 10)), T.PANEL, 0.35)
  K.stroke(sup, A.line)
  local supRows = {}
  for i, which in ipairs(D.SUPPORT_ORDER) do
    local spd = D.SUPPORT[which]
    local col, rowI = (i - 1) % 2, math.floor((i - 1) / 2)
    local row = K.frame(sup, U2(0.5, -2, 0, 32), U2(col * 0.5, 1, 0, 3 + rowI * 32), T.PANEL, 1)
    if rowI > 0 then K.line(row, U2(1, -12, 0, 1), U2(0, 6, 0, 0), 0.9) end
    local nm = K.text(row, L(spd.name, which), S.small, F.body, T.TEXT, nil, U2(0, 8, 0, 2), U2(1, -56, 0, 16))
    local fromName = D.B[spd.from] and D.B[spd.from].name or ""
    local sb = K.text(row, fromName, S.tiny, F.cond, T.MUTE, nil, U2(0, 8, 0, 17), U2(1, -12, 0, 13))
    sb.TextTruncate = Enum.TextTruncate.AtEnd
    local tt = K.text(row, "", S.small, F.mono, T.MUTE, Enum.TextXAlignment.Right, U2(1, -54, 0, 3), U2(0, 48, 0, 16))
    local ln = K.frame(row, U2(0, 0, 0, 2), U2(0, 0, 1, -2), T.WARN, 0)
    local btn = Instance.new("TextButton")
    btn.Size = U2(1, 0, 1, 0)
    btn.BackgroundTransparency = 1
    btn.Text = ""
    btn.Parent = row
    btn.MouseButton1Click:Connect(function()
      local m = C.meState
      local sp = m and m.sp and m.sp[which]
      if not (sp and sp.ok and sp.left <= 0) then return end
      if which == "satellite" then
        C.cmd("support", which, 0, 0)   -- 卫星不用点位置
      else
        C.mode, C.modeArg = "support", which
      end
    end)
    supRows[which] = { name = nm, sub = sb, t = tt, line = ln, from = fromName, tip = spd.tip or "" }
  end

  -- 卡片
  local cards = {}
  C.uiCards = cards   -- 第八十五包：新手引导（Guide.lua）给该点的那张卡描边
  local function lockName(k)
    local b = D.B[k] or D.R[k]
    return b and b.name or k
  end
  local function previewModel(key)
    if D.U[key] and C.unitPreview then return C.unitPreview(key) end
    if D.B[key] and C.bldPreview then return C.bldPreview(key) end
    return nil
  end
  local function makeCard(key, order)
    local isU = D.U[key] ~= nil
    local isR = D.R[key] ~= nil
    local def = D.U[key] or D.B[key] or D.R[key]
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.LayoutOrder = order
    b.BackgroundColor3 = T.PANEL
    b.BackgroundTransparency = 0.35
    b.BorderSizePixel = 0
    b.Parent = grid
    local st = K.stroke(b, A.line)
    -- 图后面的横向柔光
    local glow = K.frame(b, U2(1, 0, 0, 78), U2(0, 0, 0, 2), RGB(255, 255, 255), 0.92)
    local gr = Instance.new("UIGradient")
    gr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(1, 1) })
    gr.Parent = glow
    -- 研究卡：用它管的那种单位当图
    local ok, mdl = pcall(previewModel, isR and (def.icon or "rifle") or key)
    local vp = K.preview(b, ok and mdl or nil, U2(1, 0, 0, 80), U2(0, 0, 0, 0), (isU or isR) and 145 or 150)
    local name = K.text(b, def.name, S.small, F.cond, T.TEXT, nil, U2(0, 8, 0, 80), U2(1, -56, 0, 17))
    local sub = K.text(b, "", S.tiny, F.cond, T.MUTE, nil, U2(0, 8, 0, 97), U2(1, -12, 0, 15))
    sub.TextTruncate = Enum.TextTruncate.AtEnd
    local cost = K.text(b, tostring(def.cost), S.tiny, F.mono, T.MUTE, Enum.TextXAlignment.Right, U2(1, -52, 0, 81), U2(0, 44, 0, 16))
    local cnt = K.text(b, "", S.body, F.mono, T.TEXT, Enum.TextXAlignment.Right, U2(1, -40, 0, 4), U2(0, 32, 0, 18))
    local pct = K.text(b, "", S.small, F.mono, T.WARN, Enum.TextXAlignment.Center, U2(0, 0, 0, 30), U2(1, 0, 0, 18))
    local dim = K.frame(b, U2(1, 0, 0, 80), U2(), RGB(0, 0, 0), 1)
    dim.ZIndex = 2
    pct.ZIndex = 3
    local bar = K.frame(b, U2(0, 0, 0, 2), U2(0, 0, 1, -2), T.WARN, 0)
    bar.ZIndex = 3
    local c = { key = key, btn = b, stroke = st, vp = vp, name = name, sub = sub, cost = cost, cnt = cnt, pct = pct, dim = dim, bar = bar, isU = isU, isR = isR, def = def }
    b.MouseEnter:Connect(function() c.hover = true end)
    b.MouseLeave:Connect(function() c.hover = false end)
    b.MouseButton1Click:Connect(function()
      local m = C.meState
      if not m then return end
      if D.B[key] and D.B[key].wall then
        if m.unl[key] then C.startPlace(key) end
        return
      end
      if c.ready then C.startPlace(key) return end
      if isR then
        if not (m.upg and m.upg[key]) then C.cmd("queue", key, 1) end
        return
      end
      local n = (UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.RightShift)) and 5 or 1
      C.cmd("queue", key, n)
    end)
    b.MouseButton2Click:Connect(function() C.cmd("dequeue", key) end)
    cards[key] = c
    return c
  end
  local function showTab(id)
    C.tab = id
    for _, c in pairs(cards) do c.btn.Visible = false end
    local list = D.B_ORDER[id] or D.U_ORDER[id] or ((id == "res") and D.R_ORDER) or {}
    for i, key in ipairs(list) do
      local c = cards[key] or makeCard(key, i)
      c.btn.LayoutOrder = i
      c.btn.Visible = true
    end
    for tid, tb in pairs(tabBtns) do
      local on = tid == id
      tb.btn.BackgroundTransparency = on and 0 or 1
      tb.label.TextColor3 = on and T.TEXT or T.MUTE
    end
  end
  for i, t in ipairs(D.TABS) do
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(1 / #D.TABS, -2, 1, 0)
    b.Position = U2((i - 1) / #D.TABS, 1, 0, 0)
    b.BackgroundColor3 = T.SEL
    b.BackgroundTransparency = 1
    b.BorderSizePixel = 0
    b.Parent = tabs
    local lab = K.text(b, L(t.name, t.id), S.small, F.cond, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, 6), U2(1, 0, 0, 17))
    local prog = K.frame(b, U2(0, 0, 0, 2), U2(0, 0, 1, -2), T.WARN, 0)
    tabBtns[t.id] = { btn = b, label = lab, prog = prog }
    b.MouseButton1Click:Connect(function() showTab(t.id) end)
  end
  K.line(tabs, U2(1, 0, 0, 1), U2(0, 0, 1, 0))
  C.showTab = showTab

  -- 每 0.1 秒刷新卡片
  local function refreshCards()
    local m = C.meState
    if not m then return end
    local camp = C.camp or "west"
    local tabProg = {}
    -- 每个页签下面一根细线：那一页正在造的（建筑队列分到经济 / 城市 / 军事三页）
    for _, q in pairs(m.q or {}) do
      local head = q[1]
      local tid = head and D.tabOf(head.k)
      if tid then tabProg[tid] = head.r and 1 or head.p end
    end
    for tid, tb in pairs(tabBtns) do
      local p = tabProg[tid]
      tb.prog.Size = U2(p or 0, 0, 0, 2)
      tb.prog.BackgroundColor3 = (p == 1) and T.TEXT or T.WARN
    end
    for key, c in pairs(cards) do
      if c.btn.Visible then
        local cat = D.catOf(key)
        local q = m.q and m.q[cat] or {}
        local n, prog, ready = 0, nil, false
        for i, it in ipairs(q) do
          if it.k == key then
            n += 1
            if i == 1 then prog = it.p ready = it.r == true end
          end
        end
        c.ready = ready
        local unl = m.unl and m.unl[key]
        local need = m.need and m.need[key]
        c.sub.Text = D.subOf(key, camp, C.nations[C.you] and C.nations[C.you].gen) or (c.def.tip or "")
        local done = c.isR and m.upg and m.upg[key]
        if done then
          c.btn.BackgroundTransparency = 0.5
          c.name.TextColor3 = T.MUTE
          c.vp.ImageTransparency = 0.3
          c.cost.Text = L("已完成", "Done")
          c.cost.Size = U2(0, 60, 0, 16)
          c.cost.Position = U2(1, -68, 0, 81)
          c.cost.TextColor3 = T.GOOD
        elseif not unl then
          c.btn.BackgroundTransparency = 0.6
          c.name.TextColor3 = T.FAINT
          c.vp.ImageTransparency = 0.65
          c.cost.Text = need and (L("需 ", "Needs ") .. lockName(need)) or ""
          c.cost.Size = U2(0, 120, 0, 16)
          c.cost.Position = U2(1, -128, 0, 81)
          c.cost.TextColor3 = T.FAINT
        else
          c.btn.BackgroundTransparency = 0.35
          c.name.TextColor3 = T.TEXT
          c.vp.ImageTransparency = 0
          c.cost.Text = tostring(c.def.cost)
          c.cost.Size = U2(0, 44, 0, 16)
          c.cost.Position = U2(1, -52, 0, 81)
          c.cost.TextColor3 = (m.cr >= c.def.cost) and T.MUTE or T.BAD
        end
        c.cnt.Text = (n > 1) and ("×" .. n) or ""
        if ready then
          c.pct.Text = L("就绪", "Ready")
          c.dim.BackgroundTransparency = 0.65
          c.bar.Size = U2(1, 0, 0, 2)
          c.stroke.Color = T.WARN
          c.stroke.Transparency = 0
        elseif prog then
          c.pct.Text = string.format("%d%%", floor(prog * 100))
          c.dim.BackgroundTransparency = 0.5
          c.bar.Size = U2(prog, 0, 0, 2)
          c.stroke.Color = T.LINE
          c.stroke.Transparency = c.hover and A.lineHi or A.line
        else
          c.pct.Text = ""
          c.dim.BackgroundTransparency = 1
          c.bar.Size = U2(0, 0, 0, 2)
          c.stroke.Color = T.LINE
          c.stroke.Transparency = c.hover and A.lineHi or A.line
        end
      end
    end
    -- 支援技能
    for which, r in pairs(supRows) do
      local sp = m.sp and m.sp[which]
      local cd = D.SUPPORT[which].cd
      if not sp or not sp.ok then
        r.name.TextColor3 = T.FAINT
        r.sub.Text = L("需 ", "Needs ") .. r.from
        r.t.Text = "—"
        r.t.TextColor3 = T.FAINT
        r.line.Size = U2(0, 0, 0, 2)
      elseif sp.left > 0 then
        r.name.TextColor3 = T.TEXT
        r.sub.Text = r.from
        r.t.Text = fmtT(sp.left)
        r.t.TextColor3 = T.MUTE
        r.line.Size = U2(math.clamp(1 - sp.left / cd, 0, 1), 0, 0, 2)
      else
        r.name.TextColor3 = T.TEXT
        r.sub.Text = r.tip
        local armed = C.mode == "support" and C.modeArg == which
        r.t.Text = armed and L("选点", "Target") or L("就绪", "Ready")
        r.t.TextColor3 = T.WARN
        r.line.Size = U2(1, 0, 0, 2)
      end
    end
    if m.sat then
      local r = supRows.satellite
      if r then r.t.Text = L("过顶", "Active") r.t.TextColor3 = T.GOOD end
    end
  end

  ---------------------------------------------------------------- 左下：选中

  local selP = scaled(K.frame(gui, U2(0, 660, 0, 134), U2(0, 12, 1, -12), T.PANEL, A.panel))
  selP.AnchorPoint = Vector2.new(0, 1)
  selP.Active = true
  K.stroke(selP, A.line)
  selP.Visible = false
  local selBody = K.frame(selP, U2(1, 0, 1, 0), U2(), T.PANEL, 1)
  local function clearSelBody()
    for _, ch in ipairs(selBody:GetChildren()) do ch:Destroy() end
  end
  local selHp = {}
  local function chip(parent, str, x, col)
    local f = K.frame(parent, U2(0, 0, 0, 18), U2(0, x, 0, 0), T.PANEL, 1)
    f.AutomaticSize = Enum.AutomaticSize.X
    K.stroke(f, 0.55, col or T.MUTE)
    local t = K.text(f, str, S.tiny, F.cond, col or T.MUTE, Enum.TextXAlignment.Center, U2(), U2(0, 0, 1, 0))
    t.AutomaticSize = Enum.AutomaticSize.X
    local pad = Instance.new("UIPadding")
    pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 6), UDim.new(0, 6)
    pad.Parent = f
    return f
  end
  local function cmdBtn(parent, str, key, x, y, f)
    local b = K.button(parent, "", U2(0, 96, 0, 26), U2(0, x, 0, y))
    K.key(b, key, U2(0, 6, 0, 6))
    local lab = K.text(b, str, S.small, F.body, T.TEXT, nil, U2(0, 26, 0, 4), U2(1, -28, 0, 18))
    lab.TextTruncate = Enum.TextTruncate.AtEnd
    b.MouseButton1Click:Connect(f)
    return b, lab
  end
  -- 第六十七包：会变的那几样（技能冷却、载员几个人）
  local selDyn = {}
  local X1, X2 = 458, 556
  local function hasArc(def)
    for _, wk in ipairs(def.weapons or {}) do
      local w = D.W[wk]
      if w and w.arc and w.ground then return true end
    end
    return false
  end
  -- 单位的额外命令（第二列）：技能、卸载、对地面开炮
  local function unitExtras(us, x)
    local y = 10
    local kind = C.selAbility and C.selAbility(us)
    if kind then
      local A = D.ABIL[kind]
      local b, lab = cmdBtn(selBody, L(A.name, kind), "Q", x, y, function() if C.useAbility then C.useAbility() end end)
      selDyn[#selDyn + 1] = { kind = "abil", btn = b, label = lab, us = us, ab = kind, name = L(A.name, kind) }
      y += 30
    end
    local cargo, arc = false, false
    for _, v in ipairs(us) do
      if v.def.cargo then cargo = true end
      if hasArc(v.def) then arc = true end
    end
    if cargo then
      cmdBtn(selBody, L("卸载", "Unload"), "E", x, y, function() C.cmd("unload", C.myUnitIds()) end)
      y += 30
    end
    if arc then
      cmdBtn(selBody, L("炮击地面", "Fire at"), "T", x, y, function() C.mode = "fireAt" end)
      y += 30
    end
  end
  local function hpCol(f) return (f > 0.5) and T.GOOD or ((f > 0.25) and T.WARN or T.BAD) end
  local function buildSel()
    clearSelBody()
    table.clear(selHp)
    table.clear(selDyn)
    local us, b = C.selList()
    if #us == 0 and not b then
      selP.Visible = false
      return
    end
    selP.Visible = true
    if #us == 1 or (b and #us == 0) then
      local v = us[1] or b
      local isB = v == b
      local def = v.def
      local key = v.key
      local okM, mdl = pcall(function() return isB and C.bldPreview and C.bldPreview(key, C.campOf(v.owner)) or (C.unitPreview and C.unitPreview(key, C.campOf(v.owner), v.id)) end)
      K.preview(selBody, okM and mdl or nil, U2(0, 150, 0, 118), U2(0, 8, 0, 8), 145)
      local rel = C.rel(v.owner)
      K.text(selBody, def.name, S.sub, F.body, (rel == "enemy") and T.BAD or T.TEXT, nil, U2(0, 170, 0, 10), U2(0, 220, 0, 22))
      local subT = isB and (def.tip or "") or (D.subOf(key, C.campOf(v.owner), C.nations[v.owner] and C.nations[v.owner].gen) or def.tip or "")
      K.text(selBody, subT, S.tiny, F.cond, T.MUTE, nil, U2(0, 170, 0, 33), U2(0, 220, 0, 16))
      local hpL = K.text(selBody, "", S.small, F.mono, T.TEXT, nil, U2(0, 170, 0, 54), U2(0, 140, 0, 18))
      local bar = K.frame(selBody, U2(0, 160, 0, 3), U2(0, 170, 0, 75), T.LINE, 0.85)
      local fill = K.frame(bar, U2(1, 0, 1, 0), U2(), T.GOOD, 0)
      selHp[1] = { v = v, label = hpL, fill = fill, max = def.hp }
      -- 克 / 怕
      local y = 88
      if def.good and #def.good > 0 then
        K.text(selBody, L("克", "Beats"), S.tiny, F.cond, T.MUTE, nil, U2(0, 170, 0, y + 1), U2(0, 20, 0, 16))
        local x = 192
        for _, g in ipairs(def.good) do
          local cf = chip(selBody, g, x, T.GOOD)
          cf.Position = U2(0, x, 0, y)
          x += 8 + 12 * utf8.len(g) + 12
        end
      end
      if def.weak and #def.weak > 0 then
        local x0 = 330
        K.text(selBody, L("怕", "Weak"), S.tiny, F.cond, T.MUTE, nil, U2(0, x0, 0, y + 1), U2(0, 20, 0, 16))
        local x = x0 + 22
        for _, g in ipairs(def.weak) do
          local cf = chip(selBody, g, x, T.BAD)
          cf.Position = U2(0, x, 0, y)
          x += 8 + 12 * utf8.len(g) + 12
        end
      end
      -- 老兵星数、载员
      if not isB and (v.rank or 0) > 0 then
        K.text(selBody, string.rep("★", v.rank) .. "  " .. L(D.RANK.names[v.rank + 1], "Rank " .. v.rank), S.tiny, F.cond, T.WARN, nil, U2(0, 340, 0, 54), U2(0, 110, 0, 16))
      end
      if def.cargo then
        local cl = K.text(selBody, "", S.tiny, F.mono, T.MUTE, nil, U2(0, 340, 0, 70), U2(0, 110, 0, 16))
        selDyn[#selDyn + 1] = { kind = "cargo", v = v, isB = isB, label = cl }
      end
      if rel == "self" then
        if isB then
          cmdBtn(selBody, L("修理", "Repair"), "R", X1, 10, function() C.cmd("repair", v.id) end)
          cmdBtn(selBody, L("卖掉", "Sell"), "Del", X1, 40, function() C.cmd("sell", v.id) C.clearSel() end)
          if def.makes then cmdBtn(selBody, L("设为主厂", "Primary"), "P", X1, 70, function() C.cmd("primary", v.id) end) end
          if def.cargo then cmdBtn(selBody, L("清空碉堡", "Empty"), "E", X2, 10, function() C.cmd("unloadB", v.id) end) end
        else
          cmdBtn(selBody, L("攻击移动", "A-move"), "F", X1, 10, function() C.mode = "am" end)
          cmdBtn(selBody, L("停止", "Stop"), "X", X1, 40, function() C.cmd("stop", C.myUnitIds()) end)
          if def.deploys then cmdBtn(selBody, L("展开", "Deploy"), "V", X1, 70, function() C.cmd("deploy", C.myUnitIds()) end)
          else cmdBtn(selBody, L("驻守", "Hold"), "G", X1, 70, function() C.cmd("guard", C.myUnitIds()) end) end
          unitExtras({ v }, X2)
        end
      end
      return
    end
    -- 多个：按种类一格一格（名字 × 数目、一根总血条）
    local groups, order = {}, {}
    for _, v in ipairs(us) do
      local g = groups[v.key]
      if not g then g = { key = v.key, list = {} } groups[v.key] = g order[#order + 1] = g end
      g.list[#g.list + 1] = v
    end
    table.sort(order, function(a, b2) return D.U[a.key].cost > D.U[b2.key].cost end)
    for i, g in ipairs(order) do
      if i > 8 then break end
      local col, row = (i - 1) % 4, floor((i - 1) / 4)
      local f = K.frame(selBody, U2(0, 104, 0, 52), U2(0, 10 + col * 110, 0, 10 + row * 58), T.PANEL, 0.35)
      K.stroke(f, A.line)
      K.text(f, D.U[g.key].name, S.tiny, F.cond, T.TEXT, nil, U2(0, 6, 0, 4), U2(1, -40, 0, 16))
      K.text(f, "×" .. #g.list, S.body, F.mono, T.TEXT, Enum.TextXAlignment.Right, U2(1, -38, 0, 3), U2(0, 32, 0, 18))
      local bar = K.frame(f, U2(1, -12, 0, 3), U2(0, 6, 0, 38), T.LINE, 0.85)
      local fill = K.frame(bar, U2(1, 0, 1, 0), U2(), T.GOOD, 0)
      selHp[#selHp + 1] = { list = g.list, fill = fill, max = D.U[g.key].hp }
      local b2 = Instance.new("TextButton")
      b2.BackgroundTransparency = 1
      b2.Text = ""
      b2.Size = U2(1, 0, 1, 0)
      b2.Parent = f
      b2.MouseButton1Click:Connect(function()
        local ids = {}
        for _, v in ipairs(g.list) do if C.units[v.id] then ids[#ids + 1] = v.id end end
        C.select(ids)
      end)
    end
    local mineL = {}
    for _, v in ipairs(us) do if v.owner == C.you then mineL[#mineL + 1] = v end end
    if #mineL > 0 then
      cmdBtn(selBody, L("攻击移动", "A-move"), "F", X1, 10, function() C.mode = "am" end)
      cmdBtn(selBody, L("停止", "Stop"), "X", X1, 40, function() C.cmd("stop", C.myUnitIds()) end)
      cmdBtn(selBody, L("驻守", "Hold"), "G", X1, 70, function() C.cmd("guard", C.myUnitIds()) end)
      unitExtras(mineL, X2)
    end
  end
  C.on("sel", buildSel)
  local function refreshSel()
    local m = C.meState
    for _, d in ipairs(selDyn) do
      if d.kind == "abil" then
        -- 选中的里头有没有好了的：都在冷却就写最短的那个还要几秒
        local best = nil
        for _, v in ipairs(d.us) do
          if v.def.ability == d.ab and C.units[v.id] then
            local left = m and m.ab and m.ab[tostring(v.id)] or 0
            if best == nil or left < best then best = left end
          end
        end
        if best and best > 0 then
          d.label.Text = d.name .. " " .. best .. "s"
          d.label.TextColor3 = T.MUTE
        else
          d.label.Text = d.name
          d.label.TextColor3 = T.TEXT
        end
      elseif d.kind == "cargo" then
        local key = tostring(d.isB and -d.v.id or d.v.id)
        local n = (m and m.cg and m.cg[key]) or 0
        d.label.Text = string.format(L("载员 %d / %d", "Cargo %d / %d"), n, d.v.def.cargo or 0)
      end
    end
    for _, h in ipairs(selHp) do
      if h.v then
        local f = math.clamp(h.v.hp or 1, 0, 1)
        if h.label then h.label.Text = string.format("%d / %d", floor(f * h.max + 0.5), h.max) end
        h.fill.Size = U2(f, 0, 1, 0)
        h.fill.BackgroundColor3 = hpCol(f)
      elseif h.list then
        local s, n = 0, 0
        for _, v in ipairs(h.list) do
          if C.units[v.id] then s += v.hp or 1 n += 1 end
        end
        local f = (n > 0) and (s / n) or 0
        h.fill.Size = U2(f, 0, 1, 0)
        h.fill.BackgroundColor3 = hpCol(f)
      end
    end
  end

  ---------------------------------------------------------------- 提示（正上方，最多三条，四秒淡掉）

  local ALERTS = {
    baseHit = L("基地遭到攻击", "Base under attack"), unitHit = L("部队遭到攻击", "Units under attack"), noCash = L("资金不足", "Insufficient funds"),
    popCap = L("人口已满：造住宅区", "Population cap: build housing"), bldReady = L("建筑就绪", "Construction complete"), cantPlace = L("这里不能建", "Cannot build here"),
    cantDeploy = L("这里展不开", "Cannot deploy here"), incoming = L("火箭弹来袭", "Rockets incoming"), lostBld = L("建筑失守", "Structure lost"),
    nukeWarn = L("战术导弹来袭", "Tactical missile inbound"),
    -- 第六十七包
    c4Warn = L("建筑被安放了炸药", "Demolition charge planted"), mineHit = L("车辆触雷", "Vehicle hit a mine"),
    jammed = L("遭到电子干扰", "Electronic jamming"), bomberWarn = L("敌方轰炸机来袭", "Enemy bombers inbound"),
  }
  local alertBox = scaled(K.frame(gui, U2(0, 420, 0, 90), U2(0.5, -RW / 2, 0, 44), T.PANEL, 1))
  alertBox.AnchorPoint = Vector2.new(0.5, 0)
  relayout = function()
    local vs = cam.ViewportSize
    UIK = math.clamp(min(vs.X / 1920, vs.Y / 1080) * 1.05, 0.6, 1.15) * (C.uiMul or 1)   -- 第八十七包：设置里的界面大小
    for _, sc in ipairs(scales) do sc.Scale = UIK end
    top.Size = U2(1 / UIK, 0, 0, 34)
    right.Position = U2(1, 0, 0, 34 * UIK)
    right.Size = U2(0, RW, 1 / UIK, -34)
    alertBox.Position = U2(0.5, -RW * UIK / 2, 0, 44 * UIK)
  end
  relayout()
  cam:GetPropertyChangedSignal("ViewportSize"):Connect(relayout)
  C.on("prefs", relayout)
  local alertList = {}
  local function alert(str, col, p)
    local l = K.text(alertBox, str, S.body, F.body, col or T.TEXT, Enum.TextXAlignment.Center, U2(0, 0, 0, 0), U2(1, 0, 0, 22))
    local st = Instance.new("UIStroke")
    st.Color = T.INK
    st.Transparency = A.stroke
    st.Parent = l
    table.insert(alertList, 1, { l = l, t = os.clock() })
    while #alertList > 3 do
      local o = table.remove(alertList)
      o.l:Destroy()
    end
    for i, o in ipairs(alertList) do o.l.Position = U2(0, 0, 0, (i - 1) * 24) end
    if p then C.lastAlert = p end
  end
  C.alert = alert
  local lowPowT = 0
  C.on("fx", function(list)
    for _, e in ipairs(list) do
      if e.k == "alert" and e.n == C.you then
        local str = ALERTS[e.a]
        if str then
          local bad = { baseHit = true, unitHit = true, incoming = true, lostBld = true, nukeWarn = true, c4Warn = true, mineHit = true, jammed = true, bomberWarn = true }
          local col = bad[e.a] and T.BAD or ((e.a == "bldReady") and T.TEXT or T.WARN)
          alert(str, col, e.x and Vector3.new(e.x, 0, e.z) or nil)
          if C.ping and e.x then C.ping(e.x, e.z, col) end
        end
      elseif e.k == "captured" and e.n == C.you then
        alert(L("油井已占领", "Oil derrick captured"), T.GOOD, Vector3.new(e.x, 0, e.z))
      elseif e.k == "defeat" and e.n ~= C.you then
        local n = C.nations[e.n]
        if n then alert(n.name .. L(" 已被击败", " defeated"), C.rel(e.n) == "enemy" and T.GOOD or T.BAD) end
      elseif e.k == "researched" and e.n == C.you then
        local r = D.R[e.r]
        if r then alert(r.name .. L(" 研究完成", " researched"), T.GOOD) end
      elseif e.k == "support" and e.w == "satellite" then
        local rel = C.rel(e.n)
        if rel == "self" or rel == "ally" then alert(L("侦察卫星过顶：全图可见", "Recon satellite overhead"), T.GOOD)
        elseif rel == "enemy" then alert(L("敌方卫星过顶", "Enemy satellite overhead"), T.WARN) end
      elseif e.k == "support" and e.n ~= C.you and C.rel(e.n) == "enemy" then
        if C.ping then C.ping(e.x, e.z, T.BAD) end
      elseif e.k == "meltdown" then
        alert(L("核电站殉爆", "Reactor meltdown"), T.BAD, Vector3.new(e.x, 0, e.z))
        if C.ping then C.ping(e.x, e.z, T.BAD) end
      elseif e.k == "support" and e.n == C.you and e.w == "paradrop" then
        alert(L("机降部队出发", "Air assault en route"), T.GOOD, Vector3.new(e.x, 0, e.z))
      elseif e.k == "support" and e.n == C.you and e.w == "bomber" then
        alert(L("轰炸机进入航线", "Bombers inbound"), T.GOOD, Vector3.new(e.x, 0, e.z))
      end
    end
  end)
  -- 自己的单位升星
  C.on("rankUp", function(v, rank)
    alert(string.format(L("%s 晋升%s", "%s promoted: %s"), v.def.name, L(D.RANK.names[rank + 1], "rank " .. rank)), T.GOOD,
      v.cur and v.cur.p or nil)
  end)

  -- 脚本出错：顶上一行小红字（12 秒没新的就收起）
  local errL = K.text(gui, "", S.tiny, F.mono, T.BAD, Enum.TextXAlignment.Left, U2(0, 14, 0, 38), U2(0, 900, 0, 16))
  local errT = 0
  function C.uiError(msg)
    errL.Text = string.sub(msg, 1, 160)
    errT = os.clock()
  end

  ---------------------------------------------------------------- 战场上：血条、拖框、鼠标旁边的字

  local bars = {}
  local function barAt(i)
    local b = bars[i]
    if b then return b end
    local f = K.frame(world, U2(0, 26, 0, 4), U2(), RGB(0, 0, 0), 0.35)
    local fill = K.frame(f, U2(1, 0, 1, 0), U2(), T.GOOD, 0)
    -- 老兵：血条左边一到三个小方块
    local pips = {}
    for k = 1, 3 do
      local pp = K.frame(f, U2(0, 3, 0, 3), U2(0, -5 * k, 0, 0), T.WARN, 0)
      pp.Visible = false
      pips[k] = pp
    end
    b = { f = f, fill = fill, pips = pips }
    bars[i] = b
    return b
  end
  local box = K.frame(world, U2(), U2(), T.GOOD, 0.88)
  K.stroke(box, 0.2, T.GOOD)
  box.Visible = false
  local hover = K.text(world, "", S.tiny, F.cond, T.TEXT, Enum.TextXAlignment.Left, U2(), U2(0, 60, 0, 16))
  local hst = Instance.new("UIStroke")
  hst.Color = T.INK
  hst.Transparency = A.stroke
  hst.Parent = hover
  local ACT = { attack = { L("攻击", "Attack"), T.BAD }, capture = { L("占领", "Capture"), T.WARN }, repair = { L("修理", "Repair"), T.WARN },
    harvest = { L("采矿", "Harvest"), T.WARN }, rally = { L("集结点", "Rally"), T.WARN }, am = { L("攻击移动", "Attack-move"), T.WARN },
    support = { L("齐射", "Fire"), T.BAD }, missile = { L("发射", "Launch"), T.BAD },
    -- 第六十七包
    board = { L("上车", "Board"), T.GOOD }, garrison = { L("进驻", "Garrison"), T.GOOD }, fireAt = { L("炮击", "Fire at"), T.BAD },
    drone = { L("放无人机", "Drone"), T.WARN }, c4 = { L("爆破", "Demolish"), T.BAD } }
  local SUP_ACT = { barrage = "support", missile = "missile", drone = "drone", paradrop = { L("机降", "Air assault"), T.WARN },
    jam = { L("干扰", "Jam"), T.WARN }, bomber = { L("轰炸", "Bomb"), T.BAD } }

  function C.mouseOverUI()
    local m = UIS:GetMouseLocation()
    local objs = pg:GetGuiObjectsAtPosition(m.X, m.Y)
    for _, o in ipairs(objs) do
      if o:IsDescendantOf(gui) and o.Visible and o.BackgroundTransparency < 1 then return true end
    end
    return false
  end

  local acc = 0
  C.step("ui", 70, function(dt)
    local play = C.phase == "play" or C.phase == "over"
    gui.Enabled = play and C.worldReady == true and C.scene == "match"
    world.Enabled = gui.Enabled
    if not gui.Enabled then return end
    acc += dt
    -- 顶栏
    local me = C.nations[C.you]
    if me then
      nName.Text = me.name
      local c = D.NATION_COLORS[me.color or 1] or D.NATION_COLORS[1]
      nBar.BackgroundColor3 = RGB(c[1], c[2], c[3])
      local okB, nb = pcall(function() return nName.TextBounds.X end)
      if not okB then nb = utf8.len(me.name or "") * 15 end
      nCamp.Position = U2(0, 26 + nb + 10, 0, 8)
      nCamp.Text = (D.CAMPS[me.camp] and D.CAMPS[me.camp].name) or ""
    end
    local h = C.clockNow and C.clockNow() or 0
    clock.Text = string.format("%02d:%02d", floor(h), floor((h % 1) * 60))
    elapsed.Text = fmtT(C.serverNow())
    local m = C.meState
    if m then
      cashShown += (m.cr - cashShown) * min(1, dt * 8)
      if math.abs(m.cr - cashShown) < 1 then cashShown = m.cr end
      cash.Text = tostring(floor(cashShown + 0.5))
      power.Text = string.format("%d / %d", m.pu, m.pp)   -- 用了多少 / 发了多少
      local low = m.pu > m.pp
      power.TextColor3 = low and T.BAD or T.TEXT
      powFill.Size = U2(math.clamp((m.pp > 0) and (m.pu / m.pp) or 1, 0, 1), 0, 1, 0)
      powFill.BackgroundColor3 = low and T.BAD or ((m.pu > m.pp * 0.85) and T.WARN or T.GOOD)
      popv.Text = string.format("%d / %d", m.use, m.cap)
      popv.TextColor3 = (m.use >= m.cap) and T.WARN or T.TEXT
      if low and os.clock() - lowPowT > 20 then
        lowPowT = os.clock()
        alert(L("电力不足：生产减半", "Low power"), T.WARN)
      end
    end
    if acc >= 0.1 then
      acc = 0
      refreshCards()
      refreshSel()
    end
    -- 提示淡掉
    for i = #alertList, 1, -1 do
      local o = alertList[i]
      local age = os.clock() - o.t
      if age > 4 then
        o.l:Destroy()
        table.remove(alertList, i)
      elseif age > 3.4 then
        o.l.TextTransparency = (age - 3.4) / 0.6
      end
    end
    if errL.Text ~= "" and os.clock() - errT > 12 then errL.Text = "" end
    -- 血条：选中的、受了伤看得见的
    local n = 0
    for id, v in pairs(C.units) do
      if v.cur and (C.sel[id] or (v.hp or 1) < 0.999) and n < 140 then
        local sp, on = cam:WorldToViewportPoint(v.cur.p + Vector3.new(0, (v.def.armor == "inf") and 2.4 or ((v.def.air and 2) or 3.2), 0))
        if on and sp.Z < 900 then
          n += 1
          local b = barAt(n)
          b.f.Visible = true
          local w = (v.def.armor == "inf") and 16 or 26
          b.f.Size = U2(0, w, 0, 3)
          b.f.Position = U2(0, sp.X - w / 2, 0, sp.Y)
          local f = math.clamp(v.hp or 1, 0, 1)
          b.fill.Size = U2(f, 0, 1, 0)
          b.fill.BackgroundColor3 = (C.rel(v.owner) == "enemy") and T.BAD or hpCol(f)
          for k = 1, 3 do b.pips[k].Visible = (v.rank or 0) >= k end
        end
      end
    end
    for id, v in pairs(C.blds) do
      if v.origin and (C.sel[-id] or ((v.hp or 1) < 0.999 and v.owner ~= 0)) and n < 180 then
        local sp, on = cam:WorldToViewportPoint(v.origin.Position + Vector3.new(0, (v.B and v.B.top or 6) + 2, 0))
        if on then
          n += 1
          local b = barAt(n)
          b.f.Visible = true
          local w = 20 + v.w * 10
          b.f.Size = U2(0, w, 0, 4)
          b.f.Position = U2(0, sp.X - w / 2, 0, sp.Y)
          local f = math.clamp(v.hp or 1, 0, 1)
          b.fill.Size = U2(f, 0, 1, 0)
          b.fill.BackgroundColor3 = (C.rel(v.owner) == "enemy") and T.BAD or hpCol(f)
          for k = 1, 3 do b.pips[k].Visible = false end
        end
      end
    end
    for i = n + 1, #bars do bars[i].f.Visible = false end
    -- 拖框
    if C.box then
      local a, b = C.box.a, C.box.b
      box.Visible = true
      box.Position = U2(0, min(a.X, b.X), 0, min(a.Y, b.Y))
      box.Size = U2(0, math.abs(a.X - b.X), 0, math.abs(a.Y - b.Y))
    else
      box.Visible = false
    end
    -- 鼠标旁边：右键会做什么（移动不写）
    local act = C.hoverAct and ACT[C.hoverAct]
    if C.hoverAct == "support" then
      local sa = SUP_ACT[C.modeArg or ""]
      if type(sa) == "string" then act = ACT[sa] elseif type(sa) == "table" then act = sa end
    elseif C.hoverAct == "ability" then
      act = ACT[C.modeArg or ""]
    end
    if act then
      local mm = UIS:GetMouseLocation()
      hover.Visible = true
      hover.Text = act[1]
      hover.TextColor3 = act[2]
      hover.Position = U2(0, mm.X + 16, 0, mm.Y + 10)
    else
      hover.Visible = false
    end
  end)

  C.on("matchStart", function()
    cashShown = 0
    -- 卡片的 3D 小图跟着这一局的阵营、装备代际：重做
    for k, c in pairs(cards) do
      c.btn:Destroy()
      cards[k] = nil
    end
    showTab("eco")
    C.clearSel()
  end)
  C.on("me", function(m)
    -- 第一次拿到状态：经济页签
    if not next(cards) then showTab(C.tab or "eco") end
  end)
end

return UI
