--!optimize 2
-- 大战略（客户端）——界面（同一套指挥台风格：深灰半透明面板、细线、数字等宽、颜色只表意思）：
--   顶栏：国色条 + 国名 · 政治点数 · 稳定度 · 战争支持度 · 人力 · 民用 / 军用工厂 · 四种资源（产 / 用）· 世界紧张度 · 日期 · 暂停和五档速度 · 回首都
--   左边一列：国策 F · 研究 R · 生产 P · 建设 B · 军队 T · 外交 G · 法令 L（国策、研究是屏幕中间的大窗；别的在左边）
--   右下：选中的师（名字、组织度、兵力、在哪）；左下：点的省 / 地区（建筑、资源、能盖什么）；鼠标旁：悬停的省
--   上面正中：事件提示；结算页（胜 / 败）；铺地图的进度
local GsUI = {}

function GsUI.init(C)
  local Players = game:GetService("Players")
  local UIS = game:GetService("UserInputService")
  local G = C.GD
  local S = C.gs
  local Th = C.Theme
  local T, F, SZ, A = Th.C, Th.F, Th.S, Th.A
  local K = C.ui
  local U2, RGB, V2 = UDim2.new, Color3.fromRGB, Vector2.new
  local floor, max, min = math.floor, math.max, math.min
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
  local XA = Enum.TextXAlignment

  local gui = Instance.new("ScreenGui")
  gui.Name = "GsHud"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.DisplayOrder = 7
  gui.Enabled = false
  gui.Parent = pg
  C.gsGui = gui

  ---------------------------------------------------------------- 小工具

  local function fmt(n)
    n = tonumber(n) or 0
    if math.abs(n) >= 1e8 then return string.format("%.1f亿", n / 1e8) end
    if math.abs(n) >= 1e4 then return string.format("%.1f万", n / 1e4) end
    return tostring(floor(n + 0.5))
  end
  local function pct(v) return string.format("%d%%", floor((v or 0) * 100 + 0.5)) end
  -- %d 只认整数（Luau 和 Lua 5.4 一样，小数会报错）：数值先取整
  local function I(v) return floor((tonumber(v) or 0) + 0.5) end
  local function txt(parent, s, size, font, col, xa, pos, sz) return K.text(parent, s, size, font, col, xa, pos, sz) end
  local function frame(parent, size, pos, col, tr) return K.frame(parent, size, pos, col, tr) end
  local function button(parent, s, size, pos, primary)
    local b = K.button(parent, s, size, pos, primary)
    b.TextSize = SZ.small
    return b
  end
  -- 进度条：返回 设值(0~1, 颜色)
  local function pbar(parent, pos, size, col)
    local bg = frame(parent, size, pos, RGB(0, 0, 0), 0.45)
    local f = frame(bg, U2(0, 0, 1, 0), U2(), col or T.GOOD, 0)
    return function(v, c)
      f.Size = U2(math.clamp(v or 0, 0, 1), 0, 1, 0)
      if c then f.BackgroundColor3 = c end
    end, bg
  end
  local function scroll(parent, pos, size)
    local s = Instance.new("ScrollingFrame")
    s.Position, s.Size = pos, size
    s.BackgroundTransparency = 1
    s.BorderSizePixel = 0
    s.ScrollBarThickness = 4
    s.ScrollBarImageColor3 = T.MUTE
    s.CanvasSize = U2(0, 0, 0, 0)
    s.AutomaticCanvasSize = Enum.AutomaticSize.Y
    s.ScrollingDirection = Enum.ScrollingDirection.Y
    s.ClipsDescendants = true
    s.Parent = parent
    return s
  end
  local function clear(f)
    for _, c in ipairs(f:GetChildren()) do
      if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then c:Destroy() end
    end
  end
  local tipF   -- 鼠标旁边的说明（下面定义）
  local function hoverTip(o, fn)
    o.MouseEnter:Connect(function() C.gsTip = fn end)
    o.MouseLeave:Connect(function() if C.gsTip == fn then C.gsTip = nil end end)
  end
  local GROUND_NAME = { soft = "软攻", hard = "硬攻", def = "防御", brk = "突破", org = "组织度", speed = "速度", air = "防空" }
  local CAT_NAME = {}
  for _, c in ipairs(G.TECH_CATS) do CAT_NAME[c.id] = c.name end
  local function groundText(gr, out)
    for k, v in pairs(gr or {}) do
      if k == "org" then out[#out + 1] = "陆军组织度 +" .. v
      else out[#out + 1] = "陆军" .. (GROUND_NAME[k] or k) .. " +" .. pct(v) end
    end
  end
  local function focusEff(f)
    local e, out = f.eff or {}, {}
    if e.civ then out[#out + 1] = "国内 +" .. e.civ .. " 座民用工厂" end
    if e.mil then out[#out + 1] = "国内 +" .. e.mil .. " 座军用工厂" end
    if e.infra then out[#out + 1] = e.infra .. " 个地区基础设施 +1" end
    if e.pp then out[#out + 1] = "政治点数 +" .. e.pp end
    if e.ppDay then out[#out + 1] = "每天政治点数 +" .. e.ppDay end
    if e.slots then out[#out + 1] = "研究格 +" .. e.slots end
    if e.research then out[#out + 1] = "研究速度 +" .. pct(e.research) end
    if e.man then out[#out + 1] = "人力 +" .. e.man .. " 千" end
    if e.manK then out[#out + 1] = "可征兵人口 +" .. pct(e.manK) end
    if e.stab then out[#out + 1] = "稳定度 +" .. e.stab end
    if e.ws then out[#out + 1] = "战争支持度 +" .. e.ws end
    if e.eff then out[#out + 1] = "生产效率上限 +" .. pct(e.eff) end
    if e.res then out[#out + 1] = "资源产出 +" .. pct(e.res) end
    if e.camp then out[#out + 1] = "加入" .. ((G.CAMPS[e.camp] and G.CAMPS[e.camp].name) or e.camp) end
    if e.tech then out[#out + 1] = "下一项" .. (CAT_NAME[e.tech.cat] or "") .. "研究先给 " .. pct(e.tech.k) end
    groundText(e.ground, out)
    return table.concat(out, "\n")
  end
  local function techEff(t)
    local e, out = t.eff or {}, {}
    for eq, g in pairs(e.eq or {}) do out[#out + 1] = (G.EQ[eq] and G.EQ[eq].name or eq) .. "：第 " .. g .. " 代" end
    for _, b in ipairs(e.bat or {}) do out[#out + 1] = "解锁：" .. (G.BAT[b] and G.BAT[b].name or b) end
    if e.effCap then out[#out + 1] = "生产效率上限 +" .. pct(e.effCap) end
    if e.prodK then out[#out + 1] = "军工产出 +" .. pct(e.prodK) end
    if e.cons then out[#out + 1] = "建设速度 +" .. pct(e.cons) end
    if e.res then out[#out + 1] = "资源产出 +" .. pct(e.res) end
    if e.research then out[#out + 1] = "研究速度 +" .. pct(e.research) end
    if e.manpower then out[#out + 1] = "可征兵人口 +" .. pct(e.manpower) end
    groundText(e.ground, out)
    return table.concat(out, "\n")
  end
  local function me() return S.me end
  local function myNat() return S.nats[S.you] end
  local function setOf(list)
    local s = {}
    for _, k in ipairs(list or {}) do s[k] = true end
    return s
  end

  ---------------------------------------------------------------- 顶栏

  local top = frame(gui, U2(1, 0, 0, 40), U2(), T.PANEL, A.panel)
  top.Active = true
  K.line(top, U2(1, 0, 0, 1), U2(0, 0, 1, -1))
  local flag = frame(top, U2(0, 5, 0, 22), U2(0, 12, 0, 9), T.GOOD, 0)
  local natName = txt(top, "", SZ.body, F.body, T.TEXT, nil, U2(0, 24, 0, 4), U2(0, 190, 0, 18))
  local natCamp = txt(top, "", SZ.tiny, F.cond, T.MUTE, nil, U2(0, 24, 0, 21), U2(0, 190, 0, 14))
  local readouts = {}
  local function readout(x, w, label, tip)
    local f = frame(top, U2(0, w, 1, 0), U2(0, x, 0, 0), T.PANEL, 1)
    f.Active = true
    txt(f, label, SZ.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 3), U2(1, 0, 0, 13))
    local v = txt(f, "", SZ.small, F.mono, T.TEXT, nil, U2(0, 0, 0, 18), U2(1, 0, 0, 17))
    if tip then hoverTip(f, tip) end
    readouts[label] = v
    return v
  end
  local ppT = readout(206, 56, "政治点数", function()
    local m = me()
    return m and string.format("政治点数：%d\n每天 +%.1f（基础 %d + 国策 %.1f）\n改法令 %d、准备战争理由 %d", m.pp, G.PP_DAY + (m.ppDay or 0), G.PP_DAY, m.ppDay or 0,
      G.LAW_COST, G.JUSTIFY_COST) or ""
  end)
  local stabT = readout(264, 46, "稳定度", function() return "稳定度：影响工厂产出（越低越慢）" end)
  local wsT = readout(312, 54, "战争支持", function() return "战争支持度：决定能用哪些征兵、经济法令；打仗会慢慢涨" end)
  local manT = readout(368, 70, "人力", function()
    local m = me()
    return m and string.format("可用人力 %s / 上限 %s\n训练新师、给缺编的师补人都从这里扣", fmt(m.man), fmt(m.manCap)) or ""
  end)
  local civT = readout(440, 56, "民用工厂", function()
    local m = me()
    return m and string.format("民用工厂 %d 座，%d 座在搞建设（其余做民用消费品，看经济法令）", m.civ, m.civFree or 0) or ""
  end)
  local milT = readout(498, 56, "军用工厂", function()
    local m = me()
    return m and string.format("军用工厂 %d 座，%d 座排在生产线上", m.mil, m.milUsed or 0) or ""
  end)
  local resT = {}
  for i, r in ipairs(G.RES) do
    resT[r] = readout(556 + (i - 1) * 52, 50, G.RES_NAME[r], function()
      local m = me()
      if not m then return "" end
      return string.format("%s：每天产 %.1f、生产线要 %.1f\n不够的线按比例减产", G.RES_NAME[r], (m.res or {})[r] or 0, (m.resNeed or {})[r] or 0)
    end)
  end
  local tenT = readout(764, 54, "世界紧张", function() return "世界紧张度：越高，大国越容易开战" end)
  -- 右边：日期、速度、回首都
  local dateT = txt(top, "", SZ.body, F.mono, T.TEXT, XA.Right, U2(1, -432, 0, 11), U2(0, 156, 0, 18))
  local pauseB = button(top, "暂停", U2(0, 48, 0, 24), U2(1, -268, 0, 8), false)
  local spBtns = {}
  for i = 1, #G.SPEED do
    local b = button(top, tostring(i), U2(0, 22, 0, 24), U2(1, -214 + (i - 1) * 24, 0, 8), false)
    b.Font = F.mono
    spBtns[i] = b
    b.MouseButton1Click:Connect(function() C.gsCmd("speed", i) end)
  end
  pauseB.MouseButton1Click:Connect(function() C.gsCmd("pause") end)
  local homeB = button(top, "回首都", U2(0, 76, 0, 24), U2(1, -88, 0, 8), false)
  homeB.MouseButton1Click:Connect(function() C.gsLeave() end)

  ---------------------------------------------------------------- 左边一列：面板按钮

  local menu = frame(gui, U2(0, 52, 0, 7 * 46 + 8), U2(0, 0, 0, 48), T.PANEL, A.panel)
  menu.Active = true
  local PANELS = {
    { id = "focus", name = "国策", key = "F" }, { id = "tech", name = "研究", key = "R" }, { id = "prod", name = "生产", key = "P" },
    { id = "cons", name = "建设", key = "B" }, { id = "army", name = "军队", key = "T" }, { id = "dip", name = "外交", key = "G" },
    { id = "law", name = "法令", key = "L" },
  }
  local menuBtns = {}
  local open = nil
  local panels = {}
  local function openPanel(id)
    if open == id then id = nil end
    open = id
    for pid, p in pairs(panels) do p.root.Visible = pid == id end
    for pid, b in pairs(menuBtns) do
      b.BackgroundColor3 = (pid == id) and T.SEL or T.RAISE
      b.BackgroundTransparency = (pid == id) and 0 or 0.25
    end
    if id and panels[id].refresh then pcall(panels[id].refresh, true) end
    C.gsPanel = id
    C.emit("gsPanel", id)
  end
  C.gsOpenPanel = openPanel
  for i, p in ipairs(PANELS) do
    local b = button(menu, "", U2(0, 44, 0, 40), U2(0, 4, 0, 4 + (i - 1) * 46), false)
    txt(b, p.name, SZ.small, F.body, T.TEXT, XA.Center, U2(0, 0, 0, 5), U2(1, 0, 0, 16))
    txt(b, p.key, SZ.tiny, F.mono, T.MUTE, XA.Center, U2(0, 0, 0, 22), U2(1, 0, 0, 13))
    b.MouseButton1Click:Connect(function() openPanel(p.id) end)
    menuBtns[p.id] = b
  end

  -- 面板外框：side = 左边窄的；big = 屏幕中间大窗
  local function panelFrame(id, title, big)
    local root
    if big then
      root = frame(gui, U2(0, 1060, 0, 560), U2(0.5, 26, 0.5, 14), T.PANEL, 0.06)
      root.AnchorPoint = V2(0.5, 0.5)
    else
      root = frame(gui, U2(0, 430, 1, -60), U2(0, 58, 0, 48), T.PANEL, 0.08)
    end
    root.Active = true
    root.Visible = false
    K.stroke(root, A.line)
    txt(root, title, SZ.sub, F.body, T.TEXT, nil, U2(0, 14, 0, 10), U2(1, -60, 0, 22))
    local x = button(root, "关", U2(0, 32, 0, 22), U2(1, -40, 0, 10), false)
    x.MouseButton1Click:Connect(function() openPanel(nil) end)
    K.line(root, U2(1, -24, 0, 1), U2(0, 12, 0, 40))
    local body = frame(root, U2(1, -24, 1, -52), U2(0, 12, 0, 46), T.PANEL, 1)
    local p = { root = root, body = body }
    panels[id] = p
    return p
  end

  ---------------------------------------------------------------- 国策（大窗：一棵树）

  do
    local p = panelFrame("focus", "国策", true)
    local cur = frame(p.body, U2(1, 0, 0, 34), U2(), T.PANEL, 1)
    local curT = txt(cur, "", SZ.body, F.body, T.TEXT, nil, U2(0, 0, 0, 0), U2(0, 380, 0, 18))
    local curSet = pbar(cur, U2(0, 0, 0, 22), U2(0, 380, 0, 6), T.WARN)
    local sc = scroll(p.body, U2(0, 0, 0, 40), U2(1, 0, 1, -40))
    sc.ScrollingDirection = Enum.ScrollingDirection.XY
    sc.AutomaticCanvasSize = Enum.AutomaticSize.XY
    local CW, CH, GX, GY = 98, 54, 103, 78
    local nodes = {}
    -- 连线（前置 → 这一项）：竖一段、横一段
    local function link(a, b)
      local fa, fb = G.FOCUS[a], G.FOCUS[b]
      if not fa or not fb then return end
      local x1, y1 = (fa.x - 1) * GX + CW / 2, (fa.y - 1) * GY + CH
      local x2, y2 = (fb.x - 1) * GX + CW / 2, (fb.y - 1) * GY
      local ym = (y1 + y2) / 2
      K.line(sc, U2(0, 1, 0, ym - y1), U2(0, x1, 0, y1), 0.55)
      K.line(sc, U2(0, math.abs(x2 - x1) + 1, 0, 1), U2(0, min(x1, x2), 0, ym), 0.55)
      K.line(sc, U2(0, 1, 0, y2 - ym), U2(0, x2, 0, ym), 0.55)
    end
    for _, key in ipairs(G.FOCUS_LIST) do
      local f = G.FOCUS[key]
      for _, r in ipairs(f.req or {}) do link(r, key) end
      for _, r in ipairs(f.any or {}) do link(r, key) end
    end
    for _, key in ipairs(G.FOCUS_LIST) do
      local f = G.FOCUS[key]
      local b = Instance.new("TextButton")
      b.AutoButtonColor = false
      b.Text = ""
      b.Size = U2(0, CW, 0, CH)
      b.Position = U2(0, (f.x - 1) * GX, 0, (f.y - 1) * GY)
      b.BackgroundColor3 = T.RAISE
      b.BackgroundTransparency = 0.2
      b.BorderSizePixel = 0
      b.Parent = sc
      local st = K.stroke(b, 0.7)
      local nm = txt(b, f.name, SZ.small, F.body, T.TEXT, XA.Center, U2(0, 2, 0, 6), U2(1, -4, 0, 18))
      local dd = txt(b, f.days .. " 天", SZ.tiny, F.mono, T.MUTE, XA.Center, U2(0, 2, 0, 25), U2(1, -4, 0, 14))
      local set = pbar(b, U2(0, 6, 1, -9), U2(1, -12, 0, 4), T.WARN)
      b.MouseButton1Click:Connect(function() C.gsCmd("focus", key) end)
      hoverTip(b, function()
        local s = f.name .. "（" .. f.days .. " 天）\n" .. focusEff(f)
        if f.excl then
          local ex = {}
          for _, e in ipairs(f.excl) do ex[#ex + 1] = G.FOCUS[e] and G.FOCUS[e].name or e end
          s = s .. "\n和「" .. table.concat(ex, "」「") .. "」只能选一个"
        end
        return s
      end)
      nodes[key] = { b = b, st = st, nm = nm, dd = dd, set = set }
    end
    -- 右下角留点空（滚得到最后一行）
    frame(sc, U2(0, 10, 0, 10), U2(0, 10 * GX, 0, 5 * GY), T.PANEL, 1)
    p.refresh = function()
      local m = me()
      if not m then return end
      local done = setOf(m.fdone)
      local fk = m.focus and m.focus[1]
      if fk and G.FOCUS[fk] then
        curT.Text = "正在做：" .. G.FOCUS[fk].name .. string.format("（%d / %d 天）", m.focus[2], G.FOCUS[fk].days)
        curSet(m.focus[2] / G.FOCUS[fk].days)
      else
        curT.Text = "没在做国策：点一个亮着的开始"
        curSet(0)
      end
      local camp = myNat() and myNat().camp
      local function isDone(k)
        if done[k] then return true end
        local ff = G.FOCUS[k]
        return ff and ff.eff and ff.eff.camp and ff.eff.camp ~= "neutral" and ff.eff.camp == camp or false
      end
      for key, n in pairs(nodes) do
        local f = G.FOCUS[key]
        local ok = not fk and not isDone(key)
        if ok then
          for _, r in ipairs(f.req or {}) do if not isDone(r) then ok = false end end
          if f.any then
            local any = false
            for _, r in ipairs(f.any) do if isDone(r) then any = true end end
            if not any then ok = false end
          end
          for _, e in ipairs(f.excl or {}) do if isDone(e) then ok = false end end
          if f.eff and f.eff.camp and myNat() and myNat().war then ok = false end
        end
        if isDone(key) then
          n.b.BackgroundColor3 = RGB(58, 78, 52)
          n.st.Transparency = 0.8
          n.nm.TextColor3 = T.TEXT
          n.set(1, T.GOOD)
        elseif key == fk then
          n.b.BackgroundColor3 = RGB(84, 70, 40)
          n.st.Transparency = 0.2
          n.st.Color = T.WARN
          n.nm.TextColor3 = T.TEXT
          n.set(m.focus[2] / f.days, T.WARN)
        elseif ok then
          n.b.BackgroundColor3 = T.RAISE
          n.st.Transparency = 0.35
          n.st.Color = T.LINE
          n.nm.TextColor3 = T.TEXT
          n.set(0)
        else
          n.b.BackgroundColor3 = RGB(36, 39, 42)
          n.st.Transparency = 0.85
          n.st.Color = T.LINE
          n.nm.TextColor3 = T.FAINT
          n.set(0)
        end
      end
    end
  end

  ---------------------------------------------------------------- 研究（大窗：研究格 + 分类 + 按年份排的卡）

  do
    local p = panelFrame("tech", "研究", true)
    local slotF = frame(p.body, U2(1, 0, 0, 58), U2(), T.PANEL, 1)
    local slotW = {}
    local selSlot = nil
    for i = 1, 6 do
      local b = Instance.new("TextButton")
      b.AutoButtonColor = false
      b.Text = ""
      b.Size = U2(0, 164, 0, 52)
      b.Position = U2(0, (i - 1) * 172, 0, 0)
      b.BackgroundColor3 = T.RAISE
      b.BackgroundTransparency = 0.25
      b.BorderSizePixel = 0
      b.Parent = slotF
      local st = K.stroke(b, 0.75)
      local nm = txt(b, "", SZ.small, F.body, T.TEXT, nil, U2(0, 8, 0, 6), U2(1, -16, 0, 18))
      local dd = txt(b, "", SZ.tiny, F.mono, T.MUTE, nil, U2(0, 8, 0, 25), U2(1, -16, 0, 14))
      local set = pbar(b, U2(0, 8, 1, -9), U2(1, -16, 0, 4), T.WARN)
      b.MouseButton1Click:Connect(function()
        selSlot = (selSlot == i) and nil or i
        if p.refresh then p.refresh() end
      end)
      slotW[i] = { b = b, st = st, nm = nm, dd = dd, set = set }
    end
    local tabs = frame(p.body, U2(1, 0, 0, 26), U2(0, 0, 0, 64), T.PANEL, 1)
    local cat = G.TECH_CATS[1].id
    local tabB = {}
    local grid = scroll(p.body, U2(0, 0, 0, 98), U2(1, 0, 1, -98))
    local cards = {}
    local function buildGrid()
      clear(grid)
      table.clear(cards)
      local byYear = {}
      for _, k in ipairs(G.TECH_LIST) do
        local t = G.TECH[k]
        if t.cat == cat then
          byYear[t.year] = byYear[t.year] or {}
          table.insert(byYear[t.year], k)
        end
      end
      for y = 2030, 2037 do
        local col = y - 2030
        txt(grid, tostring(y), SZ.tiny, F.mono, T.MUTE, XA.Center, U2(0, col * 128, 0, 0), U2(0, 120, 0, 14))
        for r, k in ipairs(byYear[y] or {}) do
          local t = G.TECH[k]
          local b = Instance.new("TextButton")
          b.AutoButtonColor = false
          b.Text = ""
          b.Size = U2(0, 120, 0, 58)
          b.Position = U2(0, col * 128, 0, 18 + (r - 1) * 66)
          b.BackgroundColor3 = T.RAISE
          b.BackgroundTransparency = 0.2
          b.BorderSizePixel = 0
          b.Parent = grid
          local st = K.stroke(b, 0.75)
          local nm = txt(b, t.name, SZ.small, F.body, T.TEXT, nil, U2(0, 6, 0, 5), U2(1, -12, 0, 32))
          nm.TextWrapped = true
          nm.TextYAlignment = Enum.TextYAlignment.Top
          local dd = txt(b, "", SZ.tiny, F.mono, T.MUTE, nil, U2(0, 6, 1, -17), U2(1, -12, 0, 14))
          b.MouseButton1Click:Connect(function()
            local m = me()
            if not m then return end
            local slot = selSlot
            if not slot then
              for i = 1, m.nslots do if not m.slots[i] then slot = i break end end
            end
            if not slot then
              C.gsToast("研究格都满了：先点上面一个格子，再点要换的研究", T.WARN)
              return
            end
            C.gsCmd("research", slot, k)
            selSlot = nil
          end)
          hoverTip(b, function()
            local s = t.name .. "（" .. t.year .. " 年，" .. t.days .. " 天）\n" .. techEff(t)
            if t.req then
              local rr = {}
              for _, q in ipairs(t.req) do rr[#rr + 1] = G.TECH[q] and G.TECH[q].name or q end
              s = s .. "\n前置：" .. table.concat(rr, "、")
            end
            if t.excl then s = s .. "\n学说三选一：选了这条，另外两条就不能研究" end
            return s
          end)
          cards[k] = { b = b, st = st, nm = nm, dd = dd }
        end
      end
      frame(grid, U2(0, 10, 0, 10), U2(0, 0, 0, 18 + 4 * 66), T.PANEL, 1)
    end
    for i, c in ipairs(G.TECH_CATS) do
      local b = button(tabs, c.name, U2(0, 84, 1, 0), U2(0, (i - 1) * 88, 0, 0), false)
      tabB[c.id] = b
      b.MouseButton1Click:Connect(function()
        cat = c.id
        buildGrid()
        if p.refresh then p.refresh() end
      end)
    end
    buildGrid()
    p.refresh = function()
      local m = me()
      if not m then return end
      local y = G.dateOf(m.hour or S.hour or 0)
      local have = setOf(m.techs)
      local inSlot = {}
      for i = 1, 6 do
        local w = slotW[i]
        local s = m.slots[i]
        w.b.Visible = i <= (m.nslots or 3)
        if s then
          inSlot[s[1]] = true
          local t = G.TECH[s[1]]
          w.nm.Text = t and t.name or s[1]
          w.dd.Text = string.format("%d / %d 天", s[2], s[3])
          w.set(s[2] / max(1, s[3]), T.WARN)
        else
          w.nm.Text = "空着"
          w.dd.Text = "点下面一项开始研究"
          w.set(0)
        end
        w.st.Transparency = (selSlot == i) and 0 or 0.75
        w.st.Color = (selSlot == i) and T.WARN or T.LINE
      end
      for c, b in pairs(tabB) do
        b.BackgroundColor3 = (c == cat) and T.SEL or T.RAISE
        b.BackgroundTransparency = (c == cat) and 0 or 0.25
      end
      for k, cw in pairs(cards) do
        local t = G.TECH[k]
        local ok = not have[k] and not inSlot[k]
        for _, q in ipairs(t.req or {}) do if not have[q] then ok = false end end
        local blocked = false
        for _, e in ipairs(t.excl or {}) do if have[e] or inSlot[e] then blocked = true ok = false end end
        local ahead = max(0, t.year - y)
        local days = floor(t.days * (1 + G.AHEAD_PENALTY * ahead) / (1 + (m.research or 0)))
        cw.dd.Text = have[k] and "已研究" or (inSlot[k] and "研究中" or (blocked and "另一条学说" or string.format("%d 天%s", days, ahead > 0 and "（超前）" or "")))
        if have[k] then
          cw.b.BackgroundColor3 = RGB(58, 78, 52)
          cw.nm.TextColor3 = T.TEXT
          cw.st.Transparency = 0.85
        elseif inSlot[k] then
          cw.b.BackgroundColor3 = RGB(84, 70, 40)
          cw.nm.TextColor3 = T.TEXT
          cw.st.Transparency = 0.3
        elseif ok then
          cw.b.BackgroundColor3 = T.RAISE
          cw.nm.TextColor3 = T.TEXT
          cw.st.Transparency = 0.45
        else
          cw.b.BackgroundColor3 = RGB(36, 39, 42)
          cw.nm.TextColor3 = T.FAINT
          cw.st.Transparency = 0.88
        end
      end
    end
  end

  ---------------------------------------------------------------- 生产（左边：生产线、仓库）

  do
    local p = panelFrame("prod", "生产", false)
    local head = txt(p.body, "", SZ.small, F.body, T.MUTE, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 18))
    local list = scroll(p.body, U2(0, 0, 0, 24), U2(1, 0, 0.62, -24))
    local addB = button(p.body, "新开一条生产线", U2(0, 150, 0, 26), U2(0, 0, 0.62, 6), false)
    local pick = frame(p.body, U2(1, 0, 0, 120), U2(0, 0, 0.62, 36), T.PANEL, 0.05)
    pick.Visible = false
    K.stroke(pick, A.line)
    local stockT = txt(p.body, "", SZ.tiny, F.mono, T.MUTE, nil, U2(0, 0, 0.62, 40), U2(1, 0, 0.38, -40))
    stockT.TextWrapped = true
    stockT.TextYAlignment = Enum.TextYAlignment.Top
    addB.MouseButton1Click:Connect(function()
      pick.Visible = not pick.Visible
      clear(pick)
      local m = me()
      if not m or not pick.Visible then return end
      local i = 0
      for _, eq in ipairs(G.EQ_ORDER) do
        if (m.eqGen[eq] or 0) >= 1 then
          local b = button(pick, G.EQ[eq].name, U2(0, 96, 0, 24), U2(0, 6 + (i % 4) * 100, 0, 6 + floor(i / 4) * 28), false)
          b.MouseButton1Click:Connect(function()
            C.gsCmd("addLine", eq)
            pick.Visible = false
          end)
          i += 1
        end
      end
    end)
    local rows, sig = {}, ""
    p.refresh = function(force)
      local m = me()
      if not m then return end
      head.Text = string.format("军用工厂：%d 座在用 / 共 %d 座　　生产效率上限 %s", m.milUsed or 0, m.mil or 0, pct(m.effCap))
      local s = {}
      for _, ln in ipairs(m.lines) do s[#s + 1] = ln[1] end
      local sg = table.concat(s, ",")
      if sg ~= sig or force then
        sig = sg
        clear(list)
        table.clear(rows)
        for i, ln in ipairs(m.lines) do
          local eq = ln[1]
          local r = frame(list, U2(1, -6, 0, 48), U2(0, 0, 0, (i - 1) * 52), T.RAISE, 0.55)
          txt(r, G.EQ[eq] and G.EQ[eq].name or eq, SZ.body, F.body, T.TEXT, nil, U2(0, 8, 0, 4), U2(0, 150, 0, 18))
          local gen = txt(r, "", SZ.tiny, F.mono, T.MUTE, nil, U2(0, 8, 0, 25), U2(0, 150, 0, 14))
          local minus = button(r, "−", U2(0, 24, 0, 24), U2(0, 168, 0, 12), false)
          local facT = txt(r, "", SZ.body, F.mono, T.TEXT, XA.Center, U2(0, 194, 0, 15), U2(0, 30, 0, 18))
          local plus = button(r, "+", U2(0, 24, 0, 24), U2(0, 226, 0, 12), false)
          local out = txt(r, "", SZ.tiny, F.mono, T.MUTE, nil, U2(0, 258, 0, 6), U2(0, 110, 0, 14))
          local effT = txt(r, "", SZ.tiny, F.mono, T.MUTE, nil, U2(0, 258, 0, 24), U2(0, 110, 0, 14))
          local del = button(r, "×", U2(0, 22, 0, 22), U2(1, -28, 0, 13), false)
          local idx = i
          minus.MouseButton1Click:Connect(function()
            local mm = me()
            local cur = mm and mm.lines[idx] and mm.lines[idx][2] or 0
            C.gsCmd("setLine", idx, max(0, cur - 1))
          end)
          plus.MouseButton1Click:Connect(function()
            local mm = me()
            local cur = mm and mm.lines[idx] and mm.lines[idx][2] or 0
            C.gsCmd("setLine", idx, cur + 1)
          end)
          del.MouseButton1Click:Connect(function() C.gsCmd("delLine", idx) end)
          hoverTip(r, function()
            local mm = me()
            local l = mm and mm.lines[idx]
            if not l then return "" end
            local def = G.EQ[l[1]]
            local res = {}
            for rk, v in pairs(def.res or {}) do res[#res + 1] = string.format("%s %.2f", G.RES_NAME[rk], v) end
            return string.format("%s：一件 %.1f 产能\n每座工厂每天要 %s\n效率越高产得越多（新开的线从 %s 慢慢涨到上限）", def.name, def.ic, table.concat(res, "、"), pct(G.EFF_START))
          end)
          rows[i] = { gen = gen, facT = facT, out = out, effT = effT, r = r }
        end
      end
      for i, ln in ipairs(m.lines) do
        local r = rows[i]
        if r then
          r.gen.Text = string.format("第 %d 代 · 已造 %s", ln[4], fmt((m.stock or {})[ln[1]] or 0) .. " 在库")
          r.facT.Text = tostring(ln[2])
          r.out.Text = string.format("每天 %.2f 件", ln[5])
          r.effT.Text = "效率 " .. pct(ln[3]) .. ((ln[6] == 1) and "　缺资源" or "")
          r.effT.TextColor3 = (ln[6] == 1) and T.WARN or T.MUTE
        end
      end
      local st = {}
      for _, eq in ipairs(G.EQ_ORDER) do
        local c = (m.stock or {})[eq] or 0
        if c > 0 or (m.eqGen[eq] or 0) >= 1 then st[#st + 1] = string.format("%s %s", G.EQ[eq].name, fmt(c)) end
      end
      stockT.Text = "仓库：" .. table.concat(st, "　")
    end
  end

  ---------------------------------------------------------------- 建设（左边：要盖的、队列）

  do
    local p = panelFrame("cons", "建设", false)
    local head = txt(p.body, "", SZ.small, F.body, T.MUTE, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 18))
    local kinds = frame(p.body, U2(1, 0, 0, 56), U2(0, 0, 0, 22), T.PANEL, 1)
    local kindB = {}
    C.gsBuildKind = nil
    for i, k in ipairs(G.BLD_ORDER) do
      local b = button(kinds, G.BLD[k].name, U2(0, 80, 0, 24), U2(0, ((i - 1) % 5) * 82, 0, 0), false)
      b.TextSize = SZ.tiny
      kindB[k] = b
      b.MouseButton1Click:Connect(function()
        C.gsBuildKind = (C.gsBuildKind == k) and nil or k
        C.emit("gsBuildMode", C.gsBuildKind)
      end)
      hoverTip(b, function()
        local d = G.BLD[k]
        return string.format("%s：%d 建设点数%s%s\n选了以后点地图上自己的%s", d.name, d.cost, d.slot and "，占一个建筑位" or "", d.max and ("，最多 " .. d.max .. " 级") or "",
          d.prov and "省" or "地区")
      end)
    end
    local hint = txt(kinds, "", SZ.tiny, F.cond, T.WARN, nil, U2(0, 0, 0, 30), U2(1, 0, 0, 16))
    local list = scroll(p.body, U2(0, 0, 0, 84), U2(1, 0, 1, -84))
    local rows, sig = {}, ""
    p.refresh = function(force)
      local m = me()
      if not m then return end
      head.Text = string.format("民用工厂 %d 座，在建设的 %d 座（一个项目最多 %d 座一起干）", m.civ or 0, m.civFree or 0, G.MAX_FACT_PROJ)
      for k, b in pairs(kindB) do
        b.BackgroundColor3 = (C.gsBuildKind == k) and T.SEL or T.RAISE
        b.BackgroundTransparency = (C.gsBuildKind == k) and 0 or 0.25
      end
      hint.Text = C.gsBuildKind and ("点地图上自己的" .. (G.BLD[C.gsBuildKind].prov and "省" or "地区") .. "盖「" .. G.BLD[C.gsBuildKind].name .. "」，右键 / Esc 退出") or ""
      local s = {}
      for _, c in ipairs(m.cons) do s[#s + 1] = c[1] .. c[2] .. "." .. c[3] end
      local sg = table.concat(s, ",")
      if sg ~= sig or force then
        sig = sg
        clear(list)
        table.clear(rows)
        for i, c in ipairs(m.cons) do
          local r = frame(list, U2(1, -6, 0, 42), U2(0, 0, 0, (i - 1) * 46), T.RAISE, 0.55)
          local where = ""
          if c[2] and c[2] > 0 and S.map then where = S.map.S[c[2]] and S.map.S[c[2]].name or ""
          elseif c[3] and c[3] > 0 and S.map then
            local pr = S.map.P[c[3]]
            where = pr and (S.map.S[pr.state].name .. " · " .. c[3] .. " 号省") or ""
          end
          txt(r, (G.BLD[c[1]] and G.BLD[c[1]].name or c[1]) .. "　" .. where, SZ.small, F.body, T.TEXT, nil, U2(0, 8, 0, 3), U2(1, -80, 0, 17))
          local set = pbar(r, U2(0, 8, 0, 25), U2(1, -100, 0, 5), T.WARN)
          local info = txt(r, "", SZ.tiny, F.mono, T.MUTE, XA.Right, U2(1, -96, 0, 20), U2(0, 40, 0, 14))
          local up = button(r, "↑", U2(0, 22, 0, 22), U2(1, -54, 0, 10), false)
          local del = button(r, "×", U2(0, 22, 0, 22), U2(1, -28, 0, 10), false)
          local idx = i
          up.MouseButton1Click:Connect(function() C.gsCmd("consUp", idx) end)
          del.MouseButton1Click:Connect(function() C.gsCmd("unbuild", idx) end)
          rows[i] = { set = set, info = info }
        end
      end
      for i, c in ipairs(m.cons) do
        local r = rows[i]
        if r then
          local cost = G.BLD[c[1]] and G.BLD[c[1]].cost or 1
          r.set(c[4] / cost)
          r.info.Text = (c[5] or 0) .. " 座"
        end
      end
    end
    C.on("gsBuildMode", function() if open == "cons" then p.refresh() end end)
  end

  ---------------------------------------------------------------- 军队（左边：编制、训练）+ 编制编辑窗

  local editor
  do
    local p = panelFrame("army", "军队", false)
    local head = txt(p.body, "", SZ.small, F.body, T.MUTE, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 18))
    local tplList = scroll(p.body, U2(0, 0, 0, 24), U2(1, 0, 0.55, -24))
    local newB = button(p.body, "新编制", U2(0, 90, 0, 24), U2(0, 0, 0.55, 4), false)
    txt(p.body, "训练中", SZ.small, F.body, T.MUTE, nil, U2(0, 0, 0.55, 36), U2(1, 0, 0, 18))
    local trList = scroll(p.body, U2(0, 0, 0.55, 58), U2(1, 0, 0.45, -58))
    newB.MouseButton1Click:Connect(function() if editor then editor.open(nil) end end)
    local tsig, rsig = "", ""
    local trRows = {}
    p.refresh = function(force)
      local m = me()
      if not m then return end
      local nd = 0
      for _ in pairs(m.own or {}) do nd += 1 end
      head.Text = string.format("现有 %d 个师　人力 %s　（训练新师要先有人力；练好了从仓库领装备，够四成才出营）", nd, fmt(m.man))
      head.TextWrapped = true
      local ids = {}
      for tid in pairs(m.tpls or {}) do ids[#ids + 1] = tonumber(tid) end
      table.sort(ids)
      local s = {}
      for _, tid in ipairs(ids) do s[#s + 1] = tid .. m.tpls[tostring(tid)].name .. #m.tpls[tostring(tid)].cols end
      local sg = table.concat(s, ",")
      if sg ~= tsig or force then
        tsig = sg
        clear(tplList)
        for i, tid in ipairs(ids) do
          local tp = m.tpls[tostring(tid)]
          local st = G.divStats(tp, m.eqGen)
          local r = frame(tplList, U2(1, -6, 0, 62), U2(0, 0, 0, (i - 1) * 66), T.RAISE, 0.55)
          txt(r, tp.name, SZ.body, F.body, T.TEXT, nil, U2(0, 8, 0, 4), U2(1, -150, 0, 18))
          txt(r, string.format("软 %d 硬 %d 防 %d 突 %d 组织 %d 兵力 %d", I(st.soft), I(st.hard), I(st.def), I(st.brk), I(st.org), I(st.hp)), SZ.tiny, F.mono, T.MUTE,
            nil, U2(0, 8, 0, 24), U2(1, -150, 0, 14))
          txt(r, string.format("宽 %d 速度 %.1f 装甲 %d 穿深 %d 人力 %s 训练 %d 天", I(st.width), st.speed, I(st.armor), I(st.pierce), fmt(st.man), I(st.train)), SZ.tiny,
            F.mono, T.MUTE, nil, U2(0, 8, 0, 40), U2(1, -150, 0, 14))
          local tb = button(r, "训练", U2(0, 56, 0, 24), U2(1, -132, 0, 6), true)
          local tb3 = button(r, "×3", U2(0, 30, 0, 24), U2(1, -72, 0, 6), false)
          local ed = button(r, "改", U2(0, 30, 0, 24), U2(1, -38, 0, 6), false)
          tb.MouseButton1Click:Connect(function() C.gsCmd("train", tid, 1) end)
          tb3.MouseButton1Click:Connect(function() C.gsCmd("train", tid, 3) end)
          ed.MouseButton1Click:Connect(function() if editor then editor.open(tid) end end)
        end
      end
      local s2 = {}
      for _, tr in ipairs(m.training or {}) do s2[#s2 + 1] = tostring(tr[1]) end
      local sg2 = table.concat(s2, ",")
      if sg2 ~= rsig or force then
        rsig = sg2
        clear(trList)
        table.clear(trRows)
        for i, tr in ipairs(m.training or {}) do
          local tp = m.tpls[tostring(tr[1])]
          local r = frame(trList, U2(1, -6, 0, 30), U2(0, 0, 0, (i - 1) * 34), T.RAISE, 0.55)
          txt(r, tp and tp.name or "?", SZ.small, F.body, T.TEXT, nil, U2(0, 8, 0, 2), U2(0, 150, 0, 16))
          local set = pbar(r, U2(0, 8, 0, 21), U2(1, -150, 0, 4), T.WARN)
          local info = txt(r, "", SZ.tiny, F.mono, T.MUTE, XA.Right, U2(1, -140, 0, 3), U2(0, 100, 0, 14))
          local del = button(r, "×", U2(0, 22, 0, 22), U2(1, -28, 0, 4), false)
          local idx = i
          del.MouseButton1Click:Connect(function() C.gsCmd("untrain", idx) end)
          trRows[i] = { set = set, info = info }
        end
      end
      for i, tr in ipairs(m.training or {}) do
        local r = trRows[i]
        if r then
          r.set(tr[2] / max(1, tr[3]), (tr[4] == 1) and T.BAD or T.WARN)
          r.info.Text = (tr[4] == 1) and "缺装备" or string.format("%d / %d 天", tr[2], tr[3])
          r.info.TextColor3 = (tr[4] == 1) and T.BAD or T.MUTE
        end
      end
    end
  end

  -- 编制编辑窗：五列战斗营（每列五个格）+ 五个支援连，左边挑营，右边实时算数值
  do
    local root = frame(gui, U2(0, 860, 0, 520), U2(0.5, 26, 0.5, 14), T.PANEL, 0.04)
    root.AnchorPoint = V2(0.5, 0.5)
    root.Active = true
    root.Visible = false
    K.stroke(root, A.line)
    txt(root, "编制", SZ.sub, F.body, T.TEXT, nil, U2(0, 14, 0, 10), U2(0, 80, 0, 22))
    local nameBox = Instance.new("TextBox")
    nameBox.Size = U2(0, 220, 0, 24)
    nameBox.Position = U2(0, 70, 0, 9)
    nameBox.BackgroundColor3 = T.RAISE
    nameBox.BackgroundTransparency = 0.2
    nameBox.BorderSizePixel = 0
    nameBox.TextColor3 = T.TEXT
    nameBox.Font = F.body
    nameBox.TextSize = SZ.body
    nameBox.Text = ""
    nameBox.ClearTextOnFocus = false
    nameBox.Parent = root
    local closeB = button(root, "关", U2(0, 32, 0, 22), U2(1, -40, 0, 10), false)
    local saveB = button(root, "保存", U2(0, 70, 0, 26), U2(1, -200, 1, -38), true)
    local delB = button(root, "删掉这个编制", U2(0, 110, 0, 26), U2(1, -320, 1, -38), false)
    local palL = frame(root, U2(0, 170, 1, -60), U2(0, 12, 0, 46), T.PANEL, 1)
    local gridF = frame(root, U2(0, 380, 1, -60), U2(0, 196, 0, 46), T.PANEL, 1)
    local statF = frame(root, U2(0, 260, 1, -100), U2(1, -276, 0, 46), T.PANEL, 1)
    local statT = txt(statF, "", SZ.small, F.mono, T.TEXT, nil, U2(0, 0, 0, 0), U2(1, 0, 1, 0))
    statT.TextWrapped = true
    statT.TextYAlignment = Enum.TextYAlignment.Top
    local cur = { tid = 0, cols = {}, sup = {} }
    local pick = "inf"
    local redraw
    local function palette()
      clear(palL)
      local m = me()
      txt(palL, "战斗营（点格子放）", SZ.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 14))
      local y = 18
      local function item(k)
        local b = G.BAT[k]
        local okB = m and m.bat and m.bat[k]
        local bt = button(palL, b.name, U2(1, -4, 0, 22), U2(0, 0, 0, y), pick == k)
        bt.TextSize = SZ.tiny
        bt.TextColor3 = okB and T.TEXT or T.FAINT
        bt.Size = U2(1, -4, 0, 20)
        bt.MouseButton1Click:Connect(function()
          if not okB then C.gsToast("还没研究：" .. b.name, T.WARN) return end
          pick = k
          palette()
        end)
        hoverTip(bt, function()
          return string.format("%s：软攻 %s 硬攻 %s 防御 %s 突破 %s\n组织度 %s 兵力 %d 宽度 %s 人力 %d%s", b.name, b.soft or 0, b.hard or 0, b.def or 0, b.brk or 0,
            b.org or "-", b.hp, b.width or 0, b.man, b.tip and ("\n" .. b.tip) or "")
        end)
        y += 22
      end
      for _, k in ipairs(G.LINE_ORDER) do item(k) end
      y += 6
      txt(palL, "支援连（点下面一排放）", SZ.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, y), U2(1, 0, 0, 14))
      y += 18
      for _, k in ipairs(G.SUP_ORDER) do item(k) end
    end
    redraw = function()
      clear(gridF)
      for c = 1, G.COLS do
        txt(gridF, "第 " .. c .. " 列", SZ.tiny, F.cond, T.MUTE, XA.Center, U2(0, (c - 1) * 74, 0, 0), U2(0, 70, 0, 14))
        for r = 1, G.ROWS do
          local k = cur.cols[c] and cur.cols[c][r]
          local b = button(gridF, k and G.BAT[k].name or "+", U2(0, 70, 0, 40), U2(0, (c - 1) * 74, 0, 18 + (r - 1) * 44), false)
          b.TextSize = SZ.tiny
          b.TextWrapped = true
          b.TextColor3 = k and T.TEXT or T.FAINT
          b.MouseButton1Click:Connect(function()
            cur.cols[c] = cur.cols[c] or {}
            local col = cur.cols[c]
            if col[r] then
              table.remove(col, r)
            elseif G.BAT[pick] and G.BAT[pick].line then
              col[#col + 1] = pick
            end
            redraw()
          end)
        end
      end
      txt(gridF, "支援连", SZ.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 18 + 5 * 44 + 4), U2(1, 0, 0, 14))
      for i = 1, G.SUP_SLOTS do
        local k = cur.sup[i]
        local b = button(gridF, k and G.BAT[k].name or "+", U2(0, 70, 0, 30), U2(0, (i - 1) * 74, 0, 18 + 5 * 44 + 22), false)
        b.TextSize = SZ.tiny
        b.TextColor3 = k and T.TEXT or T.FAINT
        b.MouseButton1Click:Connect(function()
          if cur.sup[i] then
            table.remove(cur.sup, i)
          elseif G.BAT[pick] and G.BAT[pick].support then
            cur.sup[#cur.sup + 1] = pick
          end
          redraw()
        end)
      end
      -- 数值
      local cols = {}
      for c = 1, G.COLS do if cur.cols[c] and #cur.cols[c] > 0 then cols[#cols + 1] = cur.cols[c] end end
      local m = me()
      if #cols == 0 then
        statT.Text = "左边挑一种营，再点中间的格子放进去"
        return
      end
      local st = G.divStats({ cols = cols, sup = cur.sup }, m and m.eqGen or {})
      local eqs = {}
      for e, c in pairs(st.eq) do eqs[#eqs + 1] = string.format("%s %d", G.EQ[e] and G.EQ[e].name or e, I(c)) end
      table.sort(eqs)
      statT.Text = string.format(
        "兵力　　%d\n组织度　%.1f\n软攻　　%.1f\n硬攻　　%.1f\n防御　　%.1f\n突破　　%.1f\n装甲　　%d\n穿深　　%d\n硬度　　%d%%\n宽度　　%d\n速度　　%.1f 公里/时\n人力　　%s\n训练　　%d 天\n\n要的装备：\n%s",
        I(st.hp), st.org, st.soft, st.hard, st.def, st.brk, I(st.armor), I(st.pierce), I(st.hardness * 100), I(st.width), st.speed, fmt(st.man), I(st.train),
        table.concat(eqs, "\n"))
    end
    local function openEd(tid)
      local m = me()
      cur = { tid = tid or 0, cols = {}, sup = {} }
      if tid and m and m.tpls[tostring(tid)] then
        local tp = m.tpls[tostring(tid)]
        for c, col in ipairs(tp.cols) do cur.cols[c] = table.clone(col) end
        cur.sup = table.clone(tp.sup or {})
        nameBox.Text = tp.name
      else
        cur.cols = { { "inf", "inf", "inf" }, { "inf", "inf", "inf" } }
        cur.sup = { "eng" }
        nameBox.Text = "新编制"
      end
      delB.Visible = tid ~= nil
      root.Visible = true
      palette()
      redraw()
    end
    closeB.MouseButton1Click:Connect(function() root.Visible = false end)
    saveB.MouseButton1Click:Connect(function()
      local cols = {}
      for c = 1, G.COLS do if cur.cols[c] and #cur.cols[c] > 0 then cols[#cols + 1] = cur.cols[c] end end
      if #cols == 0 then C.gsToast("至少放一个战斗营", T.WARN) return end
      C.gsCmd("tplSave", cur.tid, nameBox.Text, cols, cur.sup)
      root.Visible = false
    end)
    delB.MouseButton1Click:Connect(function()
      if cur.tid and cur.tid > 0 then C.gsCmd("tplDel", cur.tid) end
      root.Visible = false
    end)
    editor = { open = openEd, root = root }
    C.gsEditor = editor
  end

  ---------------------------------------------------------------- 外交（左边：各国、战争理由、宣战）

  do
    local p = panelFrame("dip", "外交", false)
    local head = txt(p.body, "", SZ.small, F.body, T.MUTE, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 34))
    head.TextWrapped = true
    head.TextYAlignment = Enum.TextYAlignment.Top
    local list = scroll(p.body, U2(0, 0, 0, 40), U2(1, 0, 1, -40))
    local rows, sig = {}, ""
    p.refresh = function(force)
      local m = me()
      if not m then return end
      local j = m.justify
      local jt = (j and S.nats[j[1]]) and string.format("正在准备对 %s 的战争理由：%d / %d 天", S.nats[j[1]].name, j[2], G.JUSTIFY_DAYS) or "没在准备战争理由"
      head.Text = string.format("世界紧张度 %d%%　%s\n准备战争理由要 %d 政治点数、%d 天；准备好了就能宣战（两边的阵营一起参战）", S.tension or 0, jt, G.JUSTIFY_COST, G.JUSTIFY_DAYS)
      local ids = {}
      for nid in pairs(S.nats) do ids[#ids + 1] = nid end
      table.sort(ids)
      local s = {}
      for _, nid in ipairs(ids) do
        local n = S.nats[nid]
        s[#s + 1] = nid .. (n.dead and "d" or "") .. (n.camp or "") .. C.gsRel(nid)
      end
      local sg = table.concat(s, ",") .. (j and ("j" .. j[1] .. ":" .. (j[2] >= G.JUSTIFY_DAYS and 1 or 0)) or "")
      if sg ~= sig or force then
        sig = sg
        clear(list)
        table.clear(rows)
        local y = 0
        for _, nid in ipairs(ids) do
          local n = S.nats[nid]
          if not n.dead then
            local r = frame(list, U2(1, -6, 0, 46), U2(0, 0, 0, y), T.RAISE, 0.55)
            y += 50
            frame(r, U2(0, 5, 1, -8), U2(0, 4, 0, 4), C.gsColor(nid), 0)
            local rel = C.gsRel(nid)
            local relT = (rel == "self") and "自己" or ((rel == "ally") and "盟友" or ((rel == "enemy") and "交战" or "和平"))
            txt(r, n.name, SZ.body, F.body, T.TEXT, nil, U2(0, 16, 0, 3), U2(0, 170, 0, 18))
            local relL = txt(r, relT .. " · " .. ((G.CAMPS[n.camp] and G.CAMPS[n.camp].name) or ""), SZ.tiny, F.cond,
              (rel == "enemy") and T.BAD or ((rel == "ally" or rel == "self") and T.GOOD or T.MUTE), nil, U2(0, 16, 0, 24), U2(0, 170, 0, 14))
            local info = txt(r, "", SZ.tiny, F.mono, T.MUTE, nil, U2(0, 190, 0, 6), U2(0, 120, 0, 32))
            info.TextWrapped = true
            info.TextYAlignment = Enum.TextYAlignment.Top
            rows[nid] = { info = info }
            if rel == "other" then
              if j and j[1] == nid and j[2] >= G.JUSTIFY_DAYS then
                local b = button(r, "宣战", U2(0, 70, 0, 26), U2(1, -78, 0, 10), true)
                b.TextColor3 = T.BAD
                b.MouseButton1Click:Connect(function() C.gsCmd("declare", nid) end)
              elseif not j then
                local b = button(r, "战争理由", U2(0, 70, 0, 26), U2(1, -78, 0, 10), false)
                b.MouseButton1Click:Connect(function() C.gsCmd("justify", nid) end)
              elseif j[1] == nid then
                txt(r, "准备中", SZ.tiny, F.cond, T.WARN, XA.Center, U2(1, -78, 0, 16), U2(0, 70, 0, 14))
              end
            end
            relL.Name = "Rel"
          end
        end
      end
      for nid, r in pairs(rows) do
        local n = S.nats[nid]
        if n then r.info.Text = string.format("%d 个师　工厂 %d/%d\n胜利点 %d/%d", n.divs or 0, n.civ or 0, n.mil or 0, n.vp or n.vp0 or 0, n.vp0 or 0) end
      end
    end
  end

  ---------------------------------------------------------------- 法令（左边：征兵、经济）

  do
    local p = panelFrame("law", "法令", false)
    local head = txt(p.body, "", SZ.small, F.body, T.MUTE, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 18))
    local body = frame(p.body, U2(1, 0, 1, -24), U2(0, 0, 0, 24), T.PANEL, 1)
    local rowsC, rowsE = {}, {}
    local function lawRow(parent, y, L, kind, i, desc)
      local b = Instance.new("TextButton")
      b.AutoButtonColor = false
      b.Text = ""
      b.Size = U2(1, -6, 0, 44)
      b.Position = U2(0, 0, 0, y)
      b.BackgroundColor3 = T.RAISE
      b.BackgroundTransparency = 0.5
      b.BorderSizePixel = 0
      b.Parent = parent
      local st = K.stroke(b, 0.8)
      txt(b, L.name, SZ.body, F.body, T.TEXT, nil, U2(0, 10, 0, 4), U2(0, 150, 0, 18))
      txt(b, desc, SZ.tiny, F.mono, T.MUTE, nil, U2(0, 10, 0, 24), U2(1, -20, 0, 14))
      local req = txt(b, "", SZ.tiny, F.cond, T.MUTE, XA.Right, U2(1, -170, 0, 5), U2(0, 160, 0, 14))
      b.MouseButton1Click:Connect(function() C.gsCmd("law", kind, i) end)
      return { b = b, st = st, req = req, L = L }
    end
    txt(body, "征兵法", SZ.small, F.body, T.MUTE, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 18))
    for i, L in ipairs(G.LAW_CONS) do
      rowsC[i] = lawRow(body, 22 + (i - 1) * 48, L, "cons", i, string.format("可征兵 %s 人口　工厂产出 ×%.2f", pct(L.man), L.out))
    end
    local y2 = 22 + #G.LAW_CONS * 48 + 10
    txt(body, "经济法", SZ.small, F.body, T.MUTE, nil, U2(0, 0, 0, y2), U2(1, 0, 0, 18))
    for i, L in ipairs(G.LAW_ECO) do
      rowsE[i] = lawRow(body, y2 + 22 + (i - 1) * 48, L, "eco", i, string.format("民用消费品 %s　建设 ×%.2f　军工 ×%.2f", pct(L.cons), L.build, L.mil))
    end
    p.refresh = function()
      local m = me()
      if not m then return end
      head.Text = string.format("改一次法令 %d 政治点数（现有 %d）　战争支持度 %d%%", G.LAW_COST, m.pp, m.ws)
      local function upd(rows, cur)
        for i, r in ipairs(rows) do
          local on = i == cur
          r.b.BackgroundColor3 = on and RGB(58, 78, 52) or T.RAISE
          r.st.Transparency = on and 0.4 or 0.8
          local need = {}
          if r.L.needWs then need[#need + 1] = "战争支持 ≥ " .. r.L.needWs .. "%" end
          if r.L.war then need[#need + 1] = "打仗时" end
          r.req.Text = on and "现行" or table.concat(need, "，")
          r.req.TextColor3 = on and T.GOOD or (((r.L.needWs or 0) > m.ws or (r.L.war and not m.war)) and T.BAD or T.MUTE)
        end
      end
      upd(rowsC, m.lawC)
      upd(rowsE, m.lawE)
    end
  end

  ---------------------------------------------------------------- 右下：选中的师

  local selP = frame(gui, U2(0, 360, 0, 230), U2(1, -12, 1, -12), T.PANEL, 0.08)
  selP.AnchorPoint = V2(1, 1)
  selP.Active = true
  selP.Visible = false
  K.stroke(selP, A.line)
  local selHead = txt(selP, "", SZ.body, F.body, T.TEXT, nil, U2(0, 12, 0, 6), U2(1, -140, 0, 18))
  txt(selP, "右键地图：走过去 / 进攻　Shift 加选　拖框框选", SZ.tiny, F.cond, T.MUTE, nil, U2(0, 12, 0, 26), U2(1, -24, 0, 14))
  local stopB = button(selP, "停下", U2(0, 52, 0, 22), U2(1, -122, 0, 6), false)
  local infoB = button(selP, "详情", U2(0, 52, 0, 22), U2(1, -64, 0, 6), false)
  local selList = scroll(selP, U2(0, 10, 0, 46), U2(1, -20, 1, -54))
  local detail = txt(selP, "", SZ.tiny, F.mono, T.TEXT, nil, U2(0, 12, 0, 46), U2(1, -24, 1, -54))
  detail.TextWrapped = true
  detail.TextYAlignment = Enum.TextYAlignment.Top
  detail.Visible = false
  stopB.MouseButton1Click:Connect(function()
    local ids = {}
    for id in pairs(C.gsSel) do ids[#ids + 1] = id end
    C.gsCmd("stop", ids)
  end)
  infoB.MouseButton1Click:Connect(function()
    local id = next(C.gsSel)
    if id then C.gsCmd("divInfo", id) end
  end)
  C.on("gsDiv", function(d)
    detail.Visible = true
    selList.Visible = false
    local eqs = {}
    for e, v in pairs(d.eq or {}) do eqs[#eqs + 1] = string.format("%s %d/%d（%.1f 代）", G.EQ[e] and G.EQ[e].name or e, I(v[1]), I(v[2]), v[3]) end
    table.sort(eqs)
    detail.Text = string.format("%s（%s）\n组织度 %.1f / %.1f　兵力 %.1f / %d　人 %s / %s\n软攻 %d 硬攻 %d 防御 %d 突破 %d\n装甲 %d 穿深 %d 硬度 %d%% 宽度 %d 速度 %.1f\n工事 %d%%%s\n%s",
      d.name, d.tpl, d.org, d.maxOrg, d.hp, I(d.maxHp), fmt(d.man), fmt(d.maxMan), I(d.soft), I(d.hard), I(d.def), I(d.brk), I(d.armor), I(d.pierce), I(d.hardness),
      I(d.width), d.speed, I(d.entrench), d.oos and "　被切断补给" or "", table.concat(eqs, "\n"))
  end)
  local selSig = ""
  local selRows = {}
  local function refreshSel()
    local ids = {}
    for id in pairs(C.gsSel) do
      if S.divs[id] then ids[#ids + 1] = id else C.gsSel[id] = nil end
    end
    table.sort(ids)
    selP.Visible = #ids > 0
    if #ids == 0 then return end
    selHead.Text = string.format("选中 %d 个师", #ids)
    local sg = table.concat(ids, ",")
    if sg ~= selSig then
      selSig = sg
      detail.Visible = false
      selList.Visible = true
      clear(selList)
      table.clear(selRows)
      for i, id in ipairs(ids) do
        if i > 30 then break end
        local r = frame(selList, U2(1, -6, 0, 30), U2(0, 0, 0, (i - 1) * 32), T.RAISE, 0.55)
        r.Name = "Div" .. id
        local own = S.me and S.me.own and S.me.own[tostring(id)]
        txt(r, own and own[1] or ("师 " .. id), SZ.small, F.body, T.TEXT, nil, U2(0, 8, 0, 2), U2(0, 190, 0, 16)).Name = "Name"
        local where = txt(r, "", SZ.tiny, F.cond, T.MUTE, nil, U2(0, 8, 0, 16), U2(0, 190, 0, 13))
        where.Name = "Where"
        local so = pbar(r, U2(1, -132, 0, 8), U2(0, 120, 0, 5), RGB(118, 176, 96))
        local sh = pbar(r, U2(1, -132, 0, 18), U2(0, 120, 0, 5), RGB(196, 190, 176))
        r:SetAttribute("Id", id)
        selRows[id] = { so = so, sh = sh, where = where }
      end
    end
    for _, id in ipairs(ids) do
      local d = S.divs[id]
      local rw = selRows[id]
      if d and rw then
        rw.so(d.org or 0)
        rw.sh(d.hp or 0)
        local pr = S.map and S.map.P[d.prov]
        local st = pr and S.map.S[pr.state]
        local state = d.battle and "交战中" or (d.retreat and "撤退中" or (d.moving and "行军" or "驻守"))
        if d.oos then state = state .. " · 补给被切断" end
        rw.where.Text = (st and st.name or "") .. " · " .. state
      end
    end
  end

  ---------------------------------------------------------------- 左下：点的省 / 地区

  local provP = frame(gui, U2(0, 330, 0, 196), U2(0, 58, 1, -12), T.PANEL, 0.08)
  provP.AnchorPoint = V2(0, 1)
  provP.Active = true
  provP.Visible = false
  K.stroke(provP, A.line)
  local provHead = txt(provP, "", SZ.body, F.body, T.TEXT, nil, U2(0, 12, 0, 8), U2(1, -50, 0, 18))
  local provX = button(provP, "关", U2(0, 30, 0, 20), U2(1, -38, 0, 8), false)
  local provBody = txt(provP, "", SZ.tiny, F.mono, T.TEXT, nil, U2(0, 12, 0, 32), U2(1, -24, 0, 96))
  provBody.TextWrapped = true
  provBody.TextYAlignment = Enum.TextYAlignment.Top
  local provBtns = frame(provP, U2(1, -24, 0, 56), U2(0, 12, 1, -62), T.PANEL, 1)
  provX.MouseButton1Click:Connect(function() C.gsSelectProv(nil) end)
  local function provText(p)
    local m = S.map
    local pr = m.P[p]
    local st = m.S[pr.state]
    local dyn = S.stl[st.id] or {}
    local ctrl, owner = S.ctrl[p], S.owner[p]
    local res = {}
    for _, r in ipairs(G.RES) do
      local v = st.res[r] or 0
      if v > 0 then res[#res + 1] = G.RES_NAME[r] .. " " .. v end
    end
    local lines = {
      string.format("%s · %s　胜利点 %d", st.name, (G.TERRAIN[pr.terrain] and G.TERRAIN[pr.terrain].name) or pr.terrain, pr.vp or 0),
      string.format("控制：%s%s", C.gsName(ctrl), (owner ~= ctrl) and ("（原属 " .. C.gsName(owner) .. "，被占）") or ""),
      string.format("地区：民用 %d 军用 %d / 建筑位 %d　基础设施 %d　防空 %d", dyn.civ or 0, dyn.mil or 0, st.slots or 0, dyn.infra or 0, dyn.aa or 0),
      string.format("要塞 %d 级　人口 %s 千　资源 %s", S.forts[p] or 0, fmt(st.pop or 0), (#res > 0) and table.concat(res, "、") or "无"),
    }
    local bt = S.battles[p]
    if bt then lines[#lines + 1] = string.format("正在打仗：%s 进攻 %s（%d%%）", C.gsName(bt.an), C.gsName(bt.dn), floor(bt.ratio * 100)) end
    return table.concat(lines, "\n")
  end
  C.gsProvText = provText
  local function showProv(p)
    if not p or not S.map then
      provP.Visible = false
      return
    end
    provP.Visible = true
    local pr = S.map.P[p]
    local st = S.map.S[pr.state]
    provHead.Text = (pr.cityName and pr.id == st.capProv and pr.cityName or st.name) .. "　" .. p .. " 号省"
    provBody.Text = provText(p)
    clear(provBtns)
    -- 自己的地区：能盖的直接点
    if S.ctrl[p] == S.you and S.owner[p] == S.you then
      local i = 0
      for _, k in ipairs(G.BLD_ORDER) do
        local b = button(provBtns, "+" .. G.BLD[k].name, U2(0, 98, 0, 24), U2(0, (i % 3) * 102, 0, floor(i / 3) * 28), false)
        b.TextSize = SZ.tiny
        b.MouseButton1Click:Connect(function()
          C.gsCmd("build", k, G.BLD[k].prov and p or st.id)
          C.gsToast("排进建设队列：" .. G.BLD[k].name, T.GOOD)
        end)
        i += 1
      end
    end
  end
  C.gsShowProv = showProv

  ---------------------------------------------------------------- 鼠标旁的说明、提示、结算、铺地图

  tipF = frame(gui, U2(0, 300, 0, 40), U2(), RGB(18, 20, 22), 0.05)
  tipF.Visible = false
  tipF.ZIndex = 20
  K.stroke(tipF, A.line)
  local tipT = txt(tipF, "", SZ.tiny, F.body, T.TEXT, nil, U2(0, 10, 0, 6), U2(1, -20, 1, -12))
  tipT.TextWrapped = true
  tipT.TextYAlignment = Enum.TextYAlignment.Top
  tipT.ZIndex = 21

  local toastF = frame(gui, U2(0, 560, 0, 140), U2(0.5, 0, 0, 48), T.PANEL, 1)
  toastF.AnchorPoint = V2(0.5, 0)
  local toasts = {}
  function C.gsToast(str, col)
    local l = txt(toastF, str, SZ.body, F.body, col or T.TEXT, XA.Center, U2(0, 0, 0, 0), U2(1, 0, 0, 22))
    local st = Instance.new("UIStroke")
    st.Color = T.INK
    st.Transparency = A.stroke
    st.Parent = l
    table.insert(toasts, 1, { l = l, t = os.clock() })
    while #toasts > 5 do table.remove(toasts).l:Destroy() end
    for i, o in ipairs(toasts) do o.l.Position = U2(0, 0, 0, (i - 1) * 24) end
  end

  local overF = frame(gui, U2(0, 440, 0, 230), U2(0.5, 0, 0.45, 0), T.PANEL, 0.02)
  overF.AnchorPoint = V2(0.5, 0.5)
  overF.Visible = false
  overF.Active = true
  K.stroke(overF, A.line)
  local overT = txt(overF, "", SZ.title, F.body, T.TEXT, XA.Center, U2(0, 0, 0, 22), U2(1, 0, 0, 30))
  local overSub = txt(overF, "", SZ.small, F.body, T.MUTE, XA.Center, U2(0, 20, 0, 64), U2(1, -40, 0, 90))
  overSub.TextWrapped = true
  overSub.TextYAlignment = Enum.TextYAlignment.Top
  local againB = button(overF, "再来一局", U2(0, 130, 0, 34), U2(0.5, -140, 1, -54), true)
  local backB = button(overF, "回首都", U2(0, 130, 0, 34), U2(0.5, 10, 1, -54), false)
  againB.MouseButton1Click:Connect(function()
    overF.Visible = false
    C.gsBegin(true)
  end)
  backB.MouseButton1Click:Connect(function() C.gsLeave() end)

  local loadF = frame(gui, U2(0, 360, 0, 70), U2(0.5, 0, 0.5, 0), T.PANEL, 0.05)
  loadF.AnchorPoint = V2(0.5, 0.5)
  loadF.Visible = false
  K.stroke(loadF, A.line)
  local loadT = txt(loadF, "正在铺地图", SZ.body, F.body, T.TEXT, XA.Center, U2(0, 0, 0, 14), U2(1, 0, 0, 20))
  local loadSet = pbar(loadF, U2(0, 30, 0, 46), U2(1, -60, 0, 6), T.GOOD)
  C.on("gsLoading", function(f)
    loadSet(f)
    loadT.Text = string.format("正在铺地图　%d%%", floor((f or 0) * 100))
  end)

  -- 事件 → 提示
  local EV_LAST = {}
  C.on("gsEvent", function(e)
    local you = S.you
    local function nm(n) return C.gsName(n) end
    local now = os.clock()
    local function limited(k, gap)
      if EV_LAST[k] and now - EV_LAST[k] < gap then return true end
      EV_LAST[k] = now
      return false
    end
    if e.k == "war" then
      local involved = C.gsAtWar(you, e.a) or C.gsAtWar(you, e.b) or e.a == you or e.b == you
      C.gsToast(nm(e.a) .. " 向 " .. nm(e.b) .. " 宣战", involved and T.BAD or T.WARN)
    elseif e.k == "capitulate" then
      C.gsToast(nm(e.n) .. " 投降了", (e.n == you) and T.BAD or T.WARN)
    elseif e.k == "peace" then
      C.gsToast("一场战争结束了", T.TEXT)
    elseif e.k == "tech" and e.n == you then
      C.gsToast("研究完成：" .. (G.TECH[e.t] and G.TECH[e.t].name or e.t), T.GOOD)
    elseif e.k == "focus" and e.n == you then
      C.gsToast("国策完成：" .. (G.FOCUS[e.f] and G.FOCUS[e.f].name or e.f), T.GOOD)
    elseif e.k == "built" and e.n == you then
      C.gsToast("建成：" .. (G.BLD[e.b] and G.BLD[e.b].name or e.b), T.GOOD)
    elseif e.k == "deployed" and e.n == you then
      C.gsToast("新的师出营了", T.GOOD)
    elseif e.k == "justify" and e.t == you then
      C.gsToast(nm(e.n) .. " 在准备对我们的战争理由", T.BAD)
    elseif e.k == "encircled" and e.n == you then
      C.gsToast("一个师被包围、全军覆没", T.BAD)
    elseif e.k == "divLost" and e.n == you then
      if not limited("lost", 2) then C.gsToast("损失了一个师", T.BAD) end
    elseif e.k == "captured" then
      if e.n == you and not limited("cap", 1.5) then C.gsToast("占领了 " .. (S.map and S.map.S[S.map.P[e.p].state].name or "") .. " 的一个省", T.GOOD)
      elseif e.from == you and not limited("lostp", 1.5) then C.gsToast((S.map and S.map.S[S.map.P[e.p].state].name or "") .. " 的一个省丢了", T.BAD) end
    elseif e.k == "joined" then
      C.gsToast(nm(e.n) .. " 由另一位玩家接管", T.WARN)
    elseif e.k == "camp" then
      C.gsToast(nm(e.n) .. " 加入了" .. ((G.CAMPS[e.c] and G.CAMPS[e.c].name) or ""), T.WARN)
    end
  end)

  ---------------------------------------------------------------- 每帧

  local acc = 0
  function C.gsOverUI()
    if not gui.Enabled then return false end
    local m = UIS:GetMouseLocation()
    local function inside(f)
      if not f.Visible then return false end
      local p, s = f.AbsolutePosition, f.AbsoluteSize
      return m.X >= p.X and m.X <= p.X + s.X and m.Y >= p.Y and m.Y <= p.Y + s.Y
    end
    if inside(top) or inside(menu) or inside(selP) or inside(provP) or inside(overF) then return true end
    if editor and inside(editor.root) then return true end
    for _, p in pairs(panels) do if inside(p.root) then return true end end
    return false
  end
  C.step("gsUI", 74, function(dt)
    local on = C.scene == "strat"
    gui.Enabled = on
    if not on then return end
    loadF.Visible = not C.gsWorldReady
    -- 鼠标旁的说明
    local tip = C.gsTip and C.gsTip()
    if (not tip or tip == "") and C.gsHover and S.map and C.gsWorldReady and not C.gsOverUI() then tip = provText(C.gsHover) end
    if tip and tip ~= "" then
      tipT.Text = tip
      local lines = 1
      for _ in string.gmatch(tip, "\n") do lines += 1 end
      tipF.Size = U2(0, 320, 0, lines * 15 + 14)
      local m = UIS:GetMouseLocation()
      local vs = workspace.CurrentCamera.ViewportSize
      local x = m.X + 18
      if x + 320 > vs.X then x = m.X - 330 end
      local y = math.min(m.Y + 18, vs.Y - (lines * 15 + 20))
      tipF.Position = U2(0, x, 0, y)
      tipF.Visible = true
    else
      tipF.Visible = false
    end
    acc += dt
    if acc < 0.2 then return end
    acc = 0
    local n = myNat()
    local m = me()
    if n then
      flag.BackgroundColor3 = C.gsColor(S.you)
      natName.Text = n.name
      natCamp.Text = ((G.CAMPS[n.camp] and G.CAMPS[n.camp].name) or "") .. (n.war and "　交战中" or "")
      natCamp.TextColor3 = n.war and T.BAD or T.MUTE
    end
    if m then
      ppT.Text = tostring(m.pp)
      stabT.Text = m.stab .. "%"
      wsT.Text = m.ws .. "%"
      manT.Text = fmt(m.man)
      civT.Text = string.format("%d/%d", m.civFree or 0, m.civ or 0)
      milT.Text = string.format("%d/%d", m.milUsed or 0, m.mil or 0)
      for _, r in ipairs(G.RES) do
        local have, need = (m.res or {})[r] or 0, (m.resNeed or {})[r] or 0
        resT[r].Text = string.format("%d/%d", floor(have + 0.5), floor(need + 0.5))
        resT[r].TextColor3 = (need > have + 0.01) and T.BAD or T.TEXT
      end
    end
    tenT.Text = (S.tension or 0) .. "%"
    tenT.TextColor3 = ((S.tension or 0) >= 60) and T.WARN or T.TEXT
    do
      local y, mo, d, h = G.dateOf(S.hour or 0)
      dateT.Text = string.format("%d.%02d.%02d %02d:00", y, mo, d, h)
    end
    pauseB.Text = S.paused and "继续" or "暂停"
    pauseB.TextColor3 = S.paused and T.WARN or T.TEXT
    for i, b in ipairs(spBtns) do
      local onS = (i == S.speed)
      b.BackgroundColor3 = onS and T.SEL or T.RAISE
      b.BackgroundTransparency = onS and 0 or 0.25
      b.TextColor3 = (onS and not S.paused) and T.TEXT or T.MUTE
    end
    if open and panels[open].refresh then
      local ok, err = pcall(panels[open].refresh)
      if not ok then C.showError("大战略界面：" .. tostring(err)) end
    end
    refreshSel()
    local bigOpen = open == "focus" or open == "tech" or (editor and editor.root.Visible)
    if bigOpen then
      selP.Visible = false
      provP.Visible = false
    elseif C.gsProvSel and not provP.Visible then
      provP.Visible = true
    end
    provP.Position = (open and not bigOpen) and U2(0, 494, 1, -12) or U2(0, 58, 1, -12)
    if provP.Visible and C.gsProvSel then provBody.Text = provText(C.gsProvSel) end
    -- 结算
    if S.over then
      overF.Visible = true
      local win = S.over.result == "win"
      overT.Text = win and "胜利" or "战败"
      overT.TextColor3 = win and T.GOOD or T.BAD
      local st = (m and m.stats) or {}
      overSub.Text = string.format("%s\n%s\n占领 %d 个省 · 歼灭 %d 个师 · 损失 %d 个师", C.gsDate(),
        win and "对面阵营的盟主投降了。" or "我们的国家投降了。", st.captured or 0, st.killed or 0, st.lost or 0)
    else
      overF.Visible = false
    end
    -- 提示淡掉
    for i = #toasts, 1, -1 do
      local o = toasts[i]
      local age = os.clock() - o.t
      if age > 4.4 then
        o.l:Destroy()
        table.remove(toasts, i)
      elseif age > 3.6 then
        o.l.TextTransparency = (age - 3.6) / 0.8
      end
    end
  end)
  C.on("gsInit", function()
    openPanel(nil)
    provP.Visible = false
    if editor then editor.root.Visible = false end
  end)
end

return GsUI
