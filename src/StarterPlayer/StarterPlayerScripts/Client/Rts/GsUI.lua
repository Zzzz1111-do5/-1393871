--!optimize 2
-- 大战略（客户端）——界面（第六十九包重做，用户 12-08「画面细节不够好看 ai感重」）：
--   字少：界面上只留名字和数，说明放进鼠标旁的提示；能用图标的用图标（GsIcons：北约兵种符号、资源、类别徽记、建筑）；
--   颜色只表意思（绿 = 自己 / 好、红 = 敌人 / 缺、琥珀 = 进行中 / 要注意）；数字等宽；面板深灰半透明、1 像素细线、方角
--   顶栏：国色条 + 国名 · 政治点数 · 稳定度 · 战争支持 · 人力 │ 民用 · 军用工厂 │ 石油 · 钢铁 · 铝 · 稀土（富余，缺了是红的）│ 紧张度 │ 日期 · 暂停 · 速度五格 · 回首都
--   左边一列：国策 F · 研究 R · 生产 P · 建设 B · 军队 T · 外交 G · 法令 L（图标 + 两个字 + 角上的键；国策、研究是屏幕中间的大窗）
--   生产线：装备的 3D 小图（沙盘的单位模型）+ 代数 I～III + 效率条；编制、选中的师、编制编辑窗：北约兵种符号
--   右下：选中的师；左下：点的省（建筑级数用小方块、资源用图标）；鼠标旁：悬停的省 / 说明；上面正中：事件卡片（左边一道颜色 + 图标）
local GsUI = {}

function GsUI.init(C)
  local Players = game:GetService("Players")
  local UIS = game:GetService("UserInputService")
  local G = C.GD
  local S = C.gs
  local Th = C.Theme
  local T, F, SZ = Th.C, Th.F, Th.S
  local K = C.ui
  local IC = C.gsIcon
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

  local ACC = T.WARN               -- 进行中（琥珀）
  local ACCENT = RGB(176, 150, 98) -- 标题栏下的铜色细线、做完的国策的圈（装饰，不表意思）
  local BG = RGB(22, 24, 27)       -- 面板底
  local DIM = RGB(36, 39, 42)      -- 不能点的卡片底
  local DONE = RGB(46, 60, 44)     -- 做完的卡片底
  local CUR = RGB(70, 60, 38)      -- 正在做的卡片底
  local SYM = RGB(30, 32, 34)      -- 兵种符号框里的底
  local ORG = RGB(126, 170, 100)   -- 组织度条
  local STR = RGB(190, 184, 170)   -- 兵力条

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
  local ROMAN = { "I", "II", "III", "IV" }
  local function txt(parent, s, size, font, col, xa, pos, sz) return K.text(parent, s, size, font, col, xa, pos, sz) end
  local function frame(parent, size, pos, col, tr) return K.frame(parent, size, pos, col, tr) end
  -- 上亮下暗（第七十包：原来全是平涂的块，像模板）：渐变的颜色乘在底色上，底色换了也照样有
  local function shade(o, bottom)
    local g = Instance.new("UIGradient")
    g.Rotation = 90
    g.Color = ColorSequence.new(RGB(255, 255, 255), bottom or RGB(196, 196, 196))
    g.Parent = o
    return g
  end
  local function button(parent, s, size, pos, primary)
    local b = K.button(parent, s, size, pos, primary)
    b.TextSize = SZ.small
    shade(b, RGB(178, 178, 178))
    K.stroke(b, 0.55, RGB(0, 0, 0))
    return b
  end
  -- 图标：GsIcons 的画法键；"unit:兵种" = 北约兵种符号
  local function icon(parent, key, s, pos, col)
    if not IC or not key then return nil end
    local u = string.match(key, "^unit:(.+)$")
    if u then
      local h = floor(s * 0.62)
      local holder = IC.holder(parent, s, s, pos)
      IC.unit(holder, u, s, h, U2(0, 0, 0, floor((s - h) / 2)), col, { fill = SYM, fillTr = 1 })
      return holder
    end
    if IC.has(key) then return IC.draw(parent, key, s, pos, col) end
    return nil
  end
  -- 把一个图标整个换色（画法里的实心块、描边）
  local function tint(ic, col)
    if not ic then return end
    for _, d in ipairs(ic:GetDescendants()) do
      if d:IsA("Frame") and d.BackgroundTransparency < 0.99 and d.Name ~= "Unit" then d.BackgroundColor3 = col end
      if d:IsA("UIStroke") then d.Color = col end
    end
  end
  -- 进度条：返回 设值(0～1, 颜色)
  local function pbar(parent, pos, size, col)
    local bg = frame(parent, size, pos, RGB(0, 0, 0), 0.45)
    local f = frame(bg, U2(0, 0, 1, 0), U2(), col or T.GOOD, 0)
    return function(v, c)
      f.Size = U2(math.clamp(v or 0, 0, 1), 0, 1, 0)
      if c then f.BackgroundColor3 = c end
    end, bg
  end
  -- 级数：maxN 个小方块，亮 n 个
  local function pips(parent, n, maxN, pos, col)
    local f = frame(parent, U2(0, maxN * 8, 0, 6), pos, T.PANEL, 1)
    for i = 1, maxN do
      local on = i <= n
      frame(f, U2(0, 6, 0, 6), U2(0, (i - 1) * 8, 0, 0), on and (col or T.TEXT) or RGB(70, 74, 76), on and 0 or 0.3).Name = "Pip"
    end
    return f
  end
  local function scroll(parent, pos, size)
    local s = Instance.new("ScrollingFrame")
    s.Position, s.Size = pos, size
    s.BackgroundTransparency = 1
    s.BorderSizePixel = 0
    s.ScrollBarThickness = 3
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
  -- 卡片（整块能点）：返回 按钮、描边
  local function card(parent, size, pos)
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.Size, b.Position = size, pos
    b.BackgroundColor3 = T.RAISE
    b.BackgroundTransparency = 0.3
    b.BorderSizePixel = 0
    b.Parent = parent
    shade(b, RGB(186, 186, 186))
    return b, K.stroke(b, 0.8)
  end
  -- 国旗（GsIcons 画的；key = 国号）
  local function flagOf(parent, nid, w, h, pos)
    if not IC or not IC.flag or not nid or nid == 0 then return frame(parent, U2(0, w, 0, h), pos, C.gsColor(nid), 0) end
    return IC.flag(parent, C.gsFlag(nid), w, h, pos)
  end
  -- 关掉 / 删掉：画的 ×
  local function closeBtn(parent, pos, onClick)
    local b = Instance.new("TextButton")
    b.Name = "Close"
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(0, 22, 0, 22)
    b.Position = pos
    b.BackgroundColor3 = T.RAISE
    b.BackgroundTransparency = 0.5
    b.BorderSizePixel = 0
    b.Parent = parent
    if IC then
      IC.line(b, 7, 7, 15, 15, 1.4, T.TEXT)
      IC.line(b, 15, 7, 7, 15, 1.4, T.TEXT)
    end
    b.MouseEnter:Connect(function() b.BackgroundTransparency = 0.15 end)
    b.MouseLeave:Connect(function() b.BackgroundTransparency = 0.5 end)
    if onClick then b.MouseButton1Click:Connect(onClick) end
    return b
  end
  local tipF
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
    if e.civ then out[#out + 1] = "民用工厂 +" .. e.civ end
    if e.mil then out[#out + 1] = "军用工厂 +" .. e.mil end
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
    if e.tech then out[#out + 1] = (CAT_NAME[e.tech.cat] or "") .. "研究进度 +" .. pct(e.tech.k) end
    groundText(e.ground, out)
    return table.concat(out, "\n")
  end
  local function techEff(t)
    local e, out = t.eff or {}, {}
    for eq, g in pairs(e.eq or {}) do out[#out + 1] = (G.EQ[eq] and G.EQ[eq].name or eq) .. " " .. (ROMAN[g] or tostring(g)) end
    for _, b in ipairs(e.bat or {}) do out[#out + 1] = "解锁 " .. (G.BAT[b] and G.BAT[b].name or b) end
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
  -- 国策树的四支（按列）：经济、军事、科研、外交
  local function focusCat(f)
    if f.x <= 2 then return "eco" elseif f.x <= 5 then return "mil2" elseif f.x <= 7 then return "sci" end
    return "dip"
  end
  local TECH_ICON = { inf = "t_inf", armor = "t_armor", art = "t_art", ind = "t_ind", elec = "t_elec", doc = "t_doc" }
  local BLD_ICON = { civ = "civ", mil = "mil", infra = "infra", aa = "aa", fort = "fort" }

  ---------------------------------------------------------------- 顶栏

  local top = frame(gui, U2(1, 0, 0, 44), U2(), RGB(36, 39, 42), 0.04)
  top.Active = true
  shade(top, RGB(150, 150, 150))
  K.line(top, U2(1, 0, 0, 1), U2(0, 0, 1, -1), 0.55, RGB(0, 0, 0))
  K.line(top, U2(1, 0, 0, 1), U2(0, 0, 1, -2), 0.9)
  -- 国旗 + 国名
  local flagBox = frame(top, U2(0, 36, 0, 24), U2(0, 10, 0, 10), T.PANEL, 1)
  local flagKey = nil
  local natName = txt(top, "", SZ.body, F.body, T.TEXT, nil, U2(0, 54, 0, 5), U2(0, 142, 0, 18))
  local natCamp = txt(top, "", SZ.tiny, F.cond, T.MUTE, nil, U2(0, 54, 0, 24), U2(0, 142, 0, 14))
  local function sep(x) K.line(top, U2(0, 1, 0, 24), U2(0, x, 0, 10), 0.8) end
  -- 一个读数：带颜色的小图标块 + 数（名字、说明在提示里；第七十包：原来是灰的线条图标）
  local CHIP = { pp = RGB(128, 104, 56), stab = RGB(70, 98, 72), ws = RGB(124, 64, 50), man = RGB(84, 90, 96), civ = RGB(96, 92, 80),
    mil = RGB(112, 88, 64), oil = RGB(52, 44, 30), steel = RGB(78, 86, 94), alu = RGB(124, 128, 130), rare = RGB(94, 76, 108), tension = RGB(124, 80, 44) }
  local function readout(x, w, key, tip)
    local f = frame(top, U2(0, w, 1, -1), U2(0, x, 0, 0), T.PANEL, 1)
    f.Active = true
    local chip = frame(f, U2(0, 22, 0, 22), U2(0, 0, 0, 11), CHIP[key] or RGB(70, 74, 78), 0)
    local cc = Instance.new("UICorner")
    cc.CornerRadius = UDim.new(0, 4)
    cc.Parent = chip
    shade(chip, RGB(170, 170, 170))
    K.stroke(chip, 0.5, RGB(0, 0, 0))
    icon(chip, key, 16, U2(0, 3, 0, 3), RGB(240, 236, 224))
    local v = txt(f, "", SZ.small, F.mono, T.TEXT, nil, U2(0, 27, 0, 13), U2(1, -27, 0, 18))
    if tip then hoverTip(f, tip) end
    return v
  end
  local ppT = readout(200, 56, "pp", function()
    local m = me()
    return m and string.format("政治点数 %d\n每天 +%.1f\n改法令 %d · 战争理由 %d", m.pp, G.PP_DAY + (m.ppDay or 0), G.LAW_COST, G.JUSTIFY_COST) or ""
  end)
  local stabT = readout(258, 58, "stab", function() return "稳定度\n低了工厂产出跟着降" end)
  local wsT = readout(318, 58, "ws", function() return "战争支持度\n决定能用哪些法令；打仗会慢慢涨" end)
  local manT = readout(378, 74, "man", function()
    local m = me()
    return m and string.format("人力 %s / 上限 %s\n训练新师、补员都从这里扣", fmt(m.man), fmt(m.manCap)) or ""
  end)
  sep(456)
  local civT = readout(462, 54, "civ", function()
    local m = me()
    return m and string.format("民用工厂 %d\n%d 座能用来建设", m.civ, m.civFree or 0) or ""
  end)
  local milT = readout(518, 54, "mil", function()
    local m = me()
    return m and string.format("军用工厂 %d\n%d 座在生产线上", m.mil, m.milUsed or 0) or ""
  end)
  sep(576)
  local resT = {}
  for i, r in ipairs(G.RES) do
    resT[r] = readout(582 + (i - 1) * 56, 54, r, function()
      local m = me()
      if not m then return "" end
      return string.format("%s\n每天产 %.1f · 生产线要 %.1f", G.RES_NAME[r], (m.res or {})[r] or 0, (m.resNeed or {})[r] or 0)
    end)
  end
  sep(808)
  local tenT = readout(814, 56, "tension", function() return "世界紧张度\n越高，大国越容易开战" end)
  -- 右边：日期、暂停、速度五格、回首都
  local dateT = txt(top, "", SZ.body, F.mono, T.TEXT, XA.Right, U2(1, -404, 0, 13), U2(0, 150, 0, 18))
  local pauseB = Instance.new("TextButton")
  pauseB.Name = "Pause"
  pauseB.AutoButtonColor = false
  pauseB.Text = ""
  pauseB.Size = U2(0, 28, 0, 26)
  pauseB.Position = U2(1, -246, 0, 9)
  pauseB.BackgroundColor3 = T.RAISE
  pauseB.BackgroundTransparency = 0.3
  pauseB.BorderSizePixel = 0
  pauseB.Parent = top
  shade(pauseB, RGB(178, 178, 178))
  K.stroke(pauseB, 0.55, RGB(0, 0, 0))
  local pauseBars = { frame(pauseB, U2(0, 3, 0, 12), U2(0, 9, 0, 7), T.TEXT, 0), frame(pauseB, U2(0, 3, 0, 12), U2(0, 16, 0, 7), T.TEXT, 0) }
  pauseB.MouseButton1Click:Connect(function() C.gsCmd("pause") end)
  hoverTip(pauseB, function() return "暂停 / 继续（空格）" end)
  local spBars = {}
  for i = 1, #G.SPEED do
    local b = Instance.new("TextButton")
    b.Name = "Speed" .. i
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(0, 10, 0, 26)
    b.Position = U2(1, -212 + (i - 1) * 12, 0, 9)
    b.BackgroundTransparency = 1
    b.Parent = top
    local h = floor(6 + i * 3.4)
    spBars[i] = frame(b, U2(0, 6, 0, h), U2(0, 2, 1, -h - 2), T.TEXT, 0)
    b.MouseButton1Click:Connect(function() C.gsCmd("speed", i) end)
    hoverTip(b, function() return "速度 " .. i .. "（1～5）" end)
  end
  local homeB = button(top, "回首都", U2(0, 76, 0, 26), U2(1, -88, 0, 9), false)
  homeB.MouseButton1Click:Connect(function() C.gsLeave() end)

  ---------------------------------------------------------------- 左边一列：面板按钮

  local PANELS = {
    { id = "focus", name = "国策", key = "F", icon = "ws" }, { id = "tech", name = "研究", key = "R", icon = "sci" },
    { id = "prod", name = "生产", key = "P", icon = "mil" }, { id = "cons", name = "建设", key = "B", icon = "civ" },
    { id = "army", name = "军队", key = "T", icon = "unit:inf" }, { id = "dip", name = "外交", key = "G", icon = "dip" },
    { id = "law", name = "法令", key = "L", icon = "pp" },
  }
  local menu = frame(gui, U2(0, 54, 0, #PANELS * 52 + 6), U2(0, 0, 0, 50), RGB(30, 33, 36), 0.05)
  menu.Active = true
  shade(menu, RGB(170, 170, 170))
  K.stroke(menu, 0.6, RGB(0, 0, 0))
  local menuBtns = {}
  local open = nil
  local panels = {}
  local function openPanel(id)
    if open == id then id = nil end
    open = id
    for pid, p in pairs(panels) do p.root.Visible = pid == id end
    for pid, mb in pairs(menuBtns) do
      local on = pid == id
      mb.b.BackgroundColor3 = on and T.SEL or T.RAISE
      mb.b.BackgroundTransparency = on and 0 or 0.55
      mb.bar.BackgroundTransparency = on and 0 or 1
      tint(mb.ic, on and T.TEXT or T.MUTE)
    end
    if id and panels[id].refresh then pcall(panels[id].refresh, true) end
    C.gsPanel = id
    C.emit("gsPanel", id)
  end
  C.gsOpenPanel = openPanel
  for i, p in ipairs(PANELS) do
    local b = card(menu, U2(0, 46, 0, 46), U2(0, 4, 0, 4 + (i - 1) * 52))
    b.BackgroundTransparency = 0.55
    local ic = icon(b, p.icon, 18, U2(0, 14, 0, 6), T.MUTE)
    txt(b, p.name, SZ.tiny, F.body, T.TEXT, XA.Center, U2(0, 0, 0, 27), U2(1, 0, 0, 14))
    txt(b, p.key, 10, F.mono, T.FAINT, XA.Right, U2(0, 0, 0, 1), U2(1, -3, 0, 12))
    local bar = frame(b, U2(0, 2, 1, -8), U2(0, 0, 0, 4), ACC, 1)
    b.MouseButton1Click:Connect(function() openPanel(p.id) end)
    hoverTip(b, function() return p.name .. "（" .. p.key .. "）" end)
    menuBtns[p.id] = { b = b, ic = ic, bar = bar }
  end

  -- 面板外框：big = 屏幕中间的大窗；否则左边窄的
  local function panelFrame(id, title, big, iconKey)
    local root
    if big then
      root = frame(gui, U2(0, 1060, 0, 560), U2(0.5, 26, 0.5, 14), BG, 0.04)
      root.AnchorPoint = V2(0.5, 0.5)
    else
      root = frame(gui, U2(0, 430, 1, -62), U2(0, 60, 0, 50), BG, 0.06)
    end
    root.Active = true
    root.Visible = false
    -- 第七十包：面板有上下明暗、一条标题栏（稍亮）+ 下面一道铜色细线、外圈一道黑边 + 里面一道亮边（原来是一块平的深灰加一圈细线）
    root.BackgroundColor3 = RGB(34, 37, 40)
    shade(root, RGB(160, 160, 160))
    K.stroke(root, 0.35, RGB(0, 0, 0))
    local inner = frame(root, U2(1, -2, 1, -2), U2(0, 1, 0, 1), T.PANEL, 1)
    K.stroke(inner, 0.9)
    local bar = frame(root, U2(1, 0, 0, 40), U2(), RGB(52, 56, 60), 0.1)
    shade(bar, RGB(170, 170, 170))
    frame(root, U2(1, 0, 0, 1), U2(0, 0, 0, 40), ACCENT, 0.35)
    icon(root, iconKey, 18, U2(0, 14, 0, 11), T.MUTE)
    txt(root, title, SZ.sub, F.body, T.TEXT, nil, U2(0, 40, 0, 9), U2(1, -90, 0, 22))
    closeBtn(root, U2(1, -34, 0, 9), function() openPanel(nil) end)
    local body = frame(root, U2(1, -24, 1, -52), U2(0, 12, 0, 46), T.PANEL, 1)
    local p = { root = root, body = body }
    panels[id] = p
    return p
  end
  -- 面板顶上的一行：图标 + 小字 + 数
  local function headRow(parent, key, label)
    local head = frame(parent, U2(1, 0, 0, 22), U2(), T.PANEL, 1)
    icon(head, key, 14, U2(0, 0, 0, 4), T.MUTE)
    local x = 20
    if label then
      local w = utf8.len(label) * 12
      txt(head, label, SZ.tiny, F.body, T.MUTE, nil, U2(0, x, 0, 4), U2(0, w + 4, 0, 15))
      x += w + 7
    end
    local v = txt(head, "", SZ.body, F.mono, T.TEXT, nil, U2(0, x, 0, 2), U2(0, 90, 0, 18))
    return head, v
  end

  ---------------------------------------------------------------- 国策（大窗：一棵树）

  do
    local p = panelFrame("focus", "国策", true, "ws")
    local cur = frame(p.body, U2(1, 0, 0, 30), U2(), T.PANEL, 1)
    local curIc = frame(cur, U2(0, 16, 0, 16), U2(0, 0, 0, 2), T.PANEL, 1)
    local curT = txt(cur, "", SZ.body, F.body, T.TEXT, nil, U2(0, 24, 0, 1), U2(0, 300, 0, 18))
    local curD = txt(cur, "", SZ.tiny, F.mono, T.MUTE, XA.Right, U2(0, 300, 0, 3), U2(0, 80, 0, 14))
    local curSet = pbar(cur, U2(0, 0, 0, 23), U2(0, 380, 0, 3), ACC)
    local curKey = false
    local sc = scroll(p.body, U2(0, 0, 0, 38), U2(1, 0, 1, -38))
    sc.ScrollingDirection = Enum.ScrollingDirection.XY
    sc.AutomaticCanvasSize = Enum.AutomaticSize.XY
    -- 第七十包：每一项是一枚圆徽章（四支各一种底色、白的徽记）+ 下面一块名牌；做完的金圈、正在做的琥珀圈（原来是一排排灰卡片）
    local CW, CH, GX, GY = 98, 74, 103, 86
    local BRANCH = { eco = RGB(138, 112, 58), mil2 = RGB(124, 62, 48), sci = RGB(48, 104, 90), dip = RGB(92, 74, 108) }
    local GOLD = RGB(214, 180, 98)
    local nodes = {}
    -- 连线（前置 → 这一项）：竖、横、竖
    local function link(a, b)
      local fa, fb = G.FOCUS[a], G.FOCUS[b]
      if not fa or not fb then return end
      local x1, y1 = (fa.x - 1) * GX + CW / 2, (fa.y - 1) * GY + CH
      local x2, y2 = (fb.x - 1) * GX + CW / 2, (fb.y - 1) * GY
      local ym = (y1 + y2) / 2
      K.line(sc, U2(0, 1, 0, ym - y1), U2(0, x1, 0, y1), 0.62)
      K.line(sc, U2(0, math.abs(x2 - x1) + 1, 0, 1), U2(0, min(x1, x2), 0, ym), 0.62)
      K.line(sc, U2(0, 1, 0, y2 - ym), U2(0, x2, 0, ym), 0.62)
    end
    for _, key in ipairs(G.FOCUS_LIST) do
      local f = G.FOCUS[key]
      for _, r in ipairs(f.req or {}) do link(r, key) end
      for _, r in ipairs(f.any or {}) do link(r, key) end
    end
    for _, key in ipairs(G.FOCUS_LIST) do
      local f = G.FOCUS[key]
      local b, st = card(sc, U2(0, CW, 0, CH), U2(0, (f.x - 1) * GX, 0, (f.y - 1) * GY))
      b.BackgroundTransparency = 1
      st.Transparency = 1
      local cat = focusCat(f)
      local badge = frame(b, U2(0, 40, 0, 40), U2(0.5, -20, 0, 0), BRANCH[cat], 0)
      badge.Name = "Badge"
      local bc = Instance.new("UICorner")
      bc.CornerRadius = UDim.new(1, 0)
      bc.Parent = badge
      shade(badge, RGB(120, 120, 120))
      local ring = Instance.new("UIStroke")
      ring.Thickness = 2
      ring.Color = RGB(200, 198, 188)
      ring.Parent = badge
      local ic = icon(badge, cat, 20, U2(0, 10, 0, 10), RGB(242, 238, 226))
      local plate = frame(b, U2(1, 0, 0, 30), U2(0, 0, 0, 43), RGB(30, 32, 35), 0.08)
      K.stroke(plate, 0.55, RGB(0, 0, 0))
      shade(plate, RGB(190, 190, 190))
      local nm = txt(b, f.name, SZ.tiny, F.body, T.TEXT, XA.Center, U2(0, 2, 0, 44), U2(1, -4, 0, 15))
      local dd = txt(b, f.days .. "天", 10, F.mono, T.MUTE, XA.Center, U2(0, 2, 0, 59), U2(1, -4, 0, 12))
      local set = pbar(b, U2(0, 3, 1, -3), U2(1, -6, 0, 2), ACC)
      b.MouseButton1Click:Connect(function() C.gsCmd("focus", key) end)
      hoverTip(b, function()
        local s = f.name .. " · " .. f.days .. " 天\n" .. focusEff(f)
        if f.excl then
          local ex = {}
          for _, e in ipairs(f.excl) do ex[#ex + 1] = G.FOCUS[e] and G.FOCUS[e].name or e end
          s = s .. "\n与「" .. table.concat(ex, "」「") .. "」互斥"
        end
        return s
      end)
      nodes[key] = { b = b, st = st, nm = nm, dd = dd, set = set, ic = ic, badge = badge, ring = ring, plate = plate, cat = cat, state = nil }
    end
    frame(sc, U2(0, 10, 0, 10), U2(0, 10 * GX, 0, 5 * GY), T.PANEL, 1)
    p.refresh = function()
      local m = me()
      if not m then return end
      local done = setOf(m.fdone)
      local fk = m.focus and m.focus[1]
      if fk and G.FOCUS[fk] then
        curT.Text = G.FOCUS[fk].name
        curD.Text = string.format("%d / %d 天", I(m.focus[2]), G.FOCUS[fk].days)
        curSet(m.focus[2] / G.FOCUS[fk].days)
      else
        curT.Text = "—"
        curD.Text = ""
        curSet(0)
      end
      if curKey ~= (fk or false) then
        curKey = fk or false
        clear(curIc)
        if fk and G.FOCUS[fk] then icon(curIc, focusCat(G.FOCUS[fk]), 16, U2(), ACC) end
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
        local state = isDone(key) and "done" or ((key == fk) and "cur" or (ok and "open" or "shut"))
        if state ~= n.state then
          n.state = state
          -- 徽章：能做的是本色、做完的金圈、正在做的琥珀圈、还做不了的褪色
          local base = BRANCH[n.cat]
          local badgeC, ringC, ringT, icC, txc, plateC = base:Lerp(RGB(60, 62, 64), 0.6), RGB(96, 98, 100), 0.3, RGB(150, 150, 146), T.FAINT, RGB(28, 30, 32)
          if state == "done" then
            badgeC, ringC, ringT, icC, txc, plateC = base, GOLD, 0, RGB(250, 244, 226), T.TEXT, RGB(40, 46, 36)
          elseif state == "cur" then
            badgeC, ringC, ringT, icC, txc, plateC = base:Lerp(RGB(255, 255, 255), 0.08), ACC, 0, RGB(255, 250, 236), T.TEXT, RGB(58, 50, 34)
          elseif state == "open" then
            badgeC, ringC, ringT, icC, txc, plateC = base, RGB(220, 218, 208), 0.15, RGB(242, 238, 226), T.TEXT, RGB(36, 38, 41)
          end
          n.badge.BackgroundColor3 = badgeC
          n.ring.Color = ringC
          n.ring.Transparency = ringT
          n.plate.BackgroundColor3 = plateC
          n.nm.TextColor3 = txc
          n.dd.TextColor3 = (state == "shut") and T.FAINT or T.MUTE
          tint(n.ic, icC)
          n.set(state == "done" and 1 or 0, state == "done" and GOLD or ACC)
        end
        if state == "cur" then n.set(m.focus[2] / f.days, ACC) end
      end
    end
  end

  ---------------------------------------------------------------- 研究（大窗：研究格 + 六类 + 按年份排的卡）

  do
    local p = panelFrame("tech", "研究", true, "sci")
    local slotF = frame(p.body, U2(1, 0, 0, 52), U2(), T.PANEL, 1)
    local slotW = {}
    local selSlot = nil
    for i = 1, 6 do
      local b, st = card(slotF, U2(0, 166, 0, 46), U2(0, (i - 1) * 172, 0, 0))
      local holder = frame(b, U2(0, 18, 0, 18), U2(0, 7, 0, 8), T.PANEL, 1)
      local nm = txt(b, "", SZ.small, F.body, T.TEXT, nil, U2(0, 32, 0, 5), U2(1, -38, 0, 18))
      local dd = txt(b, "", 10, F.mono, T.MUTE, nil, U2(0, 32, 0, 25), U2(1, -38, 0, 12))
      local set = pbar(b, U2(0, 0, 1, -3), U2(1, 0, 0, 3), ACC)
      b.MouseButton1Click:Connect(function()
        selSlot = (selSlot == i) and nil or i
        if p.refresh then p.refresh() end
      end)
      hoverTip(b, function() return "研究格 " .. i .. "\n选中后点一张卡，换成那一项" end)
      slotW[i] = { b = b, st = st, nm = nm, dd = dd, set = set, holder = holder, key = false }
    end
    local tabs = frame(p.body, U2(1, 0, 0, 28), U2(0, 0, 0, 58), T.PANEL, 1)
    local cat = G.TECH_CATS[1].id
    local tabB = {}
    local grid = scroll(p.body, U2(0, 0, 0, 94), U2(1, 0, 1, -94))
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
        txt(grid, tostring(y), 10, F.mono, T.FAINT, XA.Left, U2(0, col * 128, 0, 0), U2(0, 120, 0, 12))
        K.line(grid, U2(0, 120, 0, 1), U2(0, col * 128, 0, 13), 0.88)
        for r, k in ipairs(byYear[y] or {}) do
          local t = G.TECH[k]
          local b, st = card(grid, U2(0, 120, 0, 56), U2(0, col * 128, 0, 18 + (r - 1) * 62))
          local nm = txt(b, t.name, SZ.tiny, F.body, T.TEXT, nil, U2(0, 7, 0, 5), U2(1, -14, 0, 30))
          nm.TextWrapped = true
          nm.TextYAlignment = Enum.TextYAlignment.Top
          local dd = txt(b, "", 10, F.mono, T.MUTE, nil, U2(0, 7, 1, -16), U2(1, -14, 0, 12))
          b.MouseButton1Click:Connect(function()
            local m = me()
            if not m then return end
            local slot = selSlot
            if not slot then
              for i = 1, m.nslots do if not m.slots[i] then slot = i break end end
            end
            if not slot then
              C.gsToast("研究格满了：先选一个格", T.WARN, "sci")
              return
            end
            C.gsCmd("research", slot, k)
            selSlot = nil
          end)
          hoverTip(b, function()
            local s = t.name .. " · " .. t.year .. " · " .. t.days .. " 天\n" .. techEff(t)
            if t.req then
              local rr = {}
              for _, q in ipairs(t.req) do rr[#rr + 1] = G.TECH[q] and G.TECH[q].name or q end
              s = s .. "\n前置：" .. table.concat(rr, "、")
            end
            if t.excl then s = s .. "\n学说三选一" end
            return s
          end)
          cards[k] = { b = b, st = st, nm = nm, dd = dd }
        end
      end
      frame(grid, U2(0, 10, 0, 10), U2(0, 0, 0, 18 + 4 * 62), T.PANEL, 1)
    end
    for i, c in ipairs(G.TECH_CATS) do
      local b = card(tabs, U2(0, 92, 1, 0), U2(0, (i - 1) * 96, 0, 0))
      local ic = icon(b, TECH_ICON[c.id], 16, U2(0, 8, 0, 6), T.MUTE)
      txt(b, c.name, SZ.small, F.body, T.TEXT, nil, U2(0, 30, 0, 5), U2(1, -34, 0, 17))
      tabB[c.id] = { b = b, ic = ic }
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
        local key = s and s[1] or false
        if key ~= w.key then
          w.key = key
          clear(w.holder)
          if key and G.TECH[key] then icon(w.holder, TECH_ICON[G.TECH[key].cat], 18, U2(), ACC) end
        end
        if s then
          inSlot[s[1]] = true
          local t = G.TECH[s[1]]
          w.nm.Text = t and t.name or s[1]
          w.nm.TextColor3 = T.TEXT
          w.dd.Text = string.format("%d / %d 天", I(s[2]), I(s[3]))
          w.set(s[2] / max(1, s[3]), ACC)
        else
          w.nm.Text = "空"
          w.nm.TextColor3 = T.FAINT
          w.dd.Text = ""
          w.set(0)
        end
        w.st.Transparency = (selSlot == i) and 0 or 0.8
        w.st.Color = (selSlot == i) and ACC or T.LINE
      end
      for c, tb in pairs(tabB) do
        local on = c == cat
        tb.b.BackgroundColor3 = on and T.SEL or T.RAISE
        tb.b.BackgroundTransparency = on and 0 or 0.45
        tint(tb.ic, on and T.TEXT or T.MUTE)
      end
      for k, cw in pairs(cards) do
        local t = G.TECH[k]
        local ok = not have[k] and not inSlot[k]
        for _, q in ipairs(t.req or {}) do if not have[q] then ok = false end end
        local blocked = false
        for _, e in ipairs(t.excl or {}) do if have[e] or inSlot[e] then blocked = true ok = false end end
        local ahead = max(0, t.year - y)
        local days = floor(t.days * (1 + G.AHEAD_PENALTY * ahead) / (1 + (m.research or 0)))
        if have[k] then
          cw.dd.Text = "完成"
          cw.dd.TextColor3 = T.GOOD
          cw.b.BackgroundColor3 = DONE
          cw.nm.TextColor3 = T.TEXT
          cw.st.Transparency = 0.85
        elseif inSlot[k] then
          cw.dd.Text = "研究中"
          cw.dd.TextColor3 = ACC
          cw.b.BackgroundColor3 = CUR
          cw.nm.TextColor3 = T.TEXT
          cw.st.Transparency = 0.3
        elseif ok then
          cw.dd.Text = string.format("%d 天%s", days, ahead > 0 and " · 超前" or "")
          cw.dd.TextColor3 = (ahead > 0) and ACC or T.MUTE
          cw.b.BackgroundColor3 = T.RAISE
          cw.nm.TextColor3 = T.TEXT
          cw.st.Transparency = 0.55
        else
          cw.dd.Text = blocked and "另一条学说" or string.format("%d 天", days)
          cw.dd.TextColor3 = T.FAINT
          cw.b.BackgroundColor3 = DIM
          cw.nm.TextColor3 = T.FAINT
          cw.st.Transparency = 0.9
        end
      end
    end
  end

  ---------------------------------------------------------------- 生产（左边：生产线、仓库）

  -- 装备的 3D 小图：沙盘的单位模型（按自己的阵营的涂装）
  local function eqPreview(parent, eq, size, pos)
    local def = G.EQ[eq]
    local n = myNat()
    local camp = (n and (n.camp == "west" or n.camp == "east")) and n.camp or (((S.you or 1) % 2 == 1) and "west" or "east")
    local model = nil
    if def and def.model and C.unitPreview then
      local ok, mdl = pcall(function() return C.unitPreview(def.model, camp, 1) end)
      if ok then model = mdl end
    end
    local vp = K.preview(parent, model, size, pos, 140)
    vp.Name = "EqPic"
    vp:SetAttribute("Eq", eq)
    return vp
  end
  do
    local p = panelFrame("prod", "生产", false, "mil")
    local head, headV = headRow(p.body, "mil", "军用工厂")
    local effT = txt(head, "", SZ.tiny, F.mono, T.MUTE, XA.Right, U2(1, -140, 0, 4), U2(0, 140, 0, 15))
    local list = scroll(p.body, U2(0, 0, 0, 28), U2(1, 0, 0.6, -28))
    local addB = button(p.body, "+ 生产线", U2(0, 96, 0, 24), U2(0, 0, 0.6, 6), false)
    local stockF = frame(p.body, U2(1, 0, 0.4, -40), U2(0, 0, 0.6, 40), T.PANEL, 1)
    local pick = frame(p.body, U2(1, 0, 0, 154), U2(0, 0, 0.6, 36), BG, 0.02)
    pick.Visible = false
    pick.ZIndex = 5
    K.stroke(pick, 0.8)
    addB.MouseButton1Click:Connect(function()
      pick.Visible = not pick.Visible
      clear(pick)
      local m = me()
      if not m or not pick.Visible then return end
      local i = 0
      for _, eq in ipairs(G.EQ_ORDER) do
        if (m.eqGen[eq] or 0) >= 1 then
          local b = card(pick, U2(0, 96, 0, 46), U2(0, 6 + (i % 4) * 100, 0, 6 + floor(i / 4) * 50))
          eqPreview(b, eq, U2(0, 42, 0, 42), U2(0, 2, 0, 2))
          local l = txt(b, G.EQ[eq].name, SZ.tiny, F.body, T.TEXT, nil, U2(0, 44, 0, 5), U2(1, -46, 0, 30))
          l.TextWrapped = true
          l.TextYAlignment = Enum.TextYAlignment.Top
          txt(b, ROMAN[m.eqGen[eq]] or "", 10, F.mono, ACC, nil, U2(0, 44, 1, -14), U2(0, 30, 0, 12))
          b.MouseButton1Click:Connect(function()
            C.gsCmd("addLine", eq)
            pick.Visible = false
          end)
          i += 1
        end
      end
    end)
    local rows, sig, stockSig = {}, "", ""
    p.refresh = function(force)
      local m = me()
      if not m then return end
      headV.Text = string.format("%d/%d", m.milUsed or 0, m.mil or 0)
      effT.Text = "效率上限 " .. pct(m.effCap)
      local s = {}
      for _, ln in ipairs(m.lines) do s[#s + 1] = ln[1] end
      local sg = table.concat(s, ",")
      if sg ~= sig or force then
        sig = sg
        clear(list)
        table.clear(rows)
        for i, ln in ipairs(m.lines) do
          local idx = i
          local eq = ln[1]
          local r = frame(list, U2(1, -6, 0, 52), U2(0, 0, 0, (i - 1) * 56), T.RAISE, 0.62)
          eqPreview(r, eq, U2(0, 48, 0, 48), U2(0, 2, 0, 2))
          txt(r, G.EQ[eq] and G.EQ[eq].name or eq, SZ.small, F.body, T.TEXT, nil, U2(0, 56, 0, 6), U2(0, 116, 0, 17))
          local gen = txt(r, "", SZ.tiny, F.mono, ACC, nil, U2(0, 56, 0, 27), U2(0, 28, 0, 14))
          local out = txt(r, "", SZ.tiny, F.mono, T.MUTE, nil, U2(0, 84, 0, 27), U2(0, 90, 0, 14))
          local minus = button(r, "−", U2(0, 22, 0, 22), U2(0, 178, 0, 15), false)
          local facT = txt(r, "", SZ.body, F.mono, T.TEXT, XA.Center, U2(0, 200, 0, 17), U2(0, 28, 0, 18))
          local plus = button(r, "+", U2(0, 22, 0, 22), U2(0, 228, 0, 15), false)
          local effL = txt(r, "", 10, F.mono, T.MUTE, nil, U2(0, 262, 0, 10), U2(0, 70, 0, 12))
          local effSet = pbar(r, U2(0, 262, 0, 26), U2(0, 66, 0, 4), T.GOOD)
          local short = frame(r, U2(0, 16, 0, 16), U2(0, 340, 0, 18), T.PANEL, 1)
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
          closeBtn(r, U2(1, -28, 0, 15), function() C.gsCmd("delLine", idx) end)
          hoverTip(r, function()
            local mm = me()
            local l = mm and mm.lines[idx]
            if not l then return "" end
            local def = G.EQ[l[1]]
            local res = {}
            for rk, v in pairs(def.res or {}) do res[#res + 1] = string.format("%s %.2f", G.RES_NAME[rk], v) end
            return string.format("%s · 每件 %.1f 产能\n每座工厂每天要 %s\n效率 %s / 上限 %s%s", def.name, def.ic, table.concat(res, "、"), pct(l[3]), pct(mm.effCap),
              (l[6] == 1) and "\n缺资源，减产" or "")
          end)
          rows[i] = { gen = gen, facT = facT, out = out, effSet = effSet, effL = effL, short = short, shortKey = false }
        end
      end
      for i, ln in ipairs(m.lines) do
        local r = rows[i]
        if r then
          r.gen.Text = ROMAN[ln[4]] or tostring(ln[4])
          r.facT.Text = tostring(ln[2])
          r.out.Text = string.format("%.2f/天", ln[5])
          r.effL.Text = "效率 " .. pct(ln[3])
          r.effSet(ln[3] / max(0.01, m.effCap or 1))
          -- 缺资源：右边亮一个红的资源图标（这条线要的、最缺的那种）
          local sh = false
          if ln[6] == 1 then
            local worst = math.huge
            for rk in pairs(G.EQ[ln[1]] and G.EQ[ln[1]].res or {}) do
              local have, need = (m.res or {})[rk] or 0, (m.resNeed or {})[rk] or 0
              local k = (need > 0) and have / need or math.huge
              if k < worst then worst, sh = k, rk end
            end
          end
          if sh ~= r.shortKey then
            r.shortKey = sh
            clear(r.short)
            if sh then icon(r.short, sh, 16, U2(), T.BAD) end
          end
        end
      end
      -- 仓库：两列（名字 · 件数）
      local st = {}
      for _, eq in ipairs(G.EQ_ORDER) do
        local c = (m.stock or {})[eq] or 0
        if c > 0 or (m.eqGen[eq] or 0) >= 1 then st[#st + 1] = eq .. "=" .. I(c) end
      end
      local sg2 = table.concat(st, ",")
      if sg2 ~= stockSig or force then
        stockSig = sg2
        clear(stockF)
        txt(stockF, "仓库", SZ.tiny, F.body, T.MUTE, nil, U2(), U2(1, 0, 0, 14))
        K.line(stockF, U2(1, 0, 0, 1), U2(0, 0, 0, 17), 0.86)
        local j = 0
        for _, eq in ipairs(G.EQ_ORDER) do
          local c = (m.stock or {})[eq] or 0
          if c > 0 or (m.eqGen[eq] or 0) >= 1 then
            local cx, cy = (j % 2) * 205, 23 + floor(j / 2) * 17
            txt(stockF, G.EQ[eq].name, SZ.tiny, F.body, T.MUTE, nil, U2(0, cx, 0, cy), U2(0, 120, 0, 15))
            txt(stockF, fmt(c), SZ.tiny, F.mono, (c > 0) and T.TEXT or T.FAINT, XA.Right, U2(0, cx + 120, 0, cy), U2(0, 70, 0, 15))
            j += 1
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 建设（左边：要盖的、队列）

  do
    local p = panelFrame("cons", "建设", false, "civ")
    local _, headV = headRow(p.body, "civ", "民用工厂")
    local kinds = frame(p.body, U2(1, 0, 0, 54), U2(0, 0, 0, 28), T.PANEL, 1)
    local kindB = {}
    C.gsBuildKind = nil
    for i, k in ipairs(G.BLD_ORDER) do
      local b, st = card(kinds, U2(0, 78, 0, 50), U2(0, (i - 1) * 81, 0, 0))
      local ic = icon(b, BLD_ICON[k], 18, U2(0.5, -9, 0, 6), T.MUTE)
      txt(b, G.BLD[k].name, SZ.tiny, F.body, T.TEXT, XA.Center, U2(0, 0, 0, 29), U2(1, 0, 0, 15))
      kindB[k] = { b = b, st = st, ic = ic }
      b.MouseButton1Click:Connect(function()
        C.gsBuildKind = (C.gsBuildKind == k) and nil or k
        C.emit("gsBuildMode", C.gsBuildKind)
      end)
      hoverTip(b, function()
        local d = G.BLD[k]
        return string.format("%s · %d 建设点数%s%s\n点地图上自己的%s · Shift 连着盖 · 右键退出", d.name, d.cost, d.slot and " · 占建筑位" or "",
          d.max and (" · 最多 " .. d.max .. " 级") or "", d.prov and "省" or "地区")
      end)
    end
    local list = scroll(p.body, U2(0, 0, 0, 90), U2(1, 0, 1, -90))
    local rows, sig = {}, ""
    p.refresh = function(force)
      local m = me()
      if not m then return end
      headV.Text = string.format("%d/%d", m.civFree or 0, m.civ or 0)
      for k, kb in pairs(kindB) do
        local on = C.gsBuildKind == k
        kb.b.BackgroundColor3 = on and T.SEL or T.RAISE
        kb.b.BackgroundTransparency = on and 0 or 0.3
        kb.st.Color = on and ACC or T.LINE
        kb.st.Transparency = on and 0.1 or 0.8
        tint(kb.ic, on and ACC or T.MUTE)
      end
      local s = {}
      for _, c in ipairs(m.cons) do s[#s + 1] = c[1] .. c[2] .. "." .. c[3] end
      local sg = table.concat(s, ",")
      if sg ~= sig or force then
        sig = sg
        clear(list)
        table.clear(rows)
        for i, c in ipairs(m.cons) do
          local idx = i
          local r = frame(list, U2(1, -6, 0, 40), U2(0, 0, 0, (i - 1) * 44), T.RAISE, 0.62)
          icon(r, BLD_ICON[c[1]] or "civ", 18, U2(0, 9, 0, 11), T.MUTE)
          local where = ""
          if c[2] and c[2] > 0 and S.map then where = S.map.S[c[2]] and S.map.S[c[2]].name or ""
          elseif c[3] and c[3] > 0 and S.map then
            local pr = S.map.P[c[3]]
            where = pr and S.map.S[pr.state].name or ""
          end
          txt(r, G.BLD[c[1]] and G.BLD[c[1]].name or c[1], SZ.small, F.body, T.TEXT, nil, U2(0, 36, 0, 3), U2(0, 80, 0, 17))
          txt(r, where, SZ.tiny, F.body, T.MUTE, nil, U2(0, 118, 0, 4), U2(0, 150, 0, 15))
          local set = pbar(r, U2(0, 36, 0, 27), U2(1, -132, 0, 4), ACC)
          local info = txt(r, "", 10, F.mono, T.MUTE, XA.Right, U2(1, -92, 0, 22), U2(0, 32, 0, 12))
          local up = button(r, "↑", U2(0, 22, 0, 22), U2(1, -54, 0, 9), false)
          up.MouseButton1Click:Connect(function() C.gsCmd("consUp", idx) end)
          closeBtn(r, U2(1, -28, 0, 9), function() C.gsCmd("unbuild", idx) end)
          hoverTip(r, function()
            local mm = me()
            local cc = mm and mm.cons[idx]
            if not cc then return "" end
            local cost = G.BLD[cc[1]] and G.BLD[cc[1]].cost or 1
            return string.format("%s · %d / %d\n%d 座民用工厂在干", G.BLD[cc[1]] and G.BLD[cc[1]].name or cc[1], I(cc[4]), cost, cc[5] or 0)
          end)
          rows[i] = { set = set, info = info }
        end
      end
      for i, c in ipairs(m.cons) do
        local r = rows[i]
        if r then
          local cost = G.BLD[c[1]] and G.BLD[c[1]].cost or 1
          r.set(c[4] / cost)
          r.info.Text = tostring(c[5] or 0)
        end
      end
    end
    C.on("gsBuildMode", function() if open == "cons" then p.refresh() end end)
  end

  ---------------------------------------------------------------- 军队（左边：编制、训练）+ 编制编辑窗

  -- 编制的小图：每列竖着排兵种符号（同纸面上的编制表）
  local function tplGrid(parent, tp, pos, w)
    local h = floor(w * 0.62)
    local f = frame(parent, U2(0, 5 * (w + 3), 0, 5 * (h + 2)), pos, T.PANEL, 1)
    if not IC then return f end
    for c, col in ipairs(tp.cols or {}) do
      for r, k in ipairs(col) do
        IC.unit(f, k, w, h, U2(0, (c - 1) * (w + 3), 0, (r - 1) * (h + 2)), T.TEXT, { fill = SYM })
      end
    end
    return f
  end
  local editor
  do
    local p = panelFrame("army", "军队", false, "unit:inf")
    local head, headV = headRow(p.body, "unit:inf", "师")
    icon(head, "man", 14, U2(0, 104, 0, 4), T.MUTE)
    local manV = txt(head, "", SZ.body, F.mono, T.TEXT, nil, U2(0, 124, 0, 2), U2(0, 90, 0, 18))
    local newB = button(head, "新编制", U2(0, 70, 0, 22), U2(1, -70, 0, 0), false)
    local tplList = scroll(p.body, U2(0, 0, 0, 28), U2(1, 0, 0.58, -28))
    txt(p.body, "训练", SZ.tiny, F.body, T.MUTE, nil, U2(0, 0, 0.58, 8), U2(1, 0, 0, 14))
    K.line(p.body, U2(1, 0, 0, 1), U2(0, 0, 0.58, 25), 0.86)
    local trList = scroll(p.body, U2(0, 0, 0.58, 31), U2(1, 0, 0.42, -31))
    newB.MouseButton1Click:Connect(function() if editor then editor.open(nil) end end)
    local tsig, rsig = "", ""
    local trRows = {}
    p.refresh = function(force)
      local m = me()
      if not m then return end
      local nd = 0
      for _ in pairs(m.own or {}) do nd += 1 end
      headV.Text = tostring(nd)
      manV.Text = fmt(m.man)
      local ids = {}
      for tid in pairs(m.tpls or {}) do ids[#ids + 1] = tonumber(tid) end
      table.sort(ids)
      local s = {}
      for _, tid in ipairs(ids) do
        local tp = m.tpls[tostring(tid)]
        local cs = {}
        for _, col in ipairs(tp.cols) do cs[#cs + 1] = table.concat(col, "/") end
        s[#s + 1] = tid .. tp.name .. table.concat(cs, "|") .. ":" .. table.concat(tp.sup or {}, "/")
      end
      local sg = table.concat(s, ",")
      if sg ~= tsig or force then
        tsig = sg
        clear(tplList)
        for i, tid in ipairs(ids) do
          local tp = m.tpls[tostring(tid)]
          local st = G.divStats(tp, m.eqGen)
          local r = frame(tplList, U2(1, -6, 0, 96), U2(0, 0, 0, (i - 1) * 100), T.RAISE, 0.62)
          txt(r, tp.name, SZ.small, F.body, T.TEXT, nil, U2(0, 8, 0, 5), U2(0, 150, 0, 17))
          tplGrid(r, tp, U2(0, 8, 0, 28), 16)
          -- 支援连：一排小符号
          if IC then
            for j, k in ipairs(tp.sup or {}) do IC.unit(r, k, 12, 8, U2(0, 8 + (j - 1) * 15, 0, 85), T.MUTE, { fill = SYM }) end
          end
          local stats = {
            { "软攻", I(st.soft) }, { "硬攻", I(st.hard) }, { "防御", I(st.def) }, { "突破", I(st.brk) },
            { "组织", I(st.org) }, { "兵力", I(st.hp) }, { "宽度", I(st.width) }, { "装甲", I(st.armor) },
          }
          for j, kv in ipairs(stats) do
            local cx, cy = 116 + floor((j - 1) / 4) * 86, 27 + ((j - 1) % 4) * 14
            txt(r, kv[1], 10, F.body, T.MUTE, nil, U2(0, cx, 0, cy), U2(0, 36, 0, 13))
            txt(r, tostring(kv[2]), SZ.tiny, F.mono, T.TEXT, XA.Right, U2(0, cx + 30, 0, cy), U2(0, 40, 0, 13))
          end
          local tb = button(r, "训练", U2(0, 56, 0, 24), U2(1, -128, 0, 6), true)
          local tb3 = button(r, "×3", U2(0, 30, 0, 24), U2(1, -68, 0, 6), false)
          local ed = button(r, "改", U2(0, 30, 0, 24), U2(1, -34, 0, 6), false)
          txt(r, fmt(st.man), 10, F.mono, T.MUTE, XA.Right, U2(1, -128, 0, 38), U2(0, 122, 0, 12))
          txt(r, I(st.train) .. " 天", 10, F.mono, T.MUTE, XA.Right, U2(1, -128, 0, 52), U2(0, 122, 0, 12))
          tb.MouseButton1Click:Connect(function() C.gsCmd("train", tid, 1) end)
          tb3.MouseButton1Click:Connect(function() C.gsCmd("train", tid, 3) end)
          ed.MouseButton1Click:Connect(function() if editor then editor.open(tid) end end)
          hoverTip(r, function()
            local eqs = {}
            for e, c in pairs(st.eq) do eqs[#eqs + 1] = string.format("%s %d", G.EQ[e] and G.EQ[e].name or e, I(c)) end
            table.sort(eqs)
            return string.format("%s\n速度 %.1f · 穿深 %d · 硬度 %d%%\n人力 %s · 训练 %d 天\n%s", tp.name, st.speed, I(st.pierce), I(st.hardness * 100), fmt(st.man),
              I(st.train), table.concat(eqs, " · "))
          end)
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
          local idx = i
          local tp = m.tpls[tostring(tr[1])]
          local r = frame(trList, U2(1, -6, 0, 30), U2(0, 0, 0, (i - 1) * 34), T.RAISE, 0.62)
          txt(r, tp and tp.name or "?", SZ.small, F.body, T.TEXT, nil, U2(0, 8, 0, 3), U2(0, 150, 0, 16))
          local set = pbar(r, U2(0, 8, 0, 23), U2(1, -150, 0, 3), ACC)
          local info = txt(r, "", 10, F.mono, T.MUTE, XA.Right, U2(1, -140, 0, 6), U2(0, 100, 0, 13))
          closeBtn(r, U2(1, -28, 0, 4), function() C.gsCmd("untrain", idx) end)
          trRows[i] = { set = set, info = info }
        end
      end
      for i, tr in ipairs(m.training or {}) do
        local r = trRows[i]
        if r then
          r.set(tr[2] / max(1, tr[3]), (tr[4] == 1) and T.BAD or ACC)
          r.info.Text = (tr[4] == 1) and "缺装备" or string.format("%d / %d 天", I(tr[2]), I(tr[3]))
          r.info.TextColor3 = (tr[4] == 1) and T.BAD or T.MUTE
        end
      end
    end
  end

  -- 编制编辑窗：五列战斗营（每列五格）+ 五个支援连；左边挑营（兵种符号），右边实时算数值
  do
    local root = frame(gui, U2(0, 860, 0, 520), U2(0.5, 26, 0.5, 14), RGB(34, 37, 40), 0.03)
    shade(root, RGB(160, 160, 160))
    root.AnchorPoint = V2(0.5, 0.5)
    root.Active = true
    root.Visible = false
    K.stroke(root, 0.8)
    icon(root, "unit:inf", 18, U2(0, 14, 0, 11), T.MUTE)
    local nameBox = Instance.new("TextBox")
    nameBox.Size = U2(0, 240, 0, 26)
    nameBox.Position = U2(0, 40, 0, 8)
    nameBox.BackgroundColor3 = T.RAISE
    nameBox.BackgroundTransparency = 0.35
    nameBox.BorderSizePixel = 0
    nameBox.TextColor3 = T.TEXT
    nameBox.Font = F.body
    nameBox.TextSize = SZ.sub
    nameBox.TextXAlignment = XA.Left
    nameBox.Text = ""
    nameBox.ClearTextOnFocus = false
    nameBox.Parent = root
    K.stroke(nameBox, 0.8)
    local saveB = button(root, "保存", U2(0, 76, 0, 26), U2(1, -96, 1, -38), true)
    local delB = button(root, "删除", U2(0, 64, 0, 26), U2(1, -170, 1, -38), false)
    delB.TextColor3 = T.BAD
    local palL = frame(root, U2(0, 176, 1, -60), U2(0, 12, 0, 46), T.PANEL, 1)
    local gridF = frame(root, U2(0, 384, 1, -60), U2(0, 202, 0, 46), T.PANEL, 1)
    local statF = frame(root, U2(0, 236, 1, -100), U2(1, -254, 0, 46), T.PANEL, 1)
    local cur = { tid = 0, cols = {}, sup = {} }
    local pick = "inf"
    local redraw
    local function palette()
      clear(palL)
      local m = me()
      txt(palL, "战斗营", 10, F.body, T.MUTE, nil, U2(), U2(1, 0, 0, 12))
      local y = 16
      local function item(k)
        local b = G.BAT[k]
        local okB = m and m.bat and m.bat[k]
        local bt = button(palL, "", U2(1, -4, 0, 21), U2(0, 0, 0, y), pick == k)
        if IC then IC.unit(bt, k, 22, 13, U2(0, 5, 0, 4), okB and T.TEXT or T.FAINT, { fill = SYM }) end
        txt(bt, b.name, SZ.tiny, F.body, okB and T.TEXT or T.FAINT, nil, U2(0, 34, 0, 3), U2(1, -36, 0, 15))
        bt.MouseButton1Click:Connect(function()
          if not okB then C.gsToast("还没研究：" .. b.name, T.WARN, "sci") return end
          pick = k
          palette()
        end)
        hoverTip(bt, function()
          return string.format("%s\n软攻 %s · 硬攻 %s · 防御 %s · 突破 %s\n组织度 %s · 兵力 %d · 宽度 %s · 人力 %d%s", b.name, b.soft or 0, b.hard or 0, b.def or 0,
            b.brk or 0, b.org or "-", b.hp, b.width or 0, b.man, b.tip and ("\n" .. b.tip) or "")
        end)
        y += 23
      end
      for _, k in ipairs(G.LINE_ORDER) do item(k) end
      y += 6
      txt(palL, "支援连", 10, F.body, T.MUTE, nil, U2(0, 0, 0, y), U2(1, 0, 0, 12))
      y += 16
      for _, k in ipairs(G.SUP_ORDER) do item(k) end
    end
    local function slot(parent, k, pos, onClick)
      local b, st = card(parent, U2(0, 72, 0, 40), pos)
      if k then
        if IC then IC.unit(b, k, 30, 18, U2(0.5, -15, 0, 5), T.TEXT, { fill = SYM }) end
        txt(b, G.BAT[k].name, 10, F.body, T.MUTE, XA.Center, U2(0, 0, 0, 26), U2(1, 0, 0, 12))
      else
        st.Transparency = 0.9
        b.BackgroundTransparency = 0.75
        txt(b, "+", SZ.body, F.mono, T.FAINT, XA.Center, U2(0, 0, 0, 11), U2(1, 0, 0, 18))
      end
      b.MouseButton1Click:Connect(onClick)
      return b
    end
    local function statLine(y, label, value, col)
      txt(statF, label, SZ.tiny, F.body, T.MUTE, nil, U2(0, 0, 0, y), U2(0, 90, 0, 15))
      txt(statF, value, SZ.tiny, F.mono, col or T.TEXT, XA.Right, U2(0, 90, 0, y), U2(0, 130, 0, 15))
    end
    redraw = function()
      clear(gridF)
      for c = 1, G.COLS do
        txt(gridF, tostring(c), 10, F.mono, T.FAINT, XA.Center, U2(0, (c - 1) * 76, 0, 0), U2(0, 72, 0, 12))
        for r = 1, G.ROWS do
          local k = cur.cols[c] and cur.cols[c][r]
          slot(gridF, k, U2(0, (c - 1) * 76, 0, 16 + (r - 1) * 44), function()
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
      local sy = 16 + G.ROWS * 44 + 6
      txt(gridF, "支援连", 10, F.body, T.MUTE, nil, U2(0, 0, 0, sy), U2(1, 0, 0, 12))
      for i = 1, G.SUP_SLOTS do
        slot(gridF, cur.sup[i], U2(0, (i - 1) * 76, 0, sy + 16), function()
          if cur.sup[i] then
            table.remove(cur.sup, i)
          elseif G.BAT[pick] and G.BAT[pick].support then
            cur.sup[#cur.sup + 1] = pick
          end
          redraw()
        end)
      end
      -- 数值
      clear(statF)
      local cols = {}
      for c = 1, G.COLS do if cur.cols[c] and #cur.cols[c] > 0 then cols[#cols + 1] = cur.cols[c] end end
      local m = me()
      if #cols == 0 then
        txt(statF, "—", SZ.body, F.mono, T.FAINT, nil, U2(), U2(1, 0, 0, 18))
        return
      end
      local st = G.divStats({ cols = cols, sup = cur.sup }, m and m.eqGen or {})
      local rowsL = {
        { "兵力", tostring(I(st.hp)) }, { "组织度", string.format("%.1f", st.org) }, { "软攻", string.format("%.1f", st.soft) },
        { "硬攻", string.format("%.1f", st.hard) }, { "防御", string.format("%.1f", st.def) }, { "突破", string.format("%.1f", st.brk) },
        { "装甲", tostring(I(st.armor)) }, { "穿深", tostring(I(st.pierce)) }, { "硬度", I(st.hardness * 100) .. "%" },
        { "宽度", tostring(I(st.width)) }, { "速度", string.format("%.1f", st.speed) }, { "人力", fmt(st.man) }, { "训练", I(st.train) .. " 天" },
      }
      for j, kv in ipairs(rowsL) do statLine((j - 1) * 17, kv[1], kv[2]) end
      local y = #rowsL * 17 + 10
      K.line(statF, U2(0, 220, 0, 1), U2(0, 0, 0, y - 4), 0.85)
      local eqs = {}
      for e, c in pairs(st.eq) do eqs[#eqs + 1] = { G.EQ[e] and G.EQ[e].name or e, c } end
      table.sort(eqs, function(a, b) return a[1] < b[1] end)
      for j, e in ipairs(eqs) do statLine(y + (j - 1) * 16, e[1], tostring(I(e[2])), T.MUTE) end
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
    closeBtn(root, U2(1, -34, 0, 9), function() root.Visible = false end)
    saveB.MouseButton1Click:Connect(function()
      local cols = {}
      for c = 1, G.COLS do if cur.cols[c] and #cur.cols[c] > 0 then cols[#cols + 1] = cur.cols[c] end end
      if #cols == 0 then C.gsToast("至少放一个战斗营", T.WARN, "unit:inf") return end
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
    local p = panelFrame("dip", "外交", false, "dip")
    local head = frame(p.body, U2(1, 0, 0, 40), U2(), T.PANEL, 1)
    icon(head, "tension", 16, U2(0, 0, 0, 1), T.MUTE)
    txt(head, "世界紧张度", SZ.tiny, F.body, T.MUTE, nil, U2(0, 22, 0, 2), U2(0, 80, 0, 15))
    local tenV = txt(head, "", SZ.small, F.mono, T.TEXT, XA.Right, U2(0, 100, 0, 1), U2(0, 40, 0, 17))
    local tenSet = pbar(head, U2(0, 152, 0, 9), U2(1, -152, 0, 3), ACC)
    local jT = txt(head, "", SZ.tiny, F.body, T.MUTE, nil, U2(0, 0, 0, 22), U2(1, 0, 0, 15))
    local list = scroll(p.body, U2(0, 0, 0, 46), U2(1, 0, 1, -46))
    local rows, sig = {}, ""
    p.refresh = function(force)
      local m = me()
      if not m then return end
      local j = m.justify
      tenV.Text = (S.tension or 0) .. "%"
      tenSet((S.tension or 0) / 100)
      jT.Text = (j and S.nats[j[1]]) and string.format("战争理由 · %s · %d / %d 天", S.nats[j[1]].name, I(j[2]), G.JUSTIFY_DAYS) or ""
      jT.TextColor3 = (j and j[2] >= G.JUSTIFY_DAYS) and T.BAD or ACC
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
            local r = frame(list, U2(1, -6, 0, 44), U2(0, 0, 0, y), T.RAISE, 0.62)
            y += 48
            -- 国旗
            flagOf(r, nid, 28, 19, U2(0, 8, 0, 12))
            local rel = C.gsRel(nid)
            txt(r, n.name, SZ.small, F.body, T.TEXT, nil, U2(0, 44, 0, 5), U2(0, 150, 0, 17))
            txt(r, (G.CAMPS[n.camp] and G.CAMPS[n.camp].name) or "", 10, F.body, T.MUTE, nil, U2(0, 44, 0, 25), U2(0, 50, 0, 13))
            local relT = (rel == "self") and "自己" or ((rel == "ally") and "盟友" or ((rel == "enemy") and "交战" or nil))
            if relT then
              local tag = frame(r, U2(0, 32, 0, 15), U2(0, 96, 0, 24), (rel == "enemy") and RGB(118, 44, 36) or RGB(48, 72, 44), 0)
              txt(tag, relT, 10, F.body, T.TEXT, XA.Center, U2(), U2(1, 0, 1, 0)).Name = "Rel"
            end
            -- 师数、工厂
            if IC then IC.unit(r, "inf", 16, 10, U2(0, 200, 0, 9), T.MUTE, { fill = SYM }) end
            local dv = txt(r, "", SZ.tiny, F.mono, T.TEXT, nil, U2(0, 222, 0, 6), U2(0, 40, 0, 15))
            icon(r, "mil", 14, U2(0, 201, 0, 24), T.MUTE)
            local fv = txt(r, "", SZ.tiny, F.mono, T.TEXT, nil, U2(0, 222, 0, 23), U2(0, 54, 0, 15))
            hoverTip(r, function()
              local nn = S.nats[nid]
              if not nn then return "" end
              return string.format("%s\n%d 个师 · 民用 %d · 军用 %d\n胜利点 %d / %d", nn.name, nn.divs or 0, nn.civ or 0, nn.mil or 0, nn.vp or nn.vp0 or 0, nn.vp0 or 0)
            end)
            rows[nid] = { dv = dv, fv = fv }
            if rel == "other" then
              if j and j[1] == nid and j[2] >= G.JUSTIFY_DAYS then
                local b = button(r, "宣战", U2(0, 72, 0, 26), U2(1, -80, 0, 9), true)
                b.TextColor3 = T.BAD
                b.MouseButton1Click:Connect(function() C.gsCmd("declare", nid) end)
              elseif not j then
                local b = button(r, "战争理由", U2(0, 72, 0, 26), U2(1, -80, 0, 9), false)
                b.MouseButton1Click:Connect(function() C.gsCmd("justify", nid) end)
                hoverTip(b, function() return string.format("%d 政治点数 · %d 天\n准备好了才能宣战", G.JUSTIFY_COST, G.JUSTIFY_DAYS) end)
              elseif j[1] == nid then
                local ps = pbar(r, U2(1, -80, 0, 20), U2(0, 72, 0, 4), ACC)
                ps(j[2] / G.JUSTIFY_DAYS)
              end
            end
          end
        end
      end
      for nid, r in pairs(rows) do
        local n = S.nats[nid]
        if n then
          r.dv.Text = tostring(n.divs or 0)
          r.fv.Text = string.format("%d/%d", n.civ or 0, n.mil or 0)
        end
      end
    end
  end

  ---------------------------------------------------------------- 法令（左边：征兵、经济）

  do
    local p = panelFrame("law", "法令", false, "pp")
    local _, headV = headRow(p.body, "pp", nil)
    local head = headV.Parent
    icon(head, "ws", 14, U2(0, 96, 0, 4), T.MUTE)
    local wsV = txt(head, "", SZ.body, F.mono, T.TEXT, nil, U2(0, 116, 0, 2), U2(0, 60, 0, 18))
    local body = frame(p.body, U2(1, 0, 1, -28), U2(0, 0, 0, 28), T.PANEL, 1)
    local rowsC, rowsE = {}, {}
    local function lawRow(y, L, kind, i, chips)
      local b, st = card(body, U2(1, -6, 0, 44), U2(0, 0, 0, y))
      b.BackgroundTransparency = 0.5
      local accent = frame(b, U2(0, 3, 1, 0), U2(), T.GOOD, 1)
      txt(b, L.name, SZ.small, F.body, T.TEXT, nil, U2(0, 12, 0, 4), U2(0, 150, 0, 17))
      local x = 12
      for _, c in ipairs(chips) do
        local w = 12 + utf8.len(c) * 9
        local chip = frame(b, U2(0, w, 0, 15), U2(0, x, 0, 24), RGB(46, 50, 54), 0.15)
        txt(chip, c, 10, F.mono, T.MUTE, XA.Center, U2(), U2(1, 0, 1, 0))
        x += w + 4
      end
      local req = txt(b, "", 10, F.body, T.MUTE, XA.Right, U2(1, -160, 0, 6), U2(0, 150, 0, 13))
      b.MouseButton1Click:Connect(function() C.gsCmd("law", kind, i) end)
      hoverTip(b, function() return string.format("%s\n改一次 %d 政治点数", L.name, G.LAW_COST) end)
      return { b = b, st = st, req = req, L = L, accent = accent }
    end
    txt(body, "征兵法", SZ.tiny, F.body, T.MUTE, nil, U2(), U2(1, 0, 0, 14))
    for i, L in ipairs(G.LAW_CONS) do
      rowsC[i] = lawRow(18 + (i - 1) * 48, L, "cons", i, { "人口 " .. pct(L.man), "产出 ×" .. string.format("%.2f", L.out) })
    end
    local y2 = 18 + #G.LAW_CONS * 48 + 8
    txt(body, "经济法", SZ.tiny, F.body, T.MUTE, nil, U2(0, 0, 0, y2), U2(1, 0, 0, 14))
    for i, L in ipairs(G.LAW_ECO) do
      rowsE[i] = lawRow(y2 + 18 + (i - 1) * 48, L, "eco", i,
        { "民用 " .. pct(L.cons), "建设 ×" .. string.format("%.2f", L.build), "军工 ×" .. string.format("%.2f", L.mil) })
    end
    p.refresh = function()
      local m = me()
      if not m then return end
      headV.Text = tostring(m.pp)
      wsV.Text = m.ws .. "%"
      local function upd(rows, cur)
        for i, r in ipairs(rows) do
          local on = i == cur
          r.b.BackgroundColor3 = on and RGB(40, 52, 40) or T.RAISE
          r.st.Transparency = on and 0.55 or 0.86
          r.accent.BackgroundTransparency = on and 0 or 1
          local need = {}
          if r.L.needWs then need[#need + 1] = "战争支持 " .. r.L.needWs .. "%" end
          if r.L.war then need[#need + 1] = "战时" end
          r.req.Text = on and "现行" or table.concat(need, " · ")
          r.req.TextColor3 = on and T.GOOD or (((r.L.needWs or 0) > m.ws or (r.L.war and not m.war)) and T.BAD or T.MUTE)
        end
      end
      upd(rowsC, m.lawC)
      upd(rowsE, m.lawE)
    end
  end

  ---------------------------------------------------------------- 右下：选中的师

  local selP = frame(gui, U2(0, 360, 0, 230), U2(1, -12, 1, -12), RGB(34, 37, 40), 0.06)
  selP.AnchorPoint = V2(1, 1)
  selP.Active = true
  selP.Visible = false
  shade(selP, RGB(160, 160, 160))
  K.stroke(selP, 0.35, RGB(0, 0, 0))
  icon(selP, "unit:inf", 18, U2(0, 12, 0, 9), T.GOOD)
  local selHead = txt(selP, "", SZ.body, F.mono, T.TEXT, nil, U2(0, 38, 0, 9), U2(0, 100, 0, 18))
  local stopB = button(selP, "停下", U2(0, 52, 0, 22), U2(1, -122, 0, 7), false)
  local infoB = button(selP, "详情", U2(0, 52, 0, 22), U2(1, -64, 0, 7), false)
  hoverTip(selHead, function() return "右键地图：走过去 / 进攻\nShift 加选 · 拖框框选" end)
  K.line(selP, U2(1, -24, 0, 1), U2(0, 12, 0, 36), 0.85)
  local selList = scroll(selP, U2(0, 10, 0, 42), U2(1, -20, 1, -50))
  local detail = frame(selP, U2(1, -24, 1, -50), U2(0, 12, 0, 42), T.PANEL, 1)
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
    clear(detail)
    txt(detail, d.name, SZ.small, F.body, T.TEXT, nil, U2(), U2(1, 0, 0, 17))
    txt(detail, d.tpl .. (d.oos and " · 断补给" or ""), SZ.tiny, F.body, d.oos and T.WARN or T.MUTE, nil, U2(0, 0, 0, 18), U2(1, 0, 0, 14))
    local so = pbar(detail, U2(0, 0, 0, 39), U2(0, 150, 0, 4), ORG)
    so(d.org / max(0.1, d.maxOrg))
    local sh = pbar(detail, U2(0, 0, 0, 47), U2(0, 150, 0, 4), STR)
    sh(d.hp / max(0.1, d.maxHp))
    txt(detail, string.format("%.1f / %.1f", d.org, d.maxOrg), 10, F.mono, T.MUTE, XA.Right, U2(0, 156, 0, 34), U2(0, 72, 0, 12))
    txt(detail, string.format("%.1f / %d", d.hp, I(d.maxHp)), 10, F.mono, T.MUTE, XA.Right, U2(0, 156, 0, 44), U2(0, 72, 0, 12))
    local stats = { { "软攻", I(d.soft) }, { "硬攻", I(d.hard) }, { "防御", I(d.def) }, { "突破", I(d.brk) }, { "装甲", I(d.armor) }, { "穿深", I(d.pierce) },
      { "宽度", I(d.width) }, { "工事", I(d.entrench) .. "%" } }
    for j, kv in ipairs(stats) do
      local cx, cy = floor((j - 1) / 4) * 168, 60 + ((j - 1) % 4) * 15
      txt(detail, kv[1], SZ.tiny, F.body, T.MUTE, nil, U2(0, cx, 0, cy), U2(0, 60, 0, 14))
      txt(detail, tostring(kv[2]), SZ.tiny, F.mono, T.TEXT, XA.Right, U2(0, cx + 60, 0, cy), U2(0, 90, 0, 14))
    end
    K.line(detail, U2(1, 0, 0, 1), U2(0, 0, 0, 122), 0.86)
    local eqs = {}
    for e, v in pairs(d.eq or {}) do eqs[#eqs + 1] = { G.EQ[e] and G.EQ[e].name or e, v } end
    table.sort(eqs, function(a, b) return a[1] < b[1] end)
    for j, e in ipairs(eqs) do
      if j > 8 then break end
      local cx, cy = ((j - 1) % 2) * 168, 127 + floor((j - 1) / 2) * 13
      txt(detail, e[1], 10, F.body, T.MUTE, nil, U2(0, cx, 0, cy), U2(0, 70, 0, 12))
      txt(detail, string.format("%d/%d", I(e[2][1]), I(e[2][2])), 10, F.mono, (e[2][1] < e[2][2] * 0.9) and T.WARN or T.TEXT, XA.Right, U2(0, cx + 64, 0, cy),
        U2(0, 62, 0, 12))
      txt(detail, ROMAN[floor(e[2][3] + 0.5)] or "", 10, F.mono, ACC, nil, U2(0, cx + 132, 0, cy), U2(0, 26, 0, 12))
    end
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
    selHead.Text = tostring(#ids)
    local sg = table.concat(ids, ",")
    if sg ~= selSig then
      selSig = sg
      detail.Visible = false
      selList.Visible = true
      clear(selList)
      table.clear(selRows)
      for i, id in ipairs(ids) do
        if i > 30 then break end
        local d = S.divs[id]
        local r = frame(selList, U2(1, -6, 0, 32), U2(0, 0, 0, (i - 1) * 35), T.RAISE, 0.62)
        r.Name = "Div" .. id
        if IC then IC.unit(r, G.LINE_ORDER[d and d.kind or 1] or "inf", 24, 15, U2(0, 7, 0, 9), RGB(240, 238, 230), { fill = C.gsColor(S.you):Lerp(RGB(0, 0, 0), 0.22) }) end
        local own = S.me and S.me.own and S.me.own[tostring(id)]
        txt(r, own and own[1] or ("师 " .. id), SZ.small, F.body, T.TEXT, nil, U2(0, 40, 0, 2), U2(0, 170, 0, 16)).Name = "Name"
        local where = txt(r, "", 10, F.body, T.MUTE, nil, U2(0, 40, 0, 18), U2(0, 170, 0, 12))
        where.Name = "Where"
        local so = pbar(r, U2(1, -112, 0, 11), U2(0, 104, 0, 4), ORG)
        local sh = pbar(r, U2(1, -112, 0, 19), U2(0, 104, 0, 4), STR)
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
        local state = d.battle and "交战" or (d.retreat and "撤退" or (d.moving and "行军" or "驻守"))
        if d.oos then state = state .. " · 断补给" end
        rw.where.Text = (st and st.name or "") .. " · " .. state
        rw.where.TextColor3 = (d.battle or d.oos or d.retreat) and T.WARN or T.MUTE
      end
    end
  end

  ---------------------------------------------------------------- 左下：点的省 / 地区

  local provP = frame(gui, U2(0, 330, 0, 206), U2(0, 60, 1, -12), RGB(34, 37, 40), 0.06)
  provP.AnchorPoint = V2(0, 1)
  provP.Active = true
  provP.Visible = false
  shade(provP, RGB(160, 160, 160))
  K.stroke(provP, 0.35, RGB(0, 0, 0))
  local provFlag = frame(provP, U2(0, 30, 0, 20), U2(0, 10, 0, 10), T.PANEL, 1)
  local provHead = txt(provP, "", SZ.body, F.body, T.TEXT, nil, U2(0, 48, 0, 5), U2(1, -86, 0, 18))
  local provSub = txt(provP, "", 10, F.body, T.MUTE, nil, U2(0, 48, 0, 24), U2(1, -86, 0, 13))
  closeBtn(provP, U2(1, -32, 0, 8), function() C.gsSelectProv(nil) end)
  K.line(provP, U2(1, -24, 0, 1), U2(0, 12, 0, 42), 0.86)
  local provBody = frame(provP, U2(1, -24, 0, 98), U2(0, 12, 0, 48), T.PANEL, 1)
  local provBtns = frame(provP, U2(1, -24, 0, 54), U2(0, 12, 1, -60), T.PANEL, 1)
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
      string.format("%s · %s · 胜利点 %d", st.name, (G.TERRAIN[pr.terrain] and G.TERRAIN[pr.terrain].name) or pr.terrain, pr.vp or 0),
      C.gsName(ctrl) .. ((owner ~= ctrl) and ("（占领 · 原属 " .. C.gsName(owner) .. "）") or ""),
      string.format("工厂 %d / %d · 建筑位 %d · 基础设施 %d", dyn.civ or 0, dyn.mil or 0, st.slots or 0, dyn.infra or 0),
    }
    if #res > 0 then lines[#lines + 1] = table.concat(res, " · ") end
    if (S.forts[p] or 0) > 0 then lines[#lines + 1] = "要塞 " .. S.forts[p] .. " 级" end
    local bt = S.battles[p]
    if bt then lines[#lines + 1] = string.format("交战 %s → %s · %d%%", C.gsName(bt.an), C.gsName(bt.dn), floor(bt.ratio * 100)) end
    return table.concat(lines, "\n")
  end
  C.gsProvText = provText
  -- 省面板的内容：一行行「图标 + 名字 + 数 / 级数小方块」，资源一排图标
  local function fillProv(p)
    clear(provBody)
    local m = S.map
    local pr = m.P[p]
    local st = m.S[pr.state]
    local dyn = S.stl[st.id] or {}
    local y = 0
    local function row(key, label, value, x0)
      x0 = x0 or 0
      icon(provBody, key, 14, U2(0, x0, 0, y + 1), T.MUTE)
      txt(provBody, label, SZ.tiny, F.body, T.MUTE, nil, U2(0, x0 + 20, 0, y), U2(0, 70, 0, 15))
      if type(value) == "string" then
        txt(provBody, value, SZ.tiny, F.mono, T.TEXT, XA.Right, U2(0, x0 + 80, 0, y), U2(0, 56, 0, 15))
      elseif type(value) == "number" then
        pips(provBody, value, 5, U2(0, x0 + 96, 0, y + 5), T.TEXT)
      end
    end
    row("civ", "民用工厂", tostring(dyn.civ or 0))
    row("mil", "军用工厂", tostring(dyn.mil or 0), 160)
    y += 18
    row("infra", "基础设施", dyn.infra or 0)
    row("aa", "防空", dyn.aa or 0, 160)
    y += 18
    row("fort", "要塞", S.forts[p] or 0)
    txt(provBody, string.format("建筑位 %d", st.slots or 0), SZ.tiny, F.body, T.MUTE, nil, U2(0, 180, 0, y), U2(0, 120, 0, 15))
    y += 22
    local x = 0
    for _, r in ipairs(G.RES) do
      local v = st.res[r] or 0
      icon(provBody, r, 14, U2(0, x, 0, y + 1), (v > 0) and T.TEXT or T.FAINT)
      txt(provBody, tostring(v), SZ.tiny, F.mono, (v > 0) and T.TEXT or T.FAINT, nil, U2(0, x + 18, 0, y), U2(0, 40, 0, 15))
      x += 76
    end
    local bt = S.battles[p]
    if bt then
      y += 20
      txt(provBody, string.format("交战 %s → %s · %d%%", C.gsName(bt.an), C.gsName(bt.dn), floor(bt.ratio * 100)), SZ.tiny, F.body, T.BAD, nil, U2(0, 0, 0, y),
        U2(1, 0, 0, 15))
    end
  end
  local function showProv(p)
    if not p or not S.map then
      provP.Visible = false
      return
    end
    provP.Visible = true
    local pr = S.map.P[p]
    local st = S.map.S[pr.state]
    clear(provFlag)
    flagOf(provFlag, S.ctrl[p], 30, 20, U2())
    provHead.Text = (pr.cityName and pr.id == st.capProv and pr.cityName or st.name)
    local terr = (G.TERRAIN[pr.terrain] and G.TERRAIN[pr.terrain].name) or pr.terrain
    provSub.Text = string.format("%s · %s · 胜利点 %d%s", C.gsName(S.ctrl[p]), terr, pr.vp or 0, (S.owner[p] ~= S.ctrl[p]) and " · 占领" or "")
    fillProv(p)
    clear(provBtns)
    if S.ctrl[p] == S.you and S.owner[p] == S.you then
      local i = 0
      for _, k in ipairs(G.BLD_ORDER) do
        local b = button(provBtns, "+" .. G.BLD[k].name, U2(0, 98, 0, 24), U2(0, (i % 3) * 102, 0, floor(i / 3) * 28), false)
        b.TextSize = SZ.tiny
        b.MouseButton1Click:Connect(function()
          C.gsCmd("build", k, G.BLD[k].prov and p or st.id)
          C.gsToast(G.BLD[k].name .. " · " .. st.name, T.GOOD, BLD_ICON[k])
        end)
        i += 1
      end
    end
  end
  C.gsShowProv = showProv

  ---------------------------------------------------------------- 鼠标旁的说明、事件卡片、结算、铺地图

  tipF = frame(gui, U2(0, 300, 0, 40), U2(), RGB(28, 30, 33), 0.03)
  tipF.Visible = false
  tipF.ZIndex = 20
  shade(tipF, RGB(170, 170, 170))
  K.stroke(tipF, 0.3, RGB(0, 0, 0))
  local tipT = txt(tipF, "", SZ.tiny, F.body, T.TEXT, nil, U2(0, 10, 0, 6), U2(1, -20, 1, -12))
  tipT.TextWrapped = true
  tipT.TextYAlignment = Enum.TextYAlignment.Top
  tipT.ZIndex = 21

  -- 事件卡片：左边一道颜色 + 图标 + 一句话；最多五张，四秒半淡掉
  local toastF = frame(gui, U2(0, 380, 0, 200), U2(0.5, 0, 0, 52), T.PANEL, 1)
  toastF.AnchorPoint = V2(0.5, 0)
  local toasts = {}
  function C.gsToast(str, col, iconKey)
    col = col or T.TEXT
    local c = frame(toastF, U2(1, 0, 0, 30), U2(), RGB(34, 37, 40), 0.06)
    shade(c, RGB(170, 170, 170))
    K.stroke(c, 0.4, RGB(0, 0, 0))
    frame(c, U2(0, 3, 1, 0), U2(), col, 0)
    local ix = 12
    local fnid = iconKey and tonumber(string.match(iconKey, "^flag:(%d+)$") or "")
    if fnid then
      flagOf(c, fnid, 24, 16, U2(0, 11, 0, 7))
      ix = 42
    elseif iconKey and icon(c, iconKey, 16, U2(0, 12, 0, 7), col) then
      ix = 36
    end
    local l = txt(c, str, SZ.small, F.body, T.TEXT, nil, U2(0, ix, 0, 6), U2(1, -ix - 8, 0, 18))
    table.insert(toasts, 1, { f = c, l = l, t = os.clock() })
    while #toasts > 5 do table.remove(toasts).f:Destroy() end
    for i, o in ipairs(toasts) do o.f.Position = U2(0, 0, 0, (i - 1) * 34) end
  end

  local overF = frame(gui, U2(0, 420, 0, 210), U2(0.5, 0, 0.45, 0), RGB(36, 39, 42), 0.02)
  overF.AnchorPoint = V2(0.5, 0.5)
  overF.Visible = false
  overF.Active = true
  shade(overF, RGB(150, 150, 150))
  K.stroke(overF, 0.3, RGB(0, 0, 0))
  local overBar = frame(overF, U2(1, 0, 0, 3), U2(), T.GOOD, 0)
  local overT = txt(overF, "", SZ.title, F.body, T.TEXT, XA.Center, U2(0, 0, 0, 24), U2(1, 0, 0, 30))
  local overSub = txt(overF, "", SZ.small, F.mono, T.MUTE, XA.Center, U2(0, 20, 0, 66), U2(1, -40, 0, 70))
  overSub.TextWrapped = true
  overSub.TextYAlignment = Enum.TextYAlignment.Top
  local againB = button(overF, "再来一局", U2(0, 130, 0, 34), U2(0.5, -140, 1, -54), true)
  local backB = button(overF, "回首都", U2(0, 130, 0, 34), U2(0.5, 10, 1, -54), false)
  againB.MouseButton1Click:Connect(function()
    overF.Visible = false
    C.gsBegin(true)
  end)
  backB.MouseButton1Click:Connect(function() C.gsLeave() end)

  local loadF = frame(gui, U2(0, 320, 0, 64), U2(0.5, 0, 0.5, 0), RGB(20, 22, 24), 0.04)
  loadF.AnchorPoint = V2(0.5, 0.5)
  loadF.Visible = false
  K.stroke(loadF, 0.8)
  local loadT = txt(loadF, "铺地图", SZ.body, F.body, T.TEXT, XA.Left, U2(0, 20, 0, 14), U2(1, -40, 0, 20))
  local loadP = txt(loadF, "", SZ.small, F.mono, T.MUTE, XA.Right, U2(0, 20, 0, 15), U2(1, -40, 0, 18))
  local loadSet = pbar(loadF, U2(0, 20, 0, 44), U2(1, -40, 0, 3), T.GOOD)
  C.on("gsLoading", function(f)
    loadSet(f)
    loadT.Text = "铺地图"
    loadP.Text = string.format("%d%%", floor((f or 0) * 100))
  end)

  -- 事件 → 卡片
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
      C.gsToast(nm(e.a) .. " 向 " .. nm(e.b) .. " 宣战", involved and T.BAD or T.WARN, "flag:" .. tostring(e.a))
    elseif e.k == "capitulate" then
      C.gsToast(nm(e.n) .. " 投降", (e.n == you) and T.BAD or T.WARN, "flag:" .. tostring(e.n))
    elseif e.k == "peace" then
      C.gsToast("停战", T.TEXT, "dip")
    elseif e.k == "tech" and e.n == you then
      local t = G.TECH[e.t]
      C.gsToast((t and t.name or e.t) .. " · 研究完成", T.GOOD, t and TECH_ICON[t.cat] or "sci")
    elseif e.k == "focus" and e.n == you then
      local f = G.FOCUS[e.f]
      C.gsToast((f and f.name or e.f) .. " · 国策完成", T.GOOD, f and focusCat(f) or "ws")
    elseif e.k == "built" and e.n == you then
      C.gsToast((G.BLD[e.b] and G.BLD[e.b].name or e.b) .. " · 建成", T.GOOD, BLD_ICON[e.b] or "civ")
    elseif e.k == "deployed" and e.n == you then
      C.gsToast("新的师出营", T.GOOD, "unit:inf")
    elseif e.k == "justify" and e.t == you then
      C.gsToast(nm(e.n) .. " 在准备对我们的战争理由", T.BAD, "flag:" .. tostring(e.n))
    elseif e.k == "encircled" and e.n == you then
      C.gsToast("一个师被围歼", T.BAD, "unit:inf")
    elseif e.k == "divLost" and e.n == you then
      if not limited("lost", 2) then C.gsToast("损失一个师", T.BAD, "unit:inf") end
    elseif e.k == "captured" then
      local stn = S.map and S.map.S[S.map.P[e.p].state].name or ""
      if e.n == you and not limited("cap", 1.5) then C.gsToast("占领 · " .. stn, T.GOOD, "ws")
      elseif e.from == you and not limited("lostp", 1.5) then C.gsToast("失守 · " .. stn, T.BAD, "ws") end
    elseif e.k == "joined" then
      C.gsToast(nm(e.n) .. " · 另一位玩家接管", T.WARN, "flag:" .. tostring(e.n))
    elseif e.k == "camp" then
      C.gsToast(nm(e.n) .. " 加入" .. ((G.CAMPS[e.c] and G.CAMPS[e.c].name) or ""), T.WARN, "flag:" .. tostring(e.n))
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
      tipF.Size = U2(0, 300, 0, lines * 15 + 14)
      local m = UIS:GetMouseLocation()
      local vs = workspace.CurrentCamera.ViewportSize
      local x = m.X + 18
      if x + 300 > vs.X then x = m.X - 310 end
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
      local fk = tostring(S.seed) .. ":" .. tostring(S.you)
      if fk ~= flagKey then
        flagKey = fk
        clear(flagBox)
        flagOf(flagBox, S.you, 36, 24, U2())
      end
      natName.Text = n.name
      natCamp.Text = ((G.CAMPS[n.camp] and G.CAMPS[n.camp].name) or "") .. (n.war and " · 交战" or "")
      natCamp.TextColor3 = n.war and T.BAD or T.MUTE
    end
    if m then
      ppT.Text = tostring(m.pp)
      stabT.Text = m.stab .. "%"
      wsT.Text = m.ws .. "%"
      manT.Text = fmt(m.man)
      civT.Text = tostring(m.civ or 0)
      milT.Text = tostring(m.mil or 0)
      milT.TextColor3 = ((m.milUsed or 0) < (m.mil or 0)) and ACC or T.TEXT
      -- 资源：富余（产 − 用）；缺了是红的负数
      for _, r in ipairs(G.RES) do
        local net = floor(((m.res or {})[r] or 0) - ((m.resNeed or {})[r] or 0) + 0.5)
        resT[r].Text = (net < 0) and ("−" .. -net) or tostring(net)
        resT[r].TextColor3 = (net < 0) and T.BAD or T.TEXT
      end
    end
    tenT.Text = (S.tension or 0) .. "%"
    tenT.TextColor3 = ((S.tension or 0) >= 60) and ACC or T.TEXT
    do
      local y, mo, d, h = G.dateOf(S.hour or 0)
      dateT.Text = string.format("%d.%02d.%02d %02d:00", y, mo, d, h)
    end
    -- 暂停：两道竖线；暂停中整块琥珀色；速度格亮到当前档
    for _, b in ipairs(pauseBars) do b.BackgroundColor3 = S.paused and ACC or T.TEXT end
    pauseB.BackgroundColor3 = S.paused and RGB(70, 58, 34) or T.RAISE
    for i, b in ipairs(spBars) do
      local onS = i <= (S.speed or 1)
      b.BackgroundColor3 = onS and (S.paused and T.MUTE or T.TEXT) or RGB(64, 68, 70)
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
    provP.Position = (open and not bigOpen) and U2(0, 496, 1, -12) or U2(0, 60, 1, -12)
    -- 结算
    if S.over then
      overF.Visible = true
      local win = S.over.result == "win"
      overT.Text = win and "胜利" or "战败"
      overT.TextColor3 = win and T.GOOD or T.BAD
      overBar.BackgroundColor3 = win and T.GOOD or T.BAD
      local st = (m and m.stats) or {}
      overSub.Text = string.format("%s\n占领 %d · 歼灭 %d · 损失 %d", C.gsDate(), st.captured or 0, st.killed or 0, st.lost or 0)
    else
      overF.Visible = false
    end
    -- 卡片淡掉
    for i = #toasts, 1, -1 do
      local o = toasts[i]
      local age = os.clock() - o.t
      if age > 4.6 then
        o.f:Destroy()
        table.remove(toasts, i)
      elseif age > 3.8 then
        local k = (age - 3.8) / 0.8
        o.l.TextTransparency = k
        o.f.BackgroundTransparency = 0.1 + 0.9 * k
      end
    end
  end)
  -- 省面板：每天刷一次（工厂、要塞、交战变了）
  C.on("gsDay", function() if C.gsProvSel and provP.Visible and S.map then fillProv(C.gsProvSel) end end)
  C.on("gsInit", function()
    openPanel(nil)
    provP.Visible = false
    if editor then editor.root.Visible = false end
  end)
end

return GsUI
